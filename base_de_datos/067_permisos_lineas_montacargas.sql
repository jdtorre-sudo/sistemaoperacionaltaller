-- 067 · Permisos por usuario y ambiente de montacargas separado.
-- • Líneas libres en la OT (nuevo permiso lineas_ot): antes solo el rol ventas. Ahora también quien el maestro elija.
--   El rol ventas, el gerente y el maestro lo tienen siempre.
-- • Montacargas: ya no viene con el rol supervisor. Lo tienen el nuevo rol "Jefe de montacargas", el gerente, el maestro
--   y a quien el maestro le dé el permiso.
-- • Ambiente de montacargas separado: el Jefe de montacargas abre y maneja SOLO OT de montacargas; el supervisor y el
--   líder de taller ya no ven ni tocan esas OT (salvo que tengan el permiso Montacargas). Los técnicos son los mismos.
-- • Tempario propio de montacargas: las cápsulas (sistemas) se marcan como de camiones o de montacargas. Empieza vacío:
--   se llena en Maestros → Catálogo montacargas (uno por uno o con Excel). Una OT de montacargas solo acepta trabajos
--   de ese tempario, y una de camiones solo del de camiones.
-- Se asignan en Maestros → Usuarios (rol de cada uno, botones de permisos, o "Dar un permiso a varios").
-- Ejecutar en Supabase → SQL Editor, después del 066. Se puede correr más de una vez.

-- Rol nuevo: Jefe de montacargas
alter table usuarios drop constraint if exists usuarios_rol_check;
alter table usuarios add constraint usuarios_rol_check check (rol in ('maestro','gerente','supervisor','bodega','tecnico','compras','controlista','proveedor',
  'lider_taller','ventas','coordinador_flota','operador_montacargas','supervisor_montacargas','jefe_montacargas'));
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
        or (u.rol = 'jefe_montacargas' and p_permiso in ('operar_ot','montacargas'))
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
        or (u.rol = 'jefe_montacargas' and p_permiso in ('operar_ot','montacargas'))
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

-- ====================================================================== Ambiente de montacargas
-- Tempario: cada cápsula (sistema) es de camiones o de montacargas
alter table sistemas add column if not exists equipo text not null default 'camion';
alter table sistemas drop constraint if exists sistemas_equipo_check;
alter table sistemas add constraint sistemas_equipo_check check (equipo in ('camion','montacargas'));
comment on column sistemas.equipo is 'Tempario al que pertenece la cápsula: camion (camiones, plataformas, cabezales…) o montacargas (067).';

-- ¿La OT es de un montacargas?
create or replace function _ot_es_montacargas(p_ot uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select _es_montacargas(o.vehiculo_id) from ordenes_trabajo o where o.id = p_ot), false)
$$;
grant execute on function _ot_es_montacargas(uuid) to authenticated;

-- ¿Este usuario ve las OT de este vehículo? El jefe de montacargas solo las de montacargas; el supervisor y el líder de
-- taller no ven las de montacargas (salvo con el permiso Montacargas). Los demás (técnicos, bodega, gerencia…) ven todas.
create or replace function ve_ot_de(p_vehiculo uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select case
    when rol_actual() = 'jefe_montacargas' then coalesce(_es_montacargas(p_vehiculo), false)
    when rol_actual() in ('supervisor','lider_taller') then not coalesce(_es_montacargas(p_vehiculo), false) or tiene_permiso('montacargas')
    else true end
$$;
grant execute on function ve_ot_de(uuid) to authenticated;

drop policy if exists leer on ordenes_trabajo;
create policy leer on ordenes_trabajo for select to authenticated using (rol_actual() is not null and ve_ot_de(vehiculo_id));

-- Lo mismo al escribir: vale para cualquier pantalla o función
create or replace function _chequear_ambiente_ot(p_ot uuid, p_vehiculo uuid default null) returns void
language plpgsql stable security definer set search_path = public as $$
declare v_r text := rol_actual(); v_mc boolean;
begin
  if v_r is null or v_r not in ('supervisor','lider_taller','jefe_montacargas') then return; end if;
  v_mc := case when p_vehiculo is not null then coalesce(_es_montacargas(p_vehiculo), false) else _ot_es_montacargas(p_ot) end;
  if v_r = 'jefe_montacargas' and not v_mc then raise exception 'Usted solo maneja OT de montacargas.'; end if;
  if v_r in ('supervisor','lider_taller') and v_mc and not tiene_permiso('montacargas') then
    raise exception 'Las OT de montacargas las maneja el jefe de montacargas.'; end if;
end $$;

create or replace function tg_ambiente_ot() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_ot uuid; v_eq text; v_mc boolean;
begin
  if tg_table_name = 'ordenes_trabajo' then
    perform _chequear_ambiente_ot(new.id, new.vehiculo_id);
    if tg_op = 'UPDATE' and new.vehiculo_id is distinct from old.vehiculo_id then perform _chequear_ambiente_ot(old.id, old.vehiculo_id); end if;
    return new;
  end if;
  if tg_table_name = 'ot_trabajo_tecnicos' then select orden_trabajo_id into v_ot from ot_trabajos where id = new.trabajo_id;
  else v_ot := new.orden_trabajo_id; end if;
  if v_ot is null then return new; end if;
  perform _chequear_ambiente_ot(v_ot);
  -- Un trabajo debe ser del tempario de su equipo (montacargas o camiones)
  if tg_table_name = 'ot_trabajos' then
    if new.intervencion_id is not null and (tg_op = 'INSERT' or new.intervencion_id is distinct from old.intervencion_id) then
      select s.equipo into v_eq from intervenciones i join sistemas s on s.id = i.sistema_id where i.id = new.intervencion_id;
      v_mc := _ot_es_montacargas(v_ot);
      if v_mc and v_eq <> 'montacargas' then raise exception 'Ese trabajo es del tempario de camiones. En una OT de montacargas use el tempario de montacargas.'; end if;
      if not v_mc and v_eq = 'montacargas' then raise exception 'Ese trabajo es del tempario de montacargas. En esta OT use el tempario de camiones.'; end if;
    end if;
  end if;
  return new;
end $$;
do $$
declare t text;
begin
  foreach t in array array['ordenes_trabajo','ot_checklist','ot_solicitudes','ot_hallazgos','ot_trabajos','ot_trabajo_tecnicos','ot_inspecciones','ot_imprevistos',
    'comentarios_ot','ot_terceros','ot_control_calidad','ot_actas_entrega','ot_recetas_cargadas','llantas_registro','ot_lineas_ventas'] loop
    if to_regclass('public.' || t) is not null then
      execute format('drop trigger if exists t6_ambiente_ot on %I', t);
      execute format('create trigger t6_ambiente_ot before insert or update on %I for each row execute function tg_ambiente_ot()', t);
    end if;
  end loop;
end $$;

-- La lista de OT dice si es de montacargas
create or replace view v_ot_lista with (security_invoker = true) as
select o.id, o.numero, o.formato, o.estado, o.motivo_ingreso, o.prioridad, o.inmovilizado, o.fecha_apertura, o.fecha_cierre,
       o.lectura, o.anulado, o.fabricacion_descripcion, o.fabricacion_cantidad, o.falla_reportada,
       v.id as vehiculo_id, v.codigo, v.placa, t.nombre as tipo_vehiculo, t.unidad_medida, v.propiedad,
       c.nombre as cliente, cc.codigo as centro_costo,
       round((extract(epoch from (coalesce(o.fecha_cierre, now()) - o.fecha_apertura)) / 3600)::numeric, 1) as horas_parado_actual,
       (select count(*) from ot_trabajos x where x.orden_trabajo_id = o.id and not x.anulado and x.taller = 'mecanica') as trabajos_mecanica,
       (select count(*) from ot_trabajos x where x.orden_trabajo_id = o.id and not x.anulado and x.taller = 'soldadura') as trabajos_soldadura,
       (select count(*) from ot_trabajos x where x.orden_trabajo_id = o.id and not x.anulado and x.estado = 'terminado') as trabajos_terminados,
       (select count(*) from ot_trabajos x where x.orden_trabajo_id = o.id and not x.anulado and x.estado in ('pendiente','en_proceso')) as trabajos_abiertos,
       (select coalesce(sum(x.horas_estandar),0) from ot_trabajos x where x.orden_trabajo_id = o.id and not x.anulado and x.estado <> 'no_realizado') as horas_estandar,
       (select count(*) from ot_solicitudes s where s.orden_trabajo_id = o.id and not s.anulado and s.estado = 'pendiente') as solicitudes_pendientes,
       (select count(*) from ot_hallazgos h where h.orden_trabajo_id = o.id and not h.anulado and h.estado = 'pendiente') as hallazgos_pendientes,
       (select count(*) from ot_imprevistos i where i.orden_trabajo_id = o.id and not i.anulado and i.estado = 'pendiente') as imprevistos_pendientes,
       coalesce(t.diagrama = 'montacargas', false) as es_montacargas
  from ordenes_trabajo o
  left join vehiculos v on v.id = o.vehiculo_id
  left join tipos_vehiculo t on t.id = v.tipo_vehiculo_id
  left join clientes c on c.id = o.cliente_id
  left join centros_costo cc on cc.id = o.centro_costo_id;

-- El jefe de montacargas también asigna operadores
create or replace function asignar_operador_mc(p_vehiculo uuid, p_operador uuid, p_motivo text default null) returns void
language plpgsql security definer set search_path = public as $$
declare v_cod text; v_actual uuid;
begin
  if coalesce(rol_actual() not in ('supervisor_montacargas','jefe_montacargas','maestro','gerente'), true) then
    raise exception 'Solo el supervisor de montacarguistas, el jefe de montacargas (o gerencia) asignan operadores.'; end if;
  if not _es_montacargas(p_vehiculo) then raise exception 'El equipo no es un montacargas.'; end if;
  select codigo into v_cod from vehiculos where id = p_vehiculo;
  select operador_id into v_actual from mc_asignaciones where vehiculo_id = p_vehiculo and hasta is null;
  if v_actual is not distinct from p_operador then raise exception 'Ese operador ya está asignado a %.', v_cod; end if;
  if p_operador is not null and not exists (select 1 from usuarios where id = p_operador and activo and rol = 'operador_montacargas') then
    raise exception 'Elija un usuario activo con rol Operador de montacargas.'; end if;
  update mc_asignaciones set hasta = now() where vehiculo_id = p_vehiculo and hasta is null;
  if p_operador is not null then
    insert into mc_asignaciones (vehiculo_id, operador_id, motivo) values (p_vehiculo, p_operador, nullif(trim(p_motivo), ''));
    perform _notificar(p_operador, 'mc_asignado', 'Le asignaron el montacargas ' || v_cod, 'Antes de operarlo, haga la revisión 360.', '/montacargas', null);
  end if;
end $$;

notify pgrst, 'reload schema';
select 'Listo 067: permisos por usuario y ambiente de montacargas separado. Ahora: en Maestros → Usuarios ponga a Damián el rol “Jefe de montacargas”, '
    || 'y cargue el tempario en Maestros → Catálogo montacargas.' as resultado;
