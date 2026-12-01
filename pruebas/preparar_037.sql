-- Datos para probar el 037 en el navegador: una solicitud con dos cotizaciones. Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP 1
\i pruebas/preparar_fase9.sql
set role authenticated;
set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';
select guardar_solicitud_compra('{"tipo":"repuesto","justificacion":"Stock","lineas":[{"articulo_id":"aaaaaaaa-9999-0000-0000-000000000002","cantidad":4},{"articulo_id":"aaaaaaaa-9999-0000-0000-000000000001","cantidad":1}]}')->>'numero' as sc;
\set sc '(select id from compras_solicitudes where justificacion = ''Stock'')'
\set fil '(select id from compras_lineas where solicitud_id = (select id from compras_solicitudes where justificacion = ''Stock'') and articulo_id = ''aaaaaaaa-9999-0000-0000-000000000002'')'
\set alt '(select id from compras_lineas where solicitud_id = (select id from compras_solicitudes where justificacion = ''Stock'') and articulo_id = ''aaaaaaaa-9999-0000-0000-000000000001'')'
select guardar_cotizacion_compra(jsonb_build_object('solicitud_id', :sc, 'proveedor_id', (select id from proveedores where nombre like 'Importadora%'), 'iva_pct', 15,
  'precios', jsonb_build_array(jsonb_build_object('linea_id', :fil, 'precio_unitario', 10), jsonb_build_object('linea_id', :alt, 'precio_unitario', 300))))->>'subtotal';
select guardar_cotizacion_compra(jsonb_build_object('solicitud_id', :sc, 'proveedor_id', (select id from proveedores where nombre like 'Rectificadora%'), 'iva_pct', 15,
  'precios', jsonb_build_array(jsonb_build_object('linea_id', :fil, 'precio_unitario', 8), jsonb_build_object('linea_id', :alt, 'precio_unitario', 320))))->>'subtotal';
