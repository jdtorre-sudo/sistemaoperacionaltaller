-- Datos para probar el 034 en el navegador (factura del proveedor con PDF). Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP 1
\i pruebas/preparar_fase9.sql
set role authenticated;
set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';
select guardar_solicitud_compra(jsonb_build_object('tipo', 'reparacion', 'justificacion', 'Reparar alternador',
  'lineas', jsonb_build_array(jsonb_build_object('articulo_id', 'aaaaaaaa-9999-0000-0000-000000000001', 'cantidad', 1))))->>'numero' as sc;
select invitar_proveedores((select id from compras_solicitudes where tipo='reparacion'), null, array[(select id from proveedores where nombre like 'Importadora%')], 'Cotizar reparación', current_date + 2);
set request.jwt.claim.sub = '66666666-6666-6666-6666-666666666666';
select portal_cotizar((portal_inicio()->'invitaciones'->0->>'id')::uuid,
  jsonb_build_object('referencia', 'PRO-77', 'plazo', 3, 'precios', (select jsonb_agg(jsonb_build_object('linea_id', l->>'id', 'precio_unitario', 120)) from jsonb_array_elements(portal_inicio()->'invitaciones'->0->'lineas') l)))->>'subtotal';
set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';
select elegir_cotizacion_compra((select id from compras_cotizaciones))->>'estado';
