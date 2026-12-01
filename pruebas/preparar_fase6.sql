-- Datos para probar los tableros de la Fase 6. Antes: reiniciar_bd.sh.
-- OT de soldadura en la unidad rentada DP1034 (repuesto, causas, costo de pieza nueva), retrabajo en DP151,
-- OT atrasada, km de Hunter y asistencia del técnico M01.
\set ON_ERROR_STOP 1
-- Artículo con costo y saldo (como si viniera del kardex)
-- Estos datos representan trabajos registrados ANTES del 039 (horas del tempario × cantidad × complejidad).
alter table ot_trabajos alter column modo_horas set default 'tempario';
insert into articulos (id, codigo, nombre, tipo) values ('aaaaaaaa-6666-0000-0000-000000000001', 'PL003', 'PLANCHA ACERO 3MM', 'CONTABLE');
insert into articulos_costos (articulo_id, costo) values ('aaaaaaaa-6666-0000-0000-000000000001', 45);
insert into movimientos_inventario (fecha, articulo_id, entrada, salida, origen) values (current_date - 10, 'aaaaaaaa-6666-0000-0000-000000000001', 50, 0, 'manual');
update elementos set costo_pieza_nueva = 150 where nombre = 'Perfil lateral';
update centros_costo set costo_por_km = true where codigo = (select cc.codigo from vehiculos v join centros_costo cc on cc.id = v.centro_costo_id where v.codigo = 'DP176');

set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
-- OT 1: unidad rentada, soldadura (dos trabajos con causa distinta) y un trabajo de mecánica
select abrir_ot(jsonb_build_object('id_local','66666666-0000-0000-0000-000000000001','vehiculo_id',(select id from vehiculos where codigo='DP1034'),
  'lectura',46000,'motivo_ingreso','correctivo','solicitudes','[{"descripcion":"Perfil lateral roto","taller_sugerido":"soldadura"}]'::jsonb))->>'ot_numero';
\set ot1 '(select id from ordenes_trabajo where id_local=''66666666-0000-0000-0000-000000000001'')'
select guardar_trabajo(jsonb_build_object('orden_trabajo_id',:ot1,'intervencion_id',(select i.id from intervenciones i join sistemas s on s.id=i.sistema_id where s.nombre='Perfiles' and i.nombre='Reparación de perfil'),
  'elemento_id',(select e.id from elementos e join sistemas s on s.id=e.sistema_id where s.nombre='Perfiles' and e.nombre='Perfil lateral'),
  'cantidad',2,'origen','chofer','causa','Corrosión','material_base','hierro_negro',
  'solicitud_id',(select id from ot_solicitudes where orden_trabajo_id=:ot1 limit 1),
  'tecnicos',jsonb_build_array(jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='S01')))))->>'horas_estandar';
select guardar_trabajo(jsonb_build_object('orden_trabajo_id',:ot1,'intervencion_id',(select i.id from intervenciones i join sistemas s on s.id=i.sistema_id where s.nombre='Perfiles' and i.nombre='Reparación de perfil'),
  'elemento_id',(select e.id from elementos e join sistemas s on s.id=e.sistema_id where s.nombre='Perfiles' and e.nombre='Perfil inferior'),
  'cantidad',1,'origen','hallazgo','hallazgo_nuevo',jsonb_build_object('descripcion','Perfil inferior golpeado'),'causa','Golpe','material_base','hierro_negro',
  'tecnicos',jsonb_build_array(jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='S02')))))->>'horas_estandar';
select despachar_repuesto(jsonb_build_object('orden_trabajo_id',:ot1,'articulo_id','aaaaaaaa-6666-0000-0000-000000000001','cantidad',3,
  'tecnico_id',(select id from tecnicos where codigo='S01'),'trabajo_id',(select id from ot_trabajos where orden_trabajo_id=:ot1 and causa='Corrosión')));
update ot_trabajos set estado = 'terminado' where orden_trabajo_id = :ot1;

-- OT 2 y 3: retrabajo (DP151, mismo trabajo dos veces)
select abrir_ot(jsonb_build_object('id_local','66666666-0000-0000-0000-000000000002','vehiculo_id',(select id from vehiculos where codigo='DP151'),
  'lectura',357000,'motivo_ingreso','correctivo','solicitudes','[{"descripcion":"Embrague","taller_sugerido":"mecanica"}]'::jsonb))->>'ot_numero';
\set ot2 '(select id from ordenes_trabajo where id_local=''66666666-0000-0000-0000-000000000002'')'
select guardar_trabajo(jsonb_build_object('orden_trabajo_id',:ot2,'intervencion_id',(select id from intervenciones where nombre like 'CAMBIO DE KIT DE EMBRAGUE%' limit 1),'cantidad',1,'origen','chofer',
  'solicitud_id',(select id from ot_solicitudes where orden_trabajo_id=:ot2 limit 1),
  'tecnicos',jsonb_build_array(jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='M01')))))->>'horas_estandar';
update ot_trabajos set estado = 'terminado' where orden_trabajo_id = :ot2;
reset role;
update ot_trabajos set terminado_en = now() - interval '20 days' where orden_trabajo_id = (select id from ordenes_trabajo where id_local='66666666-0000-0000-0000-000000000002');
update ordenes_trabajo set estado = 'entregado', fecha_apertura = now() - interval '22 days', fecha_cierre = now() - interval '19 days', fecha_compromiso = ((now() - interval '19 days') at time zone 'America/Guayaquil')::date
 where id_local = '66666666-0000-0000-0000-000000000002';
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select abrir_ot(jsonb_build_object('id_local','66666666-0000-0000-0000-000000000003','vehiculo_id',(select id from vehiculos where codigo='DP151'),
  'lectura',358500,'motivo_ingreso','correctivo','solicitudes','[{"descripcion":"Otra vez el embrague","taller_sugerido":"mecanica"}]'::jsonb))->>'ot_numero';
\set ot3 '(select id from ordenes_trabajo where id_local=''66666666-0000-0000-0000-000000000003'')'
select guardar_trabajo(jsonb_build_object('orden_trabajo_id',:ot3,'intervencion_id',(select id from intervenciones where nombre like 'CAMBIO DE KIT DE EMBRAGUE%' limit 1),'cantidad',1,'origen','chofer',
  'solicitud_id',(select id from ot_solicitudes where orden_trabajo_id=:ot3 limit 1),
  'tecnicos',jsonb_build_array(jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='M01')))))->>'horas_estandar';
update ot_trabajos set estado = 'terminado' where orden_trabajo_id = :ot3;
reset role;
-- La OT 3 está atrasada: se abrió hace 6 días (compromiso = apertura + 3 días)
update ordenes_trabajo set fecha_apertura = now() - interval '6 days', inmovilizado = true where id_local = '66666666-0000-0000-0000-000000000003';
-- Km de Hunter y asistencia
insert into recorrido_hunter (fecha, km) select d::date, jsonb_build_object('DP1034', 150, 'DP151', 200, 'DP176', 180) from generate_series(current_date - 5, current_date - 1, interval '1 day') d;
insert into asistencia (fecha, tecnico_id, estado, horas_presentes) select (now() at time zone 'America/Guayaquil')::date, id, 'presente', 9 from tecnicos where codigo in ('M01','S01','S02');

alter table ot_trabajos alter column modo_horas set default 'bloques';
