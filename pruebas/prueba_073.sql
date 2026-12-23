-- Prueba del 073: solicitudes de flota (SID) → programar / rechazar → OT con las fallas → avisos a SID.
-- Antes: reiniciar_bd.sh. Datos inventados (no son choferes reales).
-- 095: por defecto solo entran los turnos del coordinador; esta prueba usa también inspecciones reprobadas.
update sid_config set origenes = array['COORDINADOR','INSPECCION_REPROBADA','CHOFER'] where id = 1;
\set ON_ERROR_STOP 1
set client_min_messages = warning;
insert into vehiculos (id, codigo, placa, tipo_vehiculo_id, lectura_actual, propiedad)
select 'eeeeeeee-7373-0000-0000-000000000001', 'DP-T73', 'TST-0073', id, 1000, 'propio' from tipos_vehiculo limit 1;
insert into conductores (id, nombres, apellidos, cedula, externo_id) values ('eeeeeeee-7373-0000-0000-0000000000c1', 'CHOFER', 'DE PRUEBA', '0900000073', '9073');

-- Sin activar: no entra nada
do $$ begin assert (sid_recibir_turnos('{"turnos":[]}')->>'activo') = 'false', 'sin activar'; end $$;

set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select sid_activar(true);
reset role;

-- Llegan 4 turnos: dos de hoy del mismo carro, uno de ayer (no entra) y uno del coordinador
select sid_recibir_turnos(jsonb_build_object('server_time', to_char(now() at time zone 'America/Guayaquil', 'YYYY-MM-DD"T"HH24:MI:SS'), 'turnos', jsonb_build_array(
  jsonb_build_object('id', 7301, 'origen_solicitud', 'INSPECCION_REPROBADA', 'origen_solicitud_display', 'Inspección Visual Reprobada', 'prioridad', 'ALTA',
    'estado', 'PENDIENTE', 'fase_mantenimiento', 'PENDIENTE_APROBACION', 'motivo_mantenimiento', '',
    'fecha_solicitud', to_char(now() at time zone 'America/Guayaquil', 'YYYY-MM-DD"T"HH24:MI:SS'), 'actualizado', to_char(now() at time zone 'America/Guayaquil', 'YYYY-MM-DD"T"HH24:MI:SS'),
    'movil', jsonb_build_object('codigo', 'DP-T73', 'placa', 'TST-0073'), 'chofer', jsonb_build_object('id', 9073, 'nombre', 'CHOFER DE PRUEBA', 'cedula', '0900000073', 'telefono_wa', '593000000000'),
    'inspeccion_visual', jsonb_build_object('puntaje', 60, 'kilometraje', 1200, 'fallas_vehiculo', jsonb_build_array('Aros fisurados', 'Compuerta trasera no cierra'),
      'fallas_conductor', jsonb_build_array('Sin uniforme'), 'fotos', jsonb_build_array(jsonb_build_object('campo', 'plataforma', 'url', 'https://ejemplo.invalid/f1.jpg'))),
    'alertas_accesorios', jsonb_build_array(jsonb_build_object('accesorios_faltantes', 'Extintor'))),
  jsonb_build_object('id', 7302, 'origen_solicitud', 'INSPECCION_REPROBADA', 'prioridad', 'MEDIA', 'estado', 'PENDIENTE',
    'fecha_solicitud', to_char(now() at time zone 'America/Guayaquil', 'YYYY-MM-DD"T"HH24:MI:SS'),
    'movil', jsonb_build_object('codigo', 'DP-T73'), 'chofer', jsonb_build_object('id', 9073),
    'inspeccion_visual', jsonb_build_object('fallas_vehiculo', jsonb_build_array('Aros fisurados', 'Luz de freno quemada'))),
  jsonb_build_object('id', 7303, 'origen_solicitud', 'INSPECCION_REPROBADA', 'estado', 'PENDIENTE',
    'fecha_solicitud', to_char((now() - interval '2 days') at time zone 'America/Guayaquil', 'YYYY-MM-DD"T"HH24:MI:SS'), 'movil', jsonb_build_object('codigo', 'DP-T73')),
  jsonb_build_object('id', 7304, 'origen_solicitud', 'COORDINADOR', 'prioridad', 'ALTA', 'estado', 'PENDIENTE', 'inspeccion_visual', null,
    'motivo_mantenimiento', 'Unidad asignada a MANTENIMIENTO desde Control de Flota',
    'fecha_solicitud', to_char(now() at time zone 'America/Guayaquil', 'YYYY-MM-DD"T"HH24:MI:SS'), 'movil', jsonb_build_object('codigo', 'NO-EXISTE'))
))) as recibido;

do $$ begin
  assert (select count(*) from sid_turnos) = 3, 'el de hace 2 días no entra';
  assert (select fallas from sid_turnos where sid_id = 7301) = array['Aros fisurados', 'Compuerta trasera no cierra'], 'fallas';
  assert (select conductor_id from sid_turnos where sid_id = 7301) = 'eeeeeeee-7373-0000-0000-0000000000c1', 'chofer por id de SID';
  assert (select vehiculo_id from sid_turnos where sid_id = 7301) = 'eeeeeeee-7373-0000-0000-000000000001', 'vehículo por código';
  assert (select accesorios from sid_turnos where sid_id = 7301) = 'Extintor', 'accesorios';
  assert (select fallas from sid_turnos where sid_id = 7304) = array['Unidad asignada a MANTENIMIENTO desde Control de Flota'], 'coordinador: el motivo como falla';
  assert (select vehiculo_id from sid_turnos where sid_id = 7304) is null, 'vehículo desconocido queda sin enlazar';
  assert (select count(*) from sid_eventos where accion = 'vincular') = 3, 'vincular al recibir';
  assert (select count(*) from notificaciones where tipo = 'sid') >= 1, 'aviso al asesor';
  assert (select ultimo_server_time from sid_config) is not null, 'guarda la hora del servidor';
end $$;

-- Repetir la misma respuesta no duplica
select sid_recibir_turnos(jsonb_build_object('turnos', jsonb_build_array(jsonb_build_object('id', 7301, 'estado', 'PENDIENTE', 'fecha_solicitud', '2020-01-01T00:00:00'))));
do $$ begin assert (select count(*) from sid_turnos) = 3; assert (select count(*) from sid_eventos) = 3; end $$;

-- Cloudflare toma los avisos: uno por turno
do $$ declare n int; begin
  select count(*) into n from sid_tomar_eventos(20);
  assert n = 3, 'uno por turno: ' || n;
  assert (select count(*) from sid_tomar_eventos(20)) = 0, 'ya tomados';
  perform sid_resultado_evento(id, true, 200, '{"status":"ok"}') from sid_eventos where sid_id in (7301, 7302);
  perform sid_resultado_evento(id, false, 500, 'caído') from sid_eventos where sid_id = 7304;
  assert (select estado from sid_eventos where sid_id = 7304) = 'error', 'error se reintenta';
end $$;

-- Programar y rechazar (asesor / maestro)
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
do $$ begin perform sid_programar(array[(select id from sid_turnos where sid_id = 7301)], now() - interval '3 days'); raise exception 'no debía'; exception when others then assert sqlerrm like '%ya pasó%', sqlerrm; end $$;
select sid_programar(array[(select id from sid_turnos where sid_id = 7301)], now() + interval '2 hours', 'Bahía 2');
do $$ begin perform sid_rechazar(array[(select id from sid_turnos where sid_id = 7304)], ''); raise exception 'no debía'; exception when others then assert sqlerrm like '%motivo%', sqlerrm; end $$;
select sid_rechazar(array[(select id from sid_turnos where sid_id = 7304)], 'La unidad ya está en el taller');
reset role;
do $$ begin
  assert (select estado from sid_turnos where sid_id = 7301) = 'programado';
  assert (select cuerpo->>'observaciones' from sid_eventos where sid_id = 7301 and accion = 'aprobar') = 'Bahía 2';
  assert (select cuerpo ? 'hora_llegada_programada' from sid_eventos where sid_id = 7301 and accion = 'aprobar');
  assert (select estado from sid_turnos where sid_id = 7304) = 'rechazado';
  assert (select count(*) from sid_eventos where sid_id = 7304 and accion = 'rechazar') = 1;
end $$;

-- Llega el carro: se abre la OT con la solicitud 7301; la 7302 se agrega a esa OT
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select abrir_ot(jsonb_build_object('id_local', gen_random_uuid(), 'vehiculo_id', 'eeeeeeee-7373-0000-0000-000000000001', 'lectura', 1200,
  'solicitudes', jsonb_build_array(jsonb_build_object('descripcion', 'Aros fisurados', 'taller_sugerido', 'mecanica'), jsonb_build_object('descripcion', 'Compuerta trasera no cierra', 'taller_sugerido', 'soldadura')),
  'sid_turnos', jsonb_build_array((select id from sid_turnos where sid_id = 7301)))) ->> 'ot_numero' as ot \gset
select sid_agregar_a_ot(array[(select id from sid_turnos where sid_id = 7302)], (select id from ordenes_trabajo where numero = :'ot')) as lineas_nuevas;
reset role;
do $$ declare v_ot uuid := (select orden_trabajo_id from sid_turnos where sid_id = 7301); begin
  assert (select estado from sid_turnos where sid_id = 7301) = 'en_ot';
  assert (select orden_trabajo_id from sid_turnos where sid_id = 7302) = v_ot, 'la 7302 en la misma OT';
  assert (select string_agg(descripcion, ' | ' order by numero_linea) from ot_solicitudes where orden_trabajo_id = v_ot)
         = 'Aros fisurados | Compuerta trasera no cierra | Luz de freno quemada', 'no repite “Aros fisurados”';
  assert (select string_agg(accion, ',' order by id) from sid_eventos where sid_id = 7301) = 'vincular,aprobar,vincular,iniciar', 'programado: sin segundo aprobar';
  assert (select string_agg(accion, ',' order by id) from sid_eventos where sid_id = 7302) = 'vincular,aprobar,vincular,iniciar', 'nuevo: aprueba al entrar';
  assert (select cuerpo->>'numero_orden_externa' from sid_eventos where sid_id = 7301 and accion = 'vincular' order by id desc limit 1) like 'OT-%';
  assert (select cuerpo->>'fase_mantenimiento' from sid_eventos where sid_id = 7301 and accion = 'iniciar') = 'EN_RECEPCION';
end $$;

-- Cambios de estado de la OT → fase; entregar → finalizar
update ordenes_trabajo set estado = 'cotizando' where numero = :'ot';
update ordenes_trabajo set estado = 'en_reparacion' where numero = :'ot';
do $$ begin
  assert (select count(*) from sid_eventos where sid_id = 7301 and accion = 'fase') = 2;
  assert (select cuerpo->>'fase_personalizada' from sid_eventos where sid_id = 7301 and accion = 'fase' order by id limit 1) = 'Cotizando';
  assert (select cuerpo->>'fase_mantenimiento' from sid_eventos where sid_id = 7302 and accion = 'fase' order by id desc limit 1) = 'EN_REPARACION';
end $$;
alter table ordenes_trabajo disable trigger user;
alter table ordenes_trabajo enable trigger t8_sid_ot;
update ordenes_trabajo set estado = 'entregado' where numero = :'ot';
alter table ordenes_trabajo enable trigger user;
do $$ begin
  assert (select estado from sid_turnos where sid_id = 7301) = 'cerrado';
  assert (select cuerpo->>'tipo_mantenimiento' from sid_eventos where sid_id = 7301 and accion = 'finalizar') = 'CORRECTIVO';
  assert (select cuerpo->>'descripcion' from sid_eventos where sid_id = 7301 and accion = 'finalizar') like '%Aros fisurados: pendiente%';
end $$;

-- Los avisos de un turno salen en orden (el siguiente solo cuando el anterior se mandó)
do $$ declare e record; n int := 0; begin
  loop
    select * into e from sid_tomar_eventos(50) where sid_id = 7301 limit 1;
    exit when e.id is null;
    perform sid_resultado_evento(e.id, true, 200, 'ok'); n := n + 1;
  end loop;
  assert n = 6, 'quedaban 6 avisos de la 7301: ' || n;
  assert (select string_agg(estado, ',') from (select distinct estado from sid_eventos where sid_id = 7301) x) = 'enviado';
end $$;

-- SID cancela un turno programado → se cierra aquí; uno en OT no se toca
select sid_recibir_turnos(jsonb_build_object('turnos', jsonb_build_array(
  jsonb_build_object('id', 7305, 'origen_solicitud', 'CHOFER', 'estado', 'PENDIENTE', 'fecha_solicitud', to_char(now() at time zone 'America/Guayaquil', 'YYYY-MM-DD"T"HH24:MI:SS'),
    'movil', jsonb_build_object('codigo', 'DP-T73'), 'motivo_mantenimiento', 'Ruido en la caja'))));
select sid_recibir_turnos(jsonb_build_object('turnos', jsonb_build_array(jsonb_build_object('id', 7305, 'estado', 'CANCELADO'))));
do $$ begin assert (select estado from sid_turnos where sid_id = 7305) = 'cancelado'; end $$;

-- OT anulada → la solicitud vuelve a programado (para abrir otra)
insert into sid_turnos (sid_id, origen, estado, vehiculo_id, fallas) values (7306, 'CHOFER', 'programado', 'eeeeeeee-7373-0000-0000-000000000001', array['Frenos largos']);
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select abrir_ot(jsonb_build_object('id_local', gen_random_uuid(), 'vehiculo_id', 'eeeeeeee-7373-0000-0000-000000000001', 'lectura', 1300,
  'sid_turnos', jsonb_build_array((select id from sid_turnos where sid_id = 7306)))) ->> 'ot_numero' as ot2 \gset
reset role;
update ordenes_trabajo set anulado = true, anulado_motivo = 'prueba' where numero = :'ot2';
do $$ begin
  assert (select estado from sid_turnos where sid_id = 7306) = 'programado';
  assert (select orden_trabajo_id from sid_turnos where sid_id = 7306) is null;
  assert (select cuerpo->>'fase_personalizada' from sid_eventos where sid_id = 7306 order by id desc limit 1) = 'OT anulada, por reprogramar';
end $$;

-- Permisos: el técnico ve pero no programa; Cloudflare-only no se llama con sesión
set role authenticated;
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
do $$ begin perform sid_programar(array[(select id from sid_turnos where sid_id = 7306)], now() + interval '1 hour'); raise exception 'no debía'; exception when others then assert sqlerrm like '%asesor de servicios%', sqlerrm; end $$;
do $$ begin assert (select count(*) from v_sid_turnos) >= 5, 'el técnico ve las solicitudes'; end $$;
do $$ begin perform sid_recibir_turnos('{}'); raise exception 'no debía'; exception when insufficient_privilege then null; end $$;
reset role;
\echo Prueba 073: TODO OK
