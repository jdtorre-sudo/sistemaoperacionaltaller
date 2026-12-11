-- 066 · Receta preventiva: cada tarea del plan es su propio trabajo (para ponerle técnico directo).
-- Antes había que elegir un trabajo del tempario y salían actividades que no tenían que ver (ej. cañerías para "Cambio de aceite").
-- Ahora, si la tarea no tiene trabajo, se crea uno en el tempario con el MISMO nombre de la tarea, dentro de
-- "Lubricación / preventivo" (mecánica), con 0,5 h estándar (revíselas en Tempario: grupo PREVENTIVO).
-- Ejecutar en Supabase → SQL Editor, después del 065. Se puede correr más de una vez.

-- Trabajo del tempario de una tarea del plan (lo crea y lo enlaza si no existe). Uso interno.
create or replace function _trabajo_de_tarea_plan(p_tarea uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare t planes_mantenimiento_tareas; v_sis uuid; v_int uuid; v_nom text;
begin
  select * into t from planes_mantenimiento_tareas where id = p_tarea;
  if t.id is null then return null; end if;
  if t.intervencion_id is not null then return t.intervencion_id; end if;
  select id into v_sis from sistemas where taller = 'mecanica' and activo and (nombre ilike '%preventiv%' or nombre ilike '%lubric%')
   order by (nombre ilike '%preventiv%') desc, orden limit 1;
  if v_sis is null then
    insert into sistemas (nombre, taller, orden) values ('Lubricación / preventivo', 'mecanica', 900) returning id into v_sis;
  end if;
  v_nom := upper(regexp_replace(trim(t.descripcion), '\s+', ' ', 'g'));
  select id into v_int from intervenciones where sistema_id = v_sis and activo and upper(nombre) = v_nom order by creado_en limit 1;
  if v_int is null then
    insert into intervenciones (sistema_id, nombre, horas_estandar, orden, grupo, nota)
    values (v_sis, v_nom, 0.5, 900, 'PREVENTIVO', 'Creado solo desde el plan preventivo (066). Revise las horas estándar.')
    returning id into v_int;
  end if;
  update planes_mantenimiento_tareas set intervencion_id = v_int, actualizado_en = now() where id = t.id;
  return v_int;
end $$;
revoke all on function _trabajo_de_tarea_plan(uuid) from public, anon, authenticated;

-- Todas las tareas activas que hoy no tienen trabajo quedan con el suyo
do $$ declare r record; begin
  for r in select id from planes_mantenimiento_tareas where activo and intervencion_id is null loop perform _trabajo_de_tarea_plan(r.id); end loop;
end $$;

create or replace function cargar_receta_preventiva(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_ot uuid := (p->>'orden_trabajo_id')::uuid; v_plan planes_mantenimiento; v_km numeric := (p->>'km_intervalo')::numeric;
        v_clave text; t record; v_int uuid; v_enl int := 0; v_trab int := 0; v_hall int := 0; v_ya int := 0; v_etq text;
begin
  if not tiene_permiso('operar_ot') then raise exception 'Solo el supervisor carga la receta preventiva.'; end if;
  if not ot_abierta(v_ot) then raise exception 'La OT está cerrada o anulada: ya no se puede modificar.'; end if;
  select * into v_plan from planes_mantenimiento where id = (p->>'plan_id')::uuid and activo;
  if v_plan.id is null then raise exception 'Plan preventivo no encontrado.'; end if;
  if v_km is null or v_km <= 0 or mod(v_km, v_plan.intervalo_km) <> 0 or v_km > v_plan.ciclo_km then raise exception 'Intervalo no válido para el plan %.', v_plan.nombre; end if;
  if jsonb_typeof(p->'tareas') is distinct from 'array' or jsonb_array_length(p->'tareas') = 0 then raise exception 'Elija al menos una tarea.'; end if;
  v_clave := (v_km / 1000)::int || 'K';
  -- Enlaces elegidos en la ventana para tareas sin trabajo del tempario: deben ser trabajos activos de mecánica
  if exists (select 1 from jsonb_each_text(coalesce(p->'intervencion_por_tarea', '{}'::jsonb)) x
              where nullif(x.value, '') is not null and not exists (select 1 from intervenciones i join sistemas s on s.id = i.sistema_id
                                  where i.id = x.value::uuid and i.activo and s.taller = 'mecanica')) then
    raise exception 'Uno de los trabajos elegidos no existe o no es de mecánica.';
  end if;
  for t in
    select pt.*, coalesce(pt.acciones->>(v_km::bigint)::text, '') as accion
      from planes_mantenimiento_tareas pt
     where pt.plan_id = v_plan.id and pt.activo and pt.id in (select (x #>> '{}')::uuid from jsonb_array_elements(p->'tareas') x)
     order by pt.orden
  loop
    v_etq := 'Preventivo ' || v_clave || ' · ' || case t.accion when 'C' then 'Cambio' when 'RCS' then 'Si la inspección lo indica' when 'A' then 'Ajuste' when 'I' then 'Inspección' else 'Tarea' end || ': ' || t.descripcion;
    -- Trabajo de la tarea: el elegido, el enlazado o (066) uno nuevo con el mismo nombre de la tarea
    v_int := coalesce(nullif(p->'intervencion_por_tarea'->>(t.id::text), '')::uuid, t.intervencion_id, _trabajo_de_tarea_plan(t.id));
    -- Recordar el enlace en el plan (solo quien edita catálogos, y si se pidió)
    if v_int is not null and t.intervencion_id is distinct from v_int and coalesce((p->>'recordar_enlaces')::boolean, false) and tiene_permiso('editar_catalogos') then
      update planes_mantenimiento_tareas set intervencion_id = v_int, actualizado_en = now(), actualizado_por = usuario_actual() where id = t.id;
      v_enl := v_enl + 1;
    end if;
    if v_int is not null then
      -- No repetir el mismo trabajo preventivo en la OT
      if exists (select 1 from ot_trabajos w where w.orden_trabajo_id = v_ot and not w.anulado and w.intervencion_id = v_int and w.origen = 'preventivo') then
        v_ya := v_ya + 1; continue;
      end if;
      perform guardar_trabajo(jsonb_build_object('orden_trabajo_id', v_ot, 'intervencion_id', v_int, 'cantidad', 0, 'origen', 'preventivo',
                                                 'observacion', v_etq, 'tecnicos', coalesce(nullif(p->'tecnicos_por_tarea'->(t.id::text), '[]'::jsonb), p->'tecnicos', '[]'::jsonb)));
      v_trab := v_trab + 1;
    else
      if exists (select 1 from ot_hallazgos h where h.orden_trabajo_id = v_ot and h.descripcion = v_etq) then v_ya := v_ya + 1; continue; end if;
      insert into ot_hallazgos (orden_trabajo_id, descripcion, taller, estado) values (v_ot, v_etq, 'mecanica', 'pendiente');
      v_hall := v_hall + 1;
    end if;
  end loop;
  insert into ot_recetas_cargadas (orden_trabajo_id, plan_id, km_intervalo, trabajos, hallazgos) values (v_ot, v_plan.id, v_km, v_trab, v_hall);
  return jsonb_build_object('trabajos', v_trab, 'hallazgos', v_hall, 'repetidas', v_ya, 'intervalo', v_clave, 'enlaces', v_enl);
end $$;

revoke all on function cargar_receta_preventiva(jsonb) from public, anon;
grant execute on function cargar_receta_preventiva(jsonb) to authenticated;

notify pgrst, 'reload schema';
select 'Listo 066: cada tarea del plan tiene su trabajo; en la receta solo se elige el técnico. ' ||
       (select count(*) from planes_mantenimiento_tareas where activo and intervencion_id is not null) || ' tareas con trabajo.' as resultado;
