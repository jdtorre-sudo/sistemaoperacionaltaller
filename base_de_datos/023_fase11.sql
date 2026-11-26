set client_min_messages = warning;
-- =====================================================================
-- 023 · Fase 11
--   1. Rol "Líder de taller": los ojos del supervisor en un taller (mecánica o soldadura).
--      Asigna técnicos, registra trabajos, novedades e imprevistos (no los aprueba),
--      inspecciones y control de calidad, solo de SU taller. No abre ni cierra OT,
--      no maneja terceros, rescates, compras, costos, descuentos ni cambios de bodega.
--   2. Bodega de soldadura: bodega principal le transfiere insumos (salen del kardex)
--      y soldadura registra lo que usa (por OT o consumo general) y lo que devuelve.
--   3. Horas extras: se registran en Gestión de personal (recargo 50 % por defecto;
--      solo el maestro lo cambia) y el maestro las valida.
--   4. Nómina del taller (solo maestro): pisos por el indicador de tiempo estándar,
--      horas extras, incentivo nocturno, costo de la hora hombre y valor referencial
--      de los trabajos hechos en casa. Exporta para RRHH.
-- Se puede ejecutar más de una vez.
-- =====================================================================

-- ------------------------------------------------- 1. Líder de taller
alter table usuarios add column if not exists taller text;
alter table usuarios drop constraint if exists usuarios_taller_check;
alter table usuarios add constraint usuarios_taller_check check (taller is null or taller in ('mecanica','soldadura'));
alter table usuarios drop constraint if exists usuarios_rol_check;
alter table usuarios add constraint usuarios_rol_check check (rol in ('maestro','supervisor','bodega','tecnico','compras','controlista','proveedor','lider_taller'));
alter table usuarios drop constraint if exists usuarios_lider_check;
alter table usuarios add constraint usuarios_lider_check check (rol <> 'lider_taller' or taller is not null) not valid;
comment on column usuarios.rol is 'maestro | supervisor | bodega | tecnico | compras | controlista | proveedor | lider_taller (los ojos del supervisor en su taller).';
comment on column usuarios.taller is 'Solo para el líder de taller: mecanica o soldadura.';

create or replace function tiene_permiso(p_permiso text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((
    select u.rol = 'maestro'
        or p_permiso = any(u.permisos_extra)
        or (u.rol = 'supervisor' and p_permiso in ('operar_ot','gestion_personal','actas'))
        or (u.rol = 'lider_taller' and p_permiso in ('operar_ot'))
        or (u.rol = 'bodega' and p_permiso in ('bodega'))
        or (u.rol = 'compras' and p_permiso in ('compras'))
        or (u.rol = 'controlista' and p_permiso in ('actas'))
      from usuarios u where u.id = usuario_actual() and u.activo and u.rol <> 'proveedor'), false)
$$;

-- Taller del líder (null si el usuario no es líder de taller).
create or replace function taller_lider() returns text
language sql stable security definer set search_path = public as $$
  select taller from usuarios where id = usuario_actual() and activo and rol = 'lider_taller'
$$;
grant execute on function taller_lider() to authenticated;

-- Las reglas del líder se aplican en las tablas, así valen para cualquier pantalla o función.
create or replace function tg_lider_taller() returns trigger
language plpgsql security definer set search_path = public as $$
declare v text := taller_lider(); v_t text;
begin
  if v is null then return coalesce(new, old); end if;
  case tg_table_name
    when 'ordenes_trabajo' then raise exception 'El líder de taller no abre, cierra ni cambia datos de la OT: eso lo hace el supervisor.';
    when 'ot_terceros', 'ot_cotizaciones' then raise exception 'Los trabajos de terceros los maneja el supervisor.';
    when 'rescates', 'rescate_tecnicos' then raise exception 'Los rescates los asigna y cierra el supervisor.';
    when 'ot_trabajos' then
      if new.taller <> v or (tg_op = 'UPDATE' and old.taller <> v) then raise exception 'Usted solo registra trabajos de %.', v; end if;
    when 'ot_trabajo_tecnicos' then
      select taller into v_t from ot_trabajos where id = new.trabajo_id;
      if v_t <> v then raise exception 'Usted solo asigna técnicos a trabajos de %.', v; end if;
    when 'ot_imprevistos' then
      select taller into v_t from ot_trabajos where id = new.trabajo_id;
      if v_t <> v then raise exception 'Usted solo registra novedades de %.', v; end if;
      if tg_op = 'UPDATE' and new.estado is distinct from old.estado then raise exception 'Los imprevistos los aprueba el supervisor.'; end if;
    when 'ot_inspecciones' then
      select taller into v_t from sistemas where id = new.sistema_id;
      if v_t <> v then raise exception 'Usted solo inspecciona componentes de %.', v; end if;
    when 'ot_control_calidad' then
      if new.taller <> v then raise exception 'Usted solo hace el control de calidad de %.', v; end if;
    when 'llantas_registro' then
      if v <> 'mecanica' then raise exception 'Las llantas las registra mecánica.'; end if;
    else null;
  end case;
  return new;
end $$;
do $$
declare t text;
begin
  foreach t in array array['ordenes_trabajo','ot_terceros','ot_cotizaciones','rescates','rescate_tecnicos','ot_trabajos','ot_trabajo_tecnicos','ot_imprevistos','ot_inspecciones','ot_control_calidad','llantas_registro'] loop
    execute format('drop trigger if exists t6_lider_taller on %I', t);
    execute format('create trigger t6_lider_taller before insert or update on %I for each row execute function tg_lider_taller()', t);
  end loop;
end $$;

-- ------------------------------------------------- 2. Bodega de soldadura
alter table movimientos_inventario drop constraint if exists movimientos_inventario_origen_check;
alter table movimientos_inventario add constraint movimientos_inventario_origen_check check (origen in ('kardex','manual','ot','compra','rescate','caja','transferencia'));
create or replace function tg_movimiento_compra() returns trigger
language plpgsql as $$
begin
  if importando() or _permitido('compra') or _permitido('rescate') or _permitido('caja') or _permitido('transferencia') then return new; end if;
  if tg_op = 'INSERT' and new.origen in ('compra','rescate','caja','transferencia') then raise exception 'Este movimiento se registra desde su módulo (Compras, Rescates, Caja chica o Bodega de soldadura).'; end if;
  if tg_op = 'UPDATE' and old.origen in ('compra','rescate','caja','transferencia') and (new.entrada, new.salida, new.articulo_id, new.fecha, new.anulado, new.origen) is distinct from (old.entrada, old.salida, old.articulo_id, old.fecha, old.anulado, old.origen) then
    raise exception 'Este movimiento viene de %: corríjalo desde ese módulo.', case old.origen when 'compra' then 'una compra' when 'rescate' then 'un rescate' when 'caja' then 'la caja chica' else 'la bodega de soldadura' end;
  end if;
  return new;
end $$;

create table if not exists bodega_soldadura (
  id               uuid primary key default gen_random_uuid(),
  fecha            date not null default ((now() at time zone 'America/Guayaquil')::date),
  tipo             text not null check (tipo in ('transferencia','consumo','devolucion')),
  articulo_id      uuid not null references articulos(id),
  cantidad         numeric(14,3) not null check (cantidad > 0),
  costo_unitario   numeric(14,4) not null default 0,
  orden_trabajo_id uuid references ordenes_trabajo(id),
  trabajo_id       uuid references ot_trabajos(id),
  tecnico_id       uuid references tecnicos(id),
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
  check (tipo = 'consumo' or (orden_trabajo_id is null and trabajo_id is null)),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create index if not exists bodega_soldadura_art on bodega_soldadura (articulo_id) where not anulado;
create index if not exists bodega_soldadura_ot on bodega_soldadura (orden_trabajo_id) where not anulado;
comment on table bodega_soldadura is 'Bodega del taller de soldadura: transferencias desde la bodega principal (salen del kardex), consumos (por OT o generales) y devoluciones (vuelven al kardex).';
comment on column bodega_soldadura.tipo is 'transferencia (entra desde bodega principal) | consumo (lo usó soldadura) | devolucion (vuelve a bodega principal).';
comment on column bodega_soldadura.costo_unitario is 'Costo del kardex al momento del movimiento (solo artículos CONTABLE).';
comment on column bodega_soldadura.orden_trabajo_id is 'Consumo para una OT: suma al costo de la OT. Vacío = consumo general del taller.';
comment on column bodega_soldadura.movimiento_id is 'Salida (transferencia) o entrada (devolución) en el kardex de la bodega principal.';

do $$ begin perform aplicar_reglas_comunes(); end $$;
create or replace function ve_bodega_soldadura() returns boolean
language sql stable security definer set search_path = public as $$ select tiene_permiso('bodega') or es_jefe() or taller_lider() = 'soldadura' $$;
alter table bodega_soldadura enable row level security;
drop policy if exists leer on bodega_soldadura;
create policy leer on bodega_soldadura for select to authenticated using ((select ve_bodega_soldadura()));
grant select on bodega_soldadura to authenticated;
revoke insert, update, delete on bodega_soldadura from authenticated;

create or replace function _saldo_soldadura(p_art uuid) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(sum(case when tipo = 'transferencia' then cantidad else -cantidad end), 0) from bodega_soldadura where articulo_id = p_art and not anulado
$$;
create or replace function _costo_kardex(p_art uuid) returns numeric
language sql stable security definer set search_path = public as $$
  select case when a.tipo = 'CONTABLE' then coalesce((select costo from articulos_costos where articulo_id = a.id), 0) else 0 end from articulos a where a.id = p_art
$$;

-- Bodega principal → soldadura. p: { articulo_id, cantidad, fecha?, observacion? }
create or replace function transferir_a_soldadura(p jsonb) returns jsonb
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
  values (v_fecha, v_art, 0, v_c, 'Transferencia a bodega de soldadura' || coalesce(' · ' || nullif(trim(p->>'observacion'), ''), ''), 'transferencia') returning id into v_mov;
  insert into bodega_soldadura (fecha, tipo, articulo_id, cantidad, costo_unitario, movimiento_id, observacion)
  values (v_fecha, 'transferencia', v_art, v_c, _costo_kardex(v_art), v_mov, nullif(trim(p->>'observacion'), '')) returning id into v_id;
  return jsonb_build_object('id', v_id, 'saldo_soldadura', _saldo_soldadura(v_art), 'saldo_principal', v_saldo - v_c);
end $$;

-- Soldadura registra lo usado. p: { articulo_id, cantidad, orden_trabajo_id?, trabajo_id?, tecnico_id?, fecha?, observacion? }
create or replace function consumir_soldadura(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_art uuid := (p->>'articulo_id')::uuid; v_c numeric := _num(p->>'cantidad'); v_s numeric; v_id uuid; v_ot uuid := nullif(p->>'orden_trabajo_id', '')::uuid; v_tr ot_trabajos;
        v_fecha date := coalesce(nullif(p->>'fecha', '')::date, (now() at time zone 'America/Guayaquil')::date);
begin
  if not (taller_lider() = 'soldadura' or es_jefe()) then raise exception 'Lo usado en soldadura lo registra el líder de soldadura o el supervisor.'; end if;
  if coalesce(v_c, 0) <= 0 then raise exception 'Escriba la cantidad.'; end if;
  v_s := _saldo_soldadura(v_art);
  if v_s < v_c then raise exception 'Saldo insuficiente en la bodega de soldadura: hay % y se quiere usar %.', v_s, v_c; end if;
  if nullif(p->>'trabajo_id', '') is not null then
    select * into v_tr from ot_trabajos where id = (p->>'trabajo_id')::uuid and not anulado;
    if v_tr.id is null or v_tr.taller <> 'soldadura' then raise exception 'Elija un trabajo de soldadura.'; end if;
    v_ot := v_tr.orden_trabajo_id;
  end if;
  if v_ot is not null and not exists (select 1 from ordenes_trabajo where id = v_ot and not anulado and estado <> 'entregado') then
    raise exception 'La OT no está abierta.';
  end if;
  insert into bodega_soldadura (fecha, tipo, articulo_id, cantidad, costo_unitario, orden_trabajo_id, trabajo_id, tecnico_id, observacion)
  values (v_fecha, 'consumo', v_art, v_c, _costo_kardex(v_art), v_ot, v_tr.id, nullif(p->>'tecnico_id', '')::uuid, nullif(trim(p->>'observacion'), '')) returning id into v_id;
  return jsonb_build_object('id', v_id, 'saldo_soldadura', v_s - v_c);
end $$;

-- Soldadura devuelve a bodega principal (entra al kardex).
create or replace function devolver_de_soldadura(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_art uuid := (p->>'articulo_id')::uuid; v_c numeric := _num(p->>'cantidad'); v_s numeric; v_mov uuid; v_id uuid;
        v_fecha date := coalesce(nullif(p->>'fecha', '')::date, (now() at time zone 'America/Guayaquil')::date);
begin
  if not ve_bodega_soldadura() then raise exception 'No puede mover la bodega de soldadura.'; end if;
  if coalesce(v_c, 0) <= 0 then raise exception 'Escriba la cantidad.'; end if;
  v_s := _saldo_soldadura(v_art);
  if v_s < v_c then raise exception 'En la bodega de soldadura hay % y se quiere devolver %.', v_s, v_c; end if;
  perform set_config('taller.transferencia', 'si', true);
  insert into movimientos_inventario (fecha, articulo_id, entrada, salida, observacion, origen)
  values (v_fecha, v_art, v_c, 0, 'Devolución de bodega de soldadura' || coalesce(' · ' || nullif(trim(p->>'observacion'), ''), ''), 'transferencia') returning id into v_mov;
  insert into bodega_soldadura (fecha, tipo, articulo_id, cantidad, costo_unitario, movimiento_id, observacion)
  values (v_fecha, 'devolucion', v_art, v_c, _costo_kardex(v_art), v_mov, nullif(trim(p->>'observacion'), '')) returning id into v_id;
  return jsonb_build_object('id', v_id, 'saldo_soldadura', v_s - v_c);
end $$;

create or replace function anular_mov_soldadura(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare m bodega_soldadura;
begin
  select * into m from bodega_soldadura where id = p_id and not anulado for update;
  if m.id is null then raise exception 'Movimiento no encontrado.'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo.'; end if;
  if m.tipo = 'transferencia' and not tiene_permiso('bodega') then raise exception 'La transferencia la anula bodega.'; end if;
  if m.tipo <> 'transferencia' and not ve_bodega_soldadura() then raise exception 'No puede anular este movimiento.'; end if;
  if m.tipo = 'transferencia' and _saldo_soldadura(m.articulo_id) < m.cantidad then
    raise exception 'Ya se usó parte de esa transferencia: el saldo de soldadura quedaría negativo.';
  end if;
  if m.movimiento_id is not null then
    perform set_config('taller.transferencia', 'si', true);
    update movimientos_inventario set anulado = true, anulado_motivo = 'Bodega de soldadura: ' || trim(p_motivo) where id = m.movimiento_id;
  end if;
  update bodega_soldadura set anulado = true, anulado_motivo = trim(p_motivo) where id = m.id;
end $$;

create or replace view v_bodega_soldadura as
select m.id, m.fecha, m.tipo, m.articulo_id, a.codigo, a.nombre as articulo, a.tipo as articulo_tipo, m.cantidad,
       case when (select tiene_permiso('ver_costos') or es_jefe()) then m.costo_unitario end as costo_unitario,
       m.orden_trabajo_id, o.numero as ot_numero, ve.codigo as vehiculo, m.trabajo_id, tr.intervencion_nombre as trabajo, m.tecnico_id, t.codigo as tecnico,
       m.observacion, m.anulado, m.anulado_motivo, m.creado_en, u.nombre_completo as registrado_por
  from bodega_soldadura m join articulos a on a.id = m.articulo_id
  left join ordenes_trabajo o on o.id = m.orden_trabajo_id left join vehiculos ve on ve.id = o.vehiculo_id
  left join ot_trabajos tr on tr.id = m.trabajo_id left join tecnicos t on t.id = m.tecnico_id left join usuarios u on u.id = m.creado_por
 where (select ve_bodega_soldadura());
create or replace view v_saldos_soldadura as
select a.id as articulo_id, a.codigo, a.nombre,
       sum(case when m.tipo = 'transferencia' then m.cantidad else 0 end) as transferido,
       sum(case when m.tipo = 'consumo' then m.cantidad else 0 end) as consumido,
       sum(case when m.tipo = 'devolucion' then m.cantidad else 0 end) as devuelto,
       sum(case when m.tipo = 'transferencia' then m.cantidad else -m.cantidad end) as saldo
  from bodega_soldadura m join articulos a on a.id = m.articulo_id
 where not m.anulado and (select ve_bodega_soldadura())
 group by a.id, a.codigo, a.nombre;
grant select on v_bodega_soldadura, v_saldos_soldadura to authenticated;

-- Lo consumido para una OT suma al costo de la OT (repuestos de soldadura) y del trabajo.
create or replace view v_ot_costos as
select o.id as orden_trabajo_id,
       coalesce(r.mec, 0) as repuestos_mecanica, round(coalesce(r.sol, 0) + coalesce(bs.v, 0), 2) as repuestos_soldadura,
       coalesce(te.mec, 0) as terceros_mecanica, coalesce(te.sol, 0) as terceros_soldadura,
       coalesce(mo.mec, 0) as mano_obra_mecanica, coalesce(mo.sol, 0) as mano_obra_soldadura,
       coalesce(mo.sin_tarifa, 0) as horas_sin_tarifa,
       round(coalesce(r.mec, 0) + coalesce(te.mec, 0) + coalesce(mo.mec, 0), 2) as total_mecanica,
       round(coalesce(r.sol, 0) + coalesce(bs.v, 0) + coalesce(te.sol, 0) + coalesce(mo.sol, 0), 2) as total_soldadura,
       round(coalesce(r.mec, 0) + coalesce(r.sol, 0) + coalesce(bs.v, 0) + coalesce(te.mec, 0) + coalesce(te.sol, 0) + coalesce(mo.mec, 0) + coalesce(mo.sol, 0), 2) as total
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
 where (select tiene_permiso('ver_costos'));

create or replace view v_costos_trabajo as
select tr.id as trabajo_id, tr.orden_trabajo_id, tr.taller,
       round(coalesce(r.v, 0) + coalesce(bs.v, 0), 2) as repuestos, coalesce(te.v, 0) as terceros, coalesce(mo.v, 0) as mano_obra,
       round(coalesce(r.v, 0) + coalesce(bs.v, 0) + coalesce(te.v, 0) + coalesce(mo.v, 0), 2) as total
  from ot_trabajos tr
  left join lateral (
    select round(sum((rp.cantidad - coalesce((select sum(d.cantidad) from ot_repuestos_devoluciones d where d.repuesto_id = rp.id and not d.anulado), 0))
                     * case when a.tipo = 'CONTABLE' then rp.costo_unitario else 0 end), 2) as v
      from ot_repuestos rp join articulos a on a.id = rp.articulo_id where rp.trabajo_id = tr.id and not rp.anulado) r on true
  left join lateral (select round(sum(m.cantidad * m.costo_unitario), 2) as v from bodega_soldadura m where m.trabajo_id = tr.id and m.tipo = 'consumo' and not m.anulado) bs on true
  left join lateral (
    select round(sum(coalesce(t.factura_valor, t.monto_aprobado, 0)), 2) as v
      from ot_terceros t where t.trabajo_id = tr.id and not t.anulado and t.estado <> 'cotizando') te on true
  left join lateral (
    select round(sum(tt.horas * coalesce(tf.tarifa_hora, 0)), 2) as v
      from ot_trabajo_tecnicos tt
      left join lateral (select tarifa_hora from tarifas_tecnico x where x.tecnico_id = tt.tecnico_id and not x.anulado
                          and x.vigente_desde <= coalesce(tr.terminado_en, now())::date order by x.vigente_desde desc limit 1) tf on true
     where tt.trabajo_id = tr.id and not tt.anulado) mo on true
 where not tr.anulado and tr.estado <> 'no_realizado' and (select tiene_permiso('ver_costos'));

-- ------------------------------------------------- 3. Horas extras
insert into configuracion (clave, valor, tipo_dato, descripcion) values
 ('recargo_horas_extras', '50', 'numero', 'Recargo por defecto de las horas extras (%). Hoy siempre 50 %; el maestro puede marcar alguna al 100 %.'),
 ('nomina_piso0_pct', '100', 'numero', 'Nómina: indicador (%) desde el que se gana el PISO 0. Debajo queda solo la base.'),
 ('nomina_piso1_pct', '120', 'numero', 'Nómina: indicador (%) desde el que se gana el PISO 1.'),
 ('nomina_piso2_pct', '150', 'numero', 'Nómina: indicador (%) desde el que se gana el PISO 2.')
on conflict (clave) do nothing;

create table if not exists horas_extras (
  id               uuid primary key default gen_random_uuid(),
  fecha            date not null,
  tecnico_id       uuid not null references tecnicos(id),
  horas            numeric(5,2) not null check (horas > 0 and horas <= 16),
  recargo          integer not null default 50 check (recargo in (50, 100)),
  motivo           text not null,
  orden_trabajo_id uuid references ordenes_trabajo(id),
  estado           text not null default 'registrada' check (estado in ('registrada','validada','rechazada')),
  validado_por     uuid references usuarios(id),
  validado_en      timestamptz,
  comentario       text,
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
create index if not exists horas_extras_tec on horas_extras (tecnico_id, fecha) where not anulado;
comment on table horas_extras is 'Horas extras del personal del taller. Las registra Gestión de personal y las valida el maestro; solo las validadas entran a la nómina.';
comment on column horas_extras.recargo is '50 o 100 (%). Por defecto el parámetro recargo_horas_extras; solo el maestro lo cambia.';
comment on column horas_extras.estado is 'registrada → validada / rechazada (maestro).';
do $$ begin perform aplicar_reglas_comunes(); end $$;
alter table horas_extras enable row level security;
drop policy if exists leer on horas_extras;
create policy leer on horas_extras for select to authenticated using ((select tiene_permiso('gestion_personal')) or tecnico_id = (select tecnico_actual()));
grant select on horas_extras to authenticated;
revoke insert, update, delete on horas_extras from authenticated;

-- p: { tecnico_id, fecha, horas, motivo, recargo?, orden_trabajo_id? }
create or replace function registrar_horas_extras(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_def int := parametro_num('recargo_horas_extras', 50)::int; v_rec int := coalesce(nullif(p->>'recargo', '')::int, v_def); v_id uuid;
        v_fecha date := (p->>'fecha')::date;
begin
  if not tiene_permiso('gestion_personal') then raise exception 'Las horas extras se registran en Gestión de personal.'; end if;
  if v_rec <> v_def and not es_maestro() then raise exception 'Solo el maestro cambia el recargo de las horas extras (por defecto % %%).', v_def; end if;
  if v_fecha is null or v_fecha > (now() at time zone 'America/Guayaquil')::date then raise exception 'Elija una fecha que no sea futura.'; end if;
  if coalesce(_num(p->>'horas'), 0) <= 0 then raise exception 'Escriba las horas extras.'; end if;
  if coalesce(trim(p->>'motivo'), '') = '' then raise exception 'Escriba el motivo (qué se hizo).'; end if;
  if mes_cerrado(v_fecha) then raise exception 'El mes de esa fecha ya está cerrado.'; end if;
  insert into horas_extras (fecha, tecnico_id, horas, recargo, motivo, orden_trabajo_id)
  values (v_fecha, (p->>'tecnico_id')::uuid, _num(p->>'horas'), v_rec, trim(p->>'motivo'), nullif(p->>'orden_trabajo_id', '')::uuid) returning id into v_id;
  return v_id;
end $$;

-- El maestro valida o rechaza; puede cambiar el recargo al validar.
create or replace function validar_horas_extras(p_ids uuid[], p_validar boolean, p_comentario text default null, p_recargo integer default null) returns integer
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if not es_maestro() then raise exception 'Las horas extras las valida el maestro.'; end if;
  if not p_validar and coalesce(trim(p_comentario), '') = '' then raise exception 'Escriba por qué se rechazan.'; end if;
  if p_recargo is not null and p_recargo not in (50, 100) then raise exception 'El recargo es 50 o 100 %%.'; end if;
  if exists (select 1 from horas_extras h join nomina_lineas l on l.tecnico_id = h.tecnico_id join nominas n2 on n2.id = l.nomina_id
              where h.id = any(p_ids) and n2.estado = 'cerrada' and not n2.anulado and h.fecha between n2.desde and n2.hasta) then
    raise exception 'Alguna de esas horas ya está en una nómina cerrada.';
  end if;
  update horas_extras set estado = case when p_validar then 'validada' else 'rechazada' end, recargo = coalesce(p_recargo, recargo),
         validado_por = usuario_actual(), validado_en = now(), comentario = nullif(trim(p_comentario), '')
   where id = any(p_ids) and not anulado;
  get diagnostics n = row_count;
  return n;
end $$;

create or replace function anular_horas_extras(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not tiene_permiso('gestion_personal') then raise exception 'Solo Gestión de personal.'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo.'; end if;
  update horas_extras set anulado = true, anulado_motivo = trim(p_motivo) where id = p_id and not anulado and (estado <> 'validada' or es_maestro());
  if not found then raise exception 'Una hora extra ya validada solo la anula el maestro.'; end if;
end $$;

-- Sugerencia: según la asistencia, quién salió después del fin de su turno (y no tiene horas extras registradas ese día).
create or replace function sugerir_horas_extras(p_desde date, p_hasta date) returns table (tecnico_id uuid, codigo text, nombres text, fecha date, turno text, fin_turno time, hora_salida time, horas numeric)
language sql stable security definer set search_path = public as $$
  select t.id, t.codigo, t.nombres, a.fecha, tu.nombre, tu.hora_fin, a.hora_salida,
         round(floor(extract(epoch from (a.hora_salida - tu.hora_fin)) / 900) / 4.0, 2)
    from asistencia a join tecnicos t on t.id = a.tecnico_id join turnos tu on tu.id = coalesce(a.turno_id, t.turno_id)
   where (select tiene_permiso('gestion_personal')) and a.fecha between p_desde and p_hasta
     and a.estado in ('presente','atraso') and a.hora_salida is not null and tu.hora_fin > tu.hora_inicio
     and a.hora_salida >= tu.hora_fin + interval '15 minutes'
     and not exists (select 1 from horas_extras h where h.tecnico_id = a.tecnico_id and h.fecha = a.fecha and not h.anulado)
   order by a.fecha desc, t.codigo
$$;

create or replace view v_horas_extras as
select h.*, t.codigo, t.nombres, t.especialidad, o.numero as ot_numero, uv.nombre_completo as validado_por_nombre, uc.nombre_completo as registrado_por
  from horas_extras h join tecnicos t on t.id = h.tecnico_id left join ordenes_trabajo o on o.id = h.orden_trabajo_id
  left join usuarios uv on uv.id = h.validado_por left join usuarios uc on uc.id = h.creado_por
 where (select tiene_permiso('gestion_personal')) or h.tecnico_id = (select tecnico_actual());
grant select on v_horas_extras to authenticated;

-- ------------------------------------------------- 4. Nómina (solo maestro)
create table if not exists tecnicos_nomina (
  id                 uuid primary key default gen_random_uuid(),
  tecnico_id         uuid not null unique references tecnicos(id),
  sueldo_base        numeric(10,2) not null default 0 check (sueldo_base >= 0),
  bono_piso0         numeric(10,2) not null default 0 check (bono_piso0 >= 0),
  bono_piso1         numeric(10,2) not null default 0 check (bono_piso1 >= 0),
  bono_piso2         numeric(10,2) not null default 0 check (bono_piso2 >= 0),
  incentivo_noche    numeric(10,2) not null default 0 check (incentivo_noche >= 0),
  aplica_bono        boolean not null default true,
  acta_herramientas  date,
  observacion        text,
  creado_en          timestamptz not null default now(),
  creado_por         uuid references usuarios(id),
  actualizado_en     timestamptz,
  actualizado_por    uuid references usuarios(id)
);
comment on table tecnicos_nomina is 'Esquema de pago variable de cada técnico (solo el maestro lo ve): base, bonos por piso, incentivo nocturno.';
comment on column tecnicos_nomina.bono_piso0 is 'Bonificación al llegar al PISO 0 (indicador ≥ 100 %).';
comment on column tecnicos_nomina.bono_piso1 is 'Se suma al piso 0 al llegar al PISO 1 (≥ 120 %).';
comment on column tecnicos_nomina.bono_piso2 is 'Se suma a los pisos 0 y 1 al llegar al PISO 2 (≥ 150 %).';
comment on column tecnicos_nomina.aplica_bono is 'No = solo base (no aplica el pago por producción).';

create table if not exists nominas (
  id                  uuid primary key default gen_random_uuid(),
  desde               date not null,
  hasta               date not null,
  titulo              text not null,
  estado              text not null default 'borrador' check (estado in ('borrador','cerrada')),
  piso0_pct           numeric(6,2) not null,
  piso1_pct           numeric(6,2) not null,
  piso2_pct           numeric(6,2) not null,
  cerrada_por         uuid references usuarios(id),
  cerrada_en          timestamptz,
  observacion         text,
  anulado             boolean not null default false,
  anulado_motivo      text,
  anulado_por         uuid references usuarios(id),
  anulado_en          timestamptz,
  creado_en           timestamptz not null default now(),
  creado_por          uuid references usuarios(id),
  actualizado_en      timestamptz,
  actualizado_por     uuid references usuarios(id),
  check (hasta >= desde),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create unique index if not exists nominas_periodo on nominas (desde, hasta) where not anulado;

create table if not exists nomina_lineas (
  id                  uuid primary key default gen_random_uuid(),
  nomina_id           uuid not null references nominas(id),
  tecnico_id          uuid not null references tecnicos(id),
  codigo              text,
  nombres             text,
  cargo               text,
  especialidad        text,
  fecha_ingreso       date,
  acta_herramientas   date,
  horas_presentes     numeric(8,2) not null default 0,
  horas_estandar      numeric(8,2) not null default 0,
  horas_imprevistos   numeric(8,2) not null default 0,
  indicador           numeric(6,1),
  piso_calculado      text not null,
  piso_manual         text check (piso_manual is null or piso_manual in ('BASE','PISO 0','PISO 1','PISO 2','NO APLICA')),
  piso_motivo         text,
  sueldo_base         numeric(10,2) not null default 0,
  variable            numeric(10,2) not null default 0,
  horas_extras_50     numeric(8,2) not null default 0,
  horas_extras_100    numeric(8,2) not null default 0,
  valor_hora          numeric(10,4) not null default 0,
  valor_horas_extras  numeric(10,2) not null default 0,
  incentivo_noche     numeric(10,2) not null default 0,
  ajuste              numeric(10,2) not null default 0,
  ajuste_motivo       text,
  total               numeric(10,2) not null default 0,
  observacion         text,
  creado_en           timestamptz not null default now(),
  creado_por          uuid references usuarios(id),
  actualizado_en      timestamptz,
  actualizado_por     uuid references usuarios(id),
  unique (nomina_id, tecnico_id),
  check (piso_manual is null or coalesce(length(trim(piso_motivo)),0) > 0),
  check (ajuste = 0 or coalesce(length(trim(ajuste_motivo)),0) > 0)
);
comment on table nominas is 'Nómina del taller por período (24 a 23 por defecto). Borrador se recalcula; cerrada queda fija para RRHH.';
comment on table nomina_lineas is 'Una línea por técnico: indicador de tiempo estándar, piso, base, variable, horas extras validadas, incentivo, ajuste y total.';
comment on column nomina_lineas.indicador is '(horas estándar + imprevistos aprobados) ÷ horas presentes × 100. Es la misma utilización de los tableros.';
comment on column nomina_lineas.piso_manual is 'Piso marcado a mano por el maestro (con motivo); si está vacío vale el calculado.';
comment on column nomina_lineas.valor_hora is 'Sueldo base ÷ 30 ÷ 8 (como la hoja HE).';

do $$ begin perform aplicar_reglas_comunes(); end $$;
do $$
declare t text;
begin
  foreach t in array array['tecnicos_nomina','nominas','nomina_lineas'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists leer on %I', t);
    execute format('create policy leer on %I for select to authenticated using ((select es_maestro()))', t);
    execute format('grant select on %I to authenticated', t);
    execute format('revoke insert, update, delete on %I from authenticated', t);
  end loop;
end $$;

-- p: { tecnico_id, sueldo_base, bono_piso0, bono_piso1, bono_piso2, incentivo_noche, aplica_bono, acta_herramientas, observacion }
create or replace function guardar_esquema_nomina(p jsonb) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not es_maestro() then raise exception 'La nómina la maneja el maestro.'; end if;
  insert into tecnicos_nomina (tecnico_id, sueldo_base, bono_piso0, bono_piso1, bono_piso2, incentivo_noche, aplica_bono, acta_herramientas, observacion)
  values ((p->>'tecnico_id')::uuid, coalesce(_num(p->>'sueldo_base'), 0), coalesce(_num(p->>'bono_piso0'), 0), coalesce(_num(p->>'bono_piso1'), 0), coalesce(_num(p->>'bono_piso2'), 0),
          coalesce(_num(p->>'incentivo_noche'), 0), coalesce((p->>'aplica_bono')::boolean, true), nullif(p->>'acta_herramientas', '')::date, nullif(trim(p->>'observacion'), ''))
  on conflict (tecnico_id) do update set sueldo_base = excluded.sueldo_base, bono_piso0 = excluded.bono_piso0, bono_piso1 = excluded.bono_piso1, bono_piso2 = excluded.bono_piso2,
     incentivo_noche = excluded.incentivo_noche, aplica_bono = excluded.aplica_bono, acta_herramientas = excluded.acta_herramientas, observacion = excluded.observacion;
end $$;

create or replace function _piso(p_ind numeric, n nominas, p_aplica boolean) returns text
language sql immutable as $$
  select case when not p_aplica then 'NO APLICA' when p_ind is null or p_ind < n.piso0_pct then 'BASE'
              when p_ind < n.piso1_pct then 'PISO 0' when p_ind < n.piso2_pct then 'PISO 1' else 'PISO 2' end
$$;

-- Recalcula las líneas de una nómina en borrador (conserva lo que el maestro marcó a mano).
create or replace function _calcular_nomina(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare n nominas;
begin
  select * into n from nominas where id = p_id;
  insert into nomina_lineas (nomina_id, tecnico_id, piso_calculado)
  select n.id, t.id, 'BASE' from tecnicos t
   where t.activo and (exists (select 1 from tecnicos_nomina x where x.tecnico_id = t.id) or exists (select 1 from asistencia a where a.tecnico_id = t.id and a.fecha between n.desde and n.hasta))
  on conflict (nomina_id, tecnico_id) do nothing;
  update nomina_lineas l set codigo = t.codigo, nombres = t.nombres, cargo = t.cargo, especialidad = t.especialidad, fecha_ingreso = t.fecha_ingreso,
         acta_herramientas = x.acta_herramientas, horas_presentes = u.horas_presentes, horas_estandar = u.horas_estandar,
         horas_imprevistos = round(u.imprevistos_min / 60.0, 2), indicador = u.utilizacion,
         piso_calculado = _piso(u.utilizacion, n, coalesce(x.aplica_bono, true)),
         sueldo_base = coalesce(x.sueldo_base, 0), valor_hora = round(coalesce(x.sueldo_base, 0) / 30 / 8, 4),
         incentivo_noche = case when l.actualizado_en is null or l.incentivo_noche = 0 then coalesce(x.incentivo_noche, 0) else l.incentivo_noche end,
         horas_extras_50 = coalesce(h.h50, 0), horas_extras_100 = coalesce(h.h100, 0)
    from tecnicos t
    left join tecnicos_nomina x on x.tecnico_id = t.id
    left join lateral (select * from utilizacion_personal(n.desde, n.hasta) up where up.tecnico_id = t.id) u on true
    left join lateral (select sum(horas) filter (where recargo = 50) h50, sum(horas) filter (where recargo = 100) h100 from horas_extras
                        where tecnico_id = t.id and estado = 'validada' and not anulado and fecha between n.desde and n.hasta) h on true
   where l.nomina_id = n.id and t.id = l.tecnico_id;
  update nomina_lineas l set
         variable = case coalesce(l.piso_manual, l.piso_calculado) when 'PISO 0' then x.bono_piso0 when 'PISO 1' then x.bono_piso0 + x.bono_piso1
                         when 'PISO 2' then x.bono_piso0 + x.bono_piso1 + x.bono_piso2 else 0 end,
         valor_horas_extras = round(l.valor_hora * (l.horas_extras_50 * 1.5 + l.horas_extras_100 * 2), 2)
    from tecnicos_nomina x where x.tecnico_id = l.tecnico_id and l.nomina_id = n.id;
  update nomina_lineas set variable = 0, valor_horas_extras = 0 where nomina_id = n.id and not exists (select 1 from tecnicos_nomina x where x.tecnico_id = nomina_lineas.tecnico_id);
  update nomina_lineas set total = sueldo_base + variable + valor_horas_extras + incentivo_noche + ajuste where nomina_id = n.id;
end $$;

create or replace function generar_nomina(p_desde date, p_hasta date) returns uuid
language plpgsql security definer set search_path = public as $$
declare n nominas;
begin
  if not es_maestro() then raise exception 'La nómina la maneja el maestro.'; end if;
  select * into n from nominas where desde = p_desde and hasta = p_hasta and not anulado;
  if n.id is null then
    insert into nominas (desde, hasta, titulo, piso0_pct, piso1_pct, piso2_pct)
    values (p_desde, p_hasta, 'Nómina del taller ' || to_char(p_desde, 'DD/MM/YYYY') || ' al ' || to_char(p_hasta, 'DD/MM/YYYY'),
            parametro_num('nomina_piso0_pct', 100), parametro_num('nomina_piso1_pct', 120), parametro_num('nomina_piso2_pct', 150)) returning * into n;
  elsif n.estado = 'cerrada' then raise exception 'La nómina de ese período ya está cerrada.';
  else
    update nominas set piso0_pct = parametro_num('nomina_piso0_pct', 100), piso1_pct = parametro_num('nomina_piso1_pct', 120), piso2_pct = parametro_num('nomina_piso2_pct', 150) where id = n.id;
  end if;
  perform _calcular_nomina(n.id);
  return n.id;
end $$;

-- p: { piso_manual?, piso_motivo?, incentivo_noche?, ajuste?, ajuste_motivo?, observacion? }
create or replace function editar_linea_nomina(p_id uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare l nomina_lineas;
begin
  if not es_maestro() then raise exception 'La nómina la maneja el maestro.'; end if;
  select * into l from nomina_lineas where id = p_id;
  if (select estado from nominas where id = l.nomina_id) <> 'borrador' then raise exception 'La nómina está cerrada.'; end if;
  update nomina_lineas set piso_manual = nullif(p->>'piso_manual', ''), piso_motivo = nullif(trim(p->>'piso_motivo'), ''),
         incentivo_noche = coalesce(_num(p->>'incentivo_noche'), 0), ajuste = coalesce(_num(p->>'ajuste'), 0),
         ajuste_motivo = nullif(trim(p->>'ajuste_motivo'), ''), observacion = nullif(trim(p->>'observacion'), '')
   where id = p_id;
  perform _calcular_nomina(l.nomina_id);
end $$;

create or replace function cerrar_nomina(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not es_maestro() then raise exception 'La nómina la maneja el maestro.'; end if;
  if exists (select 1 from horas_extras h, nominas n where n.id = p_id and h.fecha between n.desde and n.hasta and h.estado = 'registrada' and not h.anulado) then
    raise exception 'Hay horas extras del período sin validar: valídelas o recháchelas antes de cerrar.';
  end if;
  perform _calcular_nomina(p_id);
  update nominas set estado = 'cerrada', cerrada_por = usuario_actual(), cerrada_en = now() where id = p_id and estado = 'borrador' and not anulado;
  if not found then raise exception 'La nómina no está en borrador.'; end if;
end $$;

create or replace function reabrir_nomina(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not es_maestro() then raise exception 'La nómina la maneja el maestro.'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo.'; end if;
  update nominas set estado = 'borrador', observacion = trim(coalesce(observacion || ' · ', '') || 'Reabierta: ' || trim(p_motivo)) where id = p_id and estado = 'cerrada';
  if not found then raise exception 'La nómina no está cerrada.'; end if;
end $$;

-- Resumen: totales, costo de la hora hombre y valor referencial de lo hecho en casa.
create or replace function resumen_nomina(p_id uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select case when es_maestro() then jsonb_build_object(
    'total', coalesce(sum(total), 0), 'base', coalesce(sum(sueldo_base), 0), 'variable', coalesce(sum(variable), 0),
    'horas_extras', coalesce(sum(valor_horas_extras), 0), 'incentivos', coalesce(sum(incentivo_noche), 0), 'ajustes', coalesce(sum(ajuste), 0),
    'horas_presentes', coalesce(sum(horas_presentes), 0), 'horas_estandar', coalesce(sum(horas_estandar), 0),
    'costo_hora_hombre', case when sum(horas_presentes) > 0 then round(sum(total) / sum(horas_presentes), 2) end,
    'valor_inhouse', case when sum(horas_presentes) > 0 then round(sum(horas_estandar) * sum(total) / sum(horas_presentes), 2) end,
    'por_taller', (select coalesce(jsonb_agg(jsonb_build_object('taller', especialidad, 'tecnicos', n, 'total', tot, 'horas_presentes', hp, 'horas_estandar', he,
                     'costo_hora_hombre', case when hp > 0 then round(tot / hp, 2) end, 'valor_inhouse', case when hp > 0 then round(he * tot / hp, 2) end)), '[]')
                     from (select especialidad, count(*) n, sum(total) tot, sum(horas_presentes) hp, sum(horas_estandar) he from nomina_lineas where nomina_id = p_id group by 1) x),
    'pisos', (select coalesce(jsonb_object_agg(p, c), '{}') from (select coalesce(piso_manual, piso_calculado) p, count(*) c from nomina_lineas where nomina_id = p_id group by 1) y))
  end from nomina_lineas where nomina_id = p_id
$$;

grant execute on function transferir_a_soldadura(jsonb), consumir_soldadura(jsonb), devolver_de_soldadura(jsonb), anular_mov_soldadura(uuid, text), ve_bodega_soldadura(),
      registrar_horas_extras(jsonb), validar_horas_extras(uuid[], boolean, text, integer), anular_horas_extras(uuid, text), sugerir_horas_extras(date, date),
      guardar_esquema_nomina(jsonb), generar_nomina(date, date), editar_linea_nomina(uuid, jsonb), cerrar_nomina(uuid), reabrir_nomina(uuid, text), resumen_nomina(uuid) to authenticated;
revoke execute on function transferir_a_soldadura(jsonb), consumir_soldadura(jsonb), devolver_de_soldadura(jsonb), anular_mov_soldadura(uuid, text),
       registrar_horas_extras(jsonb), validar_horas_extras(uuid[], boolean, text, integer), anular_horas_extras(uuid, text), sugerir_horas_extras(date, date),
       guardar_esquema_nomina(jsonb), generar_nomina(date, date), editar_linea_nomina(uuid, jsonb), cerrar_nomina(uuid), reabrir_nomina(uuid, text), resumen_nomina(uuid),
       _calcular_nomina(uuid), _saldo_soldadura(uuid), _costo_kardex(uuid) from public, anon;
