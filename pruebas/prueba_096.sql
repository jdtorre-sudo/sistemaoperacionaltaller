-- Prueba del 096: un turno de SID con motivo «acta» va solo a Actas (para_acta = 'acta').
-- Antes: reiniciar_bd.sh. Datos inventados.
\set ON_ERROR_STOP 1
update sid_config set activo = true, desde = now() - interval '1 day' where id = 1;
select sid_recibir_turnos(jsonb_build_object('turnos', jsonb_build_array(
  jsonb_build_object('id', 96001, 'origen_solicitud', 'COORDINADOR', 'estado', 'PENDIENTE', 'prioridad', 'MEDIA', 'motivo_mantenimiento', 'ACTA',
    'fecha_solicitud', to_char(now() at time zone 'America/Guayaquil', 'YYYY-MM-DD"T"HH24:MI:SS'), 'movil', jsonb_build_object('codigo', 'DC001')),
  jsonb_build_object('id', 96002, 'origen_solicitud', 'COORDINADOR', 'estado', 'PENDIENTE', 'prioridad', 'MEDIA', 'motivo_mantenimiento', 'Caja de compactación con fuga',
    'fecha_solicitud', to_char(now() at time zone 'America/Guayaquil', 'YYYY-MM-DD"T"HH24:MI:SS'), 'movil', jsonb_build_object('codigo', 'DP176'))))) is not null as recibidos;
select (select para_acta from v_sid_turnos where sid_id = 96001) = 'acta'
   and (select para_acta from v_sid_turnos where sid_id = 96002) is null as ok096 \gset
\if :ok096
  \echo 'PRUEBA 096 OK'
\else
  \echo 'FALLA: clasificación de pedidos de acta'
  select 1/0;
\endif
