-- =====================================================================================================
-- 128 · Tanda de 7 pedidos:
--  1) Compras: en la recepción, cada artículo con SU documento (nota de entrega, guía de remisión, factura…).
--  2) OT con 3 cierres: mecánica (jefe de patio), soldadura y bodega (valida los repuestos). Cada cierre bloquea lo suyo.
--  4) OT de CUADRILLA: tipo de OT nuevo; la abre el controlista con el permiso «Abrir OT de cuadrilla» (Eddy Rodríguez).
--  5) Ingresos al sistema: quién entró, cuándo, desde qué equipo, y qué hizo (bitácora) — lo ve el maestro.
--  (3, 6 y 7 son solo de pantalla: filtros de Bodega, historial del técnico y técnicos del reporte de WhatsApp.)
--  Nada se borra: los cierres se reabren con motivo (quedan anulados). Ejecutar después del 127. Se puede repetir sin daño.
-- =====================================================================================================
set statement_timeout = 0;

-- ================================================================ 1) Documento por artículo en la recepción
alter table compras_recepciones add column if not exists documento_tipo text;
alter table compras_recepcion_items add column if not exists documento_tipo text;
alter table compras_recepcion_items add column if not exists documento text;
do $$ begin
  alter table compras_recepcion_items add constraint compras_recepcion_items_doc_tipo_check check (documento_tipo is null or documento_tipo in ('factura','nota_entrega','guia_remision','liquidacion','otro'));
exception when duplicate_object then null; end $$;
comment on column compras_recepcion_items.documento_tipo is '128: factura | nota_entrega | guia_remision | liquidacion | otro. Cada artículo puede llegar con un documento distinto.';
comment on column compras_recepcion_items.documento is '128: número del documento con el que llegó este artículo.';

create or replace function _doc_compra(p_tipo text, p_numero text) returns text
language sql immutable as $$
  select case when nullif(trim(p_numero), '') is null then null
    else coalesce(case p_tipo when 'factura' then 'Fact. ' when 'nota_entrega' then 'NE ' when 'guia_remision' then 'Guía ' when 'liquidacion' then 'Liq. ' else '' end, '') || trim(p_numero) end
$$;

CREATE OR REPLACE FUNCTION public.recibir_compra(p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_smov uuid; v_doc text; v_tipo text; v compras_solicitudes; v_rec uuid; x jsonb; l compras_lineas; v_pend numeric; v_mov uuid; v_prov text; v_precio numeric; n int := 0; nk int := 0;
        v_fecha date := coalesce(nullif(p->>'fecha', '')::date, (now() at time zone 'America/Guayaquil')::date);
begin
  v := _compra((p->>'solicitud_id')::uuid);
  if not (tiene_permiso('compras') or tiene_permiso('bodega') or (v.bodega_destino = 'soldadura' and tiene_permiso('bodega_soldadura'))) then raise exception 'La recepción la registra bodega o compras.'; end if;
  if v.estado not in ('aprobado','ordenado','recibido_parcial') then raise exception 'La compra no está aprobada o ya se recibió completa.'; end if;
  if v_fecha > (now() at time zone 'America/Guayaquil')::date then raise exception 'La fecha de recepción no puede ser futura.'; end if;
  select pr.nombre into v_prov from compras_cotizaciones c join proveedores pr on pr.id = c.proveedor_id where c.id = v.cotizacion_id;
  insert into compras_recepciones (solicitud_id, fecha, documento_tipo, documento, e2, observacion)
  values (v.id, v_fecha, nullif(p->>'documento_tipo', ''), nullif(trim(p->>'documento'), ''), nullif(trim(p->>'e2'), ''), nullif(trim(p->>'observacion'), '')) returning id into v_rec;
  perform set_config('taller.compra', 'si', true);
  for x in select * from jsonb_array_elements(coalesce(p->'items', '[]'::jsonb)) loop
    continue when coalesce(_num(x->>'cantidad'), 0) <= 0;
    select * into l from compras_lineas where id = (x->>'linea_id')::uuid and solicitud_id = v.id and not anulado;
    if l.id is null then raise exception 'Línea no válida.'; end if;
    v_pend := _pendiente_linea(l.id);
    if _num(x->>'cantidad') > v_pend then raise exception 'De “%” faltan recibir % y está recibiendo %.', l.descripcion, v_pend, _num(x->>'cantidad'); end if;
    v_mov := null; v_smov := null;
    -- 128: cada ítem puede venir con su propio documento (nota de entrega, guía, factura…); si no, va el general
    v_tipo := coalesce(nullif(x->>'documento_tipo', ''), nullif(p->>'documento_tipo', ''));
    if v_tipo is not null and v_tipo not in ('factura','nota_entrega','guia_remision','liquidacion','otro') then raise exception 'Tipo de documento no válido.'; end if;
    v_doc := _doc_compra(v_tipo, coalesce(nullif(trim(x->>'documento'), ''), nullif(trim(p->>'documento'), '')));
    -- 101: lo que compra la bodega de soldadura entra a SU kardex
    if v.bodega_destino = 'soldadura' and l.soldadura_articulo_id is not null then
      select precio_unitario into v_precio from compras_cotizacion_items where cotizacion_id = v.cotizacion_id and linea_id = l.id;
      insert into soldadura_movimientos (fecha, articulo_id, entrada, origen, costo_unitario, documento, observacion, proveedor)
      values (v_fecha, l.soldadura_articulo_id, _num(x->>'cantidad'), 'compra', v_precio, v_doc,
              case when v.tipo = 'reparacion' then 'Reparación ' else 'Compra ' end || v.numero || coalesce(' · OC ' || v.oc_numero, ''), v_prov)
      returning id into v_smov;
      nk := nk + 1;
    elsif l.articulo_id is not null and v.bodega_destino = 'matriz' then
      insert into movimientos_inventario (fecha, articulo_id, entrada, salida, proveedor, factura, e2, observacion, origen, vehiculo_id)
      values (v_fecha, l.articulo_id, _num(x->>'cantidad'), 0, v_prov, v_doc, nullif(trim(p->>'e2'), ''),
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
    insert into compras_recepcion_items (recepcion_id, linea_id, cantidad, movimiento_id, soldadura_movimiento_id, documento_tipo, documento)
    values (v_rec, l.id, _num(x->>'cantidad'), v_mov, v_smov, v_tipo, coalesce(nullif(trim(x->>'documento'), ''), nullif(trim(p->>'documento'), '')));
    n := n + 1;
  end loop;
  if n = 0 then raise exception 'Ponga la cantidad recibida de al menos una línea.'; end if;
  perform _estado_recepcion(v.id);
  return jsonb_build_object('id', v_rec, 'lineas', n, 'entradas_kardex', nk, 'estado', (select estado from compras_solicitudes where id = v.id));
end $function$;

-- Corregir o poner después el documento de un artículo ya recibido (compras o bodega).
create or replace function documento_item_recepcion(p_id uuid, p_tipo text, p_numero text) returns void
language plpgsql security definer set search_path = public as $$
declare ri compras_recepcion_items; v_anulada boolean; v compras_solicitudes;
begin
  select * into ri from compras_recepcion_items where id = p_id;
  if ri.id is null then raise exception 'Artículo de la recepción no encontrado.'; end if;
  select rc.anulado into v_anulada from compras_recepciones rc where rc.id = ri.recepcion_id;
  select s.* into v from compras_solicitudes s join compras_recepciones rc on rc.solicitud_id = s.id where rc.id = ri.recepcion_id;
  if not (tiene_permiso('compras') or tiene_permiso('bodega') or (v.bodega_destino = 'soldadura' and tiene_permiso('bodega_soldadura'))) then raise exception 'El documento lo corrige bodega o compras.'; end if;
  if v_anulada then raise exception 'Esa recepción está anulada.'; end if;
  if p_tipo is not null and p_tipo not in ('factura','nota_entrega','guia_remision','liquidacion','otro') then raise exception 'Tipo de documento no válido.'; end if;
  if nullif(trim(p_numero), '') is null then raise exception 'Escriba el número del documento.'; end if;
  update compras_recepcion_items set documento_tipo = p_tipo, documento = trim(p_numero) where id = p_id;
  -- el kardex muestra el mismo documento
  perform set_config('taller.compra', 'si', true);
  if ri.movimiento_id is not null then update movimientos_inventario set factura = _doc_compra(p_tipo, p_numero) where id = ri.movimiento_id; end if;
  if ri.soldadura_movimiento_id is not null then update soldadura_movimientos set documento = _doc_compra(p_tipo, p_numero) where id = ri.soldadura_movimiento_id; end if;
end $$;

-- ================================================================ 2) Tres cierres de la OT
create table if not exists ot_cierres_area (
  id               uuid primary key default gen_random_uuid(),
  orden_trabajo_id uuid not null references ordenes_trabajo(id),
  area             text not null check (area in ('mecanica','soldadura','bodega')),
  observacion      text,
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  check (not anulado or coalesce(length(trim(anulado_motivo)), 0) > 0)
);
comment on table ot_cierres_area is '128: cierres por área de la OT: mecánica (jefe de patio), soldadura y bodega. Reabrir = anular con motivo.';
create unique index if not exists ot_cierres_area_uno on ot_cierres_area (orden_trabajo_id, area) where not anulado;
alter table ot_cierres_area enable row level security;
drop policy if exists leer on ot_cierres_area;
create policy leer on ot_cierres_area for select to authenticated using (rol_actual() is not null);
grant select on ot_cierres_area to authenticated;
drop trigger if exists t0_sin_borrar on ot_cierres_area;
create trigger t0_sin_borrar before delete on ot_cierres_area for each row execute function tg_prohibir_borrado();
drop trigger if exists t1_columnas_comunes on ot_cierres_area;
create trigger t1_columnas_comunes before insert or update on ot_cierres_area for each row execute function tg_columnas_comunes();
drop trigger if exists t9_auditoria on ot_cierres_area;
create trigger t9_auditoria after insert or update on ot_cierres_area for each row execute function tg_auditoria();

create or replace function _ot_area_cerrada(p_ot uuid, p_area text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from ot_cierres_area where orden_trabajo_id = p_ot and area = p_area and not anulado)
$$;

-- ¿Aplica el cierre? Mecánica: siempre. Soldadura: si hay trabajos de soldadura. Bodega: si hay repuestos.
create or replace function _ot_cierre_aplica(p_ot uuid, p_area text) returns boolean
language sql stable security definer set search_path = public as $$
  select case p_area
    when 'mecanica' then true
    when 'soldadura' then exists (select 1 from ot_trabajos where orden_trabajo_id = p_ot and taller = 'soldadura' and not anulado)
    when 'bodega' then exists (select 1 from ot_repuestos where orden_trabajo_id = p_ot and not anulado)
    else false end
$$;

-- ¿Quién cierra cada área?
create or replace function _puede_cierre_area(p_ot uuid, p_area text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(case p_area
    when 'mecanica' then rol_actual() in ('maestro','gerente','supervisor') or tiene_permiso('cierre_mecanica')
                         or (rol_actual() = 'jefe_montacargas' and (select vehiculo_id from ordenes_trabajo where id = p_ot) = any (_ids_montacargas()))
    when 'soldadura' then rol_actual() in ('maestro','gerente') or taller_lider() = 'soldadura' or tiene_permiso('cierre_soldadura')
    when 'bodega' then tiene_permiso('bodega')
    else false end, false)
$$;

-- Lo que debe estar listo antes de cada cierre
create or replace function condiciones_area_ot(p_ot uuid, p_area text) returns jsonb
language sql stable security definer set search_path = public as $$
  select case p_area
    when 'mecanica' then jsonb_build_array(
      jsonb_build_object('n', 'Trabajos de mecánica terminados o no realizados', 'ok', not exists (select 1 from ot_trabajos where orden_trabajo_id = p_ot and taller = 'mecanica' and not anulado and estado in ('pendiente','en_proceso'))),
      jsonb_build_object('n', 'Revisión de 20 puntos del mecánico', 'ok', not _ot_exige_revision(p_ot) or exists (select 1 from ot_control_calidad where orden_trabajo_id = p_ot and taller = 'mecanica' and resultado = 'aprobado' and not anulado)))
    when 'soldadura' then jsonb_build_array(
      jsonb_build_object('n', 'Trabajos de soldadura terminados o no realizados', 'ok', not exists (select 1 from ot_trabajos where orden_trabajo_id = p_ot and taller = 'soldadura' and not anulado and estado in ('pendiente','en_proceso'))),
      jsonb_build_object('n', 'Control de calidad de soldadura aprobado', 'ok', not _ot_exige_calidad(p_ot, 'soldadura') or exists (select 1 from ot_control_calidad where orden_trabajo_id = p_ot and taller = 'soldadura' and resultado = 'aprobado' and not anulado)))
    when 'bodega' then jsonb_build_array(
      jsonb_build_object('n', 'Sin cambios de repuestos esperando aprobación', 'ok', not exists (select 1 from ot_repuestos_cambios where orden_trabajo_id = p_ot and estado = 'pendiente')))
    else '[]'::jsonb end
$$;

create or replace function cierres_ot(p_ot uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object(
      'area', a.area, 'aplica', _ot_cierre_aplica(p_ot, a.area), 'cerrado', c.id is not null,
      'por', u.nombre_completo, 'en', c.creado_en, 'observacion', c.observacion,
      'puede', _puede_cierre_area(p_ot, a.area), 'condiciones', condiciones_area_ot(p_ot, a.area)) order by a.n), '[]'::jsonb)
  from (values (1, 'mecanica'), (2, 'soldadura'), (3, 'bodega')) a(n, area)
  left join ot_cierres_area c on c.orden_trabajo_id = p_ot and c.area = a.area and not c.anulado
  left join usuarios u on u.id = c.creado_por
  where rol_actual() is not null
$$;

create or replace function cerrar_area_ot(p_ot uuid, p_area text, p_observacion text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_falta text; v_nombre text := case p_area when 'mecanica' then 'mecánica' when 'soldadura' then 'soldadura' when 'bodega' then 'bodega' end;
begin
  if v_nombre is null then raise exception 'Área no válida.'; end if;
  if not ot_abierta(p_ot) then raise exception 'La OT está cerrada o anulada.'; end if;
  if not _puede_cierre_area(p_ot, p_area) then
    raise exception '%', case p_area when 'mecanica' then 'El cierre de mecánica lo hace el jefe de patio (supervisor), el gerente o el maestro.'
      when 'soldadura' then 'El cierre de soldadura lo hace el líder de soldadura (o quien tenga el permiso «Cerrar soldadura en la OT»), el gerente o el maestro.'
      else 'El cierre de bodega lo hace el bodeguero, el gerente o el maestro.' end;
  end if;
  if not _ot_cierre_aplica(p_ot, p_area) then raise exception 'Esta OT no tiene nada de % para cerrar.', v_nombre; end if;
  if _ot_area_cerrada(p_ot, p_area) then raise exception 'El cierre de % ya está hecho.', v_nombre; end if;
  select string_agg(x->>'n', '; ') into v_falta from jsonb_array_elements(condiciones_area_ot(p_ot, p_area)) x where not (x->>'ok')::boolean;
  if v_falta is not null then raise exception 'Para el cierre de % falta: %.', v_nombre, v_falta; end if;
  insert into ot_cierres_area (orden_trabajo_id, area, observacion) values (p_ot, p_area, nullif(trim(p_observacion), ''));
  return cierres_ot(p_ot);
end $$;

create or replace function reabrir_area_ot(p_ot uuid, p_area text, p_motivo text) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if not ot_abierta(p_ot) then raise exception 'La OT está cerrada o anulada.'; end if;
  if not (_puede_cierre_area(p_ot, p_area) or rol_actual() in ('maestro','gerente')) then raise exception 'No puede reabrir ese cierre.'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba por qué se reabre.'; end if;
  update ot_cierres_area set anulado = true, anulado_motivo = trim(p_motivo), anulado_por = usuario_actual(), anulado_en = now()
   where orden_trabajo_id = p_ot and area = p_area and not anulado;
  if not found then raise exception 'Ese cierre no está hecho.'; end if;
  return cierres_ot(p_ot);
end $$;

-- Bloqueos: después de cada cierre no se cambia lo de esa área (salvo reabrir el cierre)
create or replace function _msg_cierre(p_area text) returns text language sql immutable as $$
  select 'El cierre de ' || case p_area when 'mecanica' then 'mecánica' when 'soldadura' then 'soldadura' else 'bodega' end
      || ' de esta OT ya se hizo: no se puede agregar ni cambiar ' || case p_area when 'bodega' then 'repuestos' else 'trabajos de ' || case p_area when 'mecanica' then 'mecánica' else 'soldadura' end end
      || '. Si hace falta, reabra ese cierre en la pestaña Cierre (con el motivo).'
$$;

create or replace function tg_cierre_area_trabajo() returns trigger
language plpgsql as $$
begin
  if usuario_actual() is null or importando() then return new; end if;
  if tg_op = 'UPDATE' and (old.taller, old.estado, old.anulado, old.cantidad, old.intervencion_id, old.horas_estandar, old.observacion, old.fecha_programada, old.causa, old.motivo_no_realizado, old.modo_horas, old.horas_tempario)
                   is not distinct from (new.taller, new.estado, new.anulado, new.cantidad, new.intervencion_id, new.horas_estandar, new.observacion, new.fecha_programada, new.causa, new.motivo_no_realizado, new.modo_horas, new.horas_tempario) then
    return new;
  end if;
  if _ot_area_cerrada(new.orden_trabajo_id, new.taller) or (tg_op = 'UPDATE' and _ot_area_cerrada(old.orden_trabajo_id, old.taller)) then
    raise exception '%', _msg_cierre(case when _ot_area_cerrada(new.orden_trabajo_id, new.taller) then new.taller else old.taller end);
  end if;
  return new;
end $$;
drop trigger if exists t4_cierre_area on ot_trabajos;
create trigger t4_cierre_area before insert or update on ot_trabajos for each row execute function tg_cierre_area_trabajo();

create or replace function tg_cierre_area_tecnico() returns trigger
language plpgsql as $$
declare t ot_trabajos;
begin
  if usuario_actual() is null or importando() then return new; end if;
  if tg_op = 'UPDATE' and (old.tecnico_id, old.porcentaje, old.horas, old.anulado) is not distinct from (new.tecnico_id, new.porcentaje, new.horas, new.anulado) then return new; end if;
  select * into t from ot_trabajos where id = new.trabajo_id;
  if _ot_area_cerrada(t.orden_trabajo_id, t.taller) then raise exception '%', _msg_cierre(t.taller); end if;
  return new;
end $$;
drop trigger if exists t4_cierre_area on ot_trabajo_tecnicos;
create trigger t4_cierre_area before insert or update on ot_trabajo_tecnicos for each row execute function tg_cierre_area_tecnico();

create or replace function tg_cierre_area_hallazgo() returns trigger
language plpgsql as $$
begin
  if usuario_actual() is null or importando() then return new; end if;
  if _ot_area_cerrada(new.orden_trabajo_id, coalesce(new.taller, 'mecanica')) then raise exception '%', _msg_cierre(coalesce(new.taller, 'mecanica')); end if;
  return new;
end $$;
drop trigger if exists t4_cierre_area on ot_hallazgos;
create trigger t4_cierre_area before insert on ot_hallazgos for each row execute function tg_cierre_area_hallazgo();

create or replace function tg_cierre_area_repuesto() returns trigger
language plpgsql as $$
begin
  if usuario_actual() is null or importando() then return new; end if;
  if tg_op = 'UPDATE' and (old.articulo_id, old.cantidad, old.anulado, old.trabajo_id, old.tecnico_id, old.taller) is not distinct from (new.articulo_id, new.cantidad, new.anulado, new.trabajo_id, new.tecnico_id, new.taller) then return new; end if;
  if _ot_area_cerrada(new.orden_trabajo_id, 'bodega') then raise exception '%', _msg_cierre('bodega'); end if;
  return new;
end $$;
drop trigger if exists t4_cierre_area on ot_repuestos;
create trigger t4_cierre_area before insert or update on ot_repuestos for each row execute function tg_cierre_area_repuesto();

create or replace function tg_cierre_area_rep_hijo() returns trigger
language plpgsql as $$
declare v_ot uuid;
begin
  if usuario_actual() is null or importando() then return new; end if;
  select orden_trabajo_id into v_ot from ot_repuestos where id = new.repuesto_id;
  if _ot_area_cerrada(v_ot, 'bodega') then raise exception '%', _msg_cierre('bodega'); end if;
  return new;
end $$;
drop trigger if exists t4_cierre_area on ot_repuestos_devoluciones;
create trigger t4_cierre_area before insert on ot_repuestos_devoluciones for each row execute function tg_cierre_area_rep_hijo();
drop trigger if exists t4_cierre_area on ot_repuestos_cambios;
create trigger t4_cierre_area before insert on ot_repuestos_cambios for each row execute function tg_cierre_area_rep_hijo();

create or replace function tg_cierre_area_soldadura() returns trigger
language plpgsql as $$
begin
  if usuario_actual() is null or importando() or new.orden_trabajo_id is null or new.origen <> 'despacho_ot' then return new; end if;
  if _ot_area_cerrada(new.orden_trabajo_id, 'soldadura') then
    raise exception 'El cierre de soldadura de esta OT ya se hizo: no se despachan más insumos de soldadura. Si hace falta, reabra ese cierre en la pestaña Cierre (con el motivo).';
  end if;
  return new;
end $$;
drop trigger if exists t4_cierre_area on soldadura_movimientos;
create trigger t4_cierre_area before insert on soldadura_movimientos for each row execute function tg_cierre_area_soldadura();

-- Si el maestro reabre una OT cerrada, sus cierres quedan anulados (con el motivo de la reapertura)
create or replace function tg_reabre_cierres() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if old.estado = 'entregado' and new.estado <> 'entregado' then
    update ot_cierres_area set anulado = true, anulado_motivo = 'OT reabierta' || coalesce(': ' || nullif(trim(new.reabierta_motivo), ''), ''),
           anulado_por = usuario_actual(), anulado_en = now()
     where orden_trabajo_id = new.id and not anulado;
  end if;
  return null;
end $$;
drop trigger if exists t5_reabre_cierres on ordenes_trabajo;
create trigger t5_reabre_cierres after update of estado on ordenes_trabajo for each row execute function tg_reabre_cierres();

-- Para cerrar la OT (entregada) hacen falta los cierres que apliquen
create or replace function condiciones_cierre_ot(p_ot uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  with o as (select * from ordenes_trabajo where id = p_ot),
  t as (select taller, count(*) filter (where estado in ('pendiente','en_proceso')) as abiertos, count(*) filter (where estado <> 'no_realizado') as hechos
          from ot_trabajos where orden_trabajo_id = p_ot and not anulado group by taller)
  select jsonb_build_array(
    jsonb_build_object('k', 'trabajos', 'n', 'Trabajos terminados o no realizados', 'ok', coalesce((select sum(abiertos) from t), 0) = 0),
    jsonb_build_object('k', 'chofer', 'n', 'Solicitudes del chofer (informativas)', 'aplica', false, 'ok', true),
    jsonb_build_object('k', 'algo', 'n', 'Al menos un trabajo o una inspección', 'ok', exists (select 1 from ot_trabajos where orden_trabajo_id = p_ot and not anulado) or exists (select 1 from ot_inspecciones where orden_trabajo_id = p_ot and not anulado)),
    jsonb_build_object('k', 'terceros', 'n', 'Trabajos de terceros (informativo)', 'aplica', false, 'ok', true),
    jsonb_build_object('k', 'qc_mecanica', 'n', 'Revisión de 20 puntos del mecánico (hay trabajos de mecánica)', 'aplica', _ot_exige_revision(p_ot),
      'ok', not _ot_exige_revision(p_ot) or exists (select 1 from ot_control_calidad where orden_trabajo_id = p_ot and taller = 'mecanica' and resultado = 'aprobado' and not anulado)),
    jsonb_build_object('k', 'qc_soldadura', 'n', 'Control de calidad de soldadura aprobado (hay trabajos de suspensión, frenos o embrague)', 'aplica', _ot_exige_calidad(p_ot, 'soldadura'),
      'ok', not _ot_exige_calidad(p_ot, 'soldadura') or exists (select 1 from ot_control_calidad where orden_trabajo_id = p_ot and taller = 'soldadura' and resultado = 'aprobado' and not anulado)),
    jsonb_build_object('k', 'acta', 'n', 'Acta de entrega (opcional)', 'aplica', false, 'ok', true),
    jsonb_build_object('k', 'cotizacion', 'n', 'Cotización de Ventas ligada (carro rentado)', 'aplica', _ot_rentado(p_ot),
      'ok', not _ot_rentado(p_ot) or exists (select 1 from ventas_cotizaciones q where q.orden_trabajo_id = p_ot and not q.anulado and q.estado <> 'rechazada')
            or (select sin_cotizacion_motivo is not null from ordenes_trabajo where id = p_ot)),
    jsonb_build_object('k', 'baterias', 'n', 'Baterías: foto instalada y series revisadas (coinciden)', 'aplica', exists (select 1 from baterias_movimientos where orden_trabajo_id = p_ot and tipo = 'instalacion' and not anulado),
      'ok', _ot_baterias_pendientes(p_ot) = 0),
    -- 128: los tres cierres (el de soldadura y el de bodega solo si hay trabajos de soldadura o repuestos)
    jsonb_build_object('k', 'cierre_mecanica', 'n', 'Cierre de mecánica (jefe de patio)', 'aplica', true, 'ok', _ot_area_cerrada(p_ot, 'mecanica')),
    jsonb_build_object('k', 'cierre_soldadura', 'n', 'Cierre de soldadura', 'aplica', _ot_cierre_aplica(p_ot, 'soldadura'), 'ok', not _ot_cierre_aplica(p_ot, 'soldadura') or _ot_area_cerrada(p_ot, 'soldadura')),
    jsonb_build_object('k', 'cierre_bodega', 'n', 'Cierre de bodega (repuestos revisados)', 'aplica', _ot_cierre_aplica(p_ot, 'bodega'), 'ok', not _ot_cierre_aplica(p_ot, 'bodega') or _ot_area_cerrada(p_ot, 'bodega'))
  )
$$;

-- ================================================================ 4) OT de cuadrilla
alter table ordenes_trabajo drop constraint if exists ordenes_trabajo_motivo_ingreso_check;
alter table ordenes_trabajo add constraint ordenes_trabajo_motivo_ingreso_check check (motivo_ingreso in
  ('preventivo','correctivo','siniestro','llantas','fabricacion','renovado','inspeccion','rescate','reparacion_stock','cuadrilla'));

-- Permisos nuevos que el maestro da en Usuarios
alter table usuarios drop constraint if exists usuarios_permisos_extra_check;
alter table usuarios add constraint usuarios_permisos_extra_check check (permisos_extra <@ array['bodega_soldadura','bodega','aprobar_ajustes','gestion_personal','ver_costos',
  'editar_catalogos','compras','actas','aprobar_cambios_bodega','ventas','cartera','montacargas','lineas_ot','rrhh','revisiones_360','ot_cuadrilla','cierre_mecanica','cierre_soldadura']);

-- abrir_ot: quien tiene el permiso «Abrir OT de cuadrilla» (ej. un controlista) abre solo OT de cuadrilla
do $$
declare d text := pg_get_functiondef('abrir_ot(jsonb)'::regprocedure);
        viejo text := $q$if not tiene_permiso('operar_ot') then raise exception 'Su usuario no puede abrir órdenes de trabajo.'; end if;$q$;
        nuevo text := $q$if not (tiene_permiso('operar_ot') or (v_tipo = 'cuadrilla' and tiene_permiso('ot_cuadrilla'))) then raise exception 'Su usuario no puede abrir órdenes de trabajo.'; end if;$q$;
begin
  if position(nuevo in d) > 0 then return; end if;
  if position(viejo in d) = 0 then raise exception 'No se encontró el control de permiso en abrir_ot: avise al programador.'; end if;
  execute replace(d, viejo, nuevo);
end $$;
-- cambiar el tipo de la OT también acepta «Cuadrilla»
do $$
declare d text := pg_get_functiondef('cambiar_tipo_ot'::regproc);
begin
  if position('"cuadrilla"' in d) > 0 then return; end if;
  if position('"reparacion_stock":"Reparación para stock"}' in d) = 0 then raise exception 'No se encontró la lista de tipos en cambiar_tipo_ot.'; end if;
  execute replace(d, '"reparacion_stock":"Reparación para stock"}', '"reparacion_stock":"Reparación para stock","cuadrilla":"Cuadrilla"}');
end $$;

-- Lista de OT de cuadrilla (para quien las abre aunque no vea el módulo de OT)
create or replace function ot_cuadrilla_lista(p_dias int default 60) returns table (id uuid, numero text, fecha_apertura timestamptz, estado text, anulado boolean,
  codigo text, placa text, falla text, trabajos int, trabajos_abiertos int, fecha_cierre timestamptz, abierta_por text)
language sql stable security definer set search_path = public as $$
  select o.id, o.numero, o.fecha_apertura, o.estado, o.anulado, v.codigo, v.placa,
         coalesce(o.falla_reportada, (select string_agg(s.descripcion, '; ' order by s.numero_linea) from ot_solicitudes s where s.orden_trabajo_id = o.id and not s.anulado)),
         (select count(*)::int from ot_trabajos t where t.orden_trabajo_id = o.id and not t.anulado),
         (select count(*)::int from ot_trabajos t where t.orden_trabajo_id = o.id and not t.anulado and t.estado in ('pendiente','en_proceso')),
         o.fecha_cierre, u.nombre_completo
    from ordenes_trabajo o left join vehiculos v on v.id = o.vehiculo_id left join usuarios u on u.id = o.creado_por
   where o.motivo_ingreso = 'cuadrilla' and (tiene_permiso('ot_cuadrilla') or tiene_permiso('operar_ot'))
     and (o.estado <> 'entregado' or o.fecha_apertura > now() - make_interval(days => greatest(p_dias, 1)))
   order by o.fecha_apertura desc
$$;

-- ================================================================ 5) Ingresos al sistema y actividad
create table if not exists ingresos_sistema (
  id           uuid primary key default gen_random_uuid(),
  usuario_id   uuid not null references usuarios(id),
  inicio       timestamptz not null default now(),
  ultimo_visto timestamptz not null default now(),
  tipo         text not null default 'clave' check (tipo in ('clave','reanudo')),
  dispositivo  text,
  ip           text
);
comment on table ingresos_sistema is '128: cada ingreso al sistema (con clave o al volver a abrir la app con la sesión guardada), desde qué equipo y hasta cuándo se le vio. Lo ve el maestro.';
create index if not exists ingresos_sistema_usuario_ix on ingresos_sistema (usuario_id, inicio desc);
create index if not exists ingresos_sistema_inicio_ix on ingresos_sistema (inicio);
alter table ingresos_sistema enable row level security;
drop policy if exists leer on ingresos_sistema;
create policy leer on ingresos_sistema for select to authenticated using (es_maestro());
grant select on ingresos_sistema to authenticated;
drop trigger if exists t0_sin_borrar on ingresos_sistema;
create trigger t0_sin_borrar before delete on ingresos_sistema for each row execute function tg_prohibir_borrado();

-- Lo llama la app al entrar con la clave ('clave'), al abrir con la sesión guardada y cada 30 min ('reanudo').
create or replace function registrar_ingreso(p_tipo text default 'clave', p_dispositivo text default null) returns void
language plpgsql security definer set search_path = public as $$
declare v_u uuid := usuario_actual(); v_id uuid; v_ip text;
begin
  if v_u is null then return; end if;
  begin
    v_ip := split_part(coalesce(current_setting('request.headers', true)::json->>'cf-connecting-ip', current_setting('request.headers', true)::json->>'x-forwarded-for', ''), ',', 1);
  exception when others then v_ip := null; end;
  if p_tipo = 'reanudo' then
    select id into v_id from ingresos_sistema where usuario_id = v_u and ultimo_visto > now() - interval '2 hours' order by ultimo_visto desc limit 1;
    if v_id is not null then update ingresos_sistema set ultimo_visto = now() where id = v_id; return; end if;
  end if;
  insert into ingresos_sistema (usuario_id, tipo, dispositivo, ip)
  values (v_u, case when p_tipo = 'reanudo' then 'reanudo' else 'clave' end, left(nullif(trim(p_dispositivo), ''), 120), nullif(trim(v_ip), ''));
end $$;

create index if not exists bitacora_usuario_fecha_ix on bitacora_auditoria (usuario_id, fecha_hora);

-- Resumen por usuario: ingresos y cambios en el período (solo el maestro)
create or replace function actividad_usuarios(p_desde date, p_hasta date) returns table (usuario_id uuid, nombre text, rol text, activo boolean,
  ingresos int, ultimo_ingreso timestamptz, ultimo_visto timestamptz, acciones int)
language plpgsql stable security definer set search_path = public as $$
declare d0 timestamptz := (p_desde::timestamp at time zone 'America/Guayaquil'); d1 timestamptz := ((p_hasta + 1)::timestamp at time zone 'America/Guayaquil');
begin
  if not es_maestro() then raise exception 'Solo el maestro revisa los ingresos.'; end if;
  return query
  select u.id, u.nombre_completo, u.rol, u.activo,
         (select count(*)::int from ingresos_sistema i where i.usuario_id = u.id and i.inicio >= d0 and i.inicio < d1),
         (select max(i.inicio) from ingresos_sistema i where i.usuario_id = u.id),
         (select max(i.ultimo_visto) from ingresos_sistema i where i.usuario_id = u.id),
         (select count(*)::int from bitacora_auditoria b where b.usuario_id = u.id and b.fecha_hora >= d0 and b.fecha_hora < d1)
    from usuarios u where u.rol <> 'proveedor'
   order by 8 desc, 6 desc nulls last, 2;
end $$;

-- Detalle de un usuario: sus ingresos y lo que hizo (máx. 1000 cambios)
create or replace function actividad_usuario(p_usuario uuid, p_desde date, p_hasta date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare d0 timestamptz := (p_desde::timestamp at time zone 'America/Guayaquil'); d1 timestamptz := ((p_hasta + 1)::timestamp at time zone 'America/Guayaquil');
begin
  if not es_maestro() then raise exception 'Solo el maestro revisa los ingresos.'; end if;
  return jsonb_build_object(
    'ingresos', coalesce((select jsonb_agg(jsonb_build_object('inicio', i.inicio, 'ultimo_visto', i.ultimo_visto, 'tipo', i.tipo, 'dispositivo', i.dispositivo, 'ip', i.ip) order by i.inicio desc)
                            from ingresos_sistema i where i.usuario_id = p_usuario and i.inicio >= d0 and i.inicio < d1), '[]'::jsonb),
    'acciones', coalesce((select jsonb_agg(x order by x->>'fecha_hora' desc) from (
                            select jsonb_build_object('fecha_hora', b.fecha_hora, 'tabla', b.tabla, 'accion', b.accion, 'registro_id', b.registro_id, 'compacta', b.compacta,
                                     'ref', coalesce(b.datos_despues->>'numero', b.datos_antes->>'numero', b.datos_despues->>'codigo', b.datos_antes->>'codigo'),
                                     'datos_antes', b.datos_antes, 'datos_despues', b.datos_despues) as x
                              from bitacora_auditoria b where b.usuario_id = p_usuario and b.fecha_hora >= d0 and b.fecha_hora < d1
                             order by b.fecha_hora desc limit 1000) s), '[]'::jsonb));
end $$;

-- ================================================================ Permisos de las funciones
do $$
declare f text;
begin
  foreach f in array array['documento_item_recepcion(uuid,text,text)','cierres_ot(uuid)','cerrar_area_ot(uuid,text,text)','reabrir_area_ot(uuid,text,text)',
                           'condiciones_area_ot(uuid,text)','ot_cuadrilla_lista(int)','registrar_ingreso(text,text)','actividad_usuarios(date,date)','actividad_usuario(uuid,date,date)'] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

notify pgrst, 'reload schema';
select 'Listo 128: documento por artículo, 3 cierres de OT, OT de cuadrilla e ingresos al sistema.' as resultado;
