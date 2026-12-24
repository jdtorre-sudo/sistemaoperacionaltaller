-- Prueba del 102: estado de los técnicos (ocupado / disponible / ausente), foto de perfil y semáforo de producción.
-- Antes: reiniciar_bd.sh (hasta el 102). Datos inventados.
\set ON_ERROR_STOP 1
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';  -- supervisor
select (abrir_ot(jsonb_build_object('id_local','dddddddd-0102-0000-0000-000000000001',
  'vehiculo_id',(select id from vehiculos where codigo='DP176'),'lectura',999999,'motivo_ingreso','correctivo'))->>'ot_id') as ot \gset
select guardar_trabajo(jsonb_build_object('orden_trabajo_id',:'ot',
  'intervencion_id',(select i.id from intervenciones i join sistemas s on s.id = i.sistema_id where s.taller = 'mecanica' limit 1),
  'cantidad',1,'origen','preventivo','tecnicos',jsonb_build_array(jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='M01')))))->>'trabajo_id' as t1 \gset
-- Trabajo de S01 programado para mañana: hoy no lo ocupa
select guardar_trabajo(jsonb_build_object('orden_trabajo_id',:'ot',
  'intervencion_id',(select i.id from intervenciones i join sistemas s on s.id = i.sistema_id where s.taller = 'soldadura' limit 1),
  'cantidad',1,'origen','preventivo','tecnicos',jsonb_build_array(jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='S01')))))->>'trabajo_id' as t2 \gset
reset role;
update ot_trabajos set fecha_programada = (now() at time zone 'America/Guayaquil')::date + 1 where id = :'t2';
-- M02 con vacaciones aprobadas hoy
insert into ausencias (tecnico_id, tipo, desde, hasta, dias, estado)
select id, 'vacaciones', (now() at time zone 'America/Guayaquil')::date, (now() at time zone 'America/Guayaquil')::date + 2, 3, 'aprobado' from tecnicos where codigo = 'M02';
set role authenticated;

\echo '--- 1. M01 ocupado (asignado, sin empezar) con la OT y la unidad'
select estado = 'ocupado' and trabajos_abiertos = 1 and trabajos_en_proceso = 0 and trabajos->0->>'vehiculo' = 'DP176' as ok1
  from v_estado_tecnicos where codigo = 'M01' \gset
\if :ok1 \else \echo 'FALLA: M01 no sale ocupado con su OT' \\ select 1/0; \endif

\echo '--- 2. en proceso cuenta como trabajando'
reset role; update ot_trabajos set estado = 'en_proceso' where id = :'t1'; set role authenticated;
select trabajos_en_proceso = 1 as ok2 from v_estado_tecnicos where codigo = 'M01' \gset
\if :ok2 \else \echo 'FALLA: no cuenta el trabajo en proceso' \\ select 1/0; \endif

\echo '--- 3. S01 disponible (su trabajo es para mañana), M02 ausente por vacaciones, administrativos no salen'
select (select estado from v_estado_tecnicos where codigo = 'S01') = 'disponible'
   and (select estado || ausencia from v_estado_tecnicos where codigo = 'M02') = 'ausentevacaciones'
   and not exists (select 1 from v_estado_tecnicos where codigo like 'A%') as ok3 \gset
\if :ok3 \else \echo 'FALLA: estados de S01 / M02 o salen administrativos' \\ select 1/0; \endif

\echo '--- 4. terminado o falta: deja de estar ocupado'
reset role; update ot_trabajos set estado = 'terminado', terminado_en = now() where id = :'t1';
insert into asistencia (fecha, tecnico_id, estado) select (now() at time zone 'America/Guayaquil')::date, id, 'falta' from tecnicos where codigo = 'M03';
set role authenticated;
select (select estado from v_estado_tecnicos where codigo = 'M01') = 'disponible' and (select estado from v_estado_tecnicos where codigo = 'M03') = 'ausente' as ok4 \gset
\if :ok4 \else \echo 'FALLA: no vuelve a disponible o la falta no sale ausente' \\ select 1/0; \endif

\echo '--- 5. foto de perfil: la última vale'
insert into archivos (tipo, categoria, ruta, tipo_mime, tabla_origen, registro_origen_id)
select 'foto', 'perfil', 'personal/2026/12/M01/perfil/uno.jpg', 'image/jpeg', 'tecnicos', id from tecnicos where codigo = 'M01';
do $$ begin perform pg_sleep(0.01); end $$;
insert into archivos (tipo, categoria, ruta, tipo_mime, tabla_origen, registro_origen_id)
select 'foto', 'perfil', 'personal/2026/12/M01/perfil/dos.jpg', 'image/jpeg', 'tecnicos', id from tecnicos where codigo = 'M01';
select foto like '%dos.jpg' as ok5 from v_estado_tecnicos where codigo = 'M01' \gset
\if :ok5 \else \echo 'FALLA: no toma la última foto de perfil' \\ select 1/0; \endif

\echo '--- 6. el técnico no ve el estado de los demás; semáforo con parámetros'
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
select count(*) = 0 as ok6 from v_estado_tecnicos \gset
\if :ok6 \else \echo 'FALLA: el técnico ve el estado de todos' \\ select 1/0; \endif
select count(*) = 2 as ok6b from configuracion where clave in ('semaforo_utilizacion_verde', 'semaforo_utilizacion_amarillo') \gset
\if :ok6b \else \echo 'FALLA: faltan los parámetros del semáforo' \\ select 1/0; \endif
reset role;
\echo 'PRUEBA 102 OK'
