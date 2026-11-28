-- =====================================================================
-- 031 · Ventas: finalizar con la guía de Syscompsa y el correo de reporte para descuento.
--   aceptada / facturada → FINALIZADA (con el número de guía de Syscompsa; queda cerrada).
--   Se anota el correo al que se reportó la venta para el descuento.
-- Se puede correr más de una vez.
-- =====================================================================
alter table ventas_cotizaciones drop constraint if exists ventas_cotizaciones_estado_check;
alter table ventas_cotizaciones add constraint ventas_cotizaciones_estado_check check (estado in ('borrador','por_aprobar','enviada','aceptada','rechazada','facturada','finalizada'));
alter table ventas_cotizaciones add column if not exists guia_syscompsa text;
alter table ventas_cotizaciones add column if not exists correo_descuento text;
alter table ventas_cotizaciones add column if not exists finalizada_en timestamptz;
alter table ventas_cotizaciones add column if not exists finalizada_por uuid references usuarios(id);
comment on column ventas_cotizaciones.guia_syscompsa is 'Número de guía del Syscompsa con el que se cierra la venta (al ponerla queda FINALIZADA).';
comment on column ventas_cotizaciones.correo_descuento is 'Correo al que se reportó la venta para el descuento.';
create unique index if not exists ventas_guia_syscompsa on ventas_cotizaciones (upper(trim(guia_syscompsa))) where guia_syscompsa is not null and not anulado;

insert into configuracion (clave, valor, tipo_dato, descripcion) values
 ('venta_correo_descuento', '', 'texto', 'Ventas: correo al que normalmente se reporta una venta para el descuento (se propone al finalizar; se puede cambiar en cada venta).')
on conflict (clave) do nothing;

create or replace function finalizar_venta(p_id uuid, p_guia text, p_correo text default null) returns void
language plpgsql security definer set search_path = public as $$
declare c ventas_cotizaciones; v_correo text := nullif(lower(trim(p_correo)), '');
begin
  if not tiene_permiso('ventas') then raise exception 'Solo Ventas (o el maestro / gerente).'; end if;
  if coalesce(trim(p_guia), '') = '' then raise exception 'Escriba el número de guía del Syscompsa.'; end if;
  if v_correo is not null and v_correo !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'El correo “%” no es válido.', p_correo; end if;
  select * into c from ventas_cotizaciones where id = p_id and not anulado for update;
  if c.id is null then raise exception 'Cotización no encontrada.'; end if;
  if c.estado not in ('aceptada','facturada') then raise exception 'Solo se finaliza una venta aceptada por el cliente (o ya facturada).'; end if;
  if exists (select 1 from ventas_cotizaciones where upper(trim(guia_syscompsa)) = upper(trim(p_guia)) and id <> c.id and not anulado) then
    raise exception 'La guía % ya está en la venta %.', trim(p_guia), (select numero from ventas_cotizaciones where upper(trim(guia_syscompsa)) = upper(trim(p_guia)) and id <> c.id and not anulado limit 1);
  end if;
  update ventas_cotizaciones set estado = 'finalizada', guia_syscompsa = trim(p_guia), correo_descuento = v_correo, finalizada_en = now(), finalizada_por = usuario_actual() where id = c.id;
end $$;
revoke all on function finalizar_venta(uuid, text, text) from public;
grant execute on function finalizar_venta(uuid, text, text) to authenticated;

-- Una venta finalizada ya no se anula ni se factura de nuevo.
create or replace function anular_cotizacion_venta(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not tiene_permiso('ventas') then raise exception 'Solo Ventas.'; end if;
  if coalesce(trim(p_motivo), '') = '' then raise exception 'Escriba el motivo.'; end if;
  update ventas_cotizaciones set anulado = true, anulado_motivo = trim(p_motivo) where id = p_id and estado not in ('facturada','finalizada') and not anulado;
  if not found then raise exception 'No se puede anular (ya facturada o finalizada, o no existe).'; end if;
end $$;

create or replace view v_ventas_cotizaciones as
select q.id, q.numero, q.fecha, q.cliente_id, cl.nombre as cliente, cl.ruc as cliente_ruc, cl.tipo as cliente_tipo, cl.telefono as cliente_telefono, cl.correo as cliente_correo, cl.direccion as cliente_direccion,
       q.vehiculo_id, coalesce(ve.codigo || coalesce(' · ' || ve.placa, ''), q.vehiculo_texto) as vehiculo, q.vehiculo_texto, q.contacto, q.validez_hasta,
       case when q.estado = 'enviada' and q.validez_hasta < (now() at time zone 'America/Guayaquil')::date then 'vencida' else q.estado end as estado_vista,
       q.estado, q.condiciones, q.observacion, q.iva_pct, q.subtotal_lista, q.descuento, q.subtotal, q.iva, q.total, q.con_descuento,
       case when (select tiene_permiso('ver_costos')) then q.costo end as costo,
       case when (select tiene_permiso('ver_costos')) and q.subtotal > 0 then round((q.subtotal - q.costo) / q.subtotal * 100, 1) end as margen_pct,
       q.aprobado_en, ua.nombre_completo as aprobado_por, q.comentario_aprobacion, q.enviada_en, q.respuesta_en, q.motivo_rechazo,
       q.orden_trabajo_id, o.numero as ot_numero, q.factura_numero, q.factura_fecha, uv.nombre_completo as vendedor, q.anulado, q.anulado_motivo, q.creado_en,
       q.guia_syscompsa, q.correo_descuento, q.finalizada_en, uf.nombre_completo as finalizada_por
  from ventas_cotizaciones q join clientes cl on cl.id = q.cliente_id left join vehiculos ve on ve.id = q.vehiculo_id
  left join ordenes_trabajo o on o.id = q.orden_trabajo_id left join usuarios ua on ua.id = q.aprobado_por left join usuarios uv on uv.id = q.vendedor_id left join usuarios uf on uf.id = q.finalizada_por
 where (select ve_ventas());

create or replace function tablero_ventas(p_desde date, p_hasta date) returns jsonb
language sql stable security definer set search_path = public as $$
  with q as (select * from ventas_cotizaciones where not anulado and fecha between p_desde and p_hasta)
  select case when ve_ventas() then jsonb_build_object(
    'cotizaciones', (select count(*) from q), 'cotizado', (select coalesce(sum(subtotal), 0) from q),
    'aceptadas', (select count(*) from q where estado in ('aceptada','facturada','finalizada')), 'aceptado', (select coalesce(sum(subtotal), 0) from q where estado in ('aceptada','facturada','finalizada')),
    'rechazadas', (select count(*) from q where estado = 'rechazada'),
    'por_aprobar', (select count(*) from ventas_cotizaciones where estado = 'por_aprobar' and not anulado),
    'por_facturar', (select coalesce(sum(subtotal), 0) from ventas_cotizaciones where estado = 'aceptada' and not anulado),
    'facturado', (select coalesce(sum(subtotal), 0) from ventas_cotizaciones where not anulado and estado in ('facturada','finalizada') and factura_fecha between p_desde and p_hasta),
    'margen_pct', case when tiene_permiso('ver_costos') then (select round((sum(subtotal) - sum(costo)) / nullif(sum(subtotal), 0) * 100, 1) from q where estado in ('aceptada','facturada','finalizada')) end,
    'descuento', (select coalesce(sum(descuento), 0) from q),
    'por_cliente', (select coalesce(jsonb_agg(x order by x.cotizado desc), '[]') from (select cl.nombre as cliente, count(*) n, sum(q.subtotal) cotizado,
                     sum(q.subtotal) filter (where q.estado in ('aceptada','facturada','finalizada')) aceptado from q join clientes cl on cl.id = q.cliente_id group by cl.nombre) x),
    'por_linea', (select coalesce(jsonb_agg(x order by x.venta desc), '[]') from (select lv.nombre as linea, sum(l.subtotal) venta from q join ventas_cotizacion_lineas l on l.cotizacion_id = q.id and not l.anulado
                     join lineas_venta lv on lv.id = l.linea_venta_id where q.estado in ('aceptada','facturada','finalizada') group by lv.nombre) x),
    'motivos_rechazo', (select coalesce(jsonb_agg(x), '[]') from (select numero, motivo_rechazo from q where estado = 'rechazada' order by fecha desc limit 20) x)) end
$$;

