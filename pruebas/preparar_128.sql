-- Datos inventados para la prueba de pantalla del 128. Antes: reiniciar_bd.sh y preparar_fase9.sql.
\set ON_ERROR_STOP 1
-- una compra lista para recibir
set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';
select guardar_solicitud_compra('{"tipo":"repuesto","justificacion":"Prueba128UI","lineas":[{"articulo_id":"aaaaaaaa-9999-0000-0000-000000000002","cantidad":4},{"articulo_id":"aaaaaaaa-9999-0000-0000-000000000001","cantidad":1}]}')->>'numero' as sc;
\set sc '(select id from compras_solicitudes where justificacion = ''Prueba128UI'')'
select guardar_cotizacion_compra(jsonb_build_object('solicitud_id', :sc, 'proveedor_id', (select id from proveedores where nombre like 'Importadora%'), 'iva_pct', 15,
  'precios', (select jsonb_agg(jsonb_build_object('linea_id', id, 'precio_unitario', 10)) from compras_lineas where solicitud_id = :sc)))->>'subtotal';
select elegir_cotizacion_compra((select id from compras_cotizaciones where solicitud_id = :sc), null)->>'estado';
-- el controlista con permiso de OT de cuadrilla, y una OT de cuadrilla abierta por él
reset request.jwt.claim.sub;
update usuarios set permisos_extra = array_append(coalesce(permisos_extra, '{}'), 'ot_cuadrilla') where correo = 'control@taller.local' and not ('ot_cuadrilla' = any(coalesce(permisos_extra, '{}')));
select set_config('request.jwt.claim.sub', (select id::text from usuarios where correo = 'control@taller.local'), false);
select registrar_ingreso('clave', 'Celular · Android · Chrome');
select abrir_ot(jsonb_build_object('id_local', gen_random_uuid(), 'vehiculo_id', (select id from vehiculos where codigo = 'DC014'), 'lectura', 999999, 'motivo_ingreso', 'cuadrilla',
  'solicitudes', jsonb_build_array(jsonb_build_object('descripcion', 'Luces de freno no encienden', 'taller_sugerido', 'mecanica'))))->>'ot_numero';
-- un trabajo de mecánica en esa OT (para ver los cierres)
reset request.jwt.claim.sub;
insert into ot_trabajos (orden_trabajo_id, numero_linea, taller, intervencion_id, sistema_nombre, intervencion_nombre, cantidad, horas_unitarias, horas_estandar, estado, origen)
select o.id, 1, 'mecanica', (select i.id from intervenciones i join sistemas s on s.id = i.sistema_id where s.taller = 'mecanica' and i.activo limit 1), 'Sistema', 'Prueba', 1, 1, 1, 'terminado', 'preventivo'
  from ordenes_trabajo o where o.motivo_ingreso = 'cuadrilla';
select set_config('request.jwt.claim.sub', (select id::text from usuarios where correo = 'jefe@taller.local'), false);
select registrar_ingreso('clave', 'Computadora · Windows · Chrome');
