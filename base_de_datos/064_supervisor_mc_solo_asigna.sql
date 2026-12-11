-- 064 · El supervisor de montacarguistas SOLO asigna los operadores de cada montacargas.
-- Ya no ve el tablero, las revisiones, las novedades ni las OT; no anula revisiones ni cambia el checklist,
-- y no recibe los avisos de NO APTO / con novedades (ahora van al supervisor del taller y al maestro).
-- El tablero, las novedades y las revisiones quedan para supervisor, gerente y maestro (permiso "montacargas").
-- Ejecutar en Supabase → SQL Editor, después del 061. Se puede correr más de una vez.

-- 1. El rol ya no trae el permiso "montacargas"
create or replace function tiene_permiso(p_permiso text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((
    select u.rol = 'maestro'
        or p_permiso = any(u.permisos_extra)
        or (u.rol = 'gerente' and p_permiso in ('operar_ot','gestion_personal','actas','ver_costos','aprobar_cambios_bodega','ventas','cartera','bodega','compras','montacargas'))
        or (u.rol = 'supervisor' and p_permiso in ('operar_ot','gestion_personal','actas','montacargas'))
        or (u.rol = 'lider_taller' and p_permiso in ('operar_ot'))
        or (u.rol = 'bodega' and p_permiso in ('bodega'))
        or (u.rol = 'compras' and p_permiso in ('compras'))
        or (u.rol = 'controlista' and p_permiso in ('actas'))
        or (u.rol = 'ventas' and p_permiso in ('ventas'))
      from usuarios u where u.id = usuario_actual() and u.activo and u.rol <> 'proveedor'), false)
$$;
create or replace function _permiso_de(p_usuario uuid, p_permiso text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((
    select u.rol = 'maestro'
        or p_permiso = any(u.permisos_extra)
        or (u.rol = 'gerente' and p_permiso in ('operar_ot','gestion_personal','actas','ver_costos','aprobar_cambios_bodega','ventas','cartera','bodega','compras','montacargas'))
        or (u.rol = 'supervisor' and p_permiso in ('operar_ot','gestion_personal','actas','montacargas'))
        or (u.rol = 'lider_taller' and p_permiso in ('operar_ot'))
        or (u.rol = 'bodega' and p_permiso in ('bodega'))
        or (u.rol = 'compras' and p_permiso in ('compras'))
        or (u.rol = 'controlista' and p_permiso in ('actas'))
        or (u.rol = 'ventas' and p_permiso in ('ventas'))
      from usuarios u where u.id = p_usuario and u.activo and u.rol <> 'proveedor'), false)
$$;

-- 2. Lo único que ve: los montacargas con su operador actual (para asignar)
create or replace function equipos_montacargas_asignar() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not (rol_actual() in ('supervisor_montacargas', 'maestro', 'gerente') or tiene_permiso('montacargas')) then
    raise exception 'Solo el supervisor de montacarguistas (o gerencia) asigna operadores.';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', v.id, 'codigo', v.codigo, 'marca', v.marca, 'modelo', v.modelo,
           'operador_id', a.operador_id, 'operador', uo.nombre_completo, 'asignado_desde', a.desde) order by v.codigo)
      from vehiculos v join tipos_vehiculo t on t.id = v.tipo_vehiculo_id and t.diagrama = 'montacargas'
      left join mc_asignaciones a on a.vehiculo_id = v.id and a.hasta is null
      left join usuarios uo on uo.id = a.operador_id
     where v.estado <> 'venta'), '[]'::jsonb);
end $$;
revoke all on function equipos_montacargas_asignar() from public, anon;
grant execute on function equipos_montacargas_asignar() to authenticated;

-- Sigue viendo el historial de asignaciones
drop policy if exists leer on mc_asignaciones;
create policy leer on mc_asignaciones for select to authenticated
  using (tiene_permiso('montacargas') or rol_actual() = 'supervisor_montacargas' or operador_id = usuario_actual());

-- 3. Avisos de las revisiones: al supervisor del taller (y el maestro si es NO APTO)
create or replace function registrar_inspeccion_mc(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_veh uuid := (p->>'vehiculo_id')::uuid; v_rol text := rol_actual(); v_asig uuid; v_cod text; v_id uuid;
  v_hor numeric := _num(p->>'horometro'); v_ult numeric; x jsonb; it record;
  v_pts numeric := 0; v_max numeric := 0; v_fallas int := 0; v_obs int := 0; v_crit int := 0; v_cal numeric; v_res text; v_est text;
begin
  if v_rol is null then raise exception 'Sin sesión.'; end if;
  if not _es_montacargas(v_veh) then raise exception 'Elija un montacargas.'; end if;
  select codigo into v_cod from vehiculos where id = v_veh;
  select operador_id into v_asig from mc_asignaciones where vehiculo_id = v_veh and hasta is null;
  if v_rol = 'operador_montacargas' then
    if v_asig is distinct from usuario_actual() then raise exception 'El montacargas % no está asignado a usted. Pida a su supervisor que se lo asigne.', v_cod; end if;
  elsif not tiene_permiso('montacargas') then
    raise exception 'La revisión 360 la hace el operador de montacargas.';
  end if;
  if v_hor is null or v_hor < 0 then raise exception 'Escriba el horómetro.'; end if;
  select max(horometro) into v_ult from mc_inspecciones where vehiculo_id = v_veh and not anulado;
  if v_ult is not null and v_hor < v_ult then raise exception 'El horómetro (%) es menor que el de la última revisión (%).', v_hor, v_ult; end if;
  -- Todos los puntos activos deben venir contestados
  for it in select * from mc_checklist_items where activo loop
    select e into x from jsonb_array_elements(coalesce(p->'items', '[]')) e where (e->>'item_id')::uuid = it.id;
    if x is null or coalesce(x->>'estado', '') not in ('bien','observacion','falla','na') then
      raise exception 'Falta revisar: %.', it.descripcion; end if;
    if x->>'estado' = 'falla' and coalesce(trim(x->>'comentario'), '') = '' then
      raise exception 'Explique la falla en: %.', it.descripcion; end if;
  end loop;
  insert into mc_inspecciones (vehiculo_id, asignado_id, turno, horometro, calificacion, resultado, comentario)
  values (v_veh, v_asig, nullif(trim(p->>'turno'), ''), v_hor, 0, 'apto', nullif(trim(p->>'comentario'), '')) returning id into v_id;
  for it in select * from mc_checklist_items where activo order by orden loop
    select e into x from jsonb_array_elements(p->'items') e where (e->>'item_id')::uuid = it.id;
    v_est := x->>'estado';
    insert into mc_inspeccion_items (inspeccion_id, item_id, grupo, descripcion, critico, estado, comentario)
    values (v_id, it.id, it.grupo, it.descripcion, it.critico, v_est, nullif(trim(x->>'comentario'), ''));
    if v_est <> 'na' then
      v_max := v_max + case when it.critico then 2 else 1 end;
      v_pts := v_pts + case when it.critico then 2 else 1 end * case v_est when 'bien' then 1 when 'observacion' then 0.5 else 0 end;
    end if;
    if v_est = 'falla' then v_fallas := v_fallas + 1; if it.critico then v_crit := v_crit + 1; end if; end if;
    if v_est = 'observacion' then v_obs := v_obs + 1; end if;
  end loop;
  v_cal := round(coalesce(v_pts / nullif(v_max, 0) * 100, 100), 1);
  v_res := case when v_crit > 0 then 'no_apto' when v_fallas + v_obs > 0 then 'observado' else 'apto' end;
  update mc_inspecciones set calificacion = v_cal, resultado = v_res, fallas = v_fallas, observaciones = v_obs where id = v_id;
  update vehiculos set lectura_actual = v_hor, lectura_actual_fecha = now() where id = v_veh and coalesce(lectura_actual, 0) < v_hor;
  if v_res = 'no_apto' then
    perform _notificar_rol(array['supervisor','maestro'], 'mc_no_apto', 'Montacargas ' || v_cod || ': NO APTO',
      v_crit || ' falla(s) crítica(s) en la revisión 360. Calificación ' || v_cal || '/100.', '/montacargas', 'mc_' || v_id);
  elsif v_res = 'observado' then
    perform _notificar_rol(array['supervisor'], 'mc_observado', 'Montacargas ' || v_cod || ' con novedades',
      (v_fallas + v_obs) || ' novedad(es) en la revisión 360. Calificación ' || v_cal || '/100.', '/montacargas', 'mc_' || v_id);
  end if;
  return jsonb_build_object('id', v_id, 'calificacion', v_cal, 'resultado', v_res, 'fallas', v_fallas, 'observaciones', v_obs, 'criticas', v_crit);
end $$;

-- 4. Anular revisiones: supervisor del taller, gerente o maestro
create or replace function anular_inspeccion_mc(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if coalesce(not tiene_permiso('montacargas'), true) then raise exception 'Las revisiones las anula el supervisor del taller, el gerente o el maestro.'; end if;
  if coalesce(trim(p_motivo), '') = '' then raise exception 'Escriba el motivo.'; end if;
  update mc_inspecciones set anulado = true, anulado_motivo = trim(p_motivo) where id = p_id and not anulado;
  if not found then raise exception 'Revisión no encontrada o ya anulada.'; end if;
end $$;

-- 5. Checklist: solo el maestro
create or replace function guardar_item_checklist_mc(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid := nullif(p->>'id', '')::uuid;
begin
  if coalesce(rol_actual() is distinct from 'maestro', true) then raise exception 'El checklist lo cambia el maestro.'; end if;
  if coalesce(length(trim(p->>'descripcion')), 0) < 3 then raise exception 'Escriba el punto a revisar.'; end if;
  if coalesce(trim(p->>'grupo'), '') = '' then raise exception 'Escriba el grupo.'; end if;
  if v_id is null then
    insert into mc_checklist_items (grupo, descripcion, critico, orden)
    values (trim(p->>'grupo'), trim(p->>'descripcion'), coalesce((p->>'critico')::boolean, false),
            coalesce(_num(p->>'orden')::int, (select coalesce(max(orden), 0) + 1 from mc_checklist_items))) returning id into v_id;
  else
    update mc_checklist_items set grupo = trim(p->>'grupo'), descripcion = trim(p->>'descripcion'), critico = coalesce((p->>'critico')::boolean, critico),
           orden = coalesce(_num(p->>'orden')::int, orden), activo = coalesce((p->>'activo')::boolean, activo) where id = v_id;
  end if;
  return v_id;
end $$;

notify pgrst, 'reload schema';
select 'Listo 064: el supervisor de montacarguistas solo asigna operadores.' as resultado;
