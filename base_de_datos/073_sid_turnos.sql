-- =====================================================================
-- 073 · Solicitudes de flota (SID): las inspecciones visuales reprobadas y los pedidos del coordinador
-- de flota llegan como turnos. El taller los programa (SID avisa al chofer) o los rechaza; cuando el
-- carro llega se abre la OT con las fallas del chofer ya escritas en “Solicitud del chofer”, y cada
-- cambio de estado de la OT (y el cierre) se avisa solo a SID.
-- La conexión con SID la hace Cloudflare (/api/sid): trae los turnos y manda la cola de avisos
-- (sid_eventos). Nada se borra. Se puede correr más de una vez. (Después de 072.)
-- =====================================================================

-- 1) Configuración (una sola fila). “desde”: solo entran los turnos creados desde esa fecha.
create table if not exists sid_config (
  id                 integer primary key default 1 check (id = 1),
  activo             boolean not null default false,
  desde              timestamptz,
  ultimo_server_time text,
  ultimo_intento     timestamptz,
  ultimo_ok          timestamptz,
  ultimo_error       text,
  ultimo_error_en    timestamptz,
  actualizado_en     timestamptz,
  actualizado_por    uuid references usuarios(id)
);
insert into sid_config (id) values (1) on conflict (id) do nothing;

-- 2) Turnos recibidos de SID
create table if not exists sid_turnos (
  id                 uuid primary key default gen_random_uuid(),
  sid_id             integer not null unique,
  origen             text not null,                 -- INSPECCION_REPROBADA, COORDINADOR, CHOFER, TALLER_DIRECTO
  origen_texto       text,
  prioridad          text,                          -- ALTA, MEDIA, BAJA
  motivo             text,
  fecha_solicitud    timestamptz,
  movil_codigo       text,
  movil_placa        text,
  vehiculo_id        uuid references vehiculos(id),
  chofer_nombre      text,
  chofer_telefono    text,
  conductor_id       uuid references conductores(id),
  solicitante        text,
  puntaje            integer,
  km_inspeccion      numeric,
  fallas             text[] not null default '{}',  -- fallas del vehículo (van a la OT)
  fallas_conductor   text[] not null default '{}',
  accesorios         text,                          -- accesorios faltantes (alerta de la inspección)
  fotos              jsonb not null default '[]',   -- [{campo, url}]
  estado_sid         text,
  fase_sid           text,
  estado             text not null default 'nuevo'
                     check (estado in ('nuevo','programado','rechazado','en_ot','cerrado','cancelado')),
  hora_programada    timestamptz,
  programado_por     uuid references usuarios(id),
  programado_en      timestamptz,
  observacion        text,
  rechazo_motivo     text,
  orden_trabajo_id   uuid references ordenes_trabajo(id),
  datos              jsonb,                         -- respuesta completa de SID (la última)
  recibido_en        timestamptz not null default now(),
  actualizado_sid_en timestamptz,
  actualizado_en     timestamptz,
  actualizado_por    uuid references usuarios(id),
  check (estado <> 'rechazado' or coalesce(length(trim(rechazo_motivo)), 0) > 0)
);
create index if not exists sid_turnos_estado on sid_turnos (estado, fecha_solicitud);
create index if not exists sid_turnos_ot on sid_turnos (orden_trabajo_id);
create index if not exists sid_turnos_vehiculo on sid_turnos (vehiculo_id);

-- 3) Cola de avisos a SID (se mandan en orden por turno; los errores se reintentan)
create table if not exists sid_eventos (
  id            bigint generated always as identity primary key,
  turno_id      uuid not null references sid_turnos(id),
  sid_id        integer not null,
  accion        text not null check (accion in ('vincular','aprobar','rechazar','iniciar','fase','finalizar')),
  cuerpo        jsonb not null default '{}',
  estado        text not null default 'pendiente' check (estado in ('pendiente','enviando','enviado','error','fallido','descartado')),
  intentos      integer not null default 0,
  tomado_en     timestamptz,
  enviado_en    timestamptz,
  http          integer,
  respuesta     text,
  creado_en     timestamptz not null default now(),
  creado_por    uuid references usuarios(id)
);
create index if not exists sid_eventos_pend on sid_eventos (estado, turno_id, id);

alter table sid_config enable row level security;
alter table sid_turnos enable row level security;
alter table sid_eventos enable row level security;
drop policy if exists leer on sid_config;
drop policy if exists leer on sid_turnos;
drop policy if exists leer on sid_eventos;
create policy leer on sid_config for select to authenticated using (rol_actual() is not null and rol_actual() <> 'proveedor');
create policy leer on sid_turnos for select to authenticated using (rol_actual() is not null and rol_actual() <> 'proveedor');
create policy leer on sid_eventos for select to authenticated using (tiene_permiso('operar_ot') or rol_actual() in ('maestro','gerente'));
revoke insert, update, delete on sid_config, sid_turnos, sid_eventos from anon, authenticated;
grant select on sid_config, sid_turnos, sid_eventos to authenticated;

-- ===================================================================== ayudas
-- SID manda fechas sin zona: son hora de Ecuador
create or replace function _sid_fecha(p text) returns timestamptz
language sql immutable as $$
  select case when nullif(trim(p), '') is null then null
              when p ~ '(Z|[+-]\d\d:?\d\d)$' then p::timestamptz
              else (p::timestamp) at time zone 'America/Guayaquil' end
$$;
create or replace function _sid_texto_fecha(p timestamptz) returns text
language sql immutable as $$ select to_char(p at time zone 'America/Guayaquil', 'YYYY-MM-DD"T"HH24:MI:SS') $$;

-- Estado de la OT → fase de SID
create or replace function _sid_fase(p_estado text) returns jsonb
language sql immutable as $$
  select case p_estado
    when 'recepcion'           then '{"fase_mantenimiento":"EN_RECEPCION"}'
    when 'diagnostico'         then '{"fase_mantenimiento":"EN_DIAGNOSTICO"}'
    when 'cotizando'           then '{"fase_mantenimiento":"OTRA","fase_personalizada":"Cotizando"}'
    when 'esperando_repuestos' then '{"fase_mantenimiento":"ESPERANDO_REPUESTOS"}'
    when 'en_reparacion'       then '{"fase_mantenimiento":"EN_REPARACION"}'
    when 'control_calidad'     then '{"fase_mantenimiento":"CONTROL_CALIDAD"}'
    when 'listo_entrega'       then '{"fase_mantenimiento":"LISTO_ENTREGA"}'
    else '{"fase_mantenimiento":"OTRA"}' end::jsonb
$$;

-- Taller sugerido para una falla (se puede cambiar al abrir la OT)
create or replace function _sid_taller(p text) returns text
language sql immutable as $$
  select case when lower(coalesce(p, '')) ~ '(soldad|carrocer|compuerta|baranda|plataforma|piso del|furg|chapa)' then 'soldadura' else 'mecanica' end
$$;

create or replace function _sid_encolar(p_turno uuid, p_accion text, p_cuerpo jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare v_sid integer;
begin
  select sid_id into v_sid from sid_turnos where id = p_turno;
  insert into sid_eventos (turno_id, sid_id, accion, cuerpo, creado_por)
  values (p_turno, v_sid, p_accion, coalesce(p_cuerpo, '{}'), usuario_actual());
end $$;

create or replace function _sid_responsable() returns text
language sql stable security definer set search_path = public as $$
  select coalesce(nullif(_nombre_usuario(), ''), 'Taller Distrilógico')
$$;

-- ===================================================================== lo que usa Cloudflare (clave de servicio)
-- ¿Toca traer turnos? (como mucho cada 40 s, aunque varias pantallas lo pidan a la vez)
create or replace function sid_debe_sincronizar(p_forzar boolean default false) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c sid_config; v_toca boolean;
begin
  select * into c from sid_config where id = 1 for update;
  v_toca := c.activo and (p_forzar or c.ultimo_intento is null or c.ultimo_intento < now() - interval '40 seconds');
  if v_toca then update sid_config set ultimo_intento = now() where id = 1; end if;
  return jsonb_build_object('activo', c.activo, 'toca', v_toca, 'desde', _sid_texto_fecha(c.desde),
    'updated_since', coalesce(c.ultimo_server_time, _sid_texto_fecha(c.desde)));
end $$;

-- Recibe la respuesta de GET /turnos/ (p.turnos, p.server_time)
create or replace function sid_recibir_turnos(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c sid_config; t jsonb; v sid_turnos; v_fecha timestamptz; v_veh uuid; v_cond uuid; v_iv jsonb;
        n_nuevos int := 0; n_act int := 0; n_cancel int := 0; v_fallas text[]; v_estado text;
begin
  select * into c from sid_config where id = 1;
  if not c.activo then return jsonb_build_object('activo', false); end if;
  for t in select * from jsonb_array_elements(coalesce(p->'turnos', '[]')) loop
    v_iv := case when jsonb_typeof(t->'inspeccion_visual') = 'object' then t->'inspeccion_visual' end;
    v_fecha := _sid_fecha(t->>'fecha_solicitud');
    select * into v from sid_turnos where sid_id = (t->>'id')::int;
    if v.id is null then
      -- Solo entran los creados desde la fecha de conexión y que siguen vivos en SID
      if v_fecha is null or v_fecha < c.desde or coalesce(t->>'estado', '') not in ('PENDIENTE', 'APROBADO') then continue; end if;
      select id into v_veh from vehiculos where upper(codigo) = upper(t->'movil'->>'codigo') limit 1;
      if v_veh is null then select id into v_veh from vehiculos where upper(placa) = upper(t->'movil'->>'placa') limit 1; end if;
      if coalesce(t->'chofer'->>'id', '') ~ '^\d+$' then
        select id into v_cond from conductores where externo_id = (t->'chofer'->>'id')::int limit 1;
      end if;
      if v_cond is null and nullif(t->'chofer'->>'cedula', '') is not null then
        select id into v_cond from conductores where cedula = t->'chofer'->>'cedula' limit 1;
      end if;
      v_fallas := coalesce((select array_agg(trim(x)) from jsonb_array_elements_text(coalesce(v_iv->'fallas_vehiculo', '[]')) x where trim(x) <> ''), '{}');
      if cardinality(v_fallas) = 0 and nullif(trim(t->>'motivo_mantenimiento'), '') is not null then
        v_fallas := array[trim(t->>'motivo_mantenimiento')];
      end if;
      insert into sid_turnos (sid_id, origen, origen_texto, prioridad, motivo, fecha_solicitud, movil_codigo, movil_placa, vehiculo_id,
             chofer_nombre, chofer_telefono, conductor_id, solicitante, puntaje, km_inspeccion, fallas, fallas_conductor, accesorios, fotos,
             estado_sid, fase_sid, estado, hora_programada, datos, actualizado_sid_en)
      values ((t->>'id')::int, coalesce(t->>'origen_solicitud', 'OTRO'), t->>'origen_solicitud_display', t->>'prioridad',
             nullif(trim(t->>'motivo_mantenimiento'), ''), v_fecha, t->'movil'->>'codigo', t->'movil'->>'placa', v_veh,
             nullif(t->'chofer'->>'nombre', ''), nullif(coalesce(nullif(t->'chofer'->>'telefono_wa', ''), t->'chofer'->>'celular'), ''), v_cond,
             nullif(t->'solicitante'->>'nombre', ''), (v_iv->>'puntaje')::int, (v_iv->>'kilometraje')::numeric, v_fallas,
             coalesce((select array_agg(x) from jsonb_array_elements_text(coalesce(v_iv->'fallas_conductor', '[]')) x), '{}'),
             (select string_agg(a->>'accesorios_faltantes', ' · ') from jsonb_array_elements(case when jsonb_typeof(t->'alertas_accesorios') = 'array' then t->'alertas_accesorios' else '[]' end) a
               where nullif(a->>'accesorios_faltantes', '') is not null),
             coalesce(v_iv->'fotos', '[]'), t->>'estado', t->>'fase_mantenimiento',
             case when t->>'estado' = 'APROBADO' then 'programado' else 'nuevo' end, _sid_fecha(t->>'hora_llegada_programada'),
             t, _sid_fecha(t->>'actualizado'))
      returning * into v;
      perform _sid_encolar(v.id, 'vincular', jsonb_build_object('external_id', v.id::text));
      perform _notificar_permiso('operar_ot', 'sid', 'Solicitud de flota: ' || coalesce(v.movil_codigo, 's/c'),
        coalesce(v.origen_texto, v.origen) || ' · ' || cardinality(v.fallas) || ' falla(s)', '/flota/solicitudes', 'sid:' || coalesce(v.movil_codigo, v.id::text));
      n_nuevos := n_nuevos + 1;
    else
      v_estado := v.estado;
      -- Cancelado o rechazado en SID antes de entrar al taller: se cierra aquí también
      if t->>'estado' in ('CANCELADO', 'RECHAZADO') and v.estado in ('nuevo', 'programado') then
        v_estado := 'cancelado'; n_cancel := n_cancel + 1;
      end if;
      update sid_turnos set estado_sid = t->>'estado', fase_sid = t->>'fase_mantenimiento', datos = t, estado = v_estado,
             observacion = case when v_estado = 'cancelado' and v.estado <> 'cancelado' then 'Cancelado o rechazado en SID' else observacion end,
             actualizado_sid_en = _sid_fecha(t->>'actualizado')
       where id = v.id and (datos is distinct from t or estado <> v_estado);
      if found then n_act := n_act + 1; end if;
    end if;
  end loop;
  update sid_config set ultimo_ok = now(), ultimo_error = null,
         ultimo_server_time = coalesce(nullif(p->>'server_time', ''), ultimo_server_time) where id = 1;
  return jsonb_build_object('nuevos', n_nuevos, 'actualizados', n_act, 'cancelados', n_cancel);
end $$;

create or replace function sid_registrar_error(p_error text) returns void
language sql security definer set search_path = public as $$
  update sid_config set ultimo_error = left(p_error, 500), ultimo_error_en = now() where id = 1
$$;

-- Avisos por mandar: solo el más antiguo de cada turno (para que lleguen en orden)
create or replace function sid_tomar_eventos(p_max integer default 20) returns setof sid_eventos
language plpgsql security definer set search_path = public as $$
begin
  return query
  with primero as (
    select distinct on (turno_id) id from sid_eventos
     where estado in ('pendiente', 'error', 'enviando')
     order by turno_id, id
  ), listos as (
    select e.id from sid_eventos e join primero p on p.id = e.id
     where e.estado = 'pendiente'
        or (e.estado = 'error' and e.tomado_en < now() - make_interval(mins => least(60, (2 ^ least(e.intentos, 6))::int)))
        or (e.estado = 'enviando' and e.tomado_en < now() - interval '5 minutes')
     order by e.id limit p_max
     for update of e skip locked
  )
  update sid_eventos e set estado = 'enviando', tomado_en = now(), intentos = e.intentos + 1
    from listos where e.id = listos.id
  returning e.*;
end $$;

create or replace function sid_resultado_evento(p_id bigint, p_ok boolean, p_http integer, p_respuesta text) returns void
language plpgsql security definer set search_path = public as $$
declare e sid_eventos;
begin
  update sid_eventos set estado = case when p_ok then 'enviado' when intentos >= 8 then 'fallido' else 'error' end,
         enviado_en = case when p_ok then now() end, http = p_http, respuesta = left(p_respuesta, 1000)
   where id = p_id returning * into e;
  if e.estado = 'fallido' then
    perform _notificar_rol(array['maestro'], 'sid', 'SID no aceptó un aviso del taller',
      e.accion || ' del turno ' || e.sid_id || ': ' || left(coalesce(p_respuesta, ''), 200), '/flota/solicitudes', 'sid:fallido');
  end if;
end $$;

-- ===================================================================== lo que hace el taller
create or replace function sid_activar(p_activo boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if rol_actual() <> 'maestro' then raise exception 'Solo el maestro conecta o desconecta SID.'; end if;
  update sid_config set activo = p_activo,
         desde = coalesce(desde, (date_trunc('day', now() at time zone 'America/Guayaquil')) at time zone 'America/Guayaquil'),
         actualizado_en = now(), actualizado_por = usuario_actual()
   where id = 1;
end $$;

-- Programar (aprobar) uno o varios turnos con fecha y hora de llegada: SID avisa al chofer
create or replace function sid_programar(p_ids uuid[], p_hora timestamptz, p_observacion text default null) returns integer
language plpgsql security definer set search_path = public as $$
declare v sid_turnos; n int := 0;
begin
  if not tiene_permiso('operar_ot') then raise exception 'Solo el asesor de servicios o el maestro programan las solicitudes de flota.'; end if;
  if p_hora is null then raise exception 'Elija la fecha y hora de llegada al taller.'; end if;
  if p_hora < now() - interval '1 day' then raise exception 'La fecha de llegada ya pasó.'; end if;
  for v in select * from sid_turnos where id = any(p_ids) for update loop
    if v.estado not in ('nuevo', 'programado') then raise exception 'La solicitud de % ya está %.', v.movil_codigo, v.estado; end if;
    update sid_turnos set estado = 'programado', hora_programada = p_hora, programado_por = usuario_actual(), programado_en = now(),
           observacion = nullif(trim(p_observacion), ''), actualizado_en = now(), actualizado_por = usuario_actual()
     where id = v.id;
    perform _sid_encolar(v.id, 'aprobar', jsonb_strip_nulls(jsonb_build_object(
      'hora_llegada_programada', _sid_texto_fecha(p_hora), 'observaciones', nullif(trim(p_observacion), ''),
      'responsable_nombre', _sid_responsable())));
    n := n + 1;
  end loop;
  return n;
end $$;

create or replace function sid_rechazar(p_ids uuid[], p_motivo text) returns integer
language plpgsql security definer set search_path = public as $$
declare v sid_turnos; n int := 0;
begin
  if not tiene_permiso('operar_ot') then raise exception 'Solo el asesor de servicios o el maestro rechazan las solicitudes de flota.'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo del rechazo (SID se lo muestra al coordinador).'; end if;
  for v in select * from sid_turnos where id = any(p_ids) for update loop
    if v.estado not in ('nuevo', 'programado') then raise exception 'La solicitud de % ya está %.', v.movil_codigo, v.estado; end if;
    update sid_turnos set estado = 'rechazado', rechazo_motivo = trim(p_motivo), actualizado_en = now(), actualizado_por = usuario_actual() where id = v.id;
    perform _sid_encolar(v.id, 'rechazar', jsonb_build_object('motivo', trim(p_motivo), 'responsable_nombre', _sid_responsable()));
    n := n + 1;
  end loop;
  return n;
end $$;

-- Liga turnos a una OT y avisa a SID: aprobar (si no estaba programado), vincular con el número de OT e iniciar
create or replace function _sid_ligar_ot(p_ot uuid, p_ids uuid[]) returns integer
language plpgsql security definer set search_path = public as $$
declare v sid_turnos; o ordenes_trabajo; n int := 0;
begin
  select * into o from ordenes_trabajo where id = p_ot;
  for v in select * from sid_turnos where id = any(coalesce(p_ids, '{}')) for update loop
    if v.estado not in ('nuevo', 'programado') then raise exception 'La solicitud de % ya está %.', v.movil_codigo, v.estado; end if;
    if v.vehiculo_id is not null and o.vehiculo_id is distinct from v.vehiculo_id then
      raise exception 'La solicitud es de % y la OT % es de otro vehículo.', v.movil_codigo, o.numero;
    end if;
    if v.estado = 'nuevo' then
      perform _sid_encolar(v.id, 'aprobar', jsonb_build_object('hora_llegada_programada', _sid_texto_fecha(now()),
        'observaciones', 'Ingresó directo al taller', 'responsable_nombre', _sid_responsable(), 'numero_orden_externa', o.numero));
    end if;
    update sid_turnos set estado = 'en_ot', orden_trabajo_id = o.id, actualizado_en = now(), actualizado_por = usuario_actual() where id = v.id;
    perform _sid_encolar(v.id, 'vincular', jsonb_build_object('external_id', v.id::text, 'numero_orden_externa', o.numero));
    perform _sid_encolar(v.id, 'iniciar', _sid_fase(o.estado) || jsonb_build_object(
      'observaciones', 'Unidad ingresada al taller con la ' || o.numero, 'mecanico_nombre', 'Taller Distrilógico'));
    n := n + 1;
  end loop;
  return n;
end $$;

-- Agregar las fallas de uno o varios turnos a la OT abierta del vehículo (en vez de abrir otra)
create or replace function sid_agregar_a_ot(p_ids uuid[], p_ot uuid) returns integer
language plpgsql security definer set search_path = public as $$
declare v sid_turnos; f text; n int; k int := 0;
begin
  if not tiene_permiso('operar_ot') then raise exception 'Solo el asesor de servicios o el maestro operan las OT.'; end if;
  if not ot_abierta(p_ot) then raise exception 'La OT está cerrada o anulada.'; end if;
  for v in select * from sid_turnos where id = any(p_ids) loop
    foreach f in array v.fallas loop
      if not exists (select 1 from ot_solicitudes where orden_trabajo_id = p_ot and not anulado and lower(descripcion) = lower(f)) then
        select coalesce(max(numero_linea), 0) + 1 into n from ot_solicitudes where orden_trabajo_id = p_ot;
        insert into ot_solicitudes (orden_trabajo_id, numero_linea, descripcion, taller_sugerido) values (p_ot, n, f, _sid_taller(f));
        k := k + 1;
      end if;
    end loop;
  end loop;
  perform _sid_ligar_ot(p_ot, p_ids);
  return k;
end $$;

-- Cada cambio de estado de la OT se avisa a SID; al entregar, se finaliza; si se anula, el turno vuelve a programado
create or replace function tg_sid_ot() returns trigger
language plpgsql security definer set search_path = public as $$
declare v sid_turnos; v_desc text;
begin
  if not exists (select 1 from sid_turnos where orden_trabajo_id = new.id and estado = 'en_ot') then return new; end if;
  for v in select * from sid_turnos where orden_trabajo_id = new.id and estado = 'en_ot' loop
    if new.anulado and not old.anulado then
      update sid_turnos set estado = 'programado', orden_trabajo_id = null, hora_programada = coalesce(hora_programada, now()),
             observacion = 'La ' || new.numero || ' se anuló: ' || coalesce(new.anulado_motivo, ''), actualizado_en = now()
       where id = v.id;
      perform _sid_encolar(v.id, 'fase', jsonb_build_object('fase_mantenimiento', 'OTRA', 'fase_personalizada', 'OT anulada, por reprogramar',
        'observaciones', 'La ' || new.numero || ' se anuló: ' || coalesce(new.anulado_motivo, ''), 'responsable_nombre', _sid_responsable()));
    elsif new.estado = 'entregado' and old.estado <> 'entregado' then
      select string_agg(s.descripcion || ': ' || s.estado, '; ' order by s.numero_linea) into v_desc
        from ot_solicitudes s where s.orden_trabajo_id = new.id and not s.anulado;
      update sid_turnos set estado = 'cerrado', actualizado_en = now() where id = v.id;
      perform _sid_encolar(v.id, 'finalizar', jsonb_build_object(
        'tipo_mantenimiento', case new.motivo_ingreso when 'preventivo' then 'PREVENTIVO' else 'CORRECTIVO' end,
        'descripcion', left(coalesce(new.numero || ' · ' || v_desc, new.numero), 1500),
        'observaciones', 'Unidad entregada por el taller (' || new.numero || ')', 'responsable_nombre', _sid_responsable()));
    elsif new.estado is distinct from old.estado then
      perform _sid_encolar(v.id, 'fase', _sid_fase(new.estado) || jsonb_build_object(
        'observaciones', new.numero || ': ' || new.estado, 'responsable_nombre', _sid_responsable()));
    end if;
  end loop;
  return new;
end $$;
drop trigger if exists t8_sid_ot on ordenes_trabajo;
create trigger t8_sid_ot after update of estado, anulado on ordenes_trabajo for each row execute function tg_sid_ot();

-- Abrir la OT (igual que 040) + p.sid_turnos: liga las solicitudes de flota a la OT nueva
create or replace function abrir_ot(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_ot ordenes_trabajo; v_veh vehiculos; v_abierta text; v_tipo text := coalesce(p->>'motivo_ingreso','correctivo');
        v_item jsonb; v_dano jsonb; v_sol jsonb; n int := 0;
begin
  if not tiene_permiso('operar_ot') then raise exception 'Su usuario no puede abrir órdenes de trabajo.'; end if;
  select * into v_ot from ordenes_trabajo where id_local = (p->>'id_local')::uuid;
  if found then return jsonb_build_object('ot_id', v_ot.id, 'ot_numero', v_ot.numero); end if;
  if nullif(p->>'vehiculo_id','') is not null then
    select * into v_veh from vehiculos where id = (p->>'vehiculo_id')::uuid;
    if not found then raise exception 'Vehículo no encontrado.'; end if;
    if p->>'lectura' is null then raise exception 'Falta el kilometraje (u horómetro) de ingreso.'; end if;
    if (p->>'lectura')::numeric < v_veh.lectura_actual then
      raise exception 'La lectura (%) es menor a la última registrada para % (%).', p->>'lectura', v_veh.codigo, v_veh.lectura_actual;
    end if;
    select numero into v_abierta from ordenes_trabajo where vehiculo_id = v_veh.id and estado <> 'entregado' and not anulado limit 1;
    if v_abierta is not null then
      raise exception 'El vehículo % ya tiene la orden % abierta. Ciérrela o anúlela antes de abrir otra.', v_veh.codigo, v_abierta;
    end if;
  elsif v_tipo <> 'fabricacion' then
    raise exception 'Elija el vehículo. Solo una OT de fabricación para stock puede ir sin vehículo.';
  end if;
  if v_tipo = 'fabricacion' and coalesce(trim(p->>'fabricacion_descripcion'), '') = '' and v_veh.id is null then
    raise exception 'Describa qué se fabrica (ej. 5 portallantas).';
  end if;

  insert into ordenes_trabajo (numero, id_local, formato, vehiculo_id, conductor_id, lectura, motivo_ingreso, falla_reportada,
         prioridad, inmovilizado, estado, jefe_taller_id, fecha_apertura, combustible, fabricacion_descripcion, fabricacion_cantidad,
         centro_costo_id, cliente_id, observaciones_recepcion)
  values (siguiente_numero('OT'), (p->>'id_local')::uuid, 'segmentos', v_veh.id, nullif(p->>'conductor_id','')::uuid,
          (p->>'lectura')::numeric, v_tipo, p->>'falla_reportada', coalesce(p->>'prioridad','media'),
          coalesce((p->>'inmovilizado')::boolean, false), 'recepcion',
          case when rol_actual() = 'supervisor' then usuario_actual() end,
          coalesce((p->>'fecha_hora')::timestamptz, now()), nullif(p->>'combustible',''),
          nullif(p->>'fabricacion_descripcion',''), nullif(p->>'fabricacion_cantidad','')::int,
          v_veh.centro_costo_id, case when v_veh.propiedad = 'rentado' then v_veh.cliente_id end, nullif(p->>'observaciones','') )
  returning * into v_ot;

  for v_item in select * from jsonb_array_elements(coalesce(p->'checklist','[]'::jsonb)) loop
    if v_item->>'resultado' is not null then
      insert into ot_checklist (orden_trabajo_id, item_checklist_id, resultado, observacion)
      values (v_ot.id, (v_item->>'item_checklist_id')::uuid, v_item->>'resultado', v_item->>'observacion');
    end if;
  end loop;
  for v_dano in select * from jsonb_array_elements(coalesce(p->'danos','[]'::jsonb)) loop
    insert into danos_vehiculo (vehiculo_id, orden_trabajo_id, numero_marca, vista, posicion_x, posicion_y, tipo_dano, descripcion)
    values (v_veh.id, v_ot.id, (v_dano->>'numero_marca')::int, v_dano->>'vista', (v_dano->>'posicion_x')::numeric,
            (v_dano->>'posicion_y')::numeric, v_dano->>'tipo_dano', v_dano->>'descripcion');
  end loop;
  for v_sol in select * from jsonb_array_elements(coalesce(p->'solicitudes','[]'::jsonb)) loop
    if coalesce(trim(v_sol->>'descripcion'),'') <> '' then
      n := n + 1;
      insert into ot_solicitudes (orden_trabajo_id, numero_linea, descripcion, taller_sugerido)
      values (v_ot.id, n, trim(v_sol->>'descripcion'), coalesce(v_sol->>'taller_sugerido','mecanica'));
    end if;
  end loop;
  for v_sol in select * from jsonb_array_elements(coalesce(p->'hallazgos','[]'::jsonb)) loop
    if coalesce(trim(v_sol->>'descripcion'),'') <> '' then
      insert into ot_hallazgos (orden_trabajo_id, descripcion, taller)
      values (v_ot.id, trim(v_sol->>'descripcion'), coalesce(v_sol->>'taller','mecanica'));
    end if;
  end loop;
  insert into historial_estados_ot (orden_trabajo_id, estado_anterior, estado_nuevo, fecha_hora, usuario_id, comentario)
  values (v_ot.id, null, 'recepcion', v_ot.fecha_apertura, usuario_actual(), 'Ingreso al taller');
  if v_veh.id is not null then
    update vehiculos set lectura_actual = v_ot.lectura, lectura_actual_fecha = v_ot.fecha_apertura,
           conductor_asignado_id = coalesce(conductor_asignado_id, v_ot.conductor_id)
     where id = v_veh.id and lectura_actual <= v_ot.lectura;
  end if;
  -- 073: solicitudes de flota (SID) que llegan con esta OT
  if jsonb_typeof(p->'sid_turnos') = 'array' and jsonb_array_length(p->'sid_turnos') > 0 then
    perform _sid_ligar_ot(v_ot.id, (select array_agg(x::uuid) from jsonb_array_elements_text(p->'sid_turnos') x));
  end if;
  return jsonb_build_object('ot_id', v_ot.id, 'ot_numero', v_ot.numero);
end $$;

-- Para la pantalla: estado de la conexión y avisos pendientes
create or replace function sid_estado() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'activo', c.activo, 'desde', c.desde, 'ultimo_ok', c.ultimo_ok, 'ultimo_intento', c.ultimo_intento,
    'ultimo_error', c.ultimo_error, 'ultimo_error_en', c.ultimo_error_en,
    'avisos_pendientes', (select count(*) from sid_eventos where estado in ('pendiente','enviando','error')),
    'avisos_fallidos', (select count(*) from sid_eventos where estado = 'fallido'))
  from sid_config c where c.id = 1
$$;

-- El maestro vuelve a mandar un aviso que SID no aceptó, o lo descarta
create or replace function sid_reintentar_evento(p_id bigint, p_descartar boolean default false) returns void
language plpgsql security definer set search_path = public as $$
begin
  if rol_actual() <> 'maestro' then raise exception 'Solo el maestro reintenta o descarta avisos a SID.'; end if;
  update sid_eventos set estado = case when p_descartar then 'descartado' else 'pendiente' end, intentos = 0
   where id = p_id and estado in ('error', 'fallido');
end $$;

create or replace view v_sid_turnos with (security_invoker = true) as
select t.id, t.sid_id, t.origen, t.origen_texto, t.prioridad, t.motivo, t.fecha_solicitud, t.movil_codigo, t.movil_placa,
       t.vehiculo_id, v.codigo as vehiculo_codigo, v.propiedad, t.chofer_nombre, t.chofer_telefono, t.conductor_id, t.solicitante,
       t.puntaje, t.km_inspeccion, t.fallas, t.fallas_conductor, t.accesorios, t.fotos, t.estado_sid, t.fase_sid, t.estado,
       t.hora_programada, t.programado_en, t.observacion, t.rechazo_motivo, t.orden_trabajo_id, o.numero as ot_numero, o.estado as ot_estado,
       (select o2.id from ordenes_trabajo o2 where o2.vehiculo_id = t.vehiculo_id and o2.estado <> 'entregado' and not o2.anulado limit 1) as ot_abierta_id,
       (select o2.numero from ordenes_trabajo o2 where o2.vehiculo_id = t.vehiculo_id and o2.estado <> 'entregado' and not o2.anulado limit 1) as ot_abierta_numero,
       (select count(*) from sid_eventos e where e.turno_id = t.id and e.estado in ('pendiente','enviando','error')) as avisos_pendientes,
       (select e.respuesta from sid_eventos e where e.turno_id = t.id and e.estado in ('error','fallido') order by e.id desc limit 1) as ultimo_error,
       t.recibido_en
from sid_turnos t
left join vehiculos v on v.id = t.vehiculo_id
left join ordenes_trabajo o on o.id = t.orden_trabajo_id;
grant select on v_sid_turnos to authenticated;

revoke all on function _sid_encolar(uuid, text, jsonb), _sid_ligar_ot(uuid, uuid[]), _sid_responsable(),
  sid_debe_sincronizar(boolean), sid_recibir_turnos(jsonb), sid_registrar_error(text), sid_tomar_eventos(integer),
  sid_resultado_evento(bigint, boolean, integer, text) from public, anon, authenticated;
grant execute on function sid_debe_sincronizar(boolean), sid_recibir_turnos(jsonb), sid_registrar_error(text),
  sid_tomar_eventos(integer), sid_resultado_evento(bigint, boolean, integer, text) to service_role;
revoke all on function sid_activar(boolean), sid_programar(uuid[], timestamptz, text), sid_rechazar(uuid[], text),
  sid_agregar_a_ot(uuid[], uuid), sid_estado(), sid_reintentar_evento(bigint, boolean) from public, anon;
grant execute on function sid_activar(boolean), sid_programar(uuid[], timestamptz, text), sid_rechazar(uuid[], text),
  sid_agregar_a_ot(uuid[], uuid), sid_estado(), sid_reintentar_evento(bigint, boolean) to authenticated;

comment on table sid_turnos is 'Solicitudes de flota (073): turnos del sistema SID (inspección visual reprobada, coordinador). nuevo → programado (SID avisa al chofer) o rechazado → en_ot (OT abierta con las fallas en Solicitud del chofer) → cerrado al entregar.';
comment on table sid_eventos is 'Cola de avisos del taller a SID (073): vincular, aprobar, rechazar, iniciar, fase, finalizar. Cloudflare (/api/sid) los manda en orden por turno; los errores se reintentan (hasta 8 veces).';
comment on table sid_config is 'Conexión con SID (073): activo, desde qué fecha entran turnos y resultado de la última consulta.';
notify pgrst, 'reload schema';
