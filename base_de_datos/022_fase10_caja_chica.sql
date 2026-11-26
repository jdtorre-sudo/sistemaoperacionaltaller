set client_min_messages = warning;
-- =====================================================================
-- 022 · Fase 10 · Caja chica (dentro de Compras)
--   - Fondo fijo ($300) con un responsable y un tope por gasto ($40):
--     lo que pase del tope queda por aprobar del maestro.
--   - Gastos con comprobante (factura con XML, nota de venta, recibo),
--     categoría (incluye Rescates) y, si se quiere, la unidad, OT o rescate.
--   - Repuestos e insumos comprados con caja chica ENTRAN al kardex y
--     después bodega los despacha (control de insumos).
--   - Vales: efectivo entregado a un técnico o chofer que rinde cuentas
--     con sus comprobantes y el vuelto.
--   - Reposición: liquidación de los gastos que aprueba el maestro y
--     contabilidad repone; la caja vuelve a su monto.
-- Se puede ejecutar más de una vez.
-- =====================================================================

alter table contadores_documento drop constraint if exists contadores_documento_tipo_documento_check;
alter table contadores_documento add constraint contadores_documento_tipo_documento_check check (tipo_documento in ('AR','AE','OT','SC','RC','GC','VC','RP'));

-- Categorías editables en Maestros → Listas
alter table listas_valores drop constraint if exists listas_valores_lista_check;
alter table listas_valores add constraint listas_valores_lista_check check (lista in ('causa_dano','motivo_imprevisto','motivo_no_realizado','motivo_descarte',
  'tipo_novedad_personal','checklist_calidad','motivo_llanta','kit_embrague','frenos','aceite','inyeccion','criterio','estado_compra','estado_herramienta','categoria_caja_chica'));
insert into listas_valores (lista, valor, orden)
select 'categoria_caja_chica', v, o from (values ('Repuestos menores', 1), ('Insumos', 2), ('Rescates', 3), ('Movilización', 4), ('Alimentación', 5), ('Trámites', 6), ('Otros', 7)) x(v, o)
 where not exists (select 1 from listas_valores where lista = 'categoria_caja_chica');

-- ------------------------------------------------- Tablas
create table if not exists cajas_chicas (
  id               uuid primary key default gen_random_uuid(),
  nombre           text not null unique,
  monto_fondo      numeric(10,2) not null default 300 check (monto_fondo > 0),
  tope_gasto       numeric(10,2) not null default 40 check (tope_gasto > 0),
  custodio_id      uuid references usuarios(id),
  activo           boolean not null default true,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);
insert into cajas_chicas (nombre, monto_fondo, tope_gasto) select 'Caja chica', 300, 40 where not exists (select 1 from cajas_chicas);

create table if not exists caja_vales (
  id               uuid primary key default gen_random_uuid(),
  caja_id          uuid not null references cajas_chicas(id),
  numero           text unique,
  fecha            date not null default ((now() at time zone 'America/Guayaquil')::date),
  tecnico_id       uuid references tecnicos(id),
  conductor_id     uuid references conductores(id),
  entregado_a      text not null,
  monto            numeric(10,2) not null check (monto > 0),
  motivo           text not null,
  vehiculo_id      uuid references vehiculos(id),
  orden_trabajo_id uuid references ordenes_trabajo(id),
  rescate_id       uuid references rescates(id),
  estado           text not null default 'pendiente' check (estado in ('pendiente','liquidado')),
  vuelto           numeric(10,2) check (vuelto is null or vuelto >= 0),
  liquidado_en     timestamptz,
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

create table if not exists caja_reposiciones (
  id               uuid primary key default gen_random_uuid(),
  caja_id          uuid not null references cajas_chicas(id),
  numero           text unique,
  fecha            date not null default ((now() at time zone 'America/Guayaquil')::date),
  total            numeric(10,2) not null default 0,
  estado           text not null default 'por_aprobar' check (estado in ('por_aprobar','aprobada','repuesta')),
  aprobado_por     uuid references usuarios(id),
  aprobado_en      timestamptz,
  comprobante      text,
  repuesta_en      timestamptz,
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

create table if not exists caja_gastos (
  id               uuid primary key default gen_random_uuid(),
  caja_id          uuid not null references cajas_chicas(id),
  numero           text unique,
  fecha            date not null default ((now() at time zone 'America/Guayaquil')::date),
  categoria        text not null,
  descripcion      text not null,
  proveedor        text,
  ruc              text,
  comprobante_tipo text not null default 'factura' check (comprobante_tipo in ('factura','nota_venta','recibo','otro')),
  comprobante_numero text,
  factura_xml      text,
  clave_acceso     text,
  subtotal         numeric(10,2),
  iva              numeric(10,2) not null default 0,
  total            numeric(10,2) not null check (total > 0),
  vale_id          uuid references caja_vales(id),
  vehiculo_id      uuid references vehiculos(id),
  orden_trabajo_id uuid references ordenes_trabajo(id),
  rescate_id       uuid references rescates(id),
  articulo_id      uuid references articulos(id),
  cantidad         numeric(14,3) check (cantidad is null or cantidad > 0),
  movimiento_id    uuid references movimientos_inventario(id),
  estado           text not null default 'registrado' check (estado in ('registrado','por_aprobar','aprobado','rechazado')),
  aprobado_por     uuid references usuarios(id),
  aprobado_en      timestamptz,
  comentario_aprobacion text,
  reposicion_id    uuid references caja_reposiciones(id),
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  check ((articulo_id is null) = (cantidad is null)),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create index if not exists caja_gastos_caja on caja_gastos (caja_id, fecha) where not anulado;

comment on table cajas_chicas is 'Caja chica: fondo fijo, tope por gasto (lo que pase queda por aprobar del maestro) y responsable.';
comment on table caja_gastos is 'Gastos pagados con caja chica, con su comprobante. Si es un repuesto o insumo (articulo_id), entra al kardex y después bodega lo despacha.';
comment on column caja_gastos.estado is 'registrado (dentro del tope) | por_aprobar (pasa el tope) | aprobado | rechazado (no se repone: el responsable lo justifica o devuelve).';
comment on column caja_gastos.vale_id is 'Si el gasto lo hizo alguien con un vale: es parte de su rendición de cuentas.';
comment on table caja_vales is 'Efectivo entregado a un técnico o chofer para comprar algo; rinde cuentas con los comprobantes (gastos) y el vuelto.';
comment on table caja_reposiciones is 'Liquidación de caja chica: gastos justificados que aprueba el maestro y contabilidad repone (comprobante).';

-- Entradas al kardex desde caja chica: solo se cambian desde Caja chica.
alter table movimientos_inventario drop constraint if exists movimientos_inventario_origen_check;
alter table movimientos_inventario add constraint movimientos_inventario_origen_check check (origen in ('kardex','manual','ot','compra','rescate','caja'));
create or replace function tg_movimiento_compra() returns trigger
language plpgsql as $$
begin
  if importando() or _permitido('compra') or _permitido('rescate') or _permitido('caja') then return new; end if;
  if tg_op = 'INSERT' and new.origen in ('compra','rescate','caja') then raise exception 'Este movimiento se registra desde su módulo (Compras, Rescates o Caja chica).'; end if;
  if tg_op = 'UPDATE' and old.origen in ('compra','rescate','caja') and (new.entrada, new.salida, new.articulo_id, new.fecha, new.anulado, new.origen) is distinct from (old.entrada, old.salida, old.articulo_id, old.fecha, old.anulado, old.origen) then
    raise exception 'Este movimiento viene de %: corríjalo desde ese módulo.', case old.origen when 'compra' then 'una compra' when 'rescate' then 'un rescate' else 'la caja chica' end;
  end if;
  return new;
end $$;

do $$ begin perform aplicar_reglas_comunes(); end $$;
do $$
declare t text;
begin
  foreach t in array array['cajas_chicas','caja_vales','caja_gastos','caja_reposiciones'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists leer on %I', t);
    execute format('create policy leer on %I for select to authenticated using ((select tiene_permiso(''compras'')))', t);
    execute format('grant select on %I to authenticated', t);
    execute format('revoke insert, update, delete on %I from authenticated', t);
  end loop;
end $$;

-- ------------------------------------------------- Funciones
create or replace function _caja(p_id uuid) returns cajas_chicas
language plpgsql stable security definer set search_path = public as $$
declare c cajas_chicas;
begin
  select * into c from cajas_chicas where id = coalesce(p_id, (select id from cajas_chicas where activo order by creado_en limit 1));
  if c.id is null or not c.activo then raise exception 'Caja chica no encontrada.'; end if;
  return c;
end $$;

-- Saldo: fondo − gastos sin reponer (directos o de vales ya rendidos) − vales pendientes (su monto completo).
create or replace function saldo_caja(p_caja uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  with c as (select * from cajas_chicas where id = p_caja),
  g as (select g.* from caja_gastos g left join caja_reposiciones r on r.id = g.reposicion_id left join caja_vales v on v.id = g.vale_id
         where g.caja_id = p_caja and not g.anulado and g.estado <> 'rechazado' and coalesce(r.estado, '') <> 'repuesta'
           and (g.vale_id is null or v.estado = 'liquidado')),
  vp as (select coalesce(sum(monto), 0) m, count(*) n from caja_vales where caja_id = p_caja and not anulado and estado = 'pendiente')
  select jsonb_build_object('fondo', c.monto_fondo, 'tope', c.tope_gasto,
    'por_reponer', (select coalesce(sum(total), 0) from g),
    'en_vales', vp.m, 'vales_pendientes', vp.n,
    'efectivo', c.monto_fondo - (select coalesce(sum(total), 0) from g) - vp.m,
    'por_aprobar', (select count(*) from caja_gastos where caja_id = p_caja and not anulado and estado = 'por_aprobar'),
    'en_reposicion', (select coalesce(sum(total), 0) from g where reposicion_id is not null))
  from c, vp
$$;

-- Gasto. p: { caja_id?, fecha, categoria, descripcion, proveedor, ruc, comprobante_tipo, comprobante_numero, xml, clave_acceso,
--             subtotal, iva, total, vale_id?, vehiculo_id?, orden_trabajo_id?, rescate_id?, articulo_id?, cantidad?, actualizar_costo? }
create or replace function registrar_gasto_caja(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c cajas_chicas; v caja_vales; s jsonb; g caja_gastos; v_total numeric := _num(p->>'total'); v_mov uuid; v_veh vehiculos;
        v_fecha date := coalesce(nullif(p->>'fecha', '')::date, (now() at time zone 'America/Guayaquil')::date);
begin
  if not tiene_permiso('compras') then raise exception 'La caja chica la maneja compras.'; end if;
  c := _caja(nullif(p->>'caja_id', '')::uuid);
  if coalesce(trim(p->>'descripcion'), '') = '' or coalesce(trim(p->>'categoria'), '') = '' then raise exception 'Escriba en qué se gastó y elija la categoría.'; end if;
  if coalesce(v_total, 0) <= 0 then raise exception 'Escriba el valor del gasto.'; end if;
  if v_fecha > (now() at time zone 'America/Guayaquil')::date then raise exception 'La fecha no puede ser futura.'; end if;
  if nullif(p->>'vale_id', '') is not null then
    select * into v from caja_vales where id = (p->>'vale_id')::uuid and caja_id = c.id and not anulado;
    if v.id is null or v.estado <> 'pendiente' then raise exception 'El vale no está pendiente.'; end if;
    if v_total + coalesce((select sum(total) from caja_gastos where vale_id = v.id and not anulado), 0) > v.monto then
      raise exception 'Los comprobantes del vale (%) no pueden pasar lo entregado ($%).', v.numero, v.monto;
    end if;
  else
    s := saldo_caja(c.id);
    if v_total > (s->>'efectivo')::numeric then raise exception 'No hay suficiente efectivo en caja: quedan $%. Pida la reposición.', s->>'efectivo'; end if;
  end if;
  if nullif(p->>'articulo_id', '') is not null and coalesce(_num(p->>'cantidad'), 0) <= 0 then raise exception 'Escriba la cantidad del repuesto o insumo que entra a bodega.'; end if;
  if nullif(p->>'orden_trabajo_id', '') is not null then select vehiculo_id into v_veh.id from ordenes_trabajo where id = (p->>'orden_trabajo_id')::uuid; end if;
  if nullif(p->>'rescate_id', '') is not null and v_veh.id is null then select vehiculo_id into v_veh.id from rescates where id = (p->>'rescate_id')::uuid; end if;
  insert into caja_gastos (caja_id, numero, fecha, categoria, descripcion, proveedor, ruc, comprobante_tipo, comprobante_numero, factura_xml, clave_acceso,
                           subtotal, iva, total, vale_id, vehiculo_id, orden_trabajo_id, rescate_id, articulo_id, cantidad, estado)
  values (c.id, siguiente_numero('GC'), v_fecha, trim(p->>'categoria'), trim(p->>'descripcion'), nullif(trim(p->>'proveedor'), ''), nullif(trim(p->>'ruc'), ''),
          coalesce(nullif(p->>'comprobante_tipo', ''), 'factura'), nullif(trim(p->>'comprobante_numero'), ''), nullif(p->>'xml', ''), nullif(trim(p->>'clave_acceso'), ''),
          _num(p->>'subtotal'), coalesce(_num(p->>'iva'), 0), v_total, v.id, coalesce(nullif(p->>'vehiculo_id', '')::uuid, v_veh.id, v.vehiculo_id),
          coalesce(nullif(p->>'orden_trabajo_id', '')::uuid, v.orden_trabajo_id), coalesce(nullif(p->>'rescate_id', '')::uuid, v.rescate_id),
          nullif(p->>'articulo_id', '')::uuid, case when nullif(p->>'articulo_id', '') is not null then _num(p->>'cantidad') end,
          case when v_total > c.tope_gasto and not es_maestro() then 'por_aprobar' when v_total > c.tope_gasto then 'aprobado' else 'registrado' end)
  returning * into g;
  -- Repuesto o insumo: entra a bodega (después bodega lo despacha a la OT o al rescate)
  if g.articulo_id is not null then
    perform set_config('taller.caja', 'si', true);
    insert into movimientos_inventario (fecha, articulo_id, entrada, salida, proveedor, factura, observacion, origen)
    values (g.fecha, g.articulo_id, g.cantidad, 0, g.proveedor, g.comprobante_numero, 'Caja chica ' || g.numero || coalesce(' · ' || (select numero from ordenes_trabajo where id = g.orden_trabajo_id), ''), 'caja')
    returning id into v_mov;
    update caja_gastos set movimiento_id = v_mov where id = g.id;
    -- Costo: si el artículo no tiene costo se toma el de la compra (sin IVA); si ya tiene, solo lo cambia quien ve costos y lo pide.
    if coalesce((select costo from articulos_costos where articulo_id = g.articulo_id), 0) = 0
       or (coalesce((p->>'actualizar_costo')::boolean, false) and tiene_permiso('ver_costos')) then
      insert into articulos_costos (articulo_id, costo) values (g.articulo_id, round(coalesce(g.subtotal, g.total) / g.cantidad, 4))
      on conflict (articulo_id) do update set costo = excluded.costo;
    end if;
  end if;
  return jsonb_build_object('id', g.id, 'numero', g.numero, 'estado', g.estado, 'entrada_kardex', v_mov is not null, 'saldo', saldo_caja(c.id));
end $$;

create or replace function resolver_gasto_caja(p_id uuid, p_aprobar boolean, p_comentario text default null) returns void
language plpgsql security definer set search_path = public as $$
declare g caja_gastos;
begin
  if not es_maestro() then raise exception 'Los gastos que pasan el tope los aprueba el maestro.'; end if;
  select * into g from caja_gastos where id = p_id and not anulado for update;
  if g.id is null or g.estado <> 'por_aprobar' then raise exception 'El gasto no está esperando aprobación.'; end if;
  if not p_aprobar and coalesce(trim(p_comentario), '') = '' then raise exception 'Escriba por qué se rechaza.'; end if;
  update caja_gastos set estado = case when p_aprobar then 'aprobado' else 'rechazado' end, aprobado_por = usuario_actual(), aprobado_en = now(),
         comentario_aprobacion = nullif(trim(p_comentario), '') where id = g.id;
end $$;

create or replace function anular_gasto_caja(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare g caja_gastos;
begin
  if not tiene_permiso('compras') then raise exception 'La caja chica la maneja compras.'; end if;
  select * into g from caja_gastos where id = p_id and not anulado;
  if g.id is null then raise exception 'Gasto no encontrado.'; end if;
  if g.reposicion_id is not null then raise exception 'El gasto ya está en la reposición %.', (select numero from caja_reposiciones where id = g.reposicion_id); end if;
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo.'; end if;
  if g.movimiento_id is not null then
    perform set_config('taller.caja', 'si', true);
    update movimientos_inventario set anulado = true, anulado_motivo = 'Gasto de caja chica anulado: ' || trim(p_motivo) where id = g.movimiento_id;
  end if;
  update caja_gastos set anulado = true, anulado_motivo = trim(p_motivo) where id = g.id;
end $$;

-- Vale: efectivo que se entrega para comprar algo.
-- p: { caja_id?, tecnico_id?, conductor_id?, entregado_a?, monto, motivo, vehiculo_id?, orden_trabajo_id?, rescate_id? }
create or replace function entregar_vale_caja(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c cajas_chicas; s jsonb; v caja_vales; v_nombre text;
begin
  if not tiene_permiso('compras') then raise exception 'La caja chica la maneja compras.'; end if;
  c := _caja(nullif(p->>'caja_id', '')::uuid);
  if coalesce(_num(p->>'monto'), 0) <= 0 or coalesce(trim(p->>'motivo'), '') = '' then raise exception 'Escriba el monto y para qué es el vale.'; end if;
  v_nombre := coalesce((select codigo || ' · ' || nombres from tecnicos where id = nullif(p->>'tecnico_id', '')::uuid),
                       (select nombres || ' ' || apellidos from conductores where id = nullif(p->>'conductor_id', '')::uuid), nullif(trim(p->>'entregado_a'), ''));
  if v_nombre is null then raise exception 'Elija a quién se entrega el vale.'; end if;
  s := saldo_caja(c.id);
  if _num(p->>'monto') > (s->>'efectivo')::numeric then raise exception 'No hay suficiente efectivo en caja: quedan $%.', s->>'efectivo'; end if;
  insert into caja_vales (caja_id, numero, tecnico_id, conductor_id, entregado_a, monto, motivo, vehiculo_id, orden_trabajo_id, rescate_id)
  values (c.id, siguiente_numero('VC'), nullif(p->>'tecnico_id', '')::uuid, nullif(p->>'conductor_id', '')::uuid, v_nombre, _num(p->>'monto'), trim(p->>'motivo'),
          nullif(p->>'vehiculo_id', '')::uuid, nullif(p->>'orden_trabajo_id', '')::uuid, nullif(p->>'rescate_id', '')::uuid)
  returning * into v;
  return jsonb_build_object('id', v.id, 'numero', v.numero, 'saldo', saldo_caja(c.id));
end $$;

-- Rendición del vale: con los comprobantes ya registrados (gastos con vale_id) y el vuelto, debe cuadrar con lo entregado.
create or replace function liquidar_vale_caja(p_id uuid, p_vuelto numeric) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v caja_vales; v_gastos numeric;
begin
  if not tiene_permiso('compras') then raise exception 'La caja chica la maneja compras.'; end if;
  select * into v from caja_vales where id = p_id and not anulado for update;
  if v.id is null or v.estado <> 'pendiente' then raise exception 'El vale no está pendiente.'; end if;
  select coalesce(sum(total), 0) into v_gastos from caja_gastos where vale_id = v.id and not anulado;
  if coalesce(p_vuelto, 0) < 0 then raise exception 'El vuelto no puede ser negativo.'; end if;
  if round(v_gastos + coalesce(p_vuelto, 0), 2) <> v.monto then
    raise exception 'No cuadra: comprobantes $% + vuelto $% = $%, y se entregaron $%.', v_gastos, coalesce(p_vuelto, 0), v_gastos + coalesce(p_vuelto, 0), v.monto;
  end if;
  update caja_vales set estado = 'liquidado', vuelto = coalesce(p_vuelto, 0), liquidado_en = now() where id = v.id;
  return jsonb_build_object('gastos', v_gastos, 'vuelto', coalesce(p_vuelto, 0), 'saldo', saldo_caja(v.caja_id));
end $$;

create or replace function anular_vale_caja(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not tiene_permiso('compras') then raise exception 'La caja chica la maneja compras.'; end if;
  if exists (select 1 from caja_gastos where vale_id = p_id and not anulado) then raise exception 'El vale tiene comprobantes: anúlelos primero.'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo (por ejemplo, devolvió todo el efectivo).'; end if;
  update caja_vales set anulado = true, anulado_motivo = trim(p_motivo) where id = p_id and estado = 'pendiente' and not anulado;
  if not found then raise exception 'Solo se anula un vale pendiente.'; end if;
end $$;

-- Reposición: junta los gastos justificados que no estén en otra reposición.
create or replace function generar_reposicion_caja(p_caja uuid default null, p_observacion text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c cajas_chicas; r caja_reposiciones; n int;
begin
  if not tiene_permiso('compras') then raise exception 'La reposición la pide compras.'; end if;
  c := _caja(p_caja);
  if exists (select 1 from caja_gastos where caja_id = c.id and not anulado and estado = 'por_aprobar') then
    raise exception 'Hay gastos esperando la aprobación del maestro: resuélvalos antes de pedir la reposición.';
  end if;
  insert into caja_reposiciones (caja_id, numero, observacion) values (c.id, siguiente_numero('RP'), nullif(trim(p_observacion), '')) returning * into r;
  update caja_gastos g set reposicion_id = r.id
   where g.caja_id = c.id and not g.anulado and g.reposicion_id is null and g.estado in ('registrado','aprobado')
     and (g.vale_id is null or exists (select 1 from caja_vales v where v.id = g.vale_id and v.estado = 'liquidado'));
  get diagnostics n = row_count;
  if n = 0 then raise exception 'No hay gastos para reponer.'; end if;
  update caja_reposiciones set total = (select sum(total) from caja_gastos where reposicion_id = r.id) where id = r.id returning * into r;
  return jsonb_build_object('id', r.id, 'numero', r.numero, 'gastos', n, 'total', r.total);
end $$;

create or replace function aprobar_reposicion_caja(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not es_maestro() then raise exception 'La reposición la aprueba el maestro.'; end if;
  update caja_reposiciones set estado = 'aprobada', aprobado_por = usuario_actual(), aprobado_en = now() where id = p_id and estado = 'por_aprobar' and not anulado;
  if not found then raise exception 'La reposición no está por aprobar.'; end if;
end $$;

-- Contabilidad entregó el dinero: la caja vuelve a su monto.
create or replace function registrar_reposicion_caja(p_id uuid, p_comprobante text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r caja_reposiciones;
begin
  if not tiene_permiso('compras') then raise exception 'La caja chica la maneja compras.'; end if;
  if coalesce(trim(p_comprobante), '') = '' then raise exception 'Escriba el número del comprobante de la reposición.'; end if;
  update caja_reposiciones set estado = 'repuesta', comprobante = trim(p_comprobante), repuesta_en = now() where id = p_id and estado = 'aprobada' and not anulado returning * into r;
  if r.id is null then raise exception 'La reposición todavía no está aprobada por el maestro.'; end if;
  return saldo_caja(r.caja_id);
end $$;

create or replace function anular_reposicion_caja(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not tiene_permiso('compras') then raise exception 'La caja chica la maneja compras.'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo.'; end if;
  update caja_reposiciones set anulado = true, anulado_motivo = trim(p_motivo) where id = p_id and estado <> 'repuesta' and not anulado;
  if not found then raise exception 'Solo se anula una reposición que no ha sido repuesta.'; end if;
  update caja_gastos set reposicion_id = null where reposicion_id = p_id;
end $$;

create or replace function configurar_caja(p_id uuid, p_monto numeric, p_tope numeric, p_custodio uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not es_maestro() then raise exception 'La caja chica la configura el maestro.'; end if;
  update cajas_chicas set monto_fondo = p_monto, tope_gasto = p_tope, custodio_id = p_custodio where id = p_id;
end $$;

-- ------------------------------------------------- Vistas
create or replace view v_caja_gastos as
select g.*, ve.codigo as vehiculo, o.numero as ot_numero, rs.numero as rescate_numero, a.codigo as articulo_codigo, a.nombre as articulo,
       vl.numero as vale_numero, vl.entregado_a as vale_de, rp.numero as reposicion_numero, rp.estado as reposicion_estado,
       uc.nombre_completo as registrado_por, ua.nombre_completo as aprobado_por_nombre
  from caja_gastos g left join vehiculos ve on ve.id = g.vehiculo_id left join ordenes_trabajo o on o.id = g.orden_trabajo_id
  left join rescates rs on rs.id = g.rescate_id left join articulos a on a.id = g.articulo_id left join caja_vales vl on vl.id = g.vale_id
  left join caja_reposiciones rp on rp.id = g.reposicion_id left join usuarios uc on uc.id = g.creado_por left join usuarios ua on ua.id = g.aprobado_por
 where (select tiene_permiso('compras'));
grant select on v_caja_gastos to authenticated;

-- Costo de la unidad: gastos de caja chica que no entraron a bodega (los repuestos cuentan cuando bodega los despacha).
create or replace view v_costo_caja as
select coalesce(g.vehiculo_id, o.vehiculo_id, r.vehiculo_id) as vehiculo_id, g.fecha, sum(g.total) as costo
  from caja_gastos g left join ordenes_trabajo o on o.id = g.orden_trabajo_id left join rescates r on r.id = g.rescate_id
 where not g.anulado and g.estado <> 'rechazado' and g.articulo_id is null and coalesce(g.vehiculo_id, o.vehiculo_id, r.vehiculo_id) is not null
 group by 1, 2;

-- Costo por km: suma también los gastos de caja chica de la unidad (junto a los de rescates).
create or replace view v_costo_rescates as
select r.vehiculo_id, (r.fecha_reporte at time zone 'America/Guayaquil')::date as fecha, sum(coalesce(x.usado, x.cantidad) * x.costo_unitario) as costo
  from rescates r join rescate_repuestos x on x.rescate_id = r.id and not x.anulado where not r.anulado group by 1, 2
union all
select vehiculo_id, fecha, costo from v_costo_caja;

grant execute on function saldo_caja(uuid), registrar_gasto_caja(jsonb), resolver_gasto_caja(uuid, boolean, text), anular_gasto_caja(uuid, text),
      entregar_vale_caja(jsonb), liquidar_vale_caja(uuid, numeric), anular_vale_caja(uuid, text), generar_reposicion_caja(uuid, text),
      aprobar_reposicion_caja(uuid), registrar_reposicion_caja(uuid, text), anular_reposicion_caja(uuid, text), configurar_caja(uuid, numeric, numeric, uuid) to authenticated;
revoke execute on function saldo_caja(uuid), registrar_gasto_caja(jsonb), resolver_gasto_caja(uuid, boolean, text), anular_gasto_caja(uuid, text),
       entregar_vale_caja(jsonb), liquidar_vale_caja(uuid, numeric), anular_vale_caja(uuid, text), generar_reposicion_caja(uuid, text),
       aprobar_reposicion_caja(uuid), registrar_reposicion_caja(uuid, text), anular_reposicion_caja(uuid, text), configurar_caja(uuid, numeric, numeric, uuid), _caja(uuid) from public, anon;

-- Significado de los campos (diccionario de datos)
comment on column cajas_chicas.monto_fondo is 'Monto fijo de la caja (la reposición la devuelve a este valor).';
comment on column cajas_chicas.tope_gasto is 'Valor máximo por gasto sin aprobación; más que esto lo aprueba el maestro.';
comment on column cajas_chicas.custodio_id is 'Responsable de la caja.';
comment on column caja_gastos.numero is 'GC-2026-00001.';
comment on column caja_gastos.categoria is 'Categoría (lista categoria_caja_chica: repuestos menores, insumos, rescates, movilización…).';
comment on column caja_gastos.comprobante_tipo is 'factura / nota_venta / recibo / otro.';
comment on column caja_gastos.factura_xml is 'XML de la factura electrónica del SRI, si se cargó.';
comment on column caja_gastos.articulo_id is 'Repuesto o insumo comprado: entra al kardex (movimiento_id) y después bodega lo despacha.';
comment on column caja_gastos.movimiento_id is 'Entrada al kardex (origen caja).';
comment on column caja_gastos.reposicion_id is 'Reposición (liquidación) en la que se incluyó.';
comment on column caja_gastos.vehiculo_id is 'Unidad a la que se carga el costo (también por la OT o el rescate).';
comment on column caja_vales.numero is 'VC-2026-00001.';
comment on column caja_vales.monto is 'Efectivo entregado.';
comment on column caja_vales.vuelto is 'Efectivo devuelto al rendir; comprobantes + vuelto = monto.';
comment on column caja_reposiciones.numero is 'RP-2026-00001.';
comment on column caja_reposiciones.estado is 'por_aprobar (maestro) → aprobada → repuesta (llegó el dinero).';
comment on column caja_reposiciones.comprobante is 'Número del egreso o transferencia con que se repuso la caja.';
