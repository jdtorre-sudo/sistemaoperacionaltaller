-- Prueba de la entrega 3b: repuestos en la OT (segmento 6) y salida automática en el kardex.
-- Ejecutar sobre una base recién creada con datos de ejemplo y usuarios_prueba.sql.
-- Los ESPERADO deben dar error (o el valor indicado).
\set ON_ERROR_STOP 1
-- Artículos de prueba (como si vinieran del kardex)
insert into articulos (id, codigo, nombre, tipo) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'KIT-EMB-1', 'KIT DE EMBRAGUE CAMION', 'CONTABLE'),
  ('aaaaaaaa-0000-0000-0000-000000000002', null, 'TRAPO INDUSTRIAL', 'EXTRACONTABLE');
insert into articulos_costos (articulo_id, costo) values ('aaaaaaaa-0000-0000-0000-000000000001', 250.5), ('aaaaaaaa-0000-0000-0000-000000000002', 0);
insert into saldo_inicial (articulo_id, conteo_fisico) values ('aaaaaaaa-0000-0000-0000-000000000001', 3), ('aaaaaaaa-0000-0000-0000-000000000002', 10);
-- Desde la Fase 9 las correcciones de bodega se aprueban; aquí bodega tiene el permiso para probar el flujo directo (la aprobación se prueba en prueba_fase9.sql).
update usuarios set permisos_extra = array['aprobar_cambios_bodega'] where correo = 'bodega@taller.local';

set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';  -- supervisor abre la OT con un trabajo
select abrir_ot(jsonb_build_object('id_local','dddddddd-0000-0000-0000-000000000001',
  'vehiculo_id',(select id from vehiculos where codigo='DP176'),'lectura',98600,'motivo_ingreso','correctivo',
  'solicitudes','[{"descripcion":"Patina el embrague","taller_sugerido":"mecanica"}]'::jsonb))->>'ot_numero' as ot_numero;
select id as ot from ordenes_trabajo where id_local='dddddddd-0000-0000-0000-000000000001' \gset
select guardar_trabajo(jsonb_build_object('orden_trabajo_id',:'ot',
  'intervencion_id',(select id from intervenciones where nombre like 'CAMBIO DE KIT DE EMBRAGUE%' limit 1),
  'cantidad',1,'origen','chofer','solicitud_id',(select id from ot_solicitudes where orden_trabajo_id=:'ot' and numero_linea=1),
  'tecnicos',jsonb_build_array(jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='M01')))))->>'horas_estandar' as horas;
select id as trabajo from ot_trabajos where orden_trabajo_id=:'ot' \gset

\echo '--- ESPERADO: el supervisor (sin permiso bodega) no despacha'
\set ON_ERROR_STOP 0
select despachar_repuesto(jsonb_build_object('orden_trabajo_id',:'ot','articulo_id','aaaaaaaa-0000-0000-0000-000000000001','cantidad',1,
  'tecnico_id',(select id from tecnicos where codigo='M01'),'trabajo_id',:'trabajo'));
\set ON_ERROR_STOP 1

set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';  -- bodega
\echo '--- ESPERADO: falta el técnico que retira'
\set ON_ERROR_STOP 0
select despachar_repuesto(jsonb_build_object('orden_trabajo_id',:'ot','articulo_id','aaaaaaaa-0000-0000-0000-000000000001','cantidad',1,'trabajo_id',:'trabajo'));
\echo '--- ESPERADO: sin trabajo ni taller'
select despachar_repuesto(jsonb_build_object('orden_trabajo_id',:'ot','articulo_id','aaaaaaaa-0000-0000-0000-000000000001','cantidad',1,
  'tecnico_id',(select id from tecnicos where codigo='M01')));
\set ON_ERROR_STOP 1
-- Línea 1: kit de embrague al trabajo (mecánica), con el dato de componente
select despachar_repuesto(jsonb_build_object('orden_trabajo_id',:'ot','articulo_id','aaaaaaaa-0000-0000-0000-000000000001','cantidad',2,
  'tecnico_id',(select id from tecnicos where codigo='M01'),'trabajo_id',:'trabajo','kit_embrague','COMPLETO'))->>'saldo' as saldo_kit_1;
-- Línea 2: trapo sin trabajo, a soldadura
select despachar_repuesto(jsonb_build_object('orden_trabajo_id',:'ot','articulo_id','aaaaaaaa-0000-0000-0000-000000000002','cantidad',4,
  'tecnico_id',(select id from tecnicos where codigo='S01'),'taller','soldadura'))->>'saldo' as saldo_trapo_6;
-- La salida del kardex lleva OT, móvil, km y queda sin S3
select m.origen, m.ot_referencia like 'OT-%' as con_ot, m.movil, m.km, m.salida, m.kit_embrague, m.s3 is null as sin_s3, m.observacion
  from movimientos_inventario m where m.orden_trabajo_id = :'ot' order by m.creado_en;
\echo '--- bodega sin ver_costos: costo vacío'
select numero_linea, articulo, neto, taller, tecnico_codigo, costo_total from v_ot_repuestos where orden_trabajo_id=:'ot' order by 1;

select id as l1 from v_ot_repuestos where orden_trabajo_id=:'ot' and numero_linea=1 \gset
select id as l2 from v_ot_repuestos where orden_trabajo_id=:'ot' and numero_linea=2 \gset
-- Corregir cantidad: misma salida
select editar_repuesto(:'l1', jsonb_build_object('cantidad',3,'trabajo_id',:'trabajo','kit_embrague','COMPLETO'))->>'saldo' as saldo_kit_0;
select count(*) as salidas_kit_1, sum(salida) as salida_3 from movimientos_inventario where orden_trabajo_id=:'ot' and articulo_id='aaaaaaaa-0000-0000-0000-000000000001' and not anulado;
\echo '--- ESPERADO: el despacho no se cambia desde Movimientos'
\set ON_ERROR_STOP 0
update movimientos_inventario set salida = 1 where id = (select movimiento_id from v_ot_repuestos where id=:'l1');
\echo '--- ESPERADO: no se crea un movimiento con origen OT a mano'
insert into movimientos_inventario (fecha, articulo_id, salida, origen, observacion) values (current_date,'aaaaaaaa-0000-0000-0000-000000000002',1,'ot','x');
\set ON_ERROR_STOP 1
-- Sí se completa el S3 desde Movimientos
update movimientos_inventario set s3 = '12345' where id = (select movimiento_id from v_ot_repuestos where id=:'l1');
select s3 from v_ot_repuestos where id=:'l1';
-- Devolución parcial: entrada enlazada a la OT
select devolver_repuesto(:'l1', 1, 'Sobró uno')->>'saldo' as saldo_kit_1_tras_devolucion;
select neto as neto_2, devuelto from v_ot_repuestos where id=:'l1';
\echo '--- ESPERADO: devolver más de lo despachado'
\set ON_ERROR_STOP 0
select devolver_repuesto(:'l1', 5, 'Demasiado');
\echo '--- ESPERADO: bajar la cantidad por debajo de lo devuelto'
select editar_repuesto(:'l1', jsonb_build_object('cantidad',0.5,'trabajo_id',:'trabajo'));
\set ON_ERROR_STOP 1
-- Anular la línea 2: su salida queda anulada y el saldo vuelve
select anular_repuesto(:'l2', 'Se registró en la OT equivocada');
select saldo as saldo_trapo_10 from v_saldos_articulo where id='aaaaaaaa-0000-0000-0000-000000000002';

-- Maestro (ver_costos): costo de contables = neto × costo; extracontables sin costo
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select numero_linea, tipo, neto, costo_unitario, costo_total, anulado from v_ot_repuestos where orden_trabajo_id=:'ot' order by 1;
\echo '--- ESPERADO: nadie lee la tabla directamente'
\set ON_ERROR_STOP 0
select count(*) from ot_repuestos;
\set ON_ERROR_STOP 1

-- Técnico: ve los repuestos de la OT, sin costos
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
select numero_linea, articulo, neto, costo_total from v_ot_repuestos where orden_trabajo_id=:'ot' and not anulado;

-- Tablero de bodega
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
select numero, codigo, lineas_repuesto, trabajos_mecanica from v_bodega_ot where id=:'ot';

-- OT cerrada: no se despacha
reset role;
update ordenes_trabajo set estado='entregado' where id=:'ot';
set role authenticated;
\echo '--- ESPERADO: OT cerrada'
\set ON_ERROR_STOP 0
select despachar_repuesto(jsonb_build_object('orden_trabajo_id',:'ot','articulo_id','aaaaaaaa-0000-0000-0000-000000000002','cantidad',1,
  'tecnico_id',(select id from tecnicos where codigo='S01'),'taller','soldadura'));
\set ON_ERROR_STOP 1
