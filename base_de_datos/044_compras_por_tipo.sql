-- =====================================================================
-- 044 · Compras por tipo de artículo.
-- 1. Cada línea de la solicitud de compra (SC) tiene su propio tipo: repuesto, insumo, herramienta, EPP, servicio…
--    (antes todo tomaba el tipo de la SC). Las líneas que ya existen toman el tipo de su SC.
-- 2. Cada proveedor dice qué vende (proveedores.vende). Vacío = sin clasificar (aparece para todos los tipos).
-- 3. La invitación a cotizar es por tipo: el proveedor solo ve y cotiza las líneas de los tipos a los que se le invitó.
--    Si se le invita después a otro tipo de la misma SC, se le suma a la misma invitación.
-- (Después de 043.) Se puede correr más de una vez.
-- =====================================================================

-- 1. Tipo por línea
alter table compras_lineas add column if not exists tipo text;
alter table compras_lineas drop constraint if exists compras_lineas_tipo_check;
alter table compras_lineas add constraint compras_lineas_tipo_check check (tipo is null or tipo in ('repuesto','insumo','herramienta','epp','servicio','reparacion','otro'));
comment on column compras_lineas.tipo is 'Tipo de lo que se compra en esta línea (repuesto, insumo, herramienta, epp, servicio, reparacion, otro). Si viene vacío toma el de la solicitud.';

create or replace function tg_compra_linea_tipo() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.tipo is null or new.tipo = '' then
    select s.tipo into new.tipo from compras_solicitudes s where s.id = new.solicitud_id;
  end if;
  return new;
end $$;
drop trigger if exists t0_tipo_linea on compras_lineas;
create trigger t0_tipo_linea before insert or update of tipo on compras_lineas for each row execute function tg_compra_linea_tipo();

do $$
begin
  alter table compras_lineas disable trigger user;
  update compras_lineas l set tipo = s.tipo from compras_solicitudes s where s.id = l.solicitud_id and l.tipo is null;
  alter table compras_lineas enable trigger user;
exception when others then
  alter table compras_lineas enable trigger user;
  raise;
end $$;

-- Guardar la SC con el tipo de cada línea, y al dividirla por proveedor (037) las líneas conservan su tipo
do $$
declare d text;
begin
  d := pg_get_functiondef('guardar_solicitud_compra(jsonb)'::regprocedure);
  if position('l->>''tipo''' in d) = 0 then
    d := replace(d, 'unidad = coalesce(nullif(trim(l->>''unidad''), ''''), ''UND''), observacion = nullif(trim(l->>''observacion''), ''''), anulado = false',
                    'unidad = coalesce(nullif(trim(l->>''unidad''), ''''), ''UND''), observacion = nullif(trim(l->>''observacion''), ''''), tipo = coalesce(nullif(l->>''tipo'', ''''), tipo), anulado = false');
    d := replace(d, 'insert into compras_lineas (solicitud_id, numero_linea, articulo_id, descripcion, cantidad, unidad, observacion)
      values (v.id, coalesce((select max(numero_linea) from compras_lineas where solicitud_id = v.id), 0) + 1, nullif(l->>''articulo_id'', '''')::uuid, v_desc,
              _num(l->>''cantidad''), coalesce(nullif(trim(l->>''unidad''), ''''), ''UND''), nullif(trim(l->>''observacion''), ''''))',
                    'insert into compras_lineas (solicitud_id, numero_linea, articulo_id, descripcion, cantidad, unidad, observacion, tipo)
      values (v.id, coalesce((select max(numero_linea) from compras_lineas where solicitud_id = v.id), 0) + 1, nullif(l->>''articulo_id'', '''')::uuid, v_desc,
              _num(l->>''cantidad''), coalesce(nullif(trim(l->>''unidad''), ''''), ''UND''), nullif(trim(l->>''observacion''), ''''), nullif(l->>''tipo'', ''''))');
    if (length(d) - length(replace(d, 'l->>''tipo''', ''))) / length('l->>''tipo''') <> 2 then raise exception '044: no se pudo ajustar guardar_solicitud_compra.'; end if;
    execute d;
  end if;
  d := pg_get_functiondef('adjudicar_por_linea(uuid,jsonb,text)'::regprocedure);
  if position('l.observacion, l.tipo' in d) = 0 then
    d := replace(d, 'insert into compras_lineas (solicitud_id, numero_linea, articulo_id, descripcion, cantidad, unidad, observacion)
      values (v_nueva.id, coalesce((select max(numero_linea) from compras_lineas where solicitud_id = v_nueva.id), 0) + 1, l.articulo_id, l.descripcion, l.cantidad, l.unidad, l.observacion)',
                    'insert into compras_lineas (solicitud_id, numero_linea, articulo_id, descripcion, cantidad, unidad, observacion, tipo)
      values (v_nueva.id, coalesce((select max(numero_linea) from compras_lineas where solicitud_id = v_nueva.id), 0) + 1, l.articulo_id, l.descripcion, l.cantidad, l.unidad, l.observacion, l.tipo)');
    if position('l.observacion, l.tipo' in d) = 0 then raise exception '044: no se pudo ajustar adjudicar_por_linea.'; end if;
    execute d;
  end if;
  -- Si dos proveedores empatan en número de líneas, se queda en la SC original el de mayor valor (antes era al azar)
  d := pg_get_functiondef('adjudicar_por_linea(uuid,jsonb,text)'::regprocedure);
  if position('-- empate: mayor valor' in d) = 0 then
    d := replace(d, 'select (a->>''cotizacion_id'')::uuid into v_principal from jsonb_array_elements(p_asignacion) a group by 1 order by count(*) desc, 1 limit 1;',
                    'select (a->>''cotizacion_id'')::uuid into v_principal from jsonb_array_elements(p_asignacion) a  -- empate: mayor valor
     left join compras_cotizacion_items i on i.cotizacion_id = (a->>''cotizacion_id'')::uuid and i.linea_id = (a->>''linea_id'')::uuid
     left join compras_lineas cl on cl.id = i.linea_id
     group by 1 order by count(*) desc, coalesce(sum(i.precio_unitario * cl.cantidad), 0) desc, 1 limit 1;');
    if position('-- empate: mayor valor' in d) = 0 then raise exception '044: no se pudo ajustar el empate en adjudicar_por_linea.'; end if;
    execute d;
  end if;
end $$;

-- 2. Qué vende cada proveedor
alter table proveedores add column if not exists vende text[] not null default '{}';
alter table proveedores drop constraint if exists proveedores_vende_check;
alter table proveedores add constraint proveedores_vende_check check (vende <@ array['repuesto','insumo','herramienta','epp','servicio','reparacion','otro']::text[]);
comment on column proveedores.vende is 'Qué le vende al taller (repuesto, insumo, herramienta, epp, servicio, reparacion, otro). Vacío = sin clasificar: aparece para todos los tipos al invitar.';

-- 3. Invitación por tipo
alter table proveedor_invitaciones add column if not exists tipos text[];
comment on column proveedor_invitaciones.tipos is 'Tipos de línea de la SC que el proveedor puede ver y cotizar. Vacío = todas las líneas (invitaciones anteriores al 044).';

drop function if exists invitar_proveedores(uuid, uuid, uuid[], text, date);
create or replace function invitar_proveedores(p_solicitud uuid, p_tercero uuid, p_proveedores uuid[], p_mensaje text default null, p_fecha_limite date default null, p_tipos text[] default null) returns int
language plpgsql security definer set search_path = public as $$
declare n int := 0; v uuid; v_tipos text[] := nullif(p_tipos, '{}');
begin
  if p_solicitud is not null and not tiene_permiso('compras') then raise exception 'Invita a cotizar la persona de compras.'; end if;
  if p_tercero is not null and not (tiene_permiso('compras') or tiene_permiso('operar_ot')) then raise exception 'Invita a cotizar compras o el supervisor.'; end if;
  if (p_solicitud is null) = (p_tercero is null) then raise exception 'Indique la solicitud o el trabajo de tercero.'; end if;
  if p_solicitud is null then v_tipos := null; end if;
  if v_tipos is not null and not exists (select 1 from compras_lineas where solicitud_id = p_solicitud and not anulado and tipo = any(v_tipos)) then
    raise exception 'La solicitud no tiene líneas de ese tipo.';
  end if;
  foreach v in array coalesce(p_proveedores, '{}') loop
    if exists (select 1 from proveedor_invitaciones where proveedor_id = v and coalesce(solicitud_id, tercero_id) = coalesce(p_solicitud, p_tercero) and not anulado) then
      -- Ya estaba invitado: se le suman los tipos nuevos (si antes veía todo, sigue viendo todo)
      update proveedor_invitaciones set tipos = case when tipos is null or v_tipos is null then null else (select array_agg(distinct t) from unnest(tipos || v_tipos) t) end,
             mensaje = coalesce(nullif(trim(p_mensaje), ''), mensaje), fecha_limite = coalesce(p_fecha_limite, fecha_limite)
       where proveedor_id = v and coalesce(solicitud_id, tercero_id) = coalesce(p_solicitud, p_tercero) and not anulado;
    else
      insert into proveedor_invitaciones (proveedor_id, solicitud_id, tercero_id, mensaje, fecha_limite, tipos)
      values (v, p_solicitud, p_tercero, nullif(trim(p_mensaje), ''), p_fecha_limite, v_tipos);
    end if;
    n := n + 1;
  end loop;
  return n;
end $$;
revoke all on function invitar_proveedores(uuid, uuid, uuid[], text, date, text[]) from public, anon;
grant execute on function invitar_proveedores(uuid, uuid, uuid[], text, date, text[]) to authenticated;

-- El portal muestra solo las líneas de los tipos invitados (y el tipo de cada línea)
do $$
declare d text := pg_get_functiondef('portal_inicio()'::regprocedure);
begin
  if position('i.tipos' in d) = 0 then
    d := replace(d, 'from compras_lineas l where l.solicitud_id = i.solicitud_id and not l.anulado)',
                    'from compras_lineas l where l.solicitud_id = i.solicitud_id and not l.anulado and (i.tipos is null or l.tipo = any(i.tipos)))');
    d := replace(d, '''observacion'', l.observacion,', '''observacion'', l.observacion, ''tipo'', l.tipo,');
    d := replace(d, '''clase'', coalesce((select s.tipo from compras_solicitudes s where s.id = i.solicitud_id), ''tercero''),',
                    '''clase'', coalesce((select s.tipo from compras_solicitudes s where s.id = i.solicitud_id), ''tercero''), ''tipos'', i.tipos,');
    if position('i.tipos is null or l.tipo' in d) = 0 or position('''tipos'', i.tipos' in d) = 0 then raise exception '044: no se pudo ajustar portal_inicio.'; end if;
    execute d;
  end if;
end $$;

-- Al cotizar desde el portal solo se aceptan precios de las líneas invitadas
create or replace function portal_cotizar(p_invitacion uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare i proveedor_invitaciones; v_cot jsonb; v_id uuid; v_ter ot_terceros;
begin
  select * into i from proveedor_invitaciones where id = p_invitacion and proveedor_id = proveedor_actual() and not anulado;
  if i.id is null then raise exception 'Solicitud no encontrada.'; end if;
  if i.solicitud_id is not null then
    if exists (select 1 from jsonb_array_elements(coalesce(p->'precios', '[]'::jsonb)) x
                where nullif(x->>'precio_unitario', '') is not null
                  and not exists (select 1 from compras_lineas l where l.id = (x->>'linea_id')::uuid and l.solicitud_id = i.solicitud_id and not l.anulado
                                     and (i.tipos is null or l.tipo = any(i.tipos)))) then
      raise exception 'Solo puede cotizar las líneas a las que se le invitó.';
    end if;
    perform set_config('taller.portal', 'si', true);
    v_cot := guardar_cotizacion_compra(jsonb_build_object('id', (select id from compras_cotizaciones where id = i.cotizacion_compra_id and not anulado),
              'solicitud_id', i.solicitud_id, 'proveedor_id', i.proveedor_id, 'referencia', p->>'referencia', 'plazo_entrega_dias', p->>'plazo',
              'iva_pct', p->>'iva_pct', 'observacion', p->>'observacion', 'precios', p->'precios'));
    perform set_config('taller.portal', '', true);
    update compras_cotizaciones set origen = 'proveedor' where id = (v_cot->>'id')::uuid;
    update proveedor_invitaciones set cotizacion_compra_id = (v_cot->>'id')::uuid where id = i.id;
    return v_cot;
  end if;
  select * into v_ter from ot_terceros where id = i.tercero_id;
  if v_ter.anulado or v_ter.estado <> 'cotizando' then raise exception 'Ese trabajo ya no está en cotización.'; end if;
  if _num(p->>'subtotal') is null or _num(p->>'subtotal') <= 0 then raise exception 'Escriba el valor (subtotal sin IVA).'; end if;
  if i.cotizacion_tercero_id is not null and exists (select 1 from ot_cotizaciones where id = i.cotizacion_tercero_id and not anulado) then
    update ot_cotizaciones set subtotal = _num(p->>'subtotal'), iva_pct = coalesce(_num(p->>'iva_pct'), iva_pct), plazo_dias = _num(p->>'plazo')::int,
           observacion = nullif(trim(p->>'observacion'), '') where id = i.cotizacion_tercero_id returning id into v_id;
  else
    insert into ot_cotizaciones (tercero_id, proveedor_id, subtotal, iva_pct, plazo_dias, observacion, origen)
    values (v_ter.id, i.proveedor_id, _num(p->>'subtotal'), coalesce(_num(p->>'iva_pct'), parametro_num('iva_pct', 15)), _num(p->>'plazo')::int, nullif(trim(p->>'observacion'), ''), 'proveedor')
    returning id into v_id;
    update proveedor_invitaciones set cotizacion_tercero_id = v_id where id = i.id;
  end if;
  return jsonb_build_object('id', v_id);
end $$;
notify pgrst, 'reload schema';

-- La vista de líneas muestra también el tipo de cada línea (columna nueva al final)
create or replace view v_compras_lineas as
select l.id, l.solicitud_id, l.numero_linea, l.articulo_id, a.codigo as articulo_codigo, l.descripcion, l.cantidad, l.unidad, l.observacion,
       coalesce(r.q, 0) as recibido, _pendiente_linea(l.id) as pendiente,
       l.cantidad_cancelada as cancelado, l.cancelado_motivo, coalesce(dv.q, 0) as devuelto, l.tipo
  from compras_lineas l left join articulos a on a.id = l.articulo_id
  left join (select ri.linea_id, sum(ri.cantidad) q from compras_recepcion_items ri join compras_recepciones rc on rc.id = ri.recepcion_id and not rc.anulado group by 1) r on r.linea_id = l.id
  left join (select linea_id, sum(cantidad) q from compras_devoluciones where not anulado group by 1) dv on dv.linea_id = l.id
 where not l.anulado and (select tiene_permiso('compras') or es_jefe() or tiene_permiso('bodega'));
grant select on v_compras_lineas to authenticated;
notify pgrst, 'reload schema';
