-- Prueba del 103: RRHH con choferes nuevos, actas que cambian el chofer de la unidad, flota que no deshace el acta
-- y permiso de consulta de revisiones 360. Antes: reiniciar_bd.sh (hasta el 103). Datos inventados.
\set ON_ERROR_STOP 1
\set firma '''data:image/png;base64,iVBORw0KGgo='''

\echo '--- 1. RRHH registra un chofer nuevo; no pasa a «listo» si le falta algo'
set role authenticated;
set request.jwt.claim.sub = '10301030-1030-1030-1030-103010301030';  -- rrhh
select guardar_chofer_nuevo(jsonb_build_object('cedula', '0911111111', 'nombres', 'Pedro Pablo', 'apellidos', 'Nuevo Prueba', 'telefono', '0991111111',
  'fuente', 'referido', 'tipo_licencia', 'e', 'licencia_vence', (current_date + 400)::text, 'entrevista_fecha', (now() + interval '1 day')::text)) as cn \gset
select etapa = 'postulante' and numero like 'CN-%' and tipo_licencia = 'E' as ok1 from v_choferes_nuevos where id = :'cn' \gset
\if :ok1 \else \echo 'FALLA: no se registró bien' \\ select 1/0; \endif
\set ON_ERROR_STOP 0
\echo '--- ESPERADO: le falta entrevista, prueba, inducción y documentos'
select mover_chofer_nuevo(:'cn', 'listo');
\echo '--- ESPERADO: descartar sin motivo no se puede'
select mover_chofer_nuevo(:'cn', 'descartado');
\echo '--- ESPERADO: «asignado» solo por acta'
select mover_chofer_nuevo(:'cn', 'asignado');
\echo '--- ESPERADO: misma cédula en proceso'
select guardar_chofer_nuevo(jsonb_build_object('cedula', '0911111111', 'nombres', 'Otro'));
\set ON_ERROR_STOP 1
select etapa = 'postulante' as ok1b from choferes_nuevos where id = :'cn' \gset
\if :ok1b \else \echo 'FALLA: cambió de etapa sin cumplir' \\ select 1/0; \endif

\echo '--- 2. Completa el proceso y pasa a listo'
select guardar_chofer_nuevo(jsonb_build_object('id', :'cn', 'cedula', '0911111111', 'nombres', 'Pedro Pablo', 'apellidos', 'Nuevo Prueba',
  'tipo_licencia', 'E', 'licencia_vence', (current_date + 400)::text, 'entrevista_resultado', 'aprobado', 'prueba_resultado', 'aprobado', 'induccion_ok', true,
  'documentos', (select jsonb_object_agg(valor, true) from listas_valores where lista = 'documento_chofer_nuevo' and activo)));
select mover_chofer_nuevo(:'cn', 'listo');
select etapa = 'listo' and documentos_ok = documentos_total and cardinality(faltantes) = 0 as ok2 from v_choferes_nuevos where id = :'cn' \gset
\if :ok2 \else \echo 'FALLA: no pasó a listo' \\ select 1/0; \endif

\echo '--- 3. Separa una unidad propia sin chofer (no una con chofer)'
\set ON_ERROR_STOP 0
\echo '--- ESPERADO: la unidad ya tiene chofer'
select reservar_unidad_chofer_nuevo(:'cn', (select id from vehiculos where codigo = 'DC001'));
\set ON_ERROR_STOP 1
select reservar_unidad_chofer_nuevo(:'cn', (select id from vehiculos where codigo = 'DR010'));
select reservada_para_numero is not null as ok3 from v_unidades_para_nuevos where codigo = 'DR010' \gset
\if :ok3 \else \echo 'FALLA: la unidad no sale separada' \\ select 1/0; \endif
select crear_conductor_chofer_nuevo(:'cn') as cond \gset
select exists (select 1 from conductores where id = :'cond' and cedula = '0911111111') as ok3b \gset
\if :ok3b \else \echo 'FALLA: no se creó la ficha de chofer' \\ select 1/0; \endif

\echo '--- 4. El controlista no ve choferes nuevos; RRHH no crea actas'
set request.jwt.claim.sub = '55555555-5555-5555-5555-555555555555';  -- controlista
select count(*) = 0 as ok4 from v_choferes_nuevos \gset
\if :ok4 \else \echo 'FALLA: el controlista ve choferes nuevos' \\ select 1/0; \endif

\echo '--- 5. Acta de entrega al chofer nuevo: pasa a asignado y la unidad queda con su chofer'
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';  -- supervisor (hace actas)
select registrar_acta_completa('entrega', jsonb_build_object('id_local', '10300000-0000-0000-0000-000000000001', 'vehiculo_id', (select id from vehiculos where codigo = 'DR010'),
  'conductor_id', :'cond', 'lectura', 999999, 'combustible', '3/4', 'motivo', 'reingreso', 'proximo_aceite_motor', 1005000,
  'firma_conductor', :firma, 'firma_responsable', :firma)) ->> 'numero' as acta \gset
reset role;
select c.etapa = 'asignado' and c.vehiculo_reservado_id is null and c.vehiculo_asignado_id = v.id and c.fecha_ingreso is not null and v.conductor_asignado_id = :'cond' as ok5
  from choferes_nuevos c, vehiculos v where c.id = :'cn' and v.codigo = 'DR010' \gset
\if :ok5 \else \echo 'FALLA: el acta no asignó al chofer nuevo' \\ select 1/0; \endif

\echo '--- 6. Acta de recepción: la unidad queda sin chofer aunque el acta sea de otro chofer'
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select registrar_acta_completa('recepcion', jsonb_build_object('id_local', '10300000-0000-0000-0000-000000000002', 'vehiculo_id', (select id from vehiculos where codigo = 'DC001'),
  'conductor_id', :'cond', 'lectura', 999999, 'combustible', '1/2', 'motivo', 'salida_libre', 'proximo_aceite_motor', 1005000,
  'firma_conductor', :firma, 'firma_responsable', :firma)) ->> 'numero' as rec \gset
reset role;
select conductor_asignado_id is null as ok6 from vehiculos where codigo = 'DC001' \gset
\if :ok6 \else \echo 'FALLA: la recepción no dejó la unidad sin chofer' \\ select 1/0; \endif

\echo '--- 7. Flota: no deshace el acta mientras trae el mismo chofer; sí cambia cuando trae otro'
\set flota `cat pruebas/flota_api_prueba.json`
reset request.jwt.claim.sub;
select sincronizar_flota(:'flota'::jsonb) is not null as s1 \gset
select conductor_asignado_id as ch_flota from vehiculos where codigo = 'DP176' \gset
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select registrar_acta_completa('recepcion', jsonb_build_object('id_local', '10300000-0000-0000-0000-000000000003', 'vehiculo_id', (select id from vehiculos where codigo = 'DP176'),
  'conductor_id', :'ch_flota', 'lectura', 999999, 'combustible', '1/2', 'motivo', 'salida_libre', 'proximo_aceite_motor', 1005000,
  'firma_conductor', :firma, 'firma_responsable', :firma)) ->> 'numero' as rec2 \gset
reset role;
reset request.jwt.claim.sub;
select sincronizar_flota(:'flota'::jsonb) is not null as s2 \gset
select conductor_asignado_id is null as ok7 from vehiculos where codigo = 'DP176' \gset
\if :ok7 \else \echo 'FALLA: la sincronización deshizo el acta' \\ select 1/0; \endif
select sincronizar_flota(replace(:'flota', '0999999991', '0999999993')::jsonb) is not null as s3 \gset
select (select cedula from conductores where id = v.conductor_asignado_id) = '0999999993' as ok7b from vehiculos v where codigo = 'DP176' \gset
\if :ok7b \else \echo 'FALLA: no tomó el chofer nuevo que trajo flota' \\ select 1/0; \endif

\echo '--- 8. Revisiones 360: el técnico solo las ve con el permiso'
insert into mc_inspecciones (vehiculo_id, operador_id, calificacion, resultado)
values ((select id from vehiculos where codigo = 'MC002'), '61616161-6161-6161-6161-616161616161', 95, 'apto');
set role authenticated;
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';  -- técnico
select count(*) = 0 as ok8 from mc_inspecciones \gset
\if :ok8 \else \echo 'FALLA: el técnico ve revisiones sin permiso' \\ select 1/0; \endif
reset role;
update usuarios set permisos_extra = array_append(permisos_extra, 'revisiones_360') where id = '22222222-2222-2222-2222-222222222222';
set role authenticated;
select count(*) = 1 as ok8b from mc_inspecciones \gset
\if :ok8b \else \echo 'FALLA: con el permiso no ve las revisiones' \\ select 1/0; \endif
reset role;

\echo '--- 9. Descartar con motivo y anular'
set role authenticated;
set request.jwt.claim.sub = '10301030-1030-1030-1030-103010301030';
select guardar_chofer_nuevo(jsonb_build_object('cedula', '0922222222', 'nombres', 'Luis')) as cn2 \gset
select reservar_unidad_chofer_nuevo(:'cn2', (select id from vehiculos where codigo = 'DR012'));
select mover_chofer_nuevo(:'cn2', 'descartado', 'No se presentó a la prueba');
select etapa = 'descartado' and vehiculo_reservado_id is null as ok9 from choferes_nuevos where id = :'cn2' \gset
\if :ok9 \else \echo 'FALLA: descartar no libera la unidad' \\ select 1/0; \endif
select anular_chofer_nuevo(:'cn2', 'Registro de prueba');
reset role;
\echo 'PRUEBA 103 OK'
