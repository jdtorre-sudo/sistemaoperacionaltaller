-- =====================================================================
-- 035 · Cartera: "Pendiente de gestión" y "Por pagar".
-- Una factura solo pasa a POR PAGAR cuando tiene OC (de Alpwin) y, si la subió el proveedor, cuando compras ya la aceptó.
-- Las demás (sin OC o en revisión de compras) quedan en PENDIENTE DE GESTIÓN: se ven, pero no se programan ni se pagan.
-- Las facturas que suben los proveedores en su portal entran a la cartera apenas las suben (en gestión).
-- (Después de 034.) Se puede correr más de una vez. Nada se borra.
-- =====================================================================

alter table cartera_documentos add column if not exists oc_numero text;
alter table cartera_documentos add column if not exists invitacion_id uuid references proveedor_invitaciones(id);
comment on column cartera_documentos.oc_numero is 'OC de Alpwin. Sin OC la factura queda en pendiente de gestión.';
comment on column cartera_documentos.invitacion_id is 'Factura subida por el proveedor en su portal (adjuntos en facturas_adjuntos).';
alter table cartera_documentos drop constraint if exists cartera_documentos_estado_check;
alter table cartera_documentos add constraint cartera_documentos_estado_check check (estado in ('por_gestionar','pendiente','programada','pagada'));
comment on column cartera_documentos.estado is 'por_gestionar (sin OC o en revisión de compras) → pendiente (por pagar) → programada (en un plan de pagos) → pagada.';

-- ¿Qué falta para poder pagarla? null = nada (puede ir a por pagar).
create or replace function _falta_cartera(d cartera_documentos) returns text
language sql stable security definer set search_path = public as $$
  select case
    when d.invitacion_id is not null and exists (select 1 from proveedor_invitaciones i where i.id = d.invitacion_id and i.factura_estado = 'por_revisar') then 'revision'
    when d.origen = 'compra' and not exists (select 1 from compras_solicitudes s where s.id = d.origen_id and s.factura_numero is not null) then 'revision'
    when d.origen = 'tercero' and not exists (select 1 from ot_terceros t where t.id = d.origen_id and t.factura_numero is not null) then 'revision'
    when coalesce(trim(d.oc_numero), '') = '' then 'oc'
  end
$$;

-- Trae a la cartera las facturas de compras, terceros y las que suben los proveedores, y ordena por pagar / en gestión.
create or replace function sincronizar_cartera() returns integer
language plpgsql security definer set search_path = public as $$
declare n int; r record; d cartera_documentos;
begin
  if not tiene_permiso('cartera') then raise exception 'La cartera es para el maestro y el gerente.'; end if;
  select count(*) into n from cartera_documentos;
  -- 1. Facturas registradas en compras y en terceros de OT
  for r in select s.id, s.numero, s.tipo, s.factura_numero, s.factura_fecha, s.factura_valor, s.factura_xml, co.proveedor_id
             from compras_solicitudes s join compras_cotizaciones co on co.id = s.cotizacion_id
            where s.factura_numero is not null and s.factura_valor is not null and not s.anulado
              and not exists (select 1 from cartera_documentos c where c.origen = 'compra' and c.origen_id = s.id and not c.anulado) loop
    perform _nuevo_documento_cartera(r.proveedor_id, 'compra', r.id, r.numero, r.factura_numero, coalesce(r.factura_fecha, current_date), r.factura_valor, r.factura_xml,
                                     case when r.tipo in ('servicio','reparacion') then 'servicios' end);
  end loop;
  for r in select t.id, o.numero || ' · línea ' || t.numero_linea as ref, t.factura_numero, t.factura_fecha, t.factura_valor, t.factura_xml, t.proveedor_id
             from ot_terceros t join ordenes_trabajo o on o.id = t.orden_trabajo_id
            where t.factura_numero is not null and t.factura_valor is not null and t.proveedor_id is not null and not t.anulado
              and not exists (select 1 from cartera_documentos c where c.origen = 'tercero' and c.origen_id = t.id and not c.anulado) loop
    perform _nuevo_documento_cartera(r.proveedor_id, 'tercero', r.id, r.ref, r.factura_numero, coalesce(r.factura_fecha, current_date), r.factura_valor, r.factura_xml, 'servicios');
  end loop;
  -- 2. Facturas que el proveedor subió en su portal y compras todavía revisa
  for r in select i.id, i.proveedor_id, i.solicitud_id, i.tercero_id, i.factura_numero, i.factura_fecha, i.factura_valor, i.factura_xml,
                  coalesce((select s.numero from compras_solicitudes s where s.id = i.solicitud_id), (select o.numero || ' · línea ' || t.numero_linea from ot_terceros t join ordenes_trabajo o on o.id = t.orden_trabajo_id where t.id = i.tercero_id)) as ref,
                  (select s.tipo from compras_solicitudes s where s.id = i.solicitud_id) as tipo
             from proveedor_invitaciones i
            where i.factura_estado = 'por_revisar' and not i.anulado and i.factura_numero is not null and i.factura_valor is not null
              and not exists (select 1 from cartera_documentos c where c.origen = case when i.solicitud_id is not null then 'compra' else 'tercero' end
                                and c.origen_id = coalesce(i.solicitud_id, i.tercero_id) and not c.anulado) loop
    perform _nuevo_documento_cartera(r.proveedor_id, case when r.solicitud_id is not null then 'compra' else 'tercero' end, coalesce(r.solicitud_id, r.tercero_id), r.ref,
                                     r.factura_numero, coalesce(r.factura_fecha, current_date), r.factura_valor, r.factura_xml,
                                     case when r.tercero_id is not null or r.tipo in ('servicio','reparacion') then 'servicios' end);
    update cartera_documentos set invitacion_id = r.id where origen = case when r.solicitud_id is not null then 'compra' else 'tercero' end
       and origen_id = coalesce(r.solicitud_id, r.tercero_id) and not anulado;
  end loop;
  -- 3. Factura rechazada por compras: sale de la cartera (anulada, no borrada)
  update cartera_documentos c set anulado = true, anulado_motivo = 'Factura rechazada por compras: ' || coalesce(i.factura_comentario, '')
    from proveedor_invitaciones i
   where i.id = c.invitacion_id and i.factura_estado = 'rechazada' and not c.anulado and c.estado = 'por_gestionar';
  -- 4. Liga la invitación y trae la OC de su origen
  update cartera_documentos c set invitacion_id = i.id
    from proveedor_invitaciones i
   where c.invitacion_id is null and not c.anulado and i.factura_estado in ('por_revisar','aceptada') and not i.anulado
     and ((c.origen = 'compra' and i.solicitud_id = c.origen_id) or (c.origen = 'tercero' and i.tercero_id = c.origen_id));
  update cartera_documentos c set oc_numero = s.oc_numero from compras_solicitudes s
   where c.origen = 'compra' and s.id = c.origen_id and coalesce(trim(c.oc_numero), '') = '' and coalesce(trim(s.oc_numero), '') <> '' and not c.anulado;
  update cartera_documentos c set oc_numero = t.oc_numero from ot_terceros t
   where c.origen = 'tercero' and t.id = c.origen_id and coalesce(trim(c.oc_numero), '') = '' and coalesce(trim(t.oc_numero), '') <> '' and not c.anulado;
  -- 5. Por pagar o en gestión (lo programado o pagado no se toca)
  for d in select * from cartera_documentos where not anulado and estado in ('por_gestionar','pendiente') loop
    if _falta_cartera(d) is null and d.estado = 'por_gestionar' then
      -- al aceptarla, toma los datos definitivos registrados en compras o en la OT
      update cartera_documentos c set estado = 'pendiente',
             numero_factura = coalesce(x.numero, c.numero_factura), fecha_emision = coalesce(x.fecha, c.fecha_emision),
             vencimiento = coalesce(x.fecha, c.fecha_emision) + c.dias_credito
        from (select coalesce(s.factura_numero, t.factura_numero) numero, coalesce(s.factura_fecha, t.factura_fecha) fecha
                from (select 1) u left join compras_solicitudes s on d.origen = 'compra' and s.id = d.origen_id left join ot_terceros t on d.origen = 'tercero' and t.id = d.origen_id) x
       where c.id = d.id;
    elsif _falta_cartera(d) is not null and d.estado = 'pendiente' then
      update cartera_documentos set estado = 'por_gestionar' where id = d.id;
    end if;
  end loop;
  return (select count(*) from cartera_documentos) - n;
end $$;

-- Factura manual: con OC va directo a por pagar; sin OC, a pendiente de gestión.
create or replace function registrar_documento_cartera(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if not tiene_permiso('cartera') then raise exception 'Solo maestro y gerente.'; end if;
  if nullif(p->>'proveedor_id', '') is null or coalesce(trim(p->>'numero'), '') = '' or coalesce(_num(p->>'total'), 0) <= 0 then raise exception 'Elija el proveedor y escriba el número y el total de la factura.'; end if;
  if exists (select 1 from cartera_documentos where proveedor_id = (p->>'proveedor_id')::uuid and numero_factura = trim(p->>'numero') and not anulado) then raise exception 'Esa factura ya está en la cartera.'; end if;
  perform _nuevo_documento_cartera((p->>'proveedor_id')::uuid, 'manual', gen_random_uuid(), nullif(trim(p->>'referencia'), ''), trim(p->>'numero'),
          coalesce(nullif(p->>'fecha', '')::date, current_date), _num(p->>'total'), p->>'xml', nullif(p->>'concepto', ''));
  select id into v_id from cartera_documentos where proveedor_id = (p->>'proveedor_id')::uuid and numero_factura = trim(p->>'numero') and not anulado;
  update cartera_documentos set observacion = nullif(trim(p->>'observacion'), ''), oc_numero = nullif(trim(p->>'oc_numero'), ''),
         estado = case when coalesce(trim(p->>'oc_numero'), '') = '' then 'por_gestionar' else 'pendiente' end where id = v_id;
  return v_id;
end $$;

-- Poner la OC desde la cartera (también queda en la compra o en el tercero de la OT). Si ya no falta nada, pasa a por pagar.
create or replace function poner_oc_cartera(p_id uuid, p_oc text) returns text
language plpgsql security definer set search_path = public as $$
declare d cartera_documentos;
begin
  if not (tiene_permiso('cartera') or tiene_permiso('compras')) then raise exception 'La OC la ponen compras, el maestro o el gerente.'; end if;
  if coalesce(trim(p_oc), '') = '' then raise exception 'Escriba el número de OC de Alpwin.'; end if;
  select * into d from cartera_documentos where id = p_id and not anulado for update;
  if d.id is null then raise exception 'Factura no encontrada.'; end if;
  if d.estado in ('programada','pagada') then raise exception 'La factura ya está programada o pagada.'; end if;
  update cartera_documentos set oc_numero = trim(p_oc) where id = d.id returning * into d;
  if d.origen = 'compra' then update compras_solicitudes set oc_numero = trim(p_oc) where id = d.origen_id and coalesce(trim(oc_numero), '') = ''; end if;
  if d.origen = 'tercero' then update ot_terceros set oc_numero = trim(p_oc) where id = d.origen_id and coalesce(trim(oc_numero), '') = ''; end if;
  if _falta_cartera(d) is null then update cartera_documentos set estado = 'pendiente' where id = d.id; return 'pendiente'; end if;
  return 'por_gestionar';
end $$;

-- Programar y pagar: solo lo que está por pagar.
create or replace function programar_pagos(p_ids uuid[], p_fecha date) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_desde date := p_fecha - (extract(isodow from p_fecha)::int - 1); pl cartera_planes; n int;
begin
  if not tiene_permiso('cartera') then raise exception 'Solo maestro y gerente.'; end if;
  if p_fecha is null then raise exception 'Elija la fecha de pago.'; end if;
  if exists (select 1 from cartera_documentos where id = any(p_ids) and estado = 'por_gestionar' and not anulado) then
    raise exception 'Hay facturas en pendiente de gestión (sin OC o en revisión de compras): no se pueden programar.';
  end if;
  select * into pl from cartera_planes where semana_desde = v_desde and not anulado;
  if pl.id is null then
    insert into cartera_planes (numero, semana_desde, semana_hasta) values (siguiente_numero('PP'), v_desde, v_desde + 6) returning * into pl;
  elsif pl.estado = 'aprobado' then
    update cartera_planes set estado = 'borrador', aprobado_por = null, aprobado_en = null where id = pl.id;
  end if;
  update cartera_documentos set estado = 'programada', fecha_programada = p_fecha, plan_id = pl.id where id = any(p_ids) and not anulado and estado = 'pendiente';
  get diagnostics n = row_count;
  update cartera_planes set total = (select coalesce(sum(valor_pagar), 0) from cartera_documentos where plan_id = pl.id and not anulado) where id = pl.id;
  return jsonb_build_object('plan', pl.numero, 'documentos', n);
end $$;
create or replace function registrar_pago_cartera(p_ids uuid[], p_fecha date, p_referencia text) returns integer
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if not tiene_permiso('cartera') then raise exception 'Solo maestro y gerente.'; end if;
  if coalesce(trim(p_referencia), '') = '' then raise exception 'Escriba la referencia del pago (transferencia, cheque…).'; end if;
  if exists (select 1 from cartera_documentos where id = any(p_ids) and estado = 'por_gestionar' and not anulado) then
    raise exception 'Hay facturas en pendiente de gestión (sin OC o en revisión de compras): no se pueden pagar.';
  end if;
  update cartera_documentos set estado = 'pagada', pago_fecha = coalesce(p_fecha, current_date), pago_referencia = trim(p_referencia)
   where id = any(p_ids) and not anulado and estado in ('pendiente','programada');
  get diagnostics n = row_count;
  return n;
end $$;

create or replace view v_cartera as
select d.id, d.proveedor_id, p.nombre as proveedor, p.ruc, p.tipo_contribuyente, d.origen, d.referencia, d.numero_factura, d.clave_acceso, d.fecha_emision,
       d.subtotal, d.iva, d.total, d.concepto, d.ret_renta_pct, d.ret_iva_pct, d.ret_renta, d.ret_iva, d.valor_pagar, d.dias_credito, d.vencimiento, d.criticidad,
       d.estado, d.fecha_programada, d.plan_id, pl.numero as plan_numero, pl.estado as plan_estado, d.pago_fecha, d.pago_referencia, d.observacion,
       d.vencimiento - (now() at time zone 'America/Guayaquil')::date as dias_para_vencer,
       case when d.estado = 'pagada' then 'pagada' when d.vencimiento < (now() at time zone 'America/Guayaquil')::date then 'vencida'
            when d.vencimiento <= (now() at time zone 'America/Guayaquil')::date + 7 then 'por_vencer' else 'al_dia' end as situacion,
       d.anulado, d.creado_en, d.oc_numero, d.invitacion_id, case when d.estado = 'por_gestionar' then _falta_cartera(d) end as falta
  from cartera_documentos d join proveedores p on p.id = d.proveedor_id left join cartera_planes pl on pl.id = d.plan_id
 where (select tiene_permiso('cartera'));
grant select on v_cartera to authenticated;

-- Tablero: lo por pagar ya no incluye lo que está en gestión; se muestra aparte.
create or replace function tablero_cartera() returns jsonb
language sql stable security definer set search_path = public as $$
  with d as (select * from cartera_documentos where not anulado and estado <> 'por_gestionar'), hoy as (select (now() at time zone 'America/Guayaquil')::date h),
       g as (select * from cartera_documentos where not anulado and estado = 'por_gestionar')
  select case when tiene_permiso('cartera') then jsonb_build_object(
    'por_pagar', (select coalesce(sum(valor_pagar), 0) from d where estado <> 'pagada'),
    'documentos', (select count(*) from d where estado <> 'pagada'),
    'por_gestionar', (select coalesce(sum(valor_pagar), 0) from g),
    'documentos_gestion', (select count(*) from g),
    'vencido', (select coalesce(sum(valor_pagar), 0) from d, hoy where estado <> 'pagada' and vencimiento < h),
    'por_vencer_7', (select coalesce(sum(valor_pagar), 0) from d, hoy where estado <> 'pagada' and vencimiento between h and h + 7),
    'programado', (select coalesce(sum(valor_pagar), 0) from d where estado = 'programada'),
    'pagado_mes', (select coalesce(sum(valor_pagar), 0) from d, hoy where estado = 'pagada' and date_trunc('month', pago_fecha) = date_trunc('month', h)),
    'retenciones_pendientes', (select coalesce(sum(ret_renta + ret_iva), 0) from d where estado <> 'pagada'),
    'dias_promedio_pago', (select round(avg(pago_fecha - fecha_emision), 1) from d where estado = 'pagada' and pago_fecha >= current_date - 180),
    'por_facturar', (select coalesce((pendiente_por_facturar(date_trunc('month', current_date)::date, current_date)->>'pendiente')::numeric, 0)),
    'antiguedad', (select jsonb_build_object(
        'al_dia', coalesce(sum(valor_pagar) filter (where vencimiento >= h), 0),
        '1_30', coalesce(sum(valor_pagar) filter (where h - vencimiento between 1 and 30), 0),
        '31_60', coalesce(sum(valor_pagar) filter (where h - vencimiento between 31 and 60), 0),
        '61_90', coalesce(sum(valor_pagar) filter (where h - vencimiento between 61 and 90), 0),
        'mas_90', coalesce(sum(valor_pagar) filter (where h - vencimiento > 90), 0)) from d, hoy where estado <> 'pagada'),
    'por_criticidad', (select coalesce(jsonb_object_agg(criticidad, v), '{}') from (select criticidad, sum(valor_pagar) v from d where estado <> 'pagada' group by 1) x),
    'por_proveedor', (select coalesce(jsonb_agg(x order by x.saldo desc), '[]') from (select p.nombre as proveedor, count(*) n, sum(d.valor_pagar) saldo,
        sum(d.valor_pagar) filter (where d.vencimiento < (select h from hoy)) vencido from d join proveedores p on p.id = d.proveedor_id where d.estado <> 'pagada' group by p.nombre) x)) end
$$;

-- Lo que ya está en la cartera: lo pendiente sin OC pasa a pendiente de gestión.
do $$
begin
  update cartera_documentos c set oc_numero = s.oc_numero from compras_solicitudes s
   where c.origen = 'compra' and s.id = c.origen_id and c.oc_numero is null and coalesce(trim(s.oc_numero), '') <> '';
  update cartera_documentos c set oc_numero = t.oc_numero from ot_terceros t
   where c.origen = 'tercero' and t.id = c.origen_id and c.oc_numero is null and coalesce(trim(t.oc_numero), '') <> '';
  update cartera_documentos set estado = 'por_gestionar' where estado = 'pendiente' and not anulado and coalesce(trim(oc_numero), '') = '';
end $$;

do $$
declare f text;
begin
  foreach f in array array['sincronizar_cartera()','registrar_documento_cartera(jsonb)','poner_oc_cartera(uuid,text)','programar_pagos(uuid[],date)','registrar_pago_cartera(uuid[],date,text)','tablero_cartera()'] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
notify pgrst, 'reload schema';
