set client_min_messages = warning;
-- =====================================================================
-- 101 · Bodega de soldadura con kardex propio
--   1. Rol «Bodeguero de soldadura» (permiso bodega_soldadura): lleva su bodega, pide compras
--      para ella y recibe lo comprado. No entra a la bodega matriz (Bodega · OT, Inventarios).
--   2. Kardex de soldadura: artículos con códigos propios (repuestos e insumos) y movimientos
--      (entradas y salidas) con costo promedio. Lo que bodega matriz transfiere entra como ingreso.
--   3. Salidas a OT (con trabajo y técnico) o de uso general, devoluciones desde la OT y a bodega
--      matriz, ingresos manuales y ajustes. Todo se anula con motivo: nada se borra.
--   4. Compras con bodega de destino: lo que se pide para soldadura entra a su kardex al recibirlo.
--   5. Lo que había en la bodega de soldadura anterior pasa como saldo inicial (con su costo).
-- Requiere el 100. No llama aplicar_reglas_comunes().
-- =====================================================================
do $$ begin
  if to_regprocedure('ingresar_reparado_ot(jsonb)') is null then raise exception 'Primero corra el script 100.'; end if;
end $$;

-- ------------------------------------------------- 1. Rol
alter table usuarios drop constraint if exists usuarios_rol_check;
alter table usuarios add constraint usuarios_rol_check check (rol in ('maestro','gerente','supervisor','bodega','tecnico','compras','controlista','proveedor',
  'lider_taller','ventas','coordinador_flota','operador_montacargas','supervisor_montacargas','jefe_montacargas','analista','solumar','bodega_soldadura'));
comment on column usuarios.rol is 'maestro | gerente (todo menos Maestros, usuarios y parámetros) | supervisor | bodega (bodega matriz) | tecnico | compras | controlista | proveedor | lider_taller | ventas | coordinador_flota (solo consulta) | operador_montacargas | supervisor_montacargas | jefe_montacargas | analista | solumar | bodega_soldadura (101: bodeguero de soldadura: su kardex, despachos a OT y compras para su bodega; no ve la bodega matriz).';

CREATE OR REPLACE FUNCTION public.tiene_permiso(p_permiso text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce((
    select u.rol = 'maestro'
        or p_permiso = any(u.permisos_extra)
        or (u.rol = 'gerente' and p_permiso in ('operar_ot','gestion_personal','actas','ver_costos','aprobar_cambios_bodega','ventas','cartera','bodega','compras','montacargas','lineas_ot','bodega_soldadura'))
        or (u.rol = 'supervisor' and p_permiso in ('operar_ot','gestion_personal','actas'))
        or (u.rol = 'lider_taller' and p_permiso in ('operar_ot'))
        or (u.rol = 'bodega' and p_permiso in ('bodega'))
        or (u.rol = 'bodega_soldadura' and p_permiso in ('bodega_soldadura'))
        or (u.rol = 'compras' and p_permiso in ('compras'))
        or (u.rol = 'controlista' and p_permiso in ('actas'))
        or (u.rol = 'ventas' and p_permiso in ('ventas','lineas_ot'))
        or (u.rol = 'jefe_montacargas' and p_permiso in ('operar_ot','montacargas'))
      from usuarios u where u.id = usuario_actual() and u.activo and u.rol <> 'proveedor'), false)
$function$;

-- ------------------------------------------------- 2. Kardex de soldadura
create table if not exists soldadura_articulos (
  id                  uuid primary key default gen_random_uuid(),
  codigo              text not null check (length(trim(codigo)) > 0),
  nombre              text not null check (length(trim(nombre)) > 1),
  tipo                text not null default 'INSUMO' check (tipo in ('REPUESTO','INSUMO','HERRAMIENTA')),
  unidad              text not null default 'UND',
  articulo_matriz_id  uuid references articulos(id),
  costo               numeric(14,4) not null default 0,
  minimo              numeric(14,3),
  inhabilitado        boolean not null default false,
  inhabilitado_motivo text,
  creado_en           timestamptz not null default now(),
  creado_por          uuid references usuarios(id) default usuario_actual(),
  actualizado_en      timestamptz,
  actualizado_por     uuid references usuarios(id),
  check (not inhabilitado or coalesce(length(trim(inhabilitado_motivo)), 0) > 0)
);
create unique index if not exists soldadura_articulos_codigo on soldadura_articulos (upper(trim(codigo)));
create unique index if not exists soldadura_articulos_matriz on soldadura_articulos (articulo_matriz_id) where articulo_matriz_id is not null;
comment on table soldadura_articulos is '101: artículos del kardex de la bodega de soldadura, con códigos propios. articulo_matriz_id = su par en el kardex de bodega matriz (para transferencias y devoluciones).';
comment on column soldadura_articulos.costo is 'Costo promedio ponderado: se recalcula con cada entrada que trae costo.';

create table if not exists soldadura_movimientos (
  id                    uuid primary key default gen_random_uuid(),
  fecha                 date not null default ((now() at time zone 'America/Guayaquil')::date),
  articulo_id           uuid not null references soldadura_articulos(id),
  entrada               numeric(14,3) not null default 0 check (entrada >= 0),
  salida                numeric(14,3) not null default 0 check (salida >= 0),
  origen                text not null check (origen in ('saldo_inicial','transferencia','compra','ingreso','ajuste','despacho_ot','consumo','devolucion_ot','devolucion_matriz','devolucion_proveedor')),
  costo_unitario        numeric(14,4),
  orden_trabajo_id      uuid references ordenes_trabajo(id),
  trabajo_id            uuid references ot_trabajos(id),
  tecnico_id            uuid references tecnicos(id),
  despacho_id           uuid references soldadura_movimientos(id),
  movimiento_matriz_id  uuid references movimientos_inventario(id),
  documento             text,
  proveedor             text,
  observacion           text,
  anulado               boolean not null default false,
  anulado_motivo        text,
  anulado_por           uuid references usuarios(id),
  anulado_en            timestamptz,
  creado_en             timestamptz not null default now(),
  creado_por            uuid references usuarios(id) default usuario_actual(),
  actualizado_en        timestamptz,
  actualizado_por       uuid references usuarios(id),
  check ((entrada > 0) <> (salida > 0)),
  check (origen in ('despacho_ot','devolucion_ot') or (orden_trabajo_id is null and trabajo_id is null)),
  check (not anulado or coalesce(length(trim(anulado_motivo)), 0) > 0)
);
create index if not exists soldadura_mov_art on soldadura_movimientos (articulo_id, fecha) where not anulado;
create index if not exists soldadura_mov_ot on soldadura_movimientos (orden_trabajo_id) where orden_trabajo_id is not null;
comment on table soldadura_movimientos is '101: kardex de la bodega de soldadura. Entradas: saldo inicial, transferencia de bodega matriz, compra, ingreso manual, ajuste, devolución desde una OT. Salidas: despacho a OT, consumo general, devolución a bodega matriz o al proveedor, ajuste.';
comment on column soldadura_movimientos.despacho_id is 'En una devolución desde la OT: el despacho que se devuelve (toma su costo).';
comment on column soldadura_movimientos.movimiento_matriz_id is 'Transferencia o devolución a bodega matriz: el movimiento en el kardex de bodega matriz.';

alter table compras_solicitudes add column if not exists bodega_destino text not null default 'matriz';
alter table compras_solicitudes drop constraint if exists compras_solicitudes_bodega_destino_check;
alter table compras_solicitudes add constraint compras_solicitudes_bodega_destino_check check (bodega_destino in ('matriz','soldadura'));
comment on column compras_solicitudes.bodega_destino is '101: bodega que recibe lo comprado: matriz (kardex principal) o soldadura (kardex de soldadura).';
alter table compras_lineas add column if not exists soldadura_articulo_id uuid references soldadura_articulos(id);
comment on column compras_lineas.soldadura_articulo_id is '101: artículo del kardex de soldadura (compras con bodega_destino = soldadura).';
alter table compras_recepcion_items add column if not exists soldadura_movimiento_id uuid references soldadura_movimientos(id);
alter table compras_devoluciones add column if not exists soldadura_movimiento_id uuid references soldadura_movimientos(id);

-- Auditoría, sin borrar y columnas comunes (como las demás tablas)
do $$ declare t text; begin
  foreach t in array array['soldadura_articulos','soldadura_movimientos'] loop
    execute format('drop trigger if exists t0_sin_borrar on %I', t);
    execute format('create trigger t0_sin_borrar before delete on %I for each row execute function tg_prohibir_borrado()', t);
    execute format('drop trigger if exists t1_columnas_comunes on %I', t);
    execute format('create trigger t1_columnas_comunes before insert or update on %I for each row execute function tg_columnas_comunes()', t);
    execute format('drop trigger if exists t9_auditoria on %I', t);
    execute format('create trigger t9_auditoria after insert or update on %I for each row execute function tg_auditoria()', t);
    execute format('alter table %I enable row level security', t);
    execute format('revoke insert, update, delete on %I from anon, authenticated', t);
  end loop;
end $$;
drop trigger if exists t2_anulacion on soldadura_movimientos;
create trigger t2_anulacion before update on soldadura_movimientos for each row execute function tg_anulacion();

-- Quién ve la bodega de soldadura
create or replace function ve_bodega_soldadura() returns boolean
language sql stable security definer set search_path = public as $$
  select tiene_permiso('bodega') or tiene_permiso('bodega_soldadura') or es_jefe() or taller_lider() = 'soldadura' $$;
-- Quién la opera (crear artículos, ingresos, ajustes)
create or replace function opera_bodega_soldadura() returns boolean
language sql stable security definer set search_path = public as $$ select tiene_permiso('bodega_soldadura') $$;

drop policy if exists leer on soldadura_articulos;
create policy leer on soldadura_articulos for select to authenticated using ((select ve_bodega_soldadura()));
drop policy if exists leer on soldadura_movimientos;
create policy leer on soldadura_movimientos for select to authenticated using ((select ve_bodega_soldadura()));
grant select on soldadura_articulos, soldadura_movimientos to authenticated;

create or replace function _sold_saldo(p_art uuid) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(sum(entrada - salida), 0) from soldadura_movimientos where articulo_id = p_art and not anulado $$;

-- Costo promedio ponderado: cada entrada con costo recalcula el costo del artículo
create or replace function tg_soldadura_costo() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_saldo numeric; v_costo numeric;
begin
  if new.entrada > 0 and new.costo_unitario is not null and not new.anulado and new.origen <> 'devolucion_ot' then
    select costo into v_costo from soldadura_articulos where id = new.articulo_id;
    v_saldo := greatest(_sold_saldo(new.articulo_id) - new.entrada, 0);
    update soldadura_articulos set costo = case when v_saldo + new.entrada > 0
      then round((v_saldo * coalesce(v_costo, 0) + new.entrada * new.costo_unitario) / (v_saldo + new.entrada), 4) else new.costo_unitario end
     where id = new.articulo_id;
  end if;
  return null;
end $$;
drop trigger if exists t5_costo on soldadura_movimientos;
create trigger t5_costo after insert on soldadura_movimientos for each row execute function tg_soldadura_costo();

-- Artículo inhabilitado: no recibe movimientos nuevos (salvo el saldo inicial)
create or replace function tg_soldadura_inhabilitado() returns trigger
language plpgsql as $$
begin
  if new.origen <> 'saldo_inicial' and exists (select 1 from soldadura_articulos where id = new.articulo_id and inhabilitado) then
    raise exception 'El artículo está inhabilitado en la bodega de soldadura.'; end if;
  return new;
end $$;
drop trigger if exists t2_inhabilitado on soldadura_movimientos;
create trigger t2_inhabilitado before insert on soldadura_movimientos for each row execute function tg_soldadura_inhabilitado();

-- «Bodega de soldadura» también como permiso extra (ej. un supervisor que cubre la bodega de soldadura)
do $$ declare d text; begin
  select pg_get_constraintdef(oid) into d from pg_constraint where conname = 'usuarios_permisos_extra_check' and conrelid = 'usuarios'::regclass;
  if d is not null and position('bodega_soldadura' in d) = 0 then
    execute 'alter table usuarios drop constraint usuarios_permisos_extra_check';
    execute 'alter table usuarios add constraint usuarios_permisos_extra_check ' || replace(d, 'ARRAY[', 'ARRAY[''bodega_soldadura''::text, ');
  end if;
end $$;

-- ------------------------------------------------- 3. Operaciones del kardex de soldadura
-- Crear o corregir un artículo. p: { id?, codigo, nombre, tipo, unidad, minimo?, articulo_matriz_id? }
create or replace function guardar_articulo_soldadura(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v soldadura_articulos; v_cod text := upper(trim(p->>'codigo')); v_mat uuid := nullif(p->>'articulo_matriz_id', '')::uuid;
begin
  if not (opera_bodega_soldadura() or es_jefe()) then raise exception 'Los artículos de la bodega de soldadura los crea el bodeguero de soldadura.'; end if;
  if coalesce(v_cod, '') = '' then raise exception 'Escriba el código del artículo.'; end if;
  if coalesce(length(trim(p->>'nombre')), 0) < 2 then raise exception 'Escriba el nombre del artículo.'; end if;
  if exists (select 1 from soldadura_articulos where upper(trim(codigo)) = v_cod and id is distinct from nullif(p->>'id', '')::uuid) then
    raise exception 'Ya existe un artículo de soldadura con el código %.', v_cod; end if;
  if v_mat is not null and exists (select 1 from soldadura_articulos where articulo_matriz_id = v_mat and id is distinct from nullif(p->>'id', '')::uuid) then
    raise exception 'Ese artículo de bodega matriz ya está ligado a otro artículo de soldadura.'; end if;
  if nullif(p->>'id', '') is null then
    insert into soldadura_articulos (codigo, nombre, tipo, unidad, minimo, articulo_matriz_id)
    values (v_cod, upper(trim(p->>'nombre')), coalesce(nullif(p->>'tipo', ''), 'INSUMO'), coalesce(nullif(trim(p->>'unidad'), ''), 'UND'), _num(p->>'minimo'), v_mat)
    returning * into v;
  else
    update soldadura_articulos set codigo = v_cod, nombre = upper(trim(p->>'nombre')), tipo = coalesce(nullif(p->>'tipo', ''), tipo),
           unidad = coalesce(nullif(trim(p->>'unidad'), ''), unidad), minimo = _num(p->>'minimo'), articulo_matriz_id = v_mat
     where id = (p->>'id')::uuid returning * into v;
    if v.id is null then raise exception 'Artículo no encontrado.'; end if;
  end if;
  return jsonb_build_object('id', v.id, 'codigo', v.codigo);
end $$;

-- Inhabilitar o volver a habilitar (con motivo)
create or replace function inhabilitar_articulo_soldadura(p_id uuid, p_inhabilitar boolean, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not (opera_bodega_soldadura() or es_jefe()) then raise exception 'Solo el bodeguero de soldadura o los jefes.'; end if;
  if p_inhabilitar and coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo.'; end if;
  update soldadura_articulos set inhabilitado = p_inhabilitar, inhabilitado_motivo = case when p_inhabilitar then trim(p_motivo) end where id = p_id;
end $$;

-- Busca (o crea) el artículo de soldadura ligado a uno de bodega matriz
create or replace function _sold_articulo_de_matriz(p_mat uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid; a articulos; v_cod text;
begin
  select id into v from soldadura_articulos where articulo_matriz_id = p_mat;
  if v is not null then return v; end if;
  select * into a from articulos where id = p_mat;
  if a.id is null then raise exception 'Artículo de bodega matriz no encontrado.'; end if;
  v_cod := upper(coalesce(nullif(trim(a.codigo), ''), 'S-' || left(a.id::text, 8)));
  if exists (select 1 from soldadura_articulos where upper(trim(codigo)) = v_cod) then v_cod := 'M-' || v_cod; end if;
  insert into soldadura_articulos (codigo, nombre, tipo, articulo_matriz_id) values (v_cod, a.nombre, 'INSUMO', a.id) returning id into v;
  return v;
end $$;

-- Bodega matriz → soldadura: sale del kardex matriz y ENTRA como ingreso al kardex de soldadura.
-- p: { articulo_id (matriz), cantidad, soldadura_articulo_id?, fecha?, observacion? }
create or replace function transferir_a_soldadura(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_art uuid := (p->>'articulo_id')::uuid; v_c numeric := _num(p->>'cantidad'); v_saldo numeric; v_mov uuid; v_id uuid; v_sart uuid;
        v_fecha date := coalesce(nullif(p->>'fecha', '')::date, (now() at time zone 'America/Guayaquil')::date);
begin
  if not tiene_permiso('bodega') then raise exception 'La transferencia la hace bodega matriz.'; end if;
  if coalesce(v_c, 0) <= 0 then raise exception 'Escriba la cantidad.'; end if;
  perform 1 from articulos where id = v_art for update;
  select saldo into v_saldo from v_saldos_articulo where id = v_art;
  if coalesce(v_saldo, 0) < v_c then raise exception 'Saldo insuficiente en bodega matriz: hay % y se quiere transferir %.', coalesce(v_saldo, 0), v_c; end if;
  if nullif(p->>'soldadura_articulo_id', '') is not null then
    v_sart := (p->>'soldadura_articulo_id')::uuid;
    update soldadura_articulos set articulo_matriz_id = v_art where id = v_sart and articulo_matriz_id is null;
    if not exists (select 1 from soldadura_articulos where id = v_sart and articulo_matriz_id = v_art) then
      raise exception 'Ese artículo de soldadura ya está ligado a otro artículo de bodega matriz.'; end if;
  else
    v_sart := _sold_articulo_de_matriz(v_art);
  end if;
  perform set_config('taller.transferencia', 'si', true);
  insert into movimientos_inventario (fecha, articulo_id, entrada, salida, observacion, origen)
  values (v_fecha, v_art, 0, v_c, 'Transferencia a bodega de soldadura' || coalesce(' · ' || nullif(trim(p->>'observacion'), ''), ''), 'transferencia') returning id into v_mov;
  insert into soldadura_movimientos (fecha, articulo_id, entrada, origen, costo_unitario, movimiento_matriz_id, observacion)
  values (v_fecha, v_sart, v_c, 'transferencia', _costo_kardex(v_art), v_mov, coalesce(nullif(trim(p->>'observacion'), ''), 'Transferencia de bodega matriz'))
  returning id into v_id;
  return jsonb_build_object('id', v_id, 'soldadura_articulo_id', v_sart, 'saldo_soldadura', _sold_saldo(v_sart), 'saldo_principal', v_saldo - v_c);
end $$;

-- Ingreso manual o ajuste. p: { articulo_id, tipo: ingreso|ajuste_entrada|ajuste_salida, cantidad, costo_unitario?, documento?, observacion, fecha? }
create or replace function ingresar_soldadura(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_art uuid := (p->>'articulo_id')::uuid; v_c numeric := _num(p->>'cantidad'); v_tipo text := coalesce(nullif(p->>'tipo', ''), 'ingreso'); v_id uuid;
        v_fecha date := coalesce(nullif(p->>'fecha', '')::date, (now() at time zone 'America/Guayaquil')::date);
begin
  if not (opera_bodega_soldadura() or es_jefe()) then raise exception 'Los ingresos y ajustes los registra el bodeguero de soldadura.'; end if;
  if v_tipo not in ('ingreso','ajuste_entrada','ajuste_salida') then raise exception 'Tipo de movimiento no válido.'; end if;
  if coalesce(v_c, 0) <= 0 then raise exception 'La cantidad debe ser mayor a 0.'; end if;
  if coalesce(length(trim(p->>'observacion')), 0) < 3 then raise exception 'Escriba de dónde viene o por qué se ajusta.'; end if;
  if v_fecha > (now() at time zone 'America/Guayaquil')::date then raise exception 'La fecha no puede ser futura.'; end if;
  perform 1 from soldadura_articulos where id = v_art for update;
  if not found then raise exception 'Artículo no encontrado.'; end if;
  if v_tipo = 'ajuste_salida' and _sold_saldo(v_art) < v_c then raise exception 'Hay % y se quiere sacar %.', _sold_saldo(v_art), v_c; end if;
  insert into soldadura_movimientos (fecha, articulo_id, entrada, salida, origen, costo_unitario, documento, observacion)
  values (v_fecha, v_art, case when v_tipo = 'ajuste_salida' then 0 else v_c end, case when v_tipo = 'ajuste_salida' then v_c else 0 end,
          case when v_tipo = 'ingreso' then 'ingreso' else 'ajuste' end,
          case when v_tipo = 'ajuste_salida' then (select costo from soldadura_articulos where id = v_art) else _num(p->>'costo_unitario') end,
          nullif(trim(p->>'documento'), ''), trim(p->>'observacion'))
  returning id into v_id;
  return jsonb_build_object('id', v_id, 'saldo', _sold_saldo(v_art));
end $$;

-- Salida: a una OT (con trabajo y técnico) o de uso general del taller.
-- p: { articulo_id, cantidad, orden_trabajo_id?, trabajo_id?, tecnico_id?, observacion?, fecha? }
create or replace function despachar_soldadura(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_art uuid := (p->>'articulo_id')::uuid; v_c numeric := _num(p->>'cantidad'); v_s numeric; v_ot ordenes_trabajo; v_tr ot_trabajos; v_id uuid;
        v_fecha date := coalesce(nullif(p->>'fecha', '')::date, (now() at time zone 'America/Guayaquil')::date);
begin
  if not (opera_bodega_soldadura() or taller_lider() = 'soldadura' or es_jefe()) then
    raise exception 'Las salidas de la bodega de soldadura las registra el bodeguero de soldadura, el líder de soldadura o el supervisor.'; end if;
  if coalesce(v_c, 0) <= 0 then raise exception 'La cantidad debe ser mayor a 0.'; end if;
  perform 1 from soldadura_articulos where id = v_art for update;
  if not found then raise exception 'Artículo no encontrado.'; end if;
  v_s := _sold_saldo(v_art);
  if v_s < v_c then raise exception 'Saldo insuficiente en la bodega de soldadura: hay % y se quiere sacar %.', v_s, v_c; end if;
  if nullif(p->>'orden_trabajo_id', '') is not null then
    select * into v_ot from ordenes_trabajo where id = (p->>'orden_trabajo_id')::uuid;
    if v_ot.id is null or v_ot.anulado or v_ot.estado = 'entregado' then raise exception 'La OT está cerrada o anulada.'; end if;
    if nullif(p->>'trabajo_id', '') is not null then
      select * into v_tr from ot_trabajos where id = (p->>'trabajo_id')::uuid and orden_trabajo_id = v_ot.id and not anulado;
      if v_tr.id is null then raise exception 'El trabajo no es de esa OT.'; end if;
    end if;
  elsif nullif(p->>'trabajo_id', '') is not null then raise exception 'Elija la OT del trabajo.';
  end if;
  insert into soldadura_movimientos (fecha, articulo_id, salida, origen, costo_unitario, orden_trabajo_id, trabajo_id, tecnico_id, observacion)
  values (v_fecha, v_art, v_c, case when v_ot.id is null then 'consumo' else 'despacho_ot' end, (select costo from soldadura_articulos where id = v_art),
          v_ot.id, v_tr.id, nullif(p->>'tecnico_id', '')::uuid, nullif(trim(p->>'observacion'), ''))
  returning id into v_id;
  return jsonb_build_object('id', v_id, 'saldo', v_s - v_c);
end $$;

-- Devolución desde la OT (lo que no se usó vuelve a la bodega de soldadura). p: { despacho_id, cantidad, observacion }
create or replace function devolver_soldadura_ot(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare d soldadura_movimientos; v_c numeric := _num(p->>'cantidad'); v_dev numeric; v_id uuid;
begin
  if not (opera_bodega_soldadura() or taller_lider() = 'soldadura' or es_jefe()) then raise exception 'La devolución la registra el bodeguero de soldadura.'; end if;
  select * into d from soldadura_movimientos where id = (p->>'despacho_id')::uuid and origen = 'despacho_ot' and not anulado for update;
  if d.id is null then raise exception 'Despacho no encontrado.'; end if;
  select coalesce(sum(entrada), 0) into v_dev from soldadura_movimientos where despacho_id = d.id and not anulado;
  if coalesce(v_c, 0) <= 0 then raise exception 'La cantidad debe ser mayor a 0.'; end if;
  if v_c > d.salida - v_dev then raise exception 'Se despacharon % y ya volvieron %: puede devolver hasta %.', d.salida, v_dev, d.salida - v_dev; end if;
  insert into soldadura_movimientos (articulo_id, entrada, origen, costo_unitario, orden_trabajo_id, trabajo_id, tecnico_id, despacho_id, observacion)
  values (d.articulo_id, v_c, 'devolucion_ot', d.costo_unitario, d.orden_trabajo_id, d.trabajo_id, d.tecnico_id, d.id, coalesce(nullif(trim(p->>'observacion'), ''), 'Devuelto de la OT'))
  returning id into v_id;
  return jsonb_build_object('id', v_id, 'saldo', _sold_saldo(d.articulo_id));
end $$;

-- Soldadura → bodega matriz (solo artículos ligados a uno de bodega matriz). p: { articulo_id, cantidad, observacion?, fecha? }
create or replace function devolver_soldadura_a_matriz(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a soldadura_articulos; v_c numeric := _num(p->>'cantidad'); v_mov uuid; v_id uuid;
        v_fecha date := coalesce(nullif(p->>'fecha', '')::date, (now() at time zone 'America/Guayaquil')::date);
begin
  if not (opera_bodega_soldadura() or tiene_permiso('bodega') or taller_lider() = 'soldadura' or es_jefe()) then raise exception 'No puede mover la bodega de soldadura.'; end if;
  select * into a from soldadura_articulos where id = (p->>'articulo_id')::uuid for update;
  if a.id is null then raise exception 'Artículo no encontrado.'; end if;
  if a.articulo_matriz_id is null then raise exception '«%» no existe en bodega matriz: no se puede devolver allá.', a.nombre; end if;
  if coalesce(v_c, 0) <= 0 then raise exception 'La cantidad debe ser mayor a 0.'; end if;
  if _sold_saldo(a.id) < v_c then raise exception 'En la bodega de soldadura hay % y se quiere devolver %.', _sold_saldo(a.id), v_c; end if;
  perform set_config('taller.transferencia', 'si', true);
  insert into movimientos_inventario (fecha, articulo_id, entrada, salida, observacion, origen)
  values (v_fecha, a.articulo_matriz_id, v_c, 0, 'Devolución de bodega de soldadura' || coalesce(' · ' || nullif(trim(p->>'observacion'), ''), ''), 'transferencia') returning id into v_mov;
  insert into soldadura_movimientos (fecha, articulo_id, salida, origen, costo_unitario, movimiento_matriz_id, observacion)
  values (v_fecha, a.id, v_c, 'devolucion_matriz', a.costo, v_mov, coalesce(nullif(trim(p->>'observacion'), ''), 'Devuelto a bodega matriz'))
  returning id into v_id;
  return jsonb_build_object('id', v_id, 'saldo', _sold_saldo(a.id));
end $$;

-- Anular un movimiento (con motivo). Lo de compras se anula desde la recepción de la compra.
create or replace function anular_movimiento_soldadura(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare m soldadura_movimientos;
begin
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo.'; end if;
  select * into m from soldadura_movimientos where id = p_id and not anulado for update;
  if m.id is null then raise exception 'Movimiento no encontrado o ya anulado.'; end if;
  if m.origen in ('compra','devolucion_proveedor') then raise exception 'Viene de una compra: corríjalo en Compras (anular la recepción o la devolución).'; end if;
  if m.origen = 'saldo_inicial' and not es_maestro() then raise exception 'El saldo inicial solo lo anula el maestro.'; end if;
  if m.origen = 'transferencia' then
    if not (tiene_permiso('bodega') or opera_bodega_soldadura() or es_jefe()) then raise exception 'No puede anular esta transferencia.'; end if;
  elsif not (opera_bodega_soldadura() or es_jefe() or (taller_lider() = 'soldadura' and m.origen in ('despacho_ot','consumo','devolucion_ot'))) then
    raise exception 'No puede anular este movimiento.';
  end if;
  if m.entrada > 0 and _sold_saldo(m.articulo_id) < m.entrada then raise exception 'Ya salió parte de esa entrada: el saldo de soldadura quedaría negativo.'; end if;
  if m.origen = 'despacho_ot' and exists (select 1 from soldadura_movimientos where despacho_id = m.id and not anulado) then
    raise exception 'Ese despacho tiene devoluciones: anúlelas primero.'; end if;
  if m.movimiento_matriz_id is not null then
    perform set_config('taller.transferencia', 'si', true);
    update movimientos_inventario set anulado = true, anulado_motivo = 'Bodega de soldadura: ' || trim(p_motivo) where id = m.movimiento_matriz_id and not anulado;
  end if;
  update soldadura_movimientos set anulado = true, anulado_motivo = trim(p_motivo) where id = m.id;
end $$;

-- Las funciones de la bodega anterior quedan cerradas (su saldo pasó al kardex nuevo)
create or replace function consumir_soldadura(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
begin raise exception 'La bodega de soldadura ahora tiene su propio kardex: recargue la página y use «Despachar».'; end $$;
create or replace function devolver_de_soldadura(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
begin raise exception 'La bodega de soldadura ahora tiene su propio kardex: recargue la página y use «Devolver a bodega matriz».'; end $$;
create or replace function anular_mov_soldadura(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
begin raise exception 'Los movimientos de la bodega anterior ya no se cambian: su saldo pasó al kardex de soldadura.'; end $$;

-- ------------------------------------------------- 4. Vistas del kardex de soldadura
create or replace view v_soldadura_saldos as
select a.id, a.codigo, a.nombre, a.tipo, a.unidad, a.minimo, a.inhabilitado, a.inhabilitado_motivo, a.articulo_matriz_id, am.codigo as matriz_codigo,
       coalesce(s.entradas, 0) as entradas, coalesce(s.salidas, 0) as salidas, coalesce(s.entradas, 0) - coalesce(s.salidas, 0) as saldo,
       case when (select tiene_permiso('ver_costos') or es_jefe() or opera_bodega_soldadura()) then a.costo end as costo,
       case when (select tiene_permiso('ver_costos') or es_jefe() or opera_bodega_soldadura()) then round((coalesce(s.entradas, 0) - coalesce(s.salidas, 0)) * a.costo, 2) end as valor,
       s.ultimo_movimiento, a.creado_en
  from soldadura_articulos a
  left join articulos am on am.id = a.articulo_matriz_id
  left join (select articulo_id, sum(entrada) as entradas, sum(salida) as salidas, max(fecha) as ultimo_movimiento
               from soldadura_movimientos where not anulado group by articulo_id) s on s.articulo_id = a.id
 where (select ve_bodega_soldadura());
comment on view v_soldadura_saldos is '101: saldo de cada artículo de la bodega de soldadura (entradas, salidas, costo promedio y valor).';

create or replace view v_soldadura_movimientos as
select m.id, m.fecha, m.articulo_id, a.codigo, a.nombre as articulo, a.tipo as articulo_tipo, m.entrada, m.salida, m.origen,
       case when (select tiene_permiso('ver_costos') or es_jefe() or opera_bodega_soldadura()) then m.costo_unitario end as costo_unitario,
       m.orden_trabajo_id, o.numero as ot_numero, ve.codigo as vehiculo, m.trabajo_id, tr.numero_linea as trabajo_linea, tr.intervencion_nombre as trabajo,
       m.tecnico_id, t.codigo as tecnico_codigo, t.nombres as tecnico, m.despacho_id,
       (select coalesce(sum(x.entrada), 0) from soldadura_movimientos x where x.despacho_id = m.id and not x.anulado) as devuelto,
       m.movimiento_matriz_id, m.documento, m.proveedor, m.observacion, m.anulado, m.anulado_motivo, m.creado_en, u.nombre_completo as registrado_por
  from soldadura_movimientos m join soldadura_articulos a on a.id = m.articulo_id
  left join ordenes_trabajo o on o.id = m.orden_trabajo_id left join vehiculos ve on ve.id = o.vehiculo_id
  left join ot_trabajos tr on tr.id = m.trabajo_id left join tecnicos t on t.id = m.tecnico_id left join usuarios u on u.id = m.creado_por
 where (select ve_bodega_soldadura()) or (m.orden_trabajo_id is not null and (select rol_actual()) is not null);
comment on view v_soldadura_movimientos is '101: movimientos del kardex de soldadura. Lo despachado a una OT lo ve cualquiera que vea la OT.';
grant select on v_soldadura_saldos, v_soldadura_movimientos to authenticated;

-- La vista de la bodega anterior queda para consulta (historial)
create or replace view v_bodega_soldadura as
select m.id, m.fecha, m.tipo, m.articulo_id, a.codigo, a.nombre as articulo, a.tipo as articulo_tipo, m.cantidad,
       case when (select tiene_permiso('ver_costos') or es_jefe()) then m.costo_unitario end as costo_unitario,
       m.orden_trabajo_id, o.numero as ot_numero, ve.codigo as vehiculo, m.trabajo_id, tr.intervencion_nombre as trabajo, m.tecnico_id, t.codigo as tecnico,
       m.observacion, m.anulado, m.anulado_motivo, m.creado_en, u.nombre_completo as registrado_por
  from bodega_soldadura m join articulos a on a.id = m.articulo_id
  left join ordenes_trabajo o on o.id = m.orden_trabajo_id left join vehiculos ve on ve.id = o.vehiculo_id
  left join ot_trabajos tr on tr.id = m.trabajo_id left join tecnicos t on t.id = m.tecnico_id left join usuarios u on u.id = m.creado_por
 where (select ve_bodega_soldadura());

-- Costos de la OT y del trabajo: lo usado de la bodega anterior + lo despachado del kardex nuevo (menos lo devuelto)
create or replace view _v_soldadura_ot as
select orden_trabajo_id, trabajo_id, tipo, anulado, cantidad, costo_unitario from bodega_soldadura
union all
select orden_trabajo_id, trabajo_id, 'consumo', anulado, salida - entrada, coalesce(costo_unitario, 0)
  from soldadura_movimientos where origen in ('despacho_ot','devolucion_ot');
comment on view _v_soldadura_ot is '101: uso interno de v_ot_costos y v_costos_trabajo (lo de soldadura que va a cada OT y trabajo).';
revoke all on _v_soldadura_ot from anon, authenticated;
do $$ declare v text; d text; begin
  foreach v in array array['v_ot_costos','v_costos_trabajo'] loop
    d := pg_get_viewdef(v::regclass, false);
    if position('_v_soldadura_ot' in d) = 0 then
      if position('FROM bodega_soldadura m' in d) = 0 then raise exception 'No se encontró la bodega de soldadura en %', v; end if;
      d := replace(d, 'FROM bodega_soldadura m', 'FROM _v_soldadura_ot m');
      execute 'create or replace view ' || v || ' as ' || d;
    end if;
  end loop;
end $$;

-- ------------------------------------------------- 5. Compras con bodega de destino
CREATE OR REPLACE FUNCTION public.guardar_solicitud_compra(p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_sold boolean := tiene_permiso('bodega_soldadura') and not (tiene_permiso('compras') or tiene_permiso('bodega') or tiene_permiso('operar_ot'));
        v_dest text; v_sart soldadura_articulos; v compras_solicitudes; l jsonb; n int := 0; v_ids uuid[] := '{}'; v_lid uuid; v_ot ordenes_trabajo; v_desc text;
begin
  if not (tiene_permiso('compras') or tiene_permiso('operar_ot') or tiene_permiso('bodega') or tiene_permiso('bodega_soldadura')) then
    raise exception 'Su usuario no puede pedir compras.';
  end if;
  if jsonb_array_length(coalesce(p->'lineas', '[]'::jsonb)) = 0 then raise exception 'Agregue al menos una línea (qué se compra y cuánto).'; end if;
  if nullif(p->>'orden_trabajo_id', '') is not null then
    select * into v_ot from ordenes_trabajo where id = (p->>'orden_trabajo_id')::uuid;
    if v_ot.id is null or v_ot.anulado or v_ot.estado = 'entregado' then raise exception 'La OT está cerrada o anulada.'; end if;
  end if;
  -- 101: bodega que recibe la compra (el bodeguero de soldadura solo pide para su bodega)
  v_dest := case when v_sold then 'soldadura' else coalesce(nullif(p->>'bodega_destino', ''), 'matriz') end;
  if v_dest not in ('matriz','soldadura') then raise exception 'Bodega de destino no válida.'; end if;
  if nullif(p->>'id', '') is null then
    insert into compras_solicitudes (numero, origen, orden_trabajo_id, vehiculo_id, taller, tipo, prioridad, justificacion)
    values (siguiente_numero('SC'),
            case when v_ot.id is not null then 'ot' else coalesce(nullif(p->>'origen', ''), case when tiene_permiso('bodega') and not tiene_permiso('compras') then 'bodega' else 'manual' end) end,
            v_ot.id, coalesce(v_ot.vehiculo_id, nullif(p->>'vehiculo_id', '')::uuid), nullif(p->>'taller', ''),
            coalesce(nullif(p->>'tipo', ''), 'repuesto'), coalesce(nullif(p->>'prioridad', ''), case when v_ot.inmovilizado then 'alta' else 'media' end),
            nullif(trim(p->>'justificacion'), ''))
    returning * into v;
    update compras_solicitudes set bodega_destino = v_dest, taller = case when v_dest = 'soldadura' then coalesce(taller, 'soldadura') else taller end where id = v.id returning * into v;
  else
    v := _compra((p->>'id')::uuid);
    if v_sold and v.bodega_destino <> 'soldadura' then raise exception 'Solo puede cambiar las compras de la bodega de soldadura.'; end if;
    v_dest := case when v_sold then 'soldadura' else coalesce(nullif(p->>'bodega_destino', ''), v.bodega_destino) end;
    update compras_solicitudes set bodega_destino = v_dest where id = v.id;
    v.bodega_destino := v_dest;
    if v.estado not in ('solicitado','cotizando') then raise exception 'La solicitud ya está %: no se cambian sus líneas.', replace(v.estado, '_', ' '); end if;
    update compras_solicitudes set vehiculo_id = coalesce(v_ot.vehiculo_id, nullif(p->>'vehiculo_id', '')::uuid), taller = nullif(p->>'taller', ''),
           tipo = coalesce(nullif(p->>'tipo', ''), tipo), prioridad = coalesce(nullif(p->>'prioridad', ''), prioridad), justificacion = nullif(trim(p->>'justificacion'), '')
     where id = v.id returning * into v;
  end if;
  for l in select * from jsonb_array_elements(p->'lineas') loop
    v_sart := null;
    if v_dest = 'soldadura' then
      -- En compras para soldadura las líneas usan los artículos del kardex de soldadura (o texto libre)
      if nullif(l->>'soldadura_articulo_id', '') is not null then
        select * into v_sart from soldadura_articulos where id = (l->>'soldadura_articulo_id')::uuid;
      elsif nullif(l->>'articulo_id', '') is not null then
        select * into v_sart from soldadura_articulos where articulo_matriz_id = (l->>'articulo_id')::uuid;
        if v_sart.id is null then raise exception 'Ese artículo es del kardex de bodega matriz. En compras para soldadura elija un artículo del kardex de soldadura o escriba la descripción.'; end if;
      end if;
      l := l - 'articulo_id';
    end if;
    v_desc := coalesce(nullif(trim(l->>'descripcion'), ''), v_sart.nombre, (select nombre from articulos where id = nullif(l->>'articulo_id', '')::uuid));
    if v_desc is null then raise exception 'Cada línea necesita el artículo o la descripción.'; end if;
    if coalesce(_num(l->>'cantidad'), 0) <= 0 then raise exception 'La cantidad de “%” debe ser mayor a 0.', v_desc; end if;
    if nullif(l->>'id', '') is not null and exists (select 1 from compras_lineas where id = (l->>'id')::uuid and solicitud_id = v.id) then
      update compras_lineas set articulo_id = nullif(l->>'articulo_id', '')::uuid, soldadura_articulo_id = v_sart.id, descripcion = v_desc, cantidad = _num(l->>'cantidad'),
             unidad = coalesce(nullif(trim(l->>'unidad'), ''), 'UND'), observacion = nullif(trim(l->>'observacion'), ''), tipo = coalesce(nullif(l->>'tipo', ''), tipo), vehiculo_id = coalesce(v_ot.vehiculo_id, nullif(l->>'vehiculo_id', '')::uuid), anulado = false, anulado_motivo = null
       where id = (l->>'id')::uuid returning id into v_lid;
    else
      insert into compras_lineas (solicitud_id, numero_linea, articulo_id, soldadura_articulo_id, descripcion, cantidad, unidad, observacion, tipo, vehiculo_id)
      values (v.id, coalesce((select max(numero_linea) from compras_lineas where solicitud_id = v.id), 0) + 1, nullif(l->>'articulo_id', '')::uuid, v_sart.id, v_desc,
              _num(l->>'cantidad'), coalesce(nullif(trim(l->>'unidad'), ''), 'UND'), nullif(trim(l->>'observacion'), ''), nullif(l->>'tipo', ''), coalesce(v_ot.vehiculo_id, nullif(l->>'vehiculo_id', '')::uuid, v.vehiculo_id))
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
end $function$;
CREATE OR REPLACE FUNCTION public.recibir_compra(p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_smov uuid; v compras_solicitudes; v_rec uuid; x jsonb; l compras_lineas; v_pend numeric; v_mov uuid; v_prov text; v_precio numeric; n int := 0; nk int := 0;
        v_fecha date := coalesce(nullif(p->>'fecha', '')::date, (now() at time zone 'America/Guayaquil')::date);
begin
  v := _compra((p->>'solicitud_id')::uuid);
  if not (tiene_permiso('compras') or tiene_permiso('bodega') or (v.bodega_destino = 'soldadura' and tiene_permiso('bodega_soldadura'))) then raise exception 'La recepción la registra bodega o compras.'; end if;
  if v.estado not in ('aprobado','ordenado','recibido_parcial') then raise exception 'La compra no está aprobada o ya se recibió completa.'; end if;
  if v_fecha > (now() at time zone 'America/Guayaquil')::date then raise exception 'La fecha de recepción no puede ser futura.'; end if;
  select pr.nombre into v_prov from compras_cotizaciones c join proveedores pr on pr.id = c.proveedor_id where c.id = v.cotizacion_id;
  insert into compras_recepciones (solicitud_id, fecha, documento, e2, observacion)
  values (v.id, v_fecha, nullif(trim(p->>'documento'), ''), nullif(trim(p->>'e2'), ''), nullif(trim(p->>'observacion'), '')) returning id into v_rec;
  perform set_config('taller.compra', 'si', true);
  for x in select * from jsonb_array_elements(coalesce(p->'items', '[]'::jsonb)) loop
    continue when coalesce(_num(x->>'cantidad'), 0) <= 0;
    select * into l from compras_lineas where id = (x->>'linea_id')::uuid and solicitud_id = v.id and not anulado;
    if l.id is null then raise exception 'Línea no válida.'; end if;
    v_pend := _pendiente_linea(l.id);
    if _num(x->>'cantidad') > v_pend then raise exception 'De “%” faltan recibir % y está recibiendo %.', l.descripcion, v_pend, _num(x->>'cantidad'); end if;
    v_mov := null; v_smov := null;
    -- 101: lo que compra la bodega de soldadura entra a SU kardex
    if v.bodega_destino = 'soldadura' and l.soldadura_articulo_id is not null then
      select precio_unitario into v_precio from compras_cotizacion_items where cotizacion_id = v.cotizacion_id and linea_id = l.id;
      insert into soldadura_movimientos (fecha, articulo_id, entrada, origen, costo_unitario, documento, observacion, proveedor)
      values (v_fecha, l.soldadura_articulo_id, _num(x->>'cantidad'), 'compra', v_precio, nullif(trim(p->>'documento'), ''),
              case when v.tipo = 'reparacion' then 'Reparación ' else 'Compra ' end || v.numero || coalesce(' · OC ' || v.oc_numero, ''), v_prov)
      returning id into v_smov;
      nk := nk + 1;
    elsif l.articulo_id is not null and v.bodega_destino = 'matriz' then
      insert into movimientos_inventario (fecha, articulo_id, entrada, salida, proveedor, factura, e2, observacion, origen, vehiculo_id)
      values (v_fecha, l.articulo_id, _num(x->>'cantidad'), 0, v_prov, nullif(trim(p->>'documento'), ''), nullif(trim(p->>'e2'), ''),
              case when v.tipo = 'reparacion' then 'Reparación ' else 'Compra ' end || v.numero || coalesce(' · OC ' || v.oc_numero, ''), 'compra', null)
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
    insert into compras_recepcion_items (recepcion_id, linea_id, cantidad, movimiento_id, soldadura_movimiento_id) values (v_rec, l.id, _num(x->>'cantidad'), v_mov, v_smov);
    n := n + 1;
  end loop;
  if n = 0 then raise exception 'Ponga la cantidad recibida de al menos una línea.'; end if;
  perform _estado_recepcion(v.id);
  return jsonb_build_object('id', v_rec, 'lineas', n, 'entradas_kardex', nk, 'estado', (select estado from compras_solicitudes where id = v.id));
end $function$;
CREATE OR REPLACE FUNCTION public.anular_recepcion_compra(p_id uuid, p_motivo text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_sol uuid;
begin
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo.'; end if;
  select solicitud_id into v_sol from compras_recepciones where id = p_id and not anulado;
  if v_sol is null then raise exception 'Recepción no encontrada.'; end if;
  if not (tiene_permiso('compras') or tiene_permiso('bodega') or (tiene_permiso('bodega_soldadura') and (select bodega_destino from compras_solicitudes where id = v_sol) = 'soldadura')) then
    raise exception 'La recepción la corrige bodega o compras.'; end if;
  -- 101: lo que entró a la bodega de soldadura se anula allá (si ya se usó, no se puede)
  if exists (select 1 from compras_recepcion_items ri join soldadura_movimientos m on m.id = ri.soldadura_movimiento_id and not m.anulado
              where ri.recepcion_id = p_id and _sold_saldo(m.articulo_id) < m.entrada) then
    raise exception 'Parte de lo recibido ya salió de la bodega de soldadura: el saldo quedaría negativo.'; end if;
  update soldadura_movimientos set anulado = true, anulado_motivo = 'Recepción de compra anulada: ' || trim(p_motivo)
   where id in (select soldadura_movimiento_id from compras_recepcion_items where recepcion_id = p_id and soldadura_movimiento_id is not null) and not anulado;
  perform set_config('taller.compra', 'si', true);
  update movimientos_inventario set anulado = true, anulado_motivo = 'Recepción de compra anulada: ' || trim(p_motivo)
   where id in (select movimiento_id from compras_recepcion_items where recepcion_id = p_id and movimiento_id is not null) and not anulado;
  update compras_recepciones set anulado = true, anulado_motivo = trim(p_motivo) where id = p_id;
  perform _estado_recepcion(v_sol);
end $function$;
CREATE OR REPLACE FUNCTION public.devolver_a_proveedor(p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_smov uuid; v compras_solicitudes; x jsonb; l compras_lineas; v_neto numeric; v_mov uuid; v_prov text; v_precio numeric; v_iva numeric; n int := 0; v_total numeric := 0;
        v_fecha date := coalesce(nullif(p->>'fecha', '')::date, (now() at time zone 'America/Guayaquil')::date); v_tipo text := coalesce(nullif(p->>'tipo', ''), 'reposicion');
begin
  if v_tipo not in ('reposicion','nota_credito') then raise exception 'Elija si el proveedor lo repone o da nota de crédito.'; end if;
  if coalesce(length(trim(p->>'motivo')), 0) < 3 then raise exception 'Escriba por qué se devuelve.'; end if;
  if v_fecha > (now() at time zone 'America/Guayaquil')::date then raise exception 'La fecha no puede ser futura.'; end if;
  v := _compra((p->>'solicitud_id')::uuid);
  if not (tiene_permiso('compras') or tiene_permiso('bodega') or (v.bodega_destino = 'soldadura' and tiene_permiso('bodega_soldadura'))) then raise exception 'La devolución la registra bodega o compras.'; end if;
  if v.estado not in ('recibido_parcial','recibido','facturado') then raise exception 'Solo se devuelve lo que ya se recibió.'; end if;
  select pr.nombre, c.iva_pct into v_prov, v_iva from compras_cotizaciones c join proveedores pr on pr.id = c.proveedor_id where c.id = v.cotizacion_id;
  perform set_config('taller.compra', 'si', true);
  for x in select * from jsonb_array_elements(coalesce(p->'items', '[]'::jsonb)) loop
    continue when coalesce(_num(x->>'cantidad'), 0) <= 0;
    select * into l from compras_lineas where id = (x->>'linea_id')::uuid and solicitud_id = v.id and not anulado;
    if l.id is null then raise exception 'Línea no válida.'; end if;
    v_neto := _recibido_linea(l.id);
    if _num(x->>'cantidad') > v_neto then raise exception 'De “%” se recibieron % (ya descontado lo devuelto) y quiere devolver %.', l.descripcion, v_neto, _num(x->>'cantidad'); end if;
    v_mov := null; v_smov := null;
    if v.bodega_destino = 'soldadura' and l.soldadura_articulo_id is not null then
      if _sold_saldo(l.soldadura_articulo_id) < _num(x->>'cantidad') then raise exception 'En la bodega de soldadura no queda saldo de “%” para devolver.', l.descripcion; end if;
      insert into soldadura_movimientos (fecha, articulo_id, salida, origen, costo_unitario, documento, observacion, proveedor)
      values (v_fecha, l.soldadura_articulo_id, _num(x->>'cantidad'), 'devolucion_proveedor', (select costo from soldadura_articulos where id = l.soldadura_articulo_id),
              nullif(trim(p->>'documento'), ''), 'Devolución a proveedor ' || v.numero || ': ' || trim(p->>'motivo'), v_prov)
      returning id into v_smov;
    end if;
    if v.bodega_destino = 'matriz' and l.articulo_id is not null and exists (select 1 from compras_recepcion_items ri join compras_recepciones rc on rc.id = ri.recepcion_id and not rc.anulado where ri.linea_id = l.id and ri.movimiento_id is not null) then
      insert into movimientos_inventario (fecha, articulo_id, entrada, salida, proveedor, factura, observacion, origen)
      values (v_fecha, l.articulo_id, 0, _num(x->>'cantidad'), v_prov, nullif(trim(p->>'documento'), ''),
              'Devolución a proveedor ' || v.numero || ': ' || trim(p->>'motivo'), 'compra')
      returning id into v_mov;
    end if;
    v_precio := coalesce((select precio_unitario from compras_cotizacion_items where cotizacion_id = v.cotizacion_id and linea_id = l.id), 0);
    insert into compras_devoluciones (solicitud_id, linea_id, fecha, cantidad, motivo, tipo, documento, valor, movimiento_id, soldadura_movimiento_id)
    values (v.id, l.id, v_fecha, _num(x->>'cantidad'), trim(p->>'motivo'), v_tipo, nullif(trim(p->>'documento'), ''),
            round(v_precio * _num(x->>'cantidad') * (1 + coalesce(v_iva, 0) / 100), 2), v_mov, v_smov);
    v_total := v_total + round(v_precio * _num(x->>'cantidad') * (1 + coalesce(v_iva, 0) / 100), 2);
    n := n + 1;
  end loop;
  if n = 0 then raise exception 'Ponga la cantidad que se devuelve de al menos una línea.'; end if;
  if v_tipo = 'nota_credito' then
    update compras_solicitudes set monto_aprobado = greatest(coalesce(monto_aprobado, 0) - v_total, 0) where id = v.id;
  end if;
  -- Si el proveedor lo repone, la compra vuelve a quedar con algo por recibir.
  if v_tipo = 'reposicion' and v.estado in ('recibido','facturado') then
    update compras_solicitudes set estado = 'recibido_parcial' where id = v.id;
  else
    perform _estado_recepcion(v.id);
  end if;
  return jsonb_build_object('lineas', n, 'valor', v_total, 'estado', (select estado from compras_solicitudes where id = v.id));
end $function$;

-- El bodeguero de soldadura ve y sigue las compras de su bodega
create or replace function ve_compra(p_destino text) returns boolean
language sql stable security definer set search_path = public as $$
  select tiene_permiso('compras') or es_jefe() or tiene_permiso('bodega') or (p_destino = 'soldadura' and tiene_permiso('bodega_soldadura')) $$;
drop policy if exists leer on compras_solicitudes;
create policy leer on compras_solicitudes for select to authenticated using ((select tiene_permiso('compras') or es_jefe() or tiene_permiso('bodega')) or ve_compra(bodega_destino));
do $$ declare t text; begin
  foreach t in array array['compras_lineas','compras_devoluciones'] loop
    execute format('drop policy if exists leer on %I', t);
    execute format('create policy leer on %I for select to authenticated using ((select tiene_permiso(''compras'') or es_jefe() or tiene_permiso(''bodega'')) or ve_compra((select s.bodega_destino from compras_solicitudes s where s.id = solicitud_id)))', t);
  end loop;
end $$;
drop policy if exists leer on compras_recepciones;
create policy leer on compras_recepciones for select to authenticated using ((select tiene_permiso('compras') or es_jefe() or tiene_permiso('bodega'))
  or ve_compra((select s.bodega_destino from compras_solicitudes s where s.id = solicitud_id)));
drop policy if exists leer on compras_recepcion_items;
create policy leer on compras_recepcion_items for select to authenticated using ((select tiene_permiso('compras') or es_jefe() or tiene_permiso('bodega'))
  or ve_compra((select s.bodega_destino from compras_solicitudes s join compras_recepciones r on r.solicitud_id = s.id where r.id = recepcion_id)));

-- Vistas de compras: columna bodega_destino y artículo de soldadura; el bodeguero de soldadura ve las suyas
do $$ declare d text; begin
  d := pg_get_viewdef('v_compras'::regclass, false);
  if position('bodega_destino' in d) = 0 then
    d := replace(d, 'AS dias_abierta' || chr(10) || '   FROM', 'AS dias_abierta,' || chr(10) || '    s.bodega_destino' || chr(10) || '   FROM');
    if position('s.bodega_destino' in d) = 0 then raise exception 'No se pudo agregar bodega_destino a v_compras'; end if;
    d := replace(d, 'WHERE ( SELECT (tiene_permiso(''compras''::text) OR es_jefe() OR tiene_permiso(''bodega''::text)));',
                    'WHERE (( SELECT (tiene_permiso(''compras''::text) OR es_jefe() OR tiene_permiso(''bodega''::text))) OR ve_compra(s.bodega_destino));');
    if position('ve_compra(s.bodega_destino)' in d) = 0 then raise exception 'No se pudo cambiar el filtro de v_compras'; end if;
    execute 'create or replace view v_compras as ' || d;
  end if;
  d := pg_get_viewdef('v_compras_lineas'::regclass, false);
  if position('soldadura_articulo_id' in d) = 0 then
    d := replace(d, 've.codigo AS vehiculo_codigo' || chr(10) || '   FROM', 've.codigo AS vehiculo_codigo,' || chr(10) || '    l.soldadura_articulo_id,' || chr(10) || '    sa.codigo AS soldadura_codigo' || chr(10) || '   FROM');
    d := replace(d, 'LEFT JOIN vehiculos ve ON ((ve.id = l.vehiculo_id)))', 'LEFT JOIN vehiculos ve ON ((ve.id = l.vehiculo_id)))' || chr(10) || '     LEFT JOIN soldadura_articulos sa ON ((sa.id = l.soldadura_articulo_id)))');
    d := replace(d, '((((compras_lineas l', '(((((compras_lineas l');
    d := replace(d, 'WHERE ((NOT l.anulado) AND ( SELECT (tiene_permiso(''compras''::text) OR es_jefe() OR tiene_permiso(''bodega''::text))));',
                    'WHERE ((NOT l.anulado) AND (( SELECT (tiene_permiso(''compras''::text) OR es_jefe() OR tiene_permiso(''bodega''::text))) OR ve_compra((SELECT s.bodega_destino FROM compras_solicitudes s WHERE s.id = l.solicitud_id))));');
    if position('ve_compra(' in d) = 0 or position('sa.codigo' in d) = 0 then raise exception 'No se pudo cambiar v_compras_lineas'; end if;
    execute 'create or replace view v_compras_lineas as ' || d;
  end if;
end $$;

-- ------------------------------------------------- 6. Lo que había en la bodega anterior pasa como saldo inicial
create or replace function _migrar_bodega_soldadura_anterior() returns integer
language plpgsql security definer set search_path = public as $$
declare r record; v_sart uuid; n int := 0; begin
  if exists (select 1 from soldadura_movimientos where origen = 'saldo_inicial') then return 0; end if;
  for r in select m.articulo_id, sum(case when m.tipo = 'transferencia' then m.cantidad else -m.cantidad end) as saldo,
                  coalesce(sum(case when m.tipo = 'transferencia' then m.cantidad * m.costo_unitario end) / nullif(sum(case when m.tipo = 'transferencia' then m.cantidad end), 0), 0) as costo
             from bodega_soldadura m where not m.anulado group by m.articulo_id loop
    v_sart := _sold_articulo_de_matriz(r.articulo_id);
    if r.saldo > 0 then
      insert into soldadura_movimientos (articulo_id, entrada, origen, costo_unitario, observacion)
      values (v_sart, r.saldo, 'saldo_inicial', round(r.costo, 4), 'Saldo que tenía la bodega de soldadura anterior (101)');
      n := n + 1;
    end if;
  end loop;
  return n;
end $$;
revoke execute on function _migrar_bodega_soldadura_anterior() from public, anon, authenticated;
select _migrar_bodega_soldadura_anterior() as articulos_con_saldo_pasados;

grant execute on function guardar_articulo_soldadura(jsonb), inhabilitar_articulo_soldadura(uuid, boolean, text), transferir_a_soldadura(jsonb), ingresar_soldadura(jsonb),
  despachar_soldadura(jsonb), devolver_soldadura_ot(jsonb), devolver_soldadura_a_matriz(jsonb), anular_movimiento_soldadura(uuid, text),
  ve_bodega_soldadura(), opera_bodega_soldadura(), ve_compra(text) to authenticated;
revoke execute on function _sold_saldo(uuid), _sold_articulo_de_matriz(uuid), tg_soldadura_costo(), guardar_articulo_soldadura(jsonb), inhabilitar_articulo_soldadura(uuid, boolean, text),
  ingresar_soldadura(jsonb), despachar_soldadura(jsonb), devolver_soldadura_ot(jsonb), devolver_soldadura_a_matriz(jsonb), anular_movimiento_soldadura(uuid, text) from public, anon;
grant execute on function _sold_saldo(uuid) to authenticated;

notify pgrst, 'reload schema';
select 'Listo 101: bodega de soldadura con kardex propio, rol bodeguero de soldadura y compras para su bodega.' as resultado;
