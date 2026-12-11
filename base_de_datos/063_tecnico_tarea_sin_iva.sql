-- 063 · (1) Receta preventiva: técnico por cada tarea. (2) Ventas: proforma sin IVA.
-- (El reporte en imagen de la tabla de parados y la lista de roles son solo pantalla: no necesitan SQL.)
-- Al cargar la receta en la OT, cada tarea puede llevar su propio técnico.
-- p = {orden_trabajo_id, plan_id, km_intervalo, tareas: [ids], tecnicos: [{tecnico_id}],
--      tecnicos_por_tarea: { "<id de la tarea>": [{tecnico_id}] }}
-- Si una tarea no trae técnico propio, se usan los técnicos generales (como antes).
-- Ejecutar en Supabase → SQL Editor. Se puede correr más de una vez. Necesita 061 corrido antes.

create or replace function cargar_receta_preventiva(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_ot uuid := (p->>'orden_trabajo_id')::uuid; v_plan planes_mantenimiento; v_km numeric := (p->>'km_intervalo')::numeric;
        v_clave text; t record; v_trab int := 0; v_hall int := 0; v_ya int := 0; v_etq text;
begin
  if not tiene_permiso('operar_ot') then raise exception 'Solo el supervisor carga la receta preventiva.'; end if;
  if not ot_abierta(v_ot) then raise exception 'La OT está cerrada o anulada: ya no se puede modificar.'; end if;
  select * into v_plan from planes_mantenimiento where id = (p->>'plan_id')::uuid and activo;
  if v_plan.id is null then raise exception 'Plan preventivo no encontrado.'; end if;
  if v_km is null or v_km <= 0 or mod(v_km, v_plan.intervalo_km) <> 0 or v_km > v_plan.ciclo_km then raise exception 'Intervalo no válido para el plan %.', v_plan.nombre; end if;
  if jsonb_typeof(p->'tareas') is distinct from 'array' or jsonb_array_length(p->'tareas') = 0 then raise exception 'Elija al menos una tarea.'; end if;
  v_clave := (v_km / 1000)::int || 'K';
  for t in
    select pt.*, coalesce(pt.acciones->>(v_km::bigint)::text, '') as accion
      from planes_mantenimiento_tareas pt
     where pt.plan_id = v_plan.id and pt.activo and pt.id in (select (x #>> '{}')::uuid from jsonb_array_elements(p->'tareas') x)
     order by pt.orden
  loop
    v_etq := 'Preventivo ' || v_clave || ' · ' || case t.accion when 'C' then 'Cambio' when 'RCS' then 'Si la inspección lo indica' when 'A' then 'Ajuste' when 'I' then 'Inspección' else 'Tarea' end || ': ' || t.descripcion;
    if t.intervencion_id is not null then
      -- No repetir el mismo trabajo preventivo en la OT
      if exists (select 1 from ot_trabajos w where w.orden_trabajo_id = v_ot and not w.anulado and w.intervencion_id = t.intervencion_id and w.origen = 'preventivo') then
        v_ya := v_ya + 1; continue;
      end if;
      perform guardar_trabajo(jsonb_build_object('orden_trabajo_id', v_ot, 'intervencion_id', t.intervencion_id, 'cantidad', 0, 'origen', 'preventivo',
                                                 'observacion', v_etq, 'tecnicos', coalesce(nullif(p->'tecnicos_por_tarea'->(t.id::text), '[]'::jsonb), p->'tecnicos', '[]'::jsonb)));
      v_trab := v_trab + 1;
    else
      if exists (select 1 from ot_hallazgos h where h.orden_trabajo_id = v_ot and h.descripcion = v_etq) then v_ya := v_ya + 1; continue; end if;
      insert into ot_hallazgos (orden_trabajo_id, descripcion, taller, estado) values (v_ot, v_etq, 'mecanica', 'pendiente');
      v_hall := v_hall + 1;
    end if;
  end loop;
  insert into ot_recetas_cargadas (orden_trabajo_id, plan_id, km_intervalo, trabajos, hallazgos) values (v_ot, v_plan.id, v_km, v_trab, v_hall);
  return jsonb_build_object('trabajos', v_trab, 'hallazgos', v_hall, 'repetidas', v_ya, 'intervalo', v_clave);
end $$;

revoke all on function cargar_receta_preventiva(jsonb) from public, anon;
grant execute on function cargar_receta_preventiva(jsonb) to authenticated;

-- ============================================================ (2) Proforma de ventas sin IVA
-- Ventas puede quitar el IVA de una proforma (por ejemplo, cliente exento o exportación), siempre con motivo.
-- Mientras la proforma diga "sin IVA", el IVA queda en 0 aunque se vuelva a editar. Se puede volver a poner.
alter table ventas_cotizaciones add column if not exists sin_iva boolean not null default false;
alter table ventas_cotizaciones add column if not exists sin_iva_motivo text;
comment on column ventas_cotizaciones.sin_iva is 'Proforma sin IVA (063): el IVA queda en 0 aunque se edite. Se marca con iva_cotizacion_venta.';
comment on column ventas_cotizaciones.sin_iva_motivo is 'Por qué se quitó el IVA (cliente exento, exportación…).';

create or replace function _ventas_sin_iva() returns trigger
language plpgsql set search_path = public as $$
begin
  if new.sin_iva then new.iva_pct := 0; new.iva := 0; new.total := new.subtotal; end if;
  return new;
end $$;
drop trigger if exists t5_sin_iva on ventas_cotizaciones;
create trigger t5_sin_iva before insert or update on ventas_cotizaciones for each row execute function _ventas_sin_iva();

-- Quitar (p_sin_iva = true) o volver a poner (false) el IVA de una proforma. Queda en el historial de ediciones.
create or replace function iva_cotizacion_venta(p_id uuid, p_sin_iva boolean, p_motivo text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c ventas_cotizaciones; v_pct numeric := parametro_num('venta_iva_pct', 15); v_antes numeric;
begin
  if not tiene_permiso('ventas') then raise exception 'Solo Ventas (o el maestro / gerente) cambia el IVA de una proforma.'; end if;
  select * into c from ventas_cotizaciones where id = p_id and not anulado for update;
  if c.id is null then raise exception 'Cotización no encontrada.'; end if;
  if c.estado in ('facturada', 'finalizada') then raise exception 'La cotización ya está %: el IVA ya no se cambia.', c.estado; end if;
  if c.estado not in ('borrador', 'por_aprobar') and not es_maestro() then raise exception 'La cotización ya fue enviada: solo el maestro puede cambiarle el IVA.'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo (por ejemplo: cliente exento de IVA).'; end if;
  if c.sin_iva = p_sin_iva then raise exception '%', case when p_sin_iva then 'La proforma ya está sin IVA.' else 'La proforma ya tiene IVA.' end; end if;
  v_antes := c.total;
  if p_sin_iva then
    update ventas_cotizaciones set sin_iva = true, sin_iva_motivo = trim(p_motivo) where id = c.id returning * into c;
  else
    update ventas_cotizaciones set sin_iva = false, sin_iva_motivo = null, iva_pct = v_pct, iva = round(subtotal * v_pct / 100, 2),
           total = subtotal + round(subtotal * v_pct / 100, 2) where id = c.id returning * into c;
  end if;
  insert into ventas_cotizacion_ediciones (cotizacion_id, estado, motivo, total_antes, total_despues)
  values (c.id, c.estado, case when p_sin_iva then 'Sin IVA: ' else 'Con IVA otra vez: ' end || trim(p_motivo), v_antes, c.total);
  return jsonb_build_object('sin_iva', c.sin_iva, 'iva', c.iva, 'total', c.total);
end $$;
revoke all on function iva_cotizacion_venta(uuid, boolean, text) from public, anon;
grant execute on function iva_cotizacion_venta(uuid, boolean, text) to authenticated;

-- La vista de cotizaciones muestra si está sin IVA y por qué
create or replace view v_ventas_cotizaciones as
select q.id, q.numero, q.fecha, q.cliente_id, cl.nombre as cliente, cl.ruc as cliente_ruc, cl.tipo as cliente_tipo, cl.telefono as cliente_telefono, cl.correo as cliente_correo, cl.direccion as cliente_direccion,
       q.vehiculo_id, coalesce(ve.codigo || coalesce(' · ' || ve.placa, ''), q.vehiculo_texto) as vehiculo, q.vehiculo_texto, q.contacto, q.validez_hasta,
       case when q.estado = 'enviada' and q.validez_hasta < (now() at time zone 'America/Guayaquil')::date then 'vencida' else q.estado end as estado_vista,
       q.estado, q.condiciones, q.observacion, q.iva_pct, q.subtotal_lista, q.descuento, q.subtotal, q.iva, q.total, q.con_descuento,
       case when (select tiene_permiso('ver_costos')) then q.costo end as costo,
       case when (select tiene_permiso('ver_costos')) and q.subtotal > 0 then round((q.subtotal - q.costo) / q.subtotal * 100, 1) end as margen_pct,
       q.aprobado_en, ua.nombre_completo as aprobado_por, q.comentario_aprobacion, q.enviada_en, q.respuesta_en, q.motivo_rechazo,
       q.orden_trabajo_id, o.numero as ot_numero, q.factura_numero, q.factura_fecha, uv.nombre_completo as vendedor, q.anulado, q.anulado_motivo, q.creado_en,
       q.guia_syscompsa, q.correo_descuento, q.finalizada_en, uf.nombre_completo as finalizada_por,
       q.sin_iva, q.sin_iva_motivo
  from ventas_cotizaciones q join clientes cl on cl.id = q.cliente_id left join vehiculos ve on ve.id = q.vehiculo_id
  left join ordenes_trabajo o on o.id = q.orden_trabajo_id left join usuarios ua on ua.id = q.aprobado_por left join usuarios uv on uv.id = q.vendedor_id left join usuarios uf on uf.id = q.finalizada_por
 where (select ve_ventas());

notify pgrst, 'reload schema';
select 'Listo 063: técnico por cada tarea en la receta y proformas sin IVA.' as resultado;
