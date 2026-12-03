-- Datos para probar el 046 en el navegador: SC de 4 líneas con una cotización que solo trae precio de 2. Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP 1
set role authenticated;
set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';
select guardar_solicitud_compra(jsonb_build_object('justificacion', 'Parcial', 'lineas', jsonb_build_array(
  jsonb_build_object('descripcion', 'FARO POSTERIOR RH', 'cantidad', 12), jsonb_build_object('descripcion', 'FARO POSTERIOR LH', 'cantidad', 6),
  jsonb_build_object('descripcion', 'VOLANTE DE FRR', 'cantidad', 5), jsonb_build_object('descripcion', 'RETENEDOR 65X136X13', 'cantidad', 1))))->>'numero';
select guardar_cotizacion_compra(jsonb_build_object('solicitud_id', (select id from compras_solicitudes where justificacion = 'Parcial'),
  'proveedor_id', (select id from proveedores where nombre like 'Importadora%'), 'iva_pct', 15,
  'precios', (select jsonb_agg(jsonb_build_object('linea_id', id, 'precio_unitario', 12.5)) from compras_lineas
               where solicitud_id = (select id from compras_solicitudes where justificacion = 'Parcial') and descripcion like 'FARO%')))->>'subtotal';
