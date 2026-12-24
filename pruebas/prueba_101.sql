-- Prueba del 101: kardex propio de la bodega de soldadura, rol bodeguero de soldadura, transferencias de bodega matriz,
-- despachos a OT con devolución, costos de la OT, compras para soldadura y migración de la bodega anterior.
-- Antes: reiniciar_bd.sh (con el 101 en INSTALAR_TODO; o correr el 100 y el 101). Datos inventados.
\set ON_ERROR_STOP 1
insert into articulos (id, codigo, nombre, tipo) values ('aaaaaaaa-0101-0000-0000-000000000001', 'ELE-T101', 'ELECTRODO 6011 PRUEBA', 'CONTABLE'),
  ('aaaaaaaa-0101-0000-0000-000000000003', 'FIL-T101', 'FILTRO SOLO MATRIZ PRUEBA', 'CONTABLE');
insert into articulos_costos (articulo_id, costo) values ('aaaaaaaa-0101-0000-0000-000000000001', 4);
insert into saldo_inicial (articulo_id, conteo_fisico) values ('aaaaaaaa-0101-0000-0000-000000000001', 20);
insert into proveedores (id, nombre, tipo) values ('bbbbbbbb-0101-0000-0000-000000000001', 'Soldaduras Prueba', 'repuestos') on conflict do nothing;

set role authenticated;
\echo '--- 1. el bodeguero de soldadura no ve la bodega matriz, pero sí su bodega'
set request.jwt.claim.sub = '10101010-1010-1010-1010-101010101010';
select (not tiene_permiso('bodega') and tiene_permiso('bodega_soldadura') and ve_bodega_soldadura()) as ok1 \gset
\if :ok1 \else \echo 'FALLA: permisos del bodeguero de soldadura' \\ select 1/0; \endif
\set ON_ERROR_STOP 0
\echo '--- ESPERADO: no transfiere desde bodega matriz'
select transferir_a_soldadura(jsonb_build_object('articulo_id','aaaaaaaa-0101-0000-0000-000000000001','cantidad',5));
\set ON_ERROR_STOP 1

\echo '--- 2. crea artículos con códigos propios'
select (guardar_articulo_soldadura(jsonb_build_object('codigo','sol-gas-01','nombre','Gas argón cilindro','tipo','INSUMO','unidad','UND'))->>'id') as gas \gset
\set ON_ERROR_STOP 0
\echo '--- ESPERADO: código repetido'
select guardar_articulo_soldadura(jsonb_build_object('codigo','SOL-GAS-01','nombre','Otro'));
\set ON_ERROR_STOP 1
select ingresar_soldadura(jsonb_build_object('articulo_id', :'gas', 'cantidad', 2, 'costo_unitario', 50, 'observacion', 'Cilindros que ya estaban en soldadura'));
select (saldo = 2 and costo = 50) as ok2 from v_soldadura_saldos where id = :'gas' \gset
\if :ok2 \else \echo 'FALLA: ingreso manual' \\ select 1/0; \endif

\echo '--- 3. bodega matriz transfiere: sale del kardex matriz y entra como ingreso a soldadura'
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
select (transferir_a_soldadura(jsonb_build_object('articulo_id','aaaaaaaa-0101-0000-0000-000000000001','cantidad',10))->>'soldadura_articulo_id') as ele \gset
select (sum(salida) = 10) as ok3 from movimientos_inventario where articulo_id = 'aaaaaaaa-0101-0000-0000-000000000001' and origen = 'transferencia' and not anulado \gset
\if :ok3 \else \echo 'FALLA: no salió del kardex matriz' \\ select 1/0; \endif
select (codigo = 'ELE-T101' and saldo = 10 and costo is null) as ok3b from v_soldadura_saldos where id = :'ele' \gset
\if :ok3b \else \echo 'FALLA: no entró a soldadura con el código de matriz (bodega matriz no ve costos)' \\ select 1/0; \endif
set request.jwt.claim.sub = '10101010-1010-1010-1010-101010101010';
select (costo = 4) as ok3c from v_soldadura_saldos where id = :'ele' \gset
\if :ok3c \else \echo 'FALLA: no tomó el costo de bodega matriz' \\ select 1/0; \endif

\echo '--- 4. despacho a la OT con trabajo y técnico, y devolución desde la OT'
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select (abrir_ot(jsonb_build_object('id_local','dddddddd-0101-0000-0000-000000000001','vehiculo_id',(select id from vehiculos where codigo='DP176'),'lectura',999999,'motivo_ingreso','correctivo'))->>'ot_id') as ot \gset
set request.jwt.claim.sub = '10101010-1010-1010-1010-101010101010';
\set ON_ERROR_STOP 0
\echo '--- ESPERADO: no hay saldo para 50'
select despachar_soldadura(jsonb_build_object('articulo_id', :'ele', 'cantidad', 50, 'orden_trabajo_id', :'ot'));
\set ON_ERROR_STOP 1
select (despachar_soldadura(jsonb_build_object('articulo_id', :'ele', 'cantidad', 6, 'orden_trabajo_id', :'ot', 'tecnico_id', (select id from tecnicos where codigo='S01')))->>'id') as desp \gset
select devolver_soldadura_ot(jsonb_build_object('despacho_id', :'desp', 'cantidad', 2));
\set ON_ERROR_STOP 0
\echo '--- ESPERADO: no devuelve más de lo que queda en la OT'
select devolver_soldadura_ot(jsonb_build_object('despacho_id', :'desp', 'cantidad', 5));
\set ON_ERROR_STOP 1
select (saldo = 6) as ok4 from v_soldadura_saldos where id = :'ele' \gset
\if :ok4 \else \echo 'FALLA: saldo después del despacho y la devolución' \\ select 1/0; \endif
set request.jwt.claim.sub = '88888888-8888-8888-8888-888888888888';  -- gerente ve costos
select (repuestos_soldadura = 16) as ok4b from v_ot_costos where orden_trabajo_id = :'ot' \gset
\if :ok4b \else \echo 'FALLA: la OT no suma 4 electrodos × $4 de la bodega de soldadura' \\ select 1/0; \endif
set request.jwt.claim.sub = '10101010-1010-1010-1010-101010101010';
select count(*) = 2 as ok4c from v_soldadura_movimientos where orden_trabajo_id = :'ot' \gset
\if :ok4c \else \echo 'FALLA: la OT no ve sus movimientos de soldadura' \\ select 1/0; \endif

\echo '--- 5. devolver a bodega matriz y anular'
select (devolver_soldadura_a_matriz(jsonb_build_object('articulo_id', :'ele', 'cantidad', 1))->>'id') as devm \gset
\set ON_ERROR_STOP 0
\echo '--- ESPERADO: el gas no existe en bodega matriz'
select devolver_soldadura_a_matriz(jsonb_build_object('articulo_id', :'gas', 'cantidad', 1));
\echo '--- ESPERADO: no anula el despacho que tiene devolución'
select anular_movimiento_soldadura(:'desp', 'prueba');
\set ON_ERROR_STOP 1
select anular_movimiento_soldadura(:'devm', 'Se devolvió por error');
reset role;
select (select count(*) from movimientos_inventario where id = (select movimiento_matriz_id from soldadura_movimientos where id = :'devm') and anulado) = 1 as ok5 \gset
\if :ok5 \else \echo 'FALLA: al anular no se anuló la entrada en bodega matriz' \\ select 1/0; \endif
set role authenticated;

\echo '--- 6. compra para la bodega de soldadura: entra a su kardex al recibirla'
set request.jwt.claim.sub = '10101010-1010-1010-1010-101010101010';
select (guardar_solicitud_compra(jsonb_build_object('justificacion', 'Reponer gas', 'lineas', jsonb_build_array(
  jsonb_build_object('soldadura_articulo_id', :'gas', 'cantidad', 3), jsonb_build_object('descripcion', 'Careta de soldar', 'cantidad', 1))))->>'id') as sc \gset
select (bodega_destino = 'soldadura' and taller = 'soldadura') as ok6 from compras_solicitudes where id = :'sc' \gset
\if :ok6 \else \echo 'FALLA: la compra no quedó para la bodega de soldadura' \\ select 1/0; \endif
select count(*) = 1 as ok6b from v_compras where id = :'sc' \gset
\if :ok6b \else \echo 'FALLA: el bodeguero de soldadura no ve su compra' \\ select 1/0; \endif
\set ON_ERROR_STOP 0
\echo '--- ESPERADO: en compras para soldadura no se usa un artículo de matriz sin par en soldadura'
select guardar_solicitud_compra(jsonb_build_object('lineas', jsonb_build_array(jsonb_build_object('articulo_id', 'aaaaaaaa-0101-0000-0000-000000000003', 'cantidad', 1))));
\set ON_ERROR_STOP 1
set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';
select guardar_cotizacion_compra(jsonb_build_object('solicitud_id', :'sc', 'proveedor_id', 'bbbbbbbb-0101-0000-0000-000000000001', 'plazo_entrega_dias', 1,
  'precios', (select jsonb_agg(jsonb_build_object('linea_id', id, 'precio_unitario', case when soldadura_articulo_id is not null then 62 else 20 end)) from compras_lineas where solicitud_id = :'sc')));
select elegir_cotizacion_compra((select id from compras_cotizaciones where solicitud_id = :'sc'))->>'estado';
select registrar_oc_compra(:'sc', 'OC-T101', current_date, null);
set request.jwt.claim.sub = '10101010-1010-1010-1010-101010101010';
select recibir_compra(jsonb_build_object('solicitud_id', :'sc', 'documento', 'FAC-T101',
  'items', (select jsonb_agg(jsonb_build_object('linea_id', id, 'cantidad', cantidad)) from compras_lineas where solicitud_id = :'sc')))->>'estado';
select (saldo = 5 and costo = 57.2) as ok6c from v_soldadura_saldos where id = :'gas' \gset
\if :ok6c \else \echo 'FALLA: lo comprado no entró a soldadura con costo promedio (2×50 + 3×62)/5 = 57,20' \\ select 1/0; \endif
reset role;
select count(*) = 0 as ok6d from movimientos_inventario where origen = 'compra' and observacion like '%' || (select numero from compras_solicitudes where id = :'sc') || '%' \gset
\if :ok6d \else \echo 'FALLA: la compra de soldadura entró al kardex matriz' \\ select 1/0; \endif
set role authenticated;
set request.jwt.claim.sub = '10101010-1010-1010-1010-101010101010';
\set ON_ERROR_STOP 0
\echo '--- ESPERADO: lo de compras no se anula en el kardex de soldadura'
select anular_movimiento_soldadura((select id from soldadura_movimientos where origen = 'compra' limit 1), 'prueba');
\set ON_ERROR_STOP 1
select anular_recepcion_compra((select id from compras_recepciones where solicitud_id = :'sc'), 'Llegó otro gas');
select (saldo = 2) as ok6e from v_soldadura_saldos where id = :'gas' \gset
\if :ok6e \else \echo 'FALLA: al anular la recepción no salió de soldadura' \\ select 1/0; \endif

\echo '--- 7. la bodega anterior pasa como saldo inicial (con su costo) al artículo ya ligado'
reset role;
insert into articulos (id, codigo, nombre, tipo) values ('aaaaaaaa-0101-0000-0000-000000000002', 'DIS-T101', 'DISCO DE CORTE PRUEBA', 'CONTABLE');
insert into bodega_soldadura (tipo, articulo_id, cantidad, costo_unitario) values
  ('transferencia', 'aaaaaaaa-0101-0000-0000-000000000001', 7, 4), ('consumo', 'aaaaaaaa-0101-0000-0000-000000000001', 2, 4),
  ('transferencia', 'aaaaaaaa-0101-0000-0000-000000000002', 3, 2.5);
select _migrar_bodega_soldadura_anterior() = 2 as ok7 \gset
\if :ok7 \else \echo 'FALLA: no pasaron los 2 artículos con saldo' \\ select 1/0; \endif
select count(*) = 1 as ok7b from soldadura_articulos where articulo_matriz_id = 'aaaaaaaa-0101-0000-0000-000000000001' \gset
\if :ok7b \else \echo 'FALLA: duplicó el artículo de soldadura' \\ select 1/0; \endif
select (select sum(entrada) from soldadura_movimientos m join soldadura_articulos a on a.id = m.articulo_id where a.codigo = 'DIS-T101' and m.origen = 'saldo_inicial') = 3
   and (select costo from soldadura_articulos where codigo = 'DIS-T101') = 2.5 as ok7c \gset
\if :ok7c \else \echo 'FALLA: saldo inicial o costo del disco' \\ select 1/0; \endif
select _migrar_bodega_soldadura_anterior() = 0 as ok7d \gset
\if :ok7d \else \echo 'FALLA: la migración se repitió' \\ select 1/0; \endif
\echo 'OK prueba 101'
