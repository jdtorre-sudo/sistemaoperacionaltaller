-- Prueba del 059: alertas de actas, rol coordinador de flota y recetas preventivas. Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP 1
\set flota `cat pruebas/flota_api_prueba.json`
-- ---------------------------------------------------------------- Rol coordinador de flota
-- (la coordinadora de flota viene en usuarios_prueba.sql: coordinador@taller.local)
set role authenticated; set request.jwt.claim.sub = '59595959-5959-5959-5959-595959595959';
do $$ begin
  assert not tiene_permiso('operar_ot') and not tiene_permiso('actas'), 'el coordinador no opera OT ni hace actas';
  assert (select count(*) from v_actas_por_unidad) > 0, 'el coordinador ve la última acta de cada unidad';
  begin perform abrir_ot(jsonb_build_object('id_local', gen_random_uuid(), 'vehiculo_id', (select id from vehiculos where codigo = 'DP151'), 'lectura', 999999, 'motivo_ingreso', 'correctivo'));
        raise exception 'debió fallar';
  exception when others then assert sqlerrm not like 'debió fallar', sqlerrm; end;
end $$;
reset role; reset request.jwt.claim.sub;

-- ---------------------------------------------------------------- Alertas de actas
-- Sin plazo cumplido todavía: nada de cambio de chofer
select revisar_alertas_actas() as primera;
do $$ begin assert not exists (select 1 from actas_alertas where tipo = 'cambio_chofer'), 'dentro de las 24 horas no hay alerta de cambio de chofer'; end $$;
-- Hace 2 días el sistema de flota cambió el chofer de DP151, y se abrió una OT de DC001 sin acta de recepción
update vehiculos set conductor_asignado_id = (select id from conductores where cedula = '0912345678') where codigo = 'DP151';
update vehiculos set conductor_cambio_en = now() - interval '2 days' where codigo = 'DP151';
set role authenticated; set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select abrir_ot(jsonb_build_object('id_local', '59000000-0000-0000-0000-000000000001', 'vehiculo_id', (select id from vehiculos where codigo = 'DC001'), 'lectura', 999999, 'motivo_ingreso', 'correctivo')) ->> 'ot_numero' as ot \gset
reset role; reset request.jwt.claim.sub;
update ordenes_trabajo set fecha_apertura = now() - interval '2 days' where numero = :'ot';
select revisar_alertas_actas() as segunda;
do $$ begin
  assert exists (select 1 from actas_alertas a join vehiculos v on v.id = a.vehiculo_id where a.tipo = 'cambio_chofer' and v.codigo = 'DP151' and a.resuelta_en is null), 'cambio de chofer sin acta de entrega';
  assert exists (select 1 from actas_alertas a join vehiculos v on v.id = a.vehiculo_id where a.tipo = 'ot_sin_recepcion' and v.codigo = 'DC001' and a.resuelta_en is null), 'ingreso al taller sin acta de recepción';
  assert exists (select 1 from notificaciones n join usuarios u on u.id = n.usuario_id where n.tipo = 'actas' and u.rol = 'controlista' and n.titulo like 'Cambio de chofer sin acta de entrega%'), 'el controlista recibe el aviso';
  assert not exists (select 1 from notificaciones n join usuarios u on u.id = n.usuario_id where n.tipo = 'actas' and u.rol = 'tecnico'), 'el técnico no recibe avisos de actas';
end $$;
-- Repetir la revisión no repite alertas ni avisos
do $$ begin perform set_config('prueba.n', (select count(*)::text from notificaciones where tipo = 'actas'), false); perform set_config('prueba.a', (select count(*)::text from actas_alertas), false); end $$;
select revisar_alertas_actas() as tercera;
do $$ begin
  assert (select count(*) from actas_alertas) = current_setting('prueba.a')::bigint, 'no se duplican las alertas';
  assert (select count(*) from notificaciones where tipo = 'actas') = current_setting('prueba.n')::bigint, 'no se repiten los avisos';
end $$;
-- El controlista hace la entrega al chofer nuevo: la alerta se resuelve sola (en la próxima sincronización de flota)
set role authenticated; set request.jwt.claim.sub = '55555555-5555-5555-5555-555555555555';
select registrar_acta_completa('entrega', jsonb_build_object('id_local', gen_random_uuid(), 'vehiculo_id', (select id from vehiculos where codigo = 'DP151'),
  'conductor_id', (select id from conductores where cedula = '0912345678'), 'fecha_hora', now(), 'lectura', 999999, 'combustible', '1/2', 'motivo', 'contratacion',
  'checklist', '[]'::jsonb, 'danos', '[]'::jsonb, 'llantas', '[]'::jsonb, 'firma_conductor', 'data:image/png;base64,AAAA', 'firma_responsable', 'data:image/png;base64,AAAA')) ->> 'numero' as acta;
reset role; reset request.jwt.claim.sub;
select sincronizar_flota(:'flota'::jsonb) ->> 'total' as sincronizada;
do $$ begin
  assert exists (select 1 from actas_alertas a join vehiculos v on v.id = a.vehiculo_id where a.tipo = 'cambio_chofer' and v.codigo = 'DP151' and a.resuelta_en is not null), 'con el acta, la alerta queda resuelta (no se borra)';
  assert (select ultima_tipo from v_actas_por_unidad where codigo = 'DP151') = 'entrega' and (select dias_sin_acta from v_actas_por_unidad where codigo = 'DP151') = 0, 'el tablero muestra la última acta';
end $$;
-- Solo el maestro cambia los plazos
set role authenticated; set request.jwt.claim.sub = '55555555-5555-5555-5555-555555555555';
do $$ begin
  begin perform guardar_parametros_actas(12, 15); raise exception 'debió fallar';
  exception when others then assert sqlerrm like 'Solo el maestro%', sqlerrm; end;
  begin insert into actas_alertas (tipo, vehiculo_id) select 'sin_acta_dias', id from vehiculos limit 1; raise exception 'debió fallar';
  exception when insufficient_privilege then null; end;
end $$;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select guardar_parametros_actas(12, 15);
reset role; reset request.jwt.claim.sub;
do $$ begin assert (select horas_gracia || '|' || dias_sin_acta from parametros_actas) = '12|15', 'el maestro cambió los plazos'; end $$;

-- ---------------------------------------------------------------- Recetas preventivas
do $$ begin
  assert (select count(*) from planes_mantenimiento_tareas t join planes_mantenimiento p on p.id = t.plan_id where p.nombre = 'Plan preventivo de plataformas') = 48, 'el plan del Excel trae 48 tareas';
  assert (select acciones->>'24000' from planes_mantenimiento_tareas where descripcion = 'Cambio de aceite de corona') = 'C', 'aceite de corona: cambio a los 24K';
  assert (select acciones ? '6000' from planes_mantenimiento_tareas where descripcion = 'Cambio de aceite de corona') = false, 'aceite de corona: nada a los 6K';
  assert (select acciones->>'120000' from planes_mantenimiento_tareas where descripcion = 'Cambio de batería') is null and (select acciones->>'36000' from planes_mantenimiento_tareas where descripcion = 'Cambio de batería') = 'C', 'batería: cambio a los 36K';
end $$;
-- El maestro enlaza el aceite de motor con un trabajo del tempario
set role authenticated; set request.jwt.claim.sub = '55555555-5555-5555-5555-555555555555';
do $$ begin
  begin perform enlazar_tarea_plan((select id from planes_mantenimiento_tareas where descripcion = 'Cambio de aceite de motor'), (select id from intervenciones limit 1)); raise exception 'debió fallar';
  exception when others then assert sqlerrm like 'Solo el maestro%', sqlerrm; end;
end $$;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select enlazar_tarea_plan((select id from planes_mantenimiento_tareas where descripcion = 'Cambio de aceite de motor'),
                          (select i.id from intervenciones i join sistemas s on s.id = i.sistema_id where s.taller = 'mecanica' order by i.nombre limit 1));
-- El supervisor carga la receta 24K en la OT de DC001: desde el 066 las tres tareas entran como trabajos (cada una tiene su trabajo en el tempario)
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
do $$ begin
  begin perform cargar_receta_preventiva(jsonb_build_object('orden_trabajo_id', (select id from ordenes_trabajo where numero = current_setting('prueba.ot', true)), 'plan_id', gen_random_uuid(), 'km_intervalo', 24000, 'tareas', '[]'::jsonb));
        raise exception 'debió fallar';
  exception when others then assert sqlerrm not like 'debió fallar', sqlerrm; end;
end $$;
select cargar_receta_preventiva(jsonb_build_object('orden_trabajo_id', (select id from ordenes_trabajo where numero = :'ot'), 'plan_id', (select id from planes_mantenimiento limit 1), 'km_intervalo', 24000,
  'tareas', (select jsonb_agg(id) from planes_mantenimiento_tareas where descripcion in ('Cambio de aceite de motor', 'Cambio de aceite de corona', 'Reajuste de pernos de rueda')),
  'tecnicos', jsonb_build_array(jsonb_build_object('tecnico_id', (select id from tecnicos where activo and especialidad in ('mecanica', 'ambas') order by nombres limit 1))))) as r1 \gset
\echo :r1
-- Cargarla otra vez no duplica
select cargar_receta_preventiva(jsonb_build_object('orden_trabajo_id', (select id from ordenes_trabajo where numero = :'ot'), 'plan_id', (select id from planes_mantenimiento limit 1), 'km_intervalo', 24000,
  'tareas', (select jsonb_agg(id) from planes_mantenimiento_tareas where descripcion in ('Cambio de aceite de motor', 'Cambio de aceite de corona')),
  'tecnicos', jsonb_build_array(jsonb_build_object('tecnico_id', (select id from tecnicos where activo and especialidad in ('mecanica', 'ambas') order by nombres limit 1))))) ->> 'repetidas' as repetidas;
-- Intervalo que no existe
do $$ begin
  begin perform cargar_receta_preventiva(jsonb_build_object('orden_trabajo_id', (select id from ordenes_trabajo order by creado_en desc limit 1), 'plan_id', (select id from planes_mantenimiento limit 1), 'km_intervalo', 25000,
          'tareas', (select jsonb_agg(id) from planes_mantenimiento_tareas limit 1))); raise exception 'debió fallar';
  exception when others then assert sqlerrm like 'Intervalo no válido%', sqlerrm; end;
end $$;
reset role; reset request.jwt.claim.sub;
do $$ declare v_ot uuid := (select id from ordenes_trabajo order by creado_en desc limit 1); begin
  assert (select count(*) from ot_trabajos where orden_trabajo_id = v_ot and origen = 'preventivo' and not anulado) = 3, 'tres trabajos preventivos (066: cada tarea es su trabajo)';
  assert exists (select 1 from ot_trabajos where orden_trabajo_id = v_ot and origen = 'preventivo' and observacion = 'Preventivo 24K · Cambio: Cambio de aceite de motor'), 'el trabajo dice el intervalo y la tarea';
  assert (select count(*) from ot_hallazgos where orden_trabajo_id = v_ot and descripcion like 'Preventivo 24K%') = 0, 'ya no quedan hallazgos: todo entra como trabajo';
  assert exists (select 1 from ot_trabajos where orden_trabajo_id = v_ot and observacion = 'Preventivo 24K · Ajuste: Reajuste de pernos de rueda'), 'el trabajo dice si es cambio, ajuste o inspección';
  assert (select count(*) from ot_recetas_cargadas where orden_trabajo_id = v_ot) = 2, 'queda constancia de cada receta cargada';
end $$;
-- Volver a guardar el plan (por ejemplo, desde el Excel) conserva el enlace al tempario y desactiva lo que ya no viene
select guardar_plan_mantenimiento(jsonb_build_object('nombre', 'Plan preventivo de plataformas', 'intervalo_km', 6000, 'ciclo_km', 120000,
  'tareas', jsonb_build_array(jsonb_build_object('categoria', 'MANTENIMIENTO', 'descripcion', 'Cambio de aceite de motor', 'acciones', jsonb_build_object('6000', 'C'))))) ->> 'tareas' as tareas;
do $$ begin
  assert (select intervencion_id is not null from planes_mantenimiento_tareas where descripcion = 'Cambio de aceite de motor'), 'el enlace al tempario se conserva';
  assert (select count(*) from planes_mantenimiento_tareas where activo) = 1 and (select count(*) from planes_mantenimiento_tareas) = 48, 'las demás quedan desactivadas, no borradas';
end $$;
\echo 'Prueba 059: TODO OK'
