-- =====================================================================
-- 038 · Ventas: el MAESTRO puede editar una cotización ya enviada, aceptada, rechazada o facturada
-- (no la finalizada). Exige motivo; la cotización conserva su estado y queda un historial de cada edición
-- (quién, cuándo, por qué, total antes y después). Las líneas anteriores se anulan, no se borran.
-- (Después de 037.) Se puede correr más de una vez.
-- =====================================================================

create table if not exists ventas_cotizacion_ediciones (
  id               uuid primary key default gen_random_uuid(),
  cotizacion_id    uuid not null references ventas_cotizaciones(id),
  estado           text not null,
  motivo           text not null,
  total_antes      numeric(12,2),
  total_despues    numeric(12,2),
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
create index if not exists ventas_ediciones_cot on ventas_cotizacion_ediciones (cotizacion_id);
comment on table ventas_cotizacion_ediciones is 'Historial de ediciones que hizo el maestro a cotizaciones de venta ya enviadas o aceptadas.';
do $$ begin perform aplicar_reglas_comunes(); end $$;
alter table ventas_cotizacion_ediciones enable row level security;
drop policy if exists leer on ventas_cotizacion_ediciones;
create policy leer on ventas_cotizacion_ediciones for select to authenticated using ((select ve_ventas()));
grant select on ventas_cotizacion_ediciones to authenticated;
revoke insert, update, delete on ventas_cotizacion_ediciones from authenticated;

create or replace function guardar_cotizacion_venta(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c ventas_cotizaciones; x jsonb; i int := 0; v_l lineas_venta; v_costo numeric; v_lista numeric; v_min numeric; v_desc numeric; v_pu numeric; v_desc_txt text;
        v_horas numeric; v_cant numeric; v_art articulos; v_inv record; v_inv_id uuid; v_hay_desc boolean := false; v_iva numeric := parametro_num('venta_iva_pct', 15);
        v_tar ventas_tarifas; v_mo numeric; v_mm numeric; v_edicion boolean := false; v_antes numeric;
begin
  if not tiene_permiso('ventas') then raise exception 'Las cotizaciones las hace Ventas (o el maestro / gerente).'; end if;
  if nullif(p->>'id', '') is not null then
    select * into c from ventas_cotizaciones where id = (p->>'id')::uuid and not anulado for update;
    if c.id is null then raise exception 'Cotización no encontrada.'; end if;
    if c.estado not in ('borrador','por_aprobar') then
      -- Ya enviada o aceptada: solo el maestro la edita, con motivo, y queda en el historial
      if c.estado = 'finalizada' then raise exception 'La venta ya está finalizada con su guía del Syscompsa: no se edita.'; end if;
      if not es_maestro() then raise exception 'La cotización ya fue enviada: solo el maestro puede editarla.'; end if;
      if coalesce(length(trim(p->>'motivo_edicion')), 0) < 3 then raise exception 'Escriba por qué se edita una cotización ya %.', c.estado; end if;
      v_edicion := true; v_antes := c.total;
    end if;
    update ventas_cotizaciones set cliente_id = (p->>'cliente_id')::uuid, vehiculo_id = nullif(p->>'vehiculo_id', '')::uuid, vehiculo_texto = nullif(trim(p->>'vehiculo_texto'), ''),
           contacto = nullif(trim(p->>'contacto'), ''), condiciones = nullif(trim(p->>'condiciones'), ''), observacion = nullif(trim(p->>'observacion'), ''),
           estado = case when v_edicion then estado else 'borrador' end,
           aprobado_por = case when v_edicion then aprobado_por end, aprobado_en = case when v_edicion then aprobado_en end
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
  -- La tarifa sale del tipo de cliente
  select * into v_tar from ventas_tarifas where id = _tarifa_cliente(c.cliente_id);
  update ventas_cotizaciones set tarifa_id = v_tar.id where id = c.id;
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
      v_desc_txt := v_inv.sistema || ' · ' || v_inv.nombre;
    elsif x->>'tipo' = 'libre' then
      select * into v_l from lineas_venta where id = coalesce(nullif(x->>'linea_venta_id', '')::uuid, (select id from lineas_venta where codigo = 'OTR'));
      if coalesce(trim(x->>'descripcion'), '') = '' then raise exception 'Línea %: escriba la descripción.', i; end if;
      v_costo := coalesce(_num(x->>'costo'), 0);
      v_desc_txt := trim(x->>'descripcion');
    else raise exception 'Línea %: tipo no válido.', i;
    end if;
    select * into v_mo, v_mm from _margenes_tarifa(v_tar.id, v_l.id);
    if x->>'tipo' = 'trabajo' then
      -- Mano de obra: horas × precio de la hora de la tarifa (ya incluye la ganancia). El mínimo para descuento sale del costo interno y el margen mínimo.
      v_lista := greatest(_redondeo_venta(v_horas * case when v_inv.taller = 'soldadura' then v_tar.precio_hora_soldadura else v_tar.precio_hora_mecanica end),
                          coalesce(_redondeo_venta(nullif(_num(x->>'precio'), 0)), 0));
      if v_lista <= 0 then raise exception 'Falta el precio de la hora de % en la tarifa %.', v_inv.taller, v_tar.nombre; end if;
      v_min := case when v_costo > 0 then least(v_lista, _precio_con_margen(v_costo, v_mm)) else v_lista end;
    elsif x->>'tipo' = 'libre' and v_costo <= 0 then
      v_lista := _redondeo_venta(coalesce(_num(x->>'precio'), 0)); v_min := v_lista;
      if v_lista <= 0 then raise exception 'Línea %: escriba el precio o el costo.', i; end if;
      if v_desc > 0 then raise exception 'Línea %: a una línea libre sin costo no se le da descuento (no se sabe si sigue siendo rentable).', i; end if;
    else
      v_lista := greatest(_precio_con_margen(v_costo, v_mo), coalesce(_redondeo_venta(nullif(_num(x->>'precio'), 0)), 0));
      v_min := least(v_lista, _precio_con_margen(v_costo, v_mm));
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
  if v_edicion then
    insert into ventas_cotizacion_ediciones (cotizacion_id, estado, motivo, total_antes, total_despues)
    values (c.id, c.estado, trim(p->>'motivo_edicion'), v_antes, c.total);
  end if;
  return jsonb_build_object('id', c.id, 'numero', c.numero, 'total', c.total, 'con_descuento', c.con_descuento, 'editada', v_edicion);
end $$;

create or replace view v_ventas_ediciones as
select e.id, e.cotizacion_id, e.estado, e.motivo, e.total_antes, e.total_despues, e.creado_en, u.nombre_completo as editado_por
  from ventas_cotizacion_ediciones e left join usuarios u on u.id = e.creado_por
 where not e.anulado and (select ve_ventas());
grant select on v_ventas_ediciones to authenticated;
notify pgrst, 'reload schema';
