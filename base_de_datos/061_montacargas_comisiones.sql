set client_min_messages = warning;
-- =====================================================================
-- 061: módulo de montacargas · checklist 360 · margen en la línea libre · comisiones
--   1) Roles nuevos: "operador_montacargas" (llena el checklist 360 de su equipo) y
--      "supervisor_montacargas" (asigna operador a cada equipo, ve el tablero y atiende novedades).
--      Permiso nuevo "montacargas": supervisor de montacarguistas, supervisor de taller, gerente y maestro.
--   2) Checklist 360: lista de puntos editable (con puntos críticos). Cada punto: Bien / Observación /
--      Falla / No aplica. Calificación sobre 100 (crítico pesa 2, normal 1; observación vale la mitad).
--      Falla en un punto crítico = NO APTO. Cada observación o falla es una novedad con responsable.
--   3) Línea libre de ventas en la OT: busca la línea de venta (Llantas, Filtros…) por las palabras
--      de la descripción, guarda el costo y pone el precio con el margen de esa línea.
--   4) Comisiones (solo maestro): tabla del Excel para ventas + técnico (% de la mano de obra que hizo)
--      + jefe administrativo (% de la utilidad del mes si el margen llega al mínimo). Sobre lo facturado.
-- Nada se borra: asignaciones se cierran con fecha, revisiones se anulan con motivo, puntos se desactivan.
-- =====================================================================

-- ------------------------------------------------------------------ 1) Roles y permiso
alter table usuarios drop constraint if exists usuarios_rol_check;
alter table usuarios add constraint usuarios_rol_check check (rol in ('maestro','gerente','supervisor','bodega','tecnico','compras','controlista','proveedor',
  'lider_taller','ventas','coordinador_flota','operador_montacargas','supervisor_montacargas'));
alter table usuarios drop constraint if exists usuarios_permisos_extra_check;
alter table usuarios add constraint usuarios_permisos_extra_check check (permisos_extra <@ array['bodega','aprobar_ajustes','gestion_personal','ver_costos','editar_catalogos',
  'compras','actas','aprobar_cambios_bodega','ventas','cartera','montacargas']);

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
        or (u.rol = 'supervisor_montacargas' and p_permiso in ('montacargas'))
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
        or (u.rol = 'supervisor_montacargas' and p_permiso in ('montacargas'))
      from usuarios u where u.id = p_usuario and u.activo and u.rol <> 'proveedor'), false)
$$;

create or replace function _es_montacargas(p_vehiculo uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from vehiculos v join tipos_vehiculo t on t.id = v.tipo_vehiculo_id where v.id = p_vehiculo and t.diagrama = 'montacargas')
$$;
grant execute on function _es_montacargas(uuid) to authenticated;

-- ------------------------------------------------------------------ 2) Tablas
create table if not exists mc_checklist_items (
  id          uuid primary key default gen_random_uuid(),
  orden       integer not null default 0,
  grupo       text not null,
  descripcion text not null unique,
  critico     boolean not null default false,
  activo      boolean not null default true,
  creado_en timestamptz not null default now(), creado_por uuid references usuarios(id) default usuario_actual(),
  actualizado_en timestamptz, actualizado_por uuid references usuarios(id)
);
comment on table mc_checklist_items is 'Puntos del checklist 360 de montacargas. Crítico = si falla, el equipo queda NO APTO.';

insert into mc_checklist_items (orden, grupo, descripcion, critico)
select o, g, d, c from (values
  (1,  'Recorrido exterior', 'Llantas: desgaste, cortes y presión', true),
  (2,  'Recorrido exterior', 'Pernos y aros de las ruedas', true),
  (3,  'Recorrido exterior', 'Uñas (horquillas): fisuras, dobleces y seguros', true),
  (4,  'Recorrido exterior', 'Cadenas de elevación: tensión, lubricación y desgaste', true),
  (5,  'Recorrido exterior', 'Mástil, rodillos y carro portahorquillas', true),
  (6,  'Recorrido exterior', 'Mangueras y cilindros hidráulicos sin fugas', true),
  (7,  'Recorrido exterior', 'Protector de techo (cabina) y respaldo de carga', true),
  (8,  'Recorrido exterior', 'Contrapeso y chasis sin golpes ni fisuras', false),
  (9,  'Recorrido exterior', 'Fugas bajo el equipo (aceite, refrigerante, combustible)', false),
  (10, 'Niveles', 'Aceite de motor', false),
  (11, 'Niveles', 'Aceite hidráulico', false),
  (12, 'Niveles', 'Refrigerante del radiador', false),
  (13, 'Niveles', 'Líquido de frenos', true),
  (14, 'Niveles', 'Combustible / gas: cilindro, válvula y mangueras sin fugas', true),
  (15, 'Niveles', 'Batería: bornes, cables y carga', false),
  (16, 'Cabina y seguridad', 'Cinturón de seguridad', true),
  (17, 'Cabina y seguridad', 'Asiento y su seguro', false),
  (18, 'Cabina y seguridad', 'Extintor cargado y vigente', true),
  (19, 'Cabina y seguridad', 'Pito (bocina)', true),
  (20, 'Cabina y seguridad', 'Alarma de retroceso y baliza', true),
  (21, 'Cabina y seguridad', 'Luces delanteras y traseras', false),
  (22, 'Cabina y seguridad', 'Espejos', false),
  (23, 'Cabina y seguridad', 'Tablero: indicadores y horómetro funcionando', false),
  (24, 'Prueba de funcionamiento', 'Freno de servicio', true),
  (25, 'Prueba de funcionamiento', 'Freno de parqueo', true),
  (26, 'Prueba de funcionamiento', 'Dirección', true),
  (27, 'Prueba de funcionamiento', 'Palancas: subir, bajar e inclinar sin tirones', true),
  (28, 'Prueba de funcionamiento', 'Transmisión: avance y retroceso', false),
  (29, 'Prueba de funcionamiento', 'Ruidos o vibraciones anormales', false),
  (30, 'Prueba de funcionamiento', 'Equipo limpio y placa de capacidad legible', false)
) x(o, g, d, c)
where not exists (select 1 from mc_checklist_items);

create table if not exists mc_asignaciones (
  id          uuid primary key default gen_random_uuid(),
  vehiculo_id uuid not null references vehiculos(id),
  operador_id uuid not null references usuarios(id),
  desde       timestamptz not null default now(),
  hasta       timestamptz,
  motivo      text,
  creado_en timestamptz not null default now(), creado_por uuid references usuarios(id) default usuario_actual(),
  actualizado_en timestamptz, actualizado_por uuid references usuarios(id)
);
comment on table mc_asignaciones is 'Qué operador tiene asignado cada montacargas y desde cuándo. La asignación vigente es la que no tiene "hasta".';
create unique index if not exists mc_asignaciones_vigente on mc_asignaciones (vehiculo_id) where hasta is null;

create table if not exists mc_inspecciones (
  id            uuid primary key default gen_random_uuid(),
  vehiculo_id   uuid not null references vehiculos(id),
  operador_id   uuid not null references usuarios(id) default usuario_actual(),
  asignado_id   uuid references usuarios(id),
  fecha         timestamptz not null default now(),
  turno         text,
  horometro     numeric(10,1),
  calificacion  numeric(5,1) not null,
  resultado     text not null check (resultado in ('apto','observado','no_apto')),
  fallas        integer not null default 0,
  observaciones integer not null default 0,
  comentario    text,
  anulado       boolean not null default false,
  anulado_motivo text, anulado_por uuid references usuarios(id), anulado_en timestamptz,
  creado_en timestamptz not null default now(), creado_por uuid references usuarios(id) default usuario_actual(),
  actualizado_en timestamptz, actualizado_por uuid references usuarios(id)
);
comment on table mc_inspecciones is 'Revisiones 360 de montacargas: quién la hizo, a quién estaba asignado el equipo, horómetro, calificación sobre 100 y resultado.';
create index if not exists mc_inspecciones_veh on mc_inspecciones (vehiculo_id, fecha desc);

create table if not exists mc_inspeccion_items (
  id            uuid primary key default gen_random_uuid(),
  inspeccion_id uuid not null references mc_inspecciones(id),
  item_id       uuid references mc_checklist_items(id),
  grupo         text,
  descripcion   text not null,
  critico       boolean not null default false,
  estado        text not null check (estado in ('bien','observacion','falla','na')),
  comentario    text,
  atendida      boolean not null default false,
  atendida_en   timestamptz, atendida_por uuid references usuarios(id),
  atencion      text,
  orden_trabajo_id uuid references ordenes_trabajo(id),
  creado_en timestamptz not null default now(), creado_por uuid references usuarios(id) default usuario_actual(),
  actualizado_en timestamptz, actualizado_por uuid references usuarios(id)
);
comment on table mc_inspeccion_items is 'Respuesta a cada punto del checklist 360. Observación o falla = novedad; se cierra cuando el supervisor la atiende (con comentario y OT si la hubo).';
create index if not exists mc_inspeccion_items_insp on mc_inspeccion_items (inspeccion_id);

do $$ declare t text; begin
  foreach t in array array['mc_checklist_items','mc_asignaciones','mc_inspecciones','mc_inspeccion_items'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists leer on %I', t);
    execute format('revoke insert, update, delete on %I from anon, authenticated', t);
    execute format('grant select on %I to authenticated', t);
  end loop;
end $$;
create policy leer on mc_checklist_items for select to authenticated using (rol_actual() is not null);
create policy leer on mc_asignaciones for select to authenticated using (tiene_permiso('montacargas') or operador_id = usuario_actual());
create policy leer on mc_inspecciones for select to authenticated
  using (tiene_permiso('montacargas') or tiene_permiso('operar_ot') or operador_id = usuario_actual() or asignado_id = usuario_actual());
create policy leer on mc_inspeccion_items for select to authenticated
  using (exists (select 1 from mc_inspecciones i where i.id = inspeccion_id));
do $$ begin perform aplicar_reglas_comunes(); end $$;

-- ------------------------------------------------------------------ 3) Funciones de montacargas
-- Asignar (o quitar, con operador vacío) el operador de un montacargas.
create or replace function asignar_operador_mc(p_vehiculo uuid, p_operador uuid, p_motivo text default null) returns void
language plpgsql security definer set search_path = public as $$
declare v_cod text; v_actual uuid;
begin
  if coalesce(rol_actual() not in ('supervisor_montacargas','maestro','gerente'), true) then
    raise exception 'Solo el supervisor de montacarguistas (o gerencia) asigna operadores.'; end if;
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

-- Registrar la revisión 360. p = {vehiculo_id, horometro, turno, comentario, items:[{item_id, estado, comentario}]}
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
    perform _notificar_rol(array['supervisor_montacargas','supervisor','maestro'], 'mc_no_apto', 'Montacargas ' || v_cod || ': NO APTO',
      v_crit || ' falla(s) crítica(s) en la revisión 360. Calificación ' || v_cal || '/100.', '/montacargas', 'mc_' || v_id);
  elsif v_res = 'observado' then
    perform _notificar_rol(array['supervisor_montacargas'], 'mc_observado', 'Montacargas ' || v_cod || ' con novedades',
      (v_fallas + v_obs) || ' novedad(es) en la revisión 360. Calificación ' || v_cal || '/100.', '/montacargas', 'mc_' || v_id);
  end if;
  return jsonb_build_object('id', v_id, 'calificacion', v_cal, 'resultado', v_res, 'fallas', v_fallas, 'observaciones', v_obs, 'criticas', v_crit);
end $$;

-- Atender una novedad (observación o falla) de una revisión
create or replace function atender_novedad_mc(p_id uuid, p_atencion text, p_ot uuid default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not (tiene_permiso('montacargas') or tiene_permiso('operar_ot')) then raise exception 'Las novedades las atiende el supervisor.'; end if;
  if coalesce(trim(p_atencion), '') = '' then raise exception 'Escriba qué se hizo.'; end if;
  update mc_inspeccion_items set atendida = true, atendida_en = now(), atendida_por = usuario_actual(), atencion = trim(p_atencion), orden_trabajo_id = p_ot
   where id = p_id and estado in ('observacion','falla') and not atendida;
  if not found then raise exception 'Novedad no encontrada o ya atendida.'; end if;
end $$;

create or replace function anular_inspeccion_mc(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if coalesce(rol_actual() not in ('supervisor_montacargas','maestro','gerente'), true) then raise exception 'Solo el supervisor de montacarguistas anula revisiones.'; end if;
  if coalesce(trim(p_motivo), '') = '' then raise exception 'Escriba el motivo.'; end if;
  update mc_inspecciones set anulado = true, anulado_motivo = trim(p_motivo) where id = p_id and not anulado;
  if not found then raise exception 'Revisión no encontrada o ya anulada.'; end if;
end $$;

-- Puntos del checklist (maestro o supervisor de montacarguistas). p = {id?, grupo, descripcion, critico, orden, activo}
create or replace function guardar_item_checklist_mc(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid := nullif(p->>'id', '')::uuid;
begin
  if coalesce(rol_actual() not in ('supervisor_montacargas','maestro'), true) then raise exception 'El checklist lo cambia el maestro o el supervisor de montacarguistas.'; end if;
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

-- Tablero: equipos, novedades abiertas con responsable, cumplimiento por operador.
create or replace function tablero_montacargas(p_dias int default 30) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb; v_hoy date := (now() at time zone 'America/Guayaquil')::date;
begin
  if not (tiene_permiso('montacargas') or tiene_permiso('operar_ot')) then raise exception 'El tablero de montacargas es para supervisores.'; end if;
  with eq as (
    select v.id, v.codigo, v.marca, v.modelo, v.estado, v.lectura_actual, v.propiedad,
           a.operador_id, uo.nombre_completo as operador, a.desde as asignado_desde
      from vehiculos v join tipos_vehiculo t on t.id = v.tipo_vehiculo_id and t.diagrama = 'montacargas'
      left join mc_asignaciones a on a.vehiculo_id = v.id and a.hasta is null
      left join usuarios uo on uo.id = a.operador_id
     where v.estado <> 'venta'
  ), ult as (
    select distinct on (i.vehiculo_id) i.vehiculo_id, i.id, i.fecha, i.calificacion, i.resultado, u.nombre_completo as inspector
      from mc_inspecciones i join usuarios u on u.id = i.operador_id where not i.anulado order by i.vehiculo_id, i.fecha desc
  ), nov as (
    select it.id, it.descripcion, it.grupo, it.critico, it.estado, it.comentario, i.fecha, i.vehiculo_id, v.codigo,
           ui.nombre_completo as reportado_por, ua.nombre_completo as asignado, i.calificacion,
           (select o.id from ordenes_trabajo o where o.vehiculo_id = i.vehiculo_id and ot_abierta(o.id) and not o.anulado order by o.creado_en desc limit 1) as ot_abierta_id,
           (select o.numero from ordenes_trabajo o where o.vehiculo_id = i.vehiculo_id and ot_abierta(o.id) and not o.anulado order by o.creado_en desc limit 1) as ot_abierta
      from mc_inspeccion_items it join mc_inspecciones i on i.id = it.inspeccion_id and not i.anulado
      join vehiculos v on v.id = i.vehiculo_id
      join usuarios ui on ui.id = i.operador_id left join usuarios ua on ua.id = i.asignado_id
     where it.estado in ('observacion','falla') and not it.atendida
  ), per as (
    select i.* from mc_inspecciones i where not i.anulado and i.fecha >= now() - make_interval(days => p_dias)
  ), dias as (
    select count(distinct (fecha at time zone 'America/Guayaquil')::date) as n, operador_id from per group by operador_id
  )
  select jsonb_build_object(
    'hoy', v_hoy, 'dias', p_dias,
    'equipos', coalesce((select jsonb_agg(jsonb_build_object(
        'id', e.id, 'codigo', e.codigo, 'marca', e.marca, 'modelo', e.modelo, 'estado', e.estado, 'horometro', e.lectura_actual, 'propiedad', e.propiedad,
        'operador_id', e.operador_id, 'operador', e.operador, 'asignado_desde', e.asignado_desde,
        'ultima_fecha', u.fecha, 'ultima_calificacion', u.calificacion, 'ultimo_resultado', u.resultado, 'ultimo_inspector', u.inspector,
        'revisado_hoy', coalesce((u.fecha at time zone 'America/Guayaquil')::date = v_hoy, false),
        'novedades', (select count(*) from nov where nov.vehiculo_id = e.id)) order by e.codigo)
      from eq e left join ult u on u.vehiculo_id = e.id), '[]'::jsonb),
    'novedades', coalesce((select jsonb_agg(to_jsonb(n) order by n.critico desc, n.estado = 'falla' desc, n.fecha) from nov n), '[]'::jsonb),
    'operadores', coalesce((select jsonb_agg(jsonb_build_object(
        'id', u.id, 'nombre', u.nombre_completo,
        'equipos', (select string_agg(e.codigo, ', ' order by e.codigo) from eq e where e.operador_id = u.id),
        'revisiones', (select count(*) from per where per.operador_id = u.id),
        'dias_con_revision', coalesce((select n from dias where dias.operador_id = u.id), 0),
        'promedio', (select round(avg(calificacion), 1) from per where per.operador_id = u.id),
        'no_aptos', (select count(*) from per where per.operador_id = u.id and resultado = 'no_apto'),
        'pendiente_hoy', exists (select 1 from eq e left join ult x on x.vehiculo_id = e.id
                                  where e.operador_id = u.id and coalesce((x.fecha at time zone 'America/Guayaquil')::date, date '1900-01-01') <> v_hoy)
      ) order by u.nombre_completo) from usuarios u where u.activo and u.rol = 'operador_montacargas'), '[]'::jsonb),
    'resumen', jsonb_build_object(
      'equipos', (select count(*) from eq),
      'sin_operador', (select count(*) from eq where operador_id is null),
      'revisados_hoy', (select count(*) from eq e join ult u on u.vehiculo_id = e.id where (u.fecha at time zone 'America/Guayaquil')::date = v_hoy),
      'no_aptos', (select count(*) from eq e join ult u on u.vehiculo_id = e.id where u.resultado = 'no_apto'),
      'novedades', (select count(*) from nov), 'criticas', (select count(*) from nov where critico and estado = 'falla'),
      'promedio', (select round(avg(calificacion), 1) from per))
  ) into r;
  return r;
end $$;

-- Lo del operador: sus equipos y sus últimas revisiones.
create or replace function mis_montacargas() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', v.id, 'codigo', v.codigo, 'marca', v.marca, 'modelo', v.modelo, 'horometro', v.lectura_actual,
           'ultima', (select jsonb_build_object('fecha', i.fecha, 'calificacion', i.calificacion, 'resultado', i.resultado, 'horometro', i.horometro)
                        from mc_inspecciones i where i.vehiculo_id = v.id and not i.anulado order by i.fecha desc limit 1)) order by v.codigo), '[]'::jsonb)
    from mc_asignaciones a join vehiculos v on v.id = a.vehiculo_id
   where a.hasta is null and a.operador_id = usuario_actual()
$$;

revoke all on function asignar_operador_mc(uuid, uuid, text), registrar_inspeccion_mc(jsonb), atender_novedad_mc(uuid, text, uuid), anular_inspeccion_mc(uuid, text),
  guardar_item_checklist_mc(jsonb), tablero_montacargas(int), mis_montacargas() from public, anon;
grant execute on function asignar_operador_mc(uuid, uuid, text), registrar_inspeccion_mc(jsonb), atender_novedad_mc(uuid, text, uuid), anular_inspeccion_mc(uuid, text),
  guardar_item_checklist_mc(jsonb), tablero_montacargas(int), mis_montacargas() to authenticated;

-- ------------------------------------------------------------------ 4) Línea libre con margen
alter table ot_lineas_ventas add column if not exists linea_venta_id uuid references lineas_venta(id);
alter table ot_lineas_ventas add column if not exists costo_unitario numeric(12,4);
alter table ot_lineas_ventas add column if not exists margen_pct numeric(5,2);
comment on column ot_lineas_ventas.linea_venta_id is 'Línea de venta (Llantas, Filtros…): define el margen. Se busca sola por las palabras de la descripción.';
comment on column ot_lineas_ventas.costo_unitario is 'Costo de compra de lo que se cobra (no está en kardex). Solo lo ven ventas y quien ve costos.';
comment on column ot_lineas_ventas.margen_pct is 'Margen real sobre el precio de venta con que quedó la línea.';
-- El costo no se muestra a quien no ve costos (supervisor): lectura por columnas.
revoke select on ot_lineas_ventas from authenticated;
grant select (id, orden_trabajo_id, descripcion, cantidad, precio_unitario, total, observacion, linea_venta_id, anulado, anulado_motivo, anulado_por, anulado_en,
              creado_en, creado_por, actualizado_en, actualizado_por) on ot_lineas_ventas to authenticated;

-- Busca la línea de venta por las palabras de un texto (cualquier línea con palabras). Sin coincidencia: Otros.
create or replace function linea_venta_por_texto(p_texto text) returns uuid
language sql stable security definer set search_path = public as $$
  select coalesce(
    (select l.id from lineas_venta l, unnest(string_to_array(l.palabras, ',')) w
      where l.activo and l.palabras is not null and trim(w) <> '' and upper(coalesce(p_texto, '')) like '%' || upper(trim(w)) || '%'
      order by length(trim(w)) desc, l.orden limit 1),
    (select id from lineas_venta where codigo = 'OTR' and activo),
    (select id from lineas_venta where activo order by orden limit 1))
$$;

-- Precio sugerido de la línea libre: {linea_id, linea, margen_objetivo, margen_minimo, precio_lista, precio_minimo}
create or replace function precio_linea_libre(p_descripcion text, p_linea uuid default null, p_costo numeric default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare l lineas_venta;
begin
  if not (tiene_permiso('ventas')) then raise exception 'Solo ventas.'; end if;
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
  if rol_actual() is distinct from 'ventas' then raise exception 'Solo el usuario de ventas agrega líneas libres en la OT.'; end if;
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
revoke all on function linea_venta_por_texto(text), precio_linea_libre(text, uuid, numeric) from public, anon;
grant execute on function linea_venta_por_texto(text), precio_linea_libre(text, uuid, numeric) to authenticated;

-- ------------------------------------------------------------------ 5) Comisiones (solo maestro)
insert into configuracion (clave, valor, tipo_dato, descripcion)
select c, v, t, d from (values
 ('comision_venta_minima', '2000', 'numero', 'Comisiones: venta mensual mínima del vendedor para cobrar bono ($, sin IVA).'),
 ('comision_venta_alta', '10000', 'numero', 'Comisiones: desde más de esta venta mensual aplica el bono por venta alto ($).'),
 ('comision_pct_venta_media', '2', 'numero', 'Comisiones: bono por venta (%) con venta entre el mínimo y la venta alta.'),
 ('comision_pct_venta_alta', '3', 'numero', 'Comisiones: bono por venta (%) con venta mayor a la venta alta.'),
 ('comision_margen_minimo', '33', 'numero', 'Comisiones: margen bruto mínimo (%). Por debajo no se paga bono.'),
 ('comision_margen_alto', '40', 'numero', 'Comisiones: margen bruto (%) desde el que aplica el bono por margen alto.'),
 ('comision_pct_margen_medio', '1', 'numero', 'Comisiones: bono por margen (%) entre el margen mínimo y el alto.'),
 ('comision_pct_margen_alto', '1.5', 'numero', 'Comisiones: bono por margen (%) con margen alto.'),
 ('comision_tecnico_pct_mo', '3', 'numero', 'Comisiones: % de la mano de obra facturada que gana el técnico que la hizo.'),
 ('comision_jefe_pct_utilidad', '2', 'numero', 'Comisiones: % de la utilidad bruta del mes para el jefe administrativo (si el margen del mes llega al mínimo).'),
 ('comision_jefe_usuario', '', 'texto', 'Comisiones: usuario que es el jefe administrativo.')
) x(c, v, t, d) where not exists (select 1 from configuracion y where y.clave = x.c);

create or replace function _cfg_num(p_clave text, p_def numeric) returns numeric
language sql stable security definer set search_path = public as $$ select coalesce(_num((select valor from configuracion where clave = p_clave)), p_def) $$;

create or replace function guardar_parametros_comisiones(p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare k text;
begin
  if rol_actual() is distinct from 'maestro' then raise exception 'Las comisiones las configura el maestro.'; end if;
  foreach k in array array['comision_venta_minima','comision_venta_alta','comision_pct_venta_media','comision_pct_venta_alta','comision_margen_minimo',
                           'comision_margen_alto','comision_pct_margen_medio','comision_pct_margen_alto','comision_tecnico_pct_mo','comision_jefe_pct_utilidad'] loop
    if p ? k then
      if _num(p->>k) is null or _num(p->>k) < 0 then raise exception 'Valor no válido en %.', k; end if;
      update configuracion set valor = (_num(p->>k))::text where clave = k;
    end if;
  end loop;
  if _num(p->>'comision_margen_minimo') > _num(p->>'comision_margen_alto') then raise exception 'El margen mínimo no puede ser mayor que el margen alto.'; end if;
  if p ? 'comision_jefe_usuario' then
    if nullif(p->>'comision_jefe_usuario', '') is not null and not exists (select 1 from usuarios where id = (p->>'comision_jefe_usuario')::uuid and activo) then
      raise exception 'Elija un usuario activo.'; end if;
    update configuracion set valor = coalesce(p->>'comision_jefe_usuario', '') where clave = 'comision_jefe_usuario';
  end if;
end $$;

-- Comisiones de un mes (sobre lo facturado: cotizaciones facturadas o finalizadas, por fecha de factura).
create or replace function comisiones_mes(p_mes date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_ini date := date_trunc('month', p_mes)::date; v_fin date := (date_trunc('month', p_mes) + interval '1 month - 1 day')::date;
  v_vmin numeric := _cfg_num('comision_venta_minima', 2000); v_valta numeric := _cfg_num('comision_venta_alta', 10000);
  v_pvm numeric := _cfg_num('comision_pct_venta_media', 2); v_pva numeric := _cfg_num('comision_pct_venta_alta', 3);
  v_mmin numeric := _cfg_num('comision_margen_minimo', 33); v_malto numeric := _cfg_num('comision_margen_alto', 40);
  v_pmm numeric := _cfg_num('comision_pct_margen_medio', 1); v_pma numeric := _cfg_num('comision_pct_margen_alto', 1.5);
  v_ptec numeric := _cfg_num('comision_tecnico_pct_mo', 3); v_pjefe numeric := _cfg_num('comision_jefe_pct_utilidad', 2);
  v_jefe uuid := nullif((select valor from configuracion where clave = 'comision_jefe_usuario'), '')::uuid;
  r jsonb;
begin
  if rol_actual() is distinct from 'maestro' then raise exception 'Las comisiones solo las ve el maestro.'; end if;
  with q as (
    select c.id, c.numero, c.orden_trabajo_id, coalesce(c.vendedor_id, c.creado_por) as vendedor_id,
           coalesce(c.factura_fecha, (c.finalizada_en at time zone 'America/Guayaquil')::date, c.fecha) as fecha_factura, c.factura_numero, c.cliente_id
      from ventas_cotizaciones c
     where not c.anulado and c.estado in ('facturada','finalizada')
       and coalesce(c.factura_fecha, (c.finalizada_en at time zone 'America/Guayaquil')::date, c.fecha) between v_ini and v_fin
  ), l as (
    select q.id as cot_id, li.tipo, li.subtotal, li.costo_unitario * li.cantidad as costo
      from q join ventas_cotizacion_lineas li on li.cotizacion_id = q.id and not li.anulado
  ), cot as (
    select q.*, coalesce((select sum(subtotal) from l where l.cot_id = q.id), 0) as venta, coalesce((select sum(costo) from l where l.cot_id = q.id), 0) as costo,
           coalesce((select sum(subtotal) from l where l.cot_id = q.id and l.tipo = 'trabajo'), 0) as venta_mo
      from q
  ), ven as (
    select vendedor_id, count(*) as ventas, sum(venta) as venta, sum(costo) as costo,
           round((sum(venta) - sum(costo)) / nullif(sum(venta), 0) * 100, 1) as margen
      from cot group by vendedor_id
  ), ven2 as (
    select ven.*,
      case when venta < v_vmin then 0 when venta > v_valta then v_pva else v_pvm end as p_venta,
      case when venta < v_vmin or coalesce(margen, 0) < v_mmin then 0 when margen >= v_malto then v_pma else v_pmm end as p_margen
      from ven
  ), ven3 as (
    select ven2.*, case when venta < v_vmin or coalesce(margen, 0) < v_mmin then 0 else p_venta + p_margen end as p_total from ven2
  ), -- Mano de obra repartida entre los técnicos de la OT de la cotización, según sus horas
  pesos as (
    select t.orden_trabajo_id, tt.tecnico_id, sum(coalesce(nullif(tt.horas, 0), nullif(tt.porcentaje, 0) / 100.0, 1)) as peso
      from ot_trabajo_tecnicos tt join ot_trabajos t on t.id = tt.trabajo_id and not t.anulado
     where not tt.anulado and t.orden_trabajo_id in (select orden_trabajo_id from cot where orden_trabajo_id is not null)
     group by 1, 2
  ), tec as (
    select p.tecnico_id, c.venta_mo * p.peso / sum(p.peso) over (partition by c.id) as venta_mo
      from cot c join pesos p on p.orden_trabajo_id = c.orden_trabajo_id where c.venta_mo > 0
  ), tec2 as (select tecnico_id, sum(venta_mo) as venta_mo from tec group by 1),
  tot as (select coalesce(sum(venta), 0) as venta, coalesce(sum(costo), 0) as costo from cot)
  select jsonb_build_object(
    'mes', to_char(v_ini, 'YYYY-MM'), 'desde', v_ini, 'hasta', v_fin,
    'parametros', jsonb_build_object('comision_venta_minima', v_vmin, 'comision_venta_alta', v_valta, 'comision_pct_venta_media', v_pvm, 'comision_pct_venta_alta', v_pva,
       'comision_margen_minimo', v_mmin, 'comision_margen_alto', v_malto, 'comision_pct_margen_medio', v_pmm, 'comision_pct_margen_alto', v_pma,
       'comision_tecnico_pct_mo', v_ptec, 'comision_jefe_pct_utilidad', v_pjefe, 'comision_jefe_usuario', v_jefe),
    'vendedores', coalesce((select jsonb_agg(jsonb_build_object(
        'vendedor_id', v.vendedor_id, 'nombre', coalesce(u.nombre_completo, '(sin vendedor)'), 'ventas', v.ventas, 'venta', round(v.venta, 2), 'costo', round(v.costo, 2),
        'utilidad', round(v.venta - v.costo, 2), 'margen_pct', v.margen, 'pct_venta', v.p_venta, 'pct_margen', v.p_margen, 'pct_total', v.p_total,
        'comision', round(v.venta * v.p_total / 100, 2),
        'explicacion', case when v.venta < v_vmin then 'Venta menor a $' || v_vmin || ': no paga bono'
                            when coalesce(v.margen, 0) < v_mmin then 'Margen bajo ' || v_mmin || ' %: anula el bono'
                            when v.venta > v_valta and v.margen >= v_malto then 'Venta alta + margen objetivo'
                            when v.venta > v_valta then 'Venta alta + buen margen'
                            when v.margen >= v_malto then 'Venta media + margen alto'
                            else 'Venta media + buen margen' end) order by v.venta desc)
      from ven3 v left join usuarios u on u.id = v.vendedor_id), '[]'::jsonb),
    'tecnicos', coalesce((select jsonb_agg(jsonb_build_object('tecnico_id', t.tecnico_id, 'nombre', te.nombres, 'venta_mo', round(t.venta_mo, 2),
        'pct', v_ptec, 'comision', round(t.venta_mo * v_ptec / 100, 2)) order by t.venta_mo desc)
      from tec2 t join tecnicos te on te.id = t.tecnico_id), '[]'::jsonb),
    'mo_sin_tecnico', round(coalesce((select sum(venta_mo) from cot) , 0) - coalesce((select sum(venta_mo) from tec2), 0), 2),
    'jefe', (select jsonb_build_object('usuario_id', v_jefe, 'nombre', (select nombre_completo from usuarios where id = v_jefe),
        'venta', round(venta, 2), 'utilidad', round(venta - costo, 2), 'margen_pct', round((venta - costo) / nullif(venta, 0) * 100, 1), 'pct', v_pjefe,
        'comision', case when v_jefe is not null and coalesce(round((venta - costo) / nullif(venta, 0) * 100, 1), 0) >= v_mmin then round((venta - costo) * v_pjefe / 100, 2) else 0 end,
        'explicacion', case when v_jefe is null then 'Elija quién es el jefe administrativo en Parámetros'
                            when coalesce(round((venta - costo) / nullif(venta, 0) * 100, 1), 0) < v_mmin then 'Margen del mes bajo ' || v_mmin || ' %: sin comisión'
                            else v_pjefe || ' % de la utilidad bruta del mes' end) from tot),
    'facturas', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'numero', c.numero, 'factura', c.factura_numero, 'fecha', c.fecha_factura,
        'vendedor', (select nombre_completo from usuarios where id = c.vendedor_id), 'cliente', (select nombre from clientes where id = c.cliente_id),
        'venta', round(c.venta, 2), 'costo', round(c.costo, 2), 'venta_mo', round(c.venta_mo, 2),
        'ot', (select numero from ordenes_trabajo where id = c.orden_trabajo_id)) order by c.fecha_factura, c.numero) from cot c), '[]'::jsonb)
  ) into r;
  r := jsonb_set(r, '{total}', to_jsonb(round(
         coalesce((select sum((e->>'comision')::numeric) from jsonb_array_elements(r->'vendedores') e), 0)
       + coalesce((select sum((e->>'comision')::numeric) from jsonb_array_elements(r->'tecnicos') e), 0)
       + coalesce((r->'jefe'->>'comision')::numeric, 0), 2)));
  return r;
end $$;
revoke all on function _cfg_num(text, numeric), guardar_parametros_comisiones(jsonb), comisiones_mes(date) from public, anon;
grant execute on function guardar_parametros_comisiones(jsonb), comisiones_mes(date) to authenticated;

notify pgrst, 'reload schema';
select 'Listo 061: montacargas, checklist 360, margen en línea libre y comisiones' as resultado;
