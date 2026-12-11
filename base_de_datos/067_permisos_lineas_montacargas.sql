-- 067 · Permisos por usuario: "Líneas libres en la OT" y "Montacargas" los da el maestro a quien él elija.
-- • Líneas libres en la OT (nuevo permiso lineas_ot): antes solo el rol ventas. Ahora también quien tenga el permiso.
--   El rol ventas, el gerente y el maestro lo tienen siempre.
-- • Montacargas: antes TODOS los supervisores lo tenían por su rol. Ahora es un permiso que se da por usuario.
--   Para no quitarle nada a nadie hoy, este script se lo deja puesto a los supervisores activos; el maestro lo quita a quien no deba.
--   El gerente y el maestro lo tienen siempre. Los avisos de revisiones 360 llegan a quienes tengan el permiso.
-- Se asignan en Maestros → Usuarios (botones de permisos de cada usuario, o "Dar un permiso a varios").
-- Ejecutar en Supabase → SQL Editor, después del 066. Se puede correr más de una vez.

-- Los supervisores que hoy usan montacargas lo siguen teniendo (solo la primera vez que se corre este script)
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'usuarios_permisos_extra_check' and pg_get_constraintdef(oid) like '%lineas_ot%') then
    update usuarios set permisos_extra = array_append(permisos_extra, 'montacargas')
     where rol = 'supervisor' and activo and not ('montacargas' = any(permisos_extra));
  end if;
end $$;
alter table usuarios drop constraint if exists usuarios_permisos_extra_check;
alter table usuarios add constraint usuarios_permisos_extra_check check (permisos_extra <@ array['bodega','aprobar_ajustes','gestion_personal','ver_costos','editar_catalogos',
  'compras','actas','aprobar_cambios_bodega','ventas','cartera','montacargas','lineas_ot']);

create or replace function tiene_permiso(p_permiso text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((
    select u.rol = 'maestro'
        or p_permiso = any(u.permisos_extra)
        or (u.rol = 'gerente' and p_permiso in ('operar_ot','gestion_personal','actas','ver_costos','aprobar_cambios_bodega','ventas','cartera','bodega','compras','montacargas','lineas_ot'))
        or (u.rol = 'supervisor' and p_permiso in ('operar_ot','gestion_personal','actas'))
        or (u.rol = 'lider_taller' and p_permiso in ('operar_ot'))
        or (u.rol = 'bodega' and p_permiso in ('bodega'))
        or (u.rol = 'compras' and p_permiso in ('compras'))
        or (u.rol = 'controlista' and p_permiso in ('actas'))
        or (u.rol = 'ventas' and p_permiso in ('ventas','lineas_ot'))
      from usuarios u where u.id = usuario_actual() and u.activo and u.rol <> 'proveedor'), false)
$$;
create or replace function _permiso_de(p_usuario uuid, p_permiso text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((
    select u.rol = 'maestro'
        or p_permiso = any(u.permisos_extra)
        or (u.rol = 'gerente' and p_permiso in ('operar_ot','gestion_personal','actas','ver_costos','aprobar_cambios_bodega','ventas','cartera','bodega','compras','montacargas','lineas_ot'))
        or (u.rol = 'supervisor' and p_permiso in ('operar_ot','gestion_personal','actas'))
        or (u.rol = 'lider_taller' and p_permiso in ('operar_ot'))
        or (u.rol = 'bodega' and p_permiso in ('bodega'))
        or (u.rol = 'compras' and p_permiso in ('compras'))
        or (u.rol = 'controlista' and p_permiso in ('actas'))
        or (u.rol = 'ventas' and p_permiso in ('ventas','lineas_ot'))
      from usuarios u where u.id = p_usuario and u.activo and u.rol <> 'proveedor'), false)
$$;

create or replace function precio_linea_libre(p_descripcion text, p_linea uuid default null, p_costo numeric default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare l lineas_venta;
begin
  if not (tiene_permiso('ventas') or tiene_permiso('lineas_ot')) then raise exception 'Solo ventas o quien tenga el permiso “Líneas libres en la OT”.'; end if;
  select * into l from lineas_venta where id = coalesce(p_linea, linea_venta_por_texto(p_descripcion));
  return jsonb_build_object('linea_id', l.id, 'linea', l.nombre, 'codigo', l.codigo, 'margen_objetivo', l.margen_objetivo, 'margen_minimo', l.margen_minimo,
    'sugerida', p_linea is null,
    'precio_lista', case when coalesce(p_costo, 0) > 0 then _precio_con_margen(p_costo, l.margen_objetivo) end,
    'precio_minimo', case when coalesce(p_costo, 0) > 0 then _precio_con_margen(p_costo, l.margen_minimo) end);
end $$;

create or replace function guardar_linea_venta_ot(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid; v_ot uuid := (p->>'orden_trabajo_id')::uuid; v_linea uuid; l lineas_venta; v_costo numeric := _num(p->>'costo_unitario');
        v_precio numeric := _num(p->>'precio_unitario'); v_min numeric;
begin
  if not tiene_permiso('lineas_ot') then raise exception 'No tiene el permiso “Líneas libres en la OT”. Lo da el maestro en Maestros → Usuarios.'; end if;
  if not exists (select 1 from ordenes_trabajo where id = v_ot and not anulado) then raise exception 'La OT no existe o está anulada.'; end if;
  if coalesce(length(trim(p->>'descripcion')), 0) < 3 then raise exception 'Escriba la descripción de la línea.'; end if;
  if coalesce(_num(p->>'cantidad'), 0) <= 0 then raise exception 'Escriba la cantidad.'; end if;
  if v_costo is not null and v_costo < 0 then raise exception 'El costo no puede ser negativo.'; end if;
  v_linea := coalesce(nullif(p->>'linea_venta_id', '')::uuid, linea_venta_por_texto(p->>'descripcion'));
  select * into l from lineas_venta where id = v_linea and activo;
  if l.id is null then raise exception 'Elija la línea de venta.'; end if;
  if v_precio is null and coalesce(v_costo, 0) > 0 then v_precio := _precio_con_margen(v_costo, l.margen_objetivo); end if;
  if v_precio is null or v_precio < 0 then raise exception 'Escriba el precio.'; end if;
  if coalesce(v_costo, 0) > 0 then
    v_min := _precio_con_margen(v_costo, l.margen_minimo);
    if v_precio < v_min then
      raise exception 'Con ese precio el margen queda bajo el mínimo de % (% %%). Precio mínimo: $%.', l.nombre, l.margen_minimo, v_min; end if;
  end if;
  insert into ot_lineas_ventas (orden_trabajo_id, descripcion, cantidad, precio_unitario, observacion, linea_venta_id, costo_unitario, margen_pct)
  values (v_ot, trim(p->>'descripcion'), _num(p->>'cantidad'), v_precio, nullif(trim(p->>'observacion'), ''), l.id, v_costo,
          case when coalesce(v_costo, 0) > 0 and v_precio > 0 then round((v_precio - v_costo) / v_precio * 100, 2) end)
  returning id into v_id;
  return v_id;
end $$;

create or replace function anular_linea_venta_ot(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not tiene_permiso('lineas_ot') then raise exception 'No tiene el permiso “Líneas libres en la OT”. Lo da el maestro en Maestros → Usuarios.'; end if;
  if coalesce(trim(p_motivo), '') = '' then raise exception 'Escriba el motivo.'; end if;
  update ot_lineas_ventas set anulado = true, anulado_motivo = trim(p_motivo) where id = p_id and not anulado;
  if not found then raise exception 'Línea no encontrada o ya anulada.'; end if;
end $$;

-- Quién ve las líneas libres en la OT
drop policy if exists leer on ot_lineas_ventas;
create policy leer on ot_lineas_ventas for select to authenticated
  using (tiene_permiso('ventas') or tiene_permiso('lineas_ot') or tiene_permiso('operar_ot') or tiene_permiso('ver_costos'));

-- Avisos de la revisión 360: a quienes tienen el permiso montacargas (el maestro también recibe los NO APTO)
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
    perform _notificar_rol(array['maestro'], 'mc_no_apto', 'Montacargas ' || v_cod || ': NO APTO',
      v_crit || ' falla(s) crítica(s) en la revisión 360. Calificación ' || v_cal || '/100.', '/montacargas', 'mc_' || v_id);
    perform _notificar_permiso('montacargas', 'mc_no_apto', 'Montacargas ' || v_cod || ': NO APTO',
      v_crit || ' falla(s) crítica(s) en la revisión 360. Calificación ' || v_cal || '/100.', '/montacargas', 'mc_' || v_id);
  elsif v_res = 'observado' then
    perform _notificar_permiso('montacargas', 'mc_observado', 'Montacargas ' || v_cod || ' con novedades',
      (v_fallas + v_obs) || ' novedad(es) en la revisión 360. Calificación ' || v_cal || '/100.', '/montacargas', 'mc_' || v_id);
  end if;
  return jsonb_build_object('id', v_id, 'calificacion', v_cal, 'resultado', v_res, 'fallas', v_fallas, 'observaciones', v_obs, 'criticas', v_crit);
end $$;

notify pgrst, 'reload schema';
select 'Listo 067: permisos “Líneas libres en la OT” y “Montacargas” por usuario. Supervisores con montacargas: ' ||
       (select count(*) from usuarios where rol = 'supervisor' and activo and 'montacargas' = any(permisos_extra)) as resultado;
