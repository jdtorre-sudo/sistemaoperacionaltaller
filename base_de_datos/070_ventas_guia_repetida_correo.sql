-- =====================================================================
-- 070 · Ventas: la misma guía del Syscompsa en varias ventas y
--       el asunto (o enlace) del correo de reporte queda registrado
-- ---------------------------------------------------------------------
-- 1. En la práctica, una guía del Syscompsa puede cubrir varias ventas.
--    Antes la base no dejaba repetirla (índice único del 031). Ahora sí;
--    al finalizar se avisa en qué otras ventas ya está esa guía.
-- 2. Al finalizar se pide el ASUNTO del correo con que se reportó la venta
--    (o el enlace al correo). Queda guardado en la venta.
-- Nada se borra: solo se quita la regla de “guía única” y se agrega una columna.
-- Ejecutar después del 069.
-- =====================================================================

drop index if exists ventas_guia_syscompsa;
create index if not exists ventas_guia_syscompsa_buscar on ventas_cotizaciones (upper(trim(guia_syscompsa))) where guia_syscompsa is not null;

alter table ventas_cotizaciones add column if not exists correo_referencia text;
comment on column ventas_cotizaciones.correo_referencia is
  'Asunto del correo con que se reportó la venta para el descuento, o el enlace a ese correo (se pide al finalizar).';
comment on column ventas_cotizaciones.guia_syscompsa is
  'Número de guía del Syscompsa con el que se cierra la venta (al ponerla queda FINALIZADA). Una guía puede estar en varias ventas (070).';

drop function if exists finalizar_venta(uuid, text, text);
create or replace function finalizar_venta(p_id uuid, p_guia text, p_correo text default null, p_correo_ref text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c ventas_cotizaciones; v_correo text := nullif(lower(trim(p_correo)), ''); v_otras text;
begin
  if not tiene_permiso('ventas') then raise exception 'Solo Ventas (o el maestro / gerente).'; end if;
  if coalesce(trim(p_guia), '') = '' then raise exception 'Escriba el número de guía del Syscompsa.'; end if;
  if v_correo is not null and v_correo !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'El correo “%” no es válido.', p_correo; end if;
  if coalesce(length(trim(p_correo_ref)), 0) < 3 then raise exception 'Escriba el asunto del correo con que reportó la venta (o pegue el enlace del correo).'; end if;
  select * into c from ventas_cotizaciones where id = p_id and not anulado for update;
  if c.id is null then raise exception 'Cotización no encontrada.'; end if;
  if c.estado not in ('aceptada','facturada') then raise exception 'Solo se finaliza una venta aceptada por el cliente (o ya facturada).'; end if;
  -- la misma guía puede estar en otras ventas: solo se informa
  select string_agg(numero, ', ' order by numero) into v_otras from ventas_cotizaciones
   where upper(trim(guia_syscompsa)) = upper(trim(p_guia)) and id <> c.id and not anulado;
  update ventas_cotizaciones set estado = 'finalizada', guia_syscompsa = trim(p_guia), correo_descuento = v_correo,
         correo_referencia = trim(p_correo_ref), finalizada_en = now(), finalizada_por = usuario_actual()
   where id = c.id;
  return jsonb_build_object('estado', 'finalizada', 'otras_con_la_guia', v_otras);
end $$;
revoke all on function finalizar_venta(uuid, text, text, text) from public, anon;
grant execute on function finalizar_venta(uuid, text, text, text) to authenticated;

-- La vista de cotizaciones muestra el asunto o enlace del correo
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
       q.sin_iva, q.sin_iva_motivo,
       q.correo_referencia
  from ventas_cotizaciones q join clientes cl on cl.id = q.cliente_id left join vehiculos ve on ve.id = q.vehiculo_id
  left join ordenes_trabajo o on o.id = q.orden_trabajo_id left join usuarios ua on ua.id = q.aprobado_por left join usuarios uv on uv.id = q.vendedor_id left join usuarios uf on uf.id = q.finalizada_por
 where (select ve_ventas());

notify pgrst, 'reload schema';
select 'Listo 070: la misma guía puede ir en varias ventas y se registra el asunto o enlace del correo.' as resultado;
