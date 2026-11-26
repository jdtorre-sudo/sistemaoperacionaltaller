set client_min_messages = warning;
-- =====================================================================
-- 021 · Fase 9
--   1. Compras: tipo "Servicio de reparación" (envío al proveedor y vuelve
--      reparado al kardex). Espacio de fotos listo para cuando se activen.
--   2. La OC de Alpwin se escribe junto con la factura (se puede recibir sin OC)
--      y la factura se puede cargar desde el XML del SRI.
--   3. Bodega: editar o anular un repuesto ya despachado a una OT queda como
--      solicitud de cambio que aprueba el maestro (o quien tenga el permiso
--      "aprobar_cambios_bodega"). Foto del repuesto retirado (lista para activar).
--   4. No se despacha más de lo que hay en saldo (OT y rescates).
--   5. Rescates de unidades en ruta: orden de rescate, técnicos, bitácora,
--      repuestos despachados y liquidación (lo no usado vuelve al kardex), OT.
--   6. Portal de proveedores: rol "proveedor", invitaciones a cotizar, proformas
--      propias, avance, factura (XML) y tablero de pendiente por facturar.
-- Se puede ejecutar más de una vez.
-- =====================================================================

-- ------------------------------------------------- Roles y permisos
alter table usuarios add column if not exists proveedor_id uuid references proveedores(id);
comment on column usuarios.proveedor_id is 'Solo para el rol proveedor: a qué proveedor de Maestros representa.';
alter table usuarios drop constraint if exists usuarios_rol_check;
alter table usuarios add constraint usuarios_rol_check check (rol in ('maestro','supervisor','bodega','tecnico','compras','controlista','proveedor'));
alter table usuarios drop constraint if exists usuarios_permisos_extra_check;
alter table usuarios add constraint usuarios_permisos_extra_check
  check (permisos_extra <@ array['bodega','aprobar_ajustes','gestion_personal','ver_costos','editar_catalogos','compras','actas','aprobar_cambios_bodega']::text[]);
alter table usuarios drop constraint if exists usuarios_proveedor_check;
alter table usuarios add constraint usuarios_proveedor_check check (rol <> 'proveedor' or proveedor_id is not null) not valid;
comment on column usuarios.rol is 'maestro | supervisor | bodega | tecnico | compras | controlista | proveedor (portal de proveedores: solo ve lo suyo).';

-- El proveedor no es personal interno: rol_actual() no lo devuelve, así no pasa
-- ninguna regla de lectura del sistema (todas piden rol_actual() is not null).
create or replace function rol_actual() returns text
language sql stable security definer set search_path = public as $$
  select rol from usuarios where id = usuario_actual() and activo and rol <> 'proveedor'
$$;
create or replace function proveedor_actual() returns uuid
language sql stable security definer set search_path = public as $$
  select proveedor_id from usuarios where id = usuario_actual() and activo and rol = 'proveedor'
$$;
-- Cada usuario lee su propia ficha (el proveedor necesita la suya para entrar).
drop policy if exists leer on usuarios;
create policy leer on usuarios for select to authenticated using (rol_actual() is not null or id = usuario_actual());

-- Antes de cada consulta a la API: el proveedor solo puede usar las funciones del portal.
create or replace function antes_de_cada_consulta() returns void
language plpgsql stable security definer set search_path = public as $$
declare v_ruta text := coalesce(current_setting('request.path', true), '');
begin
  if exists (select 1 from usuarios where id = usuario_actual() and rol = 'proveedor')
     and not (v_ruta like '/rpc/portal\_%' or v_ruta = '/usuarios') then
    raise exception 'Acceso no permitido para proveedores.' using errcode = '42501';
  end if;
end $$;
grant execute on function antes_de_cada_consulta(), proveedor_actual() to authenticated, anon;
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'authenticator') then
    execute 'alter role authenticator set pgrst.db_pre_request = ''public.antes_de_cada_consulta''';
  end if;
end $$;
notify pgrst, 'reload config';

create or replace function tiene_permiso(p_permiso text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((
    select u.rol = 'maestro'
        or p_permiso = any(u.permisos_extra)
        or (u.rol = 'supervisor' and p_permiso in ('operar_ot','gestion_personal','actas'))
        or (u.rol = 'bodega' and p_permiso in ('bodega'))
        or (u.rol = 'compras' and p_permiso in ('compras'))
        or (u.rol = 'controlista' and p_permiso in ('actas'))
      from usuarios u where u.id = usuario_actual() and u.activo and u.rol <> 'proveedor'), false)
$$;

insert into configuracion (clave, valor, tipo_dato, descripcion) values
 ('exigir_foto_repuesto_retirado', 'no', 'texto', 'si = bodega no despacha un repuesto sin la foto del repuesto retirado (activar cuando se habiliten las fotos).')
on conflict (clave) do nothing;
alter table contadores_documento drop constraint if exists contadores_documento_tipo_documento_check;
alter table contadores_documento add constraint contadores_documento_tipo_documento_check check (tipo_documento in ('AR','AE','OT','SC','RC'));


-- ------------------------------------------------- 1-2. Compras: reparación, envío, factura con XML y OC
alter table compras_solicitudes drop constraint if exists compras_solicitudes_tipo_check;
alter table compras_solicitudes add constraint compras_solicitudes_tipo_check check (tipo in ('repuesto','insumo','herramienta','epp','servicio','reparacion','otro'));
alter table compras_solicitudes add column if not exists envio_fecha date;
alter table compras_solicitudes add column if not exists envio_guia text;
alter table compras_solicitudes add column if not exists envio_proveedor_id uuid references proveedores(id);
alter table compras_solicitudes add column if not exists factura_xml text;
alter table compras_solicitudes add column if not exists factura_ruc text;
alter table compras_solicitudes add column if not exists factura_clave_acceso text;
comment on column compras_solicitudes.tipo is 'repuesto | insumo | herramienta | epp | servicio | reparacion (se envía un repuesto a reparar y vuelve al kardex) | otro.';
comment on column compras_solicitudes.envio_fecha is 'Reparación: fecha en que el repuesto salió hacia el proveedor.';
comment on column compras_solicitudes.envio_guia is 'Reparación: guía o documento de salida.';
comment on column compras_solicitudes.factura_xml is 'XML de la factura electrónica (SRI) cargado en el sistema.';
comment on column compras_solicitudes.factura_clave_acceso is 'Clave de acceso de la factura electrónica.';

create or replace function registrar_envio_compra(p_id uuid, p_fecha date, p_guia text, p_proveedor uuid default null) returns void
language plpgsql security definer set search_path = public as $$
declare v compras_solicitudes;
begin
  if not (tiene_permiso('compras') or tiene_permiso('bodega')) then raise exception 'El envío lo registra compras o bodega.'; end if;
  v := _compra(p_id);
  if v.tipo <> 'reparacion' then raise exception 'Solo los servicios de reparación tienen envío.'; end if;
  if p_fecha is null then raise exception 'Escriba la fecha de envío.'; end if;
  update compras_solicitudes set envio_fecha = p_fecha, envio_guia = nullif(trim(p_guia), ''),
         envio_proveedor_id = coalesce(p_proveedor, (select proveedor_id from compras_cotizaciones where id = v.cotizacion_id), envio_proveedor_id)
   where id = v.id;
end $$;

create or replace function _estado_recepcion(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare v_pend numeric; v_rec numeric; v compras_solicitudes;
begin
  select * into v from compras_solicitudes where id = p_id;
  select coalesce(sum(greatest(l.cantidad - coalesce(r.q, 0), 0)), 0), coalesce(sum(r.q), 0) into v_pend, v_rec
    from compras_lineas l
    left join (select ri.linea_id, sum(ri.cantidad) q from compras_recepcion_items ri join compras_recepciones rc on rc.id = ri.recepcion_id and not rc.anulado group by 1) r on r.linea_id = l.id
   where l.solicitud_id = p_id and not l.anulado;
  update compras_solicitudes set estado = case
      when v_rec = 0 then 'aprobado'
      when v_pend > 0 then 'recibido_parcial'
      when factura_numero is not null then 'facturado' else 'recibido' end
   where id = p_id;
end $$;

create or replace function recibir_compra(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v compras_solicitudes; v_rec uuid; x jsonb; l compras_lineas; v_pend numeric; v_mov uuid; v_prov text; v_precio numeric; n int := 0; nk int := 0;
        v_fecha date := coalesce(nullif(p->>'fecha', '')::date, (now() at time zone 'America/Guayaquil')::date);
begin
  if not (tiene_permiso('compras') or tiene_permiso('bodega')) then raise exception 'La recepción la registra bodega o compras.'; end if;
  v := _compra((p->>'solicitud_id')::uuid);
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
    select l.cantidad - coalesce(sum(ri.cantidad), 0) into v_pend from compras_recepcion_items ri join compras_recepciones rc on rc.id = ri.recepcion_id and not rc.anulado where ri.linea_id = l.id;
    if _num(x->>'cantidad') > v_pend then raise exception 'De “%” faltan recibir % y está recibiendo %.', l.descripcion, v_pend, _num(x->>'cantidad'); end if;
    v_mov := null;
    if l.articulo_id is not null then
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
    insert into compras_recepcion_items (recepcion_id, linea_id, cantidad, movimiento_id) values (v_rec, l.id, _num(x->>'cantidad'), v_mov);
    n := n + 1;
  end loop;
  if n = 0 then raise exception 'Ponga la cantidad recibida de al menos una línea.'; end if;
  perform _estado_recepcion(v.id);
  return jsonb_build_object('id', v_rec, 'lineas', n, 'entradas_kardex', nk, 'estado', (select estado from compras_solicitudes where id = v.id));
end $$;

create or replace function guardar_cotizacion_compra(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v compras_solicitudes; v_cot uuid; x jsonb; v_sub numeric := 0;
begin
  if not (tiene_permiso('compras') or _permitido('portal')) then raise exception 'Las cotizaciones las registra compras.'; end if;
  v := _compra((p->>'solicitud_id')::uuid);
  if v.estado not in ('solicitado','cotizando','por_aprobar') then raise exception 'La solicitud ya fue aprobada: no se agregan cotizaciones.'; end if;
  if nullif(p->>'proveedor_id', '') is null then raise exception 'Elija el proveedor.'; end if;
  if jsonb_array_length(coalesce(p->'precios', '[]'::jsonb)) = 0 then raise exception 'Ponga el precio de al menos una línea.'; end if;
  if nullif(p->>'id', '') is null then
    insert into compras_cotizaciones (solicitud_id, proveedor_id, fecha, referencia, plazo_entrega_dias, validez_dias, iva_pct, observacion)
    values (v.id, (p->>'proveedor_id')::uuid, coalesce(nullif(p->>'fecha', '')::date, (now() at time zone 'America/Guayaquil')::date), nullif(trim(p->>'referencia'), ''),
            nullif(p->>'plazo_entrega_dias', '')::int, nullif(p->>'validez_dias', '')::int, coalesce(_num(p->>'iva_pct'), parametro_num('iva_pct', 15)), nullif(trim(p->>'observacion'), ''))
    returning id into v_cot;
  else
    v_cot := (p->>'id')::uuid;
    if v.cotizacion_id = v_cot and v.estado = 'por_aprobar' then raise exception 'Esta cotización está esperando aprobación: no se cambia.'; end if;
    update compras_cotizaciones set proveedor_id = (p->>'proveedor_id')::uuid, fecha = coalesce(nullif(p->>'fecha', '')::date, fecha), referencia = nullif(trim(p->>'referencia'), ''),
           plazo_entrega_dias = nullif(p->>'plazo_entrega_dias', '')::int, validez_dias = nullif(p->>'validez_dias', '')::int,
           iva_pct = coalesce(_num(p->>'iva_pct'), iva_pct), observacion = nullif(trim(p->>'observacion'), '')
     where id = v_cot and solicitud_id = v.id and not anulado;
    if not found then raise exception 'Cotización no encontrada.'; end if;
  end if;
  for x in select * from jsonb_array_elements(p->'precios') loop
    continue when nullif(x->>'precio_unitario', '') is null;
    if not exists (select 1 from compras_lineas where id = (x->>'linea_id')::uuid and solicitud_id = v.id and not anulado) then raise exception 'Línea no válida.'; end if;
    insert into compras_cotizacion_items (cotizacion_id, linea_id, precio_unitario) values (v_cot, (x->>'linea_id')::uuid, _num(x->>'precio_unitario'))
    on conflict (cotizacion_id, linea_id) do update set precio_unitario = excluded.precio_unitario;
  end loop;
  select coalesce(sum(round(i.precio_unitario * l.cantidad, 2)), 0) into v_sub
    from compras_cotizacion_items i join compras_lineas l on l.id = i.linea_id and not l.anulado where i.cotizacion_id = v_cot;
  update compras_cotizaciones set subtotal = v_sub where id = v_cot;
  if v.estado = 'solicitado' then update compras_solicitudes set estado = 'cotizando' where id = v.id; end if;
  return jsonb_build_object('id', v_cot, 'subtotal', v_sub);
end $$;


-- Factura (con la OC de Alpwin y, si se carga, el XML del SRI).
-- p: { numero, fecha, valor, oc_numero, xml, ruc, clave_acceso }
create or replace function registrar_factura_compra(p_id uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v compras_solicitudes; v_tol numeric := parametro_num('tolerancia_factura_pct', 10); v_valor numeric := _num(p->>'valor');
        v_ruc_prov text;
begin
  if not (tiene_permiso('compras') or _permitido('portal_factura')) then raise exception 'La factura la registra compras.'; end if;
  v := _compra(p_id);
  if v.estado not in ('aprobado','ordenado','recibido_parcial','recibido','facturado') then raise exception 'La compra todavía no está aprobada.'; end if;
  if coalesce(trim(p->>'numero'), '') = '' or coalesce(v_valor, 0) <= 0 then raise exception 'Escriba el número y el valor de la factura.'; end if;
  select pr.ruc into v_ruc_prov from compras_cotizaciones c join proveedores pr on pr.id = c.proveedor_id where c.id = v.cotizacion_id;
  update compras_solicitudes set factura_numero = trim(p->>'numero'), factura_fecha = coalesce(nullif(p->>'fecha','')::date, (now() at time zone 'America/Guayaquil')::date),
         factura_valor = v_valor, oc_numero = coalesce(nullif(trim(p->>'oc_numero'), ''), oc_numero), oc_fecha = coalesce(oc_fecha, case when nullif(trim(p->>'oc_numero'), '') is not null then (now() at time zone 'America/Guayaquil')::date end),
         factura_xml = coalesce(nullif(p->>'xml', ''), factura_xml), factura_ruc = coalesce(nullif(trim(p->>'ruc'), ''), factura_ruc),
         factura_clave_acceso = coalesce(nullif(trim(p->>'clave_acceso'), ''), factura_clave_acceso)
   where id = v.id;
  perform _estado_recepcion(v.id);
  return jsonb_build_object('aviso', concat_ws(' ',
    case when v_valor > v.monto_aprobado * (1 + v_tol / 100) then format('La factura ($%s) supera lo aprobado ($%s) en más del %s %%.', v_valor, v.monto_aprobado, v_tol) end,
    case when nullif(trim(p->>'ruc'), '') is not null and v_ruc_prov is not null and trim(p->>'ruc') <> v_ruc_prov then format('El RUC del XML (%s) no es el del proveedor elegido (%s).', trim(p->>'ruc'), v_ruc_prov) end));
end $$;


-- ------------------------------------------------- 3-4. Bodega: saldo, foto del retirado y cambios con aprobación
alter table ot_repuestos add column if not exists foto_retirado text;
comment on column ot_repuestos.foto_retirado is 'Ruta de la foto del repuesto retirado (se exige cuando exigir_foto_repuesto_retirado = si).';
create or replace function parametro_texto(p_clave text, p_defecto text default null) returns text
language sql stable security definer set search_path = public as $$ select coalesce((select valor from configuracion where clave = p_clave), p_defecto) $$;
grant execute on function parametro_texto(text, text) to authenticated;

create table if not exists ot_repuestos_cambios (
  id               uuid primary key default gen_random_uuid(),
  repuesto_id      uuid not null references ot_repuestos(id),
  orden_trabajo_id uuid not null references ordenes_trabajo(id),
  tipo             text not null check (tipo in ('editar','anular')),
  datos            jsonb,
  motivo           text not null,
  estado           text not null default 'pendiente' check (estado in ('pendiente','aprobado','rechazado')),
  comentario       text,
  resuelto_por     uuid references usuarios(id),
  resuelto_en      timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);
create index if not exists ot_repuestos_cambios_pend on ot_repuestos_cambios (estado) where estado = 'pendiente';
comment on table ot_repuestos_cambios is 'Cambios que bodega pide sobre un repuesto ya despachado a una OT (corregir o anular). Los aprueba el maestro o quien tenga aprobar_cambios_bodega.';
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
  select saldo into v_saldo from v_saldos_articulo where id = (p->>'articulo_id')::uuid;
  if coalesce(v_saldo, 0) < (p->>'cantidad')::numeric then
    raise exception 'Saldo insuficiente: hay % y se quiere despachar %. No se despachan artículos sin saldo.', coalesce(v_saldo, 0), (p->>'cantidad')::numeric;
  end if;
  if parametro_texto('exigir_foto_repuesto_retirado', 'no') = 'si' and coalesce(p->>'foto_retirado', '') = '' then
    raise exception 'Falta la foto del repuesto retirado.';
  end if;
  v_costo := case when v_tipo = 'CONTABLE' then coalesce((select costo from articulos_costos where articulo_id = (p->>'articulo_id')::uuid), 0) else 0 end;

  perform set_config('taller.desde_ot', 'si', true);
  perform pg_advisory_xact_lock(hashtext('ot_repuestos' || v_ot::text));
  insert into ot_repuestos (orden_trabajo_id, numero_linea, articulo_id, cantidad, tecnico_id, trabajo_id, taller, costo_unitario,
                            llanta, motivo_llanta, kit_embrague, frenos, aceite, inyeccion, observacion, foto_retirado)
  values (v_ot, coalesce((select max(numero_linea) from ot_repuestos where orden_trabajo_id = v_ot), 0) + 1,
          (p->>'articulo_id')::uuid, (p->>'cantidad')::numeric, (p->>'tecnico_id')::uuid, v_trab.id, v_taller, v_costo,
          nullif(trim(p->>'llanta'), ''), nullif(p->>'motivo_llanta', ''), nullif(p->>'kit_embrague', ''),
          nullif(p->>'frenos', ''), nullif(p->>'aceite', ''), nullif(p->>'inyeccion', ''), nullif(trim(p->>'observacion'), ''), nullif(p->>'foto_retirado', ''))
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

create or replace function editar_repuesto(p_id uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_rep ot_repuestos; v_trab ot_trabajos; v_taller text; v_dev numeric; v_saldo numeric;
begin
  if not (tiene_permiso('bodega') or _permitido('cambio_aprobado')) then raise exception 'Solo bodega corrige repuestos.'; end if;
  select * into v_rep from ot_repuestos where id = p_id;
  -- Sin el permiso de aprobar: queda como solicitud de cambio para el maestro
  if not (tiene_permiso('aprobar_cambios_bodega') or _permitido('cambio_aprobado')) then
    if v_rep.id is null or v_rep.anulado then raise exception 'La línea no existe o está anulada.'; end if;
    if coalesce(trim(p->>'motivo_cambio'), '') = '' then raise exception 'Escriba por qué se corrige (lo revisa el maestro).'; end if;
    if exists (select 1 from ot_repuestos_cambios where repuesto_id = p_id and estado = 'pendiente') then raise exception 'Esta línea ya tiene un cambio esperando aprobación.'; end if;
    insert into ot_repuestos_cambios (repuesto_id, orden_trabajo_id, tipo, datos, motivo) values (p_id, v_rep.orden_trabajo_id, 'editar', p - 'motivo_cambio', trim(p->>'motivo_cambio'));
    return jsonb_build_object('id', p_id, 'pendiente', true);
  end if;
  if v_rep.id is null or v_rep.anulado then raise exception 'La línea no existe o está anulada.'; end if;
  if not ot_abierta(v_rep.orden_trabajo_id) then raise exception 'La OT está cerrada o anulada: ya no se modifica.'; end if;
  if coalesce((p->>'cantidad')::numeric, 0) <= 0 then raise exception 'La cantidad debe ser mayor a 0.'; end if;
  select coalesce(sum(cantidad), 0) into v_dev from ot_repuestos_devoluciones where repuesto_id = p_id and not anulado;
  if (p->>'cantidad')::numeric < v_dev then
    raise exception 'Ya se devolvieron % unidades: la cantidad no puede ser menor.', v_dev;
  end if;
  if (p->>'cantidad')::numeric > v_rep.cantidad and coalesce((select saldo from v_saldos_articulo where id = v_rep.articulo_id), 0) < (p->>'cantidad')::numeric - v_rep.cantidad then
    raise exception 'Saldo insuficiente para aumentar la cantidad.';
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

create or replace function anular_repuesto(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare v_rep ot_repuestos;
begin
  if not (tiene_permiso('bodega') or _permitido('cambio_aprobado')) then raise exception 'Solo bodega anula repuestos.'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo de la anulación.'; end if;
  select * into v_rep from ot_repuestos where id = p_id;
  if not (tiene_permiso('aprobar_cambios_bodega') or _permitido('cambio_aprobado')) then
    if v_rep.id is null or v_rep.anulado then raise exception 'La línea no existe o ya está anulada.'; end if;
    if exists (select 1 from ot_repuestos_cambios where repuesto_id = p_id and estado = 'pendiente') then raise exception 'Esta línea ya tiene un cambio esperando aprobación.'; end if;
    insert into ot_repuestos_cambios (repuesto_id, orden_trabajo_id, tipo, motivo) values (p_id, v_rep.orden_trabajo_id, 'anular', trim(p_motivo));
    return;
  end if;
  if v_rep.id is null or v_rep.anulado then raise exception 'La línea no existe o ya está anulada.'; end if;
  if not ot_abierta(v_rep.orden_trabajo_id) then raise exception 'La OT está cerrada o anulada: ya no se modifica.'; end if;
  perform set_config('taller.desde_ot', 'si', true);
  update movimientos_inventario set anulado = true, anulado_motivo = 'Línea de repuesto anulada en la OT: ' || trim(p_motivo)
   where not anulado and (id = v_rep.movimiento_id or id in (select movimiento_id from ot_repuestos_devoluciones where repuesto_id = p_id and not anulado));
  update ot_repuestos_devoluciones set anulado = true, anulado_motivo = 'Línea anulada: ' || trim(p_motivo) where repuesto_id = p_id and not anulado;
  update ot_repuestos set anulado = true, anulado_motivo = trim(p_motivo) where id = p_id;
end $$;


create or replace function resolver_cambio_repuesto(p_id uuid, p_aprobar boolean, p_comentario text default null) returns void
language plpgsql security definer set search_path = public as $$
declare c ot_repuestos_cambios;
begin
  if not tiene_permiso('aprobar_cambios_bodega') then raise exception 'Los cambios de bodega los aprueba el maestro.'; end if;
  select * into c from ot_repuestos_cambios where id = p_id for update;
  if c.id is null or c.estado <> 'pendiente' then raise exception 'La solicitud no está pendiente.'; end if;
  if p_aprobar then
    perform set_config('taller.cambio_aprobado', 'si', true);
    if c.tipo = 'editar' then perform editar_repuesto(c.repuesto_id, c.datos); else perform anular_repuesto(c.repuesto_id, c.motivo); end if;
    perform set_config('taller.cambio_aprobado', '', true);
  elsif coalesce(trim(p_comentario), '') = '' then raise exception 'Escriba por qué se rechaza.';
  end if;
  update ot_repuestos_cambios set estado = case when p_aprobar then 'aprobado' else 'rechazado' end, comentario = nullif(trim(p_comentario), ''),
         resuelto_por = usuario_actual(), resuelto_en = now() where id = p_id;
end $$;

create or replace view v_repuestos_cambios as
select c.id, c.repuesto_id, c.orden_trabajo_id, o.numero as ot_numero, ve.codigo as vehiculo, c.tipo, c.datos, c.motivo, c.estado, c.comentario, c.creado_en, c.resuelto_en,
       r.numero_linea, a.codigo as articulo_codigo, a.nombre as articulo, r.cantidad as cantidad_actual, u.nombre_completo as pedido_por, ur.nombre_completo as resuelto_por
  from ot_repuestos_cambios c join ot_repuestos r on r.id = c.repuesto_id join articulos a on a.id = r.articulo_id
  join ordenes_trabajo o on o.id = c.orden_trabajo_id left join vehiculos ve on ve.id = o.vehiculo_id
  left join usuarios u on u.id = c.creado_por left join usuarios ur on ur.id = c.resuelto_por
 where (select tiene_permiso('bodega') or tiene_permiso('operar_ot') or tiene_permiso('aprobar_cambios_bodega'));
grant select on v_repuestos_cambios to authenticated;

-- ------------------------------------------------- 5. Rescates de unidades en ruta
create table if not exists rescates (
  id               uuid primary key default gen_random_uuid(),
  numero           text unique,
  vehiculo_id      uuid not null references vehiculos(id),
  conductor_id     uuid references conductores(id),
  fecha_reporte    timestamptz not null default now(),
  ubicacion        text not null,
  falla_reportada  text not null,
  prioridad        text not null default 'alta' check (prioridad in ('alta','media','baja')),
  vehiculo_apoyo   text,
  estado           text not null default 'asignado' check (estado in ('asignado','en_curso','resuelto_en_ruta','requiere_taller','cerrado')),
  resultado        text,
  cerrado_en       timestamptz,
  cerrado_por      uuid references usuarios(id),
  orden_trabajo_id uuid references ordenes_trabajo(id),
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
create table if not exists rescate_tecnicos (
  id               uuid primary key default gen_random_uuid(),
  rescate_id       uuid not null references rescates(id),
  tecnico_id       uuid not null references tecnicos(id),
  horas            numeric(6,2) check (horas is null or horas >= 0),
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  unique (rescate_id, tecnico_id)
);
create table if not exists rescate_bitacora (
  id               uuid primary key default gen_random_uuid(),
  rescate_id       uuid not null references rescates(id),
  tecnico_id       uuid references tecnicos(id),
  fecha_hora       timestamptz not null default now(),
  tipo             text not null check (tipo in ('salida','llegada','diagnostico','trabajo','solucion','remolque','regreso','nota')),
  texto            text not null,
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
create table if not exists rescate_repuestos (
  id               uuid primary key default gen_random_uuid(),
  rescate_id       uuid not null references rescates(id),
  articulo_id      uuid not null references articulos(id),
  cantidad         numeric(14,3) not null check (cantidad > 0),
  tecnico_id       uuid references tecnicos(id),
  costo_unitario   numeric(14,4) not null default 0,
  movimiento_id    uuid references movimientos_inventario(id),
  usado            numeric(14,3) check (usado is null or usado >= 0),
  devuelto         numeric(14,3) not null default 0,
  devolucion_movimiento_id uuid references movimientos_inventario(id),
  liquidado_en     timestamptz,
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
create index if not exists rescate_bitacora_r on rescate_bitacora (rescate_id, fecha_hora);
create index if not exists rescate_repuestos_r on rescate_repuestos (rescate_id);
comment on table rescates is 'Orden de rescate de una unidad en ruta (RC-año-número): técnicos asignados, bitácora, repuestos llevados y liquidación.';
comment on column rescates.estado is 'asignado → en_curso → resuelto_en_ruta | requiere_taller → cerrado.';
comment on table rescate_tecnicos is 'Técnicos asignados al rescate y sus horas reales (no suman a la producción estándar).';
comment on table rescate_bitacora is 'Bitácora del rescate que escribe el técnico: salida, llegada, diagnóstico, trabajo, solución, remolque, regreso.';
comment on table rescate_repuestos is 'Repuestos que bodega despacha al rescate. Al liquidar: lo usado queda como costo de la unidad y lo no usado vuelve al kardex.';

-- Entradas y salidas del kardex que vienen de compras o rescates: solo se cambian desde su módulo.
alter table movimientos_inventario drop constraint if exists movimientos_inventario_origen_check;
alter table movimientos_inventario add constraint movimientos_inventario_origen_check check (origen in ('kardex','manual','ot','compra','rescate'));
create or replace function tg_movimiento_compra() returns trigger
language plpgsql as $$
begin
  if importando() or _permitido('compra') or _permitido('rescate') then return new; end if;
  if tg_op = 'INSERT' and new.origen in ('compra','rescate') then raise exception 'Este movimiento se registra desde su módulo (Compras o Rescates).'; end if;
  if tg_op = 'UPDATE' and old.origen in ('compra','rescate') and (new.entrada, new.salida, new.articulo_id, new.fecha, new.anulado, new.origen) is distinct from (old.entrada, old.salida, old.articulo_id, old.fecha, old.anulado, old.origen) then
    raise exception 'Este movimiento viene de %: corríjalo desde ese módulo.', case when old.origen = 'compra' then 'una compra' else 'un rescate' end;
  end if;
  return new;
end $$;

do $$ begin perform aplicar_reglas_comunes(); end $$;
do $$
declare t text;
begin
  foreach t in array array['rescates','rescate_tecnicos','rescate_bitacora','rescate_repuestos','ot_repuestos_cambios'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists leer on %I', t);
    execute format('create policy leer on %I for select to authenticated using ((select rol_actual() is not null))', t);
    execute format('grant select on %I to authenticated', t);
    execute format('revoke insert, update, delete on %I from authenticated', t);
  end loop;
end $$;

create or replace function _rescate(p_id uuid) returns rescates
language plpgsql stable security definer set search_path = public as $$
declare v rescates;
begin
  select * into v from rescates where id = p_id;
  if v.id is null or v.anulado then raise exception 'Rescate no encontrado o anulado.'; end if;
  return v;
end $$;

-- p: { id?, vehiculo_id, conductor_id, fecha_reporte, ubicacion, falla_reportada, prioridad, vehiculo_apoyo, tecnicos: [uuid] }
create or replace function guardar_rescate(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v rescates; t text;
begin
  if not tiene_permiso('operar_ot') then raise exception 'Los rescates los asigna el supervisor.'; end if;
  if coalesce(trim(p->>'ubicacion'), '') = '' or coalesce(trim(p->>'falla_reportada'), '') = '' then raise exception 'Escriba dónde está la unidad y qué falla reporta.'; end if;
  if jsonb_array_length(coalesce(p->'tecnicos', '[]'::jsonb)) = 0 then raise exception 'Asigne al menos un técnico.'; end if;
  if nullif(p->>'id', '') is null then
    if nullif(p->>'vehiculo_id', '') is null then raise exception 'Elija la unidad.'; end if;
    insert into rescates (numero, vehiculo_id, conductor_id, fecha_reporte, ubicacion, falla_reportada, prioridad, vehiculo_apoyo)
    values (siguiente_numero('RC'), (p->>'vehiculo_id')::uuid, nullif(p->>'conductor_id', '')::uuid, coalesce(nullif(p->>'fecha_reporte', '')::timestamptz, now()),
            trim(p->>'ubicacion'), trim(p->>'falla_reportada'), coalesce(nullif(p->>'prioridad', ''), 'alta'), nullif(trim(p->>'vehiculo_apoyo'), ''))
    returning * into v;
  else
    v := _rescate((p->>'id')::uuid);
    if v.estado = 'cerrado' then raise exception 'El rescate está cerrado.'; end if;
    update rescates set conductor_id = nullif(p->>'conductor_id', '')::uuid, ubicacion = trim(p->>'ubicacion'), falla_reportada = trim(p->>'falla_reportada'),
           prioridad = coalesce(nullif(p->>'prioridad', ''), prioridad), vehiculo_apoyo = nullif(trim(p->>'vehiculo_apoyo'), '') where id = v.id returning * into v;
  end if;
  for t in select jsonb_array_elements_text(p->'tecnicos') loop
    insert into rescate_tecnicos (rescate_id, tecnico_id) values (v.id, t::uuid) on conflict (rescate_id, tecnico_id) do nothing;
  end loop;
  return jsonb_build_object('id', v.id, 'numero', v.numero);
end $$;

-- Bitácora: la escribe un técnico asignado (o el supervisor). Salida → en curso; solución / remolque → resultado.
create or replace function registrar_bitacora_rescate(p_rescate uuid, p_tipo text, p_texto text) returns uuid
language plpgsql security definer set search_path = public as $$
declare v rescates; v_tec uuid := tecnico_actual(); v_id uuid;
begin
  v := _rescate(p_rescate);
  if v.estado = 'cerrado' then raise exception 'El rescate está cerrado.'; end if;
  if not (tiene_permiso('operar_ot') or exists (select 1 from rescate_tecnicos where rescate_id = v.id and tecnico_id = v_tec)) then
    raise exception 'Solo los técnicos asignados al rescate escriben su bitácora.';
  end if;
  if coalesce(trim(p_texto), '') = '' then raise exception 'Escriba lo que pasó.'; end if;
  insert into rescate_bitacora (rescate_id, tecnico_id, tipo, texto) values (v.id, v_tec, p_tipo, trim(p_texto)) returning id into v_id;
  update rescates set estado = case when p_tipo = 'solucion' then 'resuelto_en_ruta' when p_tipo = 'remolque' then 'requiere_taller'
                                    when estado = 'asignado' then 'en_curso' else estado end where id = v.id;
  return v_id;
end $$;

-- Bodega despacha al rescate (no más de lo que hay en saldo).
create or replace function despachar_rescate(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v rescates; v_saldo numeric; v_tipo text; v_mov uuid; v_id uuid; v_veh vehiculos;
begin
  if not tiene_permiso('bodega') then raise exception 'Solo bodega despacha repuestos.'; end if;
  v := _rescate((p->>'rescate_id')::uuid);
  if v.estado = 'cerrado' then raise exception 'El rescate está cerrado.'; end if;
  if coalesce(_num(p->>'cantidad'), 0) <= 0 then raise exception 'La cantidad debe ser mayor a 0.'; end if;
  select tipo into v_tipo from articulos where id = (p->>'articulo_id')::uuid and not anulado;
  if v_tipo is null then raise exception 'El artículo no existe.'; end if;
  select saldo into v_saldo from v_saldos_articulo where id = (p->>'articulo_id')::uuid;
  if coalesce(v_saldo, 0) < _num(p->>'cantidad') then
    raise exception 'Saldo insuficiente: hay % y se quiere despachar %. No se despachan artículos sin saldo.', coalesce(v_saldo, 0), _num(p->>'cantidad');
  end if;
  select * into v_veh from vehiculos where id = v.vehiculo_id;
  perform set_config('taller.rescate', 'si', true);
  insert into movimientos_inventario (fecha, articulo_id, salida, ot_referencia, movil, vehiculo_id, observacion, origen)
  values ((now() at time zone 'America/Guayaquil')::date, (p->>'articulo_id')::uuid, _num(p->>'cantidad'), v.numero, v_veh.codigo, v_veh.id,
          'Rescate ' || v.numero || coalesce(' · ' || nullif(trim(p->>'observacion'), ''), ''), 'rescate')
  returning id into v_mov;
  insert into rescate_repuestos (rescate_id, articulo_id, cantidad, tecnico_id, costo_unitario, movimiento_id, observacion)
  values (v.id, (p->>'articulo_id')::uuid, _num(p->>'cantidad'), nullif(p->>'tecnico_id', '')::uuid,
          case when v_tipo = 'CONTABLE' then coalesce((select costo from articulos_costos where articulo_id = (p->>'articulo_id')::uuid), 0) else 0 end,
          v_mov, nullif(trim(p->>'observacion'), ''))
  returning id into v_id;
  return jsonb_build_object('id', v_id, 'saldo', v_saldo - _num(p->>'cantidad'));
end $$;

-- Liquidación: cuánto se usó de cada línea; lo no usado vuelve al kardex.
-- p_items: [{id, usado}]
create or replace function liquidar_rescate(p_rescate uuid, p_items jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare v rescates; x jsonb; r rescate_repuestos; v_dev numeric; v_mov uuid; n int := 0; v_veh vehiculos;
begin
  if not tiene_permiso('bodega') then raise exception 'La liquidación la registra bodega.'; end if;
  v := _rescate(p_rescate);
  select * into v_veh from vehiculos where id = v.vehiculo_id;
  perform set_config('taller.rescate', 'si', true);
  for x in select * from jsonb_array_elements(coalesce(p_items, '[]'::jsonb)) loop
    select * into r from rescate_repuestos where id = (x->>'id')::uuid and rescate_id = v.id and not anulado for update;
    if r.id is null then raise exception 'Línea no válida.'; end if;
    if r.liquidado_en is not null then raise exception 'La línea de % ya está liquidada.', (select nombre from articulos where id = r.articulo_id); end if;
    if _num(x->>'usado') is null or _num(x->>'usado') < 0 or _num(x->>'usado') > r.cantidad then raise exception 'Lo usado debe estar entre 0 y %.', r.cantidad; end if;
    v_dev := r.cantidad - _num(x->>'usado'); v_mov := null;
    if v_dev > 0 then
      insert into movimientos_inventario (fecha, articulo_id, entrada, ot_referencia, movil, vehiculo_id, observacion, origen)
      values ((now() at time zone 'America/Guayaquil')::date, r.articulo_id, v_dev, v.numero, v_veh.codigo, v_veh.id, 'Devolución de rescate ' || v.numero || ' (no se usó)', 'rescate')
      returning id into v_mov;
    end if;
    update rescate_repuestos set usado = _num(x->>'usado'), devuelto = v_dev, devolucion_movimiento_id = v_mov, liquidado_en = now() where id = r.id;
    n := n + 1;
  end loop;
  return n;
end $$;

create or replace function anular_repuesto_rescate(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare r rescate_repuestos;
begin
  if not tiene_permiso('aprobar_cambios_bodega') then raise exception 'Anular un despacho ya hecho lo aprueba el maestro.'; end if;
  select * into r from rescate_repuestos where id = p_id and not anulado;
  if r.id is null then raise exception 'Línea no encontrada.'; end if;
  if r.liquidado_en is not null then raise exception 'La línea ya está liquidada.'; end if;
  perform set_config('taller.rescate', 'si', true);
  update movimientos_inventario set anulado = true, anulado_motivo = 'Despacho de rescate anulado: ' || trim(p_motivo) where id = r.movimiento_id;
  update rescate_repuestos set anulado = true, anulado_motivo = trim(p_motivo) where id = p_id;
end $$;

-- Cierre: horas reales de cada técnico y, si va al taller, se abre la OT con la bitácora.
-- p: { resultado: 'resuelto_en_ruta'|'requiere_taller', comentario, horas: [{tecnico_id, horas}], abrir_ot: bool, lectura }
create or replace function cerrar_rescate(p_id uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v rescates; x jsonb; v_ot ordenes_trabajo; v_veh vehiculos; v_bit text;
begin
  if not tiene_permiso('operar_ot') then raise exception 'El rescate lo cierra el supervisor.'; end if;
  v := _rescate(p_id);
  if v.estado = 'cerrado' then raise exception 'El rescate ya está cerrado.'; end if;
  if coalesce(p->>'resultado', '') not in ('resuelto_en_ruta','requiere_taller') then raise exception 'Elija cómo terminó el rescate.'; end if;
  for x in select * from jsonb_array_elements(coalesce(p->'horas', '[]'::jsonb)) loop
    update rescate_tecnicos set horas = _num(x->>'horas') where rescate_id = v.id and tecnico_id = (x->>'tecnico_id')::uuid;
  end loop;
  if p->>'resultado' = 'requiere_taller' and coalesce((p->>'abrir_ot')::boolean, false) then
    select * into v_veh from vehiculos where id = v.vehiculo_id;
    select * into v_ot from ordenes_trabajo where vehiculo_id = v.vehiculo_id and estado <> 'entregado' and not anulado limit 1;
    if v_ot.id is null then
      select string_agg(to_char(b.fecha_hora at time zone 'America/Guayaquil', 'DD/MM HH24:MI') || ' ' || b.tipo || ': ' || b.texto, E'\n' order by b.fecha_hora)
        into v_bit from rescate_bitacora b where b.rescate_id = v.id and not b.anulado;
      insert into ordenes_trabajo (numero, id_local, formato, vehiculo_id, conductor_id, lectura, motivo_ingreso, falla_reportada, prioridad, inmovilizado, estado,
                                   fecha_apertura, centro_costo_id, cliente_id, observaciones_recepcion)
      values (siguiente_numero('OT'), gen_random_uuid(), 'segmentos', v_veh.id, v.conductor_id, greatest(coalesce(_num(p->>'lectura'), v_veh.lectura_actual), v_veh.lectura_actual),
              'correctivo', v.falla_reportada, 'alta', true, 'recepcion', now(), v_veh.centro_costo_id, case when v_veh.propiedad = 'rentado' then v_veh.cliente_id end,
              'Viene del rescate ' || v.numero || ' (' || v.ubicacion || ').' || coalesce(E'\nBitácora:\n' || v_bit, ''))
      returning * into v_ot;
      insert into ot_solicitudes (orden_trabajo_id, descripcion, taller_sugerido) values (v_ot.id, 'Rescate ' || v.numero || ': ' || v.falla_reportada, 'mecanica');
    end if;
  end if;
  update rescates set estado = 'cerrado', resultado = p->>'resultado' || coalesce(': ' || nullif(trim(p->>'comentario'), ''), ''), cerrado_en = now(), cerrado_por = usuario_actual(),
         orden_trabajo_id = coalesce(v_ot.id, orden_trabajo_id) where id = v.id;
  return jsonb_build_object('ot_numero', v_ot.numero, 'ot_id', v_ot.id,
    'por_liquidar', (select count(*) from rescate_repuestos where rescate_id = v.id and not anulado and liquidado_en is null));
end $$;

create or replace view v_rescates as
select r.id, r.numero, r.vehiculo_id, ve.codigo as vehiculo, ve.placa, r.conductor_id, c.nombres || ' ' || c.apellidos as conductor, r.fecha_reporte, r.ubicacion,
       r.falla_reportada, r.prioridad, r.vehiculo_apoyo, r.estado, r.resultado, r.cerrado_en, r.orden_trabajo_id, o.numero as ot_numero, r.anulado, r.anulado_motivo, r.creado_en,
       (select string_agg(t.codigo, ', ' order by t.codigo) from rescate_tecnicos rt join tecnicos t on t.id = rt.tecnico_id where rt.rescate_id = r.id) as tecnicos,
       (select array_agg(rt.tecnico_id) from rescate_tecnicos rt where rt.rescate_id = r.id) as tecnico_ids,
       (select coalesce(sum(rt.horas), 0) from rescate_tecnicos rt where rt.rescate_id = r.id) as horas,
       (select count(*) from rescate_bitacora b where b.rescate_id = r.id and not b.anulado) as entradas_bitacora,
       (select count(*) from rescate_repuestos x where x.rescate_id = r.id and not x.anulado) as repuestos,
       (select count(*) from rescate_repuestos x where x.rescate_id = r.id and not x.anulado and x.liquidado_en is null) as por_liquidar,
       case when (select tiene_permiso('ver_costos')) then (select coalesce(sum(coalesce(x.usado, x.cantidad) * x.costo_unitario), 0) from rescate_repuestos x where x.rescate_id = r.id and not x.anulado) end as costo_repuestos
  from rescates r join vehiculos ve on ve.id = r.vehiculo_id left join conductores c on c.id = r.conductor_id left join ordenes_trabajo o on o.id = r.orden_trabajo_id
 where (select rol_actual() is not null);
grant select on v_rescates to authenticated;

create or replace view v_rescate_repuestos as
select x.id, x.rescate_id, x.articulo_id, a.codigo, a.nombre as articulo, a.tipo, x.cantidad, x.usado, x.devuelto, x.liquidado_en, x.observacion, x.creado_en, x.anulado,
       t.codigo as tecnico_codigo, case when (select tiene_permiso('ver_costos')) then x.costo_unitario end as costo_unitario
  from rescate_repuestos x join articulos a on a.id = x.articulo_id left join tecnicos t on t.id = x.tecnico_id
 where (select rol_actual() is not null);
grant select on v_rescate_repuestos to authenticated;

-- ------------------------------------------------- 6. Portal de proveedores
create table if not exists proveedor_invitaciones (
  id               uuid primary key default gen_random_uuid(),
  proveedor_id     uuid not null references proveedores(id),
  solicitud_id     uuid references compras_solicitudes(id),
  tercero_id       uuid references ot_terceros(id),
  mensaje          text,
  fecha_limite     date,
  cotizacion_compra_id uuid references compras_cotizaciones(id),
  cotizacion_tercero_id uuid references ot_cotizaciones(id),
  avance           text not null default 'pendiente' check (avance in ('pendiente','en_proceso','terminado')),
  avance_nota      text,
  avance_en        timestamptz,
  factura_numero   text,
  factura_fecha    date,
  factura_valor    numeric(12,2),
  factura_xml      text,
  factura_ruc      text,
  factura_clave_acceso text,
  factura_estado   text not null default 'sin_factura' check (factura_estado in ('sin_factura','por_revisar','aceptada','rechazada')),
  factura_comentario text,
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  check ((solicitud_id is not null) <> (tercero_id is not null)),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create unique index if not exists proveedor_invitaciones_unica on proveedor_invitaciones (proveedor_id, coalesce(solicitud_id, tercero_id)) where not anulado;
create table if not exists proveedor_proformas (
  id               uuid primary key default gen_random_uuid(),
  proveedor_id     uuid not null references proveedores(id),
  fecha            date not null default ((now() at time zone 'America/Guayaquil')::date),
  referencia       text,
  descripcion      text not null,
  unidad_texto     text,
  items            jsonb not null default '[]'::jsonb,
  iva_pct          numeric(5,2) not null default 15,
  subtotal         numeric(12,2) not null default 0,
  total            numeric(12,2) generated always as (round(subtotal * (1 + iva_pct / 100), 2)) stored,
  plazo_dias       int,
  estado           text not null default 'recibida' check (estado in ('recibida','vinculada','rechazada')),
  solicitud_id     uuid references compras_solicitudes(id),
  tercero_id       uuid references ot_terceros(id),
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
alter table ot_cotizaciones add column if not exists origen text not null default 'interna' check (origen in ('interna','proveedor'));
alter table compras_cotizaciones add column if not exists origen text not null default 'interna' check (origen in ('interna','proveedor'));
alter table ot_terceros add column if not exists factura_xml text;
alter table ot_terceros add column if not exists factura_fecha date;
comment on table proveedor_invitaciones is 'Pedido de cotización a un proveedor (de una solicitud de compra o de un trabajo de tercero de la OT), con su cotización, avance y factura subida por el proveedor.';
comment on table proveedor_proformas is 'Proformas que el proveedor envía por su cuenta desde el portal; compras las vincula a una solicitud o a un trabajo de tercero.';

do $$ begin perform aplicar_reglas_comunes(); end $$;
do $$
declare t text;
begin
  foreach t in array array['proveedor_invitaciones','proveedor_proformas'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists leer on %I', t);
    execute format('create policy leer on %I for select to authenticated using ((select tiene_permiso(''compras'') or tiene_permiso(''operar_ot'')))', t);
    execute format('grant select on %I to authenticated', t);
    execute format('revoke insert, update, delete on %I from authenticated', t);
  end loop;
end $$;

-- Invitar proveedores a cotizar (compras: solicitudes; compras o supervisor: terceros de OT).
create or replace function invitar_proveedores(p_solicitud uuid, p_tercero uuid, p_proveedores uuid[], p_mensaje text default null, p_fecha_limite date default null) returns int
language plpgsql security definer set search_path = public as $$
declare n int := 0; v uuid;
begin
  if p_solicitud is not null and not tiene_permiso('compras') then raise exception 'Invita a cotizar la persona de compras.'; end if;
  if p_tercero is not null and not (tiene_permiso('compras') or tiene_permiso('operar_ot')) then raise exception 'Invita a cotizar compras o el supervisor.'; end if;
  if (p_solicitud is null) = (p_tercero is null) then raise exception 'Indique la solicitud o el trabajo de tercero.'; end if;
  foreach v in array coalesce(p_proveedores, '{}') loop
    insert into proveedor_invitaciones (proveedor_id, solicitud_id, tercero_id, mensaje, fecha_limite)
    values (v, p_solicitud, p_tercero, nullif(trim(p_mensaje), ''), p_fecha_limite) on conflict do nothing;
    n := n + 1;
  end loop;
  return n;
end $$;

-- ¿Ganó el proveedor? (su cotización es la elegida o la aprobada)
create or replace function _invitacion_adjudicada(i proveedor_invitaciones) returns boolean
language sql stable security definer set search_path = public as $$
  select case when i.solicitud_id is not null then exists (select 1 from compras_solicitudes s where s.id = i.solicitud_id and s.cotizacion_id = i.cotizacion_compra_id
                                                              and s.estado not in ('solicitado','cotizando','por_aprobar') and not s.anulado)
              else exists (select 1 from ot_terceros t where t.id = i.tercero_id and t.cotizacion_id = i.cotizacion_tercero_id and t.estado <> 'cotizando' and not t.anulado) end
$$;

-- --------- Funciones del portal (las únicas que el proveedor puede llamar)
create or replace function portal_inicio() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_prov uuid := proveedor_actual(); r jsonb;
begin
  if v_prov is null then raise exception 'Su usuario no está vinculado a un proveedor.'; end if;
  select jsonb_build_object(
    'proveedor', (select jsonb_build_object('id', id, 'nombre', nombre, 'ruc', ruc) from proveedores where id = v_prov),
    'iva_pct', parametro_num('iva_pct', 15),
    'invitaciones', coalesce((select jsonb_agg(x order by x->>'creado_en' desc) from (
      select jsonb_build_object('id', i.id, 'creado_en', i.creado_en, 'mensaje', i.mensaje, 'fecha_limite', i.fecha_limite, 'avance', i.avance, 'avance_nota', i.avance_nota,
             'factura_estado', case when coalesce((select s.factura_numero from compras_solicitudes s where s.id = i.solicitud_id), (select t.factura_numero from ot_terceros t where t.id = i.tercero_id)) is not null
                                     and _invitacion_adjudicada(i) then 'aceptada' else i.factura_estado end,
             'factura_numero', coalesce((select s.factura_numero from compras_solicitudes s where s.id = i.solicitud_id and _invitacion_adjudicada(i)), (select t.factura_numero from ot_terceros t where t.id = i.tercero_id and _invitacion_adjudicada(i)), i.factura_numero),
             'factura_valor', coalesce((select s.factura_valor from compras_solicitudes s where s.id = i.solicitud_id and _invitacion_adjudicada(i)), (select t.factura_valor from ot_terceros t where t.id = i.tercero_id and _invitacion_adjudicada(i)), i.factura_valor),
             'factura_comentario', i.factura_comentario,
             'adjudicada', _invitacion_adjudicada(i),
             'cerrada', case when i.solicitud_id is not null then (select s.estado not in ('solicitado','cotizando','por_aprobar') and s.cotizacion_id is distinct from i.cotizacion_compra_id from compras_solicitudes s where s.id = i.solicitud_id)
                             else (select t.estado <> 'cotizando' and t.cotizacion_id is distinct from i.cotizacion_tercero_id from ot_terceros t where t.id = i.tercero_id) end,
             'tipo', case when i.solicitud_id is not null then 'compra' else 'tercero' end,
             'documento', coalesce((select s.numero from compras_solicitudes s where s.id = i.solicitud_id), (select o.numero from ot_terceros t join ordenes_trabajo o on o.id = t.orden_trabajo_id where t.id = i.tercero_id)),
             'clase', coalesce((select s.tipo from compras_solicitudes s where s.id = i.solicitud_id), 'tercero'),
             'unidad', coalesce((select ve.codigo from compras_solicitudes s join vehiculos ve on ve.id = s.vehiculo_id where s.id = i.solicitud_id),
                                (select ve.codigo from ot_terceros t join ordenes_trabajo o on o.id = t.orden_trabajo_id join vehiculos ve on ve.id = o.vehiculo_id where t.id = i.tercero_id)),
             'descripcion', coalesce((select coalesce(s.justificacion, '') from compras_solicitudes s where s.id = i.solicitud_id), (select t.descripcion from ot_terceros t where t.id = i.tercero_id)),
             'lineas', case when i.solicitud_id is not null then (select coalesce(jsonb_agg(jsonb_build_object('id', l.id, 'descripcion', l.descripcion, 'cantidad', l.cantidad, 'unidad', l.unidad, 'observacion', l.observacion,
                                 'precio', (select precio_unitario from compras_cotizacion_items ci where ci.cotizacion_id = i.cotizacion_compra_id and ci.linea_id = l.id)) order by l.numero_linea), '[]')
                                 from compras_lineas l where l.solicitud_id = i.solicitud_id and not l.anulado) end,
             'mi_cotizacion', coalesce((select jsonb_build_object('subtotal', c.subtotal, 'iva_pct', c.iva_pct, 'total', c.total, 'plazo', c.plazo_entrega_dias, 'referencia', c.referencia, 'observacion', c.observacion)
                                          from compras_cotizaciones c where c.id = i.cotizacion_compra_id and not c.anulado),
                                       (select jsonb_build_object('subtotal', c.subtotal, 'iva_pct', c.iva_pct, 'total', c.total, 'plazo', c.plazo_dias, 'observacion', c.observacion)
                                          from ot_cotizaciones c where c.id = i.cotizacion_tercero_id and not c.anulado))) x
        from proveedor_invitaciones i where i.proveedor_id = v_prov and not i.anulado) q), '[]'),
    'proformas', coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'fecha', f.fecha, 'referencia', f.referencia, 'descripcion', f.descripcion, 'unidad_texto', f.unidad_texto,
                     'items', f.items, 'subtotal', f.subtotal, 'iva_pct', f.iva_pct, 'total', f.total, 'estado', f.estado, 'comentario', f.comentario,
                     'documento', coalesce((select numero from compras_solicitudes where id = f.solicitud_id), (select o.numero from ot_terceros t join ordenes_trabajo o on o.id = t.orden_trabajo_id where t.id = f.tercero_id)))
                     order by f.creado_en desc) from proveedor_proformas f where f.proveedor_id = v_prov and not f.anulado), '[]')
  ) into r;
  return r;
end $$;

-- Cotizar una invitación. p: { referencia, plazo, iva_pct, observacion, precios: [{linea_id, precio_unitario}] (compras) | subtotal (terceros) }
create or replace function portal_cotizar(p_invitacion uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare i proveedor_invitaciones; v_cot jsonb; v_id uuid; v_ter ot_terceros;
begin
  select * into i from proveedor_invitaciones where id = p_invitacion and proveedor_id = proveedor_actual() and not anulado;
  if i.id is null then raise exception 'Solicitud no encontrada.'; end if;
  if i.solicitud_id is not null then
    perform set_config('taller.portal', 'si', true);
    v_cot := guardar_cotizacion_compra(jsonb_build_object('id', (select id from compras_cotizaciones where id = i.cotizacion_compra_id and not anulado),
              'solicitud_id', i.solicitud_id, 'proveedor_id', i.proveedor_id, 'referencia', p->>'referencia', 'plazo_entrega_dias', p->>'plazo',
              'iva_pct', p->>'iva_pct', 'observacion', p->>'observacion', 'precios', p->'precios'));
    perform set_config('taller.portal', '', true);
    update compras_cotizaciones set origen = 'proveedor' where id = (v_cot->>'id')::uuid;
    update proveedor_invitaciones set cotizacion_compra_id = (v_cot->>'id')::uuid where id = i.id;
    return v_cot;
  end if;
  select * into v_ter from ot_terceros where id = i.tercero_id;
  if v_ter.anulado or v_ter.estado <> 'cotizando' then raise exception 'Ese trabajo ya no está en cotización.'; end if;
  if _num(p->>'subtotal') is null or _num(p->>'subtotal') <= 0 then raise exception 'Escriba el valor (subtotal sin IVA).'; end if;
  if i.cotizacion_tercero_id is not null and exists (select 1 from ot_cotizaciones where id = i.cotizacion_tercero_id and not anulado) then
    update ot_cotizaciones set subtotal = _num(p->>'subtotal'), iva_pct = coalesce(_num(p->>'iva_pct'), iva_pct), plazo_dias = _num(p->>'plazo')::int,
           observacion = nullif(trim(p->>'observacion'), '') where id = i.cotizacion_tercero_id returning id into v_id;
  else
    insert into ot_cotizaciones (tercero_id, proveedor_id, subtotal, iva_pct, plazo_dias, observacion, origen)
    values (v_ter.id, i.proveedor_id, _num(p->>'subtotal'), coalesce(_num(p->>'iva_pct'), parametro_num('iva_pct', 15)), _num(p->>'plazo')::int, nullif(trim(p->>'observacion'), ''), 'proveedor')
    returning id into v_id;
    update proveedor_invitaciones set cotizacion_tercero_id = v_id where id = i.id;
  end if;
  return jsonb_build_object('id', v_id);
end $$;

create or replace function portal_avance(p_invitacion uuid, p_avance text, p_nota text default null) returns void
language plpgsql security definer set search_path = public as $$
declare i proveedor_invitaciones;
begin
  select * into i from proveedor_invitaciones where id = p_invitacion and proveedor_id = proveedor_actual() and not anulado;
  if i.id is null then raise exception 'Solicitud no encontrada.'; end if;
  if not _invitacion_adjudicada(i) then raise exception 'El avance se registra cuando el trabajo le fue adjudicado.'; end if;
  if p_avance not in ('pendiente','en_proceso','terminado') then raise exception 'Avance no válido.'; end if;
  update proveedor_invitaciones set avance = p_avance, avance_nota = nullif(trim(p_nota), ''), avance_en = now() where id = i.id;
end $$;

-- El proveedor sube su factura (XML opcional); compras la revisa y la acepta.
-- p: { numero, fecha, valor, xml, ruc, clave_acceso }
create or replace function portal_factura(p_invitacion uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare i proveedor_invitaciones;
begin
  select * into i from proveedor_invitaciones where id = p_invitacion and proveedor_id = proveedor_actual() and not anulado;
  if i.id is null then raise exception 'Solicitud no encontrada.'; end if;
  if not _invitacion_adjudicada(i) then raise exception 'La factura se sube cuando el trabajo le fue adjudicado.'; end if;
  if i.factura_estado = 'aceptada' then raise exception 'La factura ya fue aceptada.'; end if;
  if coalesce(trim(p->>'numero'), '') = '' or coalesce(_num(p->>'valor'), 0) <= 0 then raise exception 'Escriba el número y el valor de la factura (o cargue el XML).'; end if;
  update proveedor_invitaciones set factura_numero = trim(p->>'numero'), factura_fecha = nullif(p->>'fecha', '')::date, factura_valor = _num(p->>'valor'),
         factura_xml = nullif(p->>'xml', ''), factura_ruc = nullif(trim(p->>'ruc'), ''), factura_clave_acceso = nullif(trim(p->>'clave_acceso'), ''),
         factura_estado = 'por_revisar', factura_comentario = null where id = i.id;
end $$;

-- Proforma por su cuenta. p: { referencia, descripcion, unidad_texto, plazo, iva_pct, items: [{descripcion, cantidad, unidad, precio_unitario}] }
create or replace function portal_proforma(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_prov uuid := proveedor_actual(); v_id uuid; v_sub numeric;
begin
  if v_prov is null then raise exception 'Su usuario no está vinculado a un proveedor.'; end if;
  if coalesce(trim(p->>'descripcion'), '') = '' then raise exception 'Describa el trabajo o los repuestos de la proforma.'; end if;
  if jsonb_array_length(coalesce(p->'items', '[]'::jsonb)) = 0 then raise exception 'Agregue al menos un ítem con su precio.'; end if;
  select round(sum(_num(x->>'cantidad') * _num(x->>'precio_unitario')), 2) into v_sub from jsonb_array_elements(p->'items') x;
  if coalesce(v_sub, 0) <= 0 then raise exception 'Los ítems necesitan cantidad y precio.'; end if;
  insert into proveedor_proformas (proveedor_id, referencia, descripcion, unidad_texto, items, iva_pct, subtotal, plazo_dias)
  values (v_prov, nullif(trim(p->>'referencia'), ''), trim(p->>'descripcion'), nullif(upper(trim(p->>'unidad_texto')), ''), p->'items',
          coalesce(_num(p->>'iva_pct'), parametro_num('iva_pct', 15)), v_sub, _num(p->>'plazo')::int)
  returning id into v_id;
  return v_id;
end $$;

create or replace function portal_anular_proforma(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
begin
  update proveedor_proformas set anulado = true, anulado_motivo = coalesce(nullif(trim(p_motivo), ''), 'Retirada por el proveedor')
   where id = p_id and proveedor_id = proveedor_actual() and estado = 'recibida' and not anulado;
  if not found then raise exception 'Solo se retira una proforma que no ha sido vinculada.'; end if;
end $$;

-- --------- Lado de la empresa: proformas recibidas y facturas del proveedor
-- Vincular una proforma: crea la solicitud de compra con sus líneas y la cotización del proveedor,
-- o la agrega como cotización de un trabajo de tercero. p_tipo: 'nueva_solicitud' | 'tercero'
create or replace function vincular_proforma(p_id uuid, p_tipo text, p_tercero uuid default null, p_tipo_compra text default 'servicio') returns jsonb
language plpgsql security definer set search_path = public as $$
declare f proveedor_proformas; v_sol jsonb; v_cot jsonb; v_ter ot_terceros; v_c uuid;
begin
  if not tiene_permiso('compras') then raise exception 'Las proformas las vincula compras.'; end if;
  select * into f from proveedor_proformas where id = p_id and not anulado for update;
  if f.id is null or f.estado <> 'recibida' then raise exception 'La proforma ya fue vinculada o rechazada.'; end if;
  if p_tipo = 'nueva_solicitud' then
    v_sol := guardar_solicitud_compra(jsonb_build_object('tipo', coalesce(p_tipo_compra, 'servicio'), 'justificacion', 'Proforma ' || coalesce(f.referencia, '') || ' de ' || (select nombre from proveedores where id = f.proveedor_id) || ': ' || f.descripcion,
              'lineas', (select jsonb_agg(jsonb_build_object('descripcion', it->>'descripcion', 'cantidad', it->>'cantidad', 'unidad', coalesce(it->>'unidad', 'UND'))) from jsonb_array_elements(f.items) it)));
    v_cot := guardar_cotizacion_compra(jsonb_build_object('solicitud_id', v_sol->>'id', 'proveedor_id', f.proveedor_id, 'referencia', f.referencia, 'plazo_entrega_dias', f.plazo_dias,
              'iva_pct', f.iva_pct, 'observacion', 'Proforma enviada por el proveedor desde el portal',
              'precios', (select jsonb_agg(jsonb_build_object('linea_id', l.id, 'precio_unitario', (f.items -> (l.numero_linea - 1))->>'precio_unitario'))
                            from compras_lineas l where l.solicitud_id = (v_sol->>'id')::uuid and not l.anulado)));
    update compras_cotizaciones set origen = 'proveedor' where id = (v_cot->>'id')::uuid;
    insert into proveedor_invitaciones (proveedor_id, solicitud_id, cotizacion_compra_id, mensaje)
    values (f.proveedor_id, (v_sol->>'id')::uuid, (v_cot->>'id')::uuid, 'Proforma enviada por el proveedor') on conflict do nothing;
    update proveedor_proformas set estado = 'vinculada', solicitud_id = (v_sol->>'id')::uuid where id = f.id;
    return jsonb_build_object('solicitud_id', v_sol->>'id', 'numero', v_sol->>'numero');
  elsif p_tipo = 'tercero' then
    select * into v_ter from ot_terceros where id = p_tercero and not anulado;
    if v_ter.id is null or v_ter.estado <> 'cotizando' then raise exception 'El trabajo de tercero no existe o ya no está en cotización.'; end if;
    insert into ot_cotizaciones (tercero_id, proveedor_id, subtotal, iva_pct, plazo_dias, observacion, origen)
    values (v_ter.id, f.proveedor_id, f.subtotal, f.iva_pct, f.plazo_dias, 'Proforma ' || coalesce(f.referencia, '') || ': ' || f.descripcion, 'proveedor') returning id into v_c;
    insert into proveedor_invitaciones (proveedor_id, tercero_id, cotizacion_tercero_id, mensaje)
    values (f.proveedor_id, v_ter.id, v_c, 'Proforma enviada por el proveedor') on conflict do nothing;
    update proveedor_proformas set estado = 'vinculada', tercero_id = v_ter.id where id = f.id;
    return jsonb_build_object('tercero_id', v_ter.id, 'ot_numero', (select numero from ordenes_trabajo where id = v_ter.orden_trabajo_id));
  end if;
  raise exception 'Tipo de vínculo no válido.';
end $$;

create or replace function rechazar_proforma(p_id uuid, p_comentario text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not tiene_permiso('compras') then raise exception 'Las proformas las revisa compras.'; end if;
  if coalesce(trim(p_comentario), '') = '' then raise exception 'Escriba el motivo (lo verá el proveedor).'; end if;
  update proveedor_proformas set estado = 'rechazada', comentario = trim(p_comentario) where id = p_id and estado = 'recibida' and not anulado;
  if not found then raise exception 'La proforma ya no está pendiente.'; end if;
end $$;

-- Factura subida por el proveedor: compras la acepta (se registra en la compra o en el tercero) o la rechaza.
create or replace function resolver_factura_proveedor(p_invitacion uuid, p_aceptar boolean, p_comentario text default null, p_oc text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare i proveedor_invitaciones; r jsonb := '{}'; v_ter ot_terceros;
begin
  if not tiene_permiso('compras') then raise exception 'Las facturas las revisa compras.'; end if;
  select * into i from proveedor_invitaciones where id = p_invitacion and not anulado for update;
  if i.id is null or i.factura_estado <> 'por_revisar' then raise exception 'No hay factura por revisar.'; end if;
  if not p_aceptar then
    if coalesce(trim(p_comentario), '') = '' then raise exception 'Escriba el motivo (lo verá el proveedor).'; end if;
    update proveedor_invitaciones set factura_estado = 'rechazada', factura_comentario = trim(p_comentario) where id = i.id;
    return r;
  end if;
  if i.solicitud_id is not null then
    r := registrar_factura_compra(i.solicitud_id, jsonb_build_object('numero', i.factura_numero, 'fecha', i.factura_fecha, 'valor', i.factura_valor, 'oc_numero', p_oc,
           'xml', i.factura_xml, 'ruc', i.factura_ruc, 'clave_acceso', i.factura_clave_acceso));
  else
    select * into v_ter from ot_terceros where id = i.tercero_id;
    update ot_terceros set factura_numero = i.factura_numero, factura_valor = i.factura_valor, factura_fecha = i.factura_fecha, factura_xml = i.factura_xml,
           oc_numero = coalesce(nullif(trim(p_oc), ''), oc_numero), estado = 'facturado' where id = v_ter.id;
  end if;
  update proveedor_invitaciones set factura_estado = 'aceptada', factura_comentario = nullif(trim(p_comentario), '') where id = i.id;
  return r;
end $$;

-- --------- Tablero: pendiente por facturar (maestro y compras)
-- Todo lo adjudicado a proveedores (compras aprobadas y terceros de OT aprobados) sin factura al cierre del período.
create or replace function pendiente_por_facturar(p_desde date, p_hasta date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb;
begin
  if not (es_maestro() or tiene_permiso('compras')) then raise exception 'El pendiente por facturar lo ven el maestro y compras.'; end if;
  with items as (
    select 'compra'::text as origen, s.id, s.numero as documento, s.tipo as clase, pr.id as proveedor_id, pr.nombre as proveedor, s.monto_aprobado as monto,
           (s.aprobado_en at time zone 'America/Guayaquil')::date as aprobado, s.estado,
           case when s.estado in ('recibido','facturado') then 'terminado' when s.estado = 'recibido_parcial' then 'en_proceso'
                else coalesce((select i.avance from proveedor_invitaciones i where i.solicitud_id = s.id and i.proveedor_id = pr.id and not i.anulado), 'pendiente') end as avance,
           coalesce((select max(rc.fecha) from compras_recepciones rc where rc.solicitud_id = s.id and not rc.anulado), s.fecha_entrega_estimada) as fecha_trabajo,
           s.factura_numero, s.factura_fecha, s.factura_valor, ve.codigo as unidad,
           (select i.factura_estado from proveedor_invitaciones i where i.solicitud_id = s.id and i.proveedor_id = pr.id and not i.anulado) as factura_portal
      from compras_solicitudes s join compras_cotizaciones c on c.id = s.cotizacion_id join proveedores pr on pr.id = c.proveedor_id
      left join vehiculos ve on ve.id = s.vehiculo_id
     where not s.anulado and s.aprobado_en is not null and (s.aprobado_en at time zone 'America/Guayaquil')::date <= p_hasta
    union all
    select 'tercero', t.id, o.numero, 'tercero', pr.id, pr.nombre, t.monto_aprobado, (t.aprobado_en at time zone 'America/Guayaquil')::date, t.estado,
           case when t.estado in ('retornado','facturado') then 'terminado' when t.estado = 'en_taller' then 'en_proceso'
                else coalesce((select i.avance from proveedor_invitaciones i where i.tercero_id = t.id and i.proveedor_id = pr.id and not i.anulado), 'pendiente') end,
           t.fecha_retorno, t.factura_numero, coalesce(t.factura_fecha, (t.actualizado_en at time zone 'America/Guayaquil')::date), t.factura_valor, ve.codigo,
           (select i.factura_estado from proveedor_invitaciones i where i.tercero_id = t.id and i.proveedor_id = pr.id and not i.anulado)
      from ot_terceros t join ordenes_trabajo o on o.id = t.orden_trabajo_id join proveedores pr on pr.id = t.proveedor_id
      left join vehiculos ve on ve.id = o.vehiculo_id
     where not t.anulado and t.estado <> 'cotizando' and t.aprobado_en is not null and (t.aprobado_en at time zone 'America/Guayaquil')::date <= p_hasta),
  pend as (select * from items where factura_numero is null or factura_fecha > p_hasta),
  fact as (select * from items where factura_numero is not null and factura_fecha between p_desde and p_hasta)
  select jsonb_build_object(
    'pendiente', (select coalesce(sum(monto), 0) from pend),
    'pendiente_terminado', (select coalesce(sum(monto), 0) from pend where avance = 'terminado'),
    'pendiente_en_proceso', (select coalesce(sum(monto), 0) from pend where avance <> 'terminado'),
    'facturado_periodo', (select coalesce(sum(factura_valor), 0) from fact),
    'facturas_por_revisar', (select count(*) from proveedor_invitaciones where factura_estado = 'por_revisar' and not anulado),
    'proformas_recibidas', (select count(*) from proveedor_proformas where estado = 'recibida' and not anulado),
    'por_proveedor', (select coalesce(jsonb_agg(x order by (x->>'monto')::numeric desc), '[]') from (
        select jsonb_build_object('proveedor', proveedor, 'items', count(*), 'monto', round(sum(monto), 2),
               'terminado', round(coalesce(sum(monto) filter (where avance = 'terminado'), 0), 2), 'en_proceso', round(coalesce(sum(monto) filter (where avance <> 'terminado'), 0), 2)) x
          from pend group by proveedor) t),
    'detalle', (select coalesce(jsonb_agg(to_jsonb(pend) - 'id' || jsonb_build_object('id', pend.id, 'dias', (now() at time zone 'America/Guayaquil')::date - pend.aprobado) order by pend.aprobado), '[]') from pend),
    'facturado', (select coalesce(jsonb_agg(to_jsonb(fact) order by fact.factura_fecha), '[]') from fact)
  ) into r;
  return r;
end $$;

-- Rescates en el costo por km: se suman al gasto de mecánica de la unidad.
create or replace view v_costo_rescates as
select r.vehiculo_id, (r.fecha_reporte at time zone 'America/Guayaquil')::date as fecha, sum(coalesce(x.usado, x.cantidad) * x.costo_unitario) as costo
  from rescates r join rescate_repuestos x on x.rescate_id = r.id and not x.anulado where not r.anulado group by 1, 2;

-- Costo por km con los repuestos usados en rescates.
create or replace function tablero_mecanica(p_desde date, p_hasta date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb; v_costos boolean := tiene_permiso('ver_costos');
begin
  if rol_actual() not in ('maestro','supervisor') then raise exception 'Los tableros son para el supervisor y el maestro.'; end if;
  with veh as (
    select v.id, v.codigo, v.placa, tv.nombre as tipo, cc.codigo as centro_costo, coalesce(cc.costo_por_km, false) as por_km
      from vehiculos v left join centros_costo cc on cc.id = v.centro_costo_id left join tipos_vehiculo tv on tv.id = v.tipo_vehiculo_id),
  km as (
    select ve.id, sum(nullif(rh.km ->> clave_movil(ve.codigo), '')::numeric) as km
      from veh ve join recorrido_hunter rh on rh.fecha between p_desde and p_hasta group by ve.id),
  ot as (select o.id, o.vehiculo_id from ordenes_trabajo o where not o.anulado and (o.fecha_apertura at time zone 'America/Guayaquil')::date between p_desde and p_hasta),
  g as (select ot.vehiculo_id, count(distinct ot.id) as ots,
               sum(c.repuestos_mecanica) rep, sum(c.terceros_mecanica) ter, sum(c.mano_obra_mecanica) mo, sum(c.total_mecanica) tot, sum(c.total_soldadura) sol
          from ot left join v_ot_costos c on c.orden_trabajo_id = ot.id group by 1),
  rs as (select vehiculo_id, sum(costo) as costo from v_costo_rescates where fecha between p_desde and p_hasta group by 1),
  h as (select ot.vehiculo_id, round(sum(tr.horas_estandar) filter (where tr.estado = 'terminado' and tr.taller = 'mecanica'), 2) horas
          from ot join ot_trabajos tr on tr.orden_trabajo_id = ot.id and not tr.anulado group by 1)
  select jsonb_build_object('ver_costos', v_costos,
    'unidades', coalesce(jsonb_agg(jsonb_build_object('vehiculo_id', ve.id, 'codigo', ve.codigo, 'placa', ve.placa, 'tipo', ve.tipo, 'centro_costo', ve.centro_costo,
        'por_km', ve.por_km, 'ots', coalesce(g.ots, 0), 'horas', coalesce(h.horas, 0), 'km', km.km,
        'repuestos', case when v_costos then g.rep end, 'terceros', case when v_costos then g.ter end, 'mano_obra', case when v_costos then g.mo end,
        'rescates', case when v_costos then round(coalesce(rs.costo, 0), 2) end,
        'total', case when v_costos then round(coalesce(g.tot, 0) + coalesce(rs.costo, 0), 2) end,
        'costo_km', case when v_costos and coalesce(km.km, 0) > 0 then round((coalesce(g.tot, 0) + coalesce(rs.costo, 0)) / km.km, 4) end)
      order by coalesce(g.tot, 0) + coalesce(rs.costo, 0) desc, ve.codigo) filter (where ve.por_km or g.ots > 0 or rs.costo > 0), '[]'))
    into r
    from veh ve left join g on g.vehiculo_id = ve.id left join h on h.vehiculo_id = ve.id left join km on km.id = ve.id left join rs on rs.vehiculo_id = ve.id;
  return r;
end $$;

-- ------------------------------------------------- Permisos de ejecución
grant execute on function registrar_envio_compra(uuid, date, text, uuid), registrar_factura_compra(uuid, jsonb), resolver_cambio_repuesto(uuid, boolean, text),
      guardar_rescate(jsonb), registrar_bitacora_rescate(uuid, text, text), despachar_rescate(jsonb), liquidar_rescate(uuid, jsonb), anular_repuesto_rescate(uuid, text),
      cerrar_rescate(uuid, jsonb), invitar_proveedores(uuid, uuid, uuid[], text, date), portal_inicio(), portal_cotizar(uuid, jsonb), portal_avance(uuid, text, text),
      portal_factura(uuid, jsonb), portal_proforma(jsonb), portal_anular_proforma(uuid, text), vincular_proforma(uuid, text, uuid, text), rechazar_proforma(uuid, text),
      resolver_factura_proveedor(uuid, boolean, text, text), pendiente_por_facturar(date, date) to authenticated;
revoke execute on function registrar_envio_compra(uuid, date, text, uuid), registrar_factura_compra(uuid, jsonb), resolver_cambio_repuesto(uuid, boolean, text),
       guardar_rescate(jsonb), registrar_bitacora_rescate(uuid, text, text), despachar_rescate(jsonb), liquidar_rescate(uuid, jsonb), anular_repuesto_rescate(uuid, text),
       cerrar_rescate(uuid, jsonb), invitar_proveedores(uuid, uuid, uuid[], text, date), portal_inicio(), portal_cotizar(uuid, jsonb), portal_avance(uuid, text, text),
       portal_factura(uuid, jsonb), portal_proforma(jsonb), portal_anular_proforma(uuid, text), vincular_proforma(uuid, text, uuid, text), rechazar_proforma(uuid, text),
       resolver_factura_proveedor(uuid, boolean, text, text), pendiente_por_facturar(date, date), _rescate(uuid), _invitacion_adjudicada(proveedor_invitaciones) from public, anon;
