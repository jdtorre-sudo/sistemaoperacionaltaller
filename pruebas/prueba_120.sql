-- Prueba del 120: reingresos (mismo sistema, mismo carro, dentro de 15 días). Antes: reiniciar_bd.sh (hasta el 120). Datos inventados.
\set ON_ERROR_STOP 1
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';  -- supervisor
select id as sis_frenos from sistemas where nombre = 'Embrague y caja' \gset
select id as sis_otro from sistemas where nombre = 'Motor' \gset
select i.id as int_frenos from intervenciones i where i.sistema_id = :'sis_frenos' limit 1 \gset
select i.id as int_otro from intervenciones i where i.sistema_id = :'sis_otro' limit 1 \gset
select id as veh from vehiculos where codigo = 'DP176' \gset

-- OT 1: trabajo de frenos terminado por M01 hace 20 días (se mueve la fecha a mano)
select (abrir_ot(jsonb_build_object('id_local','dddddddd-0120-0000-0000-000000000001','vehiculo_id',:'veh','lectura',100000,'motivo_ingreso','correctivo'))->>'ot_id') as ot1 \gset
select guardar_trabajo(jsonb_build_object('orden_trabajo_id',:'ot1','intervencion_id',:'int_frenos','cantidad',1,'origen','preventivo',
  'tecnicos',jsonb_build_array(jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='M01')))))->>'trabajo_id' as t1 \gset
reset role;
update ot_trabajos set estado = 'terminado' where id = :'t1';
alter table ot_trabajos disable trigger user;
update ot_trabajos set terminado_en = now() - interval '10 days' where id = :'t1';
alter table ot_trabajos enable trigger user;
update ordenes_trabajo set estado = 'entregado', fecha_cierre = now() - interval '10 days' where id = :'ot1';
set role authenticated;

-- OT 2: 10 días después vuelve con un trabajo de frenos (correctivo) y otro sistema
select (abrir_ot(jsonb_build_object('id_local','dddddddd-0120-0000-0000-000000000002','vehiculo_id',:'veh','lectura',101000,'motivo_ingreso','correctivo'))->>'ot_id') as ot2 \gset
reset role;
insert into ot_hallazgos (orden_trabajo_id, descripcion, taller, sistema_id) values (:'ot2', 'Embrague vuelve a patinar', 'mecanica', :'sis_frenos') returning id as hall \gset
set role authenticated;
select guardar_trabajo(jsonb_build_object('orden_trabajo_id',:'ot2','intervencion_id',:'int_frenos','cantidad',1,'origen','hallazgo','hallazgo_id',:'hall',
  'tecnicos',jsonb_build_array(jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='M02')))));

\echo '--- 1. detecta el reingreso y lo carga a M01'
select jsonb_array_length(reingresos_ot(:'ot2')) = 1 as ok1 \gset
\if :ok1 \else \echo 'FALLA: no detecta el reingreso' \\ select 1/0; \endif
select (reingresos(current_date - 30, current_date)->>'total')::int = 1 as ok1b \gset
\if :ok1b \else \echo 'FALLA: el tablero no lo cuenta' \\ select 1/0; \endif
select (e->>'reingresos')::int = 1 as ok1c from jsonb_array_elements(reingresos(current_date - 30, current_date)->'por_tecnico') e where e->>'codigo' = 'M01' \gset
\if :ok1c \else \echo 'FALLA: no se carga al técnico del trabajo anterior' \\ select 1/0; \endif
select count(*) = 0 as ok1d from jsonb_array_elements(reingresos(current_date - 30, current_date)->'por_tecnico') e where e->>'codigo' = 'M02' and (e->>'reingresos')::int > 0 \gset
\if :ok1d \else \echo 'FALLA: se cargó al técnico nuevo' \\ select 1/0; \endif

\echo '--- 2. fuera de los 15 días no cuenta'
reset role; update ordenes_trabajo set fecha_apertura = now() + interval '6 days' where id = :'ot2'; set role authenticated;
select jsonb_array_length(reingresos_ot(:'ot2')) = 0 as ok2 \gset
\if :ok2 \else \echo 'FALLA: cuenta fuera de los 15 días' \\ select 1/0; \endif
reset role; update ordenes_trabajo set fecha_apertura = now() where id = :'ot2'; set role authenticated;

\echo '--- 3. descartar (solo jefes y con motivo) y volver atrás'
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';  -- bodega
\set ON_ERROR_STOP 0
select descartar_reingreso(:'ot2', :'sis_frenos', 'Mal uso del chofer');
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select descartar_reingreso(:'ot2', :'sis_frenos', 'no');
\set ON_ERROR_STOP 1
select descartar_reingreso(:'ot2', :'sis_frenos', 'Mal uso del chofer: frenó con el freno de mano');
select (reingresos(current_date - 30, current_date)->>'total')::int = 0 and (reingresos(current_date - 30, current_date)->>'descartados')::int = 1 as ok3 \gset
\if :ok3 \else \echo 'FALLA: el descarte no saca el reingreso' \\ select 1/0; \endif
select anular_descarte_reingreso((select id from ot_reingresos_descartes where not anulado limit 1), 'Sí era falla del taller');
select (reingresos(current_date - 30, current_date)->>'total')::int = 1 as ok3b \gset
\if :ok3b \else \echo 'FALLA: anular el descarte no lo devuelve' \\ select 1/0; \endif

\echo '--- 4. preventivo o siniestro no cuentan'
reset role; update ordenes_trabajo set motivo_ingreso = 'siniestro' where id = :'ot2'; set role authenticated;
select jsonb_array_length(reingresos_ot(:'ot2')) = 0 as ok4 \gset
\if :ok4 \else \echo 'FALLA: un siniestro cuenta como reingreso' \\ select 1/0; \endif
reset role; update ordenes_trabajo set motivo_ingreso = 'correctivo' where id = :'ot2'; update ot_trabajos set origen = 'preventivo', hallazgo_id = null where orden_trabajo_id = :'ot2'; set role authenticated;
select jsonb_array_length(reingresos_ot(:'ot2')) = 0 as ok4b \gset
\if :ok4b \else \echo 'FALLA: un preventivo cuenta como reingreso' \\ select 1/0; \endif
\set ON_ERROR_STOP 0
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';  -- técnico no ve el tablero
select reingresos(current_date - 30, current_date);
\echo 'PRUEBA 120 OK'
