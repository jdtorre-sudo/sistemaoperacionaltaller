-- Datos para probar el 036 en el navegador: compras adjudica a Importadora sin invitarlo por el portal. Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP 1
\i pruebas/preparar_fase9.sql
set role authenticated;
set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';
select guardar_solicitud_compra('{"tipo":"servicio","justificacion":"Alineación","lineas":[{"descripcion":"Alineación y balanceo","cantidad":1}]}')->>'numero';
select guardar_cotizacion_compra(jsonb_build_object('solicitud_id', (select id from compras_solicitudes where tipo='servicio'), 'proveedor_id', (select id from proveedores where nombre like 'Importadora%'),
  'precios', (select jsonb_agg(jsonb_build_object('linea_id', id, 'precio_unitario', 50)) from compras_lineas where solicitud_id = (select id from compras_solicitudes where tipo='servicio'))))->>'id';
select elegir_cotizacion_compra((select id from compras_cotizaciones))->>'estado';
