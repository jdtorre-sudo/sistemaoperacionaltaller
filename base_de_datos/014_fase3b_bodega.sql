set client_min_messages = warning;
-- =====================================================================
-- 014 · Fase 3b · Bodega y repuestos en la OT (segmento 6)
--   - El bodeguero agrega líneas de repuesto a la OT: artículo, cantidad,
--     técnico que retira y trabajo (o taller) al que va.
--   - Cada línea genera sola la salida en el kardex con la OT, el móvil y
--     el km del segmento 1. El S3 queda vacío para completarlo después.
--   - Corregir la cantidad actualiza la misma salida; anular la línea anula
--     la salida; la devolución genera una entrada enlazada a la OT.
--   - Costo: contables = cantidad × costo promedio vigente (se guarda en la
--     línea); extracontables sin costo. Solo lo ve quien tiene ver_costos.
-- Se puede ejecutar más de una vez.
-- =====================================================================

create table if not exists ot_repuestos (
  id                 uuid primary key default gen_random_uuid(),
  orden_trabajo_id   uuid not null references ordenes_trabajo(id),
  numero_linea       integer not null,
  articulo_id        uuid not null references articulos(id),
  cantidad           numeric(14,3) not null check (cantidad > 0),
  tecnico_id         uuid references tecnicos(id),
  trabajo_id         uuid references ot_trabajos(id),
  taller             text not null check (taller in ('mecanica','soldadura')),
  costo_unitario     numeric not null default 0,
  llanta             text,
  motivo_llanta      text,
  kit_embrague       text,
  frenos             text,
  aceite             text,
  inyeccion          text,
  observacion        text,
  movimiento_id      uuid references movimientos_inventario(id),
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
create index if not exists ot_repuestos_ot on ot_repuestos (orden_trabajo_id);

create table if not exists ot_repuestos_devoluciones (
  id                 uuid primary key default gen_random_uuid(),
  repuesto_id        uuid not null references ot_repuestos(id),
  cantidad           numeric(14,3) not null check (cantidad > 0),
  motivo             text not null check (length(trim(motivo)) > 0),
  movimiento_id      uuid references movimientos_inventario(id),
  anulado            boolean not null default false,
  anulado_motivo     text,
  anulado_por        uuid references usuarios(id),
  anulado_en         timestamptz,
  creado_en          timestamptz not null default now(),
  creado_por         uuid references usuarios(id),
  actualizado_en     timestamptz,
  actualizado_por    uuid references usuarios(id)
);
create index if not exists ot_repuestos_dev_rep on ot_repuestos_devoluciones (repuesto_id);

do $$ begin perform aplicar_reglas_comunes(); end $$;

-- Solo se escriben por las funciones de abajo; se leen por la vista v_ot_repuestos.
alter table ot_repuestos enable row level security;
alter table ot_repuestos_devoluciones enable row level security;
drop policy if exists leer on ot_repuestos;
drop policy if exists leer on ot_repuestos_devoluciones;
revoke all on ot_repuestos, ot_repuestos_devoluciones from authenticated, anon;

-- ------------------------------------------------- Despachos desde la OT: no se tocan desde Movimientos
-- Un movimiento que nació en la OT solo cambia de cantidad, artículo, OT o anulación
-- desde la propia OT. Sí se puede completar el S3, el E2 y la observación.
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

-- ------------------------------------------------- Funciones de bodega
-- Datos de la OT que van a la salida del kardex.
create or replace function _datos_ot_kardex(p_ot uuid, out numero text, out movil text, out vehiculo_id uuid, out km numeric)
language sql stable security definer set search_path = public as $$
  select o.numero, v.codigo, v.id, o.lectura
    from ordenes_trabajo o left join vehiculos v on v.id = o.vehiculo_id where o.id = p_ot
$$;

create or replace function _texto_salida(p_rep ot_repuestos) returns text
language sql stable security definer set search_path = public as $$
  select concat_ws(' · ', 'Despacho a ' || o.numero,
                   'retira ' || coalesce(te.codigo, te.nombres),
                   case when t.id is not null then 'trabajo ' || t.numero_linea || ' ' || t.intervencion_nombre
                        else 'taller ' || p_rep.taller end,
                   nullif(p_rep.observacion, ''))
    from ordenes_trabajo o
    left join tecnicos te on te.id = p_rep.tecnico_id
    left join ot_trabajos t on t.id = p_rep.trabajo_id
   where o.id = p_rep.orden_trabajo_id
$$;

-- Agrega una línea de repuesto a la OT y genera la salida del kardex.
-- p: {orden_trabajo_id, articulo_id, cantidad, tecnico_id, trabajo_id, taller, observacion,
--     llanta, motivo_llanta, kit_embrague, frenos, aceite, inyeccion}
create or replace function despachar_repuesto(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_ot uuid := (p->>'orden_trabajo_id')::uuid; v_rep ot_repuestos; v_trab ot_trabajos; d record;
        v_taller text; v_mov uuid; v_saldo numeric; v_tipo text; v_costo numeric;
begin
  if not tiene_permiso('bodega') then raise exception 'Solo bodega despacha repuestos.'; end if;
  if not ot_abierta(v_ot) then raise exception 'La OT está cerrada o anulada: ya no se le despachan repuestos.'; end if;
  if coalesce((p->>'cantidad')::numeric, 0) <= 0 then raise exception 'La cantidad debe ser mayor a 0.'; end if;
  select tipo into v_tipo from articulos where id = (p->>'articulo_id')::uuid and not anulado;
  if v_tipo is null then raise exception 'El artículo no existe.'; end if;
  if nullif(p->>'tecnico_id', '') is null then raise exception 'Elija el técnico que retira.'; end if;
  if nullif(p->>'trabajo_id', '') is not null then
    select * into v_trab from ot_trabajos where id = (p->>'trabajo_id')::uuid and orden_trabajo_id = v_ot and not anulado;
    if v_trab.id is null then raise exception 'El trabajo no pertenece a esta OT.'; end if;
    v_taller := v_trab.taller;
  else
    v_taller := p->>'taller';
    if coalesce(v_taller, '') not in ('mecanica','soldadura') then raise exception 'Elija el trabajo o el taller al que va el repuesto.'; end if;
  end if;
  v_costo := case when v_tipo = 'CONTABLE' then coalesce((select costo from articulos_costos where articulo_id = (p->>'articulo_id')::uuid), 0) else 0 end;

  perform set_config('taller.desde_ot', 'si', true);
  perform pg_advisory_xact_lock(hashtext('ot_repuestos' || v_ot::text));
  insert into ot_repuestos (orden_trabajo_id, numero_linea, articulo_id, cantidad, tecnico_id, trabajo_id, taller, costo_unitario,
                            llanta, motivo_llanta, kit_embrague, frenos, aceite, inyeccion, observacion)
  values (v_ot, coalesce((select max(numero_linea) from ot_repuestos where orden_trabajo_id = v_ot), 0) + 1,
          (p->>'articulo_id')::uuid, (p->>'cantidad')::numeric, (p->>'tecnico_id')::uuid, v_trab.id, v_taller, v_costo,
          nullif(trim(p->>'llanta'), ''), nullif(p->>'motivo_llanta', ''), nullif(p->>'kit_embrague', ''),
          nullif(p->>'frenos', ''), nullif(p->>'aceite', ''), nullif(p->>'inyeccion', ''), nullif(trim(p->>'observacion'), ''))
  returning * into v_rep;

  select * into d from _datos_ot_kardex(v_ot);
  insert into movimientos_inventario (fecha, articulo_id, salida, orden_trabajo_id, ot_referencia, movil, vehiculo_id, km,
                                      llanta, motivo_llanta, kit_embrague, frenos, aceite, inyeccion, observacion, origen)
  values ((now() at time zone 'America/Guayaquil')::date, v_rep.articulo_id, v_rep.cantidad, v_ot, d.numero, d.movil, d.vehiculo_id, d.km,
          v_rep.llanta, v_rep.motivo_llanta, v_rep.kit_embrague, v_rep.frenos, v_rep.aceite, v_rep.inyeccion, _texto_salida(v_rep), 'ot')
  returning id into v_mov;
  update ot_repuestos set movimiento_id = v_mov where id = v_rep.id;

  select saldo into v_saldo from v_saldos_articulo where id = v_rep.articulo_id;
  return jsonb_build_object('id', v_rep.id, 'numero_linea', v_rep.numero_linea, 'saldo', v_saldo);
end $$;

-- Corrige una línea: cantidad, técnico, trabajo/taller y datos de componente. Actualiza la misma salida.
create or replace function editar_repuesto(p_id uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_rep ot_repuestos; v_trab ot_trabajos; v_taller text; v_dev numeric; v_saldo numeric;
begin
  if not tiene_permiso('bodega') then raise exception 'Solo bodega corrige repuestos.'; end if;
  select * into v_rep from ot_repuestos where id = p_id;
  if v_rep.id is null or v_rep.anulado then raise exception 'La línea no existe o está anulada.'; end if;
  if not ot_abierta(v_rep.orden_trabajo_id) then raise exception 'La OT está cerrada o anulada: ya no se modifica.'; end if;
  if coalesce((p->>'cantidad')::numeric, 0) <= 0 then raise exception 'La cantidad debe ser mayor a 0.'; end if;
  select coalesce(sum(cantidad), 0) into v_dev from ot_repuestos_devoluciones where repuesto_id = p_id and not anulado;
  if (p->>'cantidad')::numeric < v_dev then
    raise exception 'Ya se devolvieron % unidades: la cantidad no puede ser menor.', v_dev;
  end if;
  if nullif(p->>'trabajo_id', '') is not null then
    select * into v_trab from ot_trabajos where id = (p->>'trabajo_id')::uuid and orden_trabajo_id = v_rep.orden_trabajo_id and not anulado;
    if v_trab.id is null then raise exception 'El trabajo no pertenece a esta OT.'; end if;
    v_taller := v_trab.taller;
  else
    v_taller := coalesce(nullif(p->>'taller', ''), v_rep.taller);
  end if;
  perform set_config('taller.desde_ot', 'si', true);
  update ot_repuestos set cantidad = (p->>'cantidad')::numeric,
         tecnico_id = coalesce(nullif(p->>'tecnico_id', '')::uuid, tecnico_id), trabajo_id = v_trab.id, taller = v_taller,
         llanta = nullif(trim(p->>'llanta'), ''), motivo_llanta = nullif(p->>'motivo_llanta', ''), kit_embrague = nullif(p->>'kit_embrague', ''),
         frenos = nullif(p->>'frenos', ''), aceite = nullif(p->>'aceite', ''), inyeccion = nullif(p->>'inyeccion', ''),
         observacion = nullif(trim(p->>'observacion'), '')
   where id = p_id returning * into v_rep;
  update movimientos_inventario set salida = v_rep.cantidad, llanta = v_rep.llanta, motivo_llanta = v_rep.motivo_llanta,
         kit_embrague = v_rep.kit_embrague, frenos = v_rep.frenos, aceite = v_rep.aceite, inyeccion = v_rep.inyeccion,
         observacion = _texto_salida(v_rep)
   where id = v_rep.movimiento_id;
  select saldo into v_saldo from v_saldos_articulo where id = v_rep.articulo_id;
  return jsonb_build_object('id', v_rep.id, 'saldo', v_saldo);
end $$;

-- Anula la línea, su salida y sus devoluciones.
create or replace function anular_repuesto(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare v_rep ot_repuestos;
begin
  if not tiene_permiso('bodega') then raise exception 'Solo bodega anula repuestos.'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo de la anulación.'; end if;
  select * into v_rep from ot_repuestos where id = p_id;
  if v_rep.id is null or v_rep.anulado then raise exception 'La línea no existe o ya está anulada.'; end if;
  if not ot_abierta(v_rep.orden_trabajo_id) then raise exception 'La OT está cerrada o anulada: ya no se modifica.'; end if;
  perform set_config('taller.desde_ot', 'si', true);
  update movimientos_inventario set anulado = true, anulado_motivo = 'Línea de repuesto anulada en la OT: ' || trim(p_motivo)
   where not anulado and (id = v_rep.movimiento_id or id in (select movimiento_id from ot_repuestos_devoluciones where repuesto_id = p_id and not anulado));
  update ot_repuestos_devoluciones set anulado = true, anulado_motivo = 'Línea anulada: ' || trim(p_motivo) where repuesto_id = p_id and not anulado;
  update ot_repuestos set anulado = true, anulado_motivo = trim(p_motivo) where id = p_id;
end $$;

-- Devolución a bodega: entrada enlazada a la misma OT; resta de la línea.
create or replace function devolver_repuesto(p_id uuid, p_cantidad numeric, p_motivo text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_rep ot_repuestos; v_dev numeric; d record; v_mov uuid; v_saldo numeric;
begin
  if not tiene_permiso('bodega') then raise exception 'Solo bodega registra devoluciones.'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo de la devolución.'; end if;
  if coalesce(p_cantidad, 0) <= 0 then raise exception 'La cantidad debe ser mayor a 0.'; end if;
  select * into v_rep from ot_repuestos where id = p_id;
  if v_rep.id is null or v_rep.anulado then raise exception 'La línea no existe o está anulada.'; end if;
  if not ot_abierta(v_rep.orden_trabajo_id) then raise exception 'La OT está cerrada o anulada: ya no se modifica.'; end if;
  select coalesce(sum(cantidad), 0) into v_dev from ot_repuestos_devoluciones where repuesto_id = p_id and not anulado;
  if v_dev + p_cantidad > v_rep.cantidad then
    raise exception 'Solo se pueden devolver % unidades (despachadas %, ya devueltas %).', v_rep.cantidad - v_dev, v_rep.cantidad, v_dev;
  end if;
  perform set_config('taller.desde_ot', 'si', true);
  select * into d from _datos_ot_kardex(v_rep.orden_trabajo_id);
  insert into movimientos_inventario (fecha, articulo_id, entrada, orden_trabajo_id, ot_referencia, movil, vehiculo_id, observacion, origen)
  values ((now() at time zone 'America/Guayaquil')::date, v_rep.articulo_id, p_cantidad, v_rep.orden_trabajo_id, d.numero, d.movil, d.vehiculo_id,
          'Devolución de ' || d.numero || ' (línea ' || v_rep.numero_linea || '): ' || trim(p_motivo), 'ot')
  returning id into v_mov;
  insert into ot_repuestos_devoluciones (repuesto_id, cantidad, motivo, movimiento_id) values (p_id, p_cantidad, trim(p_motivo), v_mov);
  select saldo into v_saldo from v_saldos_articulo where id = v_rep.articulo_id;
  return jsonb_build_object('saldo', v_saldo);
end $$;

-- ------------------------------------------------- Vistas
drop view if exists v_ot_repuestos;
drop view if exists v_bodega_ot;

-- Líneas de repuesto de una OT (costos solo con ver_costos).
create view v_ot_repuestos as
select r.id, r.orden_trabajo_id, r.numero_linea, r.articulo_id, a.codigo, a.nombre as articulo, a.tipo,
       r.cantidad, coalesce(dv.devuelto, 0) as devuelto, r.cantidad - coalesce(dv.devuelto, 0) as neto,
       r.tecnico_id, te.codigo as tecnico_codigo, te.nombres as tecnico_nombre,
       r.trabajo_id, t.numero_linea as trabajo_linea, t.sistema_nombre as trabajo_sistema, t.intervencion_nombre as trabajo_intervencion,
       r.taller, r.llanta, r.motivo_llanta, r.kit_embrague, r.frenos, r.aceite, r.inyeccion, r.observacion,
       r.movimiento_id, m.fecha, m.s3, coalesce(u.nombre_completo, '') as despachado_por, r.creado_en,
       r.anulado, r.anulado_motivo,
       coalesce(dv.detalle, '[]'::jsonb) as devoluciones,
       case when (select tiene_permiso('ver_costos')) and a.tipo = 'CONTABLE' then r.costo_unitario end as costo_unitario,
       case when (select tiene_permiso('ver_costos')) and a.tipo = 'CONTABLE'
            then round((r.cantidad - coalesce(dv.devuelto, 0)) * r.costo_unitario, 2) end as costo_total
  from ot_repuestos r
  join articulos a on a.id = r.articulo_id
  left join tecnicos te on te.id = r.tecnico_id
  left join ot_trabajos t on t.id = r.trabajo_id
  left join movimientos_inventario m on m.id = r.movimiento_id
  left join usuarios u on u.id = r.creado_por
  left join lateral (
    select sum(d.cantidad) as devuelto,
           jsonb_agg(jsonb_build_object('cantidad', d.cantidad, 'motivo', d.motivo, 'fecha', d.creado_en) order by d.creado_en) as detalle
      from ot_repuestos_devoluciones d where d.repuesto_id = r.id and not d.anulado) dv on true
 where (select rol_actual()) is not null;

-- Tablero de bodega: OT abiertas con sus repuestos.
create view v_bodega_ot as
select o.id, o.numero, o.estado, o.motivo_ingreso, o.fecha_apertura, o.lectura, o.fabricacion_descripcion, o.fabricacion_cantidad,
       v.codigo, v.placa, tv.nombre as tipo_vehiculo,
       floor(extract(epoch from (now() - o.fecha_apertura)) / 86400)::int as dias_abierta,
       (o.estado = 'esperando_repuestos') as esperando_repuestos,
       (select count(*) from ot_repuestos r where r.orden_trabajo_id = o.id and not r.anulado) as lineas_repuesto,
       (select count(*) from ot_trabajos t where t.orden_trabajo_id = o.id and not t.anulado and t.taller = 'mecanica') as trabajos_mecanica,
       (select count(*) from ot_trabajos t where t.orden_trabajo_id = o.id and not t.anulado and t.taller = 'soldadura') as trabajos_soldadura,
       (select max(r.creado_en) from ot_repuestos r where r.orden_trabajo_id = o.id and not r.anulado) as ultimo_despacho
  from ordenes_trabajo o
  left join vehiculos v on v.id = o.vehiculo_id
  left join tipos_vehiculo tv on tv.id = v.tipo_vehiculo_id
 where o.estado <> 'entregado' and not o.anulado and coalesce(o.formato, 'segmentos') = 'segmentos'
   and (select rol_actual()) is not null;

grant select on v_ot_repuestos, v_bodega_ot to authenticated;
grant execute on function despachar_repuesto(jsonb), editar_repuesto(uuid, jsonb), anular_repuesto(uuid, text),
      devolver_repuesto(uuid, numeric, text) to authenticated;
revoke execute on function despachar_repuesto(jsonb), editar_repuesto(uuid, jsonb), anular_repuesto(uuid, text),
       devolver_repuesto(uuid, numeric, text), _datos_ot_kardex(uuid), _texto_salida(ot_repuestos) from public, anon;

-- ------------------------------------------------- Diccionario de datos
comment on table ot_repuestos is 'Segmento 6 de la OT: repuestos e insumos despachados por bodega. Cada línea genera su salida en el kardex (movimiento_id).';
comment on column ot_repuestos.tecnico_id is 'Técnico que retiró el repuesto en ventanilla.';
comment on column ot_repuestos.trabajo_id is 'Trabajo de la OT (segmento 4 o 5) al que va el repuesto. Vacío si no corresponde a un trabajo concreto.';
comment on column ot_repuestos.taller is 'mecanica | soldadura. Sale del trabajo, o lo elige el bodeguero.';
comment on column ot_repuestos.costo_unitario is 'Costo promedio usado al despachar (solo contables; extracontables = 0, sin costo).';
comment on table ot_repuestos_devoluciones is 'Devoluciones a bodega de una línea de repuesto: cada una genera una entrada en el kardex enlazada a la OT.';

notify pgrst, 'reload schema';
