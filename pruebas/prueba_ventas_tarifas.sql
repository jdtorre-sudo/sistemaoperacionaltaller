-- Prueba: mano de obra a precio fijo por hora, tarifas por tipo de cliente y reporte de ventas (032). Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP 1
insert into articulos (id, codigo, nombre, tipo) values ('aaaaaaaa-3232-0000-0000-000000000001', 'BOOST32', 'BOOSTER FRENO', 'CONTABLE');
insert into articulos_costos (articulo_id, costo) values ('aaaaaaaa-3232-0000-0000-000000000001', 180);
insert into clientes (id, nombre, tipo) values ('cccccccc-3232-0000-0000-000000000001', 'Empresa Uno', 'empresa'), ('cccccccc-3232-0000-0000-000000000002', 'Juan Particular', 'particular');
update clientes set tarifa_id = (select id from ventas_tarifas where nombre = 'PARTICULARES') where id = 'cccccccc-3232-0000-0000-000000000002';
-- Particulares: hora a $18 y repuestos al 40 %
update ventas_tarifas set precio_hora_mecanica = 18 where nombre = 'PARTICULARES';
insert into ventas_tarifa_margenes (tarifa_id, linea_venta_id, margen_objetivo, margen_minimo)
values ((select id from ventas_tarifas where nombre = 'PARTICULARES'), (select id from lineas_venta where codigo = 'REP'), 40, 20);
set role authenticated;
set request.jwt.claim.sub = '99999999-9999-9999-9999-999999999999';
do $$ declare trab uuid := (select i.id from intervenciones i join sistemas s on s.id = i.sistema_id where s.taller = 'mecanica' and i.horas_estandar = 2 limit 1);
  r jsonb; v uuid; e jsonb; p jsonb; begin
  -- Empresa (tarifa por defecto): 2 h × $15 = $30, sin margen encima
  assert (select precio_lista from v_trabajos_venta where id = trab) = 30, 'mano de obra: 2 h × $15 = $30 (no se le sube el margen)';
  e := precios_venta('cccccccc-3232-0000-0000-000000000001', jsonb_build_array(jsonb_build_object('tipo','trabajo','id',trab), jsonb_build_object('tipo','articulo','id','aaaaaaaa-3232-0000-0000-000000000001')));
  p := precios_venta('cccccccc-3232-0000-0000-000000000002', jsonb_build_array(jsonb_build_object('tipo','trabajo','id',trab), jsonb_build_object('tipo','articulo','id','aaaaaaaa-3232-0000-0000-000000000001')));
  assert e->>'tarifa' = 'EMPRESAS' and p->>'tarifa' = 'PARTICULARES', 'cada cliente con su tarifa';
  assert (e->'items'->0->>'precio_lista')::numeric = 30 and (p->'items'->0->>'precio_lista')::numeric = 36, 'hora: $15 empresa, $18 particular';
  assert (e->'items'->1->>'precio_lista')::numeric = 257.15 and (p->'items'->1->>'precio_lista')::numeric = 300, 'repuesto: 180 ÷ 0,70 = 257,15 (general) y 180 ÷ 0,60 = 300 (particular)';
  -- Cotización de particular: se guarda con su tarifa
  r := guardar_cotizacion_venta(jsonb_build_object('cliente_id', 'cccccccc-3232-0000-0000-000000000002', 'vehiculo_texto', 'Camioneta', 'lineas', jsonb_build_array(
         jsonb_build_object('tipo','articulo','articulo_id','aaaaaaaa-3232-0000-0000-000000000001','cantidad',1),
         jsonb_build_object('tipo','trabajo','intervencion_id',trab,'cantidad',1))));
  v := (r->>'id')::uuid;
  assert (select subtotal from ventas_cotizaciones where id = v) = 336, '300 + 36 = 336';
  assert (select tarifa_id from ventas_cotizaciones where id = v) = (select id from ventas_tarifas where nombre = 'PARTICULARES'), 'la cotización guarda la tarifa';
  perform enviar_cotizacion_venta(v); perform responder_cotizacion_venta(v, true);
end $$;
-- Reporte (gerente ve costos y utilidad; ventas no)
set request.jwt.claim.sub = '88888888-8888-8888-8888-888888888888';
do $$ declare r jsonb := reporte_ventas(current_date - 30, current_date + 1); begin
  assert (r->>'ventas')::int = 1 and (r->>'venta')::numeric = 336, 'una venta de $336: ' || r::text;
  assert (r->>'horas_mo')::numeric = 2 and (r->>'precio_hora_promedio')::numeric = 18, '2 horas vendidas a $18';
  assert (r->>'costo')::numeric > 180 and (r->>'utilidad')::numeric = 336 - (r->>'costo')::numeric, 'utilidad = venta − costo';
  assert (r->'por_tarifa'->0->>'tarifa') = 'PARTICULARES', 'por tarifa';
  assert jsonb_array_length(r->'detalle') = 1 and jsonb_array_length(r->'por_linea') = 2, 'detalle y por línea';
end $$;
set request.jwt.claim.sub = '99999999-9999-9999-9999-999999999999';
do $$ declare r jsonb := reporte_ventas(current_date - 30, current_date + 1); begin
  assert r->>'utilidad' is null and r->>'costo' is null and (r->>'venta')::numeric = 336, 'Ventas ve lo vendido pero no costos ni utilidad';
end $$;
reset role;
select 'PRUEBA TARIFAS DE VENTA OK';
