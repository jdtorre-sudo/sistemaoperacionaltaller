-- =====================================================================
-- 037 · Compras: elegir proveedor por línea (la solicitud se divide), devoluciones a proveedores,
-- cerrar lo que no va a llegar, y no tocar las líneas una vez que hay cotizaciones (salvo compras).
-- (Después de 036.) Se puede correr más de una vez. Nada se borra.
-- =====================================================================

alter table compras_solicitudes add column if not exists solicitud_origen_id uuid references compras_solicitudes(id);
comment on column compras_solicitudes.solicitud_origen_id is 'Si se dividió al elegir proveedores por línea: la solicitud de la que salió.';
alter table compras_lineas add column if not exists cantidad_cancelada numeric(14,3) not null default 0;
alter table compras_lineas add column if not exists cancelado_motivo text;
comment on column compras_lineas.cantidad_cancelada is 'Lo que el proveedor ya no va a entregar (se cerró lo pendiente con motivo).';

-- ------------------------------------------------- Devoluciones a proveedores
create table if not exists compras_devoluciones (
  id                  uuid primary key default gen_random_uuid(),
  solicitud_id        uuid not null references compras_solicitudes(id),
  linea_id            uuid not null references compras_lineas(id),
  fecha               date not null,
  cantidad            numeric(14,3) not null check (cantidad > 0),
  motivo              text not null,
  tipo                text not null check (tipo in ('reposicion','nota_credito')),
  documento           text,
  valor               numeric(12,2) not null default 0,
  movimiento_id       uuid references movimientos_inventario(id),
  nota_credito_numero text,
  nota_credito_fecha  date,
  anulado             boolean not null default false,
  anulado_motivo      text,
  anulado_por         uuid references usuarios(id),
  anulado_en          timestamptz,
  creado_en           timestamptz not null default now(),
  creado_por          uuid references usuarios(id),
  actualizado_en      timestamptz,
  actualizado_por     uuid references usuarios(id),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create index if not exists compras_devoluciones_sol on compras_devoluciones (solicitud_id) where not anulado;
comment on table compras_devoluciones is 'Lo que se devuelve al proveedor (fallado, equivocado, sobrante…). reposicion = el proveedor lo vuelve a entregar (la línea queda pendiente otra vez); nota_credito = se descuenta del pago con la nota de crédito del proveedor. Si había entrado al kardex, sale del kardex.';
do $$ begin perform aplicar_reglas_comunes(); end $$;
alter table compras_devoluciones enable row level security;
drop policy if exists leer on compras_devoluciones;
create policy leer on compras_devoluciones for select to authenticated using ((select tiene_permiso('compras') or es_jefe() or tiene_permiso('bodega')));
grant select on compras_devoluciones to authenticated;
revoke insert, update, delete on compras_devoluciones from authenticated;

-- Recibido neto por línea = recibido − devuelto. Pendiente = pedido − cancelado − recibido neto.
create or replace function _recibido_linea(p_linea uuid) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce((select sum(ri.cantidad) from compras_recepcion_items ri join compras_recepciones rc on rc.id = ri.recepcion_id and not rc.anulado where ri.linea_id = p_linea), 0)
       - coalesce((select sum(d.cantidad) from compras_devoluciones d where d.linea_id = p_linea and not d.anulado), 0)
$$;
create or replace function _pendiente_linea(p_linea uuid) returns numeric
language sql stable security definer set search_path = public as $$
  select greatest(l.cantidad - l.cantidad_cancelada - _recibido_linea(l.id)
                  - coalesce((select sum(d.cantidad) from compras_devoluciones d where d.linea_id = l.id and not d.anulado and d.tipo = 'nota_credito'), 0), 0)
    from compras_lineas l where l.id = p_linea
$$;

create or replace function _estado_recepcion(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare v_pend numeric; v_rec numeric;
begin
  select coalesce(sum(_pendiente_linea(l.id)), 0),
         coalesce((select sum(ri.cantidad) from compras_recepcion_items ri join compras_recepciones rc on rc.id = ri.recepcion_id and not rc.anulado join compras_lineas x on x.id = ri.linea_id where x.solicitud_id = p_id), 0)
    into v_pend, v_rec
    from compras_lineas l where l.solicitud_id = p_id and not l.anulado;
  update compras_solicitudes set estado = case
      when v_rec = 0 and v_pend > 0 then estado   -- aún no llega nada: queda aprobado u ordenado
      when v_pend > 0 then 'recibido_parcial'
      when factura_numero is not null then 'facturado' else 'recibido' end
   where id = p_id and estado in ('aprobado','ordenado','recibido_parcial','recibido','facturado');
end $$;

-- Recepción: lo que se puede recibir es lo pendiente (incluye lo devuelto para reposición).
create or replace function recibir_compra(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v compras_solicitudes; v_rec uuid; x jsonb; l compras_lineas; v_pend numeric; v_mov uuid; v_prov text; v_precio numeric; n int := 0; nk int := 0;
        v_fecha date := coalesce(nullif(p->>'fecha', '')::date, (now() at time zone 'America/Guayaquil')::date);
begin
  if not (tiene_permiso('compras') or tiene_permiso('bodega')) then raise exception 'La recepción la registra bodega o compras.'; end if;
  v := _compra((p->>'solicitud_id')::uuid);
  if v.estado not in ('aprobado','ordenado','recibido_parcial') then raise exception 'La compra no está aprobada o ya se recibió completa.'; end if;
  if v_fecha > (now() at time zone 'America/Guayaquil')::date then raise exception 'La fecha de recepción no puede ser futura.'; end if;
  select pr.nombre into v_prov from compras_cotizaciones c join proveedores pr on pr.id = c.proveedor_id where c.id = v.cotizacion_id;
  insert into compras_recepciones (solicitud_id, fecha, documento, e2, observacion)
  values (v.id, v_fecha, nullif(trim(p->>'documento'), ''), nullif(trim(p->>'e2'), ''), nullif(trim(p->>'observacion'), '')) returning id into v_rec;
  perform set_config('taller.compra', 'si', true);
  for x in select * from jsonb_array_elements(coalesce(p->'items', '[]'::jsonb)) loop
    continue when coalesce(_num(x->>'cantidad'), 0) <= 0;
    select * into l from compras_lineas where id = (x->>'linea_id')::uuid and solicitud_id = v.id and not anulado;
    if l.id is null then raise exception 'Línea no válida.'; end if;
    v_pend := _pendiente_linea(l.id);
    if _num(x->>'cantidad') > v_pend then raise exception 'De “%” faltan recibir % y está recibiendo %.', l.descripcion, v_pend, _num(x->>'cantidad'); end if;
    v_mov := null;
    if l.articulo_id is not null then
      insert into movimientos_inventario (fecha, articulo_id, entrada, salida, proveedor, factura, e2, observacion, origen, vehiculo_id)
      values (v_fecha, l.articulo_id, _num(x->>'cantidad'), 0, v_prov, nullif(trim(p->>'documento'), ''), nullif(trim(p->>'e2'), ''),
              case when v.tipo = 'reparacion' then 'Reparación ' else 'Compra ' end || v.numero || coalesce(' · OC ' || v.oc_numero, ''), 'compra', null)
      returning id into v_mov;
      nk := nk + 1;
      if coalesce((p->>'actualizar_costo')::boolean, false) and tiene_permiso('ver_costos') then
        select precio_unitario into v_precio from compras_cotizacion_items where cotizacion_id = v.cotizacion_id and linea_id = l.id;
        if v_precio is not null then
          insert into articulos_costos (articulo_id, costo) values (l.articulo_id, v_precio)
          on conflict (articulo_id) do update set costo = excluded.costo;
        end if;
      end if;
    end if;
    insert into compras_recepcion_items (recepcion_id, linea_id, cantidad, movimiento_id) values (v_rec, l.id, _num(x->>'cantidad'), v_mov);
    n := n + 1;
  end loop;
  if n = 0 then raise exception 'Ponga la cantidad recibida de al menos una línea.'; end if;
  perform _estado_recepcion(v.id);
  return jsonb_build_object('id', v_rec, 'lineas', n, 'entradas_kardex', nk, 'estado', (select estado from compras_solicitudes where id = v.id));
end $$;

create or replace view v_compras_lineas as
select l.id, l.solicitud_id, l.numero_linea, l.articulo_id, a.codigo as articulo_codigo, l.descripcion, l.cantidad, l.unidad, l.observacion,
       coalesce(r.q, 0) as recibido, _pendiente_linea(l.id) as pendiente,
       l.cantidad_cancelada as cancelado, l.cancelado_motivo, coalesce(dv.q, 0) as devuelto
  from compras_lineas l left join articulos a on a.id = l.articulo_id
  left join (select ri.linea_id, sum(ri.cantidad) q from compras_recepcion_items ri join compras_recepciones rc on rc.id = ri.recepcion_id and not rc.anulado group by 1) r on r.linea_id = l.id
  left join (select linea_id, sum(cantidad) q from compras_devoluciones where not anulado group by 1) dv on dv.linea_id = l.id
 where not l.anulado and (select tiene_permiso('compras') or es_jefe() or tiene_permiso('bodega'));
grant select on v_compras_lineas to authenticated;

-- Cerrar lo que no va a llegar (el proveedor no tiene el resto). Baja también lo aprobado.
create or replace function cerrar_pendiente_compra(p_id uuid, p_motivo text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v compras_solicitudes; l compras_lineas; v_p numeric; v_valor numeric := 0; v_iva numeric; n int := 0;
begin
  if not tiene_permiso('compras') then raise exception 'Lo pendiente lo cierra compras.'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba por qué no va a llegar lo pendiente.'; end if;
  v := _compra(p_id);
  if v.estado not in ('aprobado','ordenado','recibido_parcial') then raise exception 'La compra no tiene nada pendiente por recibir.'; end if;
  select iva_pct into v_iva from compras_cotizaciones where id = v.cotizacion_id;
  for l in select * from compras_lineas where solicitud_id = v.id and not anulado loop
    v_p := _pendiente_linea(l.id);
    continue when v_p <= 0;
    update compras_lineas set cantidad_cancelada = cantidad_cancelada + v_p,
           cancelado_motivo = trim(p_motivo) where id = l.id;
    v_valor := v_valor + coalesce((select precio_unitario from compras_cotizacion_items where cotizacion_id = v.cotizacion_id and linea_id = l.id), 0) * v_p;
    n := n + 1;
  end loop;
  if n = 0 then raise exception 'No hay nada pendiente por recibir.'; end if;
  if not exists (select 1 from compras_recepcion_items ri join compras_recepciones rc on rc.id = ri.recepcion_id and not rc.anulado join compras_lineas x on x.id = ri.linea_id where x.solicitud_id = v.id) then
    raise exception 'No ha llegado nada de esta compra: en lugar de cerrar lo pendiente, anule la solicitud.';
  end if;
  update compras_solicitudes set monto_aprobado = greatest(round(coalesce(monto_aprobado, 0) - v_valor * (1 + coalesce(v_iva, 0) / 100), 2), 0) where id = v.id;
  perform _estado_recepcion(v.id);
  return jsonb_build_object('lineas', n, 'valor', round(v_valor * (1 + coalesce(v_iva, 0) / 100), 2), 'estado', (select estado from compras_solicitudes where id = v.id));
end $$;

-- Devolver al proveedor. p: { solicitud_id, fecha, documento, tipo (reposicion|nota_credito), motivo, items: [{linea_id, cantidad}] }
create or replace function devolver_a_proveedor(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v compras_solicitudes; x jsonb; l compras_lineas; v_neto numeric; v_mov uuid; v_prov text; v_precio numeric; v_iva numeric; n int := 0; v_total numeric := 0;
        v_fecha date := coalesce(nullif(p->>'fecha', '')::date, (now() at time zone 'America/Guayaquil')::date); v_tipo text := coalesce(nullif(p->>'tipo', ''), 'reposicion');
begin
  if not (tiene_permiso('compras') or tiene_permiso('bodega')) then raise exception 'La devolución la registra bodega o compras.'; end if;
  if v_tipo not in ('reposicion','nota_credito') then raise exception 'Elija si el proveedor lo repone o da nota de crédito.'; end if;
  if coalesce(length(trim(p->>'motivo')), 0) < 3 then raise exception 'Escriba por qué se devuelve.'; end if;
  if v_fecha > (now() at time zone 'America/Guayaquil')::date then raise exception 'La fecha no puede ser futura.'; end if;
  v := _compra((p->>'solicitud_id')::uuid);
  if v.estado not in ('recibido_parcial','recibido','facturado') then raise exception 'Solo se devuelve lo que ya se recibió.'; end if;
  select pr.nombre, c.iva_pct into v_prov, v_iva from compras_cotizaciones c join proveedores pr on pr.id = c.proveedor_id where c.id = v.cotizacion_id;
  perform set_config('taller.compra', 'si', true);
  for x in select * from jsonb_array_elements(coalesce(p->'items', '[]'::jsonb)) loop
    continue when coalesce(_num(x->>'cantidad'), 0) <= 0;
    select * into l from compras_lineas where id = (x->>'linea_id')::uuid and solicitud_id = v.id and not anulado;
    if l.id is null then raise exception 'Línea no válida.'; end if;
    v_neto := _recibido_linea(l.id);
    if _num(x->>'cantidad') > v_neto then raise exception 'De “%” se recibieron % (ya descontado lo devuelto) y quiere devolver %.', l.descripcion, v_neto, _num(x->>'cantidad'); end if;
    v_mov := null;
    if l.articulo_id is not null and exists (select 1 from compras_recepcion_items ri join compras_recepciones rc on rc.id = ri.recepcion_id and not rc.anulado where ri.linea_id = l.id and ri.movimiento_id is not null) then
      insert into movimientos_inventario (fecha, articulo_id, entrada, salida, proveedor, factura, observacion, origen)
      values (v_fecha, l.articulo_id, 0, _num(x->>'cantidad'), v_prov, nullif(trim(p->>'documento'), ''),
              'Devolución a proveedor ' || v.numero || ': ' || trim(p->>'motivo'), 'compra')
      returning id into v_mov;
    end if;
    v_precio := coalesce((select precio_unitario from compras_cotizacion_items where cotizacion_id = v.cotizacion_id and linea_id = l.id), 0);
    insert into compras_devoluciones (solicitud_id, linea_id, fecha, cantidad, motivo, tipo, documento, valor, movimiento_id)
    values (v.id, l.id, v_fecha, _num(x->>'cantidad'), trim(p->>'motivo'), v_tipo, nullif(trim(p->>'documento'), ''),
            round(v_precio * _num(x->>'cantidad') * (1 + coalesce(v_iva, 0) / 100), 2), v_mov);
    v_total := v_total + round(v_precio * _num(x->>'cantidad') * (1 + coalesce(v_iva, 0) / 100), 2);
    n := n + 1;
  end loop;
  if n = 0 then raise exception 'Ponga la cantidad que se devuelve de al menos una línea.'; end if;
  if v_tipo = 'nota_credito' then
    update compras_solicitudes set monto_aprobado = greatest(coalesce(monto_aprobado, 0) - v_total, 0) where id = v.id;
  end if;
  -- Si el proveedor lo repone, la compra vuelve a quedar con algo por recibir.
  if v_tipo = 'reposicion' and v.estado in ('recibido','facturado') then
    update compras_solicitudes set estado = 'recibido_parcial' where id = v.id;
  else
    perform _estado_recepcion(v.id);
  end if;
  return jsonb_build_object('lineas', n, 'valor', v_total, 'estado', (select estado from compras_solicitudes where id = v.id));
end $$;

create or replace function nota_credito_devolucion(p_id uuid, p_numero text, p_fecha date) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not tiene_permiso('compras') then raise exception 'La nota de crédito la registra compras.'; end if;
  if coalesce(trim(p_numero), '') = '' then raise exception 'Escriba el número de la nota de crédito.'; end if;
  update compras_devoluciones set nota_credito_numero = trim(p_numero), nota_credito_fecha = coalesce(p_fecha, current_date)
   where id = p_id and tipo = 'nota_credito' and not anulado;
  if not found then raise exception 'Devolución no encontrada (o el proveedor la repone, sin nota de crédito).'; end if;
end $$;

-- ------------------------------------------------- Elegir proveedor por línea (la solicitud se divide)
-- p_asignacion: [{linea_id, cotizacion_id}]. Cada proveedor queda con su propia solicitud (su OC, recepción, factura y pago).
create or replace function adjudicar_por_linea(p_solicitud uuid, p_asignacion jsonb, p_comentario text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v compras_solicitudes; c compras_cotizaciones; v_lim numeric := parametro_num('limite_aprobacion_compras', 500);
        v_cots uuid[]; v_cot uuid; v_principal uuid; v_nueva compras_solicitudes; v_nc uuid; l compras_lineas; v_nl uuid; v_total numeric := 0;
        v_estado text; r jsonb := '[]'; v_sol uuid;
begin
  if not (tiene_permiso('compras') or es_maestro()) then raise exception 'Solo compras o el maestro eligen las cotizaciones.'; end if;
  v := _compra(p_solicitud);
  if v.estado not in ('solicitado','cotizando','por_aprobar') then raise exception 'La solicitud ya fue aprobada.'; end if;
  -- cada línea activa con una cotización que tenga su precio
  if exists (select 1 from compras_lineas q where q.solicitud_id = v.id and not q.anulado
              and not exists (select 1 from jsonb_array_elements(p_asignacion) a where (a->>'linea_id')::uuid = q.id)) then
    raise exception 'Elija el proveedor de todas las líneas.';
  end if;
  if exists (select 1 from jsonb_array_elements(p_asignacion) a
              where not exists (select 1 from compras_cotizacion_items i join compras_cotizaciones cc on cc.id = i.cotizacion_id and not cc.anulado and cc.solicitud_id = v.id
                                 where i.cotizacion_id = (a->>'cotizacion_id')::uuid and i.linea_id = (a->>'linea_id')::uuid)) then
    raise exception 'Hay una línea asignada a un proveedor que no le puso precio.';
  end if;
  select array_agg(distinct (a->>'cotizacion_id')::uuid) into v_cots from jsonb_array_elements(p_asignacion) a;
  if array_length(v_cots, 1) = 1 then
    -- un solo proveedor: es la elección normal
    return elegir_cotizacion_compra(v_cots[1], p_comentario);
  end if;
  perform set_config('taller.dividir', 'si', true);
  -- se queda en esta solicitud el proveedor con más líneas
  select (a->>'cotizacion_id')::uuid into v_principal from jsonb_array_elements(p_asignacion) a group by 1 order by count(*) desc, 1 limit 1;
  foreach v_cot in array v_cots loop
    continue when v_cot = v_principal;
    select * into c from compras_cotizaciones where id = v_cot;
    insert into compras_solicitudes (numero, origen, orden_trabajo_id, vehiculo_id, taller, tipo, prioridad, justificacion, solicitud_origen_id, estado)
    values (siguiente_numero('SC'), v.origen, v.orden_trabajo_id, v.vehiculo_id, v.taller, v.tipo, v.prioridad,
            coalesce(v.justificacion, '') || ' (dividida de ' || v.numero || ')', v.id, 'cotizando')
    returning * into v_nueva;
    insert into compras_cotizaciones (solicitud_id, proveedor_id, fecha, referencia, plazo_entrega_dias, validez_dias, iva_pct, observacion)
    values (v_nueva.id, c.proveedor_id, c.fecha, c.referencia, c.plazo_entrega_dias, c.validez_dias, c.iva_pct, c.observacion) returning id into v_nc;
    for l in select cl.* from compras_lineas cl join jsonb_array_elements(p_asignacion) a on (a->>'linea_id')::uuid = cl.id
              where (a->>'cotizacion_id')::uuid = v_cot order by cl.numero_linea loop
      insert into compras_lineas (solicitud_id, numero_linea, articulo_id, descripcion, cantidad, unidad, observacion)
      values (v_nueva.id, coalesce((select max(numero_linea) from compras_lineas where solicitud_id = v_nueva.id), 0) + 1, l.articulo_id, l.descripcion, l.cantidad, l.unidad, l.observacion)
      returning id into v_nl;
      insert into compras_cotizacion_items (cotizacion_id, linea_id, precio_unitario)
      select v_nc, v_nl, precio_unitario from compras_cotizacion_items where cotizacion_id = v_cot and linea_id = l.id;
      update compras_lineas set anulado = true, anulado_motivo = 'Pasó a ' || v_nueva.numero || ' (otro proveedor)' where id = l.id;
    end loop;
    update compras_cotizaciones set subtotal = (select coalesce(sum(round(i.precio_unitario * cl.cantidad, 2)), 0) from compras_cotizacion_items i join compras_lineas cl on cl.id = i.linea_id and not cl.anulado where i.cotizacion_id = v_nc)
     where id = v_nc;
    -- si el proveedor estaba invitado por el portal, su invitación pasa a la nueva solicitud
    update proveedor_invitaciones set solicitud_id = v_nueva.id, cotizacion_compra_id = v_nc
     where solicitud_id = v.id and proveedor_id = c.proveedor_id and not anulado;
  end loop;
  -- recalcula los totales de las cotizaciones que quedaron en esta solicitud
  update compras_cotizaciones cc set subtotal = (select coalesce(sum(round(i.precio_unitario * cl.cantidad, 2)), 0) from compras_cotizacion_items i join compras_lineas cl on cl.id = i.linea_id and not cl.anulado where i.cotizacion_id = cc.id)
   where cc.solicitud_id = v.id and not cc.anulado;
  -- aprobación con el TOTAL de todo lo adjudicado (no se parte para esquivar el límite)
  select coalesce(sum(cc.total), 0) into v_total from compras_cotizaciones cc
   where cc.id = v_principal or cc.solicitud_id in (select id from compras_solicitudes where solicitud_origen_id = v.id and not anulado);
  v_estado := case when es_maestro() or v_total <= v_lim then 'aprobado' else 'por_aprobar' end;
  for v_sol, v_cot in select v.id, v_principal union all
                      select s.id, cc.id from compras_solicitudes s join compras_cotizaciones cc on cc.solicitud_id = s.id and not cc.anulado
                       where s.solicitud_origen_id = v.id and not s.anulado and s.estado = 'cotizando' loop
    update compras_solicitudes set estado = v_estado, cotizacion_id = v_cot, propuesto_por = usuario_actual(), propuesto_en = now(),
           comentario_aprobacion = nullif(trim(p_comentario), ''),
           monto_aprobado = case when v_estado = 'aprobado' then (select total from compras_cotizaciones where id = v_cot) end,
           aprobado_por = case when v_estado = 'aprobado' then usuario_actual() end, aprobado_en = case when v_estado = 'aprobado' then now() end,
           aprobado_nivel = case when v_estado = 'aprobado' then case when v_total <= v_lim and tiene_permiso('compras') then 'compras' else 'maestro' end end
     where id = v_sol;
    r := r || jsonb_build_object('numero', (select numero from compras_solicitudes where id = v_sol), 'proveedor', (select pr.nombre from compras_cotizaciones x join proveedores pr on pr.id = x.proveedor_id where x.id = v_cot),
                                 'total', (select total from compras_cotizaciones where id = v_cot));
  end loop;
  return jsonb_build_object('estado', v_estado, 'total', v_total, 'limite', v_lim, 'solicitudes', r);
end $$;

-- ------------------------------------------------- Las líneas no se cambian una vez que hay cotizaciones (salvo compras)
create or replace function tg_lineas_con_cotizacion() returns trigger
language plpgsql as $$
declare v_estado text;
begin
  if usuario_actual() is null or importando() or _permitido('dividir') then return new; end if;  -- solo para usuarios del sistema
  select estado into v_estado from compras_solicitudes where id = new.solicitud_id;
  if v_estado not in ('solicitado','cotizando') and (tg_op = 'INSERT' or (old.cantidad, old.articulo_id, old.descripcion, old.anulado) is distinct from (new.cantidad, new.articulo_id, new.descripcion, new.anulado)) then
    raise exception 'La solicitud ya está %: no se agregan ni se cambian líneas. Pida otra compra.', replace(v_estado, '_', ' ');
  end if;
  if v_estado = 'cotizando' and not tiene_permiso('compras') and not es_maestro()
     and exists (select 1 from compras_cotizaciones where solicitud_id = new.solicitud_id and not anulado) then
    raise exception 'Compras ya tiene cotizaciones de esta solicitud: no se agregan ni se cambian líneas. Pida otra compra o hable con compras.';
  end if;
  return new;
end $$;
drop trigger if exists t5_lineas_con_cotizacion on compras_lineas;
create trigger t5_lineas_con_cotizacion before insert or update on compras_lineas for each row execute function tg_lineas_con_cotizacion();

do $$
declare f text;
begin
  foreach f in array array['cerrar_pendiente_compra(uuid,text)','devolver_a_proveedor(jsonb)','nota_credito_devolucion(uuid,text,date)','adjudicar_por_linea(uuid,jsonb,text)'] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
notify pgrst, 'reload schema';
