-- =====================================================================
-- 059: alertas y tablero de actas · rol coordinador de flota · recetas de mantenimiento preventivo
--   1) Rol "coordinador_flota": solo consulta (actas, OT, atención del día, flota).
--   2) Alertas de actas: unidades con cambio de chofer, ingreso o salida del taller sin acta, y
--      unidades que llevan muchos días sin acta. Avisos en la campanita a controlistas, supervisores y maestro.
--      Se revisan solas cada vez que llega la flota (cada 10 minutos desde la PC de la oficina).
--   3) Recetas preventivas: plan por intervalos de km (6K, 12K … 120K) con sus tareas (C, RCS, A, I).
--      En la OT se elige el intervalo y las tareas se cargan como trabajos (origen "preventivo").
-- Nada se borra: las alertas quedan "resueltas" con la fecha; las tareas se desactivan.
-- =====================================================================

-- ------------------------------------------------------------------ 1) Rol coordinador de flota
alter table usuarios drop constraint if exists usuarios_rol_check;
alter table usuarios add constraint usuarios_rol_check check (rol in ('maestro','gerente','supervisor','bodega','tecnico','compras','controlista','proveedor','lider_taller','ventas','coordinador_flota'));

-- ------------------------------------------------------------------ 2) Alertas de actas
create table if not exists parametros_actas (
  id               boolean primary key default true check (id),
  horas_gracia     integer not null default 24 check (horas_gracia between 1 and 240),
  dias_sin_acta    integer not null default 30 check (dias_sin_acta between 1 and 365),
  dias_historia_ot integer not null default 30 check (dias_historia_ot between 1 and 365),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);
comment on table parametros_actas is 'Alertas de actas: horas de plazo para hacer el acta, días sin acta y cuántos días de OT se revisan.';
insert into parametros_actas (id) values (true) on conflict do nothing;
alter table parametros_actas enable row level security;
drop policy if exists leer on parametros_actas;
create policy leer on parametros_actas for select to authenticated using (true);
revoke insert, update, delete on parametros_actas from anon, authenticated;
grant select on parametros_actas to authenticated;

-- Cuándo cambió el chofer asignado de la unidad (lo pone solo un trigger; sirve para dar el plazo del acta)
alter table vehiculos add column if not exists conductor_cambio_en timestamptz;
-- (las unidades que ya existen quedan sin fecha: solo avisa de los cambios desde ahora)
create or replace function tg_vehiculo_cambio_chofer() returns trigger
language plpgsql as $$
begin
  if tg_op = 'INSERT' or new.conductor_asignado_id is distinct from old.conductor_asignado_id then new.conductor_cambio_en := now(); end if;
  return new;
end $$;
drop trigger if exists t2_vehiculo_cambio_chofer on vehiculos;
create trigger t2_vehiculo_cambio_chofer before insert or update of conductor_asignado_id on vehiculos for each row execute function tg_vehiculo_cambio_chofer();

-- Última acta de cada unidad (para el tablero)
create or replace view v_actas_por_unidad with (security_invoker = true) as
with a as (
  select 'entrega'::text as tipo, id, numero, fecha_hora, vehiculo_id, conductor_id from actas_entrega where not anulado
  union all
  select 'recepcion', id, numero, fecha_hora, vehiculo_id, conductor_id from actas_recepcion where not anulado
), ult as (
  select distinct on (vehiculo_id) * from a order by vehiculo_id, fecha_hora desc
)
select v.id as vehiculo_id, v.codigo, v.placa, v.estado, v.propiedad, v.conductor_asignado_id, v.conductor_cambio_en,
       trim(coalesce(c.apellidos, '') || ' ' || coalesce(c.nombres, '')) as chofer_asignado,
       u.tipo as ultima_tipo, u.id as ultima_id, u.numero as ultima_numero, u.fecha_hora as ultima_fecha, u.conductor_id as ultima_conductor_id,
       trim(coalesce(cu.apellidos, '') || ' ' || coalesce(cu.nombres, '')) as ultima_chofer,
       (select count(*) from a where a.vehiculo_id = v.id) as total_actas,
       case when u.fecha_hora is null then null else floor(extract(epoch from now() - u.fecha_hora) / 86400)::int end as dias_sin_acta
  from vehiculos v
  left join ult u on u.vehiculo_id = v.id
  left join conductores c on c.id = v.conductor_asignado_id
  left join conductores cu on cu.id = u.conductor_id
 where v.estado <> 'venta';
grant select on v_actas_por_unidad to authenticated;

-- Alertas vigentes (cálculo al momento). Solo flota propia (los rentados no llevan actas de chofer).
create or replace function alertas_actas_actuales() returns table (tipo text, vehiculo_id uuid, codigo text, referencia text, detalle text, desde timestamptz, orden_trabajo_id uuid)
language sql stable security definer set search_path = public as $$
  with p as (select * from parametros_actas where id),
  u as (select x.* from v_actas_por_unidad x join vehiculos v on v.id = x.vehiculo_id where v.propiedad = 'propio' and v.estado <> 'venta')
  -- a) El sistema de flota le puso un chofer y la última acta no es una entrega a ese chofer
  select 'cambio_chofer', u.vehiculo_id, u.codigo, u.conductor_asignado_id::text,
         'Chofer nuevo: ' || coalesce(nullif(u.chofer_asignado, ''), 'sin nombre') || '. Falta el acta de entrega.', u.conductor_cambio_en, null::uuid
    from u, p
   where u.conductor_asignado_id is not null and u.conductor_cambio_en < now() - make_interval(hours => p.horas_gracia)
     and not coalesce(u.ultima_tipo = 'entrega' and u.ultima_conductor_id = u.conductor_asignado_id, false)
  union all
  -- b) La unidad se quedó sin chofer, pero la última acta es una entrega (nadie la recibió)
  select 'sin_recepcion_chofer', u.vehiculo_id, u.codigo, coalesce(u.ultima_id::text, ''),
         'Quedó sin chofer, pero la última acta es la entrega ' || u.ultima_numero || ' a ' || coalesce(nullif(u.ultima_chofer, ''), 'un chofer') || '. Falta el acta de recepción.', u.conductor_cambio_en, null::uuid
    from u, p
   where u.conductor_asignado_id is null and u.ultima_tipo = 'entrega' and u.conductor_cambio_en < now() - make_interval(hours => p.horas_gracia)
  union all
  -- c) Entró al taller (OT) y no hay acta de recepción
  select 'ot_sin_recepcion', o.vehiculo_id, v.codigo, o.id::text,
         'Entró al taller con la ' || o.numero || ' y no tiene acta de recepción.', o.fecha_apertura, o.id
    from ordenes_trabajo o join vehiculos v on v.id = o.vehiculo_id, p
   where not o.anulado and v.propiedad = 'propio' and o.fecha_apertura > now() - make_interval(days => p.dias_historia_ot)
     and o.fecha_apertura < now() - make_interval(hours => p.horas_gracia)
     and not exists (select 1 from actas_recepcion r where r.vehiculo_id = o.vehiculo_id and not r.anulado
                       and r.fecha_hora between o.fecha_apertura - interval '2 days' and coalesce(o.fecha_cierre, now()))
  union all
  -- d) Salió del taller y no hay acta de entrega
  select 'salida_sin_entrega', o.vehiculo_id, v.codigo, o.id::text,
         'Salió del taller (' || o.numero || ') y no tiene acta de entrega.', o.fecha_cierre, o.id
    from ordenes_trabajo o join vehiculos v on v.id = o.vehiculo_id, p
   where not o.anulado and o.estado = 'entregado' and v.propiedad = 'propio' and o.fecha_cierre > now() - make_interval(days => p.dias_historia_ot)
     and o.fecha_cierre < now() - make_interval(hours => p.horas_gracia)
     and not exists (select 1 from actas_entrega e where e.vehiculo_id = o.vehiculo_id and not e.anulado and e.fecha_hora >= o.fecha_cierre - interval '1 day')
  union all
  -- e) Unidad con chofer y sin acta hace mucho (o nunca)
  select 'sin_acta_dias', u.vehiculo_id, u.codigo, 'dias',
         case when u.ultima_fecha is null then 'Tiene chofer y nunca se le ha hecho un acta.' else 'Lleva ' || u.dias_sin_acta || ' días sin acta (última: ' || u.ultima_numero || ').' end,
         coalesce(u.ultima_fecha, u.conductor_cambio_en), null::uuid
    from u, p
   where u.conductor_asignado_id is not null and (u.ultima_fecha is null or u.ultima_fecha < now() - make_interval(days => p.dias_sin_acta))
$$;

-- Registro de alertas (para avisar una sola vez y saber cuándo se resolvió)
create table if not exists actas_alertas (
  id               uuid primary key default gen_random_uuid(),
  tipo             text not null check (tipo in ('cambio_chofer','sin_recepcion_chofer','ot_sin_recepcion','salida_sin_entrega','sin_acta_dias')),
  vehiculo_id      uuid not null references vehiculos(id),
  referencia       text not null default '',
  detalle          text,
  desde            timestamptz,
  orden_trabajo_id uuid references ordenes_trabajo(id),
  creada_en        timestamptz not null default now(),
  resuelta_en      timestamptz
);
comment on table actas_alertas is 'Alertas de actas faltantes. Se crean y se resuelven solas (revisar_alertas_actas); nunca se borran.';
create unique index if not exists actas_alertas_abierta on actas_alertas (tipo, vehiculo_id, referencia) where resuelta_en is null;
alter table actas_alertas enable row level security;
drop policy if exists leer on actas_alertas;
create policy leer on actas_alertas for select to authenticated using (rol_actual() is not null);
revoke insert, update, delete on actas_alertas from anon, authenticated;
grant select on actas_alertas to authenticated;
drop trigger if exists t0_sin_borrar on actas_alertas;
create trigger t0_sin_borrar before delete on actas_alertas for each row execute function tg_prohibir_borrado();

-- Revisa: abre las alertas nuevas (y avisa), cierra las que ya se resolvieron. Devuelve cuántas hay abiertas.
create or replace function revisar_alertas_actas() returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_nuevas int := 0; v_resueltas int := 0; r record; v_txt text;
  nombres constant jsonb := '{"cambio_chofer":"Cambio de chofer sin acta de entrega","sin_recepcion_chofer":"Unidad sin chofer y sin acta de recepción","ot_sin_recepcion":"Ingreso al taller sin acta de recepción","salida_sin_entrega":"Salida del taller sin acta de entrega","sin_acta_dias":"Unidades con muchos días sin acta"}';
begin
  create temp table if not exists _alertas_ahora (tipo text, vehiculo_id uuid, codigo text, referencia text, detalle text, desde timestamptz, orden_trabajo_id uuid) on commit drop;
  delete from _alertas_ahora;
  insert into _alertas_ahora select * from alertas_actas_actuales();
  -- Resueltas: ya no aparecen
  update actas_alertas a set resuelta_en = now()
   where a.resuelta_en is null and not exists (select 1 from _alertas_ahora x where x.tipo = a.tipo and x.vehiculo_id = a.vehiculo_id and x.referencia = a.referencia);
  get diagnostics v_resueltas = row_count;
  -- Nuevas, un aviso por tipo con las unidades
  for r in
    with ins as (
      insert into actas_alertas (tipo, vehiculo_id, referencia, detalle, desde, orden_trabajo_id)
      select x.tipo, x.vehiculo_id, x.referencia, x.detalle, x.desde, x.orden_trabajo_id from _alertas_ahora x
       where not exists (select 1 from actas_alertas a where a.resuelta_en is null and a.tipo = x.tipo and a.vehiculo_id = x.vehiculo_id and a.referencia = x.referencia)
      returning tipo, vehiculo_id)
    select ins.tipo, count(*) as n, string_agg(v.codigo, ', ' order by v.codigo) as codigos from ins join vehiculos v on v.id = ins.vehiculo_id group by ins.tipo
  loop
    v_nuevas := v_nuevas + r.n;
    v_txt := case when r.n > 12 then left(r.codigos, 120) || '… (' || r.n || ' unidades)' else r.codigos end;
    perform _notificar_rol(array['controlista','supervisor','maestro'], 'actas', (nombres->>r.tipo) || ' (' || r.n || ')', v_txt, '/actas/alertas', null);
  end loop;
  return jsonb_build_object('nuevas', v_nuevas, 'resueltas', v_resueltas, 'abiertas', (select count(*) from actas_alertas where resuelta_en is null));
end $$;
revoke all on function revisar_alertas_actas(), alertas_actas_actuales() from public, anon;
grant execute on function revisar_alertas_actas() to authenticated, service_role;

-- La revisión corre sola al final de cada sincronización de flota (cada 10 minutos desde la PC)
do $$ declare v_def text; begin
  v_def := pg_get_functiondef('sincronizar_flota(jsonb, text)'::regprocedure);
  if position('revisar_alertas_actas' in v_def) = 0 then
    v_def := regexp_replace(v_def, '(\n\s*return\s+[^;]*;\s*\nend)', E'\n  perform revisar_alertas_actas();\\1');
    if position('revisar_alertas_actas' in v_def) = 0 then raise exception '059: no se pudo enganchar la revisión de alertas en sincronizar_flota'; end if;
    execute v_def;
  end if;
end $$;

-- El maestro cambia los plazos
create or replace function guardar_parametros_actas(p_horas int, p_dias int) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not es_maestro() then raise exception 'Solo el maestro cambia los plazos de las alertas.'; end if;
  update parametros_actas set horas_gracia = p_horas, dias_sin_acta = p_dias, actualizado_en = now(), actualizado_por = usuario_actual() where id;
  perform revisar_alertas_actas();
end $$;
revoke all on function guardar_parametros_actas(int, int) from public, anon;
grant execute on function guardar_parametros_actas(int, int) to authenticated;

-- ------------------------------------------------------------------ 3) Recetas de mantenimiento preventivo
create table if not exists planes_mantenimiento (
  id            uuid primary key default gen_random_uuid(),
  nombre        text not null unique,
  descripcion   text,
  intervalo_km  numeric(12,1) not null check (intervalo_km > 0),
  ciclo_km      numeric(12,1) not null check (ciclo_km > 0),
  activo        boolean not null default true,
  creado_en timestamptz not null default now(), creado_por uuid references usuarios(id) default usuario_actual(),
  actualizado_en timestamptz, actualizado_por uuid references usuarios(id)
);
comment on table planes_mantenimiento is 'Planes (recetas) de mantenimiento preventivo: cada intervalo de km tiene sus tareas.';

create table if not exists planes_mantenimiento_tareas (
  id              uuid primary key default gen_random_uuid(),
  plan_id         uuid not null references planes_mantenimiento(id),
  orden           integer not null default 0,
  categoria       text not null,
  descripcion     text not null,
  intervencion_id uuid references intervenciones(id),
  acciones        jsonb not null default '{}'::jsonb,   -- {"6000":"C","12000":"I",...}: C cambio, RCS solo si la inspección lo indica, A ajuste, I inspección
  activo          boolean not null default true,
  creado_en timestamptz not null default now(), creado_por uuid references usuarios(id) default usuario_actual(),
  actualizado_en timestamptz, actualizado_por uuid references usuarios(id),
  unique (plan_id, descripcion)
);
comment on table planes_mantenimiento_tareas is 'Tareas de cada plan preventivo, con lo que toca en cada intervalo y el trabajo del tempario que les corresponde.';

create table if not exists ot_recetas_cargadas (
  id               uuid primary key default gen_random_uuid(),
  orden_trabajo_id uuid not null references ordenes_trabajo(id),
  plan_id          uuid not null references planes_mantenimiento(id),
  km_intervalo     numeric(12,1) not null,
  trabajos         integer not null default 0,
  hallazgos        integer not null default 0,
  creado_en timestamptz not null default now(), creado_por uuid references usuarios(id) default usuario_actual()
);
comment on table ot_recetas_cargadas is 'Qué receta preventiva (plan e intervalo) se cargó en cada OT.';

do $$ declare t text; begin
  foreach t in array array['planes_mantenimiento','planes_mantenimiento_tareas','ot_recetas_cargadas'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists leer on %I', t);
    execute format('create policy leer on %I for select to authenticated using (rol_actual() is not null)', t);
    execute format('revoke insert, update, delete on %I from anon, authenticated', t);
    execute format('grant select on %I to authenticated', t);
    execute format('drop trigger if exists t0_sin_borrar on %I', t);
    execute format('create trigger t0_sin_borrar before delete on %I for each row execute function tg_prohibir_borrado()', t);
  end loop;
end $$;

-- El maestro (o quien edita catálogos) guarda un plan completo (crear o actualizar por nombre). Las tareas que ya no vienen se desactivan.
-- p = {nombre, descripcion, intervalo_km, ciclo_km, tareas: [{categoria, descripcion, acciones, intervencion_id?}]}
create or replace function guardar_plan_mantenimiento(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_plan uuid; t jsonb; i int := 0; v_n int := 0;
begin
  if usuario_actual() is not null and not tiene_permiso('editar_catalogos') then raise exception 'Solo el maestro (o quien edita catálogos) cambia los planes preventivos.'; end if;
  if coalesce(trim(p->>'nombre'), '') = '' then raise exception 'Falta el nombre del plan.'; end if;
  if jsonb_typeof(p->'tareas') is distinct from 'array' or jsonb_array_length(p->'tareas') = 0 then raise exception 'El plan no trae tareas.'; end if;
  insert into planes_mantenimiento (nombre, descripcion, intervalo_km, ciclo_km)
  values (trim(p->>'nombre'), nullif(trim(p->>'descripcion'), ''), (p->>'intervalo_km')::numeric, (p->>'ciclo_km')::numeric)
  on conflict (nombre) do update set descripcion = coalesce(excluded.descripcion, planes_mantenimiento.descripcion), intervalo_km = excluded.intervalo_km,
       ciclo_km = excluded.ciclo_km, activo = true, actualizado_en = now(), actualizado_por = usuario_actual()
  returning id into v_plan;
  for t in select * from jsonb_array_elements(p->'tareas') loop
    i := i + 1;
    continue when coalesce(trim(t->>'descripcion'), '') = '';
    insert into planes_mantenimiento_tareas (plan_id, orden, categoria, descripcion, acciones, intervencion_id)
    values (v_plan, i, upper(trim(coalesce(t->>'categoria', 'GENERAL'))), trim(t->>'descripcion'), coalesce(t->'acciones', '{}'), nullif(t->>'intervencion_id', '')::uuid)
    on conflict (plan_id, descripcion) do update set orden = excluded.orden, categoria = excluded.categoria, acciones = excluded.acciones, activo = true,
         intervencion_id = coalesce(excluded.intervencion_id, planes_mantenimiento_tareas.intervencion_id), actualizado_en = now(), actualizado_por = usuario_actual();
    v_n := v_n + 1;
  end loop;
  update planes_mantenimiento_tareas set activo = false, actualizado_en = now(), actualizado_por = usuario_actual()
   where plan_id = v_plan and activo and descripcion not in (select trim(x->>'descripcion') from jsonb_array_elements(p->'tareas') x);
  return jsonb_build_object('plan_id', v_plan, 'tareas', v_n);
end $$;

-- Enlazar una tarea con el trabajo del tempario (para que se cargue con sus horas)
create or replace function enlazar_tarea_plan(p_tarea uuid, p_intervencion uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not tiene_permiso('editar_catalogos') then raise exception 'Solo el maestro (o quien edita catálogos) enlaza las tareas con el tempario.'; end if;
  update planes_mantenimiento_tareas set intervencion_id = p_intervencion, actualizado_en = now(), actualizado_por = usuario_actual() where id = p_tarea;
  if not found then raise exception 'Tarea no encontrada.'; end if;
end $$;

-- Cargar la receta en la OT. p = {orden_trabajo_id, plan_id, km_intervalo, tareas: [ids], tecnicos: [{tecnico_id}]}
-- Las tareas enlazadas al tempario se cargan como trabajos (origen "preventivo"); las que no, como hallazgos por atender.
create or replace function cargar_receta_preventiva(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_ot uuid := (p->>'orden_trabajo_id')::uuid; v_plan planes_mantenimiento; v_km numeric := (p->>'km_intervalo')::numeric;
        v_clave text; t record; v_trab int := 0; v_hall int := 0; v_ya int := 0; v_etq text;
begin
  if not tiene_permiso('operar_ot') then raise exception 'Solo el supervisor carga la receta preventiva.'; end if;
  if not ot_abierta(v_ot) then raise exception 'La OT está cerrada o anulada: ya no se puede modificar.'; end if;
  select * into v_plan from planes_mantenimiento where id = (p->>'plan_id')::uuid and activo;
  if v_plan.id is null then raise exception 'Plan preventivo no encontrado.'; end if;
  if v_km is null or v_km <= 0 or mod(v_km, v_plan.intervalo_km) <> 0 or v_km > v_plan.ciclo_km then raise exception 'Intervalo no válido para el plan %.', v_plan.nombre; end if;
  if jsonb_typeof(p->'tareas') is distinct from 'array' or jsonb_array_length(p->'tareas') = 0 then raise exception 'Elija al menos una tarea.'; end if;
  v_clave := (v_km / 1000)::int || 'K';
  for t in
    select pt.*, coalesce(pt.acciones->>(v_km::bigint)::text, '') as accion
      from planes_mantenimiento_tareas pt
     where pt.plan_id = v_plan.id and pt.activo and pt.id in (select (x #>> '{}')::uuid from jsonb_array_elements(p->'tareas') x)
     order by pt.orden
  loop
    v_etq := 'Preventivo ' || v_clave || ' · ' || case t.accion when 'C' then 'Cambio' when 'RCS' then 'Si la inspección lo indica' when 'A' then 'Ajuste' when 'I' then 'Inspección' else 'Tarea' end || ': ' || t.descripcion;
    if t.intervencion_id is not null then
      -- No repetir el mismo trabajo preventivo en la OT
      if exists (select 1 from ot_trabajos w where w.orden_trabajo_id = v_ot and not w.anulado and w.intervencion_id = t.intervencion_id and w.origen = 'preventivo') then
        v_ya := v_ya + 1; continue;
      end if;
      perform guardar_trabajo(jsonb_build_object('orden_trabajo_id', v_ot, 'intervencion_id', t.intervencion_id, 'cantidad', 0, 'origen', 'preventivo',
                                                 'observacion', v_etq, 'tecnicos', coalesce(p->'tecnicos', '[]'::jsonb)));
      v_trab := v_trab + 1;
    else
      if exists (select 1 from ot_hallazgos h where h.orden_trabajo_id = v_ot and h.descripcion = v_etq) then v_ya := v_ya + 1; continue; end if;
      insert into ot_hallazgos (orden_trabajo_id, descripcion, taller, estado) values (v_ot, v_etq, 'mecanica', 'pendiente');
      v_hall := v_hall + 1;
    end if;
  end loop;
  insert into ot_recetas_cargadas (orden_trabajo_id, plan_id, km_intervalo, trabajos, hallazgos) values (v_ot, v_plan.id, v_km, v_trab, v_hall);
  return jsonb_build_object('trabajos', v_trab, 'hallazgos', v_hall, 'repetidas', v_ya, 'intervalo', v_clave);
end $$;

revoke all on function guardar_plan_mantenimiento(jsonb), enlazar_tarea_plan(uuid, uuid), cargar_receta_preventiva(jsonb) from public, anon;
grant execute on function guardar_plan_mantenimiento(jsonb), enlazar_tarea_plan(uuid, uuid), cargar_receta_preventiva(jsonb) to authenticated;

-- Plan inicial: "Plan preventivo de plataformas" (Excel de Distrilógico, 48 tareas, cada 6.000 km, ciclo de 120.000 km)
do $$
declare km int[] := array[6000,12000,18000,24000,30000,36000,42000,48000,54000,60000,66000,72000,78000,84000,90000,96000,102000,108000,114000,120000];
  filas text[][] := array[
  ['MANTENIMIENTO','Cambio de aceite de motor','C,C,C,C,C,C,C,C,C,C,C,C,C,C,C,C,C,C,C,C'],
  ['MANTENIMIENTO','Cambio de aceite de corona',',,,C,,,,C,,,,C,,,,C,,,,C'],
  ['MANTENIMIENTO','Cambio de aceite de transmisión',',,,C,,,,C,,,,C,,,,C,,,,C'],
  ['MANTENIMIENTO','Cambio de aceite de dirección hidráulica','I,I,I,I,C,I,I,I,I,C,I,I,I,I,C,I,I,I,I,C'],
  ['MANTENIMIENTO','Lubricación de puntos de grasa, suspensión y crucetas','C,C,C,C,C,C,C,C,C,C,C,C,C,C,C,C,C,C,C,C'],
  ['MANTENIMIENTO','Cambio de bandas de motor','I,I,I,RCS,I,I,I,C,I,I,I,RCS,I,I,I,C,I,I,I,RCS'],
  ['MANTENIMIENTO','Cambio de bandas de accesorios','I,I,I,RCS,I,I,I,C,I,I,I,RCS,I,I,I,C,I,I,I,RCS'],
  ['MANTENIMIENTO','Cambio de filtro de aire de motor','C,C,C,C,C,C,C,C,C,C,C,C,C,C,C,C,C,C,C,C'],
  ['MANTENIMIENTO','Cambio de filtro de combustible y sedimentador','C,C,C,C,C,C,C,C,C,C,C,C,C,C,C,C,C,C,C,C'],
  ['MANTENIMIENTO','Limpieza de sistema de inyección Canister','C,C,C,C,C,C,C,C,C,C,C,C,C,C,C,C,C,C,C,C'],
  ['MANTENIMIENTO','Limpieza de tanque de combustibles',',I,A,,I,A,,I,A,,I,A,,I,A,,I,A,,'],
  ['MANTENIMIENTO','Cambio de filtro secador',',,,I,C,,,,I,C,,,,I,C,,,,I,C'],
  ['MOTOR Y ENFRIAMIENTO','Cambio de refrigerante de motor','I,I,I,I,I,I,I,I,I,C,I,I,I,I,I,I,I,I,I,C'],
  ['MOTOR Y ENFRIAMIENTO','Calibración de motor (válvulas y reajuste de cabezote)',',,,A,,,,A,,,,A,,,,A,,,,A'],
  ['MOTOR Y ENFRIAMIENTO','Limpieza de cuerpo de aceleración / sensores',',,A,,,A,,,A,,,A,,,A,,,A,,'],
  ['MOTOR Y ENFRIAMIENTO','Cambio de mangueras / cañerías de refrigerante',',I,,C,,I,,C,,I,,C,,I,,C,,I,,C'],
  ['MOTOR Y ENFRIAMIENTO','Cambio de termostato',',I,,C,,I,,C,,I,,C,,I,,C,,I,,C'],
  ['MOTOR Y ENFRIAMIENTO','Cambio de radiador [RCS — solo si inspección lo indica]','I,I,I,I,RCS,I,I,I,I,RCS,I,I,I,I,RCS,I,I,I,RCS,I'],
  ['MOTOR Y ENFRIAMIENTO','Cambio de bomba de refrigerante',',,,,RCS,,,,,C,,,,,RCS,,,,,C'],
  ['FRENOS','Cambio de grasa y/o rulimanes de rueda',',,,,C,,,,,C,,,,,C,,,,,C'],
  ['FRENOS','Cambio de líquido de freno','I,I,I,I,I,I,I,I,I,C,I,I,I,I,I,I,I,I,I,C'],
  ['FRENOS','Cambio de mangueras flexibles','I,I,I,I,C,I,I,I,I,C,I,I,I,I,I,C,I,I,I,C'],
  ['FRENOS','Regulación de freno de mano','A,A,A,C,A,A,A,C,A,A,A,C,A,A,A,C,A,A,A,C'],
  ['FRENOS','Limpieza y regulación de frenos','I,A,I,A,I,A,I,A,I,A,I,A,I,A,I,A,I,A,I,A'],
  ['FRENOS','Cambio de zapatas / servicio frenos completo (incl. cil. prc.)','I,C,I,C,I,C,I,C,I,C,I,C,I,C,I,C,I,C,I,C'],
  ['FRENOS','Cambio de zapatillas y/o cilindros de rueda','I,I,I,C,I,I,I,C,I,I,I,C,I,I,I,C,I,I,I,C'],
  ['FRENOS','Cambio del sistema de freno de ahogo (obturador)',',I,,I,,I,C,,I,,I,,I,C,,I,,I,,RCS'],
  ['EMBRAGUE','Cambio de mangueras / cañerías hidráulico de embrague',',,I,,,C,,,I,,,C,,,I,,,C,,'],
  ['EMBRAGUE','Cambio de kit de embrague / booster / cil. embrague',',,C,,,C,,,C,,,C,,,C,,,C,,'],
  ['EMBRAGUE','Regulación de booster y pedal de embrague (sist. neumático)','I,A,,I,A,,I,A,,I,A,,I,A,,I,A,,I,A'],
  ['SUSPENSION','Alineación, balanceo y rotación de llantas',',C,,C,,C,,C,,C,,C,,C,,C,,C,,C'],
  ['SUSPENSION','Cambio de amortiguadores delanteros',',,I,,,C,,,I,,,C,,,I,,,C,,'],
  ['SUSPENSION','Cambio de amortiguadores posteriores',',,I,,,C,,,I,,,C,,,I,,,C,,'],
  ['SUSPENSION','Cambio de cauchos de barra estabilizadora',',I,,I,,C,,I,,I,,C,,I,,I,,C,,I'],
  ['SUSPENSION','Cambio de cauchos, pines y bocines de paquete del/post','I,I,I,RCS,I,I,I,RCS,I,I,I,RCS,I,I,I,RCS,I,I,I,RCS'],
  ['SUSPENSION','Cambio de pines y bocines del frontal','I,I,I,RCS,I,I,I,RCS,I,I,I,RCS,I,I,I,RCS,I,I,I,RCS'],
  ['SUSPENSION','Cambio de crucetas del cardán',',,I,,,C,,,I,,,C,,,I,,,C,,'],
  ['SUSPENSION','Cambio de rulimán central del cardán',',,I,,,C,,,I,,,C,,,I,,,C,,'],
  ['SUSPENSION','Cambio de terminales de barra de reenvío (corta)',',I,I,I,C,,I,I,I,C,,I,I,I,C,,I,I,I,C'],
  ['SUSPENSION','Cambio de terminales de barra transversal (larga)',',I,I,I,C,,I,I,I,C,,I,I,I,C,,I,I,I,C'],
  ['SUSPENSION','Reajuste de pernos de rueda','A,A,A,A,A,A,A,A,A,A,A,A,A,A,A,A,A,A,A,A'],
  ['SUSPENSION','Reajuste de suspensión','A,A,A,A,A,A,A,A,A,A,A,A,A,A,A,A,A,A,A,A'],
  ['ELECTRICO','Mtto. baterías, bornes, puente / agua destilada','A,A,A,A,A,A,A,A,A,A,A,A,A,A,A,A,A,A,A,A'],
  ['ELECTRICO','Cambio de batería',',,,I,I,C,,,,I,I,C,,,,I,I,C,,'],
  ['ELECTRICO','Escaneo de DTC de ECM (scanner de códigos de falla)','A,A,A,A,A,A,A,A,A,A,A,A,A,A,A,A,A,A,A,A'],
  ['ELECTRICO','Revisión sistema de luces, guías, halógenos y pito de retro','I,I,I,I,I,I,I,I,I,I,I,I,I,I,I,I,I,I,I,I'],
  ['ELECTRICO','Cambio de alternador',',I,,I,C,,I,,I,C,,I,,I,C,,I,,I,C'],
  ['ELECTRICO','Cambio de motor de arranque',',I,,I,C,,I,,I,C,,I,,I,C,,I,,I,C']];
  f int; k int; acc text[]; obj jsonb; tareas jsonb := '[]';
begin
  if exists (select 1 from planes_mantenimiento where nombre = 'Plan preventivo de plataformas') then return; end if;
  for f in 1 .. array_length(filas, 1) loop
    acc := string_to_array(filas[f][3], ','); obj := '{}';
    for k in 1 .. 20 loop
      if coalesce(acc[k], '') <> '' then obj := obj || jsonb_build_object(km[k]::text, acc[k]); end if;
    end loop;
    tareas := tareas || jsonb_build_object('categoria', filas[f][1], 'descripcion', filas[f][2], 'acciones', obj);
  end loop;
  perform guardar_plan_mantenimiento(jsonb_build_object('nombre', 'Plan preventivo de plataformas', 'descripcion', 'Excel “Plan Preventivo de plataformas Distrilógico”: 48 tareas, cada 6.000 km, ciclo de 120.000 km.',
                                                        'intervalo_km', 6000, 'ciclo_km', 120000, 'tareas', tareas));
end $$;

notify pgrst, 'reload schema';
select 'Listo 059: alertas de actas, coordinador de flota y recetas preventivas (' || (select count(*) from planes_mantenimiento_tareas) || ' tareas)' as resultado;
