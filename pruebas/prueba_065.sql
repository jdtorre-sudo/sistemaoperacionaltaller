-- Prueba del 065: en la receta se elige el trabajo del tempario (y su técnico) para tareas sin enlace. Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP on
set client_min_messages = warning;
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';  -- supervisor (no edita catálogos)
select abrir_ot(jsonb_build_object('id_local', gen_random_uuid(), 'vehiculo_id', (select id from vehiculos where codigo = 'DP1034'), 'lectura', 48100, 'motivo_ingreso', 'preventivo')) ->> 'ot_id' as ot \gset
select id as t_motor from planes_mantenimiento_tareas where descripcion = 'Cambio de aceite de motor' \gset
select id as t_corona from planes_mantenimiento_tareas where descripcion = 'Cambio de aceite de corona' \gset
select i.id as int_a from intervenciones i join sistemas s on s.id = i.sistema_id where s.taller = 'mecanica' and i.activo order by i.nombre limit 1 \gset
select i.id as int_sold from intervenciones i join sistemas s on s.id = i.sistema_id where s.taller = 'soldadura' and i.activo order by i.nombre limit 1 \gset
select id as tec from tecnicos where activo and especialidad in ('mecanica', 'ambas') order by nombres limit 1 \gset
select set_config('p.ot', :'ot', false), set_config('p.tm', :'t_motor', false), set_config('p.tc', :'t_corona', false), set_config('p.ia', :'int_a', false),
       set_config('p.is', :'int_sold', false), set_config('p.tec', :'tec', false) \gset x
do $$ declare r jsonb; v_plan uuid := (select id from planes_mantenimiento where nombre = 'Plan preventivo de plataformas'); begin
  assert (select intervencion_id from planes_mantenimiento_tareas where id = current_setting('p.tm')::uuid) <> current_setting('p.ia')::uuid, 'la tarea empieza con su propio trabajo (066)';
  -- Un trabajo de soldadura no vale
  begin perform cargar_receta_preventiva(jsonb_build_object('orden_trabajo_id', current_setting('p.ot'), 'plan_id', v_plan, 'km_intervalo', 48000,
          'tareas', jsonb_build_array(current_setting('p.tm')), 'intervencion_por_tarea', jsonb_build_object(current_setting('p.tm'), current_setting('p.is'))));
        raise exception 'debió fallar';
  exception when others then assert sqlerrm like 'Uno de los trabajos elegidos%', sqlerrm; end;
  -- Aceite de motor con el trabajo elegido aquí y su técnico; corona sin elegir → entra con su propio trabajo (066). Pide recordar, pero el supervisor no edita catálogos
  r := cargar_receta_preventiva(jsonb_build_object('orden_trabajo_id', current_setting('p.ot'), 'plan_id', v_plan, 'km_intervalo', 48000,
         'tareas', jsonb_build_array(current_setting('p.tm'), current_setting('p.tc')),
         'intervencion_por_tarea', jsonb_build_object(current_setting('p.tm'), current_setting('p.ia')),
         'tecnicos_por_tarea', jsonb_build_object(current_setting('p.tm'), jsonb_build_array(jsonb_build_object('tecnico_id', current_setting('p.tec')))),
         'tecnicos', jsonb_build_array(jsonb_build_object('tecnico_id', current_setting('p.tec'))),
         'recordar_enlaces', true));
  assert (r->>'trabajos')::int = 2 and (r->>'hallazgos')::int = 0 and (r->>'enlaces')::int = 0, r::text;
  assert exists (select 1 from ot_trabajos w join ot_trabajo_tecnicos tt on tt.trabajo_id = w.id and not tt.anulado
                  where w.orden_trabajo_id = current_setting('p.ot')::uuid and w.intervencion_id = current_setting('p.ia')::uuid and w.origen = 'preventivo'
                    and tt.tecnico_id = current_setting('p.tec')::uuid), 'la tarea entra como trabajo con su técnico';
  assert (select intervencion_id from planes_mantenimiento_tareas where id = current_setting('p.tm')::uuid) <> current_setting('p.ia')::uuid, 'el supervisor no cambia el plan';
end $$;
-- El maestro carga en otra OT y guarda el enlace en el plan
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select abrir_ot(jsonb_build_object('id_local', gen_random_uuid(), 'vehiculo_id', (select id from vehiculos where codigo = 'DC001'), 'lectura', 999999, 'motivo_ingreso', 'preventivo')) ->> 'ot_id' as ot2 \gset
select (cargar_receta_preventiva(jsonb_build_object('orden_trabajo_id', :'ot2', 'plan_id', (select id from planes_mantenimiento where nombre = 'Plan preventivo de plataformas'), 'km_intervalo', 48000,
  'tareas', jsonb_build_array(:'t_motor'), 'intervencion_por_tarea', jsonb_build_object(:'t_motor', :'int_a'),
  'tecnicos', jsonb_build_array(jsonb_build_object('tecnico_id', :'tec')), 'recordar_enlaces', true)) ->> 'enlaces') as enlaces \gset
reset role; reset request.jwt.claim.sub;
do $$ begin
  assert (select intervencion_id from planes_mantenimiento_tareas where id = current_setting('p.tm')::uuid) = current_setting('p.ia')::uuid, 'el maestro deja el enlace guardado en el plan';
end $$;
\echo Prueba 065: TODO OK
