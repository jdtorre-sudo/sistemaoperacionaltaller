set client_min_messages = warning;
-- =====================================================================
-- 016 · Fase 4 · Terceros, control de calidad, acta de entrega y cierre de la OT
--   - Segmento 7: trabajos de terceros con cotizaciones (cuadro comparativo),
--     aprobación (máx. N por semana y por monto: lo demás lo aprueba el maestro),
--     OC, salida, retorno, factura y garantía. Sin archivos adjuntos por ahora.
--   - Control de calidad por taller, aprobado por alguien distinto de los técnicos
--     de la OT. Si se rechaza, el trabajo vuelve a "en proceso" (reproceso).
--   - Acta de entrega con km de salida, combustible, chofer, checklist y firmas
--     (guardadas en la base, como imagen).
--   - Cierre de la OT con todas las condiciones; tiempo parado y tiempo por estado.
--   - Costos de la OT (solo ver_costos): repuestos, terceros y mano de obra interna,
--     separados por mecánica y soldadura.
-- Se puede ejecutar más de una vez.
-- =====================================================================

-- ------------------------------------------------- Parámetros
insert into configuracion (clave, valor, tipo_dato, descripcion) values
 ('limite_terceros_semana', '2', 'numero', 'Trabajos que se pueden enviar a talleres externos por semana (lunes a domingo). Desde el siguiente, solo los aprueba el maestro.')
on conflict (clave) do nothing;
update configuracion set descripcion = 'Cotizaciones de terceros con total hasta este valor las aprueba el supervisor; por encima, el maestro.'
 where clave = 'limite_aprobacion_jefe';
update configuracion set descripcion = '(Ya no se usa: el monto de aprobación es limite_aprobacion_jefe.)'
 where clave = 'monto_aprobacion_maestro';

create or replace function parametro_num(p_clave text, p_defecto numeric) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce((select _num(valor) from configuracion where clave = p_clave), p_defecto)
$$;

-- ------------------------------------------------- Tablas
create table if not exists ot_terceros (
  id                 uuid primary key default gen_random_uuid(),
  orden_trabajo_id   uuid not null references ordenes_trabajo(id),
  numero_linea       integer not null,
  descripcion        text not null,
  taller             text not null check (taller in ('mecanica','soldadura')),
  trabajo_id         uuid references ot_trabajos(id),
  proveedor_id       uuid references proveedores(id),
  estado             text not null default 'cotizando' check (estado in ('cotizando','aprobado','en_taller','retornado','facturado')),
  cotizacion_id      uuid,
  monto_aprobado     numeric(12,2),
  aprobado_por       uuid references usuarios(id),
  aprobado_en        timestamptz,
  aprobado_nivel     text check (aprobado_nivel in ('supervisor','maestro')),
  oc_numero          text,
  fecha_salida       date,
  fecha_retorno      date,
  factura_numero     text,
  factura_valor      numeric(12,2),
  garantia_dias      integer,
  garantia_km        integer,
  observacion        text,
  anulado            boolean not null default false,
  anulado_motivo     text,
  anulado_por        uuid references usuarios(id),
  anulado_en         timestamptz,
  creado_en          timestamptz not null default now(),
  creado_por         uuid references usuarios(id),
  actualizado_en     timestamptz,
  actualizado_por    uuid references usuarios(id),
  unique (orden_trabajo_id, numero_linea),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);

create table if not exists ot_cotizaciones (
  id                 uuid primary key default gen_random_uuid(),
  tercero_id         uuid not null references ot_terceros(id),
  proveedor_id       uuid not null references proveedores(id),
  subtotal           numeric(12,2) not null check (subtotal >= 0),
  iva_pct            numeric(5,2) not null default 15,
  total              numeric(12,2) generated always as (round(subtotal * (1 + iva_pct / 100), 2)) stored,
  plazo_dias         integer,
  garantia           text,
  observacion        text,
  anulado            boolean not null default false,
  anulado_motivo     text,
  anulado_por        uuid references usuarios(id),
  anulado_en         timestamptz,
  creado_en          timestamptz not null default now(),
  creado_por         uuid references usuarios(id),
  actualizado_en     timestamptz,
  actualizado_por    uuid references usuarios(id)
);

create table if not exists ot_control_calidad (
  id                 uuid primary key default gen_random_uuid(),
  orden_trabajo_id   uuid not null references ordenes_trabajo(id),
  taller             text not null check (taller in ('mecanica','soldadura')),
  resultado          text not null check (resultado in ('aprobado','rechazado')),
  items              jsonb not null default '[]'::jsonb,
  observacion        text,
  trabajo_reabierto  uuid references ot_trabajos(id),
  motivo_rechazo     text,
  anulado            boolean not null default false,
  anulado_motivo     text,
  anulado_por        uuid references usuarios(id),
  anulado_en         timestamptz,
  creado_en          timestamptz not null default now(),
  creado_por         uuid references usuarios(id),
  actualizado_en     timestamptz,
  actualizado_por    uuid references usuarios(id),
  check (resultado = 'aprobado' or coalesce(length(trim(motivo_rechazo)),0) > 0)
);

create table if not exists ot_actas_entrega (
  id                 uuid primary key default gen_random_uuid(),
  orden_trabajo_id   uuid not null references ordenes_trabajo(id),
  fecha_hora         timestamptz not null default now(),
  km_salida          numeric(10,1) not null,
  combustible        text not null check (combustible in ('E','1/4','1/2','3/4','F')),
  conductor_id       uuid references conductores(id),
  recibe_nombre      text not null,
  checklist          jsonb not null default '[]'::jsonb,
  observaciones      text,
  firma_recibe       text not null,
  firma_entrega      text not null,
  entregado_por      uuid references usuarios(id),
  anulado            boolean not null default false,
  anulado_motivo     text,
  anulado_por        uuid references usuarios(id),
  anulado_en         timestamptz,
  creado_en          timestamptz not null default now(),
  creado_por         uuid references usuarios(id),
  actualizado_en     timestamptz,
  actualizado_por    uuid references usuarios(id),
  check (firma_recibe like 'data:image/%' and firma_entrega like 'data:image/%')
);
create unique index if not exists ot_acta_viva on ot_actas_entrega (orden_trabajo_id) where not anulado;

do $$ begin perform aplicar_reglas_comunes(); end $$;

-- Se escriben solo por las funciones; se leen por las vistas (los costos dependen de ver_costos)
do $$
declare t text;
begin
  foreach t in array array['ot_terceros','ot_cotizaciones','ot_control_calidad','ot_actas_entrega'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists leer on %I', t);
    execute format('revoke all on %I from authenticated, anon', t);
  end loop;
end $$;
-- El control de calidad y el acta los ve cualquier usuario activo (sin costos)
create policy leer on ot_control_calidad for select to authenticated using ((select rol_actual()) is not null);
create policy leer on ot_actas_entrega for select to authenticated using ((select rol_actual()) is not null);
grant select on ot_control_calidad, ot_actas_entrega to authenticated;

-- ------------------------------------------------- Terceros
create or replace function _ot_editable(p_ot uuid) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if not tiene_permiso('operar_ot') then raise exception 'Solo el supervisor gestiona esta parte de la OT.'; end if;
  if not ot_abierta(p_ot) then raise exception 'La OT está cerrada o anulada: ya no se modifica.'; end if;
end $$;

-- Crea o corrige una línea de tercero. p: {id?, orden_trabajo_id, descripcion, taller, trabajo_id, proveedor_id, observacion}
create or replace function guardar_tercero(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_ot uuid := (p->>'orden_trabajo_id')::uuid; v_id uuid := nullif(p->>'id', '')::uuid; v_taller text; v_trab ot_trabajos;
begin
  if v_id is not null then select orden_trabajo_id into v_ot from ot_terceros where id = v_id; end if;
  perform _ot_editable(v_ot);
  if coalesce(trim(p->>'descripcion'), '') = '' then raise exception 'Describa el trabajo que se envía al taller externo.'; end if;
  v_taller := p->>'taller';
  if nullif(p->>'trabajo_id', '') is not null then
    select * into v_trab from ot_trabajos where id = (p->>'trabajo_id')::uuid and orden_trabajo_id = v_ot and not anulado;
    if v_trab.id is null then raise exception 'El trabajo no pertenece a esta OT.'; end if;
    v_taller := v_trab.taller;
  end if;
  if coalesce(v_taller, '') not in ('mecanica','soldadura') then raise exception 'Elija el taller al que se carga (mecánica o soldadura).'; end if;
  if v_id is null then
    perform pg_advisory_xact_lock(hashtext('ot_terceros' || v_ot::text));
    insert into ot_terceros (orden_trabajo_id, numero_linea, descripcion, taller, trabajo_id, proveedor_id, observacion)
    values (v_ot, coalesce((select max(numero_linea) from ot_terceros where orden_trabajo_id = v_ot), 0) + 1,
            trim(p->>'descripcion'), v_taller, v_trab.id, nullif(p->>'proveedor_id', '')::uuid, nullif(trim(p->>'observacion'), ''))
    returning id into v_id;
  else
    update ot_terceros set descripcion = trim(p->>'descripcion'), taller = v_taller, trabajo_id = v_trab.id,
           proveedor_id = coalesce(nullif(p->>'proveedor_id', '')::uuid, proveedor_id), observacion = nullif(trim(p->>'observacion'), '')
     where id = v_id and not anulado;
  end if;
  return v_id;
end $$;

-- Cotización. p: {id?, tercero_id, proveedor_id, subtotal, iva_pct, plazo_dias, garantia, observacion}
create or replace function guardar_cotizacion(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_ter ot_terceros; v_id uuid := nullif(p->>'id', '')::uuid;
begin
  select * into v_ter from ot_terceros where id = coalesce((p->>'tercero_id')::uuid, (select tercero_id from ot_cotizaciones where id = v_id));
  if v_ter.id is null or v_ter.anulado then raise exception 'La línea de tercero no existe o está anulada.'; end if;
  perform _ot_editable(v_ter.orden_trabajo_id);
  if v_ter.estado <> 'cotizando' then raise exception 'La línea ya tiene una cotización aprobada.'; end if;
  if nullif(p->>'proveedor_id', '') is null then raise exception 'Elija el proveedor de la cotización.'; end if;
  if _num(p->>'subtotal') is null or _num(p->>'subtotal') < 0 then raise exception 'Escriba el subtotal de la cotización.'; end if;
  if v_id is null then
    insert into ot_cotizaciones (tercero_id, proveedor_id, subtotal, iva_pct, plazo_dias, garantia, observacion)
    values (v_ter.id, (p->>'proveedor_id')::uuid, _num(p->>'subtotal'), coalesce(_num(p->>'iva_pct'), parametro_num('iva_pct', 15)),
            _num(p->>'plazo_dias')::int, nullif(trim(p->>'garantia'), ''), nullif(trim(p->>'observacion'), ''))
    returning id into v_id;
  else
    update ot_cotizaciones set proveedor_id = (p->>'proveedor_id')::uuid, subtotal = _num(p->>'subtotal'),
           iva_pct = coalesce(_num(p->>'iva_pct'), iva_pct), plazo_dias = _num(p->>'plazo_dias')::int,
           garantia = nullif(trim(p->>'garantia'), ''), observacion = nullif(trim(p->>'observacion'), '')
     where id = v_id and not anulado;
  end if;
  return v_id;
end $$;

create or replace function anular_cotizacion(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare v_ter ot_terceros;
begin
  select t.* into v_ter from ot_terceros t join ot_cotizaciones c on c.tercero_id = t.id where c.id = p_id;
  perform _ot_editable(v_ter.orden_trabajo_id);
  if v_ter.cotizacion_id = p_id then raise exception 'Es la cotización aprobada: anule la línea de tercero si ya no va.'; end if;
  update ot_cotizaciones set anulado = true, anulado_motivo = coalesce(nullif(trim(p_motivo), ''), 'Anulada') where id = p_id;
end $$;

-- Terceros aprobados en la semana (lunes a domingo) de una fecha
create or replace function terceros_aprobados_semana(p_fecha date default current_date) returns integer
language sql stable security definer set search_path = public as $$
  select count(*)::int from ot_terceros
   where not anulado and aprobado_en is not null
     and (aprobado_en at time zone 'America/Guayaquil')::date between date_trunc('week', p_fecha)::date and (date_trunc('week', p_fecha) + interval '6 days')::date
$$;

-- Aprueba una cotización: hasta el límite semanal y el monto, el supervisor; si no, solo el maestro.
create or replace function aprobar_cotizacion(p_cotizacion uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c ot_cotizaciones; v_ter ot_terceros; v_sem int; v_lim_sem int; v_lim_monto numeric; v_nivel text;
begin
  select * into c from ot_cotizaciones where id = p_cotizacion and not anulado;
  if c.id is null then raise exception 'La cotización no existe o está anulada.'; end if;
  select * into v_ter from ot_terceros where id = c.tercero_id;
  perform _ot_editable(v_ter.orden_trabajo_id);
  if v_ter.anulado or v_ter.estado <> 'cotizando' then raise exception 'La línea ya no está cotizando.'; end if;
  v_sem := terceros_aprobados_semana((now() at time zone 'America/Guayaquil')::date);
  v_lim_sem := parametro_num('limite_terceros_semana', 2)::int;
  v_lim_monto := parametro_num('limite_aprobacion_jefe', 300);
  v_nivel := case when es_maestro() then 'maestro' else 'supervisor' end;
  if not es_maestro() then
    if v_sem >= v_lim_sem then
      raise exception 'Esta semana ya se aprobaron % trabajos a talleres externos (límite %). Desde el siguiente, solo los aprueba el maestro.', v_sem, v_lim_sem;
    end if;
    if c.total > v_lim_monto then
      raise exception 'La cotización ($%) supera el monto que aprueba el supervisor ($%): la aprueba el maestro.', c.total, v_lim_monto;
    end if;
  end if;
  update ot_terceros set estado = 'aprobado', cotizacion_id = c.id, proveedor_id = c.proveedor_id, monto_aprobado = c.total,
         aprobado_por = usuario_actual(), aprobado_en = now(), aprobado_nivel = v_nivel
   where id = v_ter.id;
  return jsonb_build_object('semana', v_sem + 1, 'limite', v_lim_sem, 'nivel', v_nivel);
end $$;

-- Seguimiento: OC, salida, retorno, factura y garantía. El estado avanza solo.
create or replace function seguimiento_tercero(p_id uuid, p jsonb) returns text
language plpgsql security definer set search_path = public as $$
declare v_ter ot_terceros; v_estado text;
begin
  select * into v_ter from ot_terceros where id = p_id;
  if v_ter.id is null or v_ter.anulado then raise exception 'La línea no existe o está anulada.'; end if;
  perform _ot_editable(v_ter.orden_trabajo_id);
  if v_ter.estado = 'cotizando' then raise exception 'Primero apruebe una cotización.'; end if;
  if _fecha(p->>'fecha_retorno') is not null and _fecha(p->>'fecha_salida') is null then raise exception 'Falta la fecha de salida.'; end if;
  if _fecha(p->>'fecha_retorno') < _fecha(p->>'fecha_salida') then raise exception 'La fecha de retorno no puede ser antes de la salida.'; end if;
  v_estado := case when nullif(trim(p->>'factura_numero'), '') is not null and _num(p->>'factura_valor') is not null then 'facturado'
                   when _fecha(p->>'fecha_retorno') is not null then 'retornado'
                   when _fecha(p->>'fecha_salida') is not null then 'en_taller' else 'aprobado' end;
  update ot_terceros set oc_numero = nullif(trim(p->>'oc_numero'), ''), fecha_salida = _fecha(p->>'fecha_salida'),
         fecha_retorno = _fecha(p->>'fecha_retorno'), factura_numero = nullif(trim(p->>'factura_numero'), ''),
         factura_valor = _num(p->>'factura_valor'), garantia_dias = _num(p->>'garantia_dias')::int, garantia_km = _num(p->>'garantia_km')::int,
         observacion = coalesce(nullif(trim(p->>'observacion'), ''), observacion), estado = v_estado
   where id = p_id;
  return v_estado;
end $$;

create or replace function anular_tercero(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare v_ter ot_terceros;
begin
  select * into v_ter from ot_terceros where id = p_id;
  perform _ot_editable(v_ter.orden_trabajo_id);
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo de la anulación.'; end if;
  update ot_terceros set anulado = true, anulado_motivo = trim(p_motivo) where id = p_id and not anulado;
end $$;

-- ------------------------------------------------- Control de calidad
-- p: {orden_trabajo_id, taller, resultado, items:[{item, ok, obs}], observacion, trabajo_id (si rechaza), motivo}
create or replace function registrar_control_calidad(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_ot uuid := (p->>'orden_trabajo_id')::uuid; v_taller text := p->>'taller'; v_res text := p->>'resultado'; v_id uuid; v_trab ot_trabajos;
begin
  perform _ot_editable(v_ot);
  if v_taller not in ('mecanica','soldadura') then raise exception 'Taller no válido.'; end if;
  if v_res not in ('aprobado','rechazado') then raise exception 'Elija si aprueba o rechaza.'; end if;
  -- Lo aprueba alguien distinto de los técnicos de la OT
  if tecnico_actual() is not null and exists (
       select 1 from ot_trabajo_tecnicos tt join ot_trabajos t on t.id = tt.trabajo_id
        where t.orden_trabajo_id = v_ot and not t.anulado and not tt.anulado and tt.tecnico_id = tecnico_actual()) then
    raise exception 'El control de calidad lo hace un usuario distinto de los técnicos que trabajaron en la OT.';
  end if;
  if not exists (select 1 from ot_trabajos where orden_trabajo_id = v_ot and not anulado and taller = v_taller and estado <> 'no_realizado') then
    raise exception 'La OT no tiene trabajos de % para revisar.', case v_taller when 'mecanica' then 'mecánica' else 'soldadura' end;
  end if;
  if v_res = 'aprobado' then
    if exists (select 1 from ot_trabajos where orden_trabajo_id = v_ot and not anulado and taller = v_taller and estado in ('pendiente','en_proceso')) then
      raise exception 'Hay trabajos de este taller pendientes o en proceso: termínelos antes del control de calidad.';
    end if;
    if exists (select 1 from jsonb_array_elements(coalesce(p->'items', '[]'::jsonb)) x where (x->>'ok')::boolean is distinct from true) then
      raise exception 'Hay puntos del checklist sin OK: no se puede aprobar.';
    end if;
  else
    if coalesce(trim(p->>'motivo'), '') = '' then raise exception 'Escriba el motivo del rechazo.'; end if;
    if nullif(p->>'trabajo_id', '') is not null then
      select * into v_trab from ot_trabajos where id = (p->>'trabajo_id')::uuid and orden_trabajo_id = v_ot and not anulado and taller = v_taller;
      if v_trab.id is null then raise exception 'El trabajo no pertenece a este taller de la OT.'; end if;
      update ot_trabajos set estado = 'en_proceso',
             observacion = concat_ws(' · ', observacion, 'Reproceso por control de calidad: ' || trim(p->>'motivo'))
       where id = v_trab.id;
    end if;
  end if;
  -- Un nuevo control reemplaza al anterior del mismo taller
  update ot_control_calidad set anulado = true, anulado_motivo = 'Reemplazado por un nuevo control'
   where orden_trabajo_id = v_ot and taller = v_taller and not anulado;
  insert into ot_control_calidad (orden_trabajo_id, taller, resultado, items, observacion, trabajo_reabierto, motivo_rechazo)
  values (v_ot, v_taller, v_res, coalesce(p->'items', '[]'::jsonb), nullif(trim(p->>'observacion'), ''), v_trab.id, nullif(trim(p->>'motivo'), ''))
  returning id into v_id;
  return v_id;
end $$;

-- Un trabajo que vuelve a abrirse invalida el control aprobado de su taller
create or replace function tg_trabajo_invalida_qc() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.estado in ('pendiente','en_proceso') and old.estado is distinct from new.estado then
    update ot_control_calidad set anulado = true, anulado_motivo = 'Se reabrió un trabajo del taller'
     where orden_trabajo_id = new.orden_trabajo_id and taller = new.taller and resultado = 'aprobado' and not anulado;
  end if;
  return new;
end $$;
drop trigger if exists t4_invalida_qc on ot_trabajos;
create trigger t4_invalida_qc after update of estado on ot_trabajos for each row execute function tg_trabajo_invalida_qc();

-- ------------------------------------------------- Acta de entrega
-- p: {orden_trabajo_id, km_salida, combustible, conductor_id, recibe_nombre, checklist, observaciones, firma_recibe, firma_entrega}
create or replace function registrar_acta_entrega(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_ot ordenes_trabajo; v_id uuid; v_km numeric := _num(p->>'km_salida');
begin
  select * into v_ot from ordenes_trabajo where id = (p->>'orden_trabajo_id')::uuid;
  perform _ot_editable(v_ot.id);
  if v_ot.vehiculo_id is null then raise exception 'Esta OT no tiene vehículo (fabricación): no lleva acta de entrega.'; end if;
  if v_km is null then raise exception 'Escriba el km de salida.'; end if;
  if v_km < v_ot.lectura then raise exception 'El km de salida (%) no puede ser menor al de ingreso (%).', v_km, v_ot.lectura; end if;
  if coalesce(p->>'combustible', '') not in ('E','1/4','1/2','3/4','F') then raise exception 'Marque el nivel de combustible.'; end if;
  if coalesce(trim(p->>'recibe_nombre'), '') = '' then raise exception 'Escriba quién recibe el vehículo.'; end if;
  if coalesce(p->>'firma_recibe', '') not like 'data:image/%' or coalesce(p->>'firma_entrega', '') not like 'data:image/%' then
    raise exception 'Faltan las firmas de quien recibe y de quien entrega.';
  end if;
  update ot_actas_entrega set anulado = true, anulado_motivo = 'Reemplazada por una nueva acta' where orden_trabajo_id = v_ot.id and not anulado;
  insert into ot_actas_entrega (orden_trabajo_id, km_salida, combustible, conductor_id, recibe_nombre, checklist, observaciones, firma_recibe, firma_entrega, entregado_por)
  values (v_ot.id, v_km, p->>'combustible', nullif(p->>'conductor_id', '')::uuid, trim(p->>'recibe_nombre'), coalesce(p->'checklist', '[]'::jsonb),
          nullif(trim(p->>'observaciones'), ''), p->>'firma_recibe', p->>'firma_entrega', usuario_actual())
  returning id into v_id;
  -- El km de salida actualiza la lectura del vehículo
  update vehiculos set lectura_actual = v_km, lectura_actual_fecha = now() where id = v_ot.vehiculo_id and coalesce(lectura_actual, 0) < v_km;
  return v_id;
end $$;

-- ------------------------------------------------- Condiciones de cierre
create or replace function condiciones_cierre_ot(p_ot uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  with o as (select * from ordenes_trabajo where id = p_ot),
  t as (select taller, count(*) filter (where estado in ('pendiente','en_proceso')) as abiertos, count(*) filter (where estado <> 'no_realizado') as hechos
          from ot_trabajos where orden_trabajo_id = p_ot and not anulado group by taller)
  select jsonb_build_array(
    jsonb_build_object('k', 'trabajos', 'n', 'Trabajos terminados o no realizados', 'ok', coalesce((select sum(abiertos) from t), 0) = 0),
    jsonb_build_object('k', 'chofer', 'n', 'Solicitud del chofer resuelta', 'ok', not exists (select 1 from ot_solicitudes where orden_trabajo_id = p_ot and not anulado and estado = 'pendiente')),
    jsonb_build_object('k', 'algo', 'n', 'Al menos un trabajo o una inspección', 'ok', exists (select 1 from ot_trabajos where orden_trabajo_id = p_ot and not anulado) or exists (select 1 from ot_inspecciones where orden_trabajo_id = p_ot and not anulado)),
    jsonb_build_object('k', 'terceros', 'n', 'Terceros retornados, facturados o anulados', 'ok', not exists (select 1 from ot_terceros where orden_trabajo_id = p_ot and not anulado and estado in ('cotizando','aprobado','en_taller'))),
    jsonb_build_object('k', 'qc_mecanica', 'n', 'Control de calidad de mecánica aprobado', 'aplica', coalesce((select hechos from t where taller = 'mecanica'), 0) > 0,
      'ok', coalesce((select hechos from t where taller = 'mecanica'), 0) = 0 or exists (select 1 from ot_control_calidad where orden_trabajo_id = p_ot and taller = 'mecanica' and resultado = 'aprobado' and not anulado)),
    jsonb_build_object('k', 'qc_soldadura', 'n', 'Control de calidad de soldadura aprobado', 'aplica', coalesce((select hechos from t where taller = 'soldadura'), 0) > 0,
      'ok', coalesce((select hechos from t where taller = 'soldadura'), 0) = 0 or exists (select 1 from ot_control_calidad where orden_trabajo_id = p_ot and taller = 'soldadura' and resultado = 'aprobado' and not anulado)),
    jsonb_build_object('k', 'acta', 'n', 'Acta de entrega firmada', 'aplica', (select vehiculo_id is not null from o),
      'ok', (select vehiculo_id is null from o) or exists (select 1 from ot_actas_entrega where orden_trabajo_id = p_ot and not anulado))
  )
$$;

-- cambiar_estado_ot: al cerrar exige todas las condiciones de la Fase 4
create or replace function cambiar_estado_ot(p_ot uuid, p_estado text, p_comentario text default null)
returns void language plpgsql set search_path = public as $$
declare v_ot ordenes_trabajo; v_falta text;
begin
  if not tiene_permiso('operar_ot') then raise exception 'Solo el supervisor puede cambiar el estado de la OT.'; end if;
  select * into v_ot from ordenes_trabajo where id = p_ot for update;
  if not found then raise exception 'OT no encontrada.'; end if;
  if v_ot.anulado then raise exception 'La OT está anulada.'; end if;
  if v_ot.estado = 'entregado' then raise exception 'La OT ya está cerrada.'; end if;
  if p_estado = v_ot.estado then return; end if;
  if v_ot.formato = 'segmentos' then
    if p_estado in ('listo_entrega','entregado') and exists (
         select 1 from ot_trabajos where orden_trabajo_id = p_ot and not anulado and estado in ('pendiente','en_proceso')) then
      raise exception 'Hay trabajos pendientes o en proceso. Márquelos como terminados o no realizados antes de pasar a "%".',
        case when p_estado = 'entregado' then 'Entregado / cerrado' else 'Listo para entrega' end;
    end if;
    if p_estado in ('listo_entrega','entregado') and exists (
         select 1 from ot_solicitudes where orden_trabajo_id = p_ot and not anulado and estado = 'pendiente') then
      raise exception 'Hay líneas de la solicitud del chofer sin resolver (atendida, no realizada o descartada).';
    end if;
    if p_estado = 'entregado' then
      select string_agg(x->>'n', '; ') into v_falta from jsonb_array_elements(condiciones_cierre_ot(p_ot)) x where not (x->>'ok')::boolean;
      if v_falta is not null then raise exception 'Para cerrar la OT falta: %.', v_falta; end if;
    end if;
  else
    if p_estado in ('listo_entrega','entregado') and exists (
         select 1 from lineas_trabajo where orden_trabajo_id = p_ot and not anulado and estado <> 'terminada') then
      raise exception 'Hay trabajos sin terminar. Termínelos o anúlelos antes de pasar a "%".',
        case when p_estado = 'entregado' then 'Entregado / cerrado' else 'Listo para entrega' end;
    end if;
  end if;
  if p_estado = 'entregado' then
    update ordenes_trabajo set
       estado = 'entregado', fecha_cierre = now(),
       horas_parado = round((extract(epoch from (now() - fecha_apertura)) / 3600)::numeric, 1),
       total_horas_internas = case when formato = 'segmentos'
         then (select coalesce(sum(horas_estandar),0) from ot_trabajos where orden_trabajo_id = p_ot and not anulado and estado = 'terminado')
         else (select coalesce(sum(h.horas),0) from registros_horas h join lineas_trabajo l on l.id = h.linea_trabajo_id
                where l.orden_trabajo_id = p_ot and not h.anulado and not l.anulado) end
     where id = p_ot;
  else
    update ordenes_trabajo set estado = p_estado where id = p_ot;
  end if;
  insert into historial_estados_ot (orden_trabajo_id, estado_anterior, estado_nuevo, usuario_id, comentario)
  values (p_ot, v_ot.estado, p_estado, usuario_actual(), p_comentario);
end $$;

-- Horas en cada estado (del historial)
create or replace function tiempos_estado_ot(p_ot uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  with ev as (
    -- Cada cambio de estado; si la OT no tiene historial, su estado desde la apertura
    select fecha_hora as desde, estado_nuevo as estado from historial_estados_ot where orden_trabajo_id = p_ot
    union all
    select o.fecha_apertura, o.estado from ordenes_trabajo o
     where o.id = p_ot and not exists (select 1 from historial_estados_ot where orden_trabajo_id = p_ot)
  ), h as (
    select estado, desde, lead(desde) over (order by desde) as hasta from ev
  )
  select coalesce(jsonb_agg(jsonb_build_object('estado', estado, 'horas', horas) order by orden), '[]'::jsonb)
    from (select estado, min(desde) as orden,
                 round(sum(extract(epoch from (coalesce(hasta, case when estado = 'entregado' then desde else now() end) - desde)) / 3600)::numeric, 1) as horas
            from h group by estado) z
$$;

-- ------------------------------------------------- Vistas
drop view if exists v_ot_terceros;
create view v_ot_terceros as
select t.id, t.orden_trabajo_id, t.numero_linea, t.descripcion, t.taller, t.trabajo_id, tr.numero_linea as trabajo_linea, tr.intervencion_nombre as trabajo_intervencion,
       t.proveedor_id, p.nombre as proveedor, t.estado, t.cotizacion_id, t.aprobado_en, t.aprobado_nivel, ua.nombre_completo as aprobado_por,
       t.oc_numero, t.fecha_salida, t.fecha_retorno, t.factura_numero, t.garantia_dias, t.garantia_km, t.observacion,
       t.anulado, t.anulado_motivo, t.creado_en,
       case when (select tiene_permiso('ver_costos')) or (select tiene_permiso('operar_ot')) then t.monto_aprobado end as monto_aprobado,
       case when (select tiene_permiso('ver_costos')) or (select tiene_permiso('operar_ot')) then t.factura_valor end as factura_valor,
       case when (select tiene_permiso('ver_costos')) or (select tiene_permiso('operar_ot')) then
         coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'proveedor_id', c.proveedor_id, 'proveedor', pc.nombre, 'subtotal', c.subtotal, 'iva_pct', c.iva_pct,
                     'total', c.total, 'plazo_dias', c.plazo_dias, 'garantia', c.garantia, 'observacion', c.observacion) order by c.total)
                     from ot_cotizaciones c join proveedores pc on pc.id = c.proveedor_id where c.tercero_id = t.id and not c.anulado), '[]'::jsonb)
         else '[]'::jsonb end as cotizaciones
  from ot_terceros t
  left join proveedores p on p.id = t.proveedor_id
  left join ot_trabajos tr on tr.id = t.trabajo_id
  left join usuarios ua on ua.id = t.aprobado_por
 where (select rol_actual()) is not null;

-- Costos de la OT (solo ver_costos)
drop view if exists v_ot_costos;
create view v_ot_costos as
select o.id as orden_trabajo_id,
       coalesce(r.mec, 0) as repuestos_mecanica, coalesce(r.sol, 0) as repuestos_soldadura,
       coalesce(te.mec, 0) as terceros_mecanica, coalesce(te.sol, 0) as terceros_soldadura,
       coalesce(mo.mec, 0) as mano_obra_mecanica, coalesce(mo.sol, 0) as mano_obra_soldadura,
       coalesce(mo.sin_tarifa, 0) as horas_sin_tarifa,
       round(coalesce(r.mec, 0) + coalesce(te.mec, 0) + coalesce(mo.mec, 0), 2) as total_mecanica,
       round(coalesce(r.sol, 0) + coalesce(te.sol, 0) + coalesce(mo.sol, 0), 2) as total_soldadura,
       round(coalesce(r.mec, 0) + coalesce(r.sol, 0) + coalesce(te.mec, 0) + coalesce(te.sol, 0) + coalesce(mo.mec, 0) + coalesce(mo.sol, 0), 2) as total
  from ordenes_trabajo o
  left join lateral (
    select round(sum(case when x.taller = 'mecanica' then x.v else 0 end), 2) as mec, round(sum(case when x.taller = 'soldadura' then x.v else 0 end), 2) as sol
      from (select rp.taller, (rp.cantidad - coalesce((select sum(d.cantidad) from ot_repuestos_devoluciones d where d.repuesto_id = rp.id and not d.anulado), 0))
                   * case when a.tipo = 'CONTABLE' then rp.costo_unitario else 0 end as v
              from ot_repuestos rp join articulos a on a.id = rp.articulo_id where rp.orden_trabajo_id = o.id and not rp.anulado) x) r on true
  left join lateral (
    select round(sum(case when t.taller = 'mecanica' then coalesce(t.factura_valor, t.monto_aprobado, 0) else 0 end), 2) as mec,
           round(sum(case when t.taller = 'soldadura' then coalesce(t.factura_valor, t.monto_aprobado, 0) else 0 end), 2) as sol
      from ot_terceros t where t.orden_trabajo_id = o.id and not t.anulado and t.estado <> 'cotizando') te on true
  left join lateral (
    select round(sum(case when tr.taller = 'mecanica' then tt.horas * coalesce(tf.tarifa_hora, 0) else 0 end), 2) as mec,
           round(sum(case when tr.taller = 'soldadura' then tt.horas * coalesce(tf.tarifa_hora, 0) else 0 end), 2) as sol,
           round(sum(case when tf.tarifa_hora is null then tt.horas else 0 end), 2) as sin_tarifa
      from ot_trabajos tr join ot_trabajo_tecnicos tt on tt.trabajo_id = tr.id and not tt.anulado
      left join lateral (select tarifa_hora from tarifas_tecnico x where x.tecnico_id = tt.tecnico_id and not x.anulado
                          and x.vigente_desde <= coalesce(tr.terminado_en, now())::date order by x.vigente_desde desc limit 1) tf on true
     where tr.orden_trabajo_id = o.id and not tr.anulado and tr.estado <> 'no_realizado') mo on true
 where (select tiene_permiso('ver_costos'));

grant select on v_ot_terceros, v_ot_costos to authenticated;
grant execute on function guardar_tercero(jsonb), guardar_cotizacion(jsonb), anular_cotizacion(uuid, text), aprobar_cotizacion(uuid),
      seguimiento_tercero(uuid, jsonb), anular_tercero(uuid, text), registrar_control_calidad(jsonb), registrar_acta_entrega(jsonb),
      condiciones_cierre_ot(uuid), tiempos_estado_ot(uuid), terceros_aprobados_semana(date), parametro_num(text, numeric) to authenticated;
revoke execute on function guardar_tercero(jsonb), guardar_cotizacion(jsonb), anular_cotizacion(uuid, text), aprobar_cotizacion(uuid),
       seguimiento_tercero(uuid, jsonb), anular_tercero(uuid, text), registrar_control_calidad(jsonb), registrar_acta_entrega(jsonb),
       condiciones_cierre_ot(uuid), tiempos_estado_ot(uuid), terceros_aprobados_semana(date), _ot_editable(uuid) from public, anon;

-- ------------------------------------------------- Diccionario de datos
comment on table ot_terceros is 'Segmento 7: trabajos enviados a talleres externos. Estados: cotizando → aprobado → en_taller → retornado → facturado.';
comment on column ot_terceros.aprobado_nivel is 'supervisor | maestro. Pasado el límite semanal o el monto, solo aprueba el maestro.';
comment on table ot_cotizaciones is 'Cotizaciones de cada trabajo de tercero (cuadro comparativo).';
comment on table ot_control_calidad is 'Control de calidad por taller (checklist de Maestros → Listas). Lo hace un usuario distinto de los técnicos de la OT.';
comment on table ot_actas_entrega is 'Acta de entrega del vehículo: km de salida, combustible, quién recibe, checklist y firmas (imágenes guardadas en la base).';

notify pgrst, 'reload schema';
