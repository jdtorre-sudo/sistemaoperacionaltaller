-- =====================================================================
-- 030 · Corrección: editar una cotización de venta ya no intenta borrar sus líneas.
-- Las líneas anteriores se ANULAN (nada se borra) y todo usa solo las vigentes.
-- Se puede correr más de una vez.
-- =====================================================================
alter table ventas_cotizacion_lineas add column if not exists anulado boolean not null default false;
alter table ventas_cotizacion_lineas add column if not exists anulado_motivo text;
alter table ventas_cotizacion_lineas add column if not exists anulado_por uuid references usuarios(id);
alter table ventas_cotizacion_lineas add column if not exists anulado_en timestamptz;
do $$ begin perform aplicar_reglas_comunes(); end $$;

create or replace function guardar_cotizacion_venta(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c ventas_cotizaciones; x jsonb; i int := 0; v_l lineas_venta; v_costo numeric; v_lista numeric; v_min numeric; v_desc numeric; v_pu numeric; v_desc_txt text;
        v_horas numeric; v_cant numeric; v_art articulos; v_inv record; v_inv_id uuid; v_hay_desc boolean := false; v_iva numeric := parametro_num('venta_iva_pct', 15);
begin
  if not tiene_permiso('ventas') then raise exception 'Las cotizaciones las hace Ventas (o el maestro / gerente).'; end if;
  if nullif(p->>'id', '') is not null then
    select * into c from ventas_cotizaciones where id = (p->>'id')::uuid and not anulado for update;
    if c.id is null then raise exception 'Cotización no encontrada.'; end if;
    if c.estado not in ('borrador','por_aprobar') then raise exception 'La cotización ya fue enviada: para cambiarla, duplíquela.'; end if;
    update ventas_cotizaciones set cliente_id = (p->>'cliente_id')::uuid, vehiculo_id = nullif(p->>'vehiculo_id', '')::uuid, vehiculo_texto = nullif(trim(p->>'vehiculo_texto'), ''),
           contacto = nullif(trim(p->>'contacto'), ''), condiciones = nullif(trim(p->>'condiciones'), ''), observacion = nullif(trim(p->>'observacion'), ''),
           estado = 'borrador', aprobado_por = null, aprobado_en = null
     where id = c.id returning * into c;
    -- Nada se borra: las líneas anteriores se anulan y se vuelven a escribir
    update ventas_cotizacion_lineas set anulado = true, anulado_motivo = 'Reemplazada al editar la cotización' where cotizacion_id = c.id and not anulado;
  else
    if nullif(p->>'cliente_id', '') is null then raise exception 'Elija el cliente.'; end if;
    insert into ventas_cotizaciones (numero, cliente_id, vehiculo_id, vehiculo_texto, contacto, condiciones, observacion, validez_hasta, iva_pct, vendedor_id)
    values (siguiente_numero('CV'), (p->>'cliente_id')::uuid, nullif(p->>'vehiculo_id', '')::uuid, nullif(trim(p->>'vehiculo_texto'), ''), nullif(trim(p->>'contacto'), ''),
            nullif(trim(p->>'condiciones'), ''), nullif(trim(p->>'observacion'), ''),
            (now() at time zone 'America/Guayaquil')::date + parametro_num('venta_validez_dias', 15)::int, v_iva, usuario_actual())
    returning * into c;
  end if;
  if jsonb_array_length(coalesce(p->'lineas', '[]')) = 0 then raise exception 'Agregue al menos una línea.'; end if;
  for x in select * from jsonb_array_elements(p->'lineas') loop
    i := i + 1;
    v_cant := _num(x->>'cantidad'); v_desc := coalesce(_num(x->>'descuento_pct'), 0); v_horas := null; v_art := null; v_inv_id := null;
    if coalesce(v_cant, 0) <= 0 then raise exception 'Línea %: escriba la cantidad.', i; end if;
    if v_desc < 0 or v_desc >= 100 then raise exception 'Línea %: descuento no válido.', i; end if;
    if x->>'tipo' = 'articulo' then
      select * into v_art from articulos where id = (x->>'articulo_id')::uuid;
      if v_art.id is null then raise exception 'Línea %: artículo no encontrado.', i; end if;
      select * into v_l from lineas_venta where id = coalesce(v_art.linea_venta_id, (select id from lineas_venta where codigo = 'REP'));
      v_costo := case when v_art.tipo = 'CONTABLE' then coalesce((select costo from articulos_costos where articulo_id = v_art.id), 0) else 0 end;
      if v_costo <= 0 then raise exception 'Línea %: % no tiene costo en el kardex; pida a bodega que lo registre antes de cotizarlo.', i, v_art.nombre; end if;
      v_desc_txt := v_art.codigo || ' · ' || v_art.nombre;
    elsif x->>'tipo' = 'trabajo' then
      select i2.*, s.taller, s.nombre as sistema into v_inv from intervenciones i2 join sistemas s on s.id = i2.sistema_id where i2.id = (x->>'intervencion_id')::uuid;
      if v_inv.id is null then raise exception 'Línea %: trabajo no encontrado.', i; end if;
      select * into v_l from lineas_venta where codigo = case when v_inv.taller = 'soldadura' then 'MOS' else 'MOM' end;
      v_horas := v_inv.horas_estandar; v_inv_id := v_inv.id;
      v_costo := round(v_inv.horas_estandar * costo_hora_venta(v_inv.taller), 4);
      if v_costo <= 0 then raise exception 'Falta el costo de la hora de %: póngalo en Maestros → Parámetros (venta_costo_hora_%) o en las tarifas de los técnicos.', v_inv.taller, v_inv.taller; end if;
      v_desc_txt := v_inv.sistema || ' · ' || v_inv.nombre;
    elsif x->>'tipo' = 'libre' then
      select * into v_l from lineas_venta where id = coalesce(nullif(x->>'linea_venta_id', '')::uuid, (select id from lineas_venta where codigo = 'OTR'));
      if coalesce(trim(x->>'descripcion'), '') = '' then raise exception 'Línea %: escriba la descripción.', i; end if;
      v_costo := coalesce(_num(x->>'costo'), 0);
      v_desc_txt := trim(x->>'descripcion');
    else raise exception 'Línea %: tipo no válido.', i;
    end if;
    if x->>'tipo' = 'libre' and v_costo <= 0 then
      v_lista := _redondeo_venta(coalesce(_num(x->>'precio'), 0)); v_min := v_lista;
      if v_lista <= 0 then raise exception 'Línea %: escriba el precio o el costo.', i; end if;
      if v_desc > 0 then raise exception 'Línea %: a una línea libre sin costo no se le da descuento (no se sabe si sigue siendo rentable).', i; end if;
    else
      v_lista := greatest(_precio_con_margen(v_costo, v_l.margen_objetivo), coalesce(_redondeo_venta(nullif(_num(x->>'precio'), 0)), 0));
      v_min := _precio_con_margen(v_costo, v_l.margen_minimo);
    end if;
    v_pu := round(v_lista * (1 - v_desc / 100), 2);
    if v_pu < v_min then
      raise exception 'Línea % (%): con % %% de descuento el precio ($%) queda debajo del mínimo rentable ($%). Descuento máximo: % %%.',
        i, v_desc_txt, v_desc, v_pu, v_min, floor((1 - v_min / v_lista) * 1000) / 10;
    end if;
    if v_desc > 0 then v_hay_desc := true; end if;
    insert into ventas_cotizacion_lineas (cotizacion_id, orden, tipo, articulo_id, intervencion_id, linea_venta_id, descripcion, cantidad, horas,
                                          costo_unitario, precio_lista, precio_minimo, descuento_pct, precio_unitario, subtotal)
    values (c.id, i, x->>'tipo', v_art.id, v_inv_id, v_l.id, coalesce(nullif(trim(x->>'descripcion'), ''), v_desc_txt), v_cant, v_horas,
            v_costo, v_lista, v_min, v_desc, v_pu, round(v_pu * v_cant, 2));
  end loop;
  update ventas_cotizaciones q set
         subtotal_lista = s.lista, descuento = s.lista - s.sub, subtotal = s.sub, iva = round(s.sub * q.iva_pct / 100, 2), total = s.sub + round(s.sub * q.iva_pct / 100, 2),
         costo = s.costo, con_descuento = v_hay_desc
    from (select round(sum(precio_lista * cantidad), 2) lista, sum(subtotal) sub, round(sum(costo_unitario * cantidad), 2) costo
            from ventas_cotizacion_lineas where cotizacion_id = c.id and not anulado) s
   where q.id = c.id returning q.* into c;
  return jsonb_build_object('id', c.id, 'numero', c.numero, 'total', c.total, 'con_descuento', c.con_descuento);
end $$;

create or replace view v_ventas_lineas as
select l.id, l.cotizacion_id, l.orden, l.tipo, l.articulo_id, l.intervencion_id, l.linea_venta_id, lv.nombre as linea, l.descripcion, l.cantidad, l.horas,
       l.precio_lista, l.precio_minimo, l.descuento_pct, l.precio_unitario, l.subtotal,
       case when (select tiene_permiso('ver_costos')) then l.costo_unitario end as costo_unitario,
       round(case when l.precio_lista > 0 then (1 - l.precio_minimo / l.precio_lista) * 100 end, 1) as descuento_maximo_pct
  from ventas_cotizacion_lineas l left join lineas_venta lv on lv.id = l.linea_venta_id
 where not l.anulado and (select ve_ventas());
grant select on v_ventas_lineas to authenticated;

create or replace function tablero_ventas(p_desde date, p_hasta date) returns jsonb
language sql stable security definer set search_path = public as $$
  with q as (select * from ventas_cotizaciones where not anulado and fecha between p_desde and p_hasta)
  select case when ve_ventas() then jsonb_build_object(
    'cotizaciones', (select count(*) from q), 'cotizado', (select coalesce(sum(subtotal), 0) from q),
    'aceptadas', (select count(*) from q where estado in ('aceptada','facturada')), 'aceptado', (select coalesce(sum(subtotal), 0) from q where estado in ('aceptada','facturada')),
    'rechazadas', (select count(*) from q where estado = 'rechazada'),
    'por_aprobar', (select count(*) from ventas_cotizaciones where estado = 'por_aprobar' and not anulado),
    'por_facturar', (select coalesce(sum(subtotal), 0) from ventas_cotizaciones where estado = 'aceptada' and not anulado),
    'facturado', (select coalesce(sum(subtotal), 0) from ventas_cotizaciones where not anulado and estado = 'facturada' and factura_fecha between p_desde and p_hasta),
    'margen_pct', case when tiene_permiso('ver_costos') then (select round((sum(subtotal) - sum(costo)) / nullif(sum(subtotal), 0) * 100, 1) from q where estado in ('aceptada','facturada')) end,
    'descuento', (select coalesce(sum(descuento), 0) from q),
    'por_cliente', (select coalesce(jsonb_agg(x order by x.cotizado desc), '[]') from (select cl.nombre as cliente, count(*) n, sum(q.subtotal) cotizado,
                     sum(q.subtotal) filter (where q.estado in ('aceptada','facturada')) aceptado from q join clientes cl on cl.id = q.cliente_id group by cl.nombre) x),
    'por_linea', (select coalesce(jsonb_agg(x order by x.venta desc), '[]') from (select lv.nombre as linea, sum(l.subtotal) venta from q join ventas_cotizacion_lineas l on l.cotizacion_id = q.id and not l.anulado
                     join lineas_venta lv on lv.id = l.linea_venta_id where q.estado in ('aceptada','facturada') group by lv.nombre) x),
    'motivos_rechazo', (select coalesce(jsonb_agg(x), '[]') from (select numero, motivo_rechazo from q where estado = 'rechazada' order by fecha desc limit 20) x)) end
$$;
