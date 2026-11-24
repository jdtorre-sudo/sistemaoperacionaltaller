set client_min_messages = warning;
-- =====================================================================
-- 015 · Fase 3c · El resto del kardex de bodega
--   - Hojas de conteo a ciegas con aprobación por clave (ajustes CONTEO).
--   - Comparación mensual (físico vs sistema), carga del kardex del sistema
--     contable (costo promedio y saldo), ajuste del kardex al físico (CIERRE),
--     cierre y reapertura de mes con clave. Mes cerrado = movimientos bloqueados.
--   - Al cargar el kardex del sistema de un mes se recalcula el costo de los
--     repuestos de las OT de ese mes; al cerrar el mes queda fijo.
--   - Compras, préstamo de herramientas y pérdida de insumos.
--   - Registro de componentes: cambios, km diarios de Hunter, plan semanal y
--     parámetros del pronóstico.
--   - Lo que ya se importó del kardex (kardex_importado) pasa a estas tablas.
-- Se puede ejecutar más de una vez.
-- =====================================================================

-- ------------------------------------------------- Ayudas para leer el JSON del kardex
create or replace function _num(p text) returns numeric
language plpgsql immutable as $$
declare s text := replace(replace(trim(coalesce(p, '')), '$', ''), ' ', '');
begin
  if s = '' then return null; end if;
  if s ~ ',' and s ~ '\.' then
    if strpos(reverse(s), ',') < strpos(reverse(s), '.') then s := replace(replace(s, '.', ''), ',', '.'); else s := replace(s, ',', ''); end if;
  elsif s ~ ',' then s := replace(s, ',', '.');
  end if;
  return s::numeric;
exception when others then return null;
end $$;

create or replace function _fecha(p text) returns date
language plpgsql immutable as $$
begin
  if p is null or trim(p) = '' then return null; end if;
  return left(trim(p), 10)::date;
exception when others then return null;
end $$;

-- ------------------------------------------------- Tablas
create table if not exists inv_tomas (
  id               uuid primary key default gen_random_uuid(),
  id_kardex        text unique,
  fecha            date not null default current_date,
  nombre           text not null,
  responsable      text,
  estado           text not null default 'EN CONTEO' check (estado in ('EN CONTEO','POR APROBAR','APROBADO','ANULADO')),
  ciego            boolean not null default true,
  creado_por_texto text,
  enviado_por      text,
  enviado_fecha    date,
  aprobado_por     text,
  aprobado_fecha   date,
  n_ajustes        integer,
  importacion_id   uuid references importaciones_kardex(id),
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);

create table if not exists inv_toma_lineas (
  id               uuid primary key default gen_random_uuid(),
  id_kardex        text unique,
  toma_id          uuid not null references inv_tomas(id),
  articulo_id      uuid not null references articulos(id),
  fisico           numeric(14,3),
  calculado        numeric(14,3),
  fecha_conteo     date,
  contado_por      text,
  observacion      text,
  ajuste           text check (ajuste in ('AJUSTADO','RECHAZADO')),
  movimiento_id    uuid references movimientos_inventario(id),
  importacion_id   uuid references importaciones_kardex(id),
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  unique (toma_id, articulo_id)
);

create table if not exists inv_conteos_mes (
  id               uuid primary key default gen_random_uuid(),
  id_kardex        text unique,
  mes              text not null check (mes ~ '^\d{4}-\d{2}$'),
  articulo_id      uuid not null references articulos(id),
  saldo_sistema    numeric(14,3),
  fisico           numeric(14,3),
  criterio         text,
  observacion      text,
  importacion_id   uuid references importaciones_kardex(id),
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  unique (mes, articulo_id)
);

create table if not exists inv_cierres (
  id               uuid primary key default gen_random_uuid(),
  mes              text not null unique check (mes ~ '^\d{4}-\d{2}$'),
  estado           text not null check (estado in ('CERRADO','ABIERTO')),
  fecha            date not null default current_date,
  por              text,
  resumen          jsonb,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);

create table if not exists compras (
  id               uuid primary key default gen_random_uuid(),
  id_kardex        text unique,
  fecha_solicitud  date,
  rubro            text not null,
  cantidad         numeric(14,3),
  destino          text,
  solicitante      text,
  obs_bodega       text,
  proveedor1       text, precio1 numeric,
  proveedor2       text, precio2 numeric,
  proveedor3       text, precio3 numeric,
  estado           text not null default 'Pendiente',
  fecha_recibido   date,
  observacion      text,
  costo_aprox      numeric,
  gasto_aprox      numeric,
  kardex_registro  text,
  importacion_id   uuid references importaciones_kardex(id),
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);

create table if not exists herramientas_prestamos (
  id               uuid primary key default gen_random_uuid(),
  id_kardex        text unique,
  fecha            date not null default current_date,
  herramienta      text not null,
  tecnico          text not null,
  estado           text not null default 'PENDIENTE',
  comentario       text,
  kardex_registro  text,
  importacion_id   uuid references importaciones_kardex(id),
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);

create table if not exists perdidas_insumos (
  id               uuid primary key default gen_random_uuid(),
  id_kardex        text unique,
  fecha            date not null default current_date,
  unidad           text,
  solicitante      text,
  chofer           text,
  acta             text,
  correo           text,
  insumo           text not null,
  coordinador      text,
  importacion_id   uuid references importaciones_kardex(id),
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);

create table if not exists cambios_componentes (
  id               uuid primary key default gen_random_uuid(),
  id_kardex        text unique,
  movil            text not null,
  sistema          text not null,
  fecha            date,
  km               numeric(14,3),
  detalle          text,
  nota             text,
  origen           text not null default 'Manual',
  estado           text check (estado in ('DESCARTADO')),
  movimientos      uuid[] not null default '{}',
  kardex_registro  text,
  importacion_id   uuid references importaciones_kardex(id),
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);

-- Km recorridos por día y por móvil (reporte de odómetro de Hunter). km = {"DP37": 44, …}
create table if not exists recorrido_hunter (
  id               uuid primary key default gen_random_uuid(),
  fecha            date not null unique,
  km               jsonb not null default '{}'::jsonb,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);

create table if not exists planes_preventivos (
  id               uuid primary key default gen_random_uuid(),
  semana           date not null,
  items            jsonb not null default '[]'::jsonb,
  por              text,
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);

-- Parámetros generales del pronóstico (los intervalos están en sistemas_preventivos).
create table if not exists parametros_preventivos (
  id               boolean primary key default true check (id),
  ventana_dias     integer not null default 60,
  tope_dias        integer not null default 365,
  proximo_dias     integer not null default 30,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);
insert into parametros_preventivos (id) values (true) on conflict do nothing;
alter table cambios_componentes alter column km type numeric(14,3);
alter table planes_preventivos drop constraint if exists planes_preventivos_semana_key;
create unique index if not exists planes_semana_viva on planes_preventivos (semana) where not anulado;

do $$ begin perform aplicar_reglas_comunes(); end $$;

-- ------------------------------------------------- Permisos
do $$
declare t text;
begin
  foreach t in array array['inv_tomas','inv_toma_lineas','inv_conteos_mes','inv_cierres','compras','herramientas_prestamos',
                           'perdidas_insumos','cambios_componentes','recorrido_hunter','planes_preventivos','parametros_preventivos'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists leer on %I', t);
    execute format('drop policy if exists crear on %I', t);
    execute format('drop policy if exists modificar on %I', t);
    execute format('create policy leer on %I for select to authenticated using ((select tiene_permiso(''bodega'')))', t);
    execute format('grant select on %I to authenticated', t);
  end loop;
  -- Se escriben directamente (bodega): conteo mensual, compras, herramientas, pérdidas, cambios y planes.
  foreach t in array array['inv_conteos_mes','compras','herramientas_prestamos','perdidas_insumos','cambios_componentes','planes_preventivos'] loop
    execute format('create policy crear on %I for insert to authenticated with check ((select tiene_permiso(''bodega'')))', t);
    execute format('create policy modificar on %I for update to authenticated using ((select tiene_permiso(''bodega'')))', t);
    execute format('grant insert, update on %I to authenticated', t);
  end loop;
end $$;
-- Parámetros del pronóstico: los cambia el maestro (como los intervalos de Maestros).
create policy modificar on parametros_preventivos for update to authenticated using (es_maestro());
grant update on parametros_preventivos to authenticated;
-- Los conteos y los cierres solo se escriben con las funciones de abajo.
revoke insert, update on inv_tomas, inv_toma_lineas, inv_cierres, recorrido_hunter from authenticated;
-- El resumen del cierre lo leen todos los de bodega; la base completa de la tabla también.

-- ------------------------------------------------- Mes cerrado
create or replace function mes_cerrado(p_fecha date) returns boolean
language sql stable security definer set search_path = public as $$
  select p_fecha is not null and exists (select 1 from inv_cierres where mes = to_char(p_fecha, 'YYYY-MM') and estado = 'CERRADO')
$$;
create or replace function _permitido(p text) returns boolean
language sql stable as $$ select coalesce(current_setting('taller.' || p, true), '') = 'si' $$;

-- Movimientos: la versión final de la regla (la de 013/014 queda reemplazada).
create or replace function desde_ot() returns boolean
language sql stable as $$ select coalesce(current_setting('taller.desde_ot', true), '') = 'si' $$;

create or replace function tg_movimiento_inventario() returns trigger
language plpgsql as $$
begin
  if importando() then return new; end if;
  -- Mes cerrado: no se registra, cambia ni anula nada con fecha de ese mes
  if not _permitido('cierre') then
    if mes_cerrado(new.fecha) or (tg_op = 'UPDATE' and mes_cerrado(old.fecha) and
       (new.entrada, new.salida, new.articulo_id, new.fecha, new.anulado) is distinct from (old.entrada, old.salida, old.articulo_id, old.fecha, old.anulado)) then
      raise exception 'El mes % está CERRADO. Para registrar o corregir ahí, reabra el mes en Inventarios → Comparación mensual.', to_char(coalesce(new.fecha, old.fecha), 'YYYY-MM');
    end if;
  end if;
  if tg_op = 'UPDATE' and old.origen = 'kardex' and new.anulado = old.anulado then
    new.origen := old.origen;
  end if;
  if tg_op = 'UPDATE' and old.origen = 'ot' and not desde_ot() then
    if new.articulo_id is distinct from old.articulo_id or new.entrada is distinct from old.entrada
       or new.salida is distinct from old.salida or new.orden_trabajo_id is distinct from old.orden_trabajo_id
       or new.anulado is distinct from old.anulado or new.fecha is distinct from old.fecha or new.origen is distinct from old.origen then
      raise exception 'Este movimiento es un despacho a la OT %: corríjalo desde la OT (segmento Repuestos).', coalesce(old.ot_referencia, '');
    end if;
  end if;
  if tg_op = 'INSERT' and new.origen = 'ot' and not desde_ot() then
    raise exception 'Los despachos a una OT se registran desde la OT.';
  end if;
  if new.entrada > 0 and new.salida > 0 then raise exception 'Ponga entrada o salida, no las dos.'; end if;
  if not (new.entrada > 0 or new.salida > 0) then raise exception 'Falta la cantidad.'; end if;
  if new.salida > 0 and new.orden_trabajo_id is null and new.ajuste is null
     and coalesce(trim(new.ot_referencia), '') = '' and coalesce(trim(new.observacion), '') = '' then
    raise exception 'Una salida sin OT necesita el motivo (escríbalo en Observaciones).';
  end if;
  if new.ajuste is not null and tg_op = 'INSERT' and not _permitido('ajuste') then
    raise exception 'Los ajustes de saldo solo los generan los conteos y el cierre de mes.';
  end if;
  if tg_op = 'UPDATE' and old.ajuste is not null and not _permitido('ajuste')
     and (new.entrada, new.salida, new.articulo_id, new.fecha, new.anulado) is distinct from (old.entrada, old.salida, old.articulo_id, old.fecha, old.anulado) then
    raise exception 'Este movimiento es un ajuste de saldo aprobado: se corrige con la clave de aprobación.';
  end if;
  if (select tipo from articulos where id = new.articulo_id) is null then
    raise exception 'El artículo no existe.';
  end if;
  new.movil := nullif(upper(trim(new.movil)), '');
  if new.vehiculo_id is null and new.movil is not null then
    select id into new.vehiculo_id from vehiculos where clave_movil(codigo) = clave_movil(new.movil) limit 1;
  end if;
  return new;
end $$;

-- Conteo mensual: no se cambia en un mes cerrado
create or replace function tg_conteo_mes() returns trigger
language plpgsql as $$
begin
  if not importando() and not _permitido('cierre')
     and exists (select 1 from inv_cierres where mes = new.mes and estado = 'CERRADO') then
    raise exception 'El mes % está CERRADO: sus conteos están bloqueados.', new.mes;
  end if;
  return new;
end $$;
drop trigger if exists t3_conteo_mes on inv_conteos_mes;
create trigger t3_conteo_mes before insert or update on inv_conteos_mes for each row execute function tg_conteo_mes();

-- Corregir un ajuste aprobado: pide la clave (la app la verifica y llama a esta función).
create or replace function autorizar_ajuste(p_clave text) returns boolean
language plpgsql security definer set search_path = public as $$
begin
  if not verificar_clave_aprobacion(p_clave) then raise exception 'Clave de aprobación incorrecta.'; end if;
  return true;
end $$;
create or replace function corregir_ajuste(p_id uuid, p_clave text, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not verificar_clave_aprobacion(p_clave) then raise exception 'Clave de aprobación incorrecta.'; end if;
  perform set_config('taller.ajuste', 'si', true);
  update movimientos_inventario set
    entrada = coalesce(_num(p->>'entrada'), entrada), salida = coalesce(_num(p->>'salida'), salida),
    observacion = coalesce(p->>'observacion', observacion),
    anulado = coalesce((p->>'anulado')::boolean, anulado), anulado_motivo = coalesce(p->>'anulado_motivo', anulado_motivo)
   where id = p_id and ajuste is not null;
end $$;

-- ------------------------------------------------- Hojas de conteo
create or replace function _nombre_usuario() returns text
language sql stable security definer set search_path = public as $$ select nombre_completo from usuarios where id = usuario_actual() $$;

create or replace function _saldo_articulo(p_art uuid, p_hasta date default null, p_sin_ajuste_mes text default null) returns numeric
language sql stable security definer set search_path = public as $$
  select round(coalesce((select sum(conteo_fisico) from saldo_inicial where articulo_id = p_art and not anulado), 0)
             + coalesce((select sum(entrada - salida) from movimientos_inventario
                          where articulo_id = p_art and not anulado and (p_hasta is null or fecha <= p_hasta)
                            and (p_sin_ajuste_mes is null or ajuste_mes is distinct from p_sin_ajuste_mes)), 0), 3)
$$;

create or replace function crear_toma(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if not tiene_permiso('bodega') then raise exception 'Solo bodega crea conteos.'; end if;
  insert into inv_tomas (fecha, nombre, responsable, ciego, creado_por_texto)
  values (coalesce(_fecha(p->>'fecha'), current_date), coalesce(nullif(trim(p->>'nombre'), ''), 'Conteo'),
          coalesce(nullif(trim(p->>'responsable'), ''), _nombre_usuario()), coalesce((p->>'ciego')::boolean, true), _nombre_usuario())
  returning id into v_id;
  insert into inv_toma_lineas (toma_id, articulo_id)
  select v_id, x::uuid from jsonb_array_elements_text(coalesce(p->'articulos', '[]'::jsonb)) x
  on conflict do nothing;
  return v_id;
end $$;

create or replace function agregar_linea_toma(p_toma uuid, p_articulo uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not tiene_permiso('bodega') then raise exception 'Solo bodega cuenta.'; end if;
  if (select estado from inv_tomas where id = p_toma) <> 'EN CONTEO' then raise exception 'El conteo ya no está abierto.'; end if;
  insert into inv_toma_lineas (toma_id, articulo_id) values (p_toma, p_articulo) on conflict do nothing;
end $$;

-- Registra lo contado. El saldo del kardex se guarda en ese momento (como el kardex).
create or replace function registrar_conteo_toma(p_linea uuid, p_fisico numeric, p_obs text) returns void
language plpgsql security definer set search_path = public as $$
declare l inv_toma_lineas;
begin
  if not tiene_permiso('bodega') then raise exception 'Solo bodega cuenta.'; end if;
  select * into l from inv_toma_lineas where id = p_linea;
  if (select estado from inv_tomas where id = l.toma_id) <> 'EN CONTEO' then raise exception 'El conteo ya no está abierto.'; end if;
  update inv_toma_lineas set fisico = p_fisico,
         calculado = case when p_fisico is null then null else _saldo_articulo(articulo_id) end,
         fecha_conteo = case when p_fisico is null then null else (now() at time zone 'America/Guayaquil')::date end,
         contado_por = case when p_fisico is null then null else _nombre_usuario() end,
         observacion = nullif(trim(p_obs), '')
   where id = p_linea;
end $$;

create or replace function cambiar_estado_toma(p_toma uuid, p_estado text) returns void
language plpgsql security definer set search_path = public as $$
declare t inv_tomas;
begin
  if not tiene_permiso('bodega') then raise exception 'Solo bodega maneja conteos.'; end if;
  select * into t from inv_tomas where id = p_toma;
  if t.estado in ('APROBADO','ANULADO') then raise exception 'El conteo ya está %.', lower(t.estado); end if;
  if p_estado = 'POR APROBAR' then
    if not exists (select 1 from inv_toma_lineas where toma_id = p_toma and fisico is not null) then raise exception 'No hay nada contado.'; end if;
    update inv_tomas set estado = 'POR APROBAR', enviado_por = _nombre_usuario(), enviado_fecha = current_date where id = p_toma;
  elsif p_estado = 'EN CONTEO' then
    update inv_tomas set estado = 'EN CONTEO' where id = p_toma;
  elsif p_estado = 'ANULADO' then
    update inv_tomas set estado = 'ANULADO' where id = p_toma;
  else raise exception 'Estado no válido.'; end if;
end $$;

-- Aprueba con la clave: genera los ajustes CONTEO de las diferencias aprobadas.
create or replace function aprobar_toma(p_toma uuid, p_clave text, p_rechazadas uuid[] default '{}') returns integer
language plpgsql security definer set search_path = public as $$
declare t inv_tomas; l record; v_mov uuid; d numeric; n int := 0;
begin
  if not verificar_clave_aprobacion(p_clave) then raise exception 'Clave de aprobación incorrecta.'; end if;
  select * into t from inv_tomas where id = p_toma;
  if t.estado <> 'POR APROBAR' then raise exception 'El conteo no está por aprobar.'; end if;
  if exists (select 1 from inv_toma_lineas where toma_id = p_toma and fisico is not null and round(fisico - coalesce(calculado, 0), 3) <> 0
               and not (id = any(p_rechazadas)) and mes_cerrado(coalesce(fecha_conteo, t.fecha))) then
    raise exception 'Hay ajustes que caen en un mes cerrado. Reabra el mes primero.';
  end if;
  perform set_config('taller.ajuste', 'si', true);
  for l in select tl.*, a.nombre from inv_toma_lineas tl join articulos a on a.id = tl.articulo_id
            where tl.toma_id = p_toma and tl.fisico is not null and round(tl.fisico - coalesce(tl.calculado, 0), 3) <> 0 loop
    if l.id = any(p_rechazadas) then
      update inv_toma_lineas set ajuste = 'RECHAZADO' where id = l.id; continue;
    end if;
    d := round(l.fisico - coalesce(l.calculado, 0), 3);
    insert into movimientos_inventario (fecha, articulo_id, entrada, salida, ot_referencia, ajuste, ajuste_toma, observacion, origen)
    values (coalesce(l.fecha_conteo, t.fecha), l.articulo_id, greatest(d, 0), greatest(-d, 0), 'AJUSTE CONTEO', 'CONTEO', p_toma::text,
            'Ajuste por conteo “' || t.nombre || '”' || coalesce(' — ' || l.observacion, '') || ' · aprobado por ' || coalesce(_nombre_usuario(), ''), 'manual')
    returning id into v_mov;
    update inv_toma_lineas set ajuste = 'AJUSTADO', movimiento_id = v_mov where id = l.id;
    n := n + 1;
  end loop;
  update inv_tomas set estado = 'APROBADO', aprobado_por = _nombre_usuario(), aprobado_fecha = current_date, n_ajustes = n where id = p_toma;
  return n;
end $$;

-- ------------------------------------------------- Comparación mensual, kardex del sistema y cierre
-- Carga de saldos y costos del sistema contable (archivo del kardex del sistema o pegado).
-- p: {mes, corte, fuente, filas:[{cod, saldo, costo, nombre}], costos, saldos, crear, ceros, limitar}
create or replace function cargar_saldos_sistema(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_mes text := p->>'mes'; r record; v_art articulos; v_costo numeric; c numeric; n_cost int := 0; n_sal int := 0; n_new int := 0;
        revisar jsonb := '[]'::jsonb; vistos uuid[] := '{}'; v_recalc int := 0; limitar boolean := coalesce((p->>'limitar')::boolean, true);
begin
  if not tiene_permiso('bodega') then raise exception 'Solo bodega carga el kardex del sistema.'; end if;
  if v_mes !~ '^\d{4}-\d{2}$' then raise exception 'Mes no válido.'; end if;
  if (p->>'saldos')::boolean and exists (select 1 from inv_cierres where mes = v_mes and estado = 'CERRADO') then
    raise exception 'El mes % está CERRADO.', v_mes;
  end if;
  if (p->>'costos')::boolean and not tiene_permiso('ver_costos') then raise exception 'Actualizar costos requiere el permiso Ver costos.'; end if;
  for r in select upper(trim(x->>'cod')) as cod, _num(x->>'saldo') as saldo, _num(x->>'costo') as costo, x->>'nombre' as nombre
             from jsonb_array_elements(coalesce(p->'filas', '[]'::jsonb)) x where coalesce(trim(x->>'cod'), '') <> '' loop
    select * into v_art from articulos where upper(codigo) = r.cod and not anulado limit 1;
    if v_art.id is null then
      if not coalesce((p->>'crear')::boolean, false) then continue; end if;
      insert into articulos (codigo, nombre, tipo, fecha_creacion, origen)
      values (r.cod, upper(coalesce(nullif(trim(r.nombre), ''), r.cod)), 'CONTABLE', current_date, 'Kardex del sistema ' || coalesce(p->>'corte', v_mes))
      returning * into v_art;
      insert into articulos_costos (articulo_id, costo, costo_fuente) values (v_art.id, greatest(coalesce(r.costo, 0), 0), 'Sistema ' || coalesce(p->>'corte', ''));
      n_new := n_new + 1;
    end if;
    vistos := vistos || v_art.id;
    if coalesce((p->>'costos')::boolean, false) and v_art.tipo = 'CONTABLE' and coalesce(r.costo, 0) <> 0 then
      select costo into v_costo from articulos_costos where articulo_id = v_art.id;
      c := r.costo;
      if abs(coalesce(v_costo, 0) - c) > 0.000001 then
        if c > 0 and (not limitar or coalesce(v_costo, 0) <= 0 or (c / v_costo between 0.2 and 5)) then
          insert into articulos_costos (articulo_id, costo, costo_fuente, costo_revisar) values (v_art.id, c, 'Sistema ' || coalesce(p->>'corte', ''), null)
          on conflict (articulo_id) do update set costo = excluded.costo, costo_fuente = excluded.costo_fuente, costo_revisar = null;
          n_cost := n_cost + 1;
        else
          insert into articulos_costos (articulo_id, costo, costo_revisar) values (v_art.id, 0, 'Sistema: $' || round(c, 2) || ' (no aplicado)')
          on conflict (articulo_id) do update set costo_revisar = excluded.costo_revisar;
          revisar := revisar || jsonb_build_object('codigo', v_art.codigo, 'nombre', v_art.nombre, 'kardex', v_costo, 'sistema', c);
        end if;
      end if;
    end if;
    if coalesce((p->>'saldos')::boolean, false) and r.saldo is not null then
      insert into inv_conteos_mes (mes, articulo_id, saldo_sistema) values (v_mes, v_art.id, r.saldo)
      on conflict (mes, articulo_id) do update set saldo_sistema = excluded.saldo_sistema;
      n_sal := n_sal + 1;
    end if;
  end loop;
  -- Contables que no vienen en el reporte → saldo sistema 0
  if coalesce((p->>'saldos')::boolean, false) and coalesce((p->>'ceros')::boolean, true) then
    insert into inv_conteos_mes (mes, articulo_id, saldo_sistema)
    select v_mes, a.id, 0 from articulos a where a.tipo = 'CONTABLE' and not a.anulado and not (a.id = any(vistos))
    on conflict (mes, articulo_id) do update set saldo_sistema = 0 where inv_conteos_mes.saldo_sistema is distinct from 0;
  end if;
  -- Repuestos de las OT de ese mes: se recalculan con el costo nuevo (si el mes no está cerrado)
  if coalesce((p->>'costos')::boolean, false) and not exists (select 1 from inv_cierres where mes = v_mes and estado = 'CERRADO') then
    update ot_repuestos orp set costo_unitario = ac.costo
      from movimientos_inventario mv, articulos ar, articulos_costos ac
     where mv.id = orp.movimiento_id and ar.id = orp.articulo_id and ac.articulo_id = orp.articulo_id and ar.tipo = 'CONTABLE'
       and to_char(mv.fecha, 'YYYY-MM') = v_mes and not orp.anulado and orp.costo_unitario is distinct from ac.costo;
    get diagnostics v_recalc = row_count;
  end if;
  return jsonb_build_object('costos', n_cost, 'saldos', n_sal, 'nuevos', n_new, 'revisar', revisar, 'ot_recalculadas', v_recalc);
end $$;

-- Ajusta el kardex al conteo físico del mes (reemplaza los ajustes anteriores de ese mes).
create or replace function ajustar_kardex_mes(p_mes text, p_clave text) returns integer
language plpgsql security definer set search_path = public as $$
declare v_fin date := (to_date(p_mes || '-01', 'YYYY-MM-DD') + interval '1 month - 1 day')::date; r record; d numeric; n int := 0;
begin
  if not verificar_clave_aprobacion(p_clave) then raise exception 'Clave de aprobación incorrecta.'; end if;
  if exists (select 1 from inv_cierres where mes = p_mes and estado = 'CERRADO') then raise exception 'El mes % está CERRADO.', p_mes; end if;
  perform set_config('taller.ajuste', 'si', true);
  update movimientos_inventario set anulado = true, anulado_motivo = 'Reemplazado por un nuevo ajuste al físico de ' || p_mes
   where ajuste_mes = p_mes and not anulado;
  for r in select c.*, a.nombre from inv_conteos_mes c join articulos a on a.id = c.articulo_id where c.mes = p_mes and c.fisico is not null and not a.anulado loop
    d := round(r.fisico - _saldo_articulo(r.articulo_id, v_fin, p_mes), 3);
    continue when d = 0;
    insert into movimientos_inventario (fecha, articulo_id, entrada, salida, ot_referencia, ajuste_mes, ajuste, observacion, origen)
    values (v_fin, r.articulo_id, greatest(d, 0), greatest(-d, 0), 'AJUSTE CIERRE ' || p_mes, p_mes, 'CIERRE',
            'Ajuste por conteo físico cierre ' || p_mes || coalesce(' — ' || r.observacion, ''), 'manual');
    n := n + 1;
  end loop;
  return n;
end $$;

create or replace function cerrar_mes(p_mes text, p_clave text, p_resumen jsonb) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not verificar_clave_aprobacion(p_clave) then raise exception 'Clave de aprobación incorrecta.'; end if;
  insert into inv_cierres (mes, estado, fecha, por, resumen) values (p_mes, 'CERRADO', current_date, _nombre_usuario(), p_resumen)
  on conflict (mes) do update set estado = 'CERRADO', fecha = current_date, por = _nombre_usuario(), resumen = excluded.resumen;
end $$;

create or replace function reabrir_mes(p_mes text, p_clave text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not verificar_clave_aprobacion(p_clave) then raise exception 'Clave de aprobación incorrecta.'; end if;
  update inv_cierres set estado = 'ABIERTO', por = _nombre_usuario() where mes = p_mes;
end $$;

-- Las funciones de bodega de la OT no despachan en un mes cerrado (la salida lleva la fecha de hoy):
-- lo controla la regla de movimientos.

-- ------------------------------------------------- Km de Hunter
-- p: {dias:[{f:'2026-11-01', km:{'DP37':44,…}}], nuevos:[{codigo, placa, nombre}]}
create or replace function cargar_recorrido(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare d jsonb; n int := 0; v jsonb; v_tipo uuid; n_veh int := 0;
begin
  if not tiene_permiso('bodega') then raise exception 'Solo bodega carga los km de Hunter.'; end if;
  for v in select * from jsonb_array_elements(coalesce(p->'nuevos', '[]'::jsonb)) loop
    continue when exists (select 1 from vehiculos where clave_movil(codigo) = clave_movil(v->>'codigo'));
    select id into v_tipo from tipos_vehiculo where upper(v->>'codigo') like prefijo_codigo || '%' order by length(prefijo_codigo) desc limit 1;
    if v_tipo is null then select id into v_tipo from tipos_vehiculo where prefijo_codigo = 'DP'; end if;
    insert into vehiculos (codigo, placa, tipo_vehiculo_id, estado, estado_desde, nombre_hunter, observaciones)
    values (upper(v->>'codigo'), case when not exists (select 1 from vehiculos where placa = upper(v->>'placa')) then nullif(upper(v->>'placa'), '') end,
            v_tipo, 'activo', current_date, v->>'nombre', 'Agregado desde el reporte de Hunter');
    n_veh := n_veh + 1;
  end loop;
  for d in select * from jsonb_array_elements(coalesce(p->'dias', '[]'::jsonb)) loop
    insert into recorrido_hunter (fecha, km) values ((d->>'f')::date, coalesce(d->'km', '{}'::jsonb))
    on conflict (fecha) do update set km = recorrido_hunter.km || excluded.km;
    n := n + 1;
  end loop;
  return jsonb_build_object('dias', n, 'vehiculos', n_veh);
end $$;

-- ------------------------------------------------- Del kardex importado a las tablas
-- Pasa compras, herramientas, pérdidas, conteos, cierres, cambios, recorrido, planes y hojas de conteo
-- desde kardex_importado. Se llama al final de cada importación (y una vez al instalar este archivo).
create or replace function aplicar_kardex_importado(p_importacion uuid default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v jsonb;
begin
  perform set_config('taller.importando', 'si', true);

  insert into compras (id_kardex, fecha_solicitud, rubro, cantidad, destino, solicitante, obs_bodega, proveedor1, precio1, proveedor2, precio2,
                       proveedor3, precio3, estado, fecha_recibido, observacion, costo_aprox, gasto_aprox, kardex_registro, importacion_id, anulado, anulado_motivo)
  select k.id_kardex, _fecha(d->>'fsol'), coalesce(nullif(d->>'rubro', ''), '(sin rubro)'), _num(d->>'cant'), d->>'dp', d->>'solicitante', d->>'obsBod',
         d->>'p1', _num(d->>'pp1'), d->>'p2', _num(d->>'pp2'), d->>'p3', _num(d->>'pp3'), coalesce(nullif(d->>'status', ''), 'Pendiente'),
         _fecha(d->>'frec'), d->>'obs', _num(d->>'costo'), _num(d->>'gasto'), d->>'by', k.importacion_id, k.eliminado,
         case when k.eliminado then 'Eliminado en el kardex' end
    from kardex_importado k cross join lateral (select k.datos d) x where k.coleccion = 'compras' and (k.datos ? 'rubro' or k.eliminado)
     and (p_importacion is null or k.importacion_id = p_importacion)
  on conflict (id_kardex) do update set fecha_solicitud = excluded.fecha_solicitud, rubro = excluded.rubro, cantidad = excluded.cantidad,
    destino = excluded.destino, solicitante = excluded.solicitante, obs_bodega = excluded.obs_bodega, proveedor1 = excluded.proveedor1,
    precio1 = excluded.precio1, proveedor2 = excluded.proveedor2, precio2 = excluded.precio2, proveedor3 = excluded.proveedor3,
    precio3 = excluded.precio3, estado = excluded.estado, fecha_recibido = excluded.fecha_recibido, observacion = excluded.observacion,
    costo_aprox = excluded.costo_aprox, gasto_aprox = excluded.gasto_aprox, kardex_registro = excluded.kardex_registro,
    importacion_id = excluded.importacion_id, anulado = excluded.anulado, anulado_motivo = excluded.anulado_motivo;

  insert into herramientas_prestamos (id_kardex, fecha, herramienta, tecnico, estado, comentario, kardex_registro, importacion_id, anulado, anulado_motivo)
  select k.id_kardex, coalesce(_fecha(d->>'fecha'), current_date), coalesce(nullif(d->>'herr', ''), '(sin dato)'), coalesce(nullif(d->>'tecnico', ''), '(sin dato)'),
         coalesce(nullif(d->>'estado', ''), 'PENDIENTE'), d->>'coment', d->>'by', k.importacion_id, k.eliminado, case when k.eliminado then 'Eliminado en el kardex' end
    from kardex_importado k cross join lateral (select k.datos d) x where k.coleccion = 'herr' and (k.datos ? 'herr' or k.eliminado)
     and (p_importacion is null or k.importacion_id = p_importacion)
  on conflict (id_kardex) do update set fecha = excluded.fecha, herramienta = excluded.herramienta, tecnico = excluded.tecnico, estado = excluded.estado,
    comentario = excluded.comentario, kardex_registro = excluded.kardex_registro, importacion_id = excluded.importacion_id,
    anulado = excluded.anulado, anulado_motivo = excluded.anulado_motivo;

  insert into perdidas_insumos (id_kardex, fecha, unidad, solicitante, chofer, acta, correo, insumo, coordinador, importacion_id, anulado, anulado_motivo)
  select k.id_kardex, coalesce(_fecha(d->>'fecha'), current_date), d->>'unidad', d->>'solicitante', d->>'chofer', d->>'acta', d->>'correo',
         coalesce(nullif(d->>'insumo', ''), '(sin dato)'), d->>'coord', k.importacion_id, k.eliminado, case when k.eliminado then 'Eliminado en el kardex' end
    from kardex_importado k cross join lateral (select k.datos d) x where k.coleccion = 'perdidas' and (k.datos ? 'insumo' or k.eliminado)
     and (p_importacion is null or k.importacion_id = p_importacion)
  on conflict (id_kardex) do update set fecha = excluded.fecha, unidad = excluded.unidad, solicitante = excluded.solicitante, chofer = excluded.chofer,
    acta = excluded.acta, correo = excluded.correo, insumo = excluded.insumo, coordinador = excluded.coordinador,
    importacion_id = excluded.importacion_id, anulado = excluded.anulado, anulado_motivo = excluded.anulado_motivo;

  -- Conteos mensuales (saldo sistema, físico, criterio, observación)
  insert into inv_conteos_mes (id_kardex, mes, articulo_id, saldo_sistema, fisico, criterio, observacion, importacion_id)
  select k.id_kardex, d->>'mes', a.id, _num(d->>'sist'), _num(d->>'fis'), nullif(d->>'crit', ''), nullif(d->>'obs', ''), k.importacion_id
    from kardex_importado k cross join lateral (select k.datos d) x join articulos a on a.id_kardex = k.datos->>'itemId'
   where k.coleccion = 'conteos' and not k.eliminado and (d->>'mes') ~ '^\d{4}-\d{2}$' and (p_importacion is null or k.importacion_id = p_importacion)
  on conflict (mes, articulo_id) do update set id_kardex = excluded.id_kardex, saldo_sistema = excluded.saldo_sistema, fisico = excluded.fisico,
    criterio = excluded.criterio, observacion = excluded.observacion, importacion_id = excluded.importacion_id;

  insert into inv_cierres (mes, estado, fecha, por, resumen)
  select coalesce(d->>'mes', k.id_kardex), coalesce(nullif(d->>'estado', ''), 'CERRADO'), coalesce(_fecha(d->>'fecha'), current_date), d->>'by', d->'resumen'
    from kardex_importado k cross join lateral (select k.datos d) x
   where k.coleccion = 'cierres' and not k.eliminado and coalesce(d->>'mes', k.id_kardex) ~ '^\d{4}-\d{2}$' and (p_importacion is null or k.importacion_id = p_importacion)
  on conflict (mes) do update set estado = excluded.estado, fecha = excluded.fecha, por = excluded.por, resumen = excluded.resumen;

  insert into cambios_componentes (id_kardex, movil, sistema, fecha, km, detalle, nota, origen, estado, movimientos, kardex_registro, importacion_id, anulado, anulado_motivo)
  select k.id_kardex, upper(coalesce(nullif(d->>'movil', ''), '?')), coalesce(nullif(d->>'sis', ''), 'aceite'), _fecha(d->>'fecha'), _num(d->>'km'),
         nullif(d->>'det', ''), nullif(d->>'nota', ''), coalesce(nullif(d->>'origen', ''), 'Manual'), nullif(d->>'estado', ''),
         coalesce((select array_agg(m.id) from jsonb_array_elements_text(case when jsonb_typeof(d->'movIds') = 'array' then d->'movIds' else '[]'::jsonb end) mi
                     join movimientos_inventario m on m.id_kardex = mi), '{}'),
         d->>'by', k.importacion_id, k.eliminado, case when k.eliminado then 'Eliminado en el kardex' end
    from kardex_importado k cross join lateral (select k.datos d) x where k.coleccion = 'cambios' and (k.datos ? 'movil' or k.eliminado)
     and (p_importacion is null or k.importacion_id = p_importacion)
  on conflict (id_kardex) do update set movil = excluded.movil, sistema = excluded.sistema, fecha = excluded.fecha, km = excluded.km,
    detalle = excluded.detalle, nota = excluded.nota, origen = excluded.origen, estado = excluded.estado, movimientos = excluded.movimientos,
    kardex_registro = excluded.kardex_registro, importacion_id = excluded.importacion_id, anulado = excluded.anulado, anulado_motivo = excluded.anulado_motivo;

  insert into recorrido_hunter (fecha, km)
  select _fecha(coalesce(d->>'fecha', k.id_kardex)), coalesce(d->'km', '{}'::jsonb)
    from kardex_importado k cross join lateral (select k.datos d) x
   where k.coleccion = 'recorrido' and not k.eliminado and _fecha(coalesce(d->>'fecha', k.id_kardex)) is not null and jsonb_typeof(d->'km') = 'object'
     and (p_importacion is null or k.importacion_id = p_importacion)
  on conflict (fecha) do update set km = excluded.km;

  insert into planes_preventivos (semana, items, por)
  select _fecha(k.id_kardex), coalesce(d->'items', '[]'::jsonb), d->>'by'
    from kardex_importado k cross join lateral (select k.datos d) x
   where k.coleccion = 'planes' and not k.eliminado and _fecha(k.id_kardex) is not null and (p_importacion is null or k.importacion_id = p_importacion)
  on conflict (semana) where not anulado do update set items = excluded.items;

  insert into inv_tomas (id_kardex, fecha, nombre, responsable, estado, ciego, creado_por_texto, enviado_por, enviado_fecha, aprobado_por, aprobado_fecha, n_ajustes, importacion_id)
  select k.id_kardex, coalesce(_fecha(d->>'fecha'), current_date), coalesce(nullif(d->>'nombre', ''), 'Conteo'), d->>'resp',
         case when d->>'estado' in ('EN CONTEO','POR APROBAR','APROBADO','ANULADO') then d->>'estado' else 'EN CONTEO' end,
         coalesce((d->>'ciego')::boolean, true), d->>'creadoPor', d->>'enviadoPor', _fecha(d->>'enviado'), d->>'aprobadoPor',
         _fecha(d->>'aprobadoFecha'), _num(d->>'nAjustes')::int, k.importacion_id
    from kardex_importado k cross join lateral (select k.datos d) x where k.coleccion = 'tomas' and not k.eliminado and (p_importacion is null or k.importacion_id = p_importacion)
  on conflict (id_kardex) do update set fecha = excluded.fecha, nombre = excluded.nombre, responsable = excluded.responsable, estado = excluded.estado,
    ciego = excluded.ciego, enviado_por = excluded.enviado_por, enviado_fecha = excluded.enviado_fecha, aprobado_por = excluded.aprobado_por,
    aprobado_fecha = excluded.aprobado_fecha, n_ajustes = excluded.n_ajustes, importacion_id = excluded.importacion_id;

  insert into inv_toma_lineas (id_kardex, toma_id, articulo_id, fisico, calculado, fecha_conteo, contado_por, observacion, ajuste, movimiento_id, importacion_id)
  select k.id_kardex, t.id, a.id, _num(d->>'fis'), _num(d->>'calc'), _fecha(d->>'fechaConteo'), d->>'contadoPor', d->>'obs',
         case when d->>'ajuste' in ('AJUSTADO','RECHAZADO') then d->>'ajuste' end,
         (select m.id from movimientos_inventario m where m.id_kardex = d->>'movId'), k.importacion_id
    from kardex_importado k cross join lateral (select k.datos d) x
    join inv_tomas t on t.id_kardex = k.datos->>'tomaId' join articulos a on a.id_kardex = k.datos->>'itemId'
   where k.coleccion = 'tomaLineas' and not k.eliminado and (p_importacion is null or k.importacion_id = p_importacion)
  on conflict (toma_id, articulo_id) do update set id_kardex = excluded.id_kardex, fisico = excluded.fisico, calculado = excluded.calculado,
    fecha_conteo = excluded.fecha_conteo, contado_por = excluded.contado_por, observacion = excluded.observacion, ajuste = excluded.ajuste,
    movimiento_id = excluded.movimiento_id, importacion_id = excluded.importacion_id;

  -- Lo importado antes que ya no viene en el archivo queda anulado
  if p_importacion is not null then
    update compras set anulado = true, anulado_motivo = 'Ya no está en el archivo del kardex'
     where id_kardex is not null and not anulado and importacion_id is distinct from p_importacion;
    update herramientas_prestamos set anulado = true, anulado_motivo = 'Ya no está en el archivo del kardex'
     where id_kardex is not null and not anulado and importacion_id is distinct from p_importacion;
    update perdidas_insumos set anulado = true, anulado_motivo = 'Ya no está en el archivo del kardex'
     where id_kardex is not null and not anulado and importacion_id is distinct from p_importacion;
    update cambios_componentes set anulado = true, anulado_motivo = 'Ya no está en el archivo del kardex'
     where id_kardex is not null and not anulado and importacion_id is distinct from p_importacion;
  end if;

  -- Parámetros del pronóstico guardados en el kardex (listas.prev), si los hubiera
  select datos->'prev' into v from kardex_importado where coleccion = 'listas' and id_kardex = 'listas';
  if v is not null and jsonb_typeof(v) = 'object' then
    update parametros_preventivos set ventana_dias = coalesce(_num(v->>'ventana')::int, ventana_dias),
           tope_dias = coalesce(_num(v->>'tope')::int, tope_dias), proximo_dias = coalesce(_num(v->>'prox')::int, proximo_dias);
  end if;

  return jsonb_build_object(
    'compras', (select count(*) from compras where not anulado), 'herramientas', (select count(*) from herramientas_prestamos where not anulado),
    'perdidas', (select count(*) from perdidas_insumos where not anulado), 'conteos_mes', (select count(*) from inv_conteos_mes),
    'cambios', (select count(*) from cambios_componentes where not anulado), 'dias_hunter', (select count(*) from recorrido_hunter),
    'hojas_conteo', (select count(*) from inv_tomas));
end $$;

-- La importación llama a aplicar_kardex_importado al final.
do $$
declare src text;
begin
  select pg_get_functiondef('importar_kardex_finalizar(uuid,jsonb)'::regprocedure) into src;
  if position('aplicar_kardex_importado' in src) = 0 then  -- base con la versión anterior de 013
    src := replace(src, '  update importaciones_kardex
     set estado = case when v_n = v_ok then ''completa'' else ''con diferencias'' end,',
      '  v := v || jsonb_build_object(''kardex_3c'', aplicar_kardex_importado(p_importacion));
  update importaciones_kardex
     set estado = case when v_n = v_ok then ''completa'' else ''con diferencias'' end,');
    execute src;
  end if;
end $$;

-- Lo que ya estaba importado pasa ahora a sus tablas.
select aplicar_kardex_importado(null);

-- ------------------------------------------------- Vistas de apoyo
drop view if exists v_conteo_lineas;
create view v_conteo_lineas as
select l.id, l.toma_id, l.articulo_id, a.codigo, a.nombre, a.tipo, l.fisico,
       -- a ciegas: mientras se cuenta no se muestra el saldo del kardex
       case when t.ciego and t.estado = 'EN CONTEO' then null else l.calculado end as calculado,
       l.fecha_conteo, l.contado_por, l.observacion, l.ajuste, l.movimiento_id, t.estado as estado_toma, t.ciego,
       case when (select tiene_permiso('ver_costos')) and a.tipo = 'CONTABLE' then c.costo end as costo
  from inv_toma_lineas l join inv_tomas t on t.id = l.toma_id join articulos a on a.id = l.articulo_id
  left join articulos_costos c on c.articulo_id = a.id
 where (select tiene_permiso('bodega'));
grant select on v_conteo_lineas to authenticated;
-- Los saldos calculados de las líneas solo por la vista (respeta el conteo a ciegas)
revoke select on inv_toma_lineas from authenticated;

grant execute on function mes_cerrado(date), crear_toma(jsonb), agregar_linea_toma(uuid, uuid), registrar_conteo_toma(uuid, numeric, text),
      cambiar_estado_toma(uuid, text), aprobar_toma(uuid, text, uuid[]), cargar_saldos_sistema(jsonb), ajustar_kardex_mes(text, text),
      cerrar_mes(text, text, jsonb), reabrir_mes(text, text), cargar_recorrido(jsonb), autorizar_ajuste(text), corregir_ajuste(uuid, text, jsonb) to authenticated;
revoke execute on function crear_toma(jsonb), agregar_linea_toma(uuid, uuid), registrar_conteo_toma(uuid, numeric, text),
       cambiar_estado_toma(uuid, text), aprobar_toma(uuid, text, uuid[]), cargar_saldos_sistema(jsonb), ajustar_kardex_mes(text, text),
       cerrar_mes(text, text, jsonb), reabrir_mes(text, text), cargar_recorrido(jsonb), aplicar_kardex_importado(uuid),
       autorizar_ajuste(text), corregir_ajuste(uuid, text, jsonb) from public, anon;

-- ------------------------------------------------- Diccionario de datos
comment on table inv_tomas is 'Hojas de conteo (conteo cíclico): EN CONTEO → POR APROBAR → APROBADO (genera ajustes CONTEO) o ANULADO.';
comment on column inv_tomas.ciego is 'Sí = quien cuenta no ve el saldo del kardex.';
comment on table inv_toma_lineas is 'Artículos de una hoja de conteo: físico contado, saldo del kardex al contar y resultado del ajuste.';
comment on table inv_conteos_mes is 'Comparación mensual: saldo del sistema contable y conteo físico por artículo y mes.';
comment on table inv_cierres is 'Cierre de mes del kardex. CERRADO bloquea movimientos y conteos con fecha de ese mes.';
comment on table compras is 'Solicitudes de compra de bodega con hasta 3 proveedores y precios.';
comment on table herramientas_prestamos is 'Préstamos de herramientas a técnicos (PENDIENTE / RECIBIDO).';
comment on table perdidas_insumos is 'Registro de pérdida de insumos por unidad y chofer.';
comment on table cambios_componentes is 'Cambios de componentes registrados a mano o confirmados desde el kardex (aceite, caja, embrague, frenos, llantas, radiador, inyección, baterías). DESCARTADO = despacho que no era cambio.';
comment on table recorrido_hunter is 'Km recorridos por día y por móvil, del reporte de odómetro de Hunter. Clave del móvil como en el kardex (DP37, DC1…).';
comment on table planes_preventivos is 'Plan semanal de cambios (vencidos y próximos de la semana) guardado el lunes.';
comment on table parametros_preventivos is 'Parámetros del pronóstico: ventana para el promedio de km/día, tope (bajo uso) y aviso de próximo.';

notify pgrst, 'reload schema';
