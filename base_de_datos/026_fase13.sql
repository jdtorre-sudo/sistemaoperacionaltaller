-- =====================================================================
-- 026 · Fase 13
--   1. Ficha técnica de mantenimiento (litros de aceite y filtros) por modelo,
--      con excepción por vehículo.
--   2. Análisis de compras: consumo, tendencia, cobertura, tiempo de entrega,
--      lo ya pedido, clasificación ABC, historial de precios y gasto.
--   3. Aplicar mínimo y máximo sugeridos al kardex.
-- Se puede correr más de una vez.
-- =====================================================================

-- Compras también puede LEER el kardex (para analizar lo que se consume).
create or replace function ve_kardex() returns boolean
language sql stable security definer set search_path = public as $$ select tiene_permiso('bodega') or tiene_permiso('compras') or rol_actual() = 'supervisor' $$;

insert into configuracion (clave, valor, tipo_dato, descripcion) values
 ('compras_meses_analisis', '6', 'numero', 'Análisis de compras: meses de consumo que se promedian (3, 6 o 12).'),
 ('compras_cobertura_dias', '30', 'numero', 'Análisis de compras: días de consumo que debe cubrir cada compra.'),
 ('compras_seguridad_dias', '7', 'numero', 'Análisis de compras: días de stock de seguridad (por si el proveedor se atrasa o sube el consumo).'),
 ('compras_dias_entrega', '7', 'numero', 'Análisis de compras: días de entrega cuando no hay historial del artículo.'),
 ('compras_horizonte_preventivo', '30', 'numero', 'Análisis de compras: días hacia adelante para calcular lo que piden los mantenimientos próximos.')
on conflict (clave) do nothing;

-- ------------------------------------------------- 1. Ficha técnica de mantenimiento
create table if not exists componentes_ficha (
  id               uuid primary key default gen_random_uuid(),
  nombre           text not null,
  tipo             text not null default 'filtro' check (tipo in ('liquido','filtro','otro')),
  unidad           text not null default 'UND',
  sistema          text check (sistema in ('aceite','caja','embrague','frenos','llantas','radiador','inyeccion','baterias')),
  orden            int not null default 0,
  activo           boolean not null default true,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);
create unique index if not exists componentes_ficha_nombre on componentes_ficha (upper(nombre));
comment on table componentes_ficha is 'Qué se registra en la ficha técnica (aceites, filtros…). sistema = con qué mantenimiento preventivo se cambia.';

insert into componentes_ficha (nombre, tipo, unidad, sistema, orden)
select * from (values
  ('ACEITE DE MOTOR','liquido','L','aceite',1), ('ACEITE DE CAJA','liquido','L','caja',2), ('ACEITE DE DIFERENCIAL','liquido','L','caja',3),
  ('ACEITE HIDRÁULICO','liquido','L',null,4), ('REFRIGERANTE','liquido','L',null,5),
  ('FILTRO DE ACEITE','filtro','UND','aceite',10), ('FILTRO DE COMBUSTIBLE PRIMARIO','filtro','UND','aceite',11), ('FILTRO DE COMBUSTIBLE SECUNDARIO','filtro','UND','aceite',12),
  ('FILTRO DE AIRE PRIMARIO','filtro','UND','aceite',13), ('FILTRO DE AIRE SECUNDARIO','filtro','UND','aceite',14), ('SEPARADOR DE AGUA','filtro','UND','aceite',15),
  ('FILTRO SECANTE','filtro','UND',null,16)) x(n, t, u, s, o)
 where not exists (select 1 from componentes_ficha);

create table if not exists fichas_mantenimiento (
  id               uuid primary key default gen_random_uuid(),
  marca            text not null,
  modelo           text not null,
  observacion      text,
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
create unique index if not exists fichas_mant_modelo on fichas_mantenimiento (marca, modelo) where not anulado;
comment on table fichas_mantenimiento is 'Ficha técnica por marca y modelo: la heredan todos los vehículos con esa marca y modelo.';

create table if not exists fichas_mantenimiento_items (
  id               uuid primary key default gen_random_uuid(),
  ficha_id         uuid references fichas_mantenimiento(id),
  vehiculo_id      uuid references vehiculos(id),
  componente_id    uuid not null references componentes_ficha(id),
  cantidad         numeric(10,2) check (cantidad is null or cantidad >= 0),
  especificacion   text,
  articulo_id      uuid references articulos(id),
  cantidad_articulo numeric(10,3) check (cantidad_articulo is null or cantidad_articulo >= 0),
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  check ((ficha_id is null) <> (vehiculo_id is null)),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create unique index if not exists fichas_items_modelo on fichas_mantenimiento_items (ficha_id, componente_id) where not anulado and ficha_id is not null;
create unique index if not exists fichas_items_vehiculo on fichas_mantenimiento_items (vehiculo_id, componente_id) where not anulado and vehiculo_id is not null;
alter table fichas_mantenimiento_items add column if not exists cantidad_articulo numeric(10,3);
comment on column fichas_mantenimiento_items.cantidad_articulo is 'Cuánto se saca del kardex en la unidad del artículo (ej. 18 L = 4,75 galones). Vacío = igual a cantidad.';
comment on table fichas_mantenimiento_items is 'Líquidos y filtros de una ficha (ficha_id) o la excepción de un vehículo (vehiculo_id). En la excepción, cantidad 0 = ese carro no lleva.';

create or replace function tg_ficha_mant() returns trigger
language plpgsql as $$
begin
  new.marca := upper(trim(new.marca)); new.modelo := upper(trim(new.modelo));
  if new.marca = '' or new.modelo = '' then raise exception 'Falta la marca o el modelo.'; end if;
  return new;
end $$;
drop trigger if exists t3_ficha_mant on fichas_mantenimiento;
create trigger t3_ficha_mant before insert or update on fichas_mantenimiento for each row execute function tg_ficha_mant();

create or replace function tg_componente_ficha() returns trigger
language plpgsql as $$
begin
  new.nombre := upper(trim(new.nombre)); new.unidad := upper(trim(coalesce(new.unidad, 'UND')));
  if new.nombre = '' then raise exception 'Falta el nombre.'; end if;
  return new;
end $$;
drop trigger if exists t3_componente_ficha on componentes_ficha;
create trigger t3_componente_ficha before insert or update on componentes_ficha for each row execute function tg_componente_ficha();

do $$ begin perform aplicar_reglas_comunes(); end $$;

create or replace function puede_fichas() returns boolean
language sql stable security definer set search_path = public as $$ select es_jefe() or tiene_permiso('bodega') or tiene_permiso('editar_catalogos') $$;
grant execute on function puede_fichas() to authenticated;

do $$
declare t text;
begin
  foreach t in array array['componentes_ficha','fichas_mantenimiento','fichas_mantenimiento_items'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists leer on %I', t);
    execute format('create policy leer on %I for select to authenticated using ((select rol_actual()) is not null)', t);
    execute format('grant select on %I to authenticated', t);
    execute format('revoke insert, update, delete on %I from authenticated', t);
  end loop;
end $$;
drop policy if exists escribir on componentes_ficha;
create policy escribir on componentes_ficha for all to authenticated using ((select es_gerencia())) with check ((select es_gerencia()));
grant insert, update on componentes_ficha to authenticated;

-- Ficha que le toca a cada vehículo: lo propio del vehículo y, si no, lo de su modelo.
create or replace view v_ficha_tecnica as
select v.id as vehiculo_id, v.codigo, v.placa, v.marca, v.modelo, f.id as ficha_id,
       c.id as componente_id, c.nombre as componente, c.tipo, c.unidad, c.sistema, c.orden,
       case when iv.id is not null then 'vehiculo' else 'modelo' end as origen,
       case when iv.id is not null then iv.cantidad else im.cantidad end as cantidad,
       case when iv.id is not null then iv.especificacion else im.especificacion end as especificacion,
       a.id as articulo_id, a.codigo as articulo_codigo, a.nombre as articulo_nombre,
       case when a.id is null then null else coalesce(case when iv.id is not null then iv.cantidad_articulo else im.cantidad_articulo end,
            case when iv.id is not null then iv.cantidad else im.cantidad end) end as cantidad_articulo
  from vehiculos v
  left join fichas_mantenimiento f on not f.anulado and f.marca = upper(trim(v.marca)) and f.modelo = upper(trim(v.modelo))
  cross join componentes_ficha c
  left join fichas_mantenimiento_items im on im.ficha_id = f.id and im.componente_id = c.id and not im.anulado
  left join fichas_mantenimiento_items iv on iv.vehiculo_id = v.id and iv.componente_id = c.id and not iv.anulado
  left join articulos a on a.id = case when iv.id is not null then iv.articulo_id else im.articulo_id end
 where c.activo and (iv.id is not null or im.id is not null)
   and (select rol_actual()) is not null;
grant select on v_ficha_tecnica to authenticated;

-- Modelos de la flota con cuántas unidades tienen y si ya tienen ficha.
create or replace view v_fichas_modelos as
with modelos as (
  select upper(trim(marca)) as marca, upper(trim(modelo)) as modelo, count(*) as unidades,
         string_agg(codigo, ', ' order by codigo) as codigos
    from vehiculos where coalesce(trim(marca), '') <> '' and coalesce(trim(modelo), '') <> '' and estado not in ('baja','inactivo')
   group by 1, 2
)
select coalesce(f.marca, m.marca) as marca, coalesce(f.modelo, m.modelo) as modelo, f.id as ficha_id, f.observacion,
       coalesce(m.unidades, 0) as unidades, m.codigos,
       (select count(*) from fichas_mantenimiento_items i where i.ficha_id = f.id and not i.anulado) as componentes,
       (select count(distinct i.vehiculo_id) from fichas_mantenimiento_items i join vehiculos v on v.id = i.vehiculo_id
         where not i.anulado and upper(trim(v.marca)) = coalesce(f.marca, m.marca) and upper(trim(v.modelo)) = coalesce(f.modelo, m.modelo)) as con_excepcion
  from modelos m
  full join (select * from fichas_mantenimiento where not anulado) f on f.marca = m.marca and f.modelo = m.modelo
 where (select rol_actual()) is not null;
grant select on v_fichas_modelos to authenticated;

create or replace function _componente_ficha(p_texto text) returns uuid
language sql stable security definer set search_path = public as $$
  select id from componentes_ficha where id::text = p_texto or upper(trim(nombre)) = upper(trim(p_texto)) limit 1
$$;

create or replace function _articulo_ficha(p jsonb) returns uuid
language plpgsql stable security definer set search_path = public as $$
declare v uuid;
begin
  if nullif(p->>'articulo_id', '') is not null then
    select id into v from articulos where id = (p->>'articulo_id')::uuid and not anulado;
    if v is null then raise exception 'El artículo del kardex no existe.'; end if;
    return v;
  end if;
  if nullif(trim(p->>'articulo_codigo'), '') is not null then
    select id into v from articulos where upper(codigo) = upper(trim(p->>'articulo_codigo')) and not anulado;
    if v is null then raise exception 'No hay un artículo del kardex con el código %.', trim(p->>'articulo_codigo'); end if;
  end if;
  return v;
end $$;

-- Guarda una línea de la ficha (o la quita si viene sin cantidad ni especificación).
create or replace function _poner_item_ficha(p_ficha uuid, p_vehiculo uuid, it jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare v_comp uuid := _componente_ficha(it->>'componente_id'); v_art uuid; v_cant numeric; v_cart numeric; v_esp text; v_id uuid;
begin
  if v_comp is null then v_comp := _componente_ficha(it->>'componente'); end if;
  if v_comp is null then raise exception 'No existe el componente "%".', coalesce(it->>'componente', it->>'componente_id'); end if;
  v_cant := _num(it->>'cantidad'); v_esp := nullif(trim(it->>'especificacion'), ''); v_art := _articulo_ficha(it);
  v_cart := case when v_art is null then null else _num(it->>'cantidad_articulo') end;
  if v_cant < 0 or v_cart < 0 then raise exception 'La cantidad no puede ser negativa.'; end if;
  select id into v_id from fichas_mantenimiento_items
   where not anulado and componente_id = v_comp and ((p_ficha is not null and ficha_id = p_ficha) or (p_vehiculo is not null and vehiculo_id = p_vehiculo));
  if coalesce((it->>'quitar')::boolean, false) or (v_cant is null and v_esp is null and v_art is null) then
    if v_id is not null then update fichas_mantenimiento_items set anulado = true, anulado_motivo = 'Quitado de la ficha' where id = v_id; end if;
    return 0;
  end if;
  if v_id is null then
    insert into fichas_mantenimiento_items (ficha_id, vehiculo_id, componente_id, cantidad, especificacion, articulo_id, cantidad_articulo)
    values (p_ficha, p_vehiculo, v_comp, v_cant, v_esp, v_art, v_cart);
  else
    update fichas_mantenimiento_items set cantidad = v_cant, especificacion = v_esp, articulo_id = v_art, cantidad_articulo = v_cart where id = v_id;
  end if;
  return 1;
end $$;

create or replace function guardar_ficha_mantenimiento(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v fichas_mantenimiento; it jsonb;
begin
  if not puede_fichas() then raise exception 'Las fichas técnicas las llenan bodega y los jefes.'; end if;
  if nullif(p->>'id', '') is not null then
    select * into v from fichas_mantenimiento where id = (p->>'id')::uuid and not anulado for update;
    if v.id is null then raise exception 'Ficha no encontrada.'; end if;
    update fichas_mantenimiento set observacion = nullif(trim(p->>'observacion'), '') where id = v.id;
  else
    select * into v from fichas_mantenimiento where not anulado and marca = upper(trim(p->>'marca')) and modelo = upper(trim(p->>'modelo'));
    if v.id is null then
      insert into fichas_mantenimiento (marca, modelo, observacion) values (p->>'marca', p->>'modelo', nullif(trim(p->>'observacion'), '')) returning * into v;
    elsif p ? 'observacion' then
      update fichas_mantenimiento set observacion = nullif(trim(p->>'observacion'), '') where id = v.id;
    end if;
  end if;
  for it in select * from jsonb_array_elements(coalesce(p->'items', '[]'::jsonb)) loop
    perform _poner_item_ficha(v.id, null, it);
  end loop;
  return v.id;
end $$;

create or replace function guardar_ficha_vehiculo(p jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare v_veh uuid; it jsonb; n int := 0;
begin
  if not puede_fichas() then raise exception 'Las fichas técnicas las llenan bodega y los jefes.'; end if;
  select id into v_veh from vehiculos where id = nullif(p->>'vehiculo_id', '')::uuid;
  if v_veh is null then raise exception 'Vehículo no encontrado.'; end if;
  for it in select * from jsonb_array_elements(coalesce(p->'items', '[]'::jsonb)) loop
    -- usar_modelo = quitar la excepción y volver a lo del modelo
    if coalesce((it->>'usar_modelo')::boolean, false) then it := it || '{"quitar":true}'::jsonb; end if;
    n := n + _poner_item_ficha(null, v_veh, it);
  end loop;
  return n;
end $$;

create or replace function anular_ficha_mantenimiento(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not puede_fichas() then raise exception 'Las fichas técnicas las llenan bodega y los jefes.'; end if;
  if coalesce(trim(p_motivo), '') = '' then raise exception 'Escriba el motivo.'; end if;
  update fichas_mantenimiento_items set anulado = true, anulado_motivo = 'Ficha anulada: ' || trim(p_motivo) where ficha_id = p_id and not anulado;
  update fichas_mantenimiento set anulado = true, anulado_motivo = trim(p_motivo) where id = p_id and not anulado;
end $$;

-- Carga desde la plantilla de Excel: una fila por marca + modelo + componente.
-- Las filas con error se saltan y se devuelven en "errores".
create or replace function cargar_fichas_mantenimiento(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare f jsonb; i int := 0; v_ficha uuid; n int := 0; fichas uuid[] := '{}'; errores jsonb := '[]'::jsonb;
begin
  if not puede_fichas() then raise exception 'Las fichas técnicas las llenan bodega y los jefes.'; end if;
  for f in select * from jsonb_array_elements(coalesce(p->'filas', '[]'::jsonb)) loop
    i := i + 1;
    begin
      if coalesce(trim(f->>'marca'), '') = '' or coalesce(trim(f->>'modelo'), '') = '' then raise exception 'Falta la marca o el modelo.'; end if;
      if _num(f->>'cantidad') is null and coalesce(trim(f->>'especificacion'), '') = '' and coalesce(trim(f->>'articulo_codigo'), '') = '' then continue; end if;
      v_ficha := guardar_ficha_mantenimiento(jsonb_build_object('marca', f->>'marca', 'modelo', f->>'modelo'));
      n := n + _poner_item_ficha(v_ficha, null, f);
      if not v_ficha = any(fichas) then fichas := fichas || v_ficha; end if;
    exception when others then
      errores := errores || jsonb_build_object('fila', coalesce((f->>'fila')::int, i), 'error', sqlerrm);
    end;
  end loop;
  return jsonb_build_object('fichas', coalesce(array_length(fichas, 1), 0), 'items', n, 'errores', errores);
end $$;

-- ------------------------------------------------- 2. Análisis de compras
create or replace function ve_analisis_compras() returns boolean
language sql stable security definer set search_path = public as $$ select tiene_permiso('compras') or tiene_permiso('bodega') or es_jefe() $$;
grant execute on function ve_analisis_compras() to authenticated;
create or replace function ve_precios_compra() returns boolean
language sql stable security definer set search_path = public as $$ select tiene_permiso('compras') or tiene_permiso('ver_costos') $$;

-- Datos por artículo. El cálculo de cuánto pedir se hace en la pantalla con estos datos
-- (para sumar lo que piden los mantenimientos próximos).
create or replace function analisis_compras(p jsonb default '{}'::jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_hoy date := (now() at time zone 'America/Guayaquil')::date;
  v_meses int := greatest(1, least(12, coalesce(_num(p->>'meses'), parametro_num('compras_meses_analisis', 6))::int));
  v_costos boolean := tiene_permiso('ver_costos'); v_precios boolean := ve_precios_compra();
  v_ent_global numeric; r jsonb;
begin
  if not ve_analisis_compras() then raise exception 'El análisis de compras es para compras, bodega y los jefes.'; end if;

  -- Tiempo de entrega promedio de todas las compras de artículos del último año (respaldo cuando el artículo no tiene historial).
  select round(avg(dias)) into v_ent_global from (
    select (select min(rc.fecha) from compras_recepciones rc where rc.solicitud_id = s.id and not rc.anulado) - s.fecha as dias
      from compras_solicitudes s
     where not s.anulado and s.fecha > v_hoy - 365
       and exists (select 1 from compras_lineas l where l.solicitud_id = s.id and l.articulo_id is not null and not l.anulado)) x
   where dias is not null and dias >= 0;

  with sal as (
    select articulo_id, fecha, salida from movimientos_inventario
     where not anulado and salida > 0 and ajuste is null and ajuste_mes is null and fecha > v_hoy - 365
  ), cons as (
    select articulo_id,
           sum(salida) filter (where fecha > v_hoy - 91) as c3,
           sum(salida) filter (where fecha > v_hoy - 182) as c6,
           sum(salida) as c12,
           sum(salida) filter (where fecha > v_hoy - 182 and fecha <= v_hoy - 91) as c3_ant,
           sum(salida) filter (where fecha > v_hoy - (v_meses * 365 / 12)) as cv,
           count(distinct date_trunc('month', fecha)) filter (where fecha > v_hoy - (v_meses * 365 / 12)) as meses_con,
           max(fecha) as ultima_salida
      from sal group by articulo_id
  ), ent as (
    select l.articulo_id, round(avg(x.dias)) as dias, count(*) as compras
      from compras_lineas l
      join compras_solicitudes s on s.id = l.solicitud_id and not s.anulado and s.fecha > v_hoy - 365
      cross join lateral (select min(rc.fecha) - s.fecha as dias from compras_recepciones rc
                           join compras_recepcion_items ri on ri.recepcion_id = rc.id and ri.linea_id = l.id
                          where not rc.anulado) x
     where not l.anulado and l.articulo_id is not null and x.dias is not null and x.dias >= 0
     group by l.articulo_id
  ), camino as (
    select l.articulo_id, sum(greatest(l.cantidad - coalesce((select sum(ri.cantidad) from compras_recepcion_items ri
                                 join compras_recepciones rc on rc.id = ri.recepcion_id and not rc.anulado where ri.linea_id = l.id), 0), 0)) as cantidad,
           string_agg(distinct s.numero, ', ') as solicitudes
      from compras_lineas l join compras_solicitudes s on s.id = l.solicitud_id
     where not l.anulado and not s.anulado and l.articulo_id is not null
       and s.estado in ('solicitado','cotizando','por_aprobar','aprobado','ordenado','recibido_parcial')
     group by l.articulo_id
  ), precio as (
    select distinct on (l.articulo_id) l.articulo_id, ci.precio_unitario as precio, pr.nombre as proveedor, c.fecha
      from compras_lineas l
      join compras_solicitudes s on s.id = l.solicitud_id and not s.anulado
      join compras_cotizaciones c on c.id = s.cotizacion_id and not c.anulado
      join compras_cotizacion_items ci on ci.cotizacion_id = c.id and ci.linea_id = l.id
      join proveedores pr on pr.id = c.proveedor_id
     where not l.anulado and l.articulo_id is not null
     order by l.articulo_id, c.fecha desc, c.creado_en desc
  ), base as (
    select a.id, a.codigo, a.nombre, a.tipo, lv.nombre as linea, sa.saldo, a.minimo, a.maximo,
           coalesce(c.c3, 0) as c3, coalesce(c.c6, 0) as c6, coalesce(c.c12, 0) as c12, coalesce(c.c3_ant, 0) as c3_ant,
           round(coalesce(c.cv, 0) / v_meses, 3) as mensual,
           round(coalesce(c.cv, 0) / (v_meses * 365.0 / 12), 4) as diario,
           coalesce(c.meses_con, 0) as meses_con_consumo, c.ultima_salida,
           e.dias as dias_entrega_articulo, e.compras as compras_12m,
           coalesce(ca.cantidad, 0) as en_camino, ca.solicitudes,
           coalesce(ac.costo, 0) as costo_int, pc.precio, pc.proveedor, pc.fecha as precio_fecha
      from articulos a
      join v_saldos_articulo sa on sa.id = a.id
      left join lineas_venta lv on lv.id = a.linea_venta_id
      left join cons c on c.articulo_id = a.id
      left join ent e on e.articulo_id = a.id
      left join camino ca on ca.articulo_id = a.id
      left join precio pc on pc.articulo_id = a.id
      left join articulos_costos ac on ac.articulo_id = a.id
     where not a.anulado and (coalesce(c.c12, 0) > 0 or a.minimo is not null or coalesce(ca.cantidad, 0) > 0)
  ), abc as (
    select b.*, b.c12 * greatest(b.costo_int, coalesce(b.precio, 0)) as valor12,
           sum(b.c12 * greatest(b.costo_int, coalesce(b.precio, 0))) over (order by b.c12 * greatest(b.costo_int, coalesce(b.precio, 0)) desc, b.id) as acumulado,
           sum(b.c12 * greatest(b.costo_int, coalesce(b.precio, 0))) over () as total
      from base b
  )
  select jsonb_build_object(
    'parametros', jsonb_build_object('meses', v_meses, 'cobertura_dias', parametro_num('compras_cobertura_dias', 30), 'seguridad_dias', parametro_num('compras_seguridad_dias', 7),
                                     'dias_entrega', parametro_num('compras_dias_entrega', 7), 'dias_entrega_promedio', v_ent_global,
                                     'horizonte_preventivo', parametro_num('compras_horizonte_preventivo', 30), 'costos', v_costos, 'precios', v_precios),
    'articulos', coalesce(jsonb_agg(jsonb_build_object(
      'id', id, 'codigo', codigo, 'nombre', nombre, 'tipo', tipo, 'linea', linea, 'saldo', saldo, 'minimo', minimo, 'maximo', maximo,
      'c3', c3, 'c6', c6, 'c12', c12, 'c3_ant', c3_ant, 'mensual', mensual, 'diario', diario,
      'tendencia', case when c3_ant > 0 then round((c3 - c3_ant) / c3_ant * 100) when c3 > 0 then 100 end,
      'meses_con_consumo', meses_con_consumo, 'ultima_salida', ultima_salida,
      'dias_entrega', coalesce(dias_entrega_articulo, v_ent_global, parametro_num('compras_dias_entrega', 7)),
      'dias_entrega_fuente', case when dias_entrega_articulo is not null then 'articulo' when v_ent_global is not null then 'promedio' else 'parametro' end,
      'compras_12m', coalesce(compras_12m, 0), 'en_camino', en_camino, 'solicitudes', solicitudes,
      'abc', case when valor12 <= 0 or total <= 0 then null when acumulado - valor12 < total * 0.8 then 'A' when acumulado - valor12 < total * 0.95 then 'B' else 'C' end,
      'costo', case when v_costos and tipo = 'CONTABLE' then costo_int end,
      'valor_12m', case when v_costos or v_precios then round(valor12, 2) end,
      'precio', case when v_precios then precio end, 'proveedor', case when v_precios then proveedor end, 'precio_fecha', case when v_precios then precio_fecha end
    ) order by nombre), '[]'::jsonb))
    into r from abc;
  return r;
end $$;

-- Todos los precios cotizados de un artículo (para ver quién vende más barato y si subió).
create or replace function historial_precios_articulo(p_articulo uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not ve_precios_compra() then raise exception 'Los precios los ven compras y quien tiene "ver costos".'; end if;
  return coalesce((select jsonb_agg(x order by x.fecha desc) from (
    select c.fecha, s.numero as solicitud, s.id as solicitud_id, pr.nombre as proveedor, ci.precio_unitario as precio, l.cantidad, l.unidad,
           (s.cotizacion_id = c.id) as elegida, c.plazo_entrega_dias
      from compras_lineas l
      join compras_solicitudes s on s.id = l.solicitud_id and not s.anulado
      join compras_cotizacion_items ci on ci.linea_id = l.id
      join compras_cotizaciones c on c.id = ci.cotizacion_id and not c.anulado
      join proveedores pr on pr.id = c.proveedor_id
     where l.articulo_id = p_articulo and not l.anulado) x), '[]'::jsonb);
end $$;

-- Gasto en compras aprobadas por mes, proveedor y línea (sin IVA).
create or replace function gasto_compras(p_desde date, p_hasta date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb;
begin
  if not ve_precios_compra() then raise exception 'El gasto lo ven compras y quien tiene "ver costos".'; end if;
  with l as (
    select to_char(coalesce(s.aprobado_en at time zone 'America/Guayaquil', s.fecha::timestamp), 'YYYY-MM') as mes,
           pr.nombre as proveedor, coalesce(lv.nombre, case when l.articulo_id is null then 'Sin artículo · ' || s.tipo else 'Sin línea' end) as linea,
           round(ci.precio_unitario * l.cantidad, 2) as monto, s.id as solicitud_id,
           (select min(rc.fecha) from compras_recepciones rc where rc.solicitud_id = s.id and not rc.anulado) - s.fecha as dias
      from compras_solicitudes s
      join compras_cotizaciones c on c.id = s.cotizacion_id and not c.anulado
      join proveedores pr on pr.id = c.proveedor_id
      join compras_lineas l on l.solicitud_id = s.id and not l.anulado
      join compras_cotizacion_items ci on ci.cotizacion_id = c.id and ci.linea_id = l.id
      left join articulos a on a.id = l.articulo_id
      left join lineas_venta lv on lv.id = a.linea_venta_id
     where not s.anulado and s.estado in ('aprobado','ordenado','recibido_parcial','recibido','facturado')
       and coalesce((s.aprobado_en at time zone 'America/Guayaquil')::date, s.fecha) between p_desde and p_hasta
  )
  select jsonb_build_object(
    'total', coalesce((select sum(monto) from l), 0),
    'compras', (select count(distinct solicitud_id) from l),
    'por_mes', coalesce((select jsonb_agg(x order by x.mes) from (select mes, sum(monto) as monto, count(distinct solicitud_id) as compras from l group by mes) x), '[]'::jsonb),
    'por_proveedor', coalesce((select jsonb_agg(x order by x.monto desc) from (
        select l1.proveedor, sum(l1.monto) as monto, count(distinct l1.solicitud_id) as compras,
               (select round(avg(q.dias)) from (select distinct l2.solicitud_id, l2.dias from l l2 where l2.proveedor = l1.proveedor and l2.dias >= 0) q) as dias_entrega
          from l l1 group by l1.proveedor) x), '[]'::jsonb),
    'por_linea', coalesce((select jsonb_agg(x order by x.monto desc) from (select linea, sum(monto) as monto, count(distinct solicitud_id) as compras from l group by linea) x), '[]'::jsonb))
  into r;
  return r;
end $$;

-- ------------------------------------------------- 3. Aplicar mínimo y máximo sugeridos
create or replace function aplicar_minmax(p jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare it jsonb; n int := 0; v_min numeric; v_max numeric;
begin
  if not (tiene_permiso('bodega') or es_gerencia()) then raise exception 'El mínimo y el máximo los cambian bodega, el gerente o el maestro.'; end if;
  for it in select * from jsonb_array_elements(coalesce(p->'items', '[]'::jsonb)) loop
    v_min := _num(it->>'minimo'); v_max := _num(it->>'maximo');
    if v_min is null or v_max is null or v_min < 0 or v_max < v_min then raise exception 'Mínimo y máximo no válidos para un artículo (el máximo debe ser mayor o igual al mínimo).'; end if;
    update articulos set minimo = v_min, maximo = v_max where id = (it->>'articulo_id')::uuid and not anulado
      and (minimo is distinct from v_min or maximo is distinct from v_max);
    if found then n := n + 1; end if;
  end loop;
  return n;
end $$;

do $$
declare f text;
begin
  foreach f in array array['guardar_ficha_mantenimiento(jsonb)','guardar_ficha_vehiculo(jsonb)','anular_ficha_mantenimiento(uuid,text)','cargar_fichas_mantenimiento(jsonb)',
                           'analisis_compras(jsonb)','historial_precios_articulo(uuid)','gasto_compras(date,date)','aplicar_minmax(jsonb)','ve_precios_compra()'] loop
    execute format('revoke all on function %s from public', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
  foreach f in array array['_componente_ficha(text)','_articulo_ficha(jsonb)','_poner_item_ficha(uuid,uuid,jsonb)'] loop
    execute format('revoke all on function %s from public', f);
  end loop;
end $$;
