-- Prueba del 066: cada tarea del plan preventivo es su propio trabajo del tempario (en la receta solo se elige el técnico). Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP on
set client_min_messages = warning;
do $$ begin
  assert not exists (select 1 from planes_mantenimiento_tareas where activo and intervencion_id is null), 'todas las tareas activas quedan con su trabajo';
  assert exists (select 1 from planes_mantenimiento_tareas pt join intervenciones i on i.id = pt.intervencion_id join sistemas s on s.id = i.sistema_id
                  where pt.descripcion = 'Cambio de aceite de motor' and i.nombre = 'CAMBIO DE ACEITE DE MOTOR' and s.taller = 'mecanica'
                    and i.horas_estandar = 0.5 and i.grupo = 'PREVENTIVO'), 'el trabajo se llama igual que la tarea, es de mecánica y tiene 0,5 h';
  assert (select count(*) from intervenciones where grupo = 'PREVENTIVO' and nombre = 'CAMBIO DE ACEITE DE MOTOR') = 1, 'no se duplican trabajos';
end $$;
-- Llega una tarea nueva al plan (por ejemplo, del Excel), todavía sin trabajo, y el supervisor la carga con su técnico
insert into planes_mantenimiento_tareas (plan_id, categoria, descripcion, acciones, orden)
  select id, 'MANTENIMIENTO', 'Revisión de   bandas del alternador', '{"48000":"I"}', 999 from planes_mantenimiento where nombre = 'Plan preventivo de plataformas';
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select abrir_ot(jsonb_build_object('id_local', gen_random_uuid(), 'vehiculo_id', (select id from vehiculos where codigo = 'DP1034'), 'lectura', 48100, 'motivo_ingreso', 'preventivo')) ->> 'ot_id' as ot \gset
select cargar_receta_preventiva(jsonb_build_object('orden_trabajo_id', :'ot', 'plan_id', (select id from planes_mantenimiento where nombre = 'Plan preventivo de plataformas'), 'km_intervalo', 48000,
  'tareas', (select jsonb_agg(id) from planes_mantenimiento_tareas where descripcion in ('Cambio de aceite de motor', 'Revisión de   bandas del alternador')),
  'tecnicos', jsonb_build_array(jsonb_build_object('tecnico_id', (select id from tecnicos where activo and especialidad in ('mecanica', 'ambas') order by nombres limit 1))))) as r \gset
reset role; reset request.jwt.claim.sub;
select set_config('p.r', :'r', false), set_config('p.ot', :'ot', false) \gset x
do $$ declare r jsonb := current_setting('p.r')::jsonb; begin
  assert (r->>'trabajos')::int = 2 and (r->>'hallazgos')::int = 0, r::text;
  assert exists (select 1 from intervenciones where nombre = 'REVISIÓN DE BANDAS DEL ALTERNADOR' and grupo = 'PREVENTIVO'), 'la tarea nueva crea su trabajo (sin espacios de más)';
  assert (select intervencion_id is not null from planes_mantenimiento_tareas where descripcion = 'Revisión de   bandas del alternador'), 'y queda enlazada en el plan';
  assert (select count(*) from ot_trabajos w join ot_trabajo_tecnicos tt on tt.trabajo_id = w.id and not tt.anulado
           where w.orden_trabajo_id = current_setting('p.ot')::uuid and w.origen = 'preventivo' and not w.anulado) = 2, 'los dos trabajos con su técnico';
  assert not has_function_privilege('authenticated', '_trabajo_de_tarea_plan(uuid)', 'execute'), 'la función interna no se llama desde la app';
end $$;
\echo Prueba 066: TODO OK
