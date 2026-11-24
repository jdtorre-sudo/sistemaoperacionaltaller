-- Prueba de la Fase 5: ausencias (solicitud del técnico y registro del supervisor), asistencia,
-- feriados trabajados, saldos, utilización y calendario, por rol.
\set ON_ERROR_STOP 1
update tecnicos set fecha_ingreso = current_date - 730, saldo_vacaciones_inicial = 10, saldo_vacaciones_fecha = current_date - 30 where codigo = 'M01';
set role authenticated;
-- ===== Técnico (M01) solicita vacaciones
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
select registrar_ausencia(jsonb_build_object('tipo','vacaciones','desde',current_date + 10,'hasta',current_date + 14,'motivo','Viaje familiar')) as solicitud \gset
select tipo, dias as dias_5, estado as solicitado, origen from ausencias where id = :'solicitud';
\echo '--- ESPERADO: no puede solicitar para otro técnico'
\set ON_ERROR_STOP 0
select registrar_ausencia(jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='M02'),'tipo','dia_libre','desde',current_date + 3));
\echo '--- ESPERADO: fechas que se cruzan'
select registrar_ausencia(jsonb_build_object('tipo','dia_libre','desde',current_date + 12));
\echo '--- ESPERADO: el técnico no aprueba'
select resolver_ausencia(:'solicitud', true, null);
\echo '--- ESPERADO: el técnico no registra asistencia'
select guardar_asistencia(current_date, '[]'::jsonb);
\set ON_ERROR_STOP 1

-- ===== Supervisor aprueba y registra
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select resolver_ausencia(:'solicitud', true, 'Aprobado');
select registrar_ausencia(jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='M02'),'tipo','dia_libre','desde',current_date + 3)) as libre \gset
select estado as aprobado_directo, origen from ausencias where id = :'libre';
\echo '--- ESPERADO: rechazo sin motivo'
select registrar_ausencia(jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='S01'),'tipo','permiso','desde',current_date + 1,'solicitud',true)) as pend \gset
\set ON_ERROR_STOP 0
select resolver_ausencia(:'pend', false, '');
\set ON_ERROR_STOP 1
select resolver_ausencia(:'pend', false, 'Hay mucho trabajo ese día');

-- ===== Feriado trabajado y asistencia
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
insert into feriados (fecha, nombre) values (current_date - 1, 'Feriado de prueba');
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select guardar_asistencia(current_date - 1, jsonb_build_array(
  jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='M01'),'estado','presente','turno_id',(select id from turnos where nombre='Lunes a viernes')),
  jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='M02'),'estado','atraso','turno_id',(select id from turnos where nombre='Lunes a viernes'),'horas_descuento',1.5),
  jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='S01'),'estado','presente','turno_id',(select id from turnos where nombre='Nocturno')),
  jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='S02'),'estado','presente','hora_entrada','09:00','hora_salida','13:30'),
  jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='M03'),'estado','falta'))) as filas;
select t.codigo, a.estado, a.horas_presentes, a.feriado from asistencia a join tecnicos t on t.id = a.tecnico_id order by 1;
\echo '--- ESPERADO: no se registra un día futuro'
\set ON_ERROR_STOP 0
select guardar_asistencia(current_date + 1, '[]'::jsonb);
\set ON_ERROR_STOP 1

-- ===== Saldos y utilización
select codigo, vacaciones_ganadas, vacaciones_tomadas, libres_ganados, libres_tomados from v_saldos_personal where codigo in ('M01','M02') order by 1;
select codigo, horas_presentes, dias_presente, faltas, atrasos from utilizacion_personal(current_date - 7, current_date) where codigo in ('M01','M02','M03') order by 1;
select jsonb_array_length(calendario_personal(current_date, current_date + 20)->'ausencias') as dias_con_ausencia;

-- ===== El técnico solo ve lo suyo
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
select count(*) as mis_filas_asistencia_1 from asistencia;
select count(*) as mis_saldos_1 from v_saldos_personal;
select count(*) as mis_ausencias_1 from ausencias;
\echo '--- ESPERADO: bodega (sin gestión de personal) no registra novedades'
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
\set ON_ERROR_STOP 0
insert into novedades_personal (fecha, tecnico_id, tipo) values (current_date, (select id from tecnicos where codigo='M01'), 'Capacitación');
\set ON_ERROR_STOP 1
