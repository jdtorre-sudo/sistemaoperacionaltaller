set client_min_messages = warning;
-- =====================================================================
-- 017 · Fase 5 · Gestión de personal
--   - Turnos (lunes a viernes 9:00–18:00, nocturno 20:00–05:00, sábado en dos
--     grupos, domingo 9:00–15:00), editables en Maestros. Cada técnico tiene su
--     turno base de lunes a viernes; sábado y domingo se marca quién trabaja.
--   - Feriados: se trabaja y se devuelve con un día libre entre semana.
--   - Asistencia diaria, novedades, vacaciones / días libres / permisos /
--     licencias (solicitados por el técnico o registrados ya aprobados).
--   - Saldos: vacaciones (15 días calendario por año) y días libres a favor
--     (feriados trabajados). Utilización = horas estándar ÷ horas presentes.
-- Se puede ejecutar más de una vez.
-- =====================================================================

-- ------------------------------------------------- Catálogos
create table if not exists turnos (
  id               uuid primary key default gen_random_uuid(),
  nombre           text not null unique,
  hora_inicio      time not null,
  hora_fin         time not null,
  descanso_min     integer not null default 0 check (descanso_min >= 0),
  dias             integer[] not null default '{1,2,3,4,5}',   -- 1 = lunes … 7 = domingo
  orden            integer not null default 0,
  activo           boolean not null default true,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);
-- Horas de un turno (si termina al día siguiente, cruza la medianoche)
create or replace function horas_turno(p_inicio time, p_fin time, p_descanso int default 0) returns numeric
language sql immutable as $$
  select round(((extract(epoch from (p_fin - p_inicio)) / 3600 + case when p_fin <= p_inicio then 24 else 0 end) - coalesce(p_descanso, 0) / 60.0)::numeric, 2)
$$;

insert into turnos (nombre, hora_inicio, hora_fin, dias, orden) values
 ('Lunes a viernes', '09:00', '18:00', '{1,2,3,4,5}', 1),
 ('Nocturno', '20:00', '05:00', '{1,2,3,4,5}', 2),
 ('Sábado · grupo mañana', '09:00', '13:00', '{6}', 3),
 ('Sábado · grupo mediodía', '12:00', '18:00', '{6}', 4),
 ('Domingo', '09:00', '15:00', '{7}', 5)
on conflict (nombre) do nothing;

create table if not exists feriados (
  id               uuid primary key default gen_random_uuid(),
  fecha            date not null unique,
  nombre           text not null,
  activo           boolean not null default true,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);

alter table tecnicos add column if not exists turno_id uuid references turnos(id);
alter table tecnicos add column if not exists saldo_vacaciones_inicial numeric(6,2);
alter table tecnicos add column if not exists saldo_vacaciones_fecha date;
alter table tecnicos add column if not exists saldo_libres_inicial numeric(6,2);
update tecnicos set turno_id = (select id from turnos where nombre = 'Lunes a viernes') where turno_id is null;

-- ------------------------------------------------- Registros
create table if not exists asistencia (
  id               uuid primary key default gen_random_uuid(),
  fecha            date not null,
  tecnico_id       uuid not null references tecnicos(id),
  estado           text not null check (estado in ('presente','atraso','falta','permiso','dia_libre','vacaciones','licencia_medica','no_programado')),
  turno_id         uuid references turnos(id),
  hora_entrada     time,
  hora_salida      time,
  horas_descuento  numeric(5,2) not null default 0 check (horas_descuento >= 0),
  horas_presentes  numeric(5,2) not null default 0,
  feriado          boolean not null default false,
  comentario       text,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  unique (fecha, tecnico_id)
);

create table if not exists novedades_personal (
  id               uuid primary key default gen_random_uuid(),
  fecha            date not null,
  tecnico_id       uuid not null references tecnicos(id),
  tipo             text not null,
  horas            numeric(5,2),
  comentario       text,
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);

create table if not exists ausencias (
  id               uuid primary key default gen_random_uuid(),
  tecnico_id       uuid not null references tecnicos(id),
  tipo             text not null check (tipo in ('vacaciones','dia_libre','permiso','licencia_medica')),
  desde            date not null,
  hasta            date not null,
  dias             numeric(6,2) not null,
  motivo           text,
  estado           text not null default 'solicitado' check (estado in ('solicitado','aprobado','rechazado')),
  origen           text not null default 'tecnico' check (origen in ('tecnico','supervisor')),
  resuelto_por     uuid references usuarios(id),
  resuelto_en      timestamptz,
  comentario_resolucion text,
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  check (hasta >= desde),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create index if not exists ausencias_fechas on ausencias (desde, hasta) where not anulado;

do $$ begin perform aplicar_reglas_comunes(); end $$;

-- ------------------------------------------------- Permisos (RLS)
alter table turnos enable row level security;
alter table feriados enable row level security;
alter table asistencia enable row level security;
alter table novedades_personal enable row level security;
alter table ausencias enable row level security;
do $$
declare t text;
begin
  foreach t in array array['turnos','feriados','asistencia','novedades_personal','ausencias'] loop
    execute format('drop policy if exists leer on %I', t);
    execute format('drop policy if exists crear on %I', t);
    execute format('drop policy if exists modificar on %I', t);
  end loop;
end $$;
-- Turnos y feriados: los ven todos; los cambia el maestro
create policy leer on turnos for select to authenticated using ((select rol_actual()) is not null);
create policy crear on turnos for insert to authenticated with check (es_maestro());
create policy modificar on turnos for update to authenticated using (es_maestro());
create policy leer on feriados for select to authenticated using ((select rol_actual()) is not null);
create policy crear on feriados for insert to authenticated with check (es_maestro());
create policy modificar on feriados for update to authenticated using (es_maestro());
-- Asistencia, novedades y ausencias: gestión de personal ve todo; el técnico solo lo suyo
create policy leer on asistencia for select to authenticated using ((select tiene_permiso('gestion_personal')) or tecnico_id = (select tecnico_actual()));
create policy leer on novedades_personal for select to authenticated using ((select tiene_permiso('gestion_personal')) or tecnico_id = (select tecnico_actual()));
create policy crear on novedades_personal for insert to authenticated with check ((select tiene_permiso('gestion_personal')));
create policy modificar on novedades_personal for update to authenticated using ((select tiene_permiso('gestion_personal')));
create policy leer on ausencias for select to authenticated using ((select tiene_permiso('gestion_personal')) or tecnico_id = (select tecnico_actual()));
grant select, insert, update on turnos, feriados, novedades_personal to authenticated;
grant select on asistencia, ausencias to authenticated;
revoke insert, update on asistencia, ausencias from authenticated;
revoke delete, truncate on turnos, feriados, asistencia, novedades_personal, ausencias from authenticated, anon;

-- ------------------------------------------------- Ausencias (vacaciones, días libres, permisos, licencias)
-- p: {tecnico_id?, tipo, desde, hasta, motivo}. El técnico solicita para sí (queda "solicitado");
-- gestión de personal registra para cualquiera (queda "aprobado").
create or replace function registrar_ausencia(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_tec uuid; v_desde date := _fecha(p->>'desde'); v_hasta date := coalesce(_fecha(p->>'hasta'), _fecha(p->>'desde')); v_id uuid; v_gp boolean := tiene_permiso('gestion_personal'); v_dias numeric;
begin
  v_tec := coalesce(nullif(p->>'tecnico_id', '')::uuid, tecnico_actual());
  if v_tec is null then raise exception 'Elija el técnico.'; end if;
  if not v_gp and v_tec is distinct from tecnico_actual() then raise exception 'Solo puede solicitar para usted mismo.'; end if;
  if coalesce(p->>'tipo', '') not in ('vacaciones','dia_libre','permiso','licencia_medica') then raise exception 'Elija el tipo (vacaciones, día libre, permiso o licencia médica).'; end if;
  if v_desde is null then raise exception 'Elija la fecha de inicio.'; end if;
  if v_hasta < v_desde then raise exception 'La fecha final no puede ser antes de la inicial.'; end if;
  if exists (select 1 from ausencias where tecnico_id = v_tec and not anulado and estado <> 'rechazado' and daterange(desde, hasta, '[]') && daterange(v_desde, v_hasta, '[]')) then
    raise exception 'Ya hay una solicitud o ausencia en esas fechas.';
  end if;
  v_dias := (v_hasta - v_desde) + 1;   -- días calendario
  insert into ausencias (tecnico_id, tipo, desde, hasta, dias, motivo, estado, origen, resuelto_por, resuelto_en)
  values (v_tec, p->>'tipo', v_desde, v_hasta, v_dias, nullif(trim(p->>'motivo'), ''),
          case when v_gp and coalesce((p->>'solicitud')::boolean, false) = false then 'aprobado' else 'solicitado' end,
          case when v_gp and v_tec is distinct from tecnico_actual() then 'supervisor' else 'tecnico' end,
          case when v_gp then usuario_actual() end, case when v_gp then now() end)
  returning id into v_id;
  return v_id;
end $$;

create or replace function resolver_ausencia(p_id uuid, p_aprobar boolean, p_comentario text) returns void
language plpgsql security definer set search_path = public as $$
declare a ausencias;
begin
  if not tiene_permiso('gestion_personal') then raise exception 'Solo el supervisor o el maestro aprueban solicitudes.'; end if;
  select * into a from ausencias where id = p_id;
  if a.id is null or a.anulado then raise exception 'La solicitud no existe o está anulada.'; end if;
  if a.estado <> 'solicitado' then raise exception 'La solicitud ya fue resuelta.'; end if;
  if not p_aprobar and coalesce(trim(p_comentario), '') = '' then raise exception 'Escriba el motivo del rechazo.'; end if;
  update ausencias set estado = case when p_aprobar then 'aprobado' else 'rechazado' end, resuelto_por = usuario_actual(), resuelto_en = now(),
         comentario_resolucion = nullif(trim(p_comentario), '') where id = p_id;
end $$;

create or replace function anular_ausencia(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare a ausencias;
begin
  select * into a from ausencias where id = p_id;
  if a.id is null then raise exception 'No existe.'; end if;
  -- El técnico puede retirar su propia solicitud mientras está pendiente
  if not tiene_permiso('gestion_personal') and not (a.tecnico_id = tecnico_actual() and a.estado = 'solicitado') then
    raise exception 'No puede anular esta ausencia.';
  end if;
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo.'; end if;
  update ausencias set anulado = true, anulado_motivo = trim(p_motivo) where id = p_id and not anulado;
end $$;

-- ------------------------------------------------- Asistencia
-- Guarda la asistencia de un día. filas: [{tecnico_id, estado, turno_id, hora_entrada, hora_salida, horas_descuento, comentario}]
create or replace function guardar_asistencia(p_fecha date, p_filas jsonb) returns integer
language plpgsql security definer set search_path = public as $$
declare f jsonb; n int := 0; v_turno turnos; v_horas numeric; v_estado text; v_ent time; v_sal time; v_desc numeric; v_fer boolean;
begin
  if not tiene_permiso('gestion_personal') then raise exception 'Solo el supervisor registra la asistencia.'; end if;
  if p_fecha is null then raise exception 'Falta la fecha.'; end if;
  if p_fecha > (now() at time zone 'America/Guayaquil')::date then raise exception 'No se registra asistencia de días futuros.'; end if;
  v_fer := exists (select 1 from feriados where fecha = p_fecha and activo);
  for f in select * from jsonb_array_elements(coalesce(p_filas, '[]'::jsonb)) loop
    v_estado := f->>'estado';
    if v_estado not in ('presente','atraso','falta','permiso','dia_libre','vacaciones','licencia_medica','no_programado') then
      raise exception 'Estado no válido: %', v_estado;
    end if;
    select * into v_turno from turnos where id = nullif(f->>'turno_id', '')::uuid;
    v_ent := nullif(f->>'hora_entrada', '')::time; v_sal := nullif(f->>'hora_salida', '')::time;
    v_desc := coalesce(_num(f->>'horas_descuento'), 0);
    if v_estado in ('presente','atraso','permiso') then
      if v_ent is not null and v_sal is not null then v_horas := horas_turno(v_ent, v_sal, coalesce(v_turno.descanso_min, 0));
      elsif v_turno.id is not null then v_horas := horas_turno(v_turno.hora_inicio, v_turno.hora_fin, v_turno.descanso_min);
      else v_horas := coalesce((select jornada_horas from tecnicos where id = (f->>'tecnico_id')::uuid), 8); end if;
      v_horas := greatest(v_horas - v_desc, 0);
    else
      v_horas := 0;
    end if;
    insert into asistencia (fecha, tecnico_id, estado, turno_id, hora_entrada, hora_salida, horas_descuento, horas_presentes, feriado, comentario)
    values (p_fecha, (f->>'tecnico_id')::uuid, v_estado, v_turno.id, v_ent, v_sal, v_desc, v_horas, v_fer, nullif(trim(f->>'comentario'), ''))
    on conflict (fecha, tecnico_id) do update set estado = excluded.estado, turno_id = excluded.turno_id, hora_entrada = excluded.hora_entrada,
      hora_salida = excluded.hora_salida, horas_descuento = excluded.horas_descuento, horas_presentes = excluded.horas_presentes,
      feriado = excluded.feriado, comentario = excluded.comentario;
    n := n + 1;
  end loop;
  return n;
end $$;

-- ------------------------------------------------- Saldos y utilización
-- Vacaciones: saldo inicial (a su fecha) + 15 días por año desde esa fecha (o desde el ingreso) − vacaciones aprobadas.
-- Días libres a favor: saldo inicial + feriados trabajados − días libres aprobados.
create or replace view v_saldos_personal as
select t.id as tecnico_id, t.codigo, t.nombres, t.especialidad, t.fecha_ingreso, t.saldo_vacaciones_inicial, t.saldo_vacaciones_fecha,
       round(coalesce(t.saldo_vacaciones_inicial, 0)
             + parametro_num('dias_vacaciones_anuales', 15) / 365.0
               * greatest(current_date - coalesce(t.saldo_vacaciones_fecha, t.fecha_ingreso, current_date), 0), 2) as vacaciones_ganadas,
       coalesce((select sum(a.dias) from ausencias a where a.tecnico_id = t.id and not a.anulado and a.estado = 'aprobado' and a.tipo = 'vacaciones'
                  and a.desde >= coalesce(t.saldo_vacaciones_fecha, t.fecha_ingreso, '1900-01-01'::date)), 0) as vacaciones_tomadas,
       coalesce((select sum(a.dias) from ausencias a where a.tecnico_id = t.id and not a.anulado and a.estado = 'solicitado' and a.tipo = 'vacaciones'), 0) as vacaciones_pendientes,
       coalesce(t.saldo_libres_inicial, 0)
         + (select count(*) from asistencia s where s.tecnico_id = t.id and s.feriado and s.estado in ('presente','atraso')) as libres_ganados,
       coalesce((select sum(a.dias) from ausencias a where a.tecnico_id = t.id and not a.anulado and a.estado = 'aprobado' and a.tipo = 'dia_libre'), 0) as libres_tomados
  from tecnicos t
 where t.activo and ((select tiene_permiso('gestion_personal')) or t.id = (select tecnico_actual()));

create or replace function utilizacion_personal(p_desde date, p_hasta date) returns table (
  tecnico_id uuid, codigo text, nombres text, especialidad text, horas_presentes numeric, horas_estandar numeric, utilizacion numeric,
  dias_presente bigint, faltas bigint, atrasos bigint, imprevistos_min numeric)
language sql stable security definer set search_path = public as $$
  select t.id, t.codigo, t.nombres, t.especialidad,
         coalesce(a.hp, 0), coalesce(e.he, 0),
         case when coalesce(a.hp, 0) > 0 then round(coalesce(e.he, 0) / a.hp * 100, 1) end,
         coalesce(a.dp, 0), coalesce(a.fa, 0), coalesce(a.at, 0), coalesce(i.mins, 0)
    from tecnicos t
    left join lateral (select sum(horas_presentes) hp, count(*) filter (where estado in ('presente','atraso','permiso')) dp,
                              count(*) filter (where estado = 'falta') fa, count(*) filter (where estado = 'atraso') at
                         from asistencia where tecnico_id = t.id and fecha between p_desde and p_hasta) a on true
    left join lateral (select sum(tt.horas) he from ot_trabajo_tecnicos tt join ot_trabajos tr on tr.id = tt.trabajo_id
                        where tt.tecnico_id = t.id and not tt.anulado and not tr.anulado and tr.estado = 'terminado'
                          and (tr.terminado_en at time zone 'America/Guayaquil')::date between p_desde and p_hasta) e on true
    left join lateral (select sum(im.minutos) mins from ot_imprevistos im
                        where im.tecnico_id = t.id and not im.anulado and im.estado = 'aprobado'
                          and (im.creado_en at time zone 'America/Guayaquil')::date between p_desde and p_hasta) i on true
   where t.activo and (tiene_permiso('gestion_personal') or t.id = tecnico_actual())
   order by t.codigo
$$;

-- Calendario: por día, quién está ausente (ausencias aprobadas o solicitadas y asistencia) y alerta por taller.
create or replace function calendario_personal(p_desde date, p_hasta date) returns jsonb
language sql stable security definer set search_path = public as $$
  with dias as (select d::date as fecha from generate_series(p_desde, p_hasta, interval '1 day') d),
  aus as (
    select d.fecha, t.id as tecnico_id, t.codigo, t.nombres, t.especialidad, a.tipo, a.estado
      from dias d join ausencias a on not a.anulado and a.estado <> 'rechazado' and d.fecha between a.desde and a.hasta
      join tecnicos t on t.id = a.tecnico_id
     where tiene_permiso('gestion_personal') or a.tecnico_id = tecnico_actual()
    union
    select s.fecha, t.id, t.codigo, t.nombres, t.especialidad, s.estado, 'asistencia'
      from asistencia s join tecnicos t on t.id = s.tecnico_id
     where s.fecha between p_desde and p_hasta and s.estado in ('falta','permiso','dia_libre','vacaciones','licencia_medica')
       and (tiene_permiso('gestion_personal') or s.tecnico_id = tecnico_actual())
  )
  select jsonb_build_object(
    'max_ausentes', parametro_num('max_ausentes_por_taller', 2),
    'feriados', coalesce((select jsonb_agg(jsonb_build_object('fecha', fecha, 'nombre', nombre)) from feriados where activo and fecha between p_desde and p_hasta), '[]'::jsonb),
    'ausencias', coalesce((select jsonb_agg(to_jsonb(x)) from (select distinct on (fecha, tecnico_id) * from aus order by fecha, tecnico_id, (estado = 'asistencia') desc) x), '[]'::jsonb))
$$;

grant execute on function horas_turno(time, time, int), registrar_ausencia(jsonb), resolver_ausencia(uuid, boolean, text), anular_ausencia(uuid, text),
      guardar_asistencia(date, jsonb), utilizacion_personal(date, date), calendario_personal(date, date) to authenticated;
revoke execute on function registrar_ausencia(jsonb), resolver_ausencia(uuid, boolean, text), anular_ausencia(uuid, text),
       guardar_asistencia(date, jsonb), utilizacion_personal(date, date), calendario_personal(date, date) from public, anon;
grant select on v_saldos_personal to authenticated;

-- ------------------------------------------------- Diccionario de datos
comment on table turnos is 'Turnos de trabajo: hora de inicio y fin (si termina antes de empezar, cruza la medianoche), descanso y días de la semana (1 = lunes … 7 = domingo).';
comment on column tecnicos.turno_id is 'Turno base de lunes a viernes (diurno o nocturno). Sábado y domingo se marca en la asistencia del día.';
comment on column tecnicos.saldo_vacaciones_inicial is 'Días de vacaciones pendientes a la fecha de arranque (saldo_vacaciones_fecha). Desde ahí el sistema suma 15 días por año y resta lo tomado.';
comment on column tecnicos.saldo_libres_inicial is 'Días libres a favor (feriados trabajados) a la fecha de arranque.';
comment on table feriados is 'Feriados: el taller trabaja y se devuelve con un día libre entre semana (suma al saldo de días libres de quien trabajó).';
comment on table asistencia is 'Asistencia diaria por técnico. horas_presentes = horas del turno o de entrada/salida, menos el descuento por atraso o permiso.';
comment on table novedades_personal is 'Novedades de la jornada (tipo de Maestros → Listas: permiso, capacitación, calamidad, llamado de atención, reconocimiento…).';
comment on table ausencias is 'Vacaciones, días libres, permisos y licencias médicas: solicitados por el técnico (pendientes) o registrados por el supervisor (aprobados). Días calendario.';

notify pgrst, 'reload schema';
