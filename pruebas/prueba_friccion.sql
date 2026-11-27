-- Prueba del taller de fricción. Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP 1
insert into articulos (id, codigo, nombre, tipo) values
  ('aaaaaaaa-2727-0000-0000-000000000001', 'BANDA-ZAP', 'BANDA PARA ZAPATA 7"', 'CONTABLE'),
  ('aaaaaaaa-2727-0000-0000-000000000002', 'REMACHE', 'REMACHE DE COBRE', 'CONTABLE'),
  ('aaaaaaaa-2727-0000-0000-000000000003', 'ZAP-REC', 'ZAPATA DE FRENO RECONSTRUIDA', 'EXTRACONTABLE');
insert into articulos_costos (articulo_id, costo) values ('aaaaaaaa-2727-0000-0000-000000000001', 15), ('aaaaaaaa-2727-0000-0000-000000000002', 0.10);
insert into saldo_inicial (articulo_id, conteo_fisico) values ('aaaaaaaa-2727-0000-0000-000000000001', 20), ('aaaaaaaa-2727-0000-0000-000000000002', 500);
-- El técnico de pruebas pasa a ser el de fricción: su nómina queda sin bono (sueldo fijo)
update tecnicos set especialidad = 'friccion' where usuario_id = '22222222-2222-2222-2222-222222222222';
do $$ begin
  assert (select aplica_bono from tecnicos_nomina n join tecnicos t on t.id = n.tecnico_id where t.usuario_id = '22222222-2222-2222-2222-222222222222') = false, 'fricción = sueldo fijo';
end $$;
update friccion_trabajos set precio_nuevo = 60, articulo_reconstruido_id = 'aaaaaaaa-2727-0000-0000-000000000003' where pieza = 'ZAPATA DE FRENO' and nombre = 'REMACHADO DE BANDA';
set role authenticated;

-- ===== El supervisor manda 4 zapatas de una OT a fricción
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select abrir_ot(jsonb_build_object('id_local','27272727-0000-0000-0000-000000000001','vehiculo_id',(select id from vehiculos where codigo='DP176'),'lectura',99950,'motivo_ingreso','correctivo',
  'solicitudes','[{"descripcion":"Frenos","taller_sugerido":"mecanica"}]'::jsonb))->>'ot_numero' as ot;
select guardar_orden_friccion(jsonb_build_object('trabajo_id', (select id from friccion_trabajos where nombre = 'REMACHADO DE BANDA'), 'cantidad', 4,
  'orden_trabajo_id', (select id from ordenes_trabajo where id_local = '27272727-0000-0000-0000-000000000001'), 'descripcion', 'Zapatas traseras'))->>'numero' as fr1;
do $$ declare f record; begin
  select * into f from v_friccion_ordenes order by numero limit 1;
  assert f.numero like 'FR-%' and f.estado = 'recibido' and f.origen = 'ot' and f.vehiculo = 'DP176', 'FR creada desde la OT con la unidad';
  assert f.tecnico is not null, 'se asigna sola al técnico de fricción';
end $$;
-- Bodega manda zapatas para stock (sin OT)
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
select guardar_orden_friccion(jsonb_build_object('trabajo_id', (select id from friccion_trabajos where nombre = 'REMACHADO DE BANDA'), 'cantidad', 2))->>'numero' as fr2;
-- Bodega despacha insumos a la primera
do $$ declare v uuid := (select id from friccion_ordenes where origen = 'ot'); ok boolean := false; begin
  perform registrar_insumo_friccion(jsonb_build_object('orden_id', v, 'articulo_id', 'aaaaaaaa-2727-0000-0000-000000000001', 'cantidad', 2));
  perform registrar_insumo_friccion(jsonb_build_object('orden_id', v, 'articulo_id', 'aaaaaaaa-2727-0000-0000-000000000002', 'cantidad', 40));
  assert (select saldo from v_saldos_articulo where codigo = 'BANDA-ZAP') = 18, 'las bandas salen del kardex';
  assert (select origen from movimientos_inventario where articulo_id = 'aaaaaaaa-2727-0000-0000-000000000001' and salida > 0) = 'friccion', 'origen fricción';
  begin perform registrar_insumo_friccion(jsonb_build_object('orden_id', v, 'articulo_id', 'aaaaaaaa-2727-0000-0000-000000000001', 'cantidad', 50)); exception when others then ok := true; end;
  assert ok, 'no despacha sin saldo';
end $$;
do $$ declare ok boolean := false; begin
  begin update movimientos_inventario set salida = 1 where articulo_id = 'aaaaaaaa-2727-0000-0000-000000000001' and salida > 0; exception when others then ok := true; end;
  assert ok, 'el movimiento de fricción no se cambia desde el kardex';
end $$;

-- ===== El técnico de fricción trabaja
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
do $$ declare v uuid := (select id from friccion_ordenes where origen = 'ot'); v2 uuid := (select id from friccion_ordenes where origen = 'bodega'); ok boolean := false; begin
  assert es_tecnico_friccion() and ve_friccion(), 'el técnico de fricción entra al módulo';
  begin perform registrar_insumo_friccion(jsonb_build_object('orden_id', v, 'articulo_id', 'aaaaaaaa-2727-0000-0000-000000000001', 'cantidad', 1)); exception when others then ok := true; end;
  assert ok, 'el técnico no saca del kardex (lo despacha bodega)';
  perform avanzar_friccion(v, 'iniciar');
  perform avanzar_friccion(v, 'terminar', '{"horas_reales": "3,5"}');
  assert (select estado from friccion_ordenes where id = v) = 'terminado' and (select horas_reales from friccion_ordenes where id = v) = 3.5, 'terminada con horas reales';
  ok := false; begin perform avanzar_friccion(v, 'entregar', '{"destino":"ot"}'); exception when others then ok := true; end;
  assert ok, 'la entrega la registra bodega o los jefes';
  ok := false; begin perform avanzar_friccion(v2, 'no_reparable', '{}'); exception when others then ok := true; end;
  assert ok, 'no reparable pide motivo';
  perform avanzar_friccion(v2, 'iniciar'); perform avanzar_friccion(v2, 'terminar');
end $$;

-- ===== Bodega entrega: la de la OT a la OT; la de stock entra al kardex
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
do $$ declare v uuid := (select id from friccion_ordenes where origen = 'ot'); v2 uuid := (select id from friccion_ordenes where origen = 'bodega'); ok boolean := false; begin
  begin perform avanzar_friccion(v2, 'entregar', '{"destino":"ot"}'); exception when others then ok := true; end;
  assert ok, 'sin OT no se entrega a la OT';
  perform avanzar_friccion(v, 'entregar', '{"destino":"ot"}');
  perform avanzar_friccion(v2, 'entregar', '{"destino":"bodega"}');
  assert (select saldo from v_saldos_articulo where codigo = 'ZAP-REC') = 2, 'las 2 zapatas reconstruidas entran a bodega';
  assert (select estado from friccion_ordenes where id = v) = 'entregado', 'entregada a la OT';
  ok := false; begin perform anular_orden_friccion(v2, 'error'); exception when others then ok := true; end;
  assert ok, 'ya entró a bodega: no se anula';
end $$;

-- ===== Costos e indicadores (gerente)
set request.jwt.claim.sub = '88888888-8888-8888-8888-888888888888';
do $$ declare r jsonb := tablero_friccion(current_date - 30, current_date + 1); f record; begin
  select * into f from v_friccion_ordenes where origen = 'ot';
  assert f.costo_insumos = 34 and f.valor_nuevo = 240 and f.ahorro = 206, 'insumos 2×15 + 40×0,10 = 34; nueva 4×60 = 240; ahorro 206: ' || f.costo_insumos || ' ' || f.ahorro;
  assert (select friccion from v_ot_costos where orden_trabajo_id = f.orden_trabajo_id) = 34, 'el costo de fricción suma a la OT';
  assert (r->>'terminadas')::int = 6 and (r->>'recibidas')::int = 6, 'tablero: 6 piezas: ' || r::text;
  assert (r->>'ahorro')::numeric = 206 + 120, 'ahorro total (la de stock no gastó insumos)';
  assert (r->>'horas_estandar')::numeric = 6, '6 zapatas × 1 h';
end $$;
-- ===== Anular un insumo devuelve al kardex; el técnico normal no entra
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
select guardar_orden_friccion(jsonb_build_object('trabajo_id', (select id from friccion_trabajos where pieza = 'TAMBOR DE FRENO'), 'cantidad', 1))->>'numero' as fr3;
do $$ declare v uuid := (select f.id from friccion_ordenes f join friccion_trabajos t on t.id = f.trabajo_id where t.pieza = 'TAMBOR DE FRENO'); begin
  perform registrar_insumo_friccion(jsonb_build_object('orden_id', v, 'articulo_id', 'aaaaaaaa-2727-0000-0000-000000000001', 'cantidad', 1));
  assert (select saldo from v_saldos_articulo where codigo = 'BANDA-ZAP') = 17, 'sale 1';
  perform anular_orden_friccion(v, 'Se mandó a rectificar afuera');
  assert (select saldo from v_saldos_articulo where codigo = 'BANDA-ZAP') = 18, 'anular la orden devuelve los insumos';
end $$;
reset role;
update tecnicos set especialidad = 'mecanica' where usuario_id = '22222222-2222-2222-2222-222222222222';
set role authenticated;
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
do $$ begin
  assert not ve_friccion() and (select count(*) from v_friccion_ordenes) = 0, 'un técnico de mecánica no ve fricción';
end $$;
reset role;
select 'PRUEBA FRICCIÓN OK' as resultado;
