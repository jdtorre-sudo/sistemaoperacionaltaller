-- Prueba del 094: tempario de montacargas cargado y tiempo propio para Hangcha 4x4.
-- Antes: reiniciar_bd.sh. MC002 es un montacargas Toyota en los datos de prueba; se crea MC094 Hangcha.
\set ON_ERROR_STOP 1
select count(*) as trabajos_61 from intervenciones i join sistemas s on s.id = i.sistema_id where s.equipo = 'montacargas';
select count(*) as capsulas_10 from sistemas where equipo = 'montacargas';
select sum(i.horas_estandar) as normal_196, sum(coalesce(i.horas_4x4, i.horas_estandar)) as hangcha_227_5 from intervenciones i join sistemas s on s.id = i.sistema_id where s.equipo = 'montacargas';
select s.taller as soldadura from intervenciones i join sistemas s on s.id = i.sistema_id where i.codigo = 'SOL-03';
insert into vehiculos (codigo, placa, tipo_vehiculo_id, marca, modelo, estado, propiedad, lectura_actual)
select 'MC094', null, tipo_vehiculo_id, 'HANGCHA', '4x4 3T', 'activo', propiedad, 100 from vehiculos where codigo = 'MC002';
set role authenticated;
set request.jwt.claim.sub = '63636363-6363-6363-6363-636363636363';
select abrir_ot(jsonb_build_object('id_local', gen_random_uuid(), 'vehiculo_id', (select id from vehiculos where codigo = 'MC002'), 'lectura', 8500, 'motivo_ingreso', 'correctivo')) ->> 'ot_id' as ot_toyota \gset
select abrir_ot(jsonb_build_object('id_local', gen_random_uuid(), 'vehiculo_id', (select id from vehiculos where codigo = 'MC094'), 'lectura', 200, 'motivo_ingreso', 'correctivo')) ->> 'ot_id' as ot_hangcha \gset
select guardar_trabajo(jsonb_build_object('orden_trabajo_id', :'ot_toyota', 'origen', 'preventivo', 'cantidad', 1, 'tecnicos', jsonb_build_array(jsonb_build_object('tecnico_id', (select id from tecnicos where codigo = 'M01'))),
  'intervencion_id', (select i.id from intervenciones i join sistemas s on s.id = i.sistema_id where s.equipo = 'montacargas' and i.codigo = 'TRA-02'))) is not null as t1;
select guardar_trabajo(jsonb_build_object('orden_trabajo_id', :'ot_hangcha', 'origen', 'preventivo', 'cantidad', 1, 'tecnicos', jsonb_build_array(jsonb_build_object('tecnico_id', (select id from tecnicos where codigo = 'M01'))),
  'intervencion_id', (select i.id from intervenciones i join sistemas s on s.id = i.sistema_id where s.equipo = 'montacargas' and i.codigo = 'TRA-02'))) is not null as t2;
reset role;
select (select horas_tempario from ot_trabajos where orden_trabajo_id = :'ot_toyota') as toyota_6,
       (select horas_tempario from ot_trabajos where orden_trabajo_id = :'ot_hangcha') as hangcha_8 \gset
select :'toyota_6'::numeric = 6 and :'hangcha_8'::numeric = 8 as tiempos_ok \gset
\if :tiempos_ok
  \echo 'Toyota 6 h, Hangcha 8 h: OK'
\else
  \echo 'FALLA: tiempos por marca' :toyota_6 :hangcha_8
  select 1/0;
\endif
-- Volver a correr el 094 no duplica
\i base_de_datos/094_tempario_montacargas.sql
select count(*) = 61 as sin_duplicar from intervenciones i join sistemas s on s.id = i.sistema_id where s.equipo = 'montacargas' \gset
\if :sin_duplicar
\else
  \echo 'FALLA: se duplicó el tempario'
  select 1/0;
\endif
\echo 'PRUEBA 094 OK'
