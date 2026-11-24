-- Prueba de la entrega 3c: conteos con aprobación, comparación mensual, kardex del sistema,
-- ajuste al físico, cierre de mes, costos de la OT, compras y Hunter.
-- Ejecutar sobre una base recién creada con datos de ejemplo y usuarios_prueba.sql.
\set ON_ERROR_STOP 1
insert into articulos (id, codigo, nombre, tipo) values
  ('bbbbbbbb-0000-0000-0000-000000000001', 'FLT-ACE-1', 'FILTRO ACEITE MOTOR', 'CONTABLE'),
  ('bbbbbbbb-0000-0000-0000-000000000002', null, 'GUAIPE', 'EXTRACONTABLE');
insert into articulos_costos (articulo_id, costo) values ('bbbbbbbb-0000-0000-0000-000000000001', 10), ('bbbbbbbb-0000-0000-0000-000000000002', 0);
insert into saldo_inicial (articulo_id, conteo_fisico) values ('bbbbbbbb-0000-0000-0000-000000000001', 20), ('bbbbbbbb-0000-0000-0000-000000000002', 50);
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';   -- maestro define la clave
select fijar_clave_aprobacion('4321');

-- ===== Hoja de conteo a ciegas
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';   -- bodega
select crear_toma(jsonb_build_object('nombre','Conteo prueba','ciego',true,
  'articulos', jsonb_build_array('bbbbbbbb-0000-0000-0000-000000000001','bbbbbbbb-0000-0000-0000-000000000002'))) as toma \gset
select id as l1 from v_conteo_lineas where toma_id=:'toma' and codigo='FLT-ACE-1' \gset
select id as l2 from v_conteo_lineas where toma_id=:'toma' and nombre='GUAIPE' \gset
select registrar_conteo_toma(:'l1', 18, 'faltan 2');
select registrar_conteo_toma(:'l2', 50, null);
\echo '--- a ciegas: mientras se cuenta no se ve el saldo del kardex (vacío)'
select nombre, fisico, calculado from v_conteo_lineas where toma_id=:'toma' order by nombre;
select cambiar_estado_toma(:'toma', 'POR APROBAR');
\echo '--- ESPERADO: bodega sin permiso aprobar_ajustes no aprueba'
\set ON_ERROR_STOP 0
select aprobar_toma(:'toma', '4321');
\set ON_ERROR_STOP 1
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
\echo '--- ESPERADO: clave incorrecta'
\set ON_ERROR_STOP 0
select aprobar_toma(:'toma', '0000');
\set ON_ERROR_STOP 1
select aprobar_toma(:'toma', '4321') as ajustes_1;
select saldo as saldo_18 from v_saldos_articulo where id='bbbbbbbb-0000-0000-0000-000000000001';
\echo '--- ESPERADO: el ajuste no se modifica sin clave'
\set ON_ERROR_STOP 0
update movimientos_inventario set salida = 5 where ajuste = 'CONTEO';
\set ON_ERROR_STOP 1

-- ===== Comparación mensual del mes actual
select to_char(current_date, 'YYYY-MM') as mes \gset
select cargar_saldos_sistema(jsonb_build_object('mes',:'mes','corte',current_date,'costos',true,'saldos',true,'crear',true,'ceros',true,
  'filas', jsonb_build_array(jsonb_build_object('cod','FLT-ACE-1','saldo',17,'costo',12),
                             jsonb_build_object('cod','NUEVO-COD','saldo',3,'costo',5,'nombre','ARTICULO NUEVO DEL SISTEMA')))) as carga;
select a.codigo, c.costo, c.costo_fuente from articulos a join articulos_costos c on c.articulo_id=a.id where a.codigo in ('FLT-ACE-1','NUEVO-COD') order by 1;
-- Costo muy distinto (posible cambio de unidad) no se aplica
select cargar_saldos_sistema(jsonb_build_object('mes',:'mes','costos',true,'saldos',false,'filas', jsonb_build_array(jsonb_build_object('cod','FLT-ACE-1','costo',500))))->'revisar' as revisar;
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
update inv_conteos_mes set fisico = 16, observacion = 'conteo fin de mes' where mes=:'mes' and articulo_id='bbbbbbbb-0000-0000-0000-000000000001';
insert into inv_conteos_mes (mes, articulo_id, fisico) values (:'mes', 'bbbbbbbb-0000-0000-0000-000000000002', 47);
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select ajustar_kardex_mes(:'mes', '4321') as ajustes_2;
select ajustar_kardex_mes(:'mes', '4321') as reemplaza_2;
select codigo, saldo from v_saldos_articulo where id in ('bbbbbbbb-0000-0000-0000-000000000001','bbbbbbbb-0000-0000-0000-000000000002') order by 1 nulls last;
select count(*) as ajustes_cierre_vivos from movimientos_inventario where ajuste_mes=:'mes' and not anulado;

-- ===== Costos de la OT: se recalculan al cargar el kardex del sistema del mes
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select abrir_ot(jsonb_build_object('id_local','ffffffff-0000-0000-0000-000000000001','vehiculo_id',(select id from vehiculos where codigo='DP176'),
  'lectura',98800,'motivo_ingreso','preventivo'))->>'ot_numero' as ot;
select id as ot from ordenes_trabajo where id_local='ffffffff-0000-0000-0000-000000000001' \gset
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
select despachar_repuesto(jsonb_build_object('orden_trabajo_id',:'ot','articulo_id','bbbbbbbb-0000-0000-0000-000000000001','cantidad',2,
  'tecnico_id',(select id from tecnicos where codigo='M01'),'taller','mecanica'))->>'saldo' as saldo_14;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select costo_unitario as costo_12 from v_ot_repuestos where orden_trabajo_id=:'ot';
select cargar_saldos_sistema(jsonb_build_object('mes',:'mes','costos',true,'saldos',false,'filas', jsonb_build_array(jsonb_build_object('cod','FLT-ACE-1','costo',13))))->>'ot_recalculadas' as ot_recalculadas_1;
select costo_unitario as costo_13, costo_total as total_26 from v_ot_repuestos where orden_trabajo_id=:'ot';

-- ===== Cierre del mes
select cerrar_mes(:'mes', '4321', '{"C":{}}'::jsonb);
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
\echo '--- ESPERADO: mes cerrado no admite movimientos'
\set ON_ERROR_STOP 0
insert into movimientos_inventario (fecha, articulo_id, entrada) values (current_date, 'bbbbbbbb-0000-0000-0000-000000000002', 1);
\echo '--- ESPERADO: mes cerrado no admite despachos a la OT'
select despachar_repuesto(jsonb_build_object('orden_trabajo_id',:'ot','articulo_id','bbbbbbbb-0000-0000-0000-000000000002','cantidad',1,
  'tecnico_id',(select id from tecnicos where codigo='M01'),'taller','mecanica'));
\echo '--- ESPERADO: mes cerrado no admite cambios de conteo'
update inv_conteos_mes set fisico = 1 where mes=:'mes';
\set ON_ERROR_STOP 1
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
\echo '--- costo de la OT queda fijo con el mes cerrado (sigue 13)'
select cargar_saldos_sistema(jsonb_build_object('mes',:'mes','costos',true,'saldos',false,'filas', jsonb_build_array(jsonb_build_object('cod','FLT-ACE-1','costo',14))))->>'ot_recalculadas' as ot_recalculadas_0;
select costo_unitario as sigue_13 from v_ot_repuestos where orden_trabajo_id=:'ot';
select reabrir_mes(:'mes', '4321');
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
insert into movimientos_inventario (fecha, articulo_id, entrada) values (current_date, 'bbbbbbbb-0000-0000-0000-000000000002', 1);
select 'reabierto: movimiento registrado' as ok;

-- ===== Compras, herramientas, pérdidas, cambios y Hunter (bodega)
insert into compras (fecha_solicitud, rubro, cantidad, destino, solicitante, proveedor1, precio1) values (current_date, 'FILTRO ACEITE MOTOR', 4, 'STOCK', 'BODEGA', 'PROV A', 9.5);
insert into herramientas_prestamos (herramienta, tecnico) values ('LLAVE DE IMPACTO', 'M01');
insert into perdidas_insumos (unidad, chofer, insumo) values ('DP176', 'JUAN', 'EXTINTOR');
insert into cambios_componentes (movil, sistema, fecha, km, origen) values ('DP176', 'aceite', current_date, 98800, 'Manual');
select cargar_recorrido('{"dias":[{"f":"2026-11-20","km":{"DP176":120}},{"f":"2026-11-21","km":{"DP176":95}}]}'::jsonb);
select cargar_recorrido('{"dias":[{"f":"2026-11-21","km":{"DC1":200}}]}'::jsonb)->>'dias' as fusiona;
select km from recorrido_hunter where fecha='2026-11-21';
\echo '--- ESPERADO: el técnico no ve compras'
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
select count(*) as compras_0 from compras;
\echo '--- ESPERADO: el técnico no registra compras'
\set ON_ERROR_STOP 0
insert into compras (rubro) values ('X');
\set ON_ERROR_STOP 1
