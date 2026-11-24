set client_min_messages = warning;
-- =====================================================================
-- 013 · Fase 3a · Inventario (kardex de bodega en la base de datos)
--   - Artículos (contables / extracontables) con su costo aparte
--     (solo lo ve quien tiene el permiso "ver_costos").
--   - Saldo inicial 1-ago (bloqueado: solo lo escribe la importación).
--   - Movimientos (entradas y salidas). Saldo = inicial + entradas − salidas.
--   - Importación de inventario_datos.json por lotes, repetible: cada
--     registro se identifica por su id del kardex (I00001, M00001…).
--   - Las colecciones que se usan en la entrega 3c (compras, herramientas,
--     conteos, cambios, Hunter…) se guardan completas en kardex_importado
--     para no perder nada.
-- Se puede ejecutar más de una vez.
-- =====================================================================

-- ------------------------------------------------- Modo importación
-- Durante la importación no se llena la bitácora fila por fila (serían
-- decenas de miles); la importación queda registrada en importaciones_kardex.
-- También permite que un registro anulado vuelva a la vida si el kardex
-- lo trae vivo otra vez.
create or replace function importando() returns boolean
language sql stable as $$ select coalesce(current_setting('taller.importando', true), '') = 'si' $$;

create or replace function tg_auditoria() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_accion text;
begin
  if importando() then return null; end if;
  if tg_op = 'INSERT' then
    v_accion := 'crear';
  elsif to_jsonb(new) ? 'anulado' and (to_jsonb(new)->>'anulado')::boolean
        and not (to_jsonb(old)->>'anulado')::boolean then
    v_accion := 'anular';
  else
    v_accion := 'modificar';
  end if;
  insert into bitacora_auditoria (tabla, registro_id, accion, datos_antes, datos_despues, usuario_id)
  values (tg_table_name, (to_jsonb(new)->>'id')::uuid, v_accion,
          case when tg_op = 'UPDATE' then to_jsonb(old) end, to_jsonb(new), usuario_actual());
  return null;
end $$;

create or replace function tg_anulacion() returns trigger
language plpgsql as $$
begin
  if new.anulado and not old.anulado then
    new.anulado_en := now();
    new.anulado_por := usuario_actual();
  elsif old.anulado and not new.anulado then
    if not importando() then raise exception 'Un registro anulado no se puede reactivar.'; end if;
    new.anulado_en := null; new.anulado_por := null; new.anulado_motivo := null;
  end if;
  return new;
end $$;

-- Clave de un móvil igual que el kardex: DP0176 → DP176, "DC001-GBP1502" → DC1.
create or replace function clave_movil(p text) returns text
language plpgsql immutable as $$
declare t text; partes text[]; m text[];
begin
  t := regexp_replace(upper(trim(coalesce(p, ''))), '[^A-Z0-9-]', '', 'g');
  partes := array_remove(regexp_split_to_array(t, '-+'), '');
  if coalesce(array_length(partes, 1), 0) = 0 then return null; end if;
  m := regexp_match(partes[1], '^([A-Z]+)0*(\d+)$');
  if m is not null and partes[1] !~ '^[A-Z]{3}\d{3,4}$' then return m[1] || m[2]; end if;
  return array_to_string(partes, '');
end $$;

-- ------------------------------------------------- Tablas
create table if not exists importaciones_kardex (
  id               uuid primary key default gen_random_uuid(),
  archivo          text,
  guardado_kardex  timestamptz,
  guardado_por     text,
  estado           text not null default 'en curso' check (estado in ('en curso','completa','con diferencias')),
  resumen          jsonb not null default '{}'::jsonb,
  verificacion     jsonb,
  terminado_en     timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);

create table if not exists articulos (
  id                 uuid primary key default gen_random_uuid(),
  id_kardex          text unique,
  codigo             text,
  nombre             text not null,
  tipo               text not null check (tipo in ('CONTABLE','EXTRACONTABLE')),
  maximo             numeric(14,3),
  minimo             numeric(14,3),
  ubicacion          text,
  subcentro          text,
  origen             text,
  fecha_creacion     date,
  kardex_registro    text,
  kardex_modificado  timestamptz,
  importacion_id     uuid references importaciones_kardex(id),
  anulado            boolean not null default false,
  anulado_motivo     text,
  anulado_por        uuid references usuarios(id),
  anulado_en         timestamptz,
  creado_en          timestamptz not null default now(),
  creado_por         uuid references usuarios(id),
  actualizado_en     timestamptz,
  actualizado_por    uuid references usuarios(id)
);
create unique index if not exists articulos_codigo_unico on articulos (upper(codigo)) where codigo is not null and not anulado;
create index if not exists articulos_nombre on articulos (upper(nombre));

-- Costo del artículo aparte, para que solo lo vea quien tiene "ver_costos".
create table if not exists articulos_costos (
  articulo_id      uuid primary key references articulos(id),
  costo            numeric not null default 0 check (costo >= 0),
  costo_excel      numeric,
  costo_fuente     text,
  costo_revisar    text,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);

create table if not exists saldo_inicial (
  id                uuid primary key default gen_random_uuid(),
  id_kardex         text unique,
  articulo_id       uuid not null references articulos(id),
  codigo            text,
  nombre            text,
  tipo              text,
  saldo_sistema     numeric(14,3),
  conteo_fisico     numeric(14,3) not null default 0,
  observacion       text,
  costo             numeric,
  criterio          text,
  nota              text,
  fecha_creacion    date,
  conteo_steven     numeric(14,3),
  importacion_id    uuid references importaciones_kardex(id),
  anulado           boolean not null default false,
  anulado_motivo    text,
  anulado_por       uuid references usuarios(id),
  anulado_en        timestamptz,
  creado_en         timestamptz not null default now(),
  creado_por        uuid references usuarios(id),
  actualizado_en    timestamptz,
  actualizado_por   uuid references usuarios(id)
);
create index if not exists saldo_inicial_articulo on saldo_inicial (articulo_id);

create table if not exists movimientos_inventario (
  id                  uuid primary key default gen_random_uuid(),
  id_kardex           text unique,
  fecha               date not null,
  articulo_id         uuid not null references articulos(id),
  entrada             numeric(14,3) not null default 0 check (entrada >= 0),
  salida              numeric(14,3) not null default 0 check (salida >= 0),
  ot_referencia       text,
  orden_trabajo_id    uuid references ordenes_trabajo(id),
  movil               text,
  vehiculo_id         uuid references vehiculos(id),
  proveedor           text,
  factura             text,
  e2                  text,
  s3                  text,
  km                  numeric(14,3),
  llanta              text,
  motivo_llanta       text,
  kit_embrague        text,
  frenos              text,
  aceite              text,
  inyeccion           text,
  observacion         text,
  ajuste              text check (ajuste in ('CONTEO','CIERRE')),
  ajuste_toma         text,
  ajuste_mes          text,
  origen              text not null default 'manual' check (origen in ('kardex','manual','ot')),
  kardex_registro     text,
  kardex_modificado   timestamptz,
  importacion_id      uuid references importaciones_kardex(id),
  anulado             boolean not null default false,
  anulado_motivo      text,
  anulado_por         uuid references usuarios(id),
  anulado_en          timestamptz,
  creado_en           timestamptz not null default now(),
  creado_por          uuid references usuarios(id),
  actualizado_en      timestamptz,
  actualizado_por     uuid references usuarios(id),
  constraint movimientos_una_direccion check ((entrada > 0 and salida = 0) or (salida > 0 and entrada = 0) or origen = 'kardex')
);
create index if not exists movimientos_articulo on movimientos_inventario (articulo_id) where not anulado;
create index if not exists movimientos_fecha on movimientos_inventario (fecha desc);
create index if not exists movimientos_movil on movimientos_inventario (upper(movil));

-- Lo que llega del kardex y se trabaja en la entrega 3c, guardado completo.
create table if not exists kardex_importado (
  id               uuid primary key default gen_random_uuid(),
  coleccion        text not null,
  id_kardex        text not null,
  datos            jsonb not null,
  eliminado        boolean not null default false,
  importacion_id   uuid references importaciones_kardex(id),
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  unique (coleccion, id_kardex)
);

do $$ begin perform aplicar_reglas_comunes(); end $$;

-- ------------------------------------------------- Reglas de un movimiento
-- (Misma definición que en 014: así da igual el orden en que se vuelvan a ejecutar.)
create or replace function desde_ot() returns boolean
language sql stable as $$ select coalesce(current_setting('taller.desde_ot', true), '') = 'si' $$;

-- Solo si todavía no está instalada la versión final (015), para no pisarla al volver a ejecutar.
do $do$ begin if to_regclass('public.inv_cierres') is null then execute $fn$
create or replace function tg_movimiento_inventario() returns trigger
language plpgsql as $$
begin
  if importando() then return new; end if;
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
  if new.ajuste is not null and tg_op = 'INSERT' then
    raise exception 'Los ajustes de saldo solo los generan los conteos y el cierre de mes.';
  end if;
  if (select tipo from articulos where id = new.articulo_id) is null then
    raise exception 'El artículo no existe.';
  end if;
  new.movil := nullif(upper(trim(new.movil)), '');
  if new.vehiculo_id is null and new.movil is not null then
    select id into new.vehiculo_id from vehiculos where clave_movil(codigo) = clave_movil(new.movil) limit 1;
  end if;
  return new;
end $$
$fn$; end if; end $do$;
drop trigger if exists t3_movimiento on movimientos_inventario;
create trigger t3_movimiento before insert or update on movimientos_inventario
  for each row execute function tg_movimiento_inventario();

-- Un ajuste aprobado (conteo o cierre) solo se cambia con la clave.
create or replace function tg_articulo() returns trigger
language plpgsql as $$
begin
  new.nombre := upper(trim(new.nombre));
  new.codigo := nullif(upper(trim(new.codigo)), '');
  if new.nombre = '' then raise exception 'Falta el nombre del artículo.'; end if;
  return new;
end $$;
drop trigger if exists t3_articulo on articulos;
create trigger t3_articulo before insert or update on articulos
  for each row execute function tg_articulo();

-- Solo los contables tienen costo.
create or replace function tg_articulo_costo() returns trigger
language plpgsql as $$
begin
  if (select tipo from articulos where id = new.articulo_id) <> 'CONTABLE' then new.costo := 0; end if;
  return new;
end $$;
drop trigger if exists t3_costo on articulos_costos;
create trigger t3_costo before insert or update on articulos_costos
  for each row execute function tg_articulo_costo();

-- ------------------------------------------------- Permisos (RLS)
alter table importaciones_kardex enable row level security;
alter table articulos enable row level security;
alter table articulos_costos enable row level security;
alter table saldo_inicial enable row level security;
alter table movimientos_inventario enable row level security;
alter table kardex_importado enable row level security;

do $$
declare t text;
begin
  foreach t in array array['importaciones_kardex','articulos','articulos_costos','saldo_inicial','movimientos_inventario','kardex_importado'] loop
    execute format('drop policy if exists leer on %I', t);
    execute format('drop policy if exists crear on %I', t);
    execute format('drop policy if exists modificar on %I', t);
  end loop;
end $$;

-- Artículos y movimientos: los lee cualquier usuario activo (la OT los muestra);
-- los escribe bodega (rol bodega, permiso extra bodega) y el maestro.
create policy leer on articulos for select to authenticated using (rol_actual() is not null);
create policy crear on articulos for insert to authenticated with check (tiene_permiso('bodega'));
create policy modificar on articulos for update to authenticated using (tiene_permiso('bodega'));

create policy leer on movimientos_inventario for select to authenticated using (rol_actual() is not null);
create policy crear on movimientos_inventario for insert to authenticated with check (tiene_permiso('bodega'));
create policy modificar on movimientos_inventario for update to authenticated using (tiene_permiso('bodega'));

-- Costos: solo quien tiene ver_costos los lee; los cambia bodega con ver_costos.
create policy leer on articulos_costos for select to authenticated using (tiene_permiso('ver_costos'));
create policy crear on articulos_costos for insert to authenticated with check (tiene_permiso('bodega') and tiene_permiso('ver_costos'));
create policy modificar on articulos_costos for update to authenticated using (tiene_permiso('bodega') and tiene_permiso('ver_costos'));

-- Saldo inicial: bloqueado. Se lee por la vista v_saldo_inicial; nadie lo escribe a mano.
create policy leer on saldo_inicial for select to authenticated using (tiene_permiso('bodega'));

create policy leer on importaciones_kardex for select to authenticated using (tiene_permiso('bodega'));
create policy leer on kardex_importado for select to authenticated using (tiene_permiso('bodega'));

grant select, insert, update on articulos, articulos_costos, movimientos_inventario to authenticated;
revoke all on saldo_inicial, importaciones_kardex, kardex_importado from authenticated;
grant select on importaciones_kardex, kardex_importado to authenticated;
revoke delete, truncate on articulos, articulos_costos, movimientos_inventario from authenticated, anon;

-- ------------------------------------------------- Vistas
drop view if exists v_movimientos_inventario;
drop view if exists v_saldos_articulo;
drop view if exists v_saldo_inicial;
drop view if exists v_resumen_inventario;
drop view if exists v_movimientos_por_mes;
-- El kardex anota algunos km en miles (271.373): se guardan con 3 decimales, sin redondear.
alter table movimientos_inventario alter column km type numeric(14,3);

-- Saldo por artículo: conteo inicial + entradas − salidas (como el kardex).
create view v_saldos_articulo as
with ini as (
  select articulo_id, sum(conteo_fisico) as ini, string_agg(distinct nullif(observacion, ''), ' / ') as status
    from saldo_inicial where not anulado group by articulo_id
), mov as (
  select articulo_id, sum(entrada) as ent, sum(salida) as sal, max(fecha) as ult
    from movimientos_inventario where not anulado group by articulo_id
)
select a.id, a.id_kardex, a.codigo, a.nombre, a.tipo, a.maximo, a.minimo, a.ubicacion, a.subcentro, a.origen,
       a.fecha_creacion, a.anulado,
       coalesce(i.ini, 0) as saldo_inicial, coalesce(m.ent, 0) as entradas, coalesce(m.sal, 0) as salidas,
       round(coalesce(i.ini, 0) + coalesce(m.ent, 0) - coalesce(m.sal, 0), 3) as saldo,
       m.ult as ultimo_movimiento, i.status as status_codigo,
       case when round(coalesce(i.ini, 0) + coalesce(m.ent, 0) - coalesce(m.sal, 0), 3) < 0 then 'NEGATIVO'
            when round(coalesce(i.ini, 0) + coalesce(m.ent, 0) - coalesce(m.sal, 0), 3) = 0 then 'SIN STOCK'
            when a.minimo is not null and round(coalesce(i.ini, 0) + coalesce(m.ent, 0) - coalesce(m.sal, 0), 3) < a.minimo then 'BAJO MÍNIMO'
            else 'OK' end as estado,
       case when (select tiene_permiso('ver_costos')) and a.tipo = 'CONTABLE' then c.costo end as costo,
       case when (select tiene_permiso('ver_costos')) and a.tipo = 'CONTABLE'
            then round(round(coalesce(i.ini, 0) + coalesce(m.ent, 0) - coalesce(m.sal, 0), 3) * coalesce(c.costo, 0), 2) end as valor,
       case when (select tiene_permiso('ver_costos')) then c.costo_fuente end as costo_fuente,
       case when (select tiene_permiso('ver_costos')) then c.costo_revisar end as costo_revisar
  from articulos a
  left join ini i on i.articulo_id = a.id
  left join mov m on m.articulo_id = a.id
  left join articulos_costos c on c.articulo_id = a.id
 where (select rol_actual()) is not null;

create view v_saldo_inicial as
select s.id, s.id_kardex, s.articulo_id, s.codigo, s.nombre, s.tipo, s.saldo_sistema, s.conteo_fisico,
       round(s.conteo_fisico - coalesce(s.saldo_sistema, 0), 3) as diferencia,
       s.observacion, s.fecha_creacion,
       case when (select tiene_permiso('ver_costos')) then s.costo end as costo,
       case when (select tiene_permiso('ver_costos')) then round((s.conteo_fisico - coalesce(s.saldo_sistema, 0)) * coalesce(s.costo, 0), 2) end as valor_ajustar,
       s.criterio, s.nota, s.conteo_steven
  from saldo_inicial s
 where not s.anulado and (select tiene_permiso('bodega'));

create view v_movimientos_inventario as
select m.id, m.id_kardex, m.fecha, m.articulo_id, a.codigo, a.nombre as articulo, a.tipo,
       m.entrada, m.salida, m.ot_referencia, m.orden_trabajo_id, o.numero as ot_numero,
       m.movil, m.vehiculo_id, m.proveedor, m.factura, m.e2, m.s3, m.km, m.llanta, m.motivo_llanta,
       m.kit_embrague, m.frenos, m.aceite, m.inyeccion, m.observacion, m.ajuste, m.ajuste_toma, m.ajuste_mes,
       m.origen, coalesce(u.nombre_completo, m.kardex_registro) as registro,
       coalesce(m.actualizado_en, m.creado_en) as modificado_en, m.kardex_modificado,
       m.anulado, m.anulado_motivo, s.saldo as saldo_articulo,
       case when (select tiene_permiso('ver_costos')) and a.tipo = 'CONTABLE' then c.costo end as costo,
       case when (select tiene_permiso('ver_costos')) and a.tipo = 'CONTABLE' then round((m.entrada + m.salida) * coalesce(c.costo, 0), 2) end as valor
  from movimientos_inventario m
  join articulos a on a.id = m.articulo_id
  left join articulos_costos c on c.articulo_id = a.id
  left join ordenes_trabajo o on o.id = m.orden_trabajo_id
  left join usuarios u on u.id = coalesce(m.actualizado_por, m.creado_por) and m.origen <> 'kardex'
  left join (select q.articulo_id, round(sum(q.v), 3) as saldo
               from (select articulo_id, conteo_fisico as v from saldo_inicial where not anulado
                     union all
                     select articulo_id, entrada - salida from movimientos_inventario where not anulado) q
              group by q.articulo_id) s on s.articulo_id = m.articulo_id
 where (select rol_actual()) is not null;

-- Movimientos por mes (sin ajustes), para el Resumen.
create view v_movimientos_por_mes as
select to_char(m.fecha, 'YYYY-MM') as mes, count(*) as lineas,
       count(*) filter (where m.entrada > 0) as entradas, count(*) filter (where m.salida > 0) as salidas,
       case when (select tiene_permiso('ver_costos')) then
         round(sum(case when a.tipo = 'CONTABLE' then m.salida * coalesce(c.costo, 0) else 0 end), 2) end as valor_salidas
  from movimientos_inventario m
  join articulos a on a.id = m.articulo_id
  left join articulos_costos c on c.articulo_id = a.id
 where not m.anulado and m.ajuste is null and m.ajuste_mes is null and (select rol_actual()) is not null
 group by 1;

grant select on v_saldos_articulo, v_saldo_inicial, v_movimientos_inventario, v_movimientos_por_mes to authenticated;

-- ------------------------------------------------- Búsqueda de movimientos (pestaña Movimientos)
-- Filtros: desde, hasta, q (texto), movil, ot, registro, tipo, dir (E/S), s3 ('1' = salidas contables sin S3),
-- aj ('0' sin ajustes, '1' solo ajustes), articulo (uuid), anulados ('1' para verlos).
create or replace function buscar_movimientos(p jsonb, p_limite integer default 300) returns jsonb
language plpgsql stable set search_path = public as $$
declare v jsonb; q text := nullif(trim(p->>'q'), '');
begin
  with f as (
    select * from v_movimientos_inventario m
     where (coalesce(p->>'anulados', '') = '1' or not m.anulado)
       and (nullif(p->>'desde', '') is null or m.fecha >= (p->>'desde')::date)
       and (nullif(p->>'hasta', '') is null or m.fecha <= (p->>'hasta')::date)
       and (nullif(p->>'articulo', '') is null or m.articulo_id = (p->>'articulo')::uuid)
       and (nullif(p->>'tipo', '') is null or m.tipo = p->>'tipo')
       and (coalesce(p->>'dir', '') <> 'E' or m.entrada > 0)
       and (coalesce(p->>'dir', '') <> 'S' or m.salida > 0)
       and (coalesce(p->>'s3', '') <> '1' or (m.salida > 0 and m.tipo = 'CONTABLE' and coalesce(m.s3, '') = '' and m.ajuste is null and m.ajuste_mes is null))
       and (coalesce(p->>'aj', '') <> '1' or m.ajuste is not null or m.ajuste_mes is not null)
       and (coalesce(p->>'aj', '') <> '0' or (m.ajuste is null and m.ajuste_mes is null))
       and (nullif(p->>'movil', '') is null or m.movil ilike '%' || (p->>'movil') || '%')
       and (nullif(p->>'ot', '') is null or coalesce(m.ot_referencia, m.ot_numero, '') ilike '%' || (p->>'ot') || '%')
       and (nullif(p->>'registro', '') is null or m.registro = p->>'registro')
       and (q is null or concat_ws(' ', m.codigo, m.articulo, m.ot_referencia, m.ot_numero, m.movil, m.proveedor, m.factura, m.s3, m.e2, m.observacion, m.registro) ilike '%' || q || '%')
  )
  select jsonb_build_object(
    'total', (select count(*) from f),
    'entradas', (select coalesce(sum(entrada), 0) from f),
    'salidas', (select coalesce(sum(salida), 0) from f),
    'valor_salidas', case when tiene_permiso('ver_costos') then
        (select coalesce(sum(case when salida > 0 and ajuste is null and ajuste_mes is null then valor else 0 end), 0) from f) end,
    'filas', coalesce((select jsonb_agg(to_jsonb(x)) from (select * from f order by fecha desc, modificado_en desc, id_kardex desc nulls first limit p_limite) x), '[]'::jsonb))
  into v;
  return v;
end $$;

-- Opciones para los buscadores (móviles, proveedores, OT y quién registró).
create or replace function opciones_inventario() returns jsonb
language sql stable set search_path = public as $$
  select jsonb_build_object(
    'moviles', (select coalesce(jsonb_agg(x order by x), '[]') from (
                  select codigo as x from vehiculos union select distinct movil from movimientos_inventario where movil is not null and not anulado) z),
    'proveedores', (select coalesce(jsonb_agg(x order by x), '[]') from (select distinct proveedor as x from movimientos_inventario where coalesce(proveedor, '') <> '' and not anulado) z),
    'registros', (select coalesce(jsonb_agg(x order by x), '[]') from (select distinct registro as x from v_movimientos_inventario where registro is not null) z),
    'llantas', (select coalesce(jsonb_agg(x order by x), '[]') from (select distinct llanta as x from movimientos_inventario where coalesce(llanta, '') <> '' and not anulado) z))
  where rol_actual() is not null
$$;

grant execute on function buscar_movimientos(jsonb, integer), opciones_inventario() to authenticated;
revoke execute on function buscar_movimientos(jsonb, integer), opciones_inventario() from public, anon;

-- ------------------------------------------------- Importación
create or replace function importar_kardex_iniciar(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if not es_maestro() then raise exception 'Solo el maestro importa el kardex.'; end if;
  insert into importaciones_kardex (archivo, guardado_kardex, guardado_por, resumen)
  values (p->>'archivo', nullif(p->'meta'->>'guardado', '')::timestamptz, p->'meta'->>'guardadoPor',
          jsonb_build_object('meta', p->'meta'))
  returning id into v_id;
  return v_id;
end $$;

-- Recibe un lote de una colección del JSON y lo guarda (crea o actualiza
-- por id del kardex). Devuelve cuántas filas procesó.
create or replace function importar_kardex_lote(p_importacion uuid, p_coleccion text, p_filas jsonb) returns integer
language plpgsql security definer set search_path = public as $$
declare n integer := 0; r jsonb; v_art uuid; v_tipo uuid; v_est text; v_cod text;
begin
  if not es_maestro() then raise exception 'Solo el maestro importa el kardex.'; end if;
  if not exists (select 1 from importaciones_kardex where id = p_importacion and estado = 'en curso') then
    raise exception 'La importación no existe o ya terminó.';
  end if;
  perform set_config('taller.importando', 'si', true);

  if p_coleccion = 'items' then
    insert into articulos (id_kardex, codigo, nombre, tipo, maximo, minimo, ubicacion, subcentro, origen, fecha_creacion,
                           kardex_registro, kardex_modificado, importacion_id, anulado, anulado_motivo)
    select x->>'id', nullif(x->>'cod', ''), coalesce(nullif(x->>'art', ''), x->>'cod', x->>'id'),
           case when x->>'tipo' = 'CONTABLE' then 'CONTABLE' else 'EXTRACONTABLE' end,
           (x->>'max')::numeric, (x->>'min')::numeric, x->>'ubic', x->>'subcentro', x->>'origen',
           nullif(x->>'fcrea', '')::date, x->>'by', nullif(x->>'u', '')::timestamptz, p_importacion,
           coalesce((x->>'del')::boolean, false),
           case when coalesce((x->>'del')::boolean, false) then 'Eliminado en el kardex' end
      from jsonb_array_elements(p_filas) x
     where (x->>'art') is not null or coalesce((x->>'del')::boolean, false) = false
    on conflict (id_kardex) do update set
      codigo = excluded.codigo, nombre = excluded.nombre, tipo = excluded.tipo, maximo = excluded.maximo,
      minimo = excluded.minimo, ubicacion = excluded.ubicacion, subcentro = excluded.subcentro, origen = excluded.origen,
      fecha_creacion = excluded.fecha_creacion, kardex_registro = excluded.kardex_registro,
      kardex_modificado = excluded.kardex_modificado, importacion_id = excluded.importacion_id,
      anulado = excluded.anulado, anulado_motivo = excluded.anulado_motivo;
    -- Registros borrados en el kardex que solo traen {id, del}
    update articulos a set anulado = true, anulado_motivo = 'Eliminado en el kardex', importacion_id = p_importacion
      from jsonb_array_elements(p_filas) x
     where a.id_kardex = x->>'id' and coalesce((x->>'del')::boolean, false) and (x->>'art') is null;
    insert into articulos_costos (articulo_id, costo, costo_excel, costo_fuente, costo_revisar)
    select a.id, case when a.tipo = 'CONTABLE' then coalesce((x->>'costo')::numeric, 0) else 0 end,
           (x->>'costoExcel')::numeric, x->>'costoFuente', x->>'costoRevisar'
      from jsonb_array_elements(p_filas) x join articulos a on a.id_kardex = x->>'id'
     where (x->>'art') is not null
    on conflict (articulo_id) do update set costo = excluded.costo, costo_excel = excluded.costo_excel,
      costo_fuente = excluded.costo_fuente, costo_revisar = excluded.costo_revisar;
    get diagnostics n = row_count;

  elsif p_coleccion = 'inicial' then
    insert into saldo_inicial (id_kardex, articulo_id, codigo, nombre, tipo, saldo_sistema, conteo_fisico, observacion,
                               costo, criterio, nota, fecha_creacion, conteo_steven, importacion_id, anulado, anulado_motivo)
    select x->>'id', a.id, x->>'cod', x->>'art', x->>'tipo', (x->>'sist')::numeric, coalesce((x->>'fis')::numeric, 0),
           x->>'obs', (x->>'costo')::numeric, x->>'criterio', x->>'nota', nullif(x->>'fcrea', '')::date,
           (x->>'steven')::numeric, p_importacion, coalesce((x->>'del')::boolean, false),
           case when coalesce((x->>'del')::boolean, false) then 'Eliminado en el kardex' end
      from jsonb_array_elements(p_filas) x join articulos a on a.id_kardex = x->>'itemId'
    on conflict (id_kardex) do update set
      articulo_id = excluded.articulo_id, codigo = excluded.codigo, nombre = excluded.nombre, tipo = excluded.tipo,
      saldo_sistema = excluded.saldo_sistema, conteo_fisico = excluded.conteo_fisico, observacion = excluded.observacion,
      costo = excluded.costo, criterio = excluded.criterio, nota = excluded.nota, fecha_creacion = excluded.fecha_creacion,
      conteo_steven = excluded.conteo_steven, importacion_id = excluded.importacion_id,
      anulado = excluded.anulado, anulado_motivo = excluded.anulado_motivo;
    get diagnostics n = row_count;
    update saldo_inicial s set anulado = true, anulado_motivo = 'Eliminado en el kardex', importacion_id = p_importacion
      from jsonb_array_elements(p_filas) x
     where s.id_kardex = x->>'id' and coalesce((x->>'del')::boolean, false) and (x->>'itemId') is null;

  elsif p_coleccion = 'movs' then
    insert into movimientos_inventario (id_kardex, fecha, articulo_id, entrada, salida, ot_referencia, movil, vehiculo_id,
      proveedor, factura, e2, s3, km, llanta, motivo_llanta, kit_embrague, frenos, aceite, inyeccion, observacion,
      ajuste, ajuste_toma, ajuste_mes, origen, kardex_registro, kardex_modificado, importacion_id, anulado, anulado_motivo)
    with veh as materialized (select distinct on (clave_movil(codigo)) clave_movil(codigo) as k, id from vehiculos order by clave_movil(codigo), creado_en)
    select x->>'id', (x->>'fecha')::date, a.id, coalesce((x->>'ent')::numeric, 0), coalesce((x->>'sal')::numeric, 0),
           nullif(x->>'ot', ''), nullif(upper(trim(x->>'movil')), ''),
           veh.id,
           x->>'prov', x->>'fact', x->>'e2', x->>'s3',
           case when (x->>'km') ~ '^\s*-?[0-9]+([.,][0-9]+)?\s*$' then replace(trim(x->>'km'), ',', '.')::numeric end,
           x->>'llanta', x->>'motivo', x->>'kit', x->>'frenos', x->>'aceite', x->>'inyeccion',
           concat_ws(' · ', nullif(x->>'obs', ''),
                     case when (x->>'km') is not null and (x->>'km') !~ '^\s*-?[0-9]+([.,][0-9]+)?\s*$' then 'Km anotado: ' || (x->>'km') end),
           nullif(x->>'ajuste', ''), x->>'ajusteToma', x->>'ajusteMes', 'kardex', x->>'by',
           nullif(x->>'u', '')::timestamptz, p_importacion, coalesce((x->>'del')::boolean, false),
           case when coalesce((x->>'del')::boolean, false) then 'Eliminado en el kardex' end
      from jsonb_array_elements(p_filas) x join articulos a on a.id_kardex = x->>'itemId'
      left join veh on veh.k = clave_movil(x->>'movil')
    on conflict (id_kardex) do update set
      fecha = excluded.fecha, articulo_id = excluded.articulo_id, entrada = excluded.entrada, salida = excluded.salida,
      ot_referencia = excluded.ot_referencia, movil = excluded.movil, vehiculo_id = excluded.vehiculo_id,
      proveedor = excluded.proveedor, factura = excluded.factura, e2 = excluded.e2, s3 = excluded.s3, km = excluded.km,
      llanta = excluded.llanta, motivo_llanta = excluded.motivo_llanta, kit_embrague = excluded.kit_embrague,
      frenos = excluded.frenos, aceite = excluded.aceite, inyeccion = excluded.inyeccion, observacion = excluded.observacion,
      ajuste = excluded.ajuste, ajuste_toma = excluded.ajuste_toma, ajuste_mes = excluded.ajuste_mes,
      kardex_registro = excluded.kardex_registro, kardex_modificado = excluded.kardex_modificado,
      importacion_id = excluded.importacion_id, anulado = excluded.anulado, anulado_motivo = excluded.anulado_motivo;
    get diagnostics n = row_count;
    update movimientos_inventario m set anulado = true, anulado_motivo = 'Eliminado en el kardex', importacion_id = p_importacion
      from jsonb_array_elements(p_filas) x
     where m.id_kardex = x->>'id' and coalesce((x->>'del')::boolean, false) and (x->>'itemId') is null;

  elsif p_coleccion = 'flota' then
    -- La flota pasa a Maestros → Vehículos. Solo se crean las unidades que faltan;
    -- de las que ya existen se completa la placa si está vacía.
    for r in select * from jsonb_array_elements(p_filas) loop
      continue when coalesce((r->>'del')::boolean, false) or coalesce(r->>'codigo', '') = '';
      v_cod := upper(trim(r->>'codigo'));
      if exists (select 1 from vehiculos where clave_movil(codigo) = clave_movil(v_cod)) then
        update vehiculos set placa = upper(trim(r->>'placa'))
         where clave_movil(codigo) = clave_movil(v_cod) and placa is null and coalesce(r->>'placa', '') <> ''
           and not exists (select 1 from vehiculos w where w.placa = upper(trim(r->>'placa')));
        continue;
      end if;
      select id into v_tipo from tipos_vehiculo where v_cod like prefijo_codigo || '%' order by length(prefijo_codigo) desc limit 1;
      if v_tipo is null then
        select id into v_tipo from tipos_vehiculo
         where prefijo_codigo = case r->>'tipo' when 'Cabezal' then 'DC' when 'Montacarga' then 'MC' else 'DP' end;
      end if;
      v_est := case lower(coalesce(r->>'estado', 'activo')) when 'parado' then 'parado' when 'venta' then 'venta'
                    when 'tramite' then 'tramite' when 'trámite' then 'tramite' else 'activo' end;
      insert into vehiculos (codigo, placa, tipo_vehiculo_id, estado, estado_desde, observaciones)
      values (v_cod,
              case when coalesce(r->>'placa', '') <> '' and not exists (select 1 from vehiculos w where w.placa = upper(trim(r->>'placa')))
                   then upper(trim(r->>'placa')) end,
              v_tipo, v_est, current_date, 'Importado de la flota del kardex');
      n := n + 1;
    end loop;
    -- Los movimientos ya importados se enlazan con las unidades nuevas.
    update movimientos_inventario m set vehiculo_id = v.id
      from (select distinct on (clave_movil(codigo)) clave_movil(codigo) as k, id from vehiculos order by clave_movil(codigo), creado_en) v
     where m.vehiculo_id is null and m.movil is not null and v.k = clave_movil(m.movil);

  elsif p_coleccion = 'listas' then
    -- Las listas del kardex se suman a Maestros → Listas (sin repetir).
    insert into listas_valores (lista, valor, orden)
    select l.lista, v.valor, v.ord::int
      from (values ('motivoLlanta','motivo_llanta'), ('kitEmbrague','kit_embrague'), ('criterio','criterio'),
                   ('estadoCompra','estado_compra'), ('estadoHerr','estado_herramienta'),
                   ('frenos','frenos'), ('aceite','aceite'), ('inyeccion','inyeccion')) l(clave, lista)
      cross join lateral jsonb_array_elements_text(case when jsonb_typeof(p_filas->0->l.clave) = 'array' then p_filas->0->l.clave else '[]'::jsonb end)
           with ordinality v(valor, ord)
     where not exists (select 1 from listas_valores x where x.lista = l.lista and upper(x.valor) = upper(v.valor));
    get diagnostics n = row_count;
    insert into kardex_importado (coleccion, id_kardex, datos, importacion_id)
    values ('listas', 'listas', (p_filas->0) - 'pinHash' - 'recHash', p_importacion)
    on conflict (coleccion, id_kardex) do update set datos = excluded.datos, importacion_id = excluded.importacion_id, eliminado = false;

  elsif p_coleccion in ('compras','herr','perdidas','cierres','conteos','cambios','recorrido','planes','tomas','tomaLineas') then
    insert into kardex_importado (coleccion, id_kardex, datos, eliminado, importacion_id)
    select p_coleccion, x->>'id', x, coalesce((x->>'del')::boolean, false), p_importacion
      from jsonb_array_elements(p_filas) x where x->>'id' is not null
    on conflict (coleccion, id_kardex) do update set datos = excluded.datos, eliminado = excluded.eliminado,
      importacion_id = excluded.importacion_id;
    get diagnostics n = row_count;
  else
    raise exception 'Colección desconocida: %', p_coleccion;
  end if;

  update importaciones_kardex
     set resumen = jsonb_set(resumen, array['filas', p_coleccion],
                             to_jsonb(coalesce((resumen->'filas'->>p_coleccion)::int, 0) + n), true)
   where id = p_importacion and resumen ? 'filas';
  update importaciones_kardex
     set resumen = resumen || jsonb_build_object('filas', jsonb_build_object(p_coleccion, n))
   where id = p_importacion and not resumen ? 'filas';
  return n;
end $$;

-- Cierra la importación:
--  1) anula lo importado antes que ya no viene en el archivo,
--  2) compara el saldo de cada artículo calculado en el navegador con el
--     archivo (p_antes = {"I00001": 149.1, …}) contra el saldo de la base.
create or replace function importar_kardex_finalizar(p_importacion uuid, p_antes jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v jsonb; v_dif jsonb; v_n int; v_ok int;
begin
  if not es_maestro() then raise exception 'Solo el maestro importa el kardex.'; end if;
  perform set_config('taller.importando', 'si', true);
  update movimientos_inventario set anulado = true, anulado_motivo = 'Ya no está en el archivo del kardex'
   where origen = 'kardex' and not anulado and importacion_id is distinct from p_importacion;
  update saldo_inicial set anulado = true, anulado_motivo = 'Ya no está en el archivo del kardex'
   where not anulado and importacion_id is distinct from p_importacion;
  update articulos set anulado = true, anulado_motivo = 'Ya no está en el archivo del kardex'
   where id_kardex is not null and not anulado and importacion_id is distinct from p_importacion
     and not exists (select 1 from movimientos_inventario m where m.articulo_id = articulos.id and not m.anulado);
  update kardex_importado set eliminado = true
   where importacion_id is distinct from p_importacion and not eliminado;

  with antes as (
    select key as id_kardex, round(value::text::numeric, 3) as saldo from jsonb_each(p_antes)
  ), despues as (
    select a.id_kardex, a.codigo, a.nombre, a.tipo, round(coalesce(q.cant, 0), 3) as saldo
      from articulos a
      left join (select z.articulo_id, sum(z.cant) as cant
                   from (select articulo_id, conteo_fisico as cant from saldo_inicial where not anulado
                         union all
                         select articulo_id, entrada - salida from movimientos_inventario where not anulado) z
                  group by z.articulo_id) q on q.articulo_id = a.id
     where a.id_kardex is not null and not a.anulado
  ), cruce as (
    select coalesce(x.id_kardex, d.id_kardex) as id_kardex, d.codigo, d.nombre, d.tipo,
           x.saldo as antes, d.saldo as despues
      from antes x full join despues d on d.id_kardex = x.id_kardex
  )
  select count(*), count(*) filter (where antes is not distinct from despues),
         coalesce(jsonb_agg(jsonb_build_object('id', id_kardex, 'codigo', codigo, 'nombre', nombre, 'tipo', tipo,
                                               'antes', antes, 'despues', despues))
                  filter (where antes is distinct from despues), '[]'::jsonb)
    into v_n, v_ok, v_dif from cruce;

  v := jsonb_build_object('articulos', v_n, 'coinciden', v_ok, 'diferencias', v_dif,
         'conteos', jsonb_build_object(
           'articulos', (select count(*) from articulos where id_kardex is not null and not anulado),
           'contables', (select count(*) from articulos where id_kardex is not null and not anulado and tipo = 'CONTABLE'),
           'saldo_inicial', (select count(*) from saldo_inicial where not anulado),
           'movimientos', (select count(*) from movimientos_inventario where origen = 'kardex' and not anulado),
           'otras', (select jsonb_object_agg(coleccion, n) from (select coleccion, count(*) n from kardex_importado where not eliminado group by 1) z)));
  if to_regprocedure('aplicar_kardex_importado(uuid)') is not null then
    v := v || jsonb_build_object('kardex_3c', aplicar_kardex_importado(p_importacion));
  end if;
  update importaciones_kardex
     set estado = case when v_n = v_ok then 'completa' else 'con diferencias' end,
         verificacion = v, terminado_en = now()
   where id = p_importacion;
  return v;
end $$;

-- Saldos (con el mismo cálculo) para el reporte "antes / después" sin bajar todo.
grant execute on function importar_kardex_iniciar(jsonb), importar_kardex_lote(uuid,text,jsonb),
      importar_kardex_finalizar(uuid,jsonb), clave_movil(text) to authenticated;
revoke execute on function importar_kardex_iniciar(jsonb), importar_kardex_lote(uuid,text,jsonb),
       importar_kardex_finalizar(uuid,jsonb) from public, anon;

-- ------------------------------------------------- Diccionario de datos
comment on table articulos is 'Artículos de bodega (kardex). CONTABLE = tiene código en el sistema contable y costo; EXTRACONTABLE = solo control físico.';
comment on column articulos.id_kardex is 'Identificador del artículo en el kardex anterior (I00001…). Sirve para volver a importar sin duplicar.';
comment on table articulos_costos is 'Costo unitario (promedio del sistema contable) de cada artículo. Solo lo ven quienes tienen el permiso Ver costos.';
comment on table saldo_inicial is 'Conteo oficial del 1 de agosto de 2026: línea base del control. Bloqueado; solo lo escribe la importación.';
comment on table movimientos_inventario is 'Entradas y salidas de bodega. Saldo = saldo inicial + entradas − salidas. Nada se borra: se anula con motivo.';
comment on column movimientos_inventario.origen is 'kardex = importado del archivo anterior; manual = ingresado en Inventarios; ot = generado desde la OT (bodega).';
comment on column movimientos_inventario.ajuste is 'CONTEO o CIERRE: ajuste de saldo aprobado con clave.';
comment on table kardex_importado is 'Colecciones del kardex anterior guardadas completas (compras, herramientas, conteos, cambios, Hunter…) hasta que su pantalla esté construida.';
comment on table importaciones_kardex is 'Cada importación de inventario_datos.json, con su reporte de verificación de saldos.';

notify pgrst, 'reload schema';
