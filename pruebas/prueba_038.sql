-- Prueba del 038: el maestro edita una cotización de venta ya aceptada (con motivo e historial); ventas no puede.
-- Antes: reiniciar_bd.sh.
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
do $$ declare ok boolean := false; begin
  begin perform guardar_cotizacion_venta(jsonb_build_object('id', (select id from ventas_cotizaciones), 'cliente_id', 'cccccccc-3838-0000-0000-000000000001', 'vehiculo_texto', 'Camión', 'motivo_edicion', 'Cambio',
          'lineas', jsonb_build_array(jsonb_build_object('tipo','articulo','articulo_id','aaaaaaaa-3838-0000-0000-000000000001','cantidad',2)))); exception when others then ok := true; end;
  assert ok, 'ventas no edita una cotización aceptada';
end $$;
-- El maestro la edita
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
do $$ declare ok boolean := false; t numeric := (select total from ventas_cotizaciones); r jsonb; begin
  begin perform guardar_cotizacion_venta(jsonb_build_object('id', (select id from ventas_cotizaciones), 'cliente_id', 'cccccccc-3838-0000-0000-000000000001', 'vehiculo_texto', 'Camión',
          'lineas', jsonb_build_array(jsonb_build_object('tipo','articulo','articulo_id','aaaaaaaa-3838-0000-0000-000000000001','cantidad',2)))); exception when others then ok := true; end;
  assert ok, 'sin motivo no se edita';
  r := guardar_cotizacion_venta(jsonb_build_object('id', (select id from ventas_cotizaciones), 'cliente_id', 'cccccccc-3838-0000-0000-000000000001', 'vehiculo_texto', 'Camión', 'motivo_edicion', 'El cliente pidió 2 unidades',
          'lineas', jsonb_build_array(jsonb_build_object('tipo','articulo','articulo_id','aaaaaaaa-3838-0000-0000-000000000001','cantidad',2))));
  assert (r->>'editada')::boolean, 'editada';
  assert (select estado from ventas_cotizaciones) = 'aceptada', 'sigue aceptada';
  assert (select total from ventas_cotizaciones) > t * 1.9, 'el total se recalcula (dos unidades)';
  assert (select count(*) from ventas_cotizacion_lineas where anulado) = 1, 'la línea anterior queda anulada (no borrada)';
  assert (select motivo || '|' || total_antes || '|' || total_despues from v_ventas_ediciones) = 'El cliente pidió 2 unidades|' || t || '|' || (select total from ventas_cotizaciones), 'queda en el historial';
end $$;
-- Finalizada: ya no se edita
select registrar_factura_venta((select id from ventas_cotizaciones), 'FAC-1', current_date, null);
select finalizar_venta((select id from ventas_cotizaciones), 'GUIA-38', null, 'Venta reportada GUIA-38');
do $$ declare ok boolean := false; begin
  begin perform guardar_cotizacion_venta(jsonb_build_object('id', (select id from ventas_cotizaciones), 'cliente_id', 'cccccccc-3838-0000-0000-000000000001', 'vehiculo_texto', 'Camión', 'motivo_edicion', 'Otro cambio',
          'lineas', jsonb_build_array(jsonb_build_object('tipo','articulo','articulo_id','aaaaaaaa-3838-0000-0000-000000000001','cantidad',3)))); exception when others then ok := true; end;
  assert ok, 'finalizada: ni el maestro la edita';
end $$;
reset role;
select 'PRUEBA 038 OK';
