set client_min_messages = warning;
-- =====================================================================
-- 019 · Fase 7 · Módulo de compras
--   - Rol nuevo "compras" (y permiso extra "compras" para sumarlo a otra persona).
--   - Solicitud de compra (SC) desde la OT, desde bodega o manual, con líneas
--     (artículo del kardex o descripción libre: repuestos, insumos, herramientas,
--     EPP, servicios…).
--   - Cotizaciones por proveedor con precio por línea (cuadro comparativo).
--   - Aprobación: hasta limite_aprobacion_compras ($500) decide compras; por
--     encima aprueba solo el maestro.
--   - La OC se emite en Alpwin: aquí se registra su número.
--   - Recepción total o parcial: crea sola la entrada en el kardex.
--   - Factura: número y valor, con aviso si supera lo aprobado.
--   Sin pagos ni cuentas por pagar (eso lo lleva contabilidad).
-- Se puede ejecutar más de una vez.
-- =====================================================================

-- ------------------------------------------------- Rol y permiso
alter table usuarios drop constraint if exists usuarios_rol_check;
alter table usuarios add constraint usuarios_rol_check check (rol in ('maestro','supervisor','bodega','tecnico','compras'));
alter table usuarios drop constraint if exists usuarios_permisos_extra_check;
alter table usuarios add constraint usuarios_permisos_extra_check
  check (permisos_extra <@ array['bodega','aprobar_ajustes','gestion_personal','ver_costos','editar_catalogos','compras']::text[]);
comment on column usuarios.rol is 'maestro | supervisor (asesor de servicios / jefe de patio) | bodega | tecnico | compras.';

create or replace function tiene_permiso(p_permiso text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((
    select u.rol = 'maestro'
        or p_permiso = any(u.permisos_extra)
        or (u.rol = 'supervisor' and p_permiso in ('operar_ot','gestion_personal'))
        or (u.rol = 'bodega' and p_permiso in ('bodega'))
        or (u.rol = 'compras' and p_permiso in ('compras'))
      from usuarios u where u.id = usuario_actual() and u.activo), false)
$$;
-- Jefes: aprueban compras por encima del límite.
create or replace function es_jefe() returns boolean
language sql stable security definer set search_path = public as $$ select coalesce(rol_actual() in ('maestro','supervisor'), false) $$;
-- Quién ve precios de compra: compras, jefes y quien ve costos.
create or replace function ve_precios_compra() returns boolean
language sql stable security definer set search_path = public as $$ select tiene_permiso('compras') or es_jefe() or tiene_permiso('ver_costos') $$;

insert into configuracion (clave, valor, tipo_dato, descripcion) values
 ('limite_aprobacion_compras', '500', 'numero', 'Compras con total hasta este valor las aprueba la persona de compras; por encima, solo el maestro.')
on conflict (clave) do nothing;
update configuracion set descripcion = 'Compras con total hasta este valor las aprueba la persona de compras; por encima, solo el maestro.' where clave = 'limite_aprobacion_compras';

-- ------------------------------------------------- Tablas
create table if not exists compras_solicitudes (
  id                 uuid primary key default gen_random_uuid(),
  numero             text unique,
  fecha              date not null default ((now() at time zone 'America/Guayaquil')::date),
  origen             text not null default 'manual' check (origen in ('ot','bodega','manual')),
  orden_trabajo_id   uuid references ordenes_trabajo(id),
  vehiculo_id        uuid references vehiculos(id),
  taller             text check (taller in ('mecanica','soldadura')),
  tipo               text not null default 'repuesto' check (tipo in ('repuesto','insumo','herramienta','epp','servicio','otro')),
  prioridad          text not null default 'media' check (prioridad in ('alta','media','baja')),
  justificacion      text,
  estado             text not null default 'solicitado'
                     check (estado in ('solicitado','cotizando','por_aprobar','aprobado','ordenado','recibido_parcial','recibido','facturado')),
  cotizacion_id      uuid,
  monto_aprobado     numeric(12,2),
  propuesto_por      uuid references usuarios(id),
  propuesto_en       timestamptz,
  aprobado_por       uuid references usuarios(id),
  aprobado_en        timestamptz,
  aprobado_nivel     text check (aprobado_nivel in ('compras','jefe')),
  comentario_aprobacion text,
  oc_numero          text,
  oc_fecha           date,
  fecha_entrega_estimada date,
  factura_numero     text,
  factura_fecha      date,
  factura_valor      numeric(12,2),
  anulado            boolean not null default false,
  anulado_motivo     text,
  anulado_por        uuid references usuarios(id),
  anulado_en         timestamptz,
  creado_en          timestamptz not null default now(),
  creado_por         uuid references usuarios(id),
  actualizado_en     timestamptz,
  actualizado_por    uuid references usuarios(id),
  check (origen <> 'ot' or orden_trabajo_id is not null),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
-- Por encima del límite aprueba solo el maestro.
alter table compras_solicitudes drop constraint if exists compras_solicitudes_aprobado_nivel_check;
update compras_solicitudes set aprobado_nivel = 'maestro' where aprobado_nivel = 'jefe';
alter table compras_solicitudes add constraint compras_solicitudes_aprobado_nivel_check check (aprobado_nivel in ('compras','maestro'));
create index if not exists compras_solicitudes_estado on compras_solicitudes (estado) where not anulado;
create index if not exists compras_solicitudes_ot on compras_solicitudes (orden_trabajo_id);

create table if not exists compras_lineas (
  id                 uuid primary key default gen_random_uuid(),
  solicitud_id       uuid not null references compras_solicitudes(id),
  numero_linea       int not null,
  articulo_id        uuid references articulos(id),
  descripcion        text not null,
  cantidad           numeric(14,3) not null check (cantidad > 0),
  unidad             text not null default 'UND',
  observacion        text,
  anulado            boolean not null default false,
  anulado_motivo     text,
  anulado_por        uuid references usuarios(id),
  anulado_en         timestamptz,
  creado_en          timestamptz not null default now(),
  creado_por         uuid references usuarios(id),
  actualizado_en     timestamptz,
  actualizado_por    uuid references usuarios(id),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create index if not exists compras_lineas_sol on compras_lineas (solicitud_id);

create table if not exists compras_cotizaciones (
  id                 uuid primary key default gen_random_uuid(),
  solicitud_id       uuid not null references compras_solicitudes(id),
  proveedor_id       uuid not null references proveedores(id),
  fecha              date not null default ((now() at time zone 'America/Guayaquil')::date),
  referencia         text,
  plazo_entrega_dias int check (plazo_entrega_dias is null or plazo_entrega_dias >= 0),
  validez_dias       int,
  iva_pct            numeric(5,2) not null default 15,
  subtotal           numeric(12,2) not null default 0,
  total              numeric(12,2) generated always as (round(subtotal * (1 + iva_pct / 100), 2)) stored,
  observacion        text,
  anulado            boolean not null default false,
  anulado_motivo     text,
  anulado_por        uuid references usuarios(id),
  anulado_en         timestamptz,
  creado_en          timestamptz not null default now(),
  creado_por         uuid references usuarios(id),
  actualizado_en     timestamptz,
  actualizado_por    uuid references usuarios(id),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create index if not exists compras_cotizaciones_sol on compras_cotizaciones (solicitud_id);

create table if not exists compras_cotizacion_items (
  id                 uuid primary key default gen_random_uuid(),
  cotizacion_id      uuid not null references compras_cotizaciones(id),
  linea_id           uuid not null references compras_lineas(id),
  precio_unitario    numeric(14,4) not null check (precio_unitario >= 0),
  creado_en          timestamptz not null default now(),
  creado_por         uuid references usuarios(id),
  actualizado_en     timestamptz,
  actualizado_por    uuid references usuarios(id),
  unique (cotizacion_id, linea_id)
);

create table if not exists compras_recepciones (
  id                 uuid primary key default gen_random_uuid(),
  solicitud_id       uuid not null references compras_solicitudes(id),
  fecha              date not null,
  documento          text,
  e2                 text,
  observacion        text,
  anulado            boolean not null default false,
  anulado_motivo     text,
  anulado_por        uuid references usuarios(id),
  anulado_en         timestamptz,
  creado_en          timestamptz not null default now(),
  creado_por         uuid references usuarios(id),
  actualizado_en     timestamptz,
  actualizado_por    uuid references usuarios(id),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create table if not exists compras_recepcion_items (
  id                 uuid primary key default gen_random_uuid(),
  recepcion_id       uuid not null references compras_recepciones(id),
  linea_id           uuid not null references compras_lineas(id),
  cantidad           numeric(14,3) not null check (cantidad > 0),
  movimiento_id      uuid references movimientos_inventario(id),
  creado_en          timestamptz not null default now(),
  creado_por         uuid references usuarios(id),
  actualizado_en     timestamptz,
  actualizado_por    uuid references usuarios(id)
);

do $$ begin perform aplicar_reglas_comunes(); end $$;

-- Entradas del kardex que vienen de una compra: solo se cambian desde Compras.
alter table movimientos_inventario drop constraint if exists movimientos_inventario_origen_check;
alter table movimientos_inventario add constraint movimientos_inventario_origen_check check (origen in ('kardex','manual','ot','compra'));
create or replace function tg_movimiento_compra() returns trigger
language plpgsql as $$
begin
  if importando() or _permitido('compra') then return new; end if;
  if tg_op = 'INSERT' and new.origen = 'compra' then raise exception 'Las entradas por compra se registran desde Compras (recepción).'; end if;
  if tg_op = 'UPDATE' and old.origen = 'compra' and (new.entrada, new.articulo_id, new.fecha, new.anulado, new.origen) is distinct from (old.entrada, old.articulo_id, old.fecha, old.anulado, old.origen) then
    raise exception 'Esta entrada viene de una compra: corríjala anulando la recepción en Compras.';
  end if;
  return new;
end $$;
drop trigger if exists t4_compra on movimientos_inventario;
create trigger t4_compra before insert or update on movimientos_inventario for each row execute function tg_movimiento_compra();

-- ------------------------------------------------- Permisos (RLS): se escribe solo con las funciones
do $$
declare t text;
begin
  foreach t in array array['compras_solicitudes','compras_lineas','compras_cotizaciones','compras_cotizacion_items','compras_recepciones','compras_recepcion_items'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists leer on %I', t);
    execute format('grant select on %I to authenticated', t);
    execute format('revoke insert, update, delete on %I from authenticated', t);
  end loop;
end $$;
create policy leer on compras_solicitudes for select to authenticated using ((select tiene_permiso('compras') or es_jefe() or tiene_permiso('bodega')));
create policy leer on compras_lineas for select to authenticated using ((select tiene_permiso('compras') or es_jefe() or tiene_permiso('bodega')));
create policy leer on compras_recepciones for select to authenticated using ((select tiene_permiso('compras') or es_jefe() or tiene_permiso('bodega')));
create policy leer on compras_recepcion_items for select to authenticated using ((select tiene_permiso('compras') or es_jefe() or tiene_permiso('bodega')));
create policy leer on compras_cotizaciones for select to authenticated using ((select ve_precios_compra()));
create policy leer on compras_cotizacion_items for select to authenticated using ((select ve_precios_compra()));

-- ------------------------------------------------- Funciones
create or replace function _compra(p_id uuid) returns compras_solicitudes
language plpgsql stable security definer set search_path = public as $$
declare v compras_solicitudes;
begin
  select * into v from compras_solicitudes where id = p_id;
  if v.id is null then raise exception 'Solicitud de compra no encontrada.'; end if;
  if v.anulado then raise exception 'La solicitud % está anulada.', v.numero; end if;
  return v;
end $$;

-- Crear o editar la solicitud con sus líneas.
-- p: { id?, origen, orden_trabajo_id?, vehiculo_id?, taller?, tipo, prioridad, justificacion,
--      lineas: [{ id?, articulo_id?, descripcion, cantidad, unidad?, observacion? }], esperando_repuestos?: bool }
create or replace function guardar_solicitud_compra(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v compras_solicitudes; l jsonb; n int := 0; v_ids uuid[] := '{}'; v_lid uuid; v_ot ordenes_trabajo; v_desc text;
begin
  if not (tiene_permiso('compras') or tiene_permiso('operar_ot') or tiene_permiso('bodega')) then
    raise exception 'Su usuario no puede pedir compras.';
  end if;
  if jsonb_array_length(coalesce(p->'lineas', '[]'::jsonb)) = 0 then raise exception 'Agregue al menos una línea (qué se compra y cuánto).'; end if;
  if nullif(p->>'orden_trabajo_id', '') is not null then
    select * into v_ot from ordenes_trabajo where id = (p->>'orden_trabajo_id')::uuid;
    if v_ot.id is null or v_ot.anulado or v_ot.estado = 'entregado' then raise exception 'La OT está cerrada o anulada.'; end if;
  end if;
  if nullif(p->>'id', '') is null then
    insert into compras_solicitudes (numero, origen, orden_trabajo_id, vehiculo_id, taller, tipo, prioridad, justificacion)
    values (siguiente_numero('SC'),
            case when v_ot.id is not null then 'ot' else coalesce(nullif(p->>'origen', ''), case when tiene_permiso('bodega') and not tiene_permiso('compras') then 'bodega' else 'manual' end) end,
            v_ot.id, coalesce(v_ot.vehiculo_id, nullif(p->>'vehiculo_id', '')::uuid), nullif(p->>'taller', ''),
            coalesce(nullif(p->>'tipo', ''), 'repuesto'), coalesce(nullif(p->>'prioridad', ''), case when v_ot.inmovilizado then 'alta' else 'media' end),
            nullif(trim(p->>'justificacion'), ''))
    returning * into v;
  else
    v := _compra((p->>'id')::uuid);
    if v.estado not in ('solicitado','cotizando') then raise exception 'La solicitud ya está %: no se cambian sus líneas.', replace(v.estado, '_', ' '); end if;
    update compras_solicitudes set vehiculo_id = coalesce(v_ot.vehiculo_id, nullif(p->>'vehiculo_id', '')::uuid), taller = nullif(p->>'taller', ''),
           tipo = coalesce(nullif(p->>'tipo', ''), tipo), prioridad = coalesce(nullif(p->>'prioridad', ''), prioridad), justificacion = nullif(trim(p->>'justificacion'), '')
     where id = v.id returning * into v;
  end if;
  for l in select * from jsonb_array_elements(p->'lineas') loop
    v_desc := coalesce(nullif(trim(l->>'descripcion'), ''), (select nombre from articulos where id = nullif(l->>'articulo_id', '')::uuid));
    if v_desc is null then raise exception 'Cada línea necesita el artículo o la descripción.'; end if;
    if coalesce(_num(l->>'cantidad'), 0) <= 0 then raise exception 'La cantidad de “%” debe ser mayor a 0.', v_desc; end if;
    if nullif(l->>'id', '') is not null and exists (select 1 from compras_lineas where id = (l->>'id')::uuid and solicitud_id = v.id) then
      update compras_lineas set articulo_id = nullif(l->>'articulo_id', '')::uuid, descripcion = v_desc, cantidad = _num(l->>'cantidad'),
             unidad = coalesce(nullif(trim(l->>'unidad'), ''), 'UND'), observacion = nullif(trim(l->>'observacion'), ''), anulado = false, anulado_motivo = null
       where id = (l->>'id')::uuid returning id into v_lid;
    else
      insert into compras_lineas (solicitud_id, numero_linea, articulo_id, descripcion, cantidad, unidad, observacion)
      values (v.id, coalesce((select max(numero_linea) from compras_lineas where solicitud_id = v.id), 0) + 1, nullif(l->>'articulo_id', '')::uuid, v_desc,
              _num(l->>'cantidad'), coalesce(nullif(trim(l->>'unidad'), ''), 'UND'), nullif(trim(l->>'observacion'), ''))
      returning id into v_lid;
    end if;
    v_ids := v_ids || v_lid; n := n + 1;
  end loop;
  update compras_lineas set anulado = true, anulado_motivo = 'Quitada de la solicitud' where solicitud_id = v.id and not anulado and id <> all(v_ids);
  -- Desde la OT: pasarla a "Esperando repuestos"
  if v_ot.id is not null and coalesce((p->>'esperando_repuestos')::boolean, false) and v_ot.estado not in ('esperando_repuestos','listo_entrega','control_calidad')
     and tiene_permiso('operar_ot') then
    perform cambiar_estado_ot(v_ot.id, 'esperando_repuestos', 'Compra ' || v.numero);
  end if;
  return jsonb_build_object('id', v.id, 'numero', v.numero, 'lineas', n);
end $$;

-- Cotización de un proveedor con el precio de cada línea.
-- p: { id?, solicitud_id, proveedor_id, fecha?, referencia?, plazo_entrega_dias?, validez_dias?, iva_pct?, observacion?, precios: [{linea_id, precio_unitario}] }
create or replace function guardar_cotizacion_compra(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v compras_solicitudes; v_cot uuid; x jsonb; v_sub numeric := 0;
begin
  if not tiene_permiso('compras') then raise exception 'Las cotizaciones las registra compras.'; end if;
  v := _compra((p->>'solicitud_id')::uuid);
  if v.estado not in ('solicitado','cotizando','por_aprobar') then raise exception 'La solicitud ya fue aprobada: no se agregan cotizaciones.'; end if;
  if nullif(p->>'proveedor_id', '') is null then raise exception 'Elija el proveedor.'; end if;
  if jsonb_array_length(coalesce(p->'precios', '[]'::jsonb)) = 0 then raise exception 'Ponga el precio de al menos una línea.'; end if;
  if nullif(p->>'id', '') is null then
    insert into compras_cotizaciones (solicitud_id, proveedor_id, fecha, referencia, plazo_entrega_dias, validez_dias, iva_pct, observacion)
    values (v.id, (p->>'proveedor_id')::uuid, coalesce(nullif(p->>'fecha', '')::date, (now() at time zone 'America/Guayaquil')::date), nullif(trim(p->>'referencia'), ''),
            nullif(p->>'plazo_entrega_dias', '')::int, nullif(p->>'validez_dias', '')::int, coalesce(_num(p->>'iva_pct'), parametro_num('iva_pct', 15)), nullif(trim(p->>'observacion'), ''))
    returning id into v_cot;
  else
    v_cot := (p->>'id')::uuid;
    if v.cotizacion_id = v_cot and v.estado = 'por_aprobar' then raise exception 'Esta cotización está esperando aprobación: no se cambia.'; end if;
    update compras_cotizaciones set proveedor_id = (p->>'proveedor_id')::uuid, fecha = coalesce(nullif(p->>'fecha', '')::date, fecha), referencia = nullif(trim(p->>'referencia'), ''),
           plazo_entrega_dias = nullif(p->>'plazo_entrega_dias', '')::int, validez_dias = nullif(p->>'validez_dias', '')::int,
           iva_pct = coalesce(_num(p->>'iva_pct'), iva_pct), observacion = nullif(trim(p->>'observacion'), '')
     where id = v_cot and solicitud_id = v.id and not anulado;
    if not found then raise exception 'Cotización no encontrada.'; end if;
  end if;
  for x in select * from jsonb_array_elements(p->'precios') loop
    continue when nullif(x->>'precio_unitario', '') is null;
    if not exists (select 1 from compras_lineas where id = (x->>'linea_id')::uuid and solicitud_id = v.id and not anulado) then raise exception 'Línea no válida.'; end if;
    insert into compras_cotizacion_items (cotizacion_id, linea_id, precio_unitario) values (v_cot, (x->>'linea_id')::uuid, _num(x->>'precio_unitario'))
    on conflict (cotizacion_id, linea_id) do update set precio_unitario = excluded.precio_unitario;
  end loop;
  select coalesce(sum(round(i.precio_unitario * l.cantidad, 2)), 0) into v_sub
    from compras_cotizacion_items i join compras_lineas l on l.id = i.linea_id and not l.anulado where i.cotizacion_id = v_cot;
  update compras_cotizaciones set subtotal = v_sub where id = v_cot;
  if v.estado = 'solicitado' then update compras_solicitudes set estado = 'cotizando' where id = v.id; end if;
  return jsonb_build_object('id', v_cot, 'subtotal', v_sub);
end $$;

create or replace function anular_cotizacion_compra(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare v compras_solicitudes;
begin
  if not tiene_permiso('compras') then raise exception 'Las cotizaciones las maneja compras.'; end if;
  select s.* into v from compras_solicitudes s join compras_cotizaciones c on c.solicitud_id = s.id where c.id = p_id;
  if v.cotizacion_id = p_id and v.estado not in ('solicitado','cotizando') then raise exception 'Es la cotización elegida: no se anula.'; end if;
  update compras_cotizaciones set anulado = true, anulado_motivo = p_motivo where id = p_id;
end $$;

-- Elegir la cotización: hasta el límite aprueba compras; por encima queda "por aprobar" del maestro.
-- El maestro que elige aprueba directamente, sea cual sea el monto.
create or replace function elegir_cotizacion_compra(p_cotizacion uuid, p_comentario text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v compras_solicitudes; c compras_cotizaciones; v_lim numeric := parametro_num('limite_aprobacion_compras', 500); v_falta int;
begin
  select * into c from compras_cotizaciones where id = p_cotizacion and not anulado;
  if c.id is null then raise exception 'Cotización no encontrada.'; end if;
  v := _compra(c.solicitud_id);
  if v.estado not in ('solicitado','cotizando','por_aprobar') then raise exception 'La solicitud ya fue aprobada.'; end if;
  select count(*) into v_falta from compras_lineas l where l.solicitud_id = v.id and not l.anulado
     and not exists (select 1 from compras_cotizacion_items i where i.cotizacion_id = c.id and i.linea_id = l.id);
  if v_falta > 0 then raise exception 'Esta cotización no tiene precio para % línea(s). Complete los precios o quite esas líneas.', v_falta; end if;
  if es_maestro() then
    update compras_solicitudes set estado = 'aprobado', cotizacion_id = c.id, monto_aprobado = c.total, aprobado_por = usuario_actual(), aprobado_en = now(),
           aprobado_nivel = case when c.total <= v_lim and tiene_permiso('compras') then 'compras' else 'maestro' end, comentario_aprobacion = nullif(trim(p_comentario), ''),
           propuesto_por = coalesce(propuesto_por, usuario_actual()), propuesto_en = coalesce(propuesto_en, now())
     where id = v.id;
    return jsonb_build_object('estado', 'aprobado', 'total', c.total);
  end if;
  if not tiene_permiso('compras') then raise exception 'Solo compras o el maestro eligen la cotización.'; end if;
  if c.total <= v_lim then
    update compras_solicitudes set estado = 'aprobado', cotizacion_id = c.id, monto_aprobado = c.total, aprobado_por = usuario_actual(), aprobado_en = now(),
           aprobado_nivel = 'compras', propuesto_por = usuario_actual(), propuesto_en = now(), comentario_aprobacion = nullif(trim(p_comentario), '')
     where id = v.id;
    return jsonb_build_object('estado', 'aprobado', 'total', c.total);
  end if;
  update compras_solicitudes set estado = 'por_aprobar', cotizacion_id = c.id, propuesto_por = usuario_actual(), propuesto_en = now(),
         comentario_aprobacion = nullif(trim(p_comentario), '') where id = v.id;
  return jsonb_build_object('estado', 'por_aprobar', 'total', c.total, 'limite', v_lim);
end $$;

-- El maestro aprueba o devuelve la propuesta de compras.
create or replace function resolver_aprobacion_compra(p_id uuid, p_aprobar boolean, p_comentario text default null) returns void
language plpgsql security definer set search_path = public as $$
declare v compras_solicitudes;
begin
  if not es_maestro() then raise exception 'Las compras por encima del límite las aprueba solo el maestro.'; end if;
  v := _compra(p_id);
  if v.estado <> 'por_aprobar' then raise exception 'La solicitud no está esperando aprobación.'; end if;
  if p_aprobar then
    update compras_solicitudes set estado = 'aprobado', monto_aprobado = (select total from compras_cotizaciones where id = v.cotizacion_id),
           aprobado_por = usuario_actual(), aprobado_en = now(), aprobado_nivel = 'maestro', comentario_aprobacion = nullif(trim(p_comentario), '')
     where id = v.id;
  else
    if coalesce(trim(p_comentario), '') = '' then raise exception 'Escriba por qué la devuelve.'; end if;
    update compras_solicitudes set estado = 'cotizando', cotizacion_id = null, comentario_aprobacion = 'Devuelta: ' || trim(p_comentario) where id = v.id;
  end if;
end $$;

-- OC emitida en Alpwin.
create or replace function registrar_oc_compra(p_id uuid, p_numero text, p_fecha date, p_entrega date default null) returns void
language plpgsql security definer set search_path = public as $$
declare v compras_solicitudes;
begin
  if not tiene_permiso('compras') then raise exception 'La OC la registra compras.'; end if;
  v := _compra(p_id);
  if v.estado not in ('aprobado','ordenado','recibido_parcial') then raise exception 'Primero se aprueba la compra; después se registra la OC.'; end if;
  if coalesce(trim(p_numero), '') = '' then raise exception 'Escriba el número de OC de Alpwin.'; end if;
  if p_entrega is not null and p_entrega < coalesce(p_fecha, v.fecha) then raise exception 'La entrega estimada no puede ser antes de la OC.'; end if;
  update compras_solicitudes set oc_numero = trim(p_numero), oc_fecha = coalesce(p_fecha, (now() at time zone 'America/Guayaquil')::date),
         fecha_entrega_estimada = coalesce(p_entrega, coalesce(p_fecha, current_date) + (select plazo_entrega_dias from compras_cotizaciones where id = v.cotizacion_id)),
         estado = case when estado = 'aprobado' then 'ordenado' else estado end
   where id = v.id;
end $$;

create or replace function _estado_recepcion(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare v_pend numeric; v_rec numeric; v compras_solicitudes;
begin
  select * into v from compras_solicitudes where id = p_id;
  select coalesce(sum(greatest(l.cantidad - coalesce(r.q, 0), 0)), 0), coalesce(sum(r.q), 0) into v_pend, v_rec
    from compras_lineas l
    left join (select ri.linea_id, sum(ri.cantidad) q from compras_recepcion_items ri join compras_recepciones rc on rc.id = ri.recepcion_id and not rc.anulado group by 1) r on r.linea_id = l.id
   where l.solicitud_id = p_id and not l.anulado;
  update compras_solicitudes set estado = case
      when v_rec = 0 then case when oc_numero is not null then 'ordenado' else 'aprobado' end
      when v_pend > 0 then 'recibido_parcial'
      when factura_numero is not null then 'facturado' else 'recibido' end
   where id = p_id;
end $$;

-- Recepción (total o parcial). Las líneas con artículo del kardex entran solas a bodega.
-- p: { solicitud_id, fecha, documento (factura o guía), e2?, observacion?, actualizar_costo?: bool, items: [{linea_id, cantidad}] }
create or replace function recibir_compra(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v compras_solicitudes; v_rec uuid; x jsonb; l compras_lineas; v_pend numeric; v_mov uuid; v_prov text; v_precio numeric; n int := 0; nk int := 0;
        v_fecha date := coalesce(nullif(p->>'fecha', '')::date, (now() at time zone 'America/Guayaquil')::date);
begin
  if not (tiene_permiso('compras') or tiene_permiso('bodega')) then raise exception 'La recepción la registra bodega o compras.'; end if;
  v := _compra((p->>'solicitud_id')::uuid);
  if v.estado not in ('aprobado','ordenado','recibido_parcial') then raise exception 'La compra no está aprobada o ya se recibió completa.'; end if;
  if v.oc_numero is null then raise exception 'Falta registrar el número de OC de Alpwin antes de recibir.'; end if;
  if v_fecha > (now() at time zone 'America/Guayaquil')::date then raise exception 'La fecha de recepción no puede ser futura.'; end if;
  select pr.nombre into v_prov from compras_cotizaciones c join proveedores pr on pr.id = c.proveedor_id where c.id = v.cotizacion_id;
  insert into compras_recepciones (solicitud_id, fecha, documento, e2, observacion)
  values (v.id, v_fecha, nullif(trim(p->>'documento'), ''), nullif(trim(p->>'e2'), ''), nullif(trim(p->>'observacion'), '')) returning id into v_rec;
  perform set_config('taller.compra', 'si', true);
  for x in select * from jsonb_array_elements(coalesce(p->'items', '[]'::jsonb)) loop
    continue when coalesce(_num(x->>'cantidad'), 0) <= 0;
    select * into l from compras_lineas where id = (x->>'linea_id')::uuid and solicitud_id = v.id and not anulado;
    if l.id is null then raise exception 'Línea no válida.'; end if;
    select l.cantidad - coalesce(sum(ri.cantidad), 0) into v_pend from compras_recepcion_items ri join compras_recepciones rc on rc.id = ri.recepcion_id and not rc.anulado where ri.linea_id = l.id;
    if _num(x->>'cantidad') > v_pend then raise exception 'De “%” faltan recibir % y está recibiendo %.', l.descripcion, v_pend, _num(x->>'cantidad'); end if;
    v_mov := null;
    if l.articulo_id is not null then
      insert into movimientos_inventario (fecha, articulo_id, entrada, salida, proveedor, factura, e2, observacion, origen, vehiculo_id)
      values (v_fecha, l.articulo_id, _num(x->>'cantidad'), 0, v_prov, nullif(trim(p->>'documento'), ''), nullif(trim(p->>'e2'), ''),
              'Compra ' || v.numero || ' · OC ' || v.oc_numero, 'compra', null)
      returning id into v_mov;
      nk := nk + 1;
      if coalesce((p->>'actualizar_costo')::boolean, false) and tiene_permiso('ver_costos') then
        select precio_unitario into v_precio from compras_cotizacion_items where cotizacion_id = v.cotizacion_id and linea_id = l.id;
        if v_precio is not null then
          insert into articulos_costos (articulo_id, costo) values (l.articulo_id, v_precio)
          on conflict (articulo_id) do update set costo = excluded.costo;
        end if;
      end if;
    end if;
    insert into compras_recepcion_items (recepcion_id, linea_id, cantidad, movimiento_id) values (v_rec, l.id, _num(x->>'cantidad'), v_mov);
    n := n + 1;
  end loop;
  if n = 0 then raise exception 'Ponga la cantidad recibida de al menos una línea.'; end if;
  perform _estado_recepcion(v.id);
  return jsonb_build_object('id', v_rec, 'lineas', n, 'entradas_kardex', nk, 'estado', (select estado from compras_solicitudes where id = v.id));
end $$;

create or replace function anular_recepcion_compra(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare v_sol uuid;
begin
  if not (tiene_permiso('compras') or tiene_permiso('bodega')) then raise exception 'La recepción la corrige bodega o compras.'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo.'; end if;
  select solicitud_id into v_sol from compras_recepciones where id = p_id and not anulado;
  if v_sol is null then raise exception 'Recepción no encontrada.'; end if;
  perform set_config('taller.compra', 'si', true);
  update movimientos_inventario set anulado = true, anulado_motivo = 'Recepción de compra anulada: ' || trim(p_motivo)
   where id in (select movimiento_id from compras_recepcion_items where recepcion_id = p_id and movimiento_id is not null) and not anulado;
  update compras_recepciones set anulado = true, anulado_motivo = trim(p_motivo) where id = p_id;
  perform _estado_recepcion(v_sol);
end $$;

-- Factura del proveedor. Devuelve el aviso si supera lo aprobado más la tolerancia.
create or replace function registrar_factura_compra(p_id uuid, p_numero text, p_fecha date, p_valor numeric) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v compras_solicitudes; v_tol numeric := parametro_num('tolerancia_factura_pct', 10);
begin
  if not tiene_permiso('compras') then raise exception 'La factura la registra compras.'; end if;
  v := _compra(p_id);
  if v.estado not in ('ordenado','recibido_parcial','recibido','facturado') then raise exception 'Registre primero la OC.'; end if;
  if coalesce(trim(p_numero), '') = '' or coalesce(p_valor, 0) <= 0 then raise exception 'Escriba el número y el valor de la factura.'; end if;
  update compras_solicitudes set factura_numero = trim(p_numero), factura_fecha = coalesce(p_fecha, (now() at time zone 'America/Guayaquil')::date), factura_valor = p_valor where id = v.id;
  perform _estado_recepcion(v.id);
  return jsonb_build_object('aviso', case when p_valor > v.monto_aprobado * (1 + v_tol / 100)
    then format('La factura ($%s) supera lo aprobado ($%s) en más del %s %%.', p_valor, v.monto_aprobado, v_tol) end);
end $$;

create or replace function anular_solicitud_compra(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare v compras_solicitudes;
begin
  v := _compra(p_id);
  if not (tiene_permiso('compras') or es_jefe() or v.creado_por = usuario_actual()) then raise exception 'Solo compras, un jefe o quien la pidió la anulan.'; end if;
  if exists (select 1 from compras_recepciones where solicitud_id = v.id and not anulado) then raise exception 'Ya tiene recepciones: anúlelas primero.'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo.'; end if;
  update compras_solicitudes set anulado = true, anulado_motivo = trim(p_motivo) where id = v.id;
end $$;

-- ------------------------------------------------- Vista de la lista
create or replace view v_compras as
select s.id, s.numero, s.fecha, s.origen, s.orden_trabajo_id, o.numero as ot_numero, s.vehiculo_id, ve.codigo as vehiculo, s.taller, s.tipo, s.prioridad,
       s.justificacion, s.estado, s.anulado, s.anulado_motivo, s.oc_numero, s.oc_fecha, s.fecha_entrega_estimada, s.factura_numero, s.factura_fecha,
       s.aprobado_nivel, s.aprobado_en, s.comentario_aprobacion, s.creado_en,
       uc.nombre_completo as solicitante, ua.nombre_completo as aprobado_por_nombre, pr.nombre as proveedor, s.cotizacion_id,
       case when (select ve_precios_compra()) then s.monto_aprobado end as monto_aprobado,
       case when (select ve_precios_compra()) then s.factura_valor end as factura_valor,
       case when (select ve_precios_compra()) then c.total end as total_propuesto,
       (select count(*) from compras_lineas l where l.solicitud_id = s.id and not l.anulado) as lineas,
       (select string_agg(l.descripcion, ' · ' order by l.numero_linea) from compras_lineas l where l.solicitud_id = s.id and not l.anulado) as detalle,
       (select count(*) from compras_cotizaciones x where x.solicitud_id = s.id and not x.anulado) as cotizaciones,
       (select max(rc.fecha) from compras_recepciones rc where rc.solicitud_id = s.id and not rc.anulado) as ultima_recepcion,
       coalesce(o.inmovilizado and o.estado <> 'entregado' and not o.anulado, false) as vehiculo_parado,
       ((now() at time zone 'America/Guayaquil')::date - s.fecha) as dias_abierta
  from compras_solicitudes s
  left join ordenes_trabajo o on o.id = s.orden_trabajo_id
  left join vehiculos ve on ve.id = s.vehiculo_id
  left join usuarios uc on uc.id = s.creado_por
  left join usuarios ua on ua.id = s.aprobado_por
  left join compras_cotizaciones c on c.id = s.cotizacion_id
  left join proveedores pr on pr.id = c.proveedor_id
 where (select tiene_permiso('compras') or es_jefe() or tiene_permiso('bodega'));
grant select on v_compras to authenticated;

-- Líneas con lo recibido y lo pendiente.
create or replace view v_compras_lineas as
select l.id, l.solicitud_id, l.numero_linea, l.articulo_id, a.codigo as articulo_codigo, l.descripcion, l.cantidad, l.unidad, l.observacion,
       coalesce(r.q, 0) as recibido, greatest(l.cantidad - coalesce(r.q, 0), 0) as pendiente
  from compras_lineas l left join articulos a on a.id = l.articulo_id
  left join (select ri.linea_id, sum(ri.cantidad) q from compras_recepcion_items ri join compras_recepciones rc on rc.id = ri.recepcion_id and not rc.anulado group by 1) r on r.linea_id = l.id
 where not l.anulado and (select tiene_permiso('compras') or es_jefe() or tiene_permiso('bodega'));
grant select on v_compras_lineas to authenticated;

-- ------------------------------------------------- Indicadores
create or replace function tablero_compras(p_desde date, p_hasta date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb; v_precios boolean := ve_precios_compra(); v_hoy date := (now() at time zone 'America/Guayaquil')::date;
begin
  if not (tiene_permiso('compras') or es_jefe()) then raise exception 'Los indicadores de compras son para compras y los jefes.'; end if;
  with s as (select x.*, pr.nombre as proveedor, c.plazo_entrega_dias,
                    (select max(rc.fecha) from compras_recepciones rc where rc.solicitud_id = x.id and not rc.anulado) as recibida
               from compras_solicitudes x left join compras_cotizaciones c on c.id = x.cotizacion_id left join proveedores pr on pr.id = c.proveedor_id
              where not x.anulado),
  abiertas as (select * from s where estado not in ('recibido','facturado')),
  per as (select * from s where aprobado_en is not null and (aprobado_en at time zone 'America/Guayaquil')::date between p_desde and p_hasta),
  ahorro as (select x.id, max(c.total) - min(c.total) filter (where c.id = x.cotizacion_id) as a
               from per x join compras_cotizaciones c on c.solicitud_id = x.id and not c.anulado group by x.id having count(*) >= 2)
  select jsonb_build_object('ver_precios', v_precios,
    'abiertas', (select count(*) from abiertas),
    'por_estado', (select coalesce(jsonb_object_agg(estado, n), '{}') from (select estado, count(*) n from abiertas group by 1) t),
    'por_aprobar', (select count(*) from s where estado = 'por_aprobar'),
    'atrasadas', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'numero', numero, 'proveedor', proveedor, 'oc', oc_numero, 'entrega', fecha_entrega_estimada,
                     'dias', v_hoy - fecha_entrega_estimada) order by fecha_entrega_estimada), '[]')
                    from abiertas where estado in ('ordenado','recibido_parcial') and fecha_entrega_estimada < v_hoy),
    'con_vehiculo_parado', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'numero', a.numero, 'estado', a.estado, 'ot', o.numero, 'vehiculo', ve.codigo,
                     'dias', v_hoy - a.fecha, 'proveedor', a.proveedor) order by a.fecha), '[]')
                    from abiertas a join ordenes_trabajo o on o.id = a.orden_trabajo_id join vehiculos ve on ve.id = o.vehiculo_id
                   where o.inmovilizado and o.estado <> 'entregado' and not o.anulado),
    'aprobadas', (select count(*) from per),
    'gasto', case when v_precios then (select coalesce(sum(coalesce(factura_valor, monto_aprobado)), 0) from per) end,
    'ahorro', case when v_precios then (select coalesce(sum(a), 0) from ahorro) end,
    'por_proveedor', (select coalesce(jsonb_agg(x order by (x->>'compras')::int desc), '[]') from (
        select jsonb_build_object('k', coalesce(proveedor, 'Sin proveedor'), 'compras', count(*),
               'gasto', case when v_precios then round(sum(coalesce(factura_valor, monto_aprobado)), 2) end,
               'dias_entrega', round(avg(recibida - oc_fecha) filter (where recibida is not null and oc_fecha is not null), 1),
               'a_tiempo', count(*) filter (where recibida is not null and fecha_entrega_estimada is not null and recibida <= fecha_entrega_estimada),
               'con_fecha', count(*) filter (where recibida is not null and fecha_entrega_estimada is not null)) x from per group by proveedor) t),
    'por_tipo', (select coalesce(jsonb_agg(x order by (x->>'compras')::int desc), '[]') from (
        select jsonb_build_object('k', tipo, 'compras', count(*), 'gasto', case when v_precios then round(sum(coalesce(factura_valor, monto_aprobado)), 2) end) x from per group by tipo) t),
    'dias_aprobacion', (select round(avg(extract(epoch from (aprobado_en - creado_en)) / 86400)::numeric, 1) from per),
    'dias_entrega', (select round(avg(recibida - oc_fecha), 1) from per where recibida is not null and oc_fecha is not null),
    'aprobadas_compras', (select count(*) from per where aprobado_nivel = 'compras'),
    'aprobadas_maestro', (select count(*) from per where aprobado_nivel = 'maestro')
  ) into r;
  return r;
end $$;

-- ------------------------------------------------- Permisos de ejecución
grant execute on function es_jefe(), ve_precios_compra(), guardar_solicitud_compra(jsonb), guardar_cotizacion_compra(jsonb), anular_cotizacion_compra(uuid, text),
      elegir_cotizacion_compra(uuid, text), resolver_aprobacion_compra(uuid, boolean, text), registrar_oc_compra(uuid, text, date, date),
      recibir_compra(jsonb), anular_recepcion_compra(uuid, text), registrar_factura_compra(uuid, text, date, numeric), anular_solicitud_compra(uuid, text),
      tablero_compras(date, date) to authenticated;
revoke execute on function guardar_solicitud_compra(jsonb), guardar_cotizacion_compra(jsonb), anular_cotizacion_compra(uuid, text),
       elegir_cotizacion_compra(uuid, text), resolver_aprobacion_compra(uuid, boolean, text), registrar_oc_compra(uuid, text, date, date),
       recibir_compra(jsonb), anular_recepcion_compra(uuid, text), registrar_factura_compra(uuid, text, date, numeric), anular_solicitud_compra(uuid, text),
       tablero_compras(date, date), _compra(uuid), _estado_recepcion(uuid) from public, anon;

-- ------------------------------------------------- Diccionario de datos
comment on table compras_solicitudes is 'Solicitudes de compra (SC): desde la OT, desde bodega o manual. Estados: solicitado → cotizando → por_aprobar → aprobado → ordenado (OC de Alpwin) → recibido_parcial → recibido → facturado.';
comment on column compras_solicitudes.aprobado_nivel is 'compras (hasta limite_aprobacion_compras) | maestro (por encima del límite).';
comment on column compras_solicitudes.oc_numero is 'Número de la orden de compra emitida en Alpwin.';
comment on table compras_lineas is 'Qué se compra: artículo del kardex (entra solo a bodega al recibir) o descripción libre (servicios, herramientas, EPP…).';
comment on table compras_cotizaciones is 'Cotización de un proveedor; el total sale de los precios por línea más IVA.';
comment on table compras_cotizacion_items is 'Precio unitario de cada línea en cada cotización (cuadro comparativo).';
comment on table compras_recepciones is 'Recepciones (totales o parciales) con su factura o guía y el E2 de bodega.';
comment on table compras_recepcion_items is 'Cantidad recibida por línea y la entrada del kardex que generó.';
