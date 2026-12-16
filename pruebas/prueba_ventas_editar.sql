-- Prueba: editar una cotización de venta (agregar un trabajo) anula las líneas anteriores en vez de borrarlas. Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP 1
insert into articulos (id, codigo, nombre, tipo) values ('aaaaaaaa-3030-0000-0000-000000000001', 'BOOST', 'BOOSTER FRENO', 'CONTABLE');
insert into articulos_costos (articulo_id, costo) values ('aaaaaaaa-3030-0000-0000-000000000001', 180);
update configuracion set valor = '20' where clave = 'venta_costo_hora_mecanica';
insert into clientes (id, nombre, tipo) values ('cccccccc-3030-0000-0000-000000000001', 'Cliente Editar', 'particular');
set role authenticated;
set request.jwt.claim.sub = '99999999-9999-9999-9999-999999999999';
do $$ declare r jsonb; v uuid; t1 numeric; t2 numeric;
  trab uuid := (select i.id from intervenciones i join sistemas s on s.id = i.sistema_id where s.taller = 'mecanica' and i.horas_estandar > 0 limit 1);
begin
  r := guardar_cotizacion_venta(jsonb_build_object('cliente_id', 'cccccccc-3030-0000-0000-000000000001', 'vehiculo_texto', 'Camión del cliente', 'lineas', jsonb_build_array(
         jsonb_build_object('tipo', 'articulo', 'articulo_id', 'aaaaaaaa-3030-0000-0000-000000000001', 'cantidad', 2, 'descuento_pct', 5))));
  v := (r->>'id')::uuid; t1 := (r->>'total')::numeric;
  -- editar: mismas líneas + un trabajo del catálogo
  r := guardar_cotizacion_venta(jsonb_build_object('id', v, 'cliente_id', 'cccccccc-3030-0000-0000-000000000001', 'vehiculo_texto', 'Camión del cliente', 'lineas', jsonb_build_array(
         jsonb_build_object('tipo', 'articulo', 'articulo_id', 'aaaaaaaa-3030-0000-0000-000000000001', 'cantidad', 2, 'descuento_pct', 5),
         jsonb_build_object('tipo', 'trabajo', 'intervencion_id', trab, 'cantidad', 1))));
  t2 := (r->>'total')::numeric;
  assert (select count(*) from v_ventas_lineas where cotizacion_id = v) = 2, 'se ven solo las 2 líneas vigentes';
  assert t2 > t1, 'el total sube con el trabajo agregado';
  assert (select subtotal from ventas_cotizaciones where id = v) = (select sum(subtotal) from v_ventas_lineas where cotizacion_id = v), 'el subtotal es la suma de las líneas vigentes';
  -- editar de nuevo quitando el repuesto
  perform guardar_cotizacion_venta(jsonb_build_object('id', v, 'cliente_id', 'cccccccc-3030-0000-0000-000000000001', 'vehiculo_texto', 'Camión del cliente', 'lineas', jsonb_build_array(
         jsonb_build_object('tipo', 'trabajo', 'intervencion_id', trab, 'cantidad', 1))));
  assert (select count(*) from v_ventas_lineas where cotizacion_id = v) = 1, 'quitar una línea funciona';
end $$;
reset role;
do $$ begin assert (select count(*) from ventas_cotizacion_lineas where anulado) = 3, 'las anteriores quedan anuladas (historial), no borradas'; end $$;
select 'PRUEBA EDITAR COTIZACIÓN OK';

-- ===== Finalizar con la guía de Syscompsa y el correo de reporte (031)
set role authenticated;
set request.jwt.claim.sub = '99999999-9999-9999-9999-999999999999';
do $$ declare v uuid := (select id from ventas_cotizaciones limit 1); ok boolean := false; begin
  begin perform finalizar_venta(v, 'G-001', null, 'Asunto'); exception when others then ok := true; end;
  assert ok, 'no se finaliza una cotización que el cliente no aceptó';
  perform enviar_cotizacion_venta(v); perform responder_cotizacion_venta(v, true);
  ok := false; begin perform finalizar_venta(v, '', null, 'Asunto'); exception when others then ok := true; end;
  assert ok, 'la guía es obligatoria';
  ok := false; begin perform finalizar_venta(v, 'G-001', 'no-es-correo', 'Asunto'); exception when others then ok := true; end;
  assert ok, 'correo no válido';
  perform finalizar_venta(v, ' G-001 ', 'Contabilidad@Empresa.com', 'Venta G-001');
  assert (select estado = 'finalizada' and guia_syscompsa = 'G-001' and correo_descuento = 'contabilidad@empresa.com' and finalizada_por is not null from v_ventas_cotizaciones where id = v), 'finalizada con guía y correo';
  ok := false; begin perform anular_cotizacion_venta(v, 'error'); exception when others then ok := true; end;
  assert ok, 'una venta finalizada no se anula';
end $$;
reset role;
select 'PRUEBA FINALIZAR VENTA OK';
