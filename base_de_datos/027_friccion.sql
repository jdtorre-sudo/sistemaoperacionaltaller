-- =====================================================================
-- 027 · Taller de fricción
-- Reconstrucción de piezas de frenos y embragues (zapatas, tambores, discos,
-- discos y platos de embrague). Cada pieza que entra es una orden FR:
--   recibida → en proceso → terminada → entregada (a la OT o a bodega) · o no reparable.
-- Los insumos (bandas, remaches, pegamento) salen de la bodega principal (kardex).
-- Lo que se entrega a bodega ENTRA al kardex como pieza reconstruida.
-- El técnico de fricción tiene sueldo fijo (no entra al pago por producción).
-- Se puede correr más de una vez.
-- =====================================================================

-- ------------------------------------------------- Especialidad, numeración y kardex
alter table tecnicos drop constraint if exists tecnicos_especialidad_check;
alter table tecnicos add constraint tecnicos_especialidad_check check (especialidad in ('mecanica','soldadura','ambas','friccion'));

alter table contadores_documento drop constraint if exists contadores_documento_tipo_documento_check;
alter table contadores_documento add constraint contadores_documento_tipo_documento_check check (tipo_documento in ('AR','AE','OT','SC','RC','GC','VC','RP','CV','RV','PP','FR'));

alter table movimientos_inventario drop constraint if exists movimientos_inventario_origen_check;
alter table movimientos_inventario add constraint movimientos_inventario_origen_check check (origen in ('kardex','manual','ot','compra','rescate','caja','transferencia','friccion'));
create or replace function tg_movimiento_compra() returns trigger
language plpgsql as $$
begin
  if importando() or _permitido('compra') or _permitido('rescate') or _permitido('caja') or _permitido('transferencia') or _permitido('friccion') then return new; end if;
  if tg_op = 'INSERT' and new.origen in ('compra','rescate','caja','transferencia','friccion') then raise exception 'Este movimiento se registra desde su módulo (Compras, Rescates, Caja chica, Bodega de soldadura o Taller de fricción).'; end if;
  if tg_op = 'UPDATE' and old.origen in ('compra','rescate','caja','transferencia','friccion') and (new.entrada, new.salida, new.articulo_id, new.fecha, new.anulado, new.origen) is distinct from (old.entrada, old.salida, old.articulo_id, old.fecha, old.anulado, old.origen) then
    raise exception 'Este movimiento viene de %: corríjalo desde ese módulo.', case old.origen when 'compra' then 'una compra' when 'rescate' then 'un rescate' when 'caja' then 'la caja chica' when 'friccion' then 'el taller de fricción' else 'la bodega de soldadura' end;
  end if;
  return new;
end $$;

-- El técnico de fricción tiene sueldo fijo: su esquema de nómina queda "sin bono".
create or replace function tg_tecnico_friccion() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.especialidad = 'friccion' and (tg_op = 'INSERT' or old.especialidad is distinct from 'friccion') then
    insert into tecnicos_nomina (tecnico_id, aplica_bono, observacion) values (new.id, false, 'Taller de fricción: sueldo fijo')
    on conflict (tecnico_id) do update set aplica_bono = false;
  end if;
  return new;
end $$;
drop trigger if exists t5_tecnico_friccion on tecnicos;
create trigger t5_tecnico_friccion after insert or update of especialidad on tecnicos for each row execute function tg_tecnico_friccion();

-- ------------------------------------------------- Catálogo de trabajos de fricción
create table if not exists friccion_trabajos (
  id                     uuid primary key default gen_random_uuid(),
  pieza                  text not null,
  nombre                 text not null,
  horas_estandar         numeric(6,2) check (horas_estandar is null or horas_estandar >= 0),
  precio_nuevo           numeric(12,2) check (precio_nuevo is null or precio_nuevo >= 0),
  articulo_reconstruido_id uuid references articulos(id),
  orden                  int not null default 0,
  activo                 boolean not null default true,
  creado_en              timestamptz not null default now(),
  creado_por             uuid references usuarios(id),
  actualizado_en         timestamptz,
  actualizado_por        uuid references usuarios(id)
);
create unique index if not exists friccion_trabajos_nombre on friccion_trabajos (upper(pieza), upper(nombre));
comment on table friccion_trabajos is 'Trabajos que hace el taller de fricción (pieza + trabajo).';
comment on column friccion_trabajos.precio_nuevo is 'Precio de referencia de la pieza NUEVA: sirve para calcular cuánto se ahorra reconstruyendo.';
comment on column friccion_trabajos.articulo_reconstruido_id is 'Artículo del kardex donde entra la pieza reconstruida cuando se entrega a bodega.';

insert into friccion_trabajos (pieza, nombre, horas_estandar, orden)
select * from (values
  ('ZAPATA DE FRENO', 'REMACHADO DE BANDA', 1.0, 1), ('ZAPATA DE FRENO', 'PEGADO DE BANDA', 1.0, 2),
  ('TAMBOR DE FRENO', 'RECTIFICADO', 1.5, 3), ('DISCO DE FRENO', 'RECTIFICADO', 1.0, 4),
  ('DISCO DE EMBRAGUE', 'FORRADO / RECONSTRUCCIÓN', 2.0, 5), ('PLATO DE EMBRAGUE (PRENSA)', 'RECONSTRUCCIÓN', 2.5, 6),
  ('VOLANTE', 'RECTIFICADO', 1.5, 7)) x(p, n, h, o)
 where not exists (select 1 from friccion_trabajos);

create or replace function tg_friccion_trabajo() returns trigger
language plpgsql as $$
begin
  new.pieza := upper(trim(new.pieza)); new.nombre := upper(trim(new.nombre));
  if new.pieza = '' or new.nombre = '' then raise exception 'Falta la pieza o el trabajo.'; end if;
  return new;
end $$;
drop trigger if exists t3_friccion_trabajo on friccion_trabajos;
create trigger t3_friccion_trabajo before insert or update on friccion_trabajos for each row execute function tg_friccion_trabajo();

-- ------------------------------------------------- Órdenes de fricción (FR)
create table if not exists friccion_ordenes (
  id                   uuid primary key default gen_random_uuid(),
  numero               text unique,
  fecha_recibido       date not null default ((now() at time zone 'America/Guayaquil')::date),
  trabajo_id           uuid not null references friccion_trabajos(id),
  cantidad             int not null default 1 check (cantidad > 0),
  descripcion          text,
  origen               text not null default 'bodega' check (origen in ('ot','bodega','otro')),
  orden_trabajo_id     uuid references ordenes_trabajo(id),
  vehiculo_id          uuid references vehiculos(id),
  tecnico_id           uuid references tecnicos(id),
  estado               text not null default 'recibido' check (estado in ('recibido','en_proceso','terminado','entregado','no_reparable')),
  iniciado_en          timestamptz,
  terminado_en         timestamptz,
  horas_reales         numeric(6,2) check (horas_reales is null or horas_reales >= 0),
  entregado_en         timestamptz,
  destino              text check (destino in ('ot','bodega')),
  articulo_destino_id  uuid references articulos(id),
  movimiento_entrada_id uuid references movimientos_inventario(id),
  motivo_no_reparable  text,
  observacion          text,
  anulado              boolean not null default false,
  anulado_motivo       text,
  anulado_por          uuid references usuarios(id),
  anulado_en           timestamptz,
  creado_en            timestamptz not null default now(),
  creado_por           uuid references usuarios(id),
  actualizado_en       timestamptz,
  actualizado_por      uuid references usuarios(id),
  check (origen <> 'ot' or orden_trabajo_id is not null),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create index if not exists friccion_ordenes_estado on friccion_ordenes (estado) where not anulado;
create index if not exists friccion_ordenes_ot on friccion_ordenes (orden_trabajo_id);
comment on table friccion_ordenes is 'Cada pieza (o lote de piezas iguales) que entra al taller de fricción para reconstruir.';

create table if not exists friccion_insumos (
  id               uuid primary key default gen_random_uuid(),
  orden_id         uuid not null references friccion_ordenes(id),
  articulo_id      uuid not null references articulos(id),
  cantidad         numeric(14,3) not null check (cantidad > 0),
  costo_unitario   numeric not null default 0,
  movimiento_id    uuid references movimientos_inventario(id),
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
create index if not exists friccion_insumos_orden on friccion_insumos (orden_id);
comment on table friccion_insumos is 'Insumos (bandas, remaches, pegamento…) que bodega principal despacha a una orden de fricción. Salen del kardex.';

do $$ begin perform aplicar_reglas_comunes(); end $$;

-- ------------------------------------------------- Permisos
create or replace function es_tecnico_friccion() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from tecnicos where id = tecnico_actual() and especialidad = 'friccion')
$$;
create or replace function ve_friccion() returns boolean
language sql stable security definer set search_path = public as $$ select es_jefe() or tiene_permiso('bodega') or tiene_permiso('compras') or es_tecnico_friccion() $$;
create or replace function opera_friccion() returns boolean
language sql stable security definer set search_path = public as $$ select es_jefe() or tiene_permiso('bodega') or es_tecnico_friccion() $$;
grant execute on function es_tecnico_friccion() to authenticated;
grant execute on function ve_friccion() to authenticated;
grant execute on function opera_friccion() to authenticated;

do $$
declare t text;
begin
  foreach t in array array['friccion_trabajos','friccion_ordenes','friccion_insumos'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists leer on %I', t);
    execute format('grant select on %I to authenticated', t);
    execute format('revoke insert, update, delete on %I from authenticated', t);
  end loop;
end $$;
create policy leer on friccion_trabajos for select to authenticated using ((select rol_actual()) is not null);
create policy leer on friccion_ordenes for select to authenticated using ((select ve_friccion()) or (select tiene_permiso('operar_ot')));
create policy leer on friccion_insumos for select to authenticated using ((select ve_friccion()));
drop policy if exists escribir on friccion_trabajos;
create policy escribir on friccion_trabajos for all to authenticated using ((select es_jefe())) with check ((select es_jefe()));
grant insert, update on friccion_trabajos to authenticated;

-- ------------------------------------------------- Funciones
-- p: { id?, trabajo_id, cantidad, descripcion, orden_trabajo_id?, vehiculo_id?, tecnico_id?, fecha_recibido?, observacion? }
create or replace function guardar_orden_friccion(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v friccion_ordenes; v_ot ordenes_trabajo; v_tec uuid;
begin
  if not (opera_friccion() or tiene_permiso('operar_ot')) then raise exception 'Las piezas al taller de fricción las envían los jefes, bodega o el técnico de fricción.'; end if;
  if not exists (select 1 from friccion_trabajos where id = nullif(p->>'trabajo_id', '')::uuid) then raise exception 'Elija la pieza y el trabajo.'; end if;
  if nullif(p->>'orden_trabajo_id', '') is not null then
    select * into v_ot from ordenes_trabajo where id = (p->>'orden_trabajo_id')::uuid and not anulado;
    if v_ot.id is null then raise exception 'OT no encontrada.'; end if;
  end if;
  v_tec := coalesce(nullif(p->>'tecnico_id', '')::uuid, case when es_tecnico_friccion() then tecnico_actual() end,
                    (select id from tecnicos where especialidad = 'friccion' and activo order by codigo limit 1));
  if nullif(p->>'id', '') is null then
    insert into friccion_ordenes (numero, fecha_recibido, trabajo_id, cantidad, descripcion, origen, orden_trabajo_id, vehiculo_id, tecnico_id, observacion)
    values (siguiente_numero('FR'), coalesce(nullif(p->>'fecha_recibido', '')::date, (now() at time zone 'America/Guayaquil')::date), (p->>'trabajo_id')::uuid,
            coalesce(nullif(p->>'cantidad', '')::int, 1), nullif(trim(p->>'descripcion'), ''), case when v_ot.id is not null then 'ot' else coalesce(nullif(p->>'origen', ''), 'bodega') end,
            v_ot.id, coalesce(v_ot.vehiculo_id, nullif(p->>'vehiculo_id', '')::uuid), v_tec, nullif(trim(p->>'observacion'), ''))
    returning * into v;
  else
    select * into v from friccion_ordenes where id = (p->>'id')::uuid and not anulado for update;
    if v.id is null then raise exception 'Orden no encontrada.'; end if;
    if v.estado in ('entregado','no_reparable') then raise exception 'La orden % ya está cerrada.', v.numero; end if;
    update friccion_ordenes set trabajo_id = (p->>'trabajo_id')::uuid, cantidad = coalesce(nullif(p->>'cantidad', '')::int, cantidad), descripcion = nullif(trim(p->>'descripcion'), ''),
           orden_trabajo_id = v_ot.id, origen = case when v_ot.id is not null then 'ot' else coalesce(nullif(p->>'origen', ''), case when origen = 'ot' then 'bodega' else origen end) end,
           vehiculo_id = coalesce(v_ot.vehiculo_id, nullif(p->>'vehiculo_id', '')::uuid), tecnico_id = v_tec, observacion = nullif(trim(p->>'observacion'), '')
     where id = v.id returning * into v;
  end if;
  return jsonb_build_object('id', v.id, 'numero', v.numero);
end $$;

-- p_accion: iniciar | terminar | no_reparable | entregar | reabrir.   p: { horas_reales?, motivo?, destino?, articulo_id?, observacion? }
create or replace function avanzar_friccion(p_id uuid, p_accion text, p jsonb default '{}'::jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v friccion_ordenes; v_art uuid; v_mov uuid; v_fecha date := (now() at time zone 'America/Guayaquil')::date;
begin
  select * into v from friccion_ordenes where id = p_id and not anulado for update;
  if v.id is null then raise exception 'Orden no encontrada.'; end if;
  if p_accion in ('iniciar','terminar','no_reparable') then
    if not opera_friccion() then raise exception 'Esto lo registra el técnico de fricción, bodega o los jefes.'; end if;
  end if;
  if p_accion = 'iniciar' then
    if v.estado <> 'recibido' then raise exception 'Solo se inicia una pieza recibida.'; end if;
    update friccion_ordenes set estado = 'en_proceso', iniciado_en = now(),
           tecnico_id = coalesce(tecnico_id, case when es_tecnico_friccion() then tecnico_actual() end) where id = v.id;
  elsif p_accion = 'terminar' then
    if v.estado not in ('recibido','en_proceso') then raise exception 'La pieza no está en proceso.'; end if;
    update friccion_ordenes set estado = 'terminado', iniciado_en = coalesce(iniciado_en, now()), terminado_en = now(), horas_reales = _num(p->>'horas_reales'),
           observacion = coalesce(nullif(trim(p->>'observacion'), ''), observacion) where id = v.id;
  elsif p_accion = 'no_reparable' then
    if v.estado not in ('recibido','en_proceso') then raise exception 'La pieza ya está terminada.'; end if;
    if coalesce(trim(p->>'motivo'), '') = '' then raise exception 'Escriba por qué no se puede reparar.'; end if;
    update friccion_ordenes set estado = 'no_reparable', terminado_en = now(), motivo_no_reparable = trim(p->>'motivo') where id = v.id;
  elsif p_accion = 'entregar' then
    if not (es_jefe() or tiene_permiso('bodega')) then raise exception 'La entrega la registra bodega o los jefes.'; end if;
    if v.estado <> 'terminado' then raise exception 'Solo se entrega una pieza terminada.'; end if;
    if coalesce(p->>'destino', '') = 'ot' then
      if v.orden_trabajo_id is null then raise exception 'Esta orden no tiene OT: entréguela a bodega.'; end if;
      update friccion_ordenes set estado = 'entregado', entregado_en = now(), destino = 'ot' where id = v.id;
    elsif coalesce(p->>'destino', '') = 'bodega' then
      v_art := coalesce(nullif(p->>'articulo_id', '')::uuid, (select articulo_reconstruido_id from friccion_trabajos where id = v.trabajo_id));
      if v_art is null or not exists (select 1 from articulos where id = v_art and not anulado) then
        raise exception 'Elija el artículo del kardex donde entra la pieza reconstruida (o póngalo en el catálogo de fricción).';
      end if;
      if mes_cerrado(v_fecha) then raise exception 'El mes está cerrado en el kardex.'; end if;
      perform set_config('taller.friccion', 'si', true);
      insert into movimientos_inventario (fecha, articulo_id, entrada, salida, ot_referencia, observacion, origen)
      values (v_fecha, v_art, v.cantidad, 0, v.numero, 'Pieza reconstruida en el taller de fricción ' || v.numero, 'friccion') returning id into v_mov;
      update friccion_ordenes set estado = 'entregado', entregado_en = now(), destino = 'bodega', articulo_destino_id = v_art, movimiento_entrada_id = v_mov where id = v.id;
    else
      raise exception 'Elija si se entrega a la OT o a bodega.';
    end if;
  elsif p_accion = 'reabrir' then
    if not es_jefe() then raise exception 'Reabrir lo hacen los jefes.'; end if;
    if v.estado = 'entregado' and v.destino = 'bodega' then raise exception 'Ya entró a bodega: no se puede reabrir.'; end if;
    if v.estado not in ('terminado','entregado','no_reparable') then raise exception 'La orden no está cerrada.'; end if;
    update friccion_ordenes set estado = 'en_proceso', terminado_en = null, entregado_en = null, destino = null, motivo_no_reparable = null where id = v.id;
  else
    raise exception 'Acción no válida.';
  end if;
  select * into v from friccion_ordenes where id = p_id;
  return jsonb_build_object('id', v.id, 'estado', v.estado);
end $$;

-- Bodega principal despacha insumos a una orden de fricción (sale del kardex). p: { orden_id, articulo_id, cantidad, observacion? }
create or replace function registrar_insumo_friccion(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v friccion_ordenes; v_art uuid := nullif(p->>'articulo_id', '')::uuid; v_c numeric := _num(p->>'cantidad'); v_saldo numeric; v_mov uuid; v_id uuid;
        v_fecha date := (now() at time zone 'America/Guayaquil')::date; v_movil text;
begin
  if not tiene_permiso('bodega') then raise exception 'Los insumos los despacha bodega principal.'; end if;
  select * into v from friccion_ordenes where id = nullif(p->>'orden_id', '')::uuid and not anulado;
  if v.id is null then raise exception 'Orden no encontrada.'; end if;
  if v.estado in ('entregado','no_reparable') then raise exception 'La orden % ya está cerrada.', v.numero; end if;
  if coalesce(v_c, 0) <= 0 then raise exception 'Escriba la cantidad.'; end if;
  select saldo into v_saldo from v_saldos_articulo where id = v_art;
  if v_saldo is null then raise exception 'Elija el artículo del kardex.'; end if;
  if v_saldo < v_c then raise exception 'Saldo insuficiente: hay % y se quiere despachar %.', v_saldo, v_c; end if;
  select codigo into v_movil from vehiculos where id = v.vehiculo_id;
  perform set_config('taller.friccion', 'si', true);
  insert into movimientos_inventario (fecha, articulo_id, entrada, salida, ot_referencia, movil, observacion, origen)
  values (v_fecha, v_art, 0, v_c, v.numero, v_movil, 'Taller de fricción ' || v.numero || coalesce(' · ' || nullif(trim(p->>'observacion'), ''), ''), 'friccion') returning id into v_mov;
  insert into friccion_insumos (orden_id, articulo_id, cantidad, costo_unitario, movimiento_id) values (v.id, v_art, v_c, _costo_kardex(v_art), v_mov) returning id into v_id;
  return jsonb_build_object('id', v_id, 'saldo', v_saldo - v_c);
end $$;

create or replace function anular_insumo_friccion(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare i friccion_insumos;
begin
  if not tiene_permiso('bodega') then raise exception 'Lo anula bodega principal (vuelve al kardex).'; end if;
  if coalesce(trim(p_motivo), '') = '' then raise exception 'Escriba el motivo.'; end if;
  select * into i from friccion_insumos where id = p_id and not anulado;
  if i.id is null then raise exception 'Insumo no encontrado.'; end if;
  perform set_config('taller.friccion', 'si', true);
  update movimientos_inventario set anulado = true, anulado_motivo = 'Fricción: ' || trim(p_motivo) where id = i.movimiento_id and not anulado;
  update friccion_insumos set anulado = true, anulado_motivo = trim(p_motivo) where id = i.id;
end $$;

create or replace function anular_orden_friccion(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare v friccion_ordenes; i record;
begin
  if not (es_jefe() or tiene_permiso('bodega')) then raise exception 'La orden la anulan bodega o los jefes.'; end if;
  if coalesce(trim(p_motivo), '') = '' then raise exception 'Escriba el motivo.'; end if;
  select * into v from friccion_ordenes where id = p_id and not anulado for update;
  if v.id is null then raise exception 'Orden no encontrada.'; end if;
  if v.movimiento_entrada_id is not null then raise exception 'La pieza ya entró a bodega: no se puede anular la orden.'; end if;
  perform set_config('taller.friccion', 'si', true);
  for i in select * from friccion_insumos where orden_id = v.id and not anulado loop
    update movimientos_inventario set anulado = true, anulado_motivo = 'Orden de fricción anulada: ' || trim(p_motivo) where id = i.movimiento_id and not anulado;
    update friccion_insumos set anulado = true, anulado_motivo = 'Orden anulada: ' || trim(p_motivo) where id = i.id;
  end loop;
  update friccion_ordenes set anulado = true, anulado_motivo = trim(p_motivo) where id = v.id;
end $$;

-- ------------------------------------------------- Vistas e indicadores
create or replace view v_friccion_ordenes as
select f.*, t.pieza, t.nombre as trabajo, t.horas_estandar, tc.codigo as tecnico_codigo, tc.nombres as tecnico,
       o.numero as ot_numero, ve.codigo as vehiculo, a.codigo as articulo_destino_codigo, a.nombre as articulo_destino,
       coalesce(f.terminado_en::date, (now() at time zone 'America/Guayaquil')::date) - f.fecha_recibido as dias,
       (select count(*) from friccion_insumos i where i.orden_id = f.id and not i.anulado) as insumos,
       case when (select tiene_permiso('ver_costos')) then (select round(coalesce(sum(i.cantidad * i.costo_unitario), 0), 2) from friccion_insumos i where i.orden_id = f.id and not i.anulado) end as costo_insumos,
       case when (select tiene_permiso('ver_costos')) then round(t.precio_nuevo * f.cantidad, 2) end as valor_nuevo,
       case when (select tiene_permiso('ver_costos')) and t.precio_nuevo is not null and f.estado = 'entregado'
            then round(t.precio_nuevo * f.cantidad - (select coalesce(sum(i.cantidad * i.costo_unitario), 0) from friccion_insumos i where i.orden_id = f.id and not i.anulado), 2) end as ahorro
  from friccion_ordenes f
  join friccion_trabajos t on t.id = f.trabajo_id
  left join tecnicos tc on tc.id = f.tecnico_id
  left join ordenes_trabajo o on o.id = f.orden_trabajo_id
  left join vehiculos ve on ve.id = f.vehiculo_id
  left join articulos a on a.id = f.articulo_destino_id
 where (select ve_friccion()) or (select tiene_permiso('operar_ot'));
grant select on v_friccion_ordenes to authenticated;

create or replace view v_friccion_insumos as
select i.id, i.orden_id, i.articulo_id, a.codigo, a.nombre, i.cantidad, i.movimiento_id, i.creado_en, u.nombre_completo as registrado_por, i.anulado,
       case when (select tiene_permiso('ver_costos')) then i.costo_unitario end as costo_unitario,
       case when (select tiene_permiso('ver_costos')) then round(i.cantidad * i.costo_unitario, 2) end as costo
  from friccion_insumos i join articulos a on a.id = i.articulo_id left join usuarios u on u.id = i.creado_por
 where (select ve_friccion());
grant select on v_friccion_insumos to authenticated;

create or replace function tablero_friccion(p_desde date, p_hasta date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb; v_costos boolean := tiene_permiso('ver_costos');
begin
  if not ve_friccion() then raise exception 'Sin acceso al taller de fricción.'; end if;
  with f as (
    select v.*, (select coalesce(sum(i.cantidad * i.costo_unitario), 0) from friccion_insumos i where i.orden_id = v.id and not i.anulado) as ci
      from friccion_ordenes v where not v.anulado
  ), per as (
    select f.*, t.pieza, t.nombre as trabajo, t.precio_nuevo, t.horas_estandar from f join friccion_trabajos t on t.id = f.trabajo_id
     where f.fecha_recibido between p_desde and p_hasta or (f.terminado_en at time zone 'America/Guayaquil')::date between p_desde and p_hasta
  ), term as (
    select * from per where estado in ('terminado','entregado') and (terminado_en at time zone 'America/Guayaquil')::date between p_desde and p_hasta
  )
  select jsonb_build_object(
    'recibidas', (select coalesce(sum(cantidad), 0) from per where fecha_recibido between p_desde and p_hasta),
    'terminadas', (select coalesce(sum(cantidad), 0) from term),
    'no_reparables', (select coalesce(sum(cantidad), 0) from per where estado = 'no_reparable' and (terminado_en at time zone 'America/Guayaquil')::date between p_desde and p_hasta),
    'pendientes', (select coalesce(sum(cantidad), 0) from f where estado in ('recibido','en_proceso')),
    'por_entregar', (select coalesce(sum(cantidad), 0) from f where estado = 'terminado'),
    'dias_promedio', (select round(avg((terminado_en at time zone 'America/Guayaquil')::date - fecha_recibido), 1) from term),
    'horas_estandar', (select round(coalesce(sum(horas_estandar * cantidad), 0), 2) from term),
    'horas_reales', (select round(sum(horas_reales), 2) from term),
    'costo_insumos', case when v_costos then (select round(coalesce(sum(ci), 0), 2) from term) end,
    'valor_nuevo', case when v_costos then (select round(coalesce(sum(precio_nuevo * cantidad), 0), 2) from term where precio_nuevo is not null) end,
    'ahorro', case when v_costos then (select round(coalesce(sum(precio_nuevo * cantidad - ci), 0), 2) from term where precio_nuevo is not null) end,
    'sin_precio', (select count(*) from term where precio_nuevo is null),
    'por_pieza', coalesce((select jsonb_agg(x order by x.piezas desc) from (
        select pieza, trabajo, sum(cantidad) as piezas, round(avg((terminado_en at time zone 'America/Guayaquil')::date - fecha_recibido), 1) as dias,
               case when v_costos then round(sum(ci), 2) end as costo, case when v_costos then round(sum(precio_nuevo * cantidad - ci), 2) end as ahorro
          from term group by pieza, trabajo) x), '[]'::jsonb),
    'por_mes', coalesce((select jsonb_agg(x order by x.mes) from (
        select to_char(terminado_en at time zone 'America/Guayaquil', 'YYYY-MM') as mes, sum(cantidad) as piezas from term group by 1) x), '[]'::jsonb),
    'no_reparables_motivos', coalesce((select jsonb_agg(x) from (
        select motivo_no_reparable as motivo, sum(cantidad) as piezas from per where estado = 'no_reparable' group by 1 order by 2 desc) x), '[]'::jsonb))
  into r;
  return r;
end $$;

-- ------------------------------------------------- Costo de la OT: suma lo que fricción gastó en insumos para esa OT
create or replace view v_ot_costos as
select o.id as orden_trabajo_id,
       coalesce(r.mec, 0) as repuestos_mecanica, round(coalesce(r.sol, 0) + coalesce(bs.v, 0), 2) as repuestos_soldadura,
       coalesce(te.mec, 0) as terceros_mecanica, coalesce(te.sol, 0) as terceros_soldadura,
       coalesce(mo.mec, 0) as mano_obra_mecanica, coalesce(mo.sol, 0) as mano_obra_soldadura,
       coalesce(mo.sin_tarifa, 0) as horas_sin_tarifa,
       round(coalesce(r.mec, 0) + coalesce(te.mec, 0) + coalesce(mo.mec, 0) + coalesce(fr.v, 0), 2) as total_mecanica,
       round(coalesce(r.sol, 0) + coalesce(bs.v, 0) + coalesce(te.sol, 0) + coalesce(mo.sol, 0), 2) as total_soldadura,
       round(coalesce(r.mec, 0) + coalesce(r.sol, 0) + coalesce(bs.v, 0) + coalesce(te.mec, 0) + coalesce(te.sol, 0) + coalesce(mo.mec, 0) + coalesce(mo.sol, 0) + coalesce(fr.v, 0), 2) as total,
       coalesce(fr.v, 0) as friccion
  from ordenes_trabajo o
  left join lateral (
    select round(sum(case when x.taller = 'mecanica' then x.v else 0 end), 2) as mec, round(sum(case when x.taller = 'soldadura' then x.v else 0 end), 2) as sol
      from (select rp.taller, (rp.cantidad - coalesce((select sum(d.cantidad) from ot_repuestos_devoluciones d where d.repuesto_id = rp.id and not d.anulado), 0))
                   * case when a.tipo = 'CONTABLE' then rp.costo_unitario else 0 end as v
              from ot_repuestos rp join articulos a on a.id = rp.articulo_id where rp.orden_trabajo_id = o.id and not rp.anulado) x) r on true
  left join lateral (select round(sum(m.cantidad * m.costo_unitario), 2) as v from bodega_soldadura m where m.orden_trabajo_id = o.id and m.tipo = 'consumo' and not m.anulado) bs on true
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
  left join lateral (select round(sum(i.cantidad * i.costo_unitario), 2) as v from friccion_insumos i join friccion_ordenes f on f.id = i.orden_id
                      where f.orden_trabajo_id = o.id and not f.anulado and not i.anulado) fr on true
 where (select tiene_permiso('ver_costos'));

do $$
declare f text;
begin
  foreach f in array array['guardar_orden_friccion(jsonb)','avanzar_friccion(uuid,text,jsonb)','registrar_insumo_friccion(jsonb)','anular_insumo_friccion(uuid,text)',
                           'anular_orden_friccion(uuid,text)','tablero_friccion(date,date)'] loop
    execute format('revoke all on function %s from public', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
