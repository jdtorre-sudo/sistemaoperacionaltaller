-- =====================================================================
-- 032 · Ventas: tarifas por tipo de cliente, mano de obra a precio fijo por hora y reporte de ventas.
--   · Mano de obra = horas estándar × precio de la hora de la tarifa (ese precio YA trae la ganancia).
--     Para el descuento, el mínimo es el costo interno de la hora con el margen mínimo de la línea.
--   · Tarifas (tipos de cliente): precio por hora de mecánica y de soldadura, y márgenes propios por
--     línea (si no se ponen, se usan los generales de Líneas y márgenes). Cada cliente tiene su tarifa.
--   · reporte_ventas(): ventas, costo de venta, utilidad, margen y más, por mes, línea, tarifa,
--     cliente, vendedor y artículo/trabajo.
-- Se puede correr más de una vez.
-- =====================================================================
create table if not exists ventas_tarifas (
  id                     uuid primary key default gen_random_uuid(),
  nombre                 text not null,
  precio_hora_mecanica   numeric(10,2) not null default 15 check (precio_hora_mecanica >= 0),
  precio_hora_soldadura  numeric(10,2) not null default 15 check (precio_hora_soldadura >= 0),
  por_defecto            boolean not null default false,
  observacion            text,
  orden                  int not null default 0,
  activo                 boolean not null default true,
  creado_en              timestamptz not null default now(),
  creado_por             uuid references usuarios(id),
  actualizado_en         timestamptz,
  actualizado_por        uuid references usuarios(id)
);
create unique index if not exists ventas_tarifas_nombre on ventas_tarifas (upper(nombre));
create unique index if not exists ventas_tarifas_defecto on ventas_tarifas (por_defecto) where por_defecto;
comment on table ventas_tarifas is 'Tarifas de venta por tipo de cliente: precio de la hora de mano de obra (ya con ganancia) y márgenes propios por línea.';

create table if not exists ventas_tarifa_margenes (
  id               uuid primary key default gen_random_uuid(),
  tarifa_id        uuid not null references ventas_tarifas(id),
  linea_venta_id   uuid not null references lineas_venta(id),
  margen_objetivo  numeric(5,2) check (margen_objetivo is null or (margen_objetivo >= 0 and margen_objetivo < 95)),
  margen_minimo    numeric(5,2) check (margen_minimo is null or (margen_minimo >= 0 and margen_minimo < 95)),
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  unique (tarifa_id, linea_venta_id),
  check (margen_minimo is null or margen_objetivo is null or margen_minimo <= margen_objetivo)
);
comment on table ventas_tarifa_margenes is 'Margen propio de una línea en una tarifa. Vacío = el margen general de la línea.';

insert into ventas_tarifas (nombre, precio_hora_mecanica, precio_hora_soldadura, por_defecto, orden)
select * from (values ('EMPRESAS', 15, 15, true, 1), ('PARTICULARES', 15, 15, false, 2)) x(n, m, s, d, o)
 where not exists (select 1 from ventas_tarifas);

alter table clientes add column if not exists tarifa_id uuid references ventas_tarifas(id);
comment on column clientes.tarifa_id is 'Tarifa de venta (tipo de cliente). Vacío = la tarifa por defecto.';
update clientes set tarifa_id = (select id from ventas_tarifas where nombre = 'PARTICULARES') where tarifa_id is null and tipo = 'particular';
alter table ventas_cotizaciones add column if not exists tarifa_id uuid references ventas_tarifas(id);

create or replace function tg_ventas_tarifa() returns trigger
language plpgsql as $$
begin
  new.nombre := upper(trim(new.nombre));
  if new.nombre = '' then raise exception 'Falta el nombre de la tarifa.'; end if;
  return new;
end $$;
drop trigger if exists t3_ventas_tarifa on ventas_tarifas;
create trigger t3_ventas_tarifa before insert or update on ventas_tarifas for each row execute function tg_ventas_tarifa();

do $$ begin perform aplicar_reglas_comunes(); end $$;

do $$
declare t text;
begin
  foreach t in array array['ventas_tarifas','ventas_tarifa_margenes'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists leer on %I', t);
    execute format('create policy leer on %I for select to authenticated using ((select rol_actual()) is not null)', t);
    execute format('drop policy if exists escribir on %I', t);
    execute format('create policy escribir on %I for all to authenticated using ((select es_maestro())) with check ((select es_maestro()))', t);
    execute format('grant select, insert, update on %I to authenticated', t);
  end loop;
end $$;

create or replace function _tarifa_cliente(p_cliente uuid) returns uuid
language sql stable security definer set search_path = public as $$
  select coalesce((select t.id from clientes c join ventas_tarifas t on t.id = c.tarifa_id and t.activo where c.id = p_cliente),
                  (select id from ventas_tarifas where por_defecto and activo limit 1),
                  (select id from ventas_tarifas where activo order by orden limit 1))
$$;

-- Márgenes de una línea en una tarifa (el propio de la tarifa o el general).
create or replace function _margenes_tarifa(p_tarifa uuid, p_linea uuid, out objetivo numeric, out minimo numeric)
language sql stable security definer set search_path = public as $$
  select coalesce(m.margen_objetivo, l.margen_objetivo), coalesce(m.margen_minimo, l.margen_minimo)
    from lineas_venta l left join ventas_tarifa_margenes m on m.linea_venta_id = l.id and m.tarifa_id = p_tarifa
   where l.id = p_linea
$$;

-- Trabajos del catálogo con el precio de la tarifa por defecto (en la cotización se recalcula con la del cliente).
create or replace view v_trabajos_venta as
select i.id, s.taller, s.nombre as sistema, i.nombre, i.horas_estandar, l.id as linea_id, l.nombre as linea,
       _redondeo_venta(i.horas_estandar * case when s.taller = 'soldadura' then t.precio_hora_soldadura else t.precio_hora_mecanica end) as precio_lista,
       least(_redondeo_venta(i.horas_estandar * case when s.taller = 'soldadura' then t.precio_hora_soldadura else t.precio_hora_mecanica end),
             case when costo_hora_venta(s.taller) > 0 then _precio_con_margen(i.horas_estandar * costo_hora_venta(s.taller), l.margen_minimo)
                  else _redondeo_venta(i.horas_estandar * case when s.taller = 'soldadura' then t.precio_hora_soldadura else t.precio_hora_mecanica end) end) as precio_minimo,
       case when (select tiene_permiso('ver_costos')) then round(i.horas_estandar * costo_hora_venta(s.taller), 2) end as costo
  from intervenciones i join sistemas s on s.id = i.sistema_id
  join lineas_venta l on l.codigo = case when s.taller = 'soldadura' then 'MOS' else 'MOM' end
  cross join lateral (select * from ventas_tarifas where id = _tarifa_cliente(null)) t
 where i.activo and s.activo and (select tiene_permiso('ventas') or es_jefe());
grant select on v_trabajos_venta to authenticated;

-- Precios de una lista de artículos/trabajos para un cliente (su tarifa). p_items: [{tipo, id}]
create or replace function precios_venta(p_cliente uuid, p_items jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_tar ventas_tarifas; x jsonb; r jsonb := '[]'::jsonb; v_l lineas_venta; v_costo numeric; v_mo numeric; v_mm numeric; v_lista numeric; v_min numeric; v_inv record; v_art articulos;
begin
  if not (tiene_permiso('ventas') or es_jefe()) then raise exception 'Solo Ventas.'; end if;
  select * into v_tar from ventas_tarifas where id = _tarifa_cliente(p_cliente);
  for x in select * from jsonb_array_elements(coalesce(p_items, '[]'::jsonb)) loop
    v_lista := null; v_min := null;
    if x->>'tipo' = 'articulo' then
      select * into v_art from articulos where id = nullif(x->>'id', '')::uuid;
      continue when v_art.id is null;
      select * into v_l from lineas_venta where id = coalesce(v_art.linea_venta_id, (select id from lineas_venta where codigo = 'REP'));
      v_costo := case when v_art.tipo = 'CONTABLE' then coalesce((select costo from articulos_costos where articulo_id = v_art.id), 0) else 0 end;
      select * into v_mo, v_mm from _margenes_tarifa(v_tar.id, v_l.id);
      v_lista := _precio_con_margen(v_costo, v_mo); v_min := least(v_lista, _precio_con_margen(v_costo, v_mm));
    elsif x->>'tipo' = 'trabajo' then
      select i2.horas_estandar, s.taller into v_inv from intervenciones i2 join sistemas s on s.id = i2.sistema_id where i2.id = nullif(x->>'id', '')::uuid;
      continue when v_inv.horas_estandar is null;
      select * into v_l from lineas_venta where codigo = case when v_inv.taller = 'soldadura' then 'MOS' else 'MOM' end;
      select * into v_mo, v_mm from _margenes_tarifa(v_tar.id, v_l.id);
      v_costo := v_inv.horas_estandar * costo_hora_venta(v_inv.taller);
      v_lista := _redondeo_venta(v_inv.horas_estandar * case when v_inv.taller = 'soldadura' then v_tar.precio_hora_soldadura else v_tar.precio_hora_mecanica end);
      v_min := case when v_costo > 0 then least(v_lista, _precio_con_margen(v_costo, v_mm)) else v_lista end;
    end if;
    if v_lista is not null then r := r || jsonb_build_object('tipo', x->>'tipo', 'id', x->>'id', 'precio_lista', v_lista, 'precio_minimo', v_min); end if;
  end loop;
  return jsonb_build_object('tarifa', v_tar.nombre, 'tarifa_id', v_tar.id, 'precio_hora_mecanica', v_tar.precio_hora_mecanica, 'precio_hora_soldadura', v_tar.precio_hora_soldadura, 'items', r);
end $$;

create or replace function guardar_cotizacion_venta(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c ventas_cotizaciones; x jsonb; i int := 0; v_l lineas_venta; v_costo numeric; v_lista numeric; v_min numeric; v_desc numeric; v_pu numeric; v_desc_txt text;
        v_horas numeric; v_cant numeric; v_art articulos; v_inv record; v_inv_id uuid; v_hay_desc boolean := false; v_iva numeric := parametro_num('venta_iva_pct', 15);
        v_tar ventas_tarifas; v_mo numeric; v_mm numeric;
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
  return jsonb_build_object('id', c.id, 'numero', c.numero, 'total', c.total, 'con_descuento', c.con_descuento);
end $$;

-- ------------------------------------------------- Reporte de ventas
-- Venta = cotización aceptada, facturada o finalizada; se cuenta en la fecha en que el cliente aceptó.
create or replace function reporte_ventas(p_desde date, p_hasta date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb; v_c boolean := tiene_permiso('ver_costos');
begin
  if not ve_ventas() then raise exception 'Sin acceso a ventas.'; end if;
  with cot as (select * from ventas_cotizaciones where not anulado and fecha between p_desde and p_hasta),
  v as (
    select q.*, coalesce((q.respuesta_en at time zone 'America/Guayaquil')::date, q.fecha) as fecha_venta
      from ventas_cotizaciones q
     where not q.anulado and q.estado in ('aceptada','facturada','finalizada')
       and coalesce((q.respuesta_en at time zone 'America/Guayaquil')::date, q.fecha) between p_desde and p_hasta
  ), l as (
    select v.id as cot_id, v.numero, v.fecha_venta, v.cliente_id, v.tarifa_id, v.vendedor_id, li.*, li.costo_unitario * li.cantidad as costo_linea,
           li.precio_lista * li.cantidad as lista_linea
      from v join ventas_cotizacion_lineas li on li.cotizacion_id = v.id and not li.anulado
  ), tot as (select coalesce(sum(subtotal), 0) as venta, coalesce(sum(costo_linea), 0) as costo, coalesce(sum(lista_linea), 0) as lista from l)
  select jsonb_build_object(
    'costos', v_c,
    'ventas', (select count(*) from v),
    'venta', (select round(venta, 2) from tot),
    'costo', case when v_c then (select round(costo, 2) from tot) end,
    'utilidad', case when v_c then (select round(venta - costo, 2) from tot) end,
    'margen_pct', case when v_c then (select round((venta - costo) / nullif(venta, 0) * 100, 1) from tot) end,
    'markup_pct', case when v_c then (select round((venta - costo) / nullif(costo, 0) * 100, 1) from tot) end,
    'precio_lista', (select round(lista, 2) from tot),
    'descuento', (select round(lista - venta, 2) from tot),
    'descuento_pct', (select round((lista - venta) / nullif(lista, 0) * 100, 1) from tot),
    'ticket_promedio', (select round(avg(subtotal), 2) from v),
    'iva', (select coalesce(sum(iva), 0) from v), 'total_con_iva', (select coalesce(sum(total), 0) from v),
    'horas_mo', (select coalesce(sum(horas * cantidad), 0) from l where tipo = 'trabajo'),
    'venta_mo', (select coalesce(sum(subtotal), 0) from l where tipo = 'trabajo'),
    'precio_hora_promedio', (select round(sum(subtotal) / nullif(sum(horas * cantidad), 0), 2) from l where tipo = 'trabajo'),
    'cotizaciones', (select count(*) from cot), 'cotizado', (select coalesce(sum(subtotal), 0) from cot),
    'cerradas', (select count(*) from cot where estado in ('aceptada','facturada','finalizada')),
    'rechazadas', (select count(*) from cot where estado = 'rechazada'),
    'tasa_cierre', (select round(count(*) filter (where estado in ('aceptada','facturada','finalizada'))::numeric
                                 / nullif(count(*) filter (where estado in ('aceptada','facturada','finalizada','rechazada')), 0) * 100, 1) from cot),
    'dias_para_aceptar', (select round(avg(fecha_venta - fecha), 1) from v),
    'dias_para_finalizar', (select round(avg((finalizada_en at time zone 'America/Guayaquil')::date - fecha_venta), 1) from v where finalizada_en is not null),
    'por_finalizar', (select count(*) from ventas_cotizaciones where not anulado and estado in ('aceptada','facturada')),
    'por_finalizar_valor', (select coalesce(sum(subtotal), 0) from ventas_cotizaciones where not anulado and estado in ('aceptada','facturada')),
    'en_negociacion', (select coalesce(sum(subtotal), 0) from ventas_cotizaciones where not anulado and estado in ('enviada','por_aprobar') and validez_hasta >= current_date),
    'por_mes', coalesce((select jsonb_agg(x order by x.mes) from (
        select to_char(fecha_venta, 'YYYY-MM') as mes, count(distinct cot_id) as ventas, round(sum(subtotal), 2) as venta,
               case when v_c then round(sum(costo_linea), 2) end as costo, case when v_c then round(sum(subtotal) - sum(costo_linea), 2) end as utilidad
          from l group by 1) x), '[]'::jsonb),
    'por_linea', coalesce((select jsonb_agg(x order by x.venta desc) from (
        select coalesce(lv.nombre, 'Sin línea') as linea, round(sum(l.subtotal), 2) as venta, round(sum(l.lista_linea) - sum(l.subtotal), 2) as descuento,
               case when v_c then round(sum(l.costo_linea), 2) end as costo, case when v_c then round(sum(l.subtotal) - sum(l.costo_linea), 2) end as utilidad,
               case when v_c then round((sum(l.subtotal) - sum(l.costo_linea)) / nullif(sum(l.subtotal), 0) * 100, 1) end as margen_pct,
               round(sum(l.subtotal) / nullif((select venta from tot), 0) * 100, 1) as participacion
          from l left join lineas_venta lv on lv.id = l.linea_venta_id group by 1) x), '[]'::jsonb),
    'por_tarifa', coalesce((select jsonb_agg(x order by x.venta desc) from (
        select coalesce(t.nombre, 'SIN TARIFA') as tarifa, count(distinct l.cot_id) as ventas, round(sum(l.subtotal), 2) as venta,
               case when v_c then round(sum(l.subtotal) - sum(l.costo_linea), 2) end as utilidad,
               case when v_c then round((sum(l.subtotal) - sum(l.costo_linea)) / nullif(sum(l.subtotal), 0) * 100, 1) end as margen_pct
          from l left join ventas_tarifas t on t.id = l.tarifa_id group by 1) x), '[]'::jsonb),
    'por_cliente', coalesce((select jsonb_agg(x order by x.venta desc) from (
        select cl.nombre as cliente, count(distinct l.cot_id) as ventas, round(sum(l.subtotal), 2) as venta,
               case when v_c then round(sum(l.subtotal) - sum(l.costo_linea), 2) end as utilidad,
               case when v_c then round((sum(l.subtotal) - sum(l.costo_linea)) / nullif(sum(l.subtotal), 0) * 100, 1) end as margen_pct
          from l join clientes cl on cl.id = l.cliente_id group by cl.nombre order by 3 desc limit 20) x), '[]'::jsonb),
    'por_vendedor', coalesce((select jsonb_agg(x order by x.venta desc) from (
        select coalesce(u.nombre_completo, '—') as vendedor, count(distinct l.cot_id) as ventas, round(sum(l.subtotal), 2) as venta,
               round(sum(l.lista_linea) - sum(l.subtotal), 2) as descuento,
               case when v_c then round(sum(l.subtotal) - sum(l.costo_linea), 2) end as utilidad
          from l left join usuarios u on u.id = l.vendedor_id group by 1) x), '[]'::jsonb),
    'top_items', coalesce((select jsonb_agg(x order by x.venta desc) from (
        select l.descripcion, l.tipo, round(sum(l.cantidad), 2) as cantidad, round(sum(l.subtotal), 2) as venta,
               case when v_c then round(sum(l.subtotal) - sum(l.costo_linea), 2) end as utilidad
          from l group by l.descripcion, l.tipo order by 4 desc limit 15) x), '[]'::jsonb),
    'detalle', coalesce((select jsonb_agg(x order by x.fecha_venta desc, x.numero desc) from (
        select v.numero, v.fecha_venta, cl.nombre as cliente, t.nombre as tarifa, v.estado, v.guia_syscompsa, v.factura_numero, u.nombre_completo as vendedor,
               v.subtotal, v.descuento, case when v_c then v.costo end as costo, case when v_c then round(v.subtotal - v.costo, 2) end as utilidad,
               case when v_c then round((v.subtotal - v.costo) / nullif(v.subtotal, 0) * 100, 1) end as margen_pct
          from v join clientes cl on cl.id = v.cliente_id left join ventas_tarifas t on t.id = v.tarifa_id left join usuarios u on u.id = v.vendedor_id) x), '[]'::jsonb),
    'motivos_rechazo', coalesce((select jsonb_agg(x) from (select numero, motivo_rechazo from cot where estado = 'rechazada' order by fecha desc limit 20) x), '[]'::jsonb))
  into r;
  return r;
end $$;

do $$
declare f text;
begin
  foreach f in array array['precios_venta(uuid,jsonb)','reporte_ventas(date,date)'] loop
    execute format('revoke all on function %s from public', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
  foreach f in array array['_tarifa_cliente(uuid)','_margenes_tarifa(uuid,uuid)'] loop
    execute format('revoke all on function %s from public', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
