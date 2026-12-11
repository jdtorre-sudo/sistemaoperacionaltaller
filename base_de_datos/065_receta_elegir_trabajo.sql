-- 065 · Receta preventiva: elegir el trabajo del tempario (y su técnico) para las tareas que aún no están enlazadas.
-- Antes, una tarea sin enlace entraba solo como hallazgo y no se le podía poner técnico.
-- p (además de lo de 063) = { intervencion_por_tarea: {"<id de la tarea>": "<id del trabajo del tempario>"}, recordar_enlaces: true|false }
-- Con recordar_enlaces (maestro o quien edita catálogos) el enlace queda guardado en el plan para la próxima vez.
-- Ejecutar en Supabase → SQL Editor, después del 063. Se puede correr más de una vez.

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
    v_int := coalesce(nullif(p->'intervencion_por_tarea'->>(t.id::text), '')::uuid, t.intervencion_id);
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
select 'Listo 065: en la receta preventiva se elige el trabajo y el técnico de cada tarea.' as resultado;
