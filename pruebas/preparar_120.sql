-- Datos inventados para la prueba de pantalla del 120 (dos OT del DP176: embrague terminado y 10 días después vuelve por embrague).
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

reset role;
