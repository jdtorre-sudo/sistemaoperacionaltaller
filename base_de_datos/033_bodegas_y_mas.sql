-- =====================================================================
-- 033 · Bodega de controlistas, nombre comercial de proveedores, proveedor en la
--       solicitud de reparación, revisión del técnico, repuestos entre unidades y
--       salidas masivas para el S3 del Syscompsa.
-- Se puede correr más de una vez.
-- =====================================================================

-- ------------------------------------------------- 1. Proveedores: nombre comercial (ej. VERGARA OTTO LUGO = TRUCKING)
alter table proveedores add column if not exists nombre_comercial text;
comment on column proveedores.nombre_comercial is 'Nombre con el que se conoce al proveedor (ej. TRUCKING para VERGARA OTTO LUGO). Sirve para buscarlo.';
create index if not exists proveedores_nombre_comercial on proveedores (upper(nombre_comercial));

-- ------------------------------------------------- 2. Solicitud de reparación: a qué proveedor se manda
alter table compras_solicitudes add column if not exists proveedor_id uuid references proveedores(id);
comment on column compras_solicitudes.proveedor_id is 'Proveedor elegido al pedir (en reparaciones: a quién se manda la pieza). Se propone al cotizar.';
create or replace function asignar_proveedor_solicitud(p_id uuid, p_proveedor uuid) returns void
language plpgsql security definer set search_path = public as $$
declare v compras_solicitudes;
begin
  if not (tiene_permiso('compras') or tiene_permiso('operar_ot') or tiene_permiso('bodega')) then raise exception 'Su usuario no puede cambiar la solicitud.'; end if;
  select * into v from compras_solicitudes where id = p_id and not anulado for update;
  if v.id is null then raise exception 'Solicitud no encontrada.'; end if;
  if v.estado not in ('solicitado','cotizando','por_aprobar') then raise exception 'La solicitud % ya está aprobada: el proveedor sale de la cotización elegida.', v.numero; end if;
  if p_proveedor is not null and not exists (select 1 from proveedores where id = p_proveedor and activo) then raise exception 'Proveedor no encontrado.'; end if;
  update compras_solicitudes set proveedor_id = p_proveedor where id = v.id;
end $$;

-- ------------------------------------------------- 3. Bodega de controlistas (como la de soldadura)
create table if not exists bodega_controlistas (
  id               uuid primary key default gen_random_uuid(),
  fecha            date not null default ((now() at time zone 'America/Guayaquil')::date),
  tipo             text not null check (tipo in ('transferencia','consumo','devolucion')),
  articulo_id      uuid not null references articulos(id),
  cantidad         numeric(14,3) not null check (cantidad > 0),
  costo_unitario   numeric(14,4) not null default 0,
  vehiculo_id      uuid references vehiculos(id),
  orden_trabajo_id uuid references ordenes_trabajo(id),
  lugar            text,
  movimiento_id    uuid references movimientos_inventario(id),
  observacion      text,
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  check (tipo <> 'consumo' or vehiculo_id is not null),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create index if not exists bodega_controlistas_art on bodega_controlistas (articulo_id) where not anulado;
create index if not exists bodega_controlistas_veh on bodega_controlistas (vehiculo_id) where not anulado;
comment on table bodega_controlistas is 'Repuestos e insumos que llevan los controlistas para atender unidades fuera del taller: transferencia desde bodega principal (sale del kardex), uso en una unidad (y su OT si tiene) y devolución (vuelve al kardex).';
comment on column bodega_controlistas.lugar is 'Dónde se atendió la unidad (patio, ruta, cliente…).';

do $$ begin perform aplicar_reglas_comunes(); end $$;

create or replace function ve_bodega_controlistas() returns boolean
language sql stable security definer set search_path = public as $$ select tiene_permiso('bodega') or es_jefe() or tiene_permiso('actas') $$;
grant execute on function ve_bodega_controlistas() to authenticated;
alter table bodega_controlistas enable row level security;
drop policy if exists leer on bodega_controlistas;
create policy leer on bodega_controlistas for select to authenticated using ((select ve_bodega_controlistas()));
grant select on bodega_controlistas to authenticated;
revoke insert, update, delete on bodega_controlistas from authenticated;

create or replace function _saldo_controlistas(p_art uuid) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(sum(case when tipo = 'transferencia' then cantidad else -cantidad end), 0) from bodega_controlistas where articulo_id = p_art and not anulado
$$;

create or replace function transferir_a_controlistas(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_art uuid := (p->>'articulo_id')::uuid; v_c numeric := _num(p->>'cantidad'); v_saldo numeric; v_mov uuid; v_id uuid;
        v_fecha date := coalesce(nullif(p->>'fecha', '')::date, (now() at time zone 'America/Guayaquil')::date);
begin
  if not tiene_permiso('bodega') then raise exception 'La transferencia la hace bodega principal.'; end if;
  if coalesce(v_c, 0) <= 0 then raise exception 'Escriba la cantidad.'; end if;
  select saldo into v_saldo from v_saldos_articulo where id = v_art;
  if coalesce(v_saldo, 0) < v_c then raise exception 'Saldo insuficiente en bodega principal: hay % y se quiere transferir %.', coalesce(v_saldo, 0), v_c; end if;
  perform set_config('taller.transferencia', 'si', true);
  insert into movimientos_inventario (fecha, articulo_id, entrada, salida, observacion, origen)
  values (v_fecha, v_art, 0, v_c, 'Transferencia a bodega de controlistas' || coalesce(' · ' || nullif(trim(p->>'observacion'), ''), ''), 'transferencia') returning id into v_mov;
  insert into bodega_controlistas (fecha, tipo, articulo_id, cantidad, costo_unitario, movimiento_id, observacion)
  values (v_fecha, 'transferencia', v_art, v_c, _costo_kardex(v_art), v_mov, nullif(trim(p->>'observacion'), '')) returning id into v_id;
  return jsonb_build_object('id', v_id, 'saldo_controlistas', _saldo_controlistas(v_art), 'saldo_principal', v_saldo - v_c);
end $$;

-- Lo usado en una unidad. p: { articulo_id, cantidad, vehiculo_id, orden_trabajo_id?, lugar?, fecha?, observacion? }
create or replace function consumir_controlistas(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_art uuid := (p->>'articulo_id')::uuid; v_c numeric := _num(p->>'cantidad'); v_s numeric; v_id uuid; v_veh uuid := nullif(p->>'vehiculo_id', '')::uuid;
        v_ot uuid := nullif(p->>'orden_trabajo_id', '')::uuid; v_fecha date := coalesce(nullif(p->>'fecha', '')::date, (now() at time zone 'America/Guayaquil')::date);
begin
  if not (tiene_permiso('actas') or es_jefe()) then raise exception 'Lo usado lo registran los controlistas o los jefes.'; end if;
  if coalesce(v_c, 0) <= 0 then raise exception 'Escriba la cantidad.'; end if;
  if v_veh is null or not exists (select 1 from vehiculos where id = v_veh) then raise exception 'Elija la unidad que se atendió.'; end if;
  v_s := _saldo_controlistas(v_art);
  if v_s < v_c then raise exception 'Saldo insuficiente en la bodega de controlistas: hay % y se quiere usar %.', v_s, v_c; end if;
  -- Si la unidad tiene una OT abierta, el uso se carga también a esa OT
  if v_ot is null then select id into v_ot from ordenes_trabajo where vehiculo_id = v_veh and not anulado and estado <> 'entregado' order by fecha_apertura desc limit 1; end if;
  if v_ot is not null and not exists (select 1 from ordenes_trabajo where id = v_ot and vehiculo_id = v_veh and not anulado and estado <> 'entregado') then raise exception 'La OT no es de esa unidad o no está abierta.'; end if;
  insert into bodega_controlistas (fecha, tipo, articulo_id, cantidad, costo_unitario, vehiculo_id, orden_trabajo_id, lugar, observacion)
  values (v_fecha, 'consumo', v_art, v_c, _costo_kardex(v_art), v_veh, v_ot, nullif(trim(p->>'lugar'), ''), nullif(trim(p->>'observacion'), '')) returning id into v_id;
  return jsonb_build_object('id', v_id, 'saldo_controlistas', v_s - v_c, 'orden_trabajo_id', v_ot);
end $$;

create or replace function devolver_de_controlistas(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_art uuid := (p->>'articulo_id')::uuid; v_c numeric := _num(p->>'cantidad'); v_s numeric; v_mov uuid; v_id uuid;
        v_fecha date := coalesce(nullif(p->>'fecha', '')::date, (now() at time zone 'America/Guayaquil')::date);
begin
  if not ve_bodega_controlistas() then raise exception 'No puede mover la bodega de controlistas.'; end if;
  if coalesce(v_c, 0) <= 0 then raise exception 'Escriba la cantidad.'; end if;
  v_s := _saldo_controlistas(v_art);
  if v_s < v_c then raise exception 'En la bodega de controlistas hay % y se quiere devolver %.', v_s, v_c; end if;
  perform set_config('taller.transferencia', 'si', true);
  insert into movimientos_inventario (fecha, articulo_id, entrada, salida, observacion, origen)
  values (v_fecha, v_art, v_c, 0, 'Devolución de bodega de controlistas' || coalesce(' · ' || nullif(trim(p->>'observacion'), ''), ''), 'transferencia') returning id into v_mov;
  insert into bodega_controlistas (fecha, tipo, articulo_id, cantidad, costo_unitario, movimiento_id, observacion)
  values (v_fecha, 'devolucion', v_art, v_c, _costo_kardex(v_art), v_mov, nullif(trim(p->>'observacion'), '')) returning id into v_id;
  return jsonb_build_object('id', v_id, 'saldo_controlistas', v_s - v_c);
end $$;

create or replace function anular_mov_controlistas(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare m bodega_controlistas;
begin
  select * into m from bodega_controlistas where id = p_id and not anulado for update;
  if m.id is null then raise exception 'Movimiento no encontrado.'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo.'; end if;
  if m.tipo = 'transferencia' and not tiene_permiso('bodega') then raise exception 'La transferencia la anula bodega.'; end if;
  if m.tipo <> 'transferencia' and not ve_bodega_controlistas() then raise exception 'No puede anular este movimiento.'; end if;
  if m.tipo = 'transferencia' and _saldo_controlistas(m.articulo_id) < m.cantidad then
    raise exception 'Ya se usó parte de esa transferencia: el saldo de controlistas quedaría negativo.';
  end if;
  if m.movimiento_id is not null then
    perform set_config('taller.transferencia', 'si', true);
    update movimientos_inventario set anulado = true, anulado_motivo = 'Bodega de controlistas: ' || trim(p_motivo) where id = m.movimiento_id;
  end if;
  update bodega_controlistas set anulado = true, anulado_motivo = trim(p_motivo) where id = m.id;
end $$;

create or replace view v_bodega_controlistas as
select m.id, m.fecha, m.tipo, m.articulo_id, a.codigo, a.nombre as articulo, a.tipo as articulo_tipo, m.cantidad,
       case when (select tiene_permiso('ver_costos') or es_jefe()) then m.costo_unitario end as costo_unitario,
       m.vehiculo_id, ve.codigo as vehiculo, m.orden_trabajo_id, o.numero as ot_numero, m.lugar,
       m.observacion, m.anulado, m.anulado_motivo, m.creado_en, u.nombre_completo as registrado_por
  from bodega_controlistas m join articulos a on a.id = m.articulo_id
  left join vehiculos ve on ve.id = m.vehiculo_id left join ordenes_trabajo o on o.id = m.orden_trabajo_id left join usuarios u on u.id = m.creado_por
 where (select ve_bodega_controlistas());
create or replace view v_saldos_controlistas as
select a.id as articulo_id, a.codigo, a.nombre,
       sum(case when m.tipo = 'transferencia' then m.cantidad else 0 end) as transferido,
       sum(case when m.tipo = 'consumo' then m.cantidad else 0 end) as consumido,
       sum(case when m.tipo = 'devolucion' then m.cantidad else 0 end) as devuelto,
       sum(case when m.tipo = 'transferencia' then m.cantidad else -m.cantidad end) as saldo
  from bodega_controlistas m join articulos a on a.id = m.articulo_id
 where not m.anulado and (select ve_bodega_controlistas())
 group by a.id, a.codigo, a.nombre;
grant select on v_bodega_controlistas, v_saldos_controlistas to authenticated;

-- ------------------------------------------------- 4. Revisión (checklist y daños) que hace el técnico
alter table ordenes_trabajo add column if not exists revision_por uuid references usuarios(id);
alter table ordenes_trabajo add column if not exists revision_en timestamptz;
comment on column ordenes_trabajo.revision_por is 'Quién hizo (o completó) la revisión de la unidad: checklist y daños.';
-- p: { orden_trabajo_id, checklist: [{ item_checklist_id, resultado, observacion }], danos: [{ numero_marca, vista, posicion_x, posicion_y, tipo_dano, descripcion }] }
create or replace function guardar_revision_ot(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_ot ordenes_trabajo; x jsonb; n int := 0; d int := 0;
begin
  if not (rol_actual() in ('tecnico','lider_taller') or tiene_permiso('operar_ot')) then raise exception 'La revisión la hacen los técnicos y quien opera la OT.'; end if;
  select * into v_ot from ordenes_trabajo where id = nullif(p->>'orden_trabajo_id', '')::uuid and not anulado;
  if v_ot.id is null then raise exception 'OT no encontrada.'; end if;
  if v_ot.estado = 'entregado' then raise exception 'La OT % ya se entregó.', v_ot.numero; end if;
  if v_ot.vehiculo_id is null then raise exception 'Esta OT no tiene unidad.'; end if;
  for x in select * from jsonb_array_elements(coalesce(p->'checklist', '[]'::jsonb)) loop
    continue when coalesce(x->>'resultado', '') = '';
    if x->>'resultado' <> 'ok' and coalesce(trim(x->>'observacion'), '') = '' then
      raise exception 'Escriba una observación en “%”.', (select nombre from items_checklist where id = (x->>'item_checklist_id')::uuid);
    end if;
    insert into ot_checklist (orden_trabajo_id, item_checklist_id, resultado, observacion)
    values (v_ot.id, (x->>'item_checklist_id')::uuid, x->>'resultado', nullif(trim(x->>'observacion'), ''))
    on conflict (orden_trabajo_id, item_checklist_id) do update set resultado = excluded.resultado, observacion = excluded.observacion;
    n := n + 1;
  end loop;
  for x in select * from jsonb_array_elements(coalesce(p->'danos', '[]'::jsonb)) loop
    insert into danos_vehiculo (vehiculo_id, orden_trabajo_id, numero_marca, vista, posicion_x, posicion_y, tipo_dano, descripcion)
    values (v_ot.vehiculo_id, v_ot.id, (x->>'numero_marca')::int, x->>'vista', (x->>'posicion_x')::numeric, (x->>'posicion_y')::numeric, x->>'tipo_dano', nullif(trim(x->>'descripcion'), ''));
    d := d + 1;
  end loop;
  if n + d = 0 then raise exception 'Marque al menos un punto del checklist o un daño.'; end if;
  update ordenes_trabajo set revision_por = usuario_actual(), revision_en = now() where id = v_ot.id;
  return jsonb_build_object('checklist', n, 'danos', d);
end $$;

-- ------------------------------------------------- 5. Repuestos que pasan de una unidad a otra (canibalización)
create table if not exists piezas_entre_unidades (
  id                   uuid primary key default gen_random_uuid(),
  fecha                date not null default ((now() at time zone 'America/Guayaquil')::date),
  vehiculo_origen_id   uuid not null references vehiculos(id),
  vehiculo_destino_id  uuid not null references vehiculos(id),
  orden_trabajo_id     uuid references ordenes_trabajo(id),
  pieza                text not null,
  articulo_id          uuid references articulos(id),
  cantidad             numeric(10,2) not null default 1 check (cantidad > 0),
  motivo               text,
  tecnico_id           uuid references tecnicos(id),
  estado               text not null default 'por_reponer' check (estado in ('por_reponer','repuesta','no_se_repone')),
  repuesta_en          date,
  repuesta_como        text,
  observacion          text,
  anulado              boolean not null default false,
  anulado_motivo       text,
  anulado_por          uuid references usuarios(id),
  anulado_en           timestamptz,
  creado_en            timestamptz not null default now(),
  creado_por           uuid references usuarios(id),
  actualizado_en       timestamptz,
  actualizado_por      uuid references usuarios(id),
  check (vehiculo_origen_id <> vehiculo_destino_id),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create index if not exists piezas_entre_origen on piezas_entre_unidades (vehiculo_origen_id) where not anulado;
create index if not exists piezas_entre_destino on piezas_entre_unidades (vehiculo_destino_id) where not anulado;
comment on table piezas_entre_unidades is 'Piezas que se sacan de una unidad (normalmente parada) para reparar otra. Queda pendiente reponerla en la unidad de origen.';
do $$ begin perform aplicar_reglas_comunes(); end $$;
create or replace function opera_piezas() returns boolean
language sql stable security definer set search_path = public as $$ select tiene_permiso('operar_ot') or tiene_permiso('bodega') or es_jefe() $$;
alter table piezas_entre_unidades enable row level security;
drop policy if exists leer on piezas_entre_unidades;
create policy leer on piezas_entre_unidades for select to authenticated using ((select rol_actual()) is not null and (select rol_actual()) not in ('proveedor','ventas'));
grant select on piezas_entre_unidades to authenticated;
revoke insert, update, delete on piezas_entre_unidades from authenticated;

-- p: { id?, fecha?, vehiculo_origen_id, vehiculo_destino_id, orden_trabajo_id?, pieza, articulo_id?, cantidad?, motivo?, tecnico_id?, observacion? }
create or replace function guardar_pieza_entre_unidades(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v piezas_entre_unidades; v_ot uuid := nullif(p->>'orden_trabajo_id', '')::uuid; v_dest uuid := nullif(p->>'vehiculo_destino_id', '')::uuid;
begin
  if not opera_piezas() then raise exception 'Lo registran los jefes, quien opera las OT o bodega.'; end if;
  if nullif(p->>'vehiculo_origen_id', '') is null or v_dest is null then raise exception 'Elija de qué unidad sale la pieza y a qué unidad va.'; end if;
  if p->>'vehiculo_origen_id' = p->>'vehiculo_destino_id' then raise exception 'La unidad de origen y la de destino deben ser distintas.'; end if;
  if coalesce(trim(p->>'pieza'), '') = '' then raise exception 'Escriba qué pieza se pasó.'; end if;
  if v_ot is null then select id into v_ot from ordenes_trabajo where vehiculo_id = v_dest and not anulado and estado <> 'entregado' order by fecha_apertura desc limit 1; end if;
  if nullif(p->>'id', '') is null then
    insert into piezas_entre_unidades (fecha, vehiculo_origen_id, vehiculo_destino_id, orden_trabajo_id, pieza, articulo_id, cantidad, motivo, tecnico_id, observacion)
    values (coalesce(nullif(p->>'fecha', '')::date, (now() at time zone 'America/Guayaquil')::date), (p->>'vehiculo_origen_id')::uuid, v_dest, v_ot,
            upper(trim(p->>'pieza')), nullif(p->>'articulo_id', '')::uuid, coalesce(_num(p->>'cantidad'), 1), nullif(trim(p->>'motivo'), ''),
            nullif(p->>'tecnico_id', '')::uuid, nullif(trim(p->>'observacion'), ''))
    returning * into v;
  else
    select * into v from piezas_entre_unidades where id = (p->>'id')::uuid and not anulado for update;
    if v.id is null then raise exception 'Registro no encontrado.'; end if;
    update piezas_entre_unidades set fecha = coalesce(nullif(p->>'fecha', '')::date, fecha), vehiculo_origen_id = (p->>'vehiculo_origen_id')::uuid, vehiculo_destino_id = v_dest,
           orden_trabajo_id = v_ot, pieza = upper(trim(p->>'pieza')), articulo_id = nullif(p->>'articulo_id', '')::uuid, cantidad = coalesce(_num(p->>'cantidad'), cantidad),
           motivo = nullif(trim(p->>'motivo'), ''), tecnico_id = nullif(p->>'tecnico_id', '')::uuid, observacion = nullif(trim(p->>'observacion'), '')
     where id = v.id returning * into v;
  end if;
  return v.id;
end $$;

-- p_estado: repuesta | no_se_repone | por_reponer (reabrir)
create or replace function cerrar_pieza_entre_unidades(p_id uuid, p_estado text, p_como text default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not opera_piezas() then raise exception 'Lo registran los jefes, quien opera las OT o bodega.'; end if;
  if p_estado not in ('repuesta','no_se_repone','por_reponer') then raise exception 'Estado no válido.'; end if;
  if p_estado <> 'por_reponer' and coalesce(trim(p_como), '') = '' then
    raise exception '%', case when p_estado = 'repuesta' then 'Escriba cómo se repuso (ej. compra SC-…, de bodega, de otra unidad).' else 'Escriba por qué no se repone.' end;
  end if;
  update piezas_entre_unidades set estado = p_estado, repuesta_en = case when p_estado = 'por_reponer' then null else (now() at time zone 'America/Guayaquil')::date end,
         repuesta_como = case when p_estado = 'por_reponer' then null else trim(p_como) end
   where id = p_id and not anulado;
  if not found then raise exception 'Registro no encontrado.'; end if;
end $$;

create or replace function anular_pieza_entre_unidades(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not opera_piezas() then raise exception 'Lo registran los jefes, quien opera las OT o bodega.'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo.'; end if;
  update piezas_entre_unidades set anulado = true, anulado_motivo = trim(p_motivo) where id = p_id and not anulado;
  if not found then raise exception 'Registro no encontrado.'; end if;
end $$;

create or replace view v_piezas_entre_unidades as
select x.*, vo.codigo as origen, vo.estado as origen_estado, vd.codigo as destino, o.numero as ot_numero, a.codigo as articulo_codigo,
       t.codigo as tecnico_codigo, t.nombres as tecnico, u.nombre_completo as registrado_por,
       (now() at time zone 'America/Guayaquil')::date - x.fecha as dias
  from piezas_entre_unidades x join vehiculos vo on vo.id = x.vehiculo_origen_id join vehiculos vd on vd.id = x.vehiculo_destino_id
  left join ordenes_trabajo o on o.id = x.orden_trabajo_id left join articulos a on a.id = x.articulo_id
  left join tecnicos t on t.id = x.tecnico_id left join usuarios u on u.id = x.creado_por
 where (select rol_actual()) is not null and (select rol_actual()) not in ('proveedor','ventas');
grant select on v_piezas_entre_unidades to authenticated;

-- ------------------------------------------------- 6. Salidas masivas para el S3 del Syscompsa
-- Salidas de artículos CONTABLES sin S3, agrupadas como el formato del Syscompsa:
-- NO_PARTE · CENTRO DE CONSUMO · Sub-Centro · Cantidad
create or replace function salidas_syscompsa(p_desde date, p_hasta date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb;
begin
  if not tiene_permiso('bodega') then raise exception 'Las salidas para el Syscompsa las prepara bodega.'; end if;
  with m as (
    select mi.id, a.codigo as no_parte, a.nombre, mi.salida,
           upper(coalesce(nullif(trim(mi.movil), ''), ve.codigo, '')) as centro,
           upper(coalesce(nullif(trim(a.subcentro), ''), case when o.motivo_ingreso = 'preventivo' then 'PREVENTIVO' when o.id is not null then 'CORRECTIVO' end, 'CORRECTIVO')) as subcentro
      from movimientos_inventario mi join articulos a on a.id = mi.articulo_id
      left join ordenes_trabajo o on o.id = mi.orden_trabajo_id left join vehiculos ve on ve.id = mi.vehiculo_id
     where not mi.anulado and mi.salida > 0 and mi.ajuste is null and mi.ajuste_mes is null and a.tipo = 'CONTABLE'
       and coalesce(trim(mi.s3), '') = '' and mi.fecha between p_desde and p_hasta and coalesce(a.codigo, '') <> ''
  )
  select jsonb_build_object(
    'filas', coalesce((select jsonb_agg(x order by x.centro, x.no_parte) from (
        select no_parte, max(nombre) as nombre, centro, subcentro, sum(salida) as cantidad, count(*) as movimientos
          from m group by no_parte, centro, subcentro) x), '[]'::jsonb),
    'ids', coalesce((select jsonb_agg(id) from m), '[]'::jsonb),
    'movimientos', (select count(*) from m),
    'sin_centro', (select count(*) from m where centro = ''))
  into r;
  return r;
end $$;

-- Después de cargarlas en el Syscompsa: se les pone el número S3 a todas.
create or replace function marcar_s3_masivo(p_ids uuid[], p_s3 text) returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if not tiene_permiso('bodega') then raise exception 'El S3 lo pone bodega.'; end if;
  if coalesce(trim(p_s3), '') = '' then raise exception 'Escriba el número de S3 del Syscompsa.'; end if;
  update movimientos_inventario set s3 = trim(p_s3) where id = any(p_ids) and not anulado and coalesce(trim(s3), '') = '';
  get diagnostics n = row_count;
  return n;
end $$;

do $$
declare f text;
begin
  foreach f in array array['asignar_proveedor_solicitud(uuid,uuid)','transferir_a_controlistas(jsonb)','consumir_controlistas(jsonb)','devolver_de_controlistas(jsonb)',
                           'anular_mov_controlistas(uuid,text)','guardar_revision_ot(jsonb)','guardar_pieza_entre_unidades(jsonb)','cerrar_pieza_entre_unidades(uuid,text,text)',
                           'anular_pieza_entre_unidades(uuid,text)','salidas_syscompsa(date,date)','marcar_s3_masivo(uuid[],text)','opera_piezas()'] loop
    execute format('revoke all on function %s from public', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

-- Costo de la OT: suma también lo usado de la bodega de controlistas (a repuestos de mecánica)
create or replace view v_ot_costos as
select o.id as orden_trabajo_id,
       round(coalesce(r.mec, 0) + coalesce(bc.v, 0), 2) as repuestos_mecanica, round(coalesce(r.sol, 0) + coalesce(bs.v, 0), 2) as repuestos_soldadura,
       coalesce(te.mec, 0) as terceros_mecanica, coalesce(te.sol, 0) as terceros_soldadura,
       coalesce(mo.mec, 0) as mano_obra_mecanica, coalesce(mo.sol, 0) as mano_obra_soldadura,
       coalesce(mo.sin_tarifa, 0) as horas_sin_tarifa,
       round(coalesce(r.mec, 0) + coalesce(bc.v, 0) + coalesce(te.mec, 0) + coalesce(mo.mec, 0) + coalesce(fr.v, 0), 2) as total_mecanica,
       round(coalesce(r.sol, 0) + coalesce(bs.v, 0) + coalesce(te.sol, 0) + coalesce(mo.sol, 0), 2) as total_soldadura,
       round(coalesce(r.mec, 0) + coalesce(r.sol, 0) + coalesce(bs.v, 0) + coalesce(te.mec, 0) + coalesce(te.sol, 0) + coalesce(mo.mec, 0) + coalesce(mo.sol, 0) + coalesce(fr.v, 0) + coalesce(bc.v, 0), 2) as total,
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
  left join lateral (select round(sum(m.cantidad * m.costo_unitario), 2) as v from bodega_controlistas m where m.orden_trabajo_id = o.id and m.tipo = 'consumo' and not m.anulado) bc on true
 where (select tiene_permiso('ver_costos'));
