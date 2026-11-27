set client_min_messages = warning;
-- =====================================================================
-- 024 · Fase 12
--   1. Roles: Gerente de mantenimiento (entre maestro y supervisor, no cambia Maestros) y Ventas.
--   2. Ventas de servicios de mantenimiento: líneas con margen objetivo y mínimo, cotizaciones
--      con repuestos del kardex y trabajos del catálogo, descuentos con aprobación, formato para facturación.
--   3. Flota: ficha del vehículo (tonelaje, bines), estado "Disponible para asignación",
--      tabla de parados dinámica con seguimiento, lucro cesante y revisión del jefe.
--   4. Cuadrilla: recorridos sobre las unidades sin chofer y no paradas, revisión en sitio y listado de listas.
--   5. Tablero de atención del día (automático con las OT) y llamados a taller.
--   6. Cartera por pagar: facturas de proveedores (XML), retenciones, criticidad A/B/C, plan de pagos.
-- Se puede ejecutar más de una vez.
-- =====================================================================

-- ------------------------------------------------- 1. Roles y permisos
alter table usuarios drop constraint if exists usuarios_rol_check;
alter table usuarios add constraint usuarios_rol_check check (rol in ('maestro','gerente','supervisor','bodega','tecnico','compras','controlista','proveedor','lider_taller','ventas'));
alter table usuarios drop constraint if exists usuarios_permisos_extra_check;
alter table usuarios add constraint usuarios_permisos_extra_check
  check (permisos_extra <@ array['bodega','aprobar_ajustes','gestion_personal','ver_costos','editar_catalogos','compras','actas','aprobar_cambios_bodega','ventas','cartera']::text[]);
comment on column usuarios.rol is 'maestro | gerente (gerente de mantenimiento: todo menos cambiar Maestros, usuarios y parámetros) | supervisor | bodega | tecnico | compras | controlista | proveedor | lider_taller | ventas.';

create or replace function tiene_permiso(p_permiso text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((
    select u.rol = 'maestro'
        or p_permiso = any(u.permisos_extra)
        or (u.rol = 'gerente' and p_permiso in ('operar_ot','gestion_personal','actas','ver_costos','aprobar_cambios_bodega','ventas','cartera','bodega','compras'))
        or (u.rol = 'supervisor' and p_permiso in ('operar_ot','gestion_personal','actas'))
        or (u.rol = 'lider_taller' and p_permiso in ('operar_ot'))
        or (u.rol = 'bodega' and p_permiso in ('bodega'))
        or (u.rol = 'compras' and p_permiso in ('compras'))
        or (u.rol = 'controlista' and p_permiso in ('actas'))
        or (u.rol = 'ventas' and p_permiso in ('ventas'))
      from usuarios u where u.id = usuario_actual() and u.activo and u.rol <> 'proveedor'), false)
$$;
create or replace function es_jefe() returns boolean
language sql stable security definer set search_path = public as $$ select coalesce(rol_actual() in ('maestro','gerente','supervisor'), false) $$;
-- Maestro o gerente: aprueban descuentos de ventas y planes de pago.
create or replace function es_gerencia() returns boolean
language sql stable security definer set search_path = public as $$ select coalesce(rol_actual() in ('maestro','gerente'), false) $$;
grant execute on function es_gerencia() to authenticated;

alter table contadores_documento drop constraint if exists contadores_documento_tipo_documento_check;
alter table contadores_documento add constraint contadores_documento_tipo_documento_check check (tipo_documento in ('AR','AE','OT','SC','RC','GC','VC','RP','CV','RV','PP'));

alter table listas_valores drop constraint if exists listas_valores_lista_check;
alter table listas_valores add constraint listas_valores_lista_check check (lista in ('causa_dano','motivo_imprevisto','motivo_no_realizado','motivo_descarte',
  'tipo_novedad_personal','checklist_calidad','motivo_llanta','kit_embrague','frenos','aceite','inyeccion','criterio','estado_compra','estado_herramienta','categoria_caja_chica',
  'area_parado','categoria_parado','locacion_taller','prioridad_flota'));
insert into listas_valores (lista, valor, orden)
select l, v, o from (values
  ('area_parado','PL PROPIAS',1),('area_parado','BODEGA',2),
  ('categoria_parado','MOTOR',1),('categoria_parado','TRANSMISIÓN',2),('categoria_parado','FRENOS',3),('categoria_parado','SUSPENSIÓN',4),('categoria_parado','INYECCIÓN',5),
  ('categoria_parado','SISTEMA ELÉCTRICO',6),('categoria_parado','CHASIS Y CARROCERÍA',7),('categoria_parado','SINIESTROS',8),('categoria_parado','OTROS',9),
  ('locacion_taller','DISTRILÓGICO',1),('locacion_taller','SOLDADURA',2),('locacion_taller','LAVADORA',3),('locacion_taller','PREDIO RRHH',4),('locacion_taller','BARRIO LINDO',5),
  ('locacion_taller','TALLER EXTERNO',6),('locacion_taller','UND EN VIAJE',7),
  ('prioridad_flota','PR. PESCA',1),('prioridad_flota','PR. DEMORA ATTE.',2)) x(l, v, o)
 where not exists (select 1 from listas_valores y where y.lista = x.l);

insert into configuracion (clave, valor, tipo_dato, descripcion) values
 ('venta_iva_pct', '15', 'numero', 'Ventas: IVA de las cotizaciones (%).'),
 ('venta_validez_dias', '15', 'numero', 'Ventas: días de validez de una cotización.'),
 ('venta_costo_hora_mecanica', '0', 'numero', 'Ventas: costo de una hora de mano de obra de mecánica (USD). 0 = el promedio de las tarifas de los técnicos.'),
 ('venta_costo_hora_soldadura', '0', 'numero', 'Ventas: costo de una hora de mano de obra de soldadura (USD). 0 = el promedio de las tarifas de los técnicos.'),
 ('venta_redondeo', '0.05', 'numero', 'Ventas: los precios se redondean hacia arriba a este valor (USD).'),
 ('lucro_cesante_dia', '13.87', 'numero', 'Parados: lucro cesante por día de unidad parada (USD), si la unidad no tiene otro valor.'),
 ('agente_retencion_iva', 'si', 'texto', 'Cartera: si = la empresa retiene IVA a sus proveedores (contribuyente especial / agente de retención).')
on conflict (clave) do nothing;

-- ------------------------------------------------- 2. Ventas
alter table clientes add column if not exists tipo text not null default 'empresa';
alter table clientes drop constraint if exists clientes_tipo_check;
alter table clientes add constraint clientes_tipo_check check (tipo in ('empresa','particular'));
alter table clientes add column if not exists direccion text;
comment on column clientes.tipo is 'empresa (ej. renta de unidades) | particular (persona natural).';

create table if not exists lineas_venta (
  id               uuid primary key default gen_random_uuid(),
  codigo           text not null unique,
  nombre           text not null,
  tipo             text not null default 'articulo' check (tipo in ('articulo','mano_obra','externo','otro')),
  margen_objetivo  numeric(5,2) not null check (margen_objetivo >= 0 and margen_objetivo < 95),
  margen_minimo    numeric(5,2) not null check (margen_minimo >= 0 and margen_minimo < 95),
  palabras         text,
  orden            integer not null default 0,
  activo           boolean not null default true,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  check (margen_minimo <= margen_objetivo)
);
comment on table lineas_venta is 'Líneas de venta (repuestos, llantas, lubricantes, mano de obra…) con su margen objetivo y su margen mínimo sobre el precio de venta.';
comment on column lineas_venta.margen_objetivo is 'Margen sobre el PRECIO de venta: precio = costo ÷ (1 − margen). Con 30 %, un costo de $100 se vende a $142,86 (no a $130).';
comment on column lineas_venta.margen_minimo is 'Por debajo de este margen el descuento no se permite (dejaría de ser rentable).';
comment on column lineas_venta.palabras is 'Palabras del nombre del artículo para asignarlo solo a esta línea (separadas por coma).';
insert into lineas_venta (codigo, nombre, tipo, margen_objetivo, margen_minimo, palabras, orden) values
 ('REP', 'Repuestos', 'articulo', 30, 15, null, 1),
 ('LLA', 'Llantas', 'articulo', 18, 8, 'LLANTA,NEUMATICO,NEUMÁTICO,TUBO,DEFENSA', 2),
 ('LUB', 'Lubricantes', 'articulo', 30, 15, 'ACEITE,LUBRICANTE,GRASA,REFRIGERANTE,LIQUIDO DE FRENO,LÍQUIDO DE FRENO,ATF,VALVULINA', 3),
 ('FIL', 'Filtros', 'articulo', 35, 18, 'FILTRO', 4),
 ('INS', 'Insumos', 'articulo', 35, 15, 'ELECTRODO,LIJA,DISCO,PINTURA,THINNER,WAIPE,TEFLON,TEFLÓN,SILICON,SILICÓN,CINTA,BROCA,PERNO,TUERCA,ARANDELA,ABRAZADERA,AMARRA,GAS,OXIGENO,OXÍGENO', 5),
 ('MOM', 'Mano de obra mecánica', 'mano_obra', 45, 25, null, 6),
 ('MOS', 'Mano de obra soldadura', 'mano_obra', 45, 25, null, 7),
 ('EXT', 'Servicios externos', 'externo', 20, 10, null, 8),
 ('OTR', 'Otros', 'otro', 30, 15, null, 9)
on conflict (codigo) do nothing;

alter table articulos add column if not exists linea_venta_id uuid references lineas_venta(id);
comment on column articulos.linea_venta_id is 'Línea de venta del artículo (define su margen). Vacío = se asigna por palabras del nombre o Repuestos.';

-- Asigna la línea a los artículos sin línea según las palabras de cada línea.
create or replace function asignar_lineas_venta() returns integer
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if usuario_actual() is not null and not es_maestro() then raise exception 'Solo el maestro.'; end if;
  perform set_config('taller.importando', 'si', true);
  update articulos a set linea_venta_id = coalesce((
      select l.id from lineas_venta l, unnest(string_to_array(l.palabras, ',')) p
       where l.activo and l.tipo = 'articulo' and l.palabras is not null and upper(a.nombre) like '%' || upper(trim(p)) || '%'
       order by strpos(upper(a.nombre), upper(trim(p))), l.orden limit 1),  -- gana la palabra que aparece primero: "FILTRO DE ACEITE" es filtro
      (select id from lineas_venta where codigo = 'REP'))
   where a.linea_venta_id is null;
  get diagnostics n = row_count;
  return n;
end $$;
do $$ begin perform asignar_lineas_venta(); end $$;

create or replace function _redondeo_venta(p numeric) returns numeric
language sql stable security definer set search_path = public as $$
  select case when coalesce(parametro_num('venta_redondeo', 0.05), 0) <= 0 then round(p, 2)
              else ceil(round(p, 6) / parametro_num('venta_redondeo', 0.05)) * parametro_num('venta_redondeo', 0.05) end
$$;
create or replace function _precio_con_margen(p_costo numeric, p_margen numeric) returns numeric
language sql stable security definer set search_path = public as $$ select _redondeo_venta(coalesce(p_costo, 0) / (1 - least(coalesce(p_margen, 0), 94) / 100.0)) $$;

-- Costo de la hora de mano de obra por taller (parámetro o promedio de las tarifas vigentes).
create or replace function costo_hora_venta(p_taller text) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(nullif(parametro_num('venta_costo_hora_' || p_taller, 0), 0),
    (select round(avg(tf.tarifa_hora), 2) from tecnicos t
       join lateral (select tarifa_hora from tarifas_tecnico x where x.tecnico_id = t.id and not x.anulado and x.vigente_desde <= current_date order by x.vigente_desde desc limit 1) tf on true
      where t.activo and (t.especialidad = p_taller or t.especialidad = 'ambas')), 0)
$$;

-- Precios de venta de los artículos (Ventas ve precio y precio mínimo; el costo solo quien ve costos).
create or replace view v_articulos_venta as
select a.id, a.codigo, a.nombre, a.tipo, l.id as linea_id, l.nombre as linea, s.saldo,
       _precio_con_margen(c.costo, l.margen_objetivo) as precio_lista, _precio_con_margen(c.costo, l.margen_minimo) as precio_minimo,
       case when (select tiene_permiso('ver_costos')) then c.costo end as costo, coalesce(c.costo, 0) > 0 as con_costo
  from articulos a
  left join lineas_venta l on l.id = coalesce(a.linea_venta_id, (select id from lineas_venta where codigo = 'REP'))
  left join articulos_costos c on c.articulo_id = a.id
  left join v_saldos_articulo s on s.id = a.id
 where not a.anulado and (select tiene_permiso('ventas') or es_jefe());
create or replace view v_trabajos_venta as
select i.id, s.taller, s.nombre as sistema, i.nombre, i.horas_estandar, l.id as linea_id, l.nombre as linea,
       _precio_con_margen(i.horas_estandar * costo_hora_venta(s.taller), l.margen_objetivo) as precio_lista,
       _precio_con_margen(i.horas_estandar * costo_hora_venta(s.taller), l.margen_minimo) as precio_minimo,
       case when (select tiene_permiso('ver_costos')) then round(i.horas_estandar * costo_hora_venta(s.taller), 2) end as costo
  from intervenciones i join sistemas s on s.id = i.sistema_id
  join lineas_venta l on l.codigo = case when s.taller = 'soldadura' then 'MOS' else 'MOM' end
 where i.activo and s.activo and (select tiene_permiso('ventas') or es_jefe());
grant select on v_articulos_venta, v_trabajos_venta to authenticated;

create table if not exists ventas_cotizaciones (
  id                 uuid primary key default gen_random_uuid(),
  numero             text unique,
  fecha              date not null default ((now() at time zone 'America/Guayaquil')::date),
  cliente_id         uuid not null references clientes(id),
  vehiculo_id        uuid references vehiculos(id),
  vehiculo_texto     text,
  contacto           text,
  validez_hasta      date,
  estado             text not null default 'borrador' check (estado in ('borrador','por_aprobar','enviada','aceptada','rechazada','facturada')),
  condiciones        text,
  observacion        text,
  iva_pct            numeric(5,2) not null default 15,
  subtotal_lista     numeric(12,2) not null default 0,
  descuento          numeric(12,2) not null default 0,
  subtotal           numeric(12,2) not null default 0,
  iva                numeric(12,2) not null default 0,
  total              numeric(12,2) not null default 0,
  costo              numeric(12,2) not null default 0,
  con_descuento      boolean not null default false,
  aprobado_por       uuid references usuarios(id),
  aprobado_en        timestamptz,
  comentario_aprobacion text,
  enviada_en         timestamptz,
  respuesta_en       timestamptz,
  motivo_rechazo     text,
  orden_trabajo_id   uuid references ordenes_trabajo(id),
  factura_numero     text,
  factura_fecha      date,
  vendedor_id        uuid references usuarios(id),
  anulado            boolean not null default false,
  anulado_motivo     text,
  anulado_por        uuid references usuarios(id),
  anulado_en         timestamptz,
  creado_en          timestamptz not null default now(),
  creado_por         uuid references usuarios(id),
  actualizado_en     timestamptz,
  actualizado_por    uuid references usuarios(id),
  check (vehiculo_id is not null or coalesce(trim(vehiculo_texto), '') <> ''),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create table if not exists ventas_cotizacion_lineas (
  id                 uuid primary key default gen_random_uuid(),
  cotizacion_id      uuid not null references ventas_cotizaciones(id),
  orden              integer not null default 0,
  tipo               text not null check (tipo in ('articulo','trabajo','libre')),
  articulo_id        uuid references articulos(id),
  intervencion_id    uuid references intervenciones(id),
  linea_venta_id     uuid references lineas_venta(id),
  descripcion        text not null,
  cantidad           numeric(12,3) not null check (cantidad > 0),
  horas              numeric(8,2),
  costo_unitario     numeric(12,4) not null default 0,
  precio_lista       numeric(12,2) not null,
  precio_minimo      numeric(12,2) not null default 0,
  descuento_pct      numeric(5,2) not null default 0 check (descuento_pct >= 0 and descuento_pct < 100),
  precio_unitario    numeric(12,2) not null,
  subtotal           numeric(12,2) not null,
  creado_en          timestamptz not null default now(),
  creado_por         uuid references usuarios(id),
  actualizado_en     timestamptz,
  actualizado_por    uuid references usuarios(id)
);
create index if not exists ventas_lineas_cot on ventas_cotizacion_lineas (cotizacion_id);
comment on table ventas_cotizaciones is 'Cotizaciones de servicios de mantenimiento a clientes externos. borrador → (si hay descuento) por_aprobar → enviada → aceptada / rechazada → facturada (en Alpwin).';
comment on table ventas_cotizacion_lineas is 'Líneas: repuesto del kardex, trabajo del catálogo (horas × costo hora) o línea libre. El costo queda fijo al cotizar.';
comment on column ventas_cotizaciones.costo is 'Costo total de la cotización (solo lo ven quienes ven costos).';
comment on column ventas_cotizacion_lineas.precio_minimo is 'Precio con el margen mínimo de la línea: el descuento no puede bajar de aquí.';

do $$ begin perform aplicar_reglas_comunes(); end $$;
create or replace function ve_ventas() returns boolean language sql stable security definer set search_path = public as $$ select tiene_permiso('ventas') or es_jefe() $$;
do $$
declare t text;
begin
  foreach t in array array['lineas_venta','ventas_cotizaciones','ventas_cotizacion_lineas'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists leer on %I', t);
    execute format('create policy leer on %I for select to authenticated using ((select ve_ventas()))', t);
    execute format('grant select on %I to authenticated', t);
    execute format('revoke insert, update, delete on %I from authenticated', t);
  end loop;
end $$;
drop policy if exists escribir on lineas_venta;
create policy escribir on lineas_venta for all to authenticated using ((select es_maestro())) with check ((select es_maestro()));
grant insert, update on lineas_venta to authenticated;
-- Ventas también registra clientes
drop policy if exists ventas_crea on clientes;
create policy ventas_crea on clientes for insert to authenticated with check ((select tiene_permiso('ventas')));
drop policy if exists ventas_edita on clientes;
create policy ventas_edita on clientes for update to authenticated using ((select tiene_permiso('ventas')));

-- Guarda la cotización completa (encabezado + líneas). Los precios los calcula la base.
-- p: { id?, cliente_id, vehiculo_id?, vehiculo_texto?, contacto?, condiciones?, observacion?,
--      lineas: [{ tipo, articulo_id?, intervencion_id?, descripcion?, cantidad, descuento_pct?, precio?, costo?, linea_venta_id? }] }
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
    delete from ventas_cotizacion_lineas where cotizacion_id = c.id;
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
            from ventas_cotizacion_lineas where cotizacion_id = c.id) s
   where q.id = c.id returning q.* into c;
  return jsonb_build_object('id', c.id, 'numero', c.numero, 'total', c.total, 'con_descuento', c.con_descuento);
end $$;

-- Enviar al cliente: sin descuento sale directo; con descuento queda por aprobar del maestro o gerente.
create or replace function enviar_cotizacion_venta(p_id uuid) returns text
language plpgsql security definer set search_path = public as $$
declare c ventas_cotizaciones;
begin
  if not tiene_permiso('ventas') then raise exception 'Solo Ventas.'; end if;
  select * into c from ventas_cotizaciones where id = p_id and not anulado for update;
  if c.id is null or c.estado <> 'borrador' then raise exception 'La cotización no está en borrador.'; end if;
  if c.con_descuento and not es_gerencia() then
    update ventas_cotizaciones set estado = 'por_aprobar' where id = c.id; return 'por_aprobar';
  end if;
  update ventas_cotizaciones set estado = 'enviada', enviada_en = now(),
         aprobado_por = case when c.con_descuento then usuario_actual() end, aprobado_en = case when c.con_descuento then now() end where id = c.id;
  return 'enviada';
end $$;

create or replace function aprobar_descuento_venta(p_id uuid, p_aprobar boolean, p_comentario text default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not es_gerencia() then raise exception 'Los descuentos los aprueba el maestro o el gerente.'; end if;
  if not p_aprobar and coalesce(trim(p_comentario), '') = '' then raise exception 'Escriba por qué no se aprueba.'; end if;
  update ventas_cotizaciones set estado = case when p_aprobar then 'enviada' else 'borrador' end, enviada_en = case when p_aprobar then now() end,
         aprobado_por = case when p_aprobar then usuario_actual() end, aprobado_en = case when p_aprobar then now() end, comentario_aprobacion = nullif(trim(p_comentario), '')
   where id = p_id and estado = 'por_aprobar' and not anulado;
  if not found then raise exception 'La cotización no está esperando aprobación.'; end if;
end $$;

create or replace function responder_cotizacion_venta(p_id uuid, p_acepta boolean, p_motivo text default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not tiene_permiso('ventas') then raise exception 'Solo Ventas.'; end if;
  if not p_acepta and coalesce(trim(p_motivo), '') = '' then raise exception 'Escriba por qué el cliente no aceptó (precio, tiempo, otro proveedor…).'; end if;
  update ventas_cotizaciones set estado = case when p_acepta then 'aceptada' else 'rechazada' end, respuesta_en = now(), motivo_rechazo = nullif(trim(p_motivo), '')
   where id = p_id and estado = 'enviada' and not anulado;
  if not found then raise exception 'La cotización no está enviada.'; end if;
end $$;

-- Facturación (otra área) emite la factura en Alpwin; aquí se registra el número. Opcional: la OT con la que se atendió.
create or replace function registrar_factura_venta(p_id uuid, p_numero text, p_fecha date, p_ot uuid default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not tiene_permiso('ventas') then raise exception 'Solo Ventas.'; end if;
  if coalesce(trim(p_numero), '') = '' then raise exception 'Escriba el número de la factura de Alpwin.'; end if;
  update ventas_cotizaciones set estado = 'facturada', factura_numero = trim(p_numero), factura_fecha = coalesce(p_fecha, current_date), orden_trabajo_id = coalesce(p_ot, orden_trabajo_id)
   where id = p_id and estado = 'aceptada' and not anulado;
  if not found then raise exception 'Solo se factura una cotización aceptada por el cliente.'; end if;
end $$;

create or replace function anular_cotizacion_venta(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not tiene_permiso('ventas') then raise exception 'Solo Ventas.'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo.'; end if;
  update ventas_cotizaciones set anulado = true, anulado_motivo = trim(p_motivo) where id = p_id and estado <> 'facturada' and not anulado;
  if not found then raise exception 'No se puede anular (ya facturada o no existe).'; end if;
end $$;

create or replace view v_ventas_cotizaciones as
select q.id, q.numero, q.fecha, q.cliente_id, cl.nombre as cliente, cl.ruc as cliente_ruc, cl.tipo as cliente_tipo, cl.telefono as cliente_telefono, cl.correo as cliente_correo, cl.direccion as cliente_direccion,
       q.vehiculo_id, coalesce(ve.codigo || coalesce(' · ' || ve.placa, ''), q.vehiculo_texto) as vehiculo, q.vehiculo_texto, q.contacto, q.validez_hasta,
       case when q.estado = 'enviada' and q.validez_hasta < (now() at time zone 'America/Guayaquil')::date then 'vencida' else q.estado end as estado_vista,
       q.estado, q.condiciones, q.observacion, q.iva_pct, q.subtotal_lista, q.descuento, q.subtotal, q.iva, q.total, q.con_descuento,
       case when (select tiene_permiso('ver_costos')) then q.costo end as costo,
       case when (select tiene_permiso('ver_costos')) and q.subtotal > 0 then round((q.subtotal - q.costo) / q.subtotal * 100, 1) end as margen_pct,
       q.aprobado_en, ua.nombre_completo as aprobado_por, q.comentario_aprobacion, q.enviada_en, q.respuesta_en, q.motivo_rechazo,
       q.orden_trabajo_id, o.numero as ot_numero, q.factura_numero, q.factura_fecha, uv.nombre_completo as vendedor, q.anulado, q.anulado_motivo, q.creado_en
  from ventas_cotizaciones q join clientes cl on cl.id = q.cliente_id left join vehiculos ve on ve.id = q.vehiculo_id
  left join ordenes_trabajo o on o.id = q.orden_trabajo_id left join usuarios ua on ua.id = q.aprobado_por left join usuarios uv on uv.id = q.vendedor_id
 where (select ve_ventas());
create or replace view v_ventas_lineas as
select l.id, l.cotizacion_id, l.orden, l.tipo, l.articulo_id, l.intervencion_id, l.linea_venta_id, lv.nombre as linea, l.descripcion, l.cantidad, l.horas,
       l.precio_lista, l.precio_minimo, l.descuento_pct, l.precio_unitario, l.subtotal,
       case when (select tiene_permiso('ver_costos')) then l.costo_unitario end as costo_unitario,
       round(case when l.precio_lista > 0 then (1 - l.precio_minimo / l.precio_lista) * 100 end, 1) as descuento_maximo_pct
  from ventas_cotizacion_lineas l left join lineas_venta lv on lv.id = l.linea_venta_id
 where (select ve_ventas());
grant select on v_ventas_cotizaciones, v_ventas_lineas to authenticated;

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
    'por_linea', (select coalesce(jsonb_agg(x order by x.venta desc), '[]') from (select lv.nombre as linea, sum(l.subtotal) venta from q join ventas_cotizacion_lineas l on l.cotizacion_id = q.id
                     join lineas_venta lv on lv.id = l.linea_venta_id where q.estado in ('aceptada','facturada') group by lv.nombre) x),
    'motivos_rechazo', (select coalesce(jsonb_agg(x), '[]') from (select numero, motivo_rechazo from q where estado = 'rechazada' order by fecha desc limit 20) x)) end
$$;

-- ------------------------------------------------- 3. Flota: ficha, estado "disponible" y parados
alter table vehiculos add column if not exists tonelaje numeric(6,2);
alter table vehiculos add column if not exists capacidad_bines integer;
comment on column vehiculos.tonelaje is 'Capacidad de carga en toneladas.';
comment on column vehiculos.capacidad_bines is 'Capacidad en bines (contenedores).';
alter table vehiculos drop constraint if exists vehiculos_estado_check;
alter table vehiculos add constraint vehiculos_estado_check check (estado in ('activo','disponible','parado','venta','tramite'));
comment on column vehiculos.estado is 'activo (con chofer, en operación) | disponible (revisada por la cuadrilla, lista para asignación) | parado | venta | tramite.';

-- Al asignar chofer a una unidad disponible, pasa a activa.
create or replace function tg_vehiculo_asignado() returns trigger
language plpgsql as $$
begin
  if new.conductor_asignado_id is not null and old.conductor_asignado_id is null and new.estado = 'disponible' then new.estado := 'activo'; end if;
  return new;
end $$;
drop trigger if exists t4_vehiculo_asignado on vehiculos;
create trigger t4_vehiculo_asignado before update on vehiculos for each row execute function tg_vehiculo_asignado();

create table if not exists parados_tipos (
  id             uuid primary key default gen_random_uuid(),
  nombre         text not null unique,
  dias_estandar  integer not null default 5 check (dias_estandar > 0),
  orden          integer not null default 0,
  activo         boolean not null default true,
  creado_en      timestamptz not null default now(),
  creado_por     uuid references usuarios(id),
  actualizado_en timestamptz,
  actualizado_por uuid references usuarios(id)
);
insert into parados_tipos (nombre, dias_estandar, orden) values ('MISCELÁNEA', 5, 1), ('CATASTRÓFICO', 15, 2), ('SINIESTRO', 50, 3), ('TALLER EXTERNO', 15, 4)
on conflict (nombre) do nothing;
comment on table parados_tipos is 'Tipo de daño de una unidad parada y sus días estándar de reparación (para calcular el atraso).';

create table if not exists parados (
  id                    uuid primary key default gen_random_uuid(),
  vehiculo_id           uuid not null references vehiculos(id),
  orden_trabajo_id      uuid references ordenes_trabajo(id),
  area                  text,
  tipo_id               uuid not null references parados_tipos(id),
  categoria             text,
  turno                 text not null default 'dia' check (turno in ('dia','noche')),
  fecha_parada          date not null,
  pronostico_inicial    date,
  pronostico_actual     date,
  dias_estandar         integer not null,
  responsable           text,
  observacion           text,
  repuestos_faltantes   text,
  estimacion            numeric(12,2),
  taller_externo        text,
  lucro_dia             numeric(10,2),
  proyecto_lucro        boolean not null default false,
  revision_jd_1         date,
  revision_jd_2         date,
  observacion_jd        text,
  estado                text not null default 'parado' check (estado in ('parado','liberado')),
  fecha_salida          date,
  comentario_salida     text,
  origen                text not null default 'manual' check (origen in ('manual','cuadrilla','ot')),
  anulado               boolean not null default false,
  anulado_motivo        text,
  anulado_por           uuid references usuarios(id),
  anulado_en            timestamptz,
  creado_en             timestamptz not null default now(),
  creado_por            uuid references usuarios(id),
  actualizado_en        timestamptz,
  actualizado_por       uuid references usuarios(id),
  check (estado = 'parado' or fecha_salida is not null),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create unique index if not exists parados_un_abierto on parados (vehiculo_id) where estado = 'parado' and not anulado;
create table if not exists parados_seguimiento (
  id          uuid primary key default gen_random_uuid(),
  parado_id   uuid not null references parados(id),
  fecha_hora  timestamptz not null default now(),
  texto       text not null,
  automatico  boolean not null default false,
  creado_en   timestamptz not null default now(),
  creado_por  uuid references usuarios(id),
  actualizado_en timestamptz,
  actualizado_por uuid references usuarios(id)
);
comment on table parados is 'Tabla de parados: una fila por cada vez que una unidad queda parada, hasta que se libera. Días, atraso y lucro cesante se calculan solos.';
comment on column parados.pronostico_actual is 'Pronóstico de salida vigente; cada cambio queda en el seguimiento.';
comment on column parados.proyecto_lucro is 'Unidad en proyecto de lucro cesante (sección aparte en la tabla).';
comment on column parados.lucro_dia is 'Lucro cesante por día de esta unidad (vacío = parámetro lucro_cesante_dia).';
comment on table parados_seguimiento is 'Bitácora del parado: novedades, cambios de pronóstico y revisiones del jefe.';

do $$ begin perform aplicar_reglas_comunes(); end $$;
do $$
declare t text;
begin
  foreach t in array array['parados_tipos','parados','parados_seguimiento'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists leer on %I', t);
    execute format('create policy leer on %I for select to authenticated using ((select rol_actual()) is not null)', t);
    execute format('grant select on %I to authenticated', t);
    execute format('revoke insert, update, delete on %I from authenticated', t);
  end loop;
end $$;
drop policy if exists escribir on parados_tipos;
create policy escribir on parados_tipos for all to authenticated using ((select es_maestro())) with check ((select es_maestro()));
grant insert, update on parados_tipos to authenticated;

create or replace function puede_parados() returns boolean language sql stable security definer set search_path = public as $$ select es_jefe() or tiene_permiso('actas') $$;

-- Alta o edición del parado. p: { id?, vehiculo_id, tipo_id, area, categoria, turno, fecha_parada, pronostico_inicial, pronostico_actual, dias_estandar,
--   responsable, observacion, repuestos_faltantes, estimacion, taller_externo, lucro_dia, proyecto_lucro, revision_jd_1, revision_jd_2, observacion_jd, orden_trabajo_id, seguimiento? }
create or replace function guardar_parado(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v parados; v_tipo parados_tipos; v_ot uuid; v_veh vehiculos;
begin
  if not puede_parados() then raise exception 'La tabla de parados la manejan el supervisor, el gerente y los controlistas.'; end if;
  select * into v_tipo from parados_tipos where id = nullif(p->>'tipo_id', '')::uuid;
  if v_tipo.id is null then raise exception 'Elija el tipo de daño.'; end if;
  if nullif(p->>'id', '') is null then
    select * into v_veh from vehiculos where id = (p->>'vehiculo_id')::uuid;
    if v_veh.id is null then raise exception 'Elija la unidad.'; end if;
    if exists (select 1 from parados where vehiculo_id = v_veh.id and estado = 'parado' and not anulado) then raise exception '% ya está en la tabla de parados.', v_veh.codigo; end if;
    select id into v_ot from ordenes_trabajo where vehiculo_id = v_veh.id and estado <> 'entregado' and not anulado order by fecha_apertura desc limit 1;
    insert into parados (vehiculo_id, orden_trabajo_id, area, tipo_id, categoria, turno, fecha_parada, pronostico_inicial, pronostico_actual, dias_estandar, responsable, observacion,
                         repuestos_faltantes, estimacion, taller_externo, lucro_dia, proyecto_lucro, origen)
    values (v_veh.id, coalesce(nullif(p->>'orden_trabajo_id', '')::uuid, v_ot), nullif(trim(p->>'area'), ''), v_tipo.id, nullif(trim(p->>'categoria'), ''), coalesce(nullif(p->>'turno', ''), 'dia'),
            coalesce(nullif(p->>'fecha_parada', '')::date, (now() at time zone 'America/Guayaquil')::date),
            nullif(p->>'pronostico_inicial', '')::date, coalesce(nullif(p->>'pronostico_actual', '')::date, nullif(p->>'pronostico_inicial', '')::date),
            coalesce(nullif(p->>'dias_estandar', '')::int, v_tipo.dias_estandar), nullif(trim(p->>'responsable'), ''), nullif(trim(p->>'observacion'), ''),
            nullif(trim(p->>'repuestos_faltantes'), ''), _num(p->>'estimacion'), nullif(trim(p->>'taller_externo'), ''), _num(p->>'lucro_dia'),
            coalesce((p->>'proyecto_lucro')::boolean, false), coalesce(nullif(p->>'origen', ''), 'manual'))
    returning * into v;
    update vehiculos set estado = 'parado', estado_desde = v.fecha_parada where id = v.vehiculo_id and estado <> 'parado';
    insert into parados_seguimiento (parado_id, texto, automatico) values (v.id, 'Entra a la tabla de parados' || coalesce(': ' || v.observacion, ''), true);
  else
    select * into v from parados where id = (p->>'id')::uuid and not anulado for update;
    if v.id is null then raise exception 'Registro no encontrado.'; end if;
    if nullif(p->>'pronostico_actual', '')::date is distinct from v.pronostico_actual then
      insert into parados_seguimiento (parado_id, texto, automatico)
      values (v.id, 'Pronóstico de salida: ' || coalesce(to_char(v.pronostico_actual, 'DD/MM/YYYY'), 'sin fecha') || ' → ' || coalesce(to_char(nullif(p->>'pronostico_actual', '')::date, 'DD/MM/YYYY'), 'POR DEFINIR'), true);
    end if;
    update parados set area = nullif(trim(p->>'area'), ''), tipo_id = v_tipo.id, categoria = nullif(trim(p->>'categoria'), ''), turno = coalesce(nullif(p->>'turno', ''), turno),
           fecha_parada = coalesce(nullif(p->>'fecha_parada', '')::date, fecha_parada), pronostico_inicial = nullif(p->>'pronostico_inicial', '')::date,
           pronostico_actual = nullif(p->>'pronostico_actual', '')::date, dias_estandar = coalesce(nullif(p->>'dias_estandar', '')::int, dias_estandar),
           responsable = nullif(trim(p->>'responsable'), ''), observacion = nullif(trim(p->>'observacion'), ''), repuestos_faltantes = nullif(trim(p->>'repuestos_faltantes'), ''),
           estimacion = _num(p->>'estimacion'), taller_externo = nullif(trim(p->>'taller_externo'), ''), lucro_dia = _num(p->>'lucro_dia'),
           proyecto_lucro = coalesce((p->>'proyecto_lucro')::boolean, proyecto_lucro), revision_jd_1 = nullif(p->>'revision_jd_1', '')::date,
           revision_jd_2 = nullif(p->>'revision_jd_2', '')::date, observacion_jd = nullif(trim(p->>'observacion_jd'), ''),
           orden_trabajo_id = coalesce(nullif(p->>'orden_trabajo_id', '')::uuid, orden_trabajo_id)
     where id = v.id;
  end if;
  if coalesce(trim(p->>'seguimiento'), '') <> '' then insert into parados_seguimiento (parado_id, texto) values (v.id, trim(p->>'seguimiento')); end if;
  return v.id;
end $$;

create or replace function seguimiento_parado(p_id uuid, p_texto text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not puede_parados() then raise exception 'Sin permiso.'; end if;
  if coalesce(trim(p_texto), '') = '' then raise exception 'Escriba el seguimiento.'; end if;
  insert into parados_seguimiento (parado_id, texto) values (p_id, trim(p_texto));
end $$;

-- Sale de la tabla de parados: la unidad queda activa (si tiene chofer) o disponible para asignación.
create or replace function liberar_parado(p_id uuid, p_comentario text default null, p_fecha date default null) returns void
language plpgsql security definer set search_path = public as $$
declare v parados;
begin
  if not puede_parados() then raise exception 'Sin permiso.'; end if;
  update parados set estado = 'liberado', fecha_salida = coalesce(p_fecha, (now() at time zone 'America/Guayaquil')::date), comentario_salida = nullif(trim(p_comentario), '')
   where id = p_id and estado = 'parado' and not anulado returning * into v;
  if v.id is null then raise exception 'La unidad no está parada.'; end if;
  insert into parados_seguimiento (parado_id, texto, automatico) values (v.id, 'Sale de parados' || coalesce(': ' || nullif(trim(p_comentario), ''), ''), true);
  update vehiculos set estado = case when conductor_asignado_id is not null then 'activo' else 'disponible' end, estado_desde = v.fecha_salida
   where id = v.vehiculo_id and estado = 'parado';
end $$;

create or replace function anular_parado(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare v parados;
begin
  if not es_jefe() then raise exception 'Lo anula el supervisor o el gerente.'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo.'; end if;
  update parados set anulado = true, anulado_motivo = trim(p_motivo) where id = p_id and not anulado returning * into v;
  if v.id is null then raise exception 'Registro no encontrado.'; end if;
  if v.estado = 'parado' then update vehiculos set estado = case when conductor_asignado_id is not null then 'activo' else 'disponible' end where id = v.vehiculo_id and estado = 'parado'; end if;
end $$;

create or replace view v_parados as
select p.id, p.vehiculo_id, ve.codigo, ve.placa, trim(coalesce(ve.marca, '') || ' ' || coalesce(ve.modelo, '')) as marca, tv.nombre as tipo_vehiculo,
       p.area, p.tipo_id, pt.nombre as tipo_dano, p.categoria, p.turno, p.fecha_parada, p.pronostico_inicial, p.pronostico_actual, p.dias_estandar,
       (coalesce(p.fecha_salida, (now() at time zone 'America/Guayaquil')::date) - p.fecha_parada) as dias_parado,
       (coalesce(p.fecha_salida, (now() at time zone 'America/Guayaquil')::date) - p.fecha_parada) - p.dias_estandar as atraso,
       case when p.pronostico_actual is null then null else p.pronostico_actual - (now() at time zone 'America/Guayaquil')::date end as dias_para_salida,
       p.responsable, p.observacion, p.repuestos_faltantes, p.estimacion, p.taller_externo, coalesce(p.lucro_dia, parametro_num('lucro_cesante_dia', 0)) as lucro_dia,
       round((coalesce(p.fecha_salida, (now() at time zone 'America/Guayaquil')::date) - p.fecha_parada) * coalesce(p.lucro_dia, parametro_num('lucro_cesante_dia', 0)), 2) as lucro_cesante,
       p.proyecto_lucro, p.revision_jd_1, p.revision_jd_2, p.observacion_jd, p.estado, p.fecha_salida, p.comentario_salida, p.origen,
       p.orden_trabajo_id, o.numero as ot_numero, o.estado as ot_estado,
       (select string_agg(cl.descripcion, '; ') from compras_solicitudes cs join compras_lineas cl on cl.solicitud_id = cs.id
         where cs.orden_trabajo_id = p.orden_trabajo_id and not cs.anulado and cs.estado not in ('recibido','facturado')) as compras_pendientes,
       (select s.texto from parados_seguimiento s where s.parado_id = p.id order by s.fecha_hora desc limit 1) as ultimo_seguimiento,
       (select s.fecha_hora from parados_seguimiento s where s.parado_id = p.id order by s.fecha_hora desc limit 1) as ultimo_seguimiento_en,
       p.anulado, p.creado_en
  from parados p join vehiculos ve on ve.id = p.vehiculo_id left join tipos_vehiculo tv on tv.id = ve.tipo_vehiculo_id
  join parados_tipos pt on pt.id = p.tipo_id left join ordenes_trabajo o on o.id = p.orden_trabajo_id
 where (select rol_actual()) is not null;
grant select on v_parados to authenticated;

-- Ficha completa del vehículo.
create or replace function ficha_vehiculo(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v vehiculos; r jsonb; c boolean := tiene_permiso('ver_costos');
begin
  if rol_actual() is null then raise exception 'Sin permiso.'; end if;
  select * into v from vehiculos where id = p_id;
  if v.id is null then raise exception 'Vehículo no encontrado.'; end if;
  select jsonb_build_object(
    'vehiculo', to_jsonb(v) || jsonb_build_object('tipo', tv.nombre, 'unidad_medida', tv.unidad_medida, 'configuracion', ce.nombre, 'cliente', cl.nombre, 'centro_costo', cc.codigo || ' · ' || cc.nombre,
                  'conductor', co.nombres || ' ' || co.apellidos, 'conductor_telefono', co.telefono, 'conductor_cedula', co.cedula),
    'ots', (select coalesce(jsonb_agg(x order by x.fecha_apertura desc), '[]') from (select o.id, o.numero, o.fecha_apertura, o.fecha_cierre, o.estado, o.motivo_ingreso, o.falla_reportada, o.lectura,
               (select count(*) from ot_trabajos t where t.orden_trabajo_id = o.id and not t.anulado) trabajos,
               case when c then (select total from v_ot_costos k where k.orden_trabajo_id = o.id) end costo
             from ordenes_trabajo o where o.vehiculo_id = v.id and not o.anulado order by o.fecha_apertura desc limit 30) x),
    'parados', (select coalesce(jsonb_agg(x order by x.fecha_parada desc), '[]') from (select id, fecha_parada, fecha_salida, tipo_dano, categoria, dias_parado, observacion, estado, lucro_cesante
               from v_parados where vehiculo_id = v.id and not anulado limit 20) x),
    'estados', (select coalesce(jsonb_agg(x order by x.desde desc), '[]') from (select estado, desde, hasta from historial_estados_vehiculo where vehiculo_id = v.id order by desde desc limit 20) x),
    'revisiones', (select coalesce(jsonb_agg(x order by x.fecha_hora desc), '[]') from (select r2.id, r2.fecha_hora, r2.resultado, r2.observacion, u.nombre_completo as por
               from cuadrilla_revisiones r2 left join usuarios u on u.id = r2.creado_por where r2.vehiculo_id = v.id and not r2.anulado order by r2.fecha_hora desc limit 10) x),
    'actas', (select coalesce(jsonb_agg(x order by x.fecha_hora desc), '[]') from (select id, tipo, numero, fecha_hora, conductor, motivo from v_actas where vehiculo_id = v.id and not anulado order by fecha_hora desc limit 10) x),
    'resumen', jsonb_build_object('ot_total', (select count(*) from ordenes_trabajo where vehiculo_id = v.id and not anulado),
               'dias_parado_12m', (select coalesce(sum(dias_parado), 0) from v_parados where vehiculo_id = v.id and not anulado and fecha_parada >= current_date - 365),
               'costo_12m', case when c then (select coalesce(sum(k.total), 0) from v_ot_costos k join ordenes_trabajo o on o.id = k.orden_trabajo_id where o.vehiculo_id = v.id and not o.anulado and o.fecha_apertura >= now() - interval '365 days') end))
  into r
  from tipos_vehiculo tv left join configuraciones_ejes ce on ce.id = v.configuracion_ejes_id left join clientes cl on cl.id = v.cliente_id
  left join centros_costo cc on cc.id = v.centro_costo_id left join conductores co on co.id = v.conductor_asignado_id
  where tv.id = v.tipo_vehiculo_id;
  return r;
end $$;

-- ------------------------------------------------- 4. Cuadrilla
create table if not exists cuadrilla_recorridos (
  id               uuid primary key default gen_random_uuid(),
  fecha            date not null default ((now() at time zone 'America/Guayaquil')::date),
  lugar            text,
  integrantes      text,
  observacion      text,
  estado           text not null default 'abierto' check (estado in ('abierto','cerrado')),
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
create table if not exists cuadrilla_recorrido_unidades (
  id               uuid primary key default gen_random_uuid(),
  recorrido_id     uuid not null references cuadrilla_recorridos(id),
  vehiculo_id      uuid not null references vehiculos(id),
  orden            integer not null default 0,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  unique (recorrido_id, vehiculo_id)
);
create table if not exists cuadrilla_revisiones (
  id               uuid primary key default gen_random_uuid(),
  id_local         uuid unique,
  recorrido_id     uuid references cuadrilla_recorridos(id),
  vehiculo_id      uuid not null references vehiculos(id),
  fecha_hora       timestamptz not null default now(),
  lugar            text,
  lectura          numeric(10,1),
  combustible      text,
  checklist        jsonb not null default '[]',
  llantas          jsonb not null default '[]',
  danos            jsonb not null default '[]',
  resultado        text not null check (resultado in ('lista','observaciones','no_apta')),
  observacion      text,
  parado_id        uuid references parados(id),
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  check (resultado = 'lista' or coalesce(trim(observacion), '') <> ''),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
comment on table cuadrilla_recorridos is 'Recorrido de la cuadrilla de controlistas para revisar en sitio las unidades sin chofer y no paradas.';
comment on table cuadrilla_revisiones is 'Revisión en sitio (la misma del acta: accesorios, llantas, daños). Lista → la unidad queda Disponible para asignación; No apta → entra a la tabla de parados.';
comment on column cuadrilla_revisiones.resultado is 'lista (para asignación) | observaciones (se puede asignar, con novedades) | no_apta (entra a parados).';

do $$ begin perform aplicar_reglas_comunes(); end $$;
do $$
declare t text;
begin
  foreach t in array array['cuadrilla_recorridos','cuadrilla_recorrido_unidades','cuadrilla_revisiones'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists leer on %I', t);
    execute format('create policy leer on %I for select to authenticated using ((select puede_parados()))', t);
    execute format('grant select on %I to authenticated', t);
    execute format('revoke insert, update, delete on %I from authenticated', t);
  end loop;
end $$;

-- Unidades por atacar: sin chofer, que no estén paradas, en venta ni en trámite.
create or replace view v_cuadrilla_pendientes as
select ve.id, ve.codigo, ve.placa, trim(coalesce(ve.marca, '') || ' ' || coalesce(ve.modelo, '')) as marca, tv.nombre as tipo, ve.estado, ve.estado_desde,
       ve.tonelaje, ve.capacidad_bines, r.fecha_hora as ultima_revision, r.resultado as ultimo_resultado, r.observacion as ultima_observacion,
       exists (select 1 from ordenes_trabajo o where o.vehiculo_id = ve.id and o.estado <> 'entregado' and not o.anulado) as en_taller,
       (select rc.fecha from cuadrilla_recorrido_unidades ru join cuadrilla_recorridos rc on rc.id = ru.recorrido_id
         where ru.vehiculo_id = ve.id and rc.estado = 'abierto' and not rc.anulado order by rc.fecha desc limit 1) as en_recorrido
  from vehiculos ve left join tipos_vehiculo tv on tv.id = ve.tipo_vehiculo_id
  left join lateral (select * from cuadrilla_revisiones x where x.vehiculo_id = ve.id and not x.anulado order by x.fecha_hora desc limit 1) r on true
 where ve.conductor_asignado_id is null and ve.estado in ('activo','disponible') and ve.propiedad = 'propio' and (select puede_parados());
grant select on v_cuadrilla_pendientes to authenticated;

create or replace function crear_recorrido(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid; x text; i int := 0;
begin
  if not es_jefe() then raise exception 'El recorrido lo arma el supervisor con los controlistas.'; end if;
  if jsonb_array_length(coalesce(p->'vehiculos', '[]')) = 0 then raise exception 'Elija las unidades del recorrido.'; end if;
  insert into cuadrilla_recorridos (fecha, lugar, integrantes, observacion)
  values (coalesce(nullif(p->>'fecha', '')::date, (now() at time zone 'America/Guayaquil')::date), nullif(trim(p->>'lugar'), ''), nullif(trim(p->>'integrantes'), ''), nullif(trim(p->>'observacion'), ''))
  returning id into v_id;
  for x in select * from jsonb_array_elements_text(p->'vehiculos') loop
    i := i + 1; insert into cuadrilla_recorrido_unidades (recorrido_id, vehiculo_id, orden) values (v_id, x::uuid, i) on conflict do nothing;
  end loop;
  return v_id;
end $$;
create or replace function cerrar_recorrido(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not puede_parados() then raise exception 'Sin permiso.'; end if;
  update cuadrilla_recorridos set estado = 'cerrado' where id = p_id and estado = 'abierto';
end $$;

-- Revisión en sitio. p: { id_local, recorrido_id?, vehiculo_id, fecha_hora?, lugar?, lectura?, combustible?, checklist, llantas, danos, resultado, observacion,
--                         parado: { tipo_id, categoria, repuestos_faltantes } (si no_apta) }
create or replace function registrar_revision_cuadrilla(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r cuadrilla_revisiones; v_veh vehiculos; v_par uuid; v_lect numeric := _num(p->>'lectura');
begin
  if not puede_parados() then raise exception 'La revisión la hace la cuadrilla de controlistas.'; end if;
  select * into r from cuadrilla_revisiones where id_local = nullif(p->>'id_local', '')::uuid;
  if r.id is not null then return jsonb_build_object('id', r.id, 'repetida', true, 'resultado', r.resultado); end if;
  select * into v_veh from vehiculos where id = (p->>'vehiculo_id')::uuid;
  if v_veh.id is null then raise exception 'Elija la unidad.'; end if;
  if p->>'resultado' not in ('lista','observaciones','no_apta') then raise exception 'Elija el resultado de la revisión.'; end if;
  if p->>'resultado' <> 'lista' and coalesce(trim(p->>'observacion'), '') = '' then raise exception 'Escriba qué novedades tiene la unidad.'; end if;
  if v_lect is not null and v_lect < v_veh.lectura_actual then raise exception 'La lectura es menor a la última registrada (%).', v_veh.lectura_actual; end if;
  insert into cuadrilla_revisiones (id_local, recorrido_id, vehiculo_id, fecha_hora, lugar, lectura, combustible, checklist, llantas, danos, resultado, observacion)
  values (nullif(p->>'id_local', '')::uuid, nullif(p->>'recorrido_id', '')::uuid, v_veh.id, coalesce(nullif(p->>'fecha_hora', '')::timestamptz, now()), nullif(trim(p->>'lugar'), ''),
          v_lect, nullif(p->>'combustible', ''), coalesce(p->'checklist', '[]'), coalesce(p->'llantas', '[]'), coalesce(p->'danos', '[]'), p->>'resultado', nullif(trim(p->>'observacion'), ''))
  returning * into r;
  if v_lect is not null and v_lect > v_veh.lectura_actual then update vehiculos set lectura_actual = v_lect, lectura_actual_fecha = r.fecha_hora where id = v_veh.id; end if;
  if r.resultado in ('lista','observaciones') then
    if v_veh.estado = 'activo' and v_veh.conductor_asignado_id is null then update vehiculos set estado = 'disponible' where id = v_veh.id; end if;
  else
    if exists (select 1 from parados where vehiculo_id = v_veh.id and estado = 'parado' and not anulado) then
      select id into v_par from parados where vehiculo_id = v_veh.id and estado = 'parado' and not anulado;
      insert into parados_seguimiento (parado_id, texto, automatico) values (v_par, 'Revisión de cuadrilla: ' || r.observacion, true);
    else
      v_par := guardar_parado(jsonb_build_object('vehiculo_id', v_veh.id, 'tipo_id', coalesce(nullif(p->'parado'->>'tipo_id', ''), (select id::text from parados_tipos where nombre = 'MISCELÁNEA')),
               'categoria', p->'parado'->>'categoria', 'observacion', r.observacion, 'repuestos_faltantes', p->'parado'->>'repuestos_faltantes',
               'fecha_parada', (r.fecha_hora at time zone 'America/Guayaquil')::date, 'turno', case when extract(hour from r.fecha_hora at time zone 'America/Guayaquil') between 6 and 19 then 'dia' else 'noche' end,
               'origen', 'cuadrilla'));
    end if;
    update cuadrilla_revisiones set parado_id = v_par where id = r.id;
  end if;
  return jsonb_build_object('id', r.id, 'resultado', r.resultado, 'parado_id', v_par);
end $$;

create or replace view v_cuadrilla_revisiones as
select r.id, r.recorrido_id, rc.fecha as recorrido_fecha, rc.lugar as recorrido_lugar, r.vehiculo_id, ve.codigo, ve.placa, trim(coalesce(ve.marca, '') || ' ' || coalesce(ve.modelo, '')) as marca,
       ve.estado as estado_vehiculo, ve.conductor_asignado_id is not null as asignada, r.fecha_hora, r.lugar, r.lectura, r.combustible, r.resultado, r.observacion, r.parado_id,
       jsonb_array_length(r.danos) as danos, (select count(*) from jsonb_array_elements(r.checklist) c where c->>'resultado' in ('falta','danado')) as accesorios_novedad,
       u.nombre_completo as revisado_por, r.anulado, r.creado_en
  from cuadrilla_revisiones r join vehiculos ve on ve.id = r.vehiculo_id left join cuadrilla_recorridos rc on rc.id = r.recorrido_id left join usuarios u on u.id = r.creado_por
 where (select puede_parados());
grant select on v_cuadrilla_revisiones to authenticated;

-- ------------------------------------------------- 5. Tablero de atención del día y llamados a taller
alter table ordenes_trabajo add column if not exists locacion text;
alter table ordenes_trabajo add column if not exists programa text;
alter table ordenes_trabajo drop constraint if exists ordenes_trabajo_programa_check;
alter table ordenes_trabajo add constraint ordenes_trabajo_programa_check check (programa is null or programa in ('programado','fuera_programa','unidad_parada'));
alter table ordenes_trabajo add column if not exists prioridad_flota text;
alter table ordenes_trabajo add column if not exists observacion_tablero text;
comment on column ordenes_trabajo.locacion is 'Dónde se atiende la unidad (lista locacion_taller): Distrilógico, soldadura, lavadora, taller externo…';
comment on column ordenes_trabajo.programa is 'programado | fuera_programa | unidad_parada. Vacío = se deduce (preventivo = programado; unidad en parados = unidad parada).';
comment on column ordenes_trabajo.prioridad_flota is 'Prioridad de flota propia (lista prioridad_flota).';

create table if not exists llamados_taller (
  id               uuid primary key default gen_random_uuid(),
  fecha            date not null default ((now() at time zone 'America/Guayaquil')::date),
  vehiculo_id      uuid not null references vehiculos(id),
  descripcion      text,
  llamados         integer not null default 1 check (llamados > 0),
  ultimo_llamado   timestamptz not null default now(),
  estado           text not null default 'pendiente' check (estado in ('pendiente','llego','cancelado')),
  orden_trabajo_id uuid references ordenes_trabajo(id),
  observacion      text,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);
comment on table llamados_taller is 'Unidades llamadas a taller que todavía no llegan (1er llamado, 2do llamado…). Cuando llega y se abre la OT, el llamado se cierra solo.';
do $$ begin perform aplicar_reglas_comunes(); end $$;
alter table llamados_taller enable row level security;
drop policy if exists leer on llamados_taller;
create policy leer on llamados_taller for select to authenticated using ((select rol_actual()) is not null);
grant select on llamados_taller to authenticated;
revoke insert, update, delete on llamados_taller from authenticated;

create or replace function registrar_llamado(p_vehiculo uuid, p_descripcion text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare l llamados_taller;
begin
  if not es_jefe() then raise exception 'Los llamados los registra el supervisor.'; end if;
  select * into l from llamados_taller where vehiculo_id = p_vehiculo and estado = 'pendiente' order by creado_en desc limit 1;
  if l.id is not null then
    update llamados_taller set llamados = llamados + 1, ultimo_llamado = now(), descripcion = coalesce(nullif(trim(p_descripcion), ''), descripcion) where id = l.id returning * into l;
  else
    insert into llamados_taller (vehiculo_id, descripcion) values (p_vehiculo, nullif(trim(p_descripcion), '')) returning * into l;
  end if;
  return jsonb_build_object('id', l.id, 'llamados', l.llamados);
end $$;
create or replace function cerrar_llamado(p_id uuid, p_estado text, p_observacion text default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not es_jefe() then raise exception 'Sin permiso.'; end if;
  if p_estado not in ('llego','cancelado') then raise exception 'Estado no válido.'; end if;
  update llamados_taller set estado = p_estado, observacion = nullif(trim(p_observacion), '') where id = p_id and estado = 'pendiente';
end $$;
-- Al abrir la OT de una unidad llamada, el llamado se cierra.
create or replace function tg_ot_cierra_llamado() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  update llamados_taller set estado = 'llego', orden_trabajo_id = new.id where vehiculo_id = new.vehiculo_id and estado = 'pendiente';
  return null;
end $$;
drop trigger if exists t7_cierra_llamado on ordenes_trabajo;
create trigger t7_cierra_llamado after insert on ordenes_trabajo for each row when (new.vehiculo_id is not null) execute function tg_ot_cierra_llamado();

create or replace function datos_tablero_ot(p_ot uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not es_jefe() then raise exception 'El tablero lo actualiza el supervisor.'; end if;
  update ordenes_trabajo set locacion = case when p ? 'locacion' then nullif(p->>'locacion', '') else locacion end,
         programa = case when p ? 'programa' then nullif(p->>'programa', '') else programa end,
         prioridad_flota = case when p ? 'prioridad_flota' then nullif(p->>'prioridad_flota', '') else prioridad_flota end,
         observacion_tablero = case when p ? 'observacion_tablero' then nullif(trim(p->>'observacion_tablero'), '') else observacion_tablero end
   where id = p_ot;
end $$;

-- Atención del día: OT abiertas ese día o antes y todavía abiertas, o entregadas ese día. Turno: día 06:00–19:59, noche el resto.
create or replace function tablero_dia(p_fecha date default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare f date := coalesce(p_fecha, (now() at time zone 'America/Guayaquil')::date); r jsonb;
begin
  if rol_actual() is null then raise exception 'Sin permiso.'; end if;
  with o as (
    select o.*, ve.codigo, ve.placa, trim(coalesce(ve.marca, '') || ' ' || coalesce(ve.modelo, '')) as marca,
           (o.fecha_apertura at time zone 'America/Guayaquil') as apertura_local,
           exists (select 1 from parados p where p.vehiculo_id = o.vehiculo_id and p.estado = 'parado' and not p.anulado) as parada
      from ordenes_trabajo o left join vehiculos ve on ve.id = o.vehiculo_id
     where not o.anulado and (o.fecha_apertura at time zone 'America/Guayaquil')::date <= f
       and (o.estado <> 'entregado' or (o.fecha_cierre at time zone 'America/Guayaquil')::date = f))
  select jsonb_build_object(
    'fecha', f,
    'filas', coalesce((select jsonb_agg(x order by x.orden_turno, x.ingreso) from (
      select o.id, o.numero, o.codigo, o.placa, o.marca, o.apertura_local as ingreso,
             case when extract(hour from o.apertura_local) between 6 and 19 then 'dia' else 'noche' end as turno,
             case when extract(hour from o.apertura_local) between 6 and 19 then 1 else 2 end as orden_turno,
             (o.apertura_local)::date < f as de_dias_anteriores,
             coalesce(o.programa, case when o.parada then 'unidad_parada' when o.motivo_ingreso = 'preventivo' then 'programado' else 'fuera_programa' end) as programa,
             coalesce(o.locacion, case when exists (select 1 from ot_terceros t where t.orden_trabajo_id = o.id and t.estado = 'en_taller' and not t.anulado) then 'TALLER EXTERNO'
                                       when exists (select 1 from ot_trabajos t where t.orden_trabajo_id = o.id and not t.anulado and t.taller = 'soldadura')
                                        and not exists (select 1 from ot_trabajos t where t.orden_trabajo_id = o.id and not t.anulado and t.taller = 'mecanica') then 'SOLDADURA' else 'DISTRILÓGICO' end) as locacion,
             coalesce(nullif((select string_agg(distinct coalesce(t.intervencion_nombre, ''), ', ') from ot_trabajos t where t.orden_trabajo_id = o.id and not t.anulado and t.estado <> 'no_realizado'), ''),
                      (select string_agg(s.descripcion, ', ') from ot_solicitudes s where s.orden_trabajo_id = o.id and not s.anulado), o.falla_reportada, '') as descripcion,
             (select string_agg(distinct tc.nombres, ', ') from ot_trabajos t join ot_trabajo_tecnicos tt on tt.trabajo_id = t.id and not tt.anulado join tecnicos tc on tc.id = tt.tecnico_id
               where t.orden_trabajo_id = o.id and not t.anulado) as tecnicos,
             case when o.estado = 'entregado' then 'OPERATIVO' when o.parada then 'PARADO' when coalesce(o.locacion, '') = 'UND EN VIAJE' then 'EN VIAJE' else 'EN ATENCIÓN' end as estado_taller,
             o.estado, case when o.estado = 'entregado' then (o.fecha_cierre at time zone 'America/Guayaquil') end as salida, o.fecha_compromiso as compromiso,
             o.observacion_tablero, o.prioridad_flota, o.inmovilizado,
             (select count(*) from ot_trabajos t where t.orden_trabajo_id = o.id and not t.anulado and t.estado = 'terminado') as terminados,
             (select count(*) from ot_trabajos t where t.orden_trabajo_id = o.id and not t.anulado and t.estado <> 'no_realizado') as trabajos
        from o) x), '[]'),
    'llamados', coalesce((select jsonb_agg(x order by x.creado_en) from (select l.id, l.fecha, ve.codigo, l.descripcion, l.llamados, l.ultimo_llamado, l.creado_en
        from llamados_taller l join vehiculos ve on ve.id = l.vehiculo_id where l.estado = 'pendiente') x), '[]'),
    'parados', coalesce((select jsonb_agg(x order by x.tipo_dano, x.fecha_parada) from (select id, codigo, marca, tipo_dano, categoria, fecha_parada, dias_parado, atraso, responsable,
        observacion, repuestos_faltantes, compras_pendientes, pronostico_actual from v_parados where estado = 'parado' and not anulado) x), '[]'),
    'atendidas_hoy', (select count(*) from o where o.estado = 'entregado'),
    'ingresos_hoy', (select count(*) from o where o.apertura_local::date = f),
    'en_atencion', (select count(*) from o where o.estado <> 'entregado'),
    'parados_total', (select count(*) from parados where estado = 'parado' and not anulado),
    'disponibles', (select count(*) from vehiculos where estado = 'disponible'),
    'llamados_pendientes', (select count(*) from llamados_taller where estado = 'pendiente'))
  into r;
  return r;
end $$;

-- ------------------------------------------------- 6. Cartera por pagar
alter table proveedores add column if not exists tipo_contribuyente text not null default 'sociedad';
alter table proveedores drop constraint if exists proveedores_tipo_contribuyente_check;
alter table proveedores add constraint proveedores_tipo_contribuyente_check check (tipo_contribuyente in
  ('sociedad','contribuyente_especial','persona_natural_obligada','persona_natural_no_obligada','rimpe_emprendedor','rimpe_negocio_popular'));
alter table proveedores add column if not exists concepto_retencion text not null default 'bienes';
alter table proveedores drop constraint if exists proveedores_concepto_retencion_check;
alter table proveedores add constraint proveedores_concepto_retencion_check check (concepto_retencion in ('bienes','servicios'));
alter table proveedores add column if not exists dias_credito integer not null default 30 check (dias_credito >= 0);
alter table proveedores add column if not exists criticidad text not null default 'B';
alter table proveedores drop constraint if exists proveedores_criticidad_check;
alter table proveedores add constraint proveedores_criticidad_check check (criticidad in ('A','B','C'));
comment on column proveedores.tipo_contribuyente is 'Tipo de negocio para calcular la retención: sociedad, contribuyente especial, persona natural (obligada o no a llevar contabilidad), RIMPE emprendedor o negocio popular.';
comment on column proveedores.concepto_retencion is 'Lo que normalmente factura: bienes o servicios (define el % de retención).';
comment on column proveedores.dias_credito is 'Días de crédito: la factura vence a la fecha de emisión + estos días.';
comment on column proveedores.criticidad is 'A = crítico (pagar primero), B = normal, C = puede esperar. Se copia a sus facturas.';

create table if not exists retenciones_config (
  id                  uuid primary key default gen_random_uuid(),
  tipo_contribuyente  text not null,
  concepto            text not null check (concepto in ('bienes','servicios')),
  renta_pct           numeric(5,2) not null default 0,
  iva_pct             numeric(5,2) not null default 0,
  creado_en           timestamptz not null default now(),
  creado_por          uuid references usuarios(id),
  actualizado_en      timestamptz,
  actualizado_por     uuid references usuarios(id),
  unique (tipo_contribuyente, concepto)
);
comment on table retenciones_config is 'Porcentajes de retención en la fuente (renta, sobre la base) y de IVA (sobre el IVA) por tipo de proveedor y concepto. VALIDAR CON CONTABILIDAD.';
insert into retenciones_config (tipo_contribuyente, concepto, renta_pct, iva_pct) values
 ('sociedad','bienes',1.75,10), ('sociedad','servicios',2.75,20),
 ('contribuyente_especial','bienes',1.75,0), ('contribuyente_especial','servicios',2.75,0),
 ('persona_natural_obligada','bienes',1.75,30), ('persona_natural_obligada','servicios',2.75,70),
 ('persona_natural_no_obligada','bienes',1.75,30), ('persona_natural_no_obligada','servicios',2.75,70),
 ('rimpe_emprendedor','bienes',1,30), ('rimpe_emprendedor','servicios',1,70),
 ('rimpe_negocio_popular','bienes',0,0), ('rimpe_negocio_popular','servicios',0,0)
on conflict (tipo_contribuyente, concepto) do nothing;

create table if not exists cartera_planes (
  id               uuid primary key default gen_random_uuid(),
  numero           text unique,
  semana_desde     date not null,
  semana_hasta     date not null,
  estado           text not null default 'borrador' check (estado in ('borrador','aprobado')),
  total            numeric(12,2) not null default 0,
  aprobado_por     uuid references usuarios(id),
  aprobado_en      timestamptz,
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
create table if not exists cartera_documentos (
  id                uuid primary key default gen_random_uuid(),
  proveedor_id      uuid not null references proveedores(id),
  origen            text not null check (origen in ('compra','tercero','manual')),
  origen_id         uuid,
  referencia        text,
  numero_factura    text not null,
  clave_acceso      text,
  fecha_emision     date not null,
  subtotal          numeric(12,2) not null,
  iva               numeric(12,2) not null default 0,
  total             numeric(12,2) not null,
  concepto          text not null default 'bienes' check (concepto in ('bienes','servicios')),
  ret_renta_pct     numeric(5,2) not null default 0,
  ret_iva_pct       numeric(5,2) not null default 0,
  ret_renta         numeric(12,2) not null default 0,
  ret_iva           numeric(12,2) not null default 0,
  valor_pagar       numeric(12,2) not null,
  dias_credito      integer not null default 30,
  vencimiento       date not null,
  criticidad        text not null default 'B' check (criticidad in ('A','B','C')),
  estado            text not null default 'pendiente' check (estado in ('pendiente','programada','pagada')),
  fecha_programada  date,
  plan_id           uuid references cartera_planes(id),
  pago_fecha        date,
  pago_referencia   text,
  observacion       text,
  anulado           boolean not null default false,
  anulado_motivo    text,
  anulado_por       uuid references usuarios(id),
  anulado_en        timestamptz,
  creado_en         timestamptz not null default now(),
  creado_por        uuid references usuarios(id),
  actualizado_en    timestamptz,
  actualizado_por   uuid references usuarios(id),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create unique index if not exists cartera_origen on cartera_documentos (origen, origen_id) where origen_id is not null and not anulado;
create index if not exists cartera_venc on cartera_documentos (vencimiento) where not anulado and estado <> 'pagada';
comment on table cartera_documentos is 'Cartera por pagar del taller: facturas de proveedores (de compras y terceros de OT, o manuales con XML), con retención, vencimiento, criticidad y plan de pagos. El pago lo hace otro departamento: aquí se planifica y se registra.';
comment on column cartera_documentos.valor_pagar is 'Total − retención de renta − retención de IVA.';
comment on column cartera_documentos.estado is 'pendiente → programada (en un plan de pagos) → pagada (registrado por el maestro o gerente).';
comment on table cartera_planes is 'Plan de pagos semanal: facturas programadas para pagar en la semana; lo aprueba el maestro o el gerente.';

do $$ begin perform aplicar_reglas_comunes(); end $$;
do $$
declare t text;
begin
  foreach t in array array['retenciones_config','cartera_planes','cartera_documentos'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists leer on %I', t);
    execute format('create policy leer on %I for select to authenticated using ((select tiene_permiso(''cartera'')))', t);
    execute format('grant select on %I to authenticated', t);
    execute format('revoke insert, update, delete on %I from authenticated', t);
  end loop;
end $$;
drop policy if exists escribir on retenciones_config;
create policy escribir on retenciones_config for update to authenticated using ((select es_maestro()));
grant update on retenciones_config to authenticated;

-- Lee subtotal, IVA, total y clave del XML del SRI (o del comprobante autorizado). Devuelve null si no se puede.
create or replace function _xml_factura(p text) returns jsonb
language plpgsql immutable as $$
declare x xml; t text := p; c text;
begin
  if coalesce(trim(p), '') = '' then return null; end if;
  begin
    x := xmlparse(document t);
    if (xpath('//infoTributaria', x))[1] is null then
      c := (xpath('//comprobante/text()', x))[1]::text;
      if c is not null then
        c := replace(replace(replace(replace(c, '&lt;', '<'), '&gt;', '>'), '&quot;', '"'), '&amp;', '&');
        x := xmlparse(document c);
      end if;
    end if;
    return jsonb_build_object('subtotal', ((xpath('//infoFactura/totalSinImpuestos/text()', x))[1])::text::numeric,
                              'total', ((xpath('//infoFactura/importeTotal/text()', x))[1])::text::numeric,
                              'clave', ((xpath('//infoTributaria/claveAcceso/text()', x))[1])::text);
  exception when others then return null;
  end;
end $$;

create or replace function _nuevo_documento_cartera(p_prov uuid, p_origen text, p_origen_id uuid, p_ref text, p_num text, p_fecha date, p_total numeric, p_xml text, p_concepto text default null)
returns void language plpgsql security definer set search_path = public as $$
declare v proveedores; d jsonb := _xml_factura(p_xml); v_sub numeric; v_iva numeric; v_cfg retenciones_config; v_conc text; v_rr numeric; v_ri numeric; v_iva_pct numeric := parametro_num('venta_iva_pct', 15);
begin
  select * into v from proveedores where id = p_prov;
  if v.id is null or p_total is null then return; end if;
  v_sub := coalesce((d->>'subtotal')::numeric, round(p_total / (1 + v_iva_pct / 100), 2));
  v_iva := round(coalesce((d->>'total')::numeric, p_total) - v_sub, 2);
  v_conc := coalesce(p_concepto, v.concepto_retencion);
  select * into v_cfg from retenciones_config where tipo_contribuyente = v.tipo_contribuyente and concepto = v_conc;
  v_rr := round(v_sub * coalesce(v_cfg.renta_pct, 0) / 100, 2);
  v_ri := case when coalesce(parametro_texto('agente_retencion_iva', 'si'), 'si') = 'si' then round(v_iva * coalesce(v_cfg.iva_pct, 0) / 100, 2) else 0 end;
  insert into cartera_documentos (proveedor_id, origen, origen_id, referencia, numero_factura, clave_acceso, fecha_emision, subtotal, iva, total, concepto,
                                  ret_renta_pct, ret_iva_pct, ret_renta, ret_iva, valor_pagar, dias_credito, vencimiento, criticidad)
  values (v.id, p_origen, p_origen_id, p_ref, p_num, d->>'clave', p_fecha, v_sub, v_iva, v_sub + v_iva, v_conc,
          coalesce(v_cfg.renta_pct, 0), case when v_ri > 0 then coalesce(v_cfg.iva_pct, 0) else 0 end, v_rr, v_ri, v_sub + v_iva - v_rr - v_ri,
          v.dias_credito, p_fecha + v.dias_credito, v.criticidad)
  on conflict do nothing;
end $$;

-- Trae a la cartera las facturas registradas en compras y en terceros de OT que todavía no están.
create or replace function sincronizar_cartera() returns integer
language plpgsql security definer set search_path = public as $$
declare n int; r record;
begin
  if not tiene_permiso('cartera') then raise exception 'La cartera es para el maestro y el gerente.'; end if;
  select count(*) into n from cartera_documentos;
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
  return (select count(*) from cartera_documentos) - n;
end $$;

-- Factura manual (con o sin XML). p: { proveedor_id, numero, fecha, total, xml?, concepto?, referencia?, observacion? }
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
  update cartera_documentos set observacion = nullif(trim(p->>'observacion'), '') where id = v_id;
  return v_id;
end $$;

-- Ajustes: criticidad, vencimiento, concepto (recalcula retención), observación.
create or replace function editar_documento_cartera(p_id uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare d cartera_documentos; v proveedores; v_cfg retenciones_config; v_conc text;
begin
  if not tiene_permiso('cartera') then raise exception 'Solo maestro y gerente.'; end if;
  select * into d from cartera_documentos where id = p_id and not anulado for update;
  if d.id is null then raise exception 'Documento no encontrado.'; end if;
  if d.estado = 'pagada' then raise exception 'Ya está pagada.'; end if;
  select * into v from proveedores where id = d.proveedor_id;
  v_conc := coalesce(nullif(p->>'concepto', ''), d.concepto);
  select * into v_cfg from retenciones_config where tipo_contribuyente = v.tipo_contribuyente and concepto = v_conc;
  update cartera_documentos set criticidad = coalesce(nullif(p->>'criticidad', ''), criticidad), vencimiento = coalesce(nullif(p->>'vencimiento', '')::date, vencimiento),
         concepto = v_conc, observacion = case when p ? 'observacion' then nullif(trim(p->>'observacion'), '') else observacion end,
         ret_renta_pct = coalesce(_num(p->>'ret_renta_pct'), case when v_conc <> d.concepto then v_cfg.renta_pct end, ret_renta_pct),
         ret_iva_pct = coalesce(_num(p->>'ret_iva_pct'), case when v_conc <> d.concepto then v_cfg.iva_pct end, ret_iva_pct)
   where id = p_id;
  update cartera_documentos set ret_renta = round(subtotal * ret_renta_pct / 100, 2), ret_iva = round(iva * ret_iva_pct / 100, 2),
         valor_pagar = total - round(subtotal * ret_renta_pct / 100, 2) - round(iva * ret_iva_pct / 100, 2) where id = p_id;
end $$;

-- Programa facturas para una fecha de pago (crea o usa el plan de esa semana).
create or replace function programar_pagos(p_ids uuid[], p_fecha date) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_desde date := p_fecha - (extract(isodow from p_fecha)::int - 1); pl cartera_planes; n int;
begin
  if not tiene_permiso('cartera') then raise exception 'Solo maestro y gerente.'; end if;
  if p_fecha is null then raise exception 'Elija la fecha de pago.'; end if;
  select * into pl from cartera_planes where semana_desde = v_desde and not anulado;
  if pl.id is null then
    insert into cartera_planes (numero, semana_desde, semana_hasta) values (siguiente_numero('PP'), v_desde, v_desde + 6) returning * into pl;
  elsif pl.estado = 'aprobado' then
    update cartera_planes set estado = 'borrador', aprobado_por = null, aprobado_en = null where id = pl.id;
  end if;
  update cartera_documentos set estado = 'programada', fecha_programada = p_fecha, plan_id = pl.id where id = any(p_ids) and not anulado and estado <> 'pagada';
  get diagnostics n = row_count;
  update cartera_planes set total = (select coalesce(sum(valor_pagar), 0) from cartera_documentos where plan_id = pl.id and not anulado) where id = pl.id;
  return jsonb_build_object('plan', pl.numero, 'documentos', n);
end $$;
create or replace function desprogramar_pago(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare d cartera_documentos;
begin
  if not tiene_permiso('cartera') then raise exception 'Solo maestro y gerente.'; end if;
  update cartera_documentos set estado = 'pendiente', fecha_programada = null, plan_id = null where id = p_id and estado = 'programada' returning * into d;
  if d.plan_id is not null or d.id is null then null; end if;
  update cartera_planes pl set total = (select coalesce(sum(valor_pagar), 0) from cartera_documentos where plan_id = pl.id and not anulado)
   where pl.id in (select plan_id from cartera_documentos where id = p_id) or pl.total > 0;
end $$;
create or replace function aprobar_plan_pagos(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not es_gerencia() then raise exception 'El plan de pagos lo aprueba el maestro o el gerente.'; end if;
  update cartera_planes set estado = 'aprobado', aprobado_por = usuario_actual(), aprobado_en = now() where id = p_id and estado = 'borrador' and not anulado;
  if not found then raise exception 'El plan no está en borrador.'; end if;
end $$;
-- El pago lo hace otro departamento: aquí se registra con su referencia.
create or replace function registrar_pago_cartera(p_ids uuid[], p_fecha date, p_referencia text) returns integer
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if not tiene_permiso('cartera') then raise exception 'Solo maestro y gerente.'; end if;
  if coalesce(trim(p_referencia), '') = '' then raise exception 'Escriba la referencia del pago (transferencia, cheque…).'; end if;
  update cartera_documentos set estado = 'pagada', pago_fecha = coalesce(p_fecha, current_date), pago_referencia = trim(p_referencia)
   where id = any(p_ids) and not anulado and estado <> 'pagada';
  get diagnostics n = row_count;
  return n;
end $$;
create or replace function anular_documento_cartera(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not es_gerencia() then raise exception 'Solo maestro y gerente.'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo.'; end if;
  update cartera_documentos set anulado = true, anulado_motivo = trim(p_motivo) where id = p_id and estado <> 'pagada' and not anulado;
  if not found then raise exception 'No se puede anular (pagada o no existe).'; end if;
end $$;

create or replace view v_cartera as
select d.id, d.proveedor_id, p.nombre as proveedor, p.ruc, p.tipo_contribuyente, d.origen, d.referencia, d.numero_factura, d.clave_acceso, d.fecha_emision,
       d.subtotal, d.iva, d.total, d.concepto, d.ret_renta_pct, d.ret_iva_pct, d.ret_renta, d.ret_iva, d.valor_pagar, d.dias_credito, d.vencimiento, d.criticidad,
       d.estado, d.fecha_programada, d.plan_id, pl.numero as plan_numero, pl.estado as plan_estado, d.pago_fecha, d.pago_referencia, d.observacion,
       d.vencimiento - (now() at time zone 'America/Guayaquil')::date as dias_para_vencer,
       case when d.estado = 'pagada' then 'pagada' when d.vencimiento < (now() at time zone 'America/Guayaquil')::date then 'vencida'
            when d.vencimiento <= (now() at time zone 'America/Guayaquil')::date + 7 then 'por_vencer' else 'al_dia' end as situacion,
       d.anulado, d.creado_en
  from cartera_documentos d join proveedores p on p.id = d.proveedor_id left join cartera_planes pl on pl.id = d.plan_id
 where (select tiene_permiso('cartera'));
grant select on v_cartera to authenticated;

create or replace function tablero_cartera() returns jsonb
language sql stable security definer set search_path = public as $$
  with d as (select * from cartera_documentos where not anulado), hoy as (select (now() at time zone 'America/Guayaquil')::date h)
  select case when tiene_permiso('cartera') then jsonb_build_object(
    'por_pagar', (select coalesce(sum(valor_pagar), 0) from d where estado <> 'pagada'),
    'documentos', (select count(*) from d where estado <> 'pagada'),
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

-- El proveedor ve en su portal el estado de pago de sus facturas.
create or replace function portal_cartera() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('numero', numero_factura, 'fecha', fecha_emision, 'total', total, 'retencion', ret_renta + ret_iva, 'a_pagar', valor_pagar,
           'vencimiento', vencimiento, 'estado', estado, 'fecha_programada', fecha_programada, 'pago_fecha', pago_fecha) order by fecha_emision desc), '[]')
    from cartera_documentos where proveedor_id = proveedor_actual() and proveedor_actual() is not null and not anulado
$$;

grant execute on function asignar_lineas_venta(), costo_hora_venta(text), guardar_cotizacion_venta(jsonb), enviar_cotizacion_venta(uuid), aprobar_descuento_venta(uuid, boolean, text),
      responder_cotizacion_venta(uuid, boolean, text), registrar_factura_venta(uuid, text, date, uuid), anular_cotizacion_venta(uuid, text), tablero_ventas(date, date), ve_ventas(),
      guardar_parado(jsonb), seguimiento_parado(uuid, text), liberar_parado(uuid, text, date), anular_parado(uuid, text), ficha_vehiculo(uuid), puede_parados(),
      crear_recorrido(jsonb), cerrar_recorrido(uuid), registrar_revision_cuadrilla(jsonb), registrar_llamado(uuid, text), cerrar_llamado(uuid, text, text), datos_tablero_ot(uuid, jsonb), tablero_dia(date),
      sincronizar_cartera(), registrar_documento_cartera(jsonb), editar_documento_cartera(uuid, jsonb), programar_pagos(uuid[], date), desprogramar_pago(uuid), aprobar_plan_pagos(uuid),
      registrar_pago_cartera(uuid[], date, text), anular_documento_cartera(uuid, text), tablero_cartera(), portal_cartera() to authenticated;
revoke execute on function asignar_lineas_venta(), guardar_cotizacion_venta(jsonb), enviar_cotizacion_venta(uuid), aprobar_descuento_venta(uuid, boolean, text),
       responder_cotizacion_venta(uuid, boolean, text), registrar_factura_venta(uuid, text, date, uuid), anular_cotizacion_venta(uuid, text), tablero_ventas(date, date),
       guardar_parado(jsonb), seguimiento_parado(uuid, text), liberar_parado(uuid, text, date), anular_parado(uuid, text), ficha_vehiculo(uuid),
       crear_recorrido(jsonb), cerrar_recorrido(uuid), registrar_revision_cuadrilla(jsonb), registrar_llamado(uuid, text), cerrar_llamado(uuid, text, text), datos_tablero_ot(uuid, jsonb), tablero_dia(date),
       sincronizar_cartera(), registrar_documento_cartera(jsonb), editar_documento_cartera(uuid, jsonb), programar_pagos(uuid[], date), desprogramar_pago(uuid), aprobar_plan_pagos(uuid),
       registrar_pago_cartera(uuid[], date, text), anular_documento_cartera(uuid, text), tablero_cartera(), portal_cartera(),
       _nuevo_documento_cartera(uuid, text, uuid, text, text, date, numeric, text, text) from public, anon;
