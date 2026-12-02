-- =====================================================================
-- 045 · Invitar a cotizar por línea + cada línea con su unidad (vehículo).
-- Compras marca (con visto) las líneas exactas de la SC —estos repuestos, este insumo— y elige a qué proveedores
-- invita a cotizar ESAS líneas. El proveedor solo ve y cotiza las líneas marcadas.
-- Si al mismo proveedor se le invita después a otras líneas de la misma SC, se le suman a su misma invitación.
-- Lo del 044 (invitar por tipo) sigue funcionando: las invitaciones por tipo ya hechas no cambian.
-- Además: cada línea dice para qué unidad (vehículo) es, y la SC ya no tiene un tipo general que se elija:
-- toma el tipo de sus líneas (reparación si alguna es reparación; si no, el tipo que más se repite).
-- (Después de 044.) Se puede correr más de una vez.
-- =====================================================================

alter table proveedor_invitaciones add column if not exists lineas uuid[];
comment on column proveedor_invitaciones.lineas is 'Líneas de la SC que el proveedor puede ver y cotizar (marcadas por compras). Vacío = según los tipos, o todas.';

-- ¿Qué líneas ve hoy una invitación? (null = todas)
create or replace function _lineas_de_invitacion(p_inv uuid) returns uuid[]
language sql stable security definer set search_path = public as $$
  select case when i.tipos is null and i.lineas is null then null
              else coalesce((select array_agg(l.id order by l.numero_linea) from compras_lineas l
                              where l.solicitud_id = i.solicitud_id and not l.anulado
                                and (i.tipos is null or l.tipo = any(i.tipos)) and (i.lineas is null or l.id = any(i.lineas))), '{}') end
    from proveedor_invitaciones i where i.id = p_inv
$$;
revoke all on function _lineas_de_invitacion(uuid) from public, anon;

drop function if exists invitar_proveedores(uuid, uuid, uuid[], text, date, text[]);
create or replace function invitar_proveedores(p_solicitud uuid, p_tercero uuid, p_proveedores uuid[], p_mensaje text default null, p_fecha_limite date default null,
                                               p_tipos text[] default null, p_lineas uuid[] default null) returns int
language plpgsql security definer set search_path = public as $$
declare n int := 0; v uuid; v_tipos text[] := nullif(p_tipos, '{}'); v_lineas uuid[] := nullif(p_lineas, '{}'); v_pide uuid[]; v_inv proveedor_invitaciones;
begin
  if p_solicitud is not null and not tiene_permiso('compras') then raise exception 'Invita a cotizar la persona de compras.'; end if;
  if p_tercero is not null and not (tiene_permiso('compras') or tiene_permiso('operar_ot')) then raise exception 'Invita a cotizar compras o el supervisor.'; end if;
  if (p_solicitud is null) = (p_tercero is null) then raise exception 'Indique la solicitud o el trabajo de tercero.'; end if;
  if p_solicitud is null then v_tipos := null; v_lineas := null; end if;
  if v_lineas is not null then
    v_tipos := null;
    if exists (select 1 from unnest(v_lineas) x where not exists (select 1 from compras_lineas l where l.id = x and l.solicitud_id = p_solicitud and not l.anulado)) then
      raise exception 'Alguna de las líneas marcadas ya no está en la solicitud. Vuelva a abrirla.';
    end if;
  end if;
  if v_tipos is not null and not exists (select 1 from compras_lineas where solicitud_id = p_solicitud and not anulado and tipo = any(v_tipos)) then
    raise exception 'La solicitud no tiene líneas de ese tipo.';
  end if;
  -- lo que se pide ahora, como lista de líneas (null = todas)
  v_pide := case when v_lineas is not null then v_lineas
                 when v_tipos is not null then (select array_agg(id) from compras_lineas where solicitud_id = p_solicitud and not anulado and tipo = any(v_tipos))
                 else null end;
  foreach v in array coalesce(p_proveedores, '{}') loop
    select * into v_inv from proveedor_invitaciones where proveedor_id = v and coalesce(solicitud_id, tercero_id) = coalesce(p_solicitud, p_tercero) and not anulado limit 1;
    if v_inv.id is not null then
      -- Ya estaba invitado: se le suman las líneas nuevas (si ya veía todo, sigue viendo todo)
      if p_solicitud is not null then
        if v_pide is null or _lineas_de_invitacion(v_inv.id) is null then
          update proveedor_invitaciones set tipos = null, lineas = null where id = v_inv.id;
        else
          update proveedor_invitaciones set tipos = null,
                 lineas = (select array_agg(distinct x) from unnest(_lineas_de_invitacion(v_inv.id) || v_pide) x)
           where id = v_inv.id;
        end if;
      end if;
      update proveedor_invitaciones set mensaje = coalesce(nullif(trim(p_mensaje), ''), mensaje), fecha_limite = coalesce(p_fecha_limite, fecha_limite) where id = v_inv.id;
    else
      insert into proveedor_invitaciones (proveedor_id, solicitud_id, tercero_id, mensaje, fecha_limite, tipos, lineas)
      values (v, p_solicitud, p_tercero, nullif(trim(p_mensaje), ''), p_fecha_limite, v_tipos, v_lineas);
    end if;
    n := n + 1;
  end loop;
  return n;
end $$;
revoke all on function invitar_proveedores(uuid, uuid, uuid[], text, date, text[], uuid[]) from public, anon;
grant execute on function invitar_proveedores(uuid, uuid, uuid[], text, date, text[], uuid[]) to authenticated;

-- El portal muestra solo las líneas marcadas; al cotizar solo se aceptan precios de esas líneas
do $$
declare d text;
begin
  d := pg_get_functiondef('portal_inicio()'::regprocedure);
  if position('i.lineas is null' in d) = 0 then
    d := replace(d, 'and (i.tipos is null or l.tipo = any(i.tipos)))', 'and (i.tipos is null or l.tipo = any(i.tipos)) and (i.lineas is null or l.id = any(i.lineas)))');
    if position('i.lineas is null' in d) = 0 then raise exception '045: no se pudo ajustar portal_inicio.'; end if;
    execute d;
  end if;
  d := pg_get_functiondef('portal_cotizar(uuid,jsonb)'::regprocedure);
  if position('i.lineas is null' in d) = 0 then
    d := replace(d, 'and (i.tipos is null or l.tipo = any(i.tipos)))) then', 'and (i.tipos is null or l.tipo = any(i.tipos)) and (i.lineas is null or l.id = any(i.lineas)))) then');
    if position('i.lineas is null' in d) = 0 then raise exception '045: no se pudo ajustar portal_cotizar.'; end if;
    execute d;
  end if;
  -- Al dividir la SC por proveedor (037), la invitación que pasa a la SC nueva ve todas sus líneas (son las suyas)
  d := pg_get_functiondef('adjudicar_por_linea(uuid,jsonb,text)'::regprocedure);
  if position('cotizacion_compra_id = v_nc, tipos = null, lineas = null' in d) = 0 then
    d := replace(d, 'update proveedor_invitaciones set solicitud_id = v_nueva.id, cotizacion_compra_id = v_nc',
                    'update proveedor_invitaciones set solicitud_id = v_nueva.id, cotizacion_compra_id = v_nc, tipos = null, lineas = null');
    if position('cotizacion_compra_id = v_nc, tipos = null, lineas = null' in d) = 0 then raise exception '045: no se pudo ajustar adjudicar_por_linea.'; end if;
    execute d;
  end if;
end $$;

-- =====================================================================
-- Cada línea con su unidad (vehículo)
-- =====================================================================
alter table compras_lineas add column if not exists vehiculo_id uuid references vehiculos(id);
comment on column compras_lineas.vehiculo_id is 'Para qué unidad (vehículo) es esta línea. En compras de una OT, la unidad de la OT.';
create index if not exists compras_lineas_vehiculo_idx on compras_lineas(vehiculo_id) where vehiculo_id is not null;

-- Las líneas viejas toman la unidad de su SC
do $$
begin
  alter table compras_lineas disable trigger user;
  update compras_lineas l set vehiculo_id = s.vehiculo_id from compras_solicitudes s where s.id = l.solicitud_id and l.vehiculo_id is null and s.vehiculo_id is not null;
  alter table compras_lineas enable trigger user;
exception when others then
  alter table compras_lineas enable trigger user;
  raise;
end $$;

-- Guardar la SC con la unidad de cada línea
do $$
declare d text;
begin
  d := pg_get_functiondef('guardar_solicitud_compra(jsonb)'::regprocedure);
  if position('l->>''vehiculo_id''' in d) = 0 then
    d := replace(d, 'tipo = coalesce(nullif(l->>''tipo'', ''''), tipo), anulado = false',
                    'tipo = coalesce(nullif(l->>''tipo'', ''''), tipo), vehiculo_id = coalesce(v_ot.vehiculo_id, nullif(l->>''vehiculo_id'', '''')::uuid), anulado = false');
    d := replace(d, 'insert into compras_lineas (solicitud_id, numero_linea, articulo_id, descripcion, cantidad, unidad, observacion, tipo)',
                    'insert into compras_lineas (solicitud_id, numero_linea, articulo_id, descripcion, cantidad, unidad, observacion, tipo, vehiculo_id)');
    d := replace(d, 'nullif(trim(l->>''observacion''), ''''), nullif(l->>''tipo'', ''''))',
                    'nullif(trim(l->>''observacion''), ''''), nullif(l->>''tipo'', ''''), coalesce(v_ot.vehiculo_id, nullif(l->>''vehiculo_id'', '''')::uuid, v.vehiculo_id))');
    if (length(d) - length(replace(d, 'l->>''vehiculo_id''', ''))) / length('l->>''vehiculo_id''') <> 2 then raise exception '045: no se pudo ajustar guardar_solicitud_compra.'; end if;
    execute d;
  end if;
  -- al dividir por proveedor (037) la línea conserva su unidad
  d := pg_get_functiondef('adjudicar_por_linea(uuid,jsonb,text)'::regprocedure);
  if position('l.tipo, l.vehiculo_id' in d) = 0 then
    d := replace(d, 'unidad, observacion, tipo)', 'unidad, observacion, tipo, vehiculo_id)');
    d := replace(d, 'l.observacion, l.tipo)', 'l.observacion, l.tipo, l.vehiculo_id)');
    if position('l.tipo, l.vehiculo_id' in d) = 0 then raise exception '045: no se pudo ajustar adjudicar_por_linea (unidad).'; end if;
    execute d;
  end if;
end $$;

-- =====================================================================
-- La SC toma el tipo y la unidad de sus líneas
-- =====================================================================
create or replace function _compra_tipo_de_lineas(p_sol uuid) returns void
language plpgsql security definer set search_path = public as $$
declare v_tipo text; v_veh uuid; v_n int;
begin
  select case when bool_or(tipo = 'reparacion') then 'reparacion'
              else (select l2.tipo from compras_lineas l2 where l2.solicitud_id = p_sol and not l2.anulado and l2.tipo is not null
                     group by l2.tipo order by count(*) desc, min(l2.numero_linea) limit 1) end
    into v_tipo from compras_lineas where solicitud_id = p_sol and not anulado;
  select count(distinct vehiculo_id), min(vehiculo_id::text)::uuid into v_n, v_veh from compras_lineas where solicitud_id = p_sol and not anulado and vehiculo_id is not null;
  update compras_solicitudes s set tipo = coalesce(v_tipo, s.tipo),
         vehiculo_id = case when s.orden_trabajo_id is not null then s.vehiculo_id when v_n = 1 then v_veh when v_n > 1 then null else s.vehiculo_id end
   where s.id = p_sol
     and (s.tipo is distinct from coalesce(v_tipo, s.tipo)
          or (s.orden_trabajo_id is null and v_n >= 1 and s.vehiculo_id is distinct from (case when v_n = 1 then v_veh end)));
end $$;
revoke all on function _compra_tipo_de_lineas(uuid) from public, anon;

create or replace function tg_compra_tipo_de_lineas() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  perform _compra_tipo_de_lineas(new.solicitud_id);
  return null;
end $$;
drop trigger if exists t9_tipo_de_lineas on compras_lineas;
create trigger t9_tipo_de_lineas after insert or update of tipo, vehiculo_id, anulado on compras_lineas for each row execute function tg_compra_tipo_de_lineas();

-- La vista de líneas muestra también la unidad (columnas nuevas al final)
create or replace view v_compras_lineas as
select l.id, l.solicitud_id, l.numero_linea, l.articulo_id, a.codigo as articulo_codigo, l.descripcion, l.cantidad, l.unidad, l.observacion,
       coalesce(r.q, 0) as recibido, _pendiente_linea(l.id) as pendiente,
       l.cantidad_cancelada as cancelado, l.cancelado_motivo, coalesce(dv.q, 0) as devuelto, l.tipo, l.vehiculo_id, ve.codigo as vehiculo_codigo
  from compras_lineas l left join articulos a on a.id = l.articulo_id
  left join vehiculos ve on ve.id = l.vehiculo_id
  left join (select ri.linea_id, sum(ri.cantidad) q from compras_recepcion_items ri join compras_recepciones rc on rc.id = ri.recepcion_id and not rc.anulado group by 1) r on r.linea_id = l.id
  left join (select linea_id, sum(cantidad) q from compras_devoluciones where not anulado group by 1) dv on dv.linea_id = l.id
 where not l.anulado and (select tiene_permiso('compras') or es_jefe() or tiene_permiso('bodega'));
grant select on v_compras_lineas to authenticated;
notify pgrst, 'reload schema';
