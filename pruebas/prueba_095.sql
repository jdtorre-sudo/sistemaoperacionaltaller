-- Prueba del 095: de SID solo entran los turnos del coordinador (Base Turnos), no la inspección visual reprobada.
-- Antes: reiniciar_bd.sh. Datos inventados.
\set ON_ERROR_STOP 1
update sid_config set activo = true, desde = now() - interval '1 day' where id = 1;
select sid_recibir_turnos(jsonb_build_object('turnos', jsonb_build_array(
  jsonb_build_object('id', 95001, 'origen_solicitud', 'COORDINADOR', 'origen_solicitud_display', 'Solicitud de Coordinador',
    'tipo_orden_descripcion', 'Revisión Solicitada por Coordinador (Base Turnos)', 'prioridad', 'MEDIA', 'estado', 'PENDIENTE',
    'motivo_mantenimiento', 'Ruido en la caja', 'fecha_solicitud', to_char(now() at time zone 'America/Guayaquil', 'YYYY-MM-DD"T"HH24:MI:SS'),
    'movil', jsonb_build_object('codigo', 'DC001')),
  jsonb_build_object('id', 95002, 'origen_solicitud', 'INSPECCION_REPROBADA', 'origen_solicitud_display', 'Inspección Visual Reprobada',
    'tipo_orden_descripcion', 'Mantenimiento por Inspección Visual Reprobada', 'prioridad', 'ALTA', 'estado', 'PENDIENTE',
    'motivo_mantenimiento', 'Inspección reprobada', 'fecha_solicitud', to_char(now() at time zone 'America/Guayaquil', 'YYYY-MM-DD"T"HH24:MI:SS'),
    'movil', jsonb_build_object('codigo', 'DP176'),
    'inspeccion_visual', jsonb_build_object('puntaje', 60, 'ubicacion_actual', 'CAMARONERA', 'fallas_vehiculo', jsonb_build_array('Llanta baja')))
))) ->> 'omitidos_por_tipo' as omitidos \gset
select :'omitidos' = '1' and (select count(*) from sid_turnos where sid_id = 95001) = 1 and (select count(*) from sid_turnos where sid_id = 95002) = 0 as solo_coordinador \gset
\if :solo_coordinador
  \echo 'Entra el del coordinador; la inspección reprobada no: OK'
\else
  \echo 'FALLA: filtro de tipo de solicitud'
  select 1/0;
\endif
-- Una inspección vieja (de antes del 095) sin OT se oculta; con OT se sigue viendo
insert into sid_turnos (sid_id, origen, prioridad, motivo, fecha_solicitud, movil_codigo, vehiculo_id, estado, datos)
select 95003, 'INSPECCION_REPROBADA', 'ALTA', 'Inspección reprobada', now(), codigo, id, 'nuevo', '{}' from vehiculos where codigo = 'DP151';
select (select count(*) from v_sid_turnos where sid_id = 95003) = 0 and (select count(*) from v_sid_turnos where sid_id = 95001) = 1 as oculta \gset
\if :oculta
  \echo 'La inspección vieja sin OT ya no sale en el tablero: OK'
\else
  \echo 'FALLA: la inspección vieja sigue visible'
  select 1/0;
\endif
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select abrir_ot(jsonb_build_object('id_local', gen_random_uuid(), 'vehiculo_id', (select id from vehiculos where codigo = 'DP151'), 'lectura', 400000, 'motivo_ingreso', 'correctivo')) ->> 'ot_id' as ot \gset
reset role;
update sid_turnos set orden_trabajo_id = :'ot' where sid_id = 95003;
select (select count(*) from v_sid_turnos where sid_id = 95003) = 1 as con_ot_visible \gset
\if :con_ot_visible
\else
  \echo 'FALLA: con OT debería verse'
  select 1/0;
\endif
-- Se puede volver a recibir inspecciones cambiando el ajuste
update sid_config set origenes = array['COORDINADOR','INSPECCION_REPROBADA'] where id = 1;
select (sid_recibir_turnos(jsonb_build_object('turnos', jsonb_build_array(jsonb_build_object('id', 95004, 'origen_solicitud', 'INSPECCION_REPROBADA',
  'estado', 'PENDIENTE', 'fecha_solicitud', to_char(now() at time zone 'America/Guayaquil', 'YYYY-MM-DD"T"HH24:MI:SS'), 'movil', jsonb_build_object('codigo', 'DP176')))))) ->> 'nuevos' = '1' as ajuste_ok \gset
\if :ajuste_ok
\else
  \echo 'FALLA: el ajuste origenes no funciona'
  select 1/0;
\endif
\echo 'PRUEBA 095 OK'
