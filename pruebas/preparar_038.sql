-- Datos para probar el 038 en el navegador: una cotización de venta aceptada. Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP 1
insert into articulos (id, codigo, nombre, tipo) values ('aaaaaaaa-3838-0000-0000-000000000001', 'BOOST38', 'BOOSTER FRENO', 'CONTABLE');
insert into articulos_costos (articulo_id, costo) values ('aaaaaaaa-3838-0000-0000-000000000001', 180);
insert into clientes (id, nombre, tipo) values ('cccccccc-3838-0000-0000-000000000001', 'Empresa Uno', 'empresa');
set role authenticated;
set request.jwt.claim.sub = '99999999-9999-9999-9999-999999999999';
select guardar_cotizacion_venta(jsonb_build_object('cliente_id', 'cccccccc-3838-0000-0000-000000000001', 'vehiculo_texto', 'Camión', 'lineas',
  jsonb_build_array(jsonb_build_object('tipo','articulo','articulo_id','aaaaaaaa-3838-0000-0000-000000000001','cantidad',1))))->>'numero';
select enviar_cotizacion_venta((select id from ventas_cotizaciones));
select responder_cotizacion_venta((select id from ventas_cotizaciones), true);
