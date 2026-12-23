-- Datos inventados para probar el tablero de turnos (090). Antes: reiniciar_bd.sh.
-- 095: por defecto solo entran los turnos del coordinador; esta prueba usa también inspecciones reprobadas.
update sid_config set origenes = array['COORDINADOR','INSPECCION_REPROBADA'] where id = 1;
\set ON_ERROR_STOP 1
insert into sid_turnos (id, sid_id, origen, prioridad, movil_codigo, vehiculo_id, chofer_nombre, chofer_telefono, fallas, estado, fecha_solicitud)
select ('90909090-0000-0000-0000-00000000000' || n)::uuid, 9000 + n, 'INSPECCION_REPROBADA', (array['ALTA','MEDIA',null,'BAJA','ALTA'])[n],
       v.codigo, v.id, 'CHOFER PRUEBA ' || n, '09' || lpad((80000000 + n)::text, 8, '0'), array['Falla de prueba ' || n, 'Luz quemada'], 'nuevo', now() - (n || ' hours')::interval
  from (select row_number() over (order by codigo) n, id, codigo from vehiculos where codigo in ('DP176', 'DP151', 'DP1034')) v;
-- Una programada ayer que no llegó y una rechazada hace dos días
insert into sid_turnos (id, sid_id, origen, prioridad, movil_codigo, vehiculo_id, chofer_nombre, fallas, estado, hora_programada, turno, fecha_solicitud)
select '90909090-0000-0000-0000-000000000009', 9009, 'COORDINADOR', 'MEDIA', v.codigo, v.id, 'CHOFER ATRASADO', array['Frenos largos'], 'programado',
       (((now() at time zone 'America/Guayaquil')::date - 1) + time '10:00') at time zone 'America/Guayaquil', 'dia', now() - interval '2 days'
  from vehiculos v where v.codigo not in ('DP176', 'DP151', 'DP1034') and v.tipo_vehiculo_id is not null order by v.codigo limit 1;
insert into sid_turnos (id, sid_id, origen, movil_codigo, fallas, estado, rechazo_motivo, fecha_solicitud)
values ('90909090-0000-0000-0000-000000000008', 9008, 'CHOFER', 'DPX-RECH', array['Ruido raro'], 'rechazado', 'Ya se reparó', now() - interval '3 days');
