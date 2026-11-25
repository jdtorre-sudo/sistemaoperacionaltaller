-- Prueba del módulo de compras (Fase 7). Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP 1
-- Artículo del kardex y proveedores
insert into articulos (id, codigo, nombre, tipo) values ('aaaaaaaa-7777-0000-0000-000000000001', 'FIL01', 'FILTRO DE ACEITE', 'CONTABLE');
insert into articulos_costos (articulo_id, costo) values ('aaaaaaaa-7777-0000-0000-000000000001', 10);
insert into proveedores (id, nombre, tipo) values ('bbbbbbbb-7777-0000-0000-000000000001', 'Repuestos El Sol', 'repuestos'),
  ('bbbbbbbb-7777-0000-0000-000000000002', 'Importadora Andina', 'repuestos') on conflict do nothing;

set role authenticated;
-- 1) El supervisor pide desde la OT (y la OT pasa a Esperando repuestos)
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select abrir_ot(jsonb_build_object('id_local','77777777-0000-0000-0000-000000000001','vehiculo_id',(select id from vehiculos where codigo='DP176'),
  'lectura',99100,'motivo_ingreso','correctivo','solicitudes','[{"descripcion":"Cambio de aceite","taller_sugerido":"mecanica"}]'::jsonb))->>'ot_numero';
update ordenes_trabajo set inmovilizado = true where id_local = '77777777-0000-0000-0000-000000000001';
\set ot '(select id from ordenes_trabajo where id_local=''77777777-0000-0000-0000-000000000001'')'
select guardar_solicitud_compra(jsonb_build_object('orden_trabajo_id', :ot, 'tipo', 'repuesto', 'justificacion', 'No hay filtros en bodega', 'esperando_repuestos', true,
  'lineas', jsonb_build_array(jsonb_build_object('articulo_id', 'aaaaaaaa-7777-0000-0000-000000000001', 'cantidad', 4),
                              jsonb_build_object('descripcion', 'Servicio de torno', 'cantidad', 1, 'unidad', 'SERV'))))->>'numero' as sc1;
\set sc '(select id from compras_solicitudes where orden_trabajo_id=(select id from ordenes_trabajo where id_local=''77777777-0000-0000-0000-000000000001''))'
do $$ begin
  assert (select estado from ordenes_trabajo where id_local = '77777777-0000-0000-0000-000000000001') = 'esperando_repuestos', 'la OT espera repuestos';
  assert (select prioridad from compras_solicitudes where numero like 'SC-%' limit 1) = 'alta', 'vehículo inmovilizado → prioridad alta';
end $$;

-- 2) Compras cotiza con dos proveedores
set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';
select guardar_cotizacion_compra(jsonb_build_object('solicitud_id', :sc, 'proveedor_id', 'bbbbbbbb-7777-0000-0000-000000000001', 'plazo_entrega_dias', 2,
  'precios', (select jsonb_agg(jsonb_build_object('linea_id', id, 'precio_unitario', case when articulo_id is not null then 12 else 300 end)) from compras_lineas where solicitud_id = :sc)))->>'subtotal';
select guardar_cotizacion_compra(jsonb_build_object('solicitud_id', :sc, 'proveedor_id', 'bbbbbbbb-7777-0000-0000-000000000002', 'plazo_entrega_dias', 5,
  'precios', (select jsonb_agg(jsonb_build_object('linea_id', id, 'precio_unitario', case when articulo_id is not null then 11 else 320 end)) from compras_lineas where solicitud_id = :sc)))->>'subtotal';
-- 3) Total con IVA 15 %: 348 × 1,15 = 400,20 → lo aprueba compras (≤ 500)
select elegir_cotizacion_compra((select id from compras_cotizaciones where proveedor_id = 'bbbbbbbb-7777-0000-0000-000000000001'))->>'estado' as estado;
do $$ begin
  assert (select estado || '|' || aprobado_nivel || '|' || monto_aprobado from compras_solicitudes where numero like 'SC-%' order by numero limit 1) = 'aprobado|compras|400.20', 'aprobada por compras: 400,20';
end $$;
-- 4) Recibir sin OC: no se puede
do $$ declare ok boolean := false; begin
  begin perform recibir_compra(jsonb_build_object('solicitud_id', (select id from compras_solicitudes order by numero limit 1), 'items', '[]'::jsonb)); exception when others then ok := true; end;
  assert ok, 'sin OC de Alpwin no se recibe';
end $$;
select registrar_oc_compra(:sc, 'OC-ALP-5521', current_date, null);
do $$ begin
  assert (select estado from compras_solicitudes order by numero limit 1) = 'ordenado', 'con OC → ordenado';
  assert (select fecha_entrega_estimada from compras_solicitudes order by numero limit 1) = current_date + 2, 'entrega estimada = OC + plazo de la cotización';
end $$;

-- 5) Bodega recibe 3 de 4 filtros (parcial) → entrada al kardex
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
select recibir_compra(jsonb_build_object('solicitud_id', :sc, 'documento', 'FAC-001-123', 'e2', 'E2-900',
  'items', jsonb_build_array(jsonb_build_object('linea_id', (select id from compras_lineas where solicitud_id = :sc and articulo_id is not null), 'cantidad', 3)))) ->> 'estado';
do $$ begin
  assert (select estado from compras_solicitudes order by numero limit 1) = 'recibido_parcial', 'recepción parcial';
  assert (select entrada from movimientos_inventario where origen = 'compra' and not anulado) = 3, 'entrada de 3 en el kardex';
  assert (select proveedor || '|' || factura || '|' || e2 from movimientos_inventario where origen = 'compra') = 'Repuestos El Sol|FAC-001-123|E2-900', 'con proveedor, factura y E2';
end $$;
-- Nadie cambia a mano una entrada que vino de compras
do $$ declare ok boolean := false; begin
  begin update movimientos_inventario set entrada = 10 where origen = 'compra'; exception when others then ok := true; end;
  assert ok, 'la entrada de compra no se edita en el kardex';
  ok := false;
  begin perform recibir_compra(jsonb_build_object('solicitud_id', (select id from compras_solicitudes order by numero limit 1),
          'items', jsonb_build_array(jsonb_build_object('linea_id', (select id from compras_lineas where articulo_id is not null limit 1), 'cantidad', 5)))); exception when others then ok := true; end;
  assert ok, 'no se recibe más de lo pendiente';
end $$;
-- Recibe lo que falta
select recibir_compra(jsonb_build_object('solicitud_id', :sc, 'documento', 'FAC-001-123',
  'items', (select jsonb_agg(jsonb_build_object('linea_id', linea_id, 'cantidad', pendiente)) from (select id as linea_id, pendiente from v_compras_lineas where solicitud_id = :sc) x))) ->> 'estado';

-- 6) Compras registra la factura (supera lo aprobado → aviso)
set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';
select registrar_factura_compra(:sc, 'FAC-001-123', current_date, 460) ->> 'aviso' as aviso;
do $$ begin
  assert (select estado from compras_solicitudes order by numero limit 1) = 'facturado', 'recibida completa + factura → facturado';
  assert (select count(*) from movimientos_inventario where origen = 'compra' and not anulado) = 1 + 1, 'dos entradas (parcial y resto)';
end $$;

-- 7) Compra grande: compras propone, el jefe aprueba
select guardar_solicitud_compra(jsonb_build_object('tipo', 'herramienta', 'justificacion', 'Equipo de soldadura',
  'lineas', jsonb_build_array(jsonb_build_object('descripcion', 'Soldadora MIG 250A', 'cantidad', 1))))->>'numero';
\set sc2 '(select id from compras_solicitudes where tipo=''herramienta'')'
select guardar_cotizacion_compra(jsonb_build_object('solicitud_id', :sc2, 'proveedor_id', 'bbbbbbbb-7777-0000-0000-000000000002',
  'precios', (select jsonb_agg(jsonb_build_object('linea_id', id, 'precio_unitario', 1200)) from compras_lineas where solicitud_id = :sc2)))->>'subtotal';
select elegir_cotizacion_compra((select id from compras_cotizaciones where solicitud_id = :sc2))->>'estado' as estado;
do $$ declare ok boolean := false; begin
  assert (select estado from compras_solicitudes where tipo = 'herramienta') = 'por_aprobar', 'más de $500 → por aprobar';
  begin perform resolver_aprobacion_compra((select id from compras_solicitudes where tipo = 'herramienta'), true); exception when others then ok := true; end;
  assert ok, 'compras no se aprueba a sí misma por encima del límite';
end $$;
-- El supervisor ya no aprueba por encima del límite: solo el maestro
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
do $$ declare ok boolean := false; begin
  begin perform resolver_aprobacion_compra((select id from compras_solicitudes where tipo = 'herramienta'), true); exception when others then ok := true; end;
  assert ok, 'el supervisor no aprueba compras de más de $500';
  ok := false;
  begin perform elegir_cotizacion_compra((select id from compras_cotizaciones where total > 500 limit 1)); exception when others then ok := true; end;
  assert ok, 'ni las aprueba eligiendo la cotización';
end $$;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select resolver_aprobacion_compra(:sc2, true, 'Ok, hace falta');
do $$ begin
  assert (select estado || '|' || aprobado_nivel from compras_solicitudes where tipo = 'herramienta') = 'aprobado|maestro', 'aprobada por el maestro';
end $$;

-- 8) Indicadores y permisos
set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';
do $$ declare t jsonb := tablero_compras(current_date - 30, current_date); begin
  assert (t->>'aprobadas')::int = 2, 'dos compras aprobadas en el período';
  assert (t->>'ahorro')::numeric = 18.40, 'ahorro frente a la más cara: 418,60 − 400,20';
  assert (t->>'gasto')::numeric = 460 + 1380, 'gasto = factura + aprobado';
end $$;
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
do $$ begin
  assert (select count(*) from compras_cotizaciones) = 0, 'bodega no ve precios de cotizaciones';
  assert (select count(*) from v_compras where monto_aprobado is not null) = 0, 'ni montos';
  assert (select count(*) from v_compras) = 2, 'pero sí las solicitudes';
end $$;
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
do $$ declare ok boolean := false; begin
  assert (select count(*) from v_compras) = 0, 'el técnico no ve compras';
  begin perform guardar_solicitud_compra('{"lineas":[{"descripcion":"x","cantidad":1}]}'); exception when others then ok := true; end;
  assert ok, 'ni pide compras';
end $$;
-- 9) Anular la recepción devuelve el kardex
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
select anular_recepcion_compra((select id from compras_recepciones order by creado_en desc limit 1), 'Llegó dañado');
do $$ begin
  assert (select count(*) from movimientos_inventario where origen = 'compra' and not anulado) = 1, 'la entrada de esa recepción quedó anulada';
  assert (select estado from compras_solicitudes order by numero limit 1) = 'recibido_parcial', 'vuelve a recibido parcial';
  raise notice 'Compras: TODO OK';
end $$;
