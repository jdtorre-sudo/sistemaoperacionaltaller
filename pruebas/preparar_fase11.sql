-- Datos para probar la Fase 11 en el navegador. Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP 1
insert into articulos (id, codigo, nombre, tipo) values ('aaaaaaaa-1111-0000-0000-000000000001', 'ELE01', 'ELECTRODO 6011', 'CONTABLE');
insert into articulos_costos (articulo_id, costo) values ('aaaaaaaa-1111-0000-0000-000000000001', 3);
insert into movimientos_inventario (fecha, articulo_id, entrada, salida, origen) values (current_date - 3, 'aaaaaaaa-1111-0000-0000-000000000001', 10, 0, 'manual');
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select abrir_ot(jsonb_build_object('id_local','11111111-0000-0000-0000-00000000f011','vehiculo_id',(select id from vehiculos where codigo='DP176'),'lectura',99500,'motivo_ingreso','correctivo'))->>'ot_numero';
select guardar_trabajo(jsonb_build_object('orden_trabajo_id',(select id from ordenes_trabajo where id_local='11111111-0000-0000-0000-00000000f011'),
  'intervencion_id',(select i.id from intervenciones i join sistemas s on s.id=i.sistema_id where s.taller='mecanica' and i.activo order by i.horas_estandar desc limit 1),'origen','preventivo',
  'tecnicos',jsonb_build_array(jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='M01'))))) is not null;
update ot_trabajos set estado = 'terminado' where taller = 'mecanica';
select guardar_asistencia(current_date - 1, jsonb_build_array(
  jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='M01'),'estado','presente','turno_id',(select id from turnos where nombre='Lunes a viernes'),'hora_entrada','09:00','hora_salida','20:10'))) as filas;
reset role;
