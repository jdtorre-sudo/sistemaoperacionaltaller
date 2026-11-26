set client_min_messages = warning;
-- =====================================================================
-- 020 · Fase 8 · Actas de entrega y recepción de unidades + llantas
--   - Rol nuevo "controlista" (y permiso extra "actas"): registra la constancia
--     del vehículo cuando el chofer sale libre, reingresa, es contratado, etc.
--   - Motivos nuevos de entrega y recepción.
--   - Firmas guardadas en la base (como el acta de la OT) en una sola llamada,
--     que también funciona desde la cola sin conexión.
--   - Llantas por posición (según la configuración de ejes): en las actas y en
--     la OT (estado al ingreso y novedades con su acción).
--   - Recepción comparada con la última entrega: accesorios perdidos (con valor
--     para descuento al chofer), daños nuevos y llantas que empeoraron.
--     Los daños y llantas pasan como hallazgos a la OT de la unidad (la abre si
--     no hay una abierta). Reporte de descuentos por chofer.
-- Se puede ejecutar más de una vez.
-- =====================================================================

-- ------------------------------------------------- Rol y permiso
alter table usuarios drop constraint if exists usuarios_rol_check;
alter table usuarios add constraint usuarios_rol_check check (rol in ('maestro','supervisor','bodega','tecnico','compras','controlista'));
alter table usuarios drop constraint if exists usuarios_permisos_extra_check;
alter table usuarios add constraint usuarios_permisos_extra_check
  check (permisos_extra <@ array['bodega','aprobar_ajustes','gestion_personal','ver_costos','editar_catalogos','compras','actas']::text[]);
comment on column usuarios.rol is 'maestro | supervisor (asesor de servicios / jefe de patio) | bodega | tecnico | compras | controlista (actas de entrega y recepción).';

create or replace function tiene_permiso(p_permiso text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((
    select u.rol = 'maestro'
        or p_permiso = any(u.permisos_extra)
        or (u.rol = 'supervisor' and p_permiso in ('operar_ot','gestion_personal','actas'))
        or (u.rol = 'bodega' and p_permiso in ('bodega'))
        or (u.rol = 'compras' and p_permiso in ('compras'))
        or (u.rol = 'controlista' and p_permiso in ('actas'))
      from usuarios u where u.id = usuario_actual() and u.activo), false)
$$;

-- Las actas las corrige (anula) quien hace actas.
do $$
declare t text;
begin
  foreach t in array array['actas_recepcion','checklist_recepcion','actas_entrega','checklist_entrega','danos_vehiculo'] loop
    execute format('drop policy if exists modificar on %I', t);
    execute format($p$create policy modificar on %I for update to authenticated using ((select tiene_permiso('operar_ot') or tiene_permiso('actas')))$p$, t);
  end loop;
end $$;

-- ------------------------------------------------- Motivos
alter table actas_recepcion drop constraint if exists actas_recepcion_motivo_check;
alter table actas_recepcion add constraint actas_recepcion_motivo_check check (motivo in
  ('salida_libre','fin_relacion','cambio_unidad','ingreso_taller','siniestro','otro','cambio_conductor','vacaciones_permiso'));
alter table actas_entrega drop constraint if exists actas_entrega_motivo_check;
alter table actas_entrega add constraint actas_entrega_motivo_check check (motivo in
  ('reingreso','contratacion','cambio_unidad','salida_taller','reemplazo_temporal','otro','asignacion','cambio_conductor'));

-- ------------------------------------------------- Columnas nuevas
alter table actas_entrega add column if not exists firma_conductor_png text;
alter table actas_entrega add column if not exists firma_responsable_png text;
alter table actas_recepcion add column if not exists firma_conductor_png text;
alter table actas_recepcion add column if not exists firma_responsable_png text;
alter table actas_recepcion add column if not exists acta_entrega_ref_id uuid references actas_entrega(id);
alter table actas_recepcion add column if not exists orden_trabajo_id uuid references ordenes_trabajo(id);
alter table items_checklist add column if not exists valor_reposicion numeric(10,2) check (valor_reposicion is null or valor_reposicion >= 0);
comment on column actas_entrega.firma_conductor_png is 'Firma del chofer (imagen PNG en data URL).';
comment on column actas_entrega.firma_responsable_png is 'Firma de quien entrega por la empresa (imagen PNG en data URL).';
comment on column actas_recepcion.firma_conductor_png is 'Firma del chofer (imagen PNG en data URL).';
comment on column actas_recepcion.firma_responsable_png is 'Firma de quien recibe por la empresa (imagen PNG en data URL).';
comment on column actas_recepcion.acta_entrega_ref_id is 'Última acta de entrega de la unidad con la que se comparó esta recepción.';
comment on column actas_recepcion.orden_trabajo_id is 'OT a la que pasaron los daños y llantas nuevos como hallazgos.';
comment on column items_checklist.valor_reposicion is 'Valor a descontar al chofer si el accesorio falta al recibir la unidad (vacío = sin valor definido).';

-- ------------------------------------------------- Llantas
create table if not exists llantas_registro (
  id               uuid primary key default gen_random_uuid(),
  vehiculo_id      uuid not null references vehiculos(id),
  momento          text not null check (momento in ('acta_entrega','acta_recepcion','ot_ingreso','ot_novedad')),
  acta_entrega_id  uuid references actas_entrega(id),
  acta_recepcion_id uuid references actas_recepcion(id),
  orden_trabajo_id uuid references ordenes_trabajo(id),
  posicion         text not null check (posicion ~ '^(E[0-9]+-(I|D|IE|II|DI|DE)|R[0-9])$'),
  estado           text not null check (estado in ('ok','desgaste','corte','perforada','reventada','presion_baja','falta')),
  labrado_mm       numeric(4,1) check (labrado_mm is null or (labrado_mm >= 0 and labrado_mm <= 40)),
  marca            text,
  serie            text,
  accion           text not null default 'ninguna' check (accion in ('ninguna','cambio','reparacion','rotacion','calibracion')),
  ot_repuesto_id   uuid references ot_repuestos(id),
  observacion      text,
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  check (acta_entrega_id is not null or acta_recepcion_id is not null or orden_trabajo_id is not null),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create index if not exists llantas_registro_veh on llantas_registro (vehiculo_id, posicion, creado_en desc) where not anulado;
create index if not exists llantas_registro_ot on llantas_registro (orden_trabajo_id) where not anulado;
comment on table llantas_registro is 'Estado de cada llanta por posición: en el acta de entrega, en la de recepción, al ingresar a la OT y las novedades de la OT con su acción.';
comment on column llantas_registro.posicion is 'E<eje>-<lado>: I/D (eje simple), IE/II/DI/DE (eje doble: izquierda exterior/interior, derecha interior/exterior). R1, R2 = llanta de emergencia.';
comment on column llantas_registro.estado is 'ok | desgaste | corte (corte o chichón) | perforada | reventada | presion_baja | falta.';
comment on column llantas_registro.serie is 'Número de serie (número de fuego) de la llanta, si se controla.';
comment on column llantas_registro.accion is 'Solo en novedades de la OT: ninguna | cambio | reparacion | rotacion | calibracion.';
comment on column llantas_registro.ot_repuesto_id is 'Si la acción es cambio: el despacho de bodega de la llanta nueva.';

create or replace function gravedad_llanta(p text) returns int
language sql immutable as $$
  select case p when 'ok' then 0 when 'presion_baja' then 1 when 'desgaste' then 2 when 'corte' then 3
                when 'perforada' then 4 when 'reventada' then 5 when 'falta' then 6 else 0 end
$$;
create or replace function nombre_estado_llanta(p text) returns text
language sql immutable as $$
  select case p when 'ok' then 'OK' when 'presion_baja' then 'Presión baja' when 'desgaste' then 'Desgaste' when 'corte' then 'Corte / chichón'
                when 'perforada' then 'Perforada' when 'reventada' then 'Reventada' when 'falta' then 'Falta' else p end
$$;

-- ------------------------------------------------- Novedades atribuibles al chofer
create table if not exists actas_novedades (
  id               uuid primary key default gen_random_uuid(),
  acta_recepcion_id uuid not null references actas_recepcion(id),
  acta_entrega_id  uuid references actas_entrega(id),
  vehiculo_id      uuid not null references vehiculos(id),
  conductor_id     uuid not null references conductores(id),
  tipo             text not null check (tipo in ('accesorio','dano','llanta')),
  item_checklist_id uuid references items_checklist(id),
  posicion         text,
  descripcion      text not null,
  antes            text,
  ahora            text,
  valor            numeric(10,2),
  descuento        text not null default 'no_aplica' check (descuento in ('pendiente','aplicado','justificado','no_aplica')),
  comentario_descuento text,
  resuelto_por     uuid references usuarios(id),
  resuelto_en      timestamptz,
  orden_trabajo_id uuid references ordenes_trabajo(id),
  hallazgo_id      uuid references ot_hallazgos(id),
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
create index if not exists actas_novedades_conductor on actas_novedades (conductor_id, creado_en) where not anulado;
comment on table actas_novedades is 'Diferencias de la recepción frente a la última entrega: accesorios perdidos o dañados (descuento al chofer), daños nuevos y llantas que empeoraron (pasan como hallazgos a la OT).';
comment on column actas_novedades.descuento is 'Accesorios: pendiente → aplicado (se descontó) o justificado (no se descuenta). Daños y llantas: no_aplica.';

do $$ begin perform aplicar_reglas_comunes(); end $$;

-- RLS: lectura para quien hace actas, opera el taller o gestiona personal; escritura solo con funciones.
alter table llantas_registro enable row level security;
alter table actas_novedades enable row level security;
drop policy if exists leer on llantas_registro;
drop policy if exists leer on actas_novedades;
create policy leer on llantas_registro for select to authenticated using ((select rol_actual() is not null));
create policy leer on actas_novedades for select to authenticated using ((select tiene_permiso('actas') or tiene_permiso('operar_ot') or tiene_permiso('gestion_personal')));
grant select on llantas_registro, actas_novedades to authenticated;
revoke insert, update, delete on llantas_registro, actas_novedades from authenticated;

-- ------------------------------------------------- Registro del acta completa (firmas incluidas)
-- p: { id_local, vehiculo_id, conductor_id, fecha_hora, lectura, combustible, motivo, observaciones,
--      checklist: [{item_checklist_id, resultado, observacion}], danos: [{numero_marca, vista, posicion_x, posicion_y, tipo_dano, descripcion}],
--      llantas: [{posicion, estado, labrado_mm, marca, serie, observacion}], firma_conductor, firma_responsable }
-- En la recepción, "danos" son solo los daños NUEVOS (los de la entrega se muestran aparte).
create or replace function registrar_acta_completa(p_tipo text, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_veh vehiculos; v_id uuid; v_num text; v_ref actas_entrega; v_cond conductores; x jsonb; v_ot ordenes_trabajo; v_h uuid;
        v_n_acc int := 0; v_n_dano int := 0; v_n_llanta int := 0; v_total numeric := 0; v_nov record;
        v_fecha timestamptz := coalesce(nullif(p->>'fecha_hora','')::timestamptz, now());
begin
  if p_tipo not in ('recepcion','entrega') then raise exception 'Tipo de acta no válido.'; end if;
  if not (tiene_permiso('actas') or tiene_permiso('operar_ot')) then raise exception 'Su usuario no puede registrar actas.'; end if;
  -- Reintento desde la cola: devuelve lo ya registrado
  if p_tipo = 'recepcion' then
    select id, numero into v_id, v_num from actas_recepcion where id_local = (p->>'id_local')::uuid;
  else
    select id, numero into v_id, v_num from actas_entrega where id_local = (p->>'id_local')::uuid;
  end if;
  if v_id is not null then return jsonb_build_object('acta_id', v_id, 'numero', v_num, 'repetida', true); end if;

  select * into v_veh from vehiculos where id = nullif(p->>'vehiculo_id','')::uuid;
  if v_veh.id is null then raise exception 'Elija la unidad.'; end if;
  select * into v_cond from conductores where id = nullif(p->>'conductor_id','')::uuid;
  if v_cond.id is null then raise exception 'Elija el chofer.'; end if;
  if nullif(p->>'lectura','') is null then raise exception 'Falta el kilometraje (u horómetro).'; end if;
  if (p->>'lectura')::numeric < v_veh.lectura_actual then
    raise exception 'La lectura (%) es menor a la última registrada para % (%).', p->>'lectura', v_veh.codigo, v_veh.lectura_actual;
  end if;
  if coalesce(p->>'combustible','') = '' then raise exception 'Falta el nivel de combustible.'; end if;
  if coalesce(p->>'motivo','') = '' then raise exception 'Falta el motivo.'; end if;
  if coalesce(p->>'firma_conductor','') not like 'data:image/%' or coalesce(p->>'firma_responsable','') not like 'data:image/%' then
    raise exception 'Faltan las firmas del chofer y de la empresa.';
  end if;

  if p_tipo = 'entrega' then
    insert into actas_entrega (numero, id_local, vehiculo_id, conductor_id, entregado_por, fecha_hora, lectura, combustible, motivo, observaciones,
                               estado, firma_conductor_png, firma_responsable_png)
    values (siguiente_numero('AE'), (p->>'id_local')::uuid, v_veh.id, v_cond.id, usuario_actual(), v_fecha, (p->>'lectura')::numeric,
            p->>'combustible', p->>'motivo', nullif(trim(p->>'observaciones'),''), 'firmada', p->>'firma_conductor', p->>'firma_responsable')
    returning id, numero into v_id, v_num;
  else
    -- Se compara con la última entrega firmada de la unidad
    select * into v_ref from actas_entrega where vehiculo_id = v_veh.id and not anulado and estado = 'firmada' and fecha_hora <= v_fecha
     order by fecha_hora desc limit 1;
    insert into actas_recepcion (numero, id_local, vehiculo_id, conductor_id, recibido_por, fecha_hora, lectura, combustible, motivo, observaciones,
                                 estado, firma_conductor_png, firma_responsable_png, acta_entrega_ref_id)
    values (siguiente_numero('AR'), (p->>'id_local')::uuid, v_veh.id, v_cond.id, usuario_actual(), v_fecha, (p->>'lectura')::numeric,
            p->>'combustible', p->>'motivo', nullif(trim(p->>'observaciones'),''), 'firmada', p->>'firma_conductor', p->>'firma_responsable', v_ref.id)
    returning id, numero into v_id, v_num;
  end if;

  for x in select * from jsonb_array_elements(coalesce(p->'checklist','[]'::jsonb)) loop
    continue when coalesce(x->>'resultado','') = '';
    if p_tipo = 'recepcion' then
      insert into checklist_recepcion (acta_recepcion_id, item_checklist_id, resultado, observacion)
      values (v_id, (x->>'item_checklist_id')::uuid, x->>'resultado', nullif(trim(x->>'observacion'),''));
    else
      insert into checklist_entrega (acta_entrega_id, item_checklist_id, resultado, observacion)
      values (v_id, (x->>'item_checklist_id')::uuid, x->>'resultado', nullif(trim(x->>'observacion'),''));
    end if;
  end loop;
  for x in select * from jsonb_array_elements(coalesce(p->'danos','[]'::jsonb)) loop
    insert into danos_vehiculo (vehiculo_id, acta_recepcion_id, acta_entrega_id, numero_marca, vista, posicion_x, posicion_y, tipo_dano, descripcion)
    values (v_veh.id, case when p_tipo = 'recepcion' then v_id end, case when p_tipo = 'entrega' then v_id end,
            (x->>'numero_marca')::int, x->>'vista', (x->>'posicion_x')::numeric, (x->>'posicion_y')::numeric, x->>'tipo_dano', nullif(trim(x->>'descripcion'),''));
  end loop;
  for x in select * from jsonb_array_elements(coalesce(p->'llantas','[]'::jsonb)) loop
    insert into llantas_registro (vehiculo_id, momento, acta_entrega_id, acta_recepcion_id, posicion, estado, labrado_mm, marca, serie, observacion)
    values (v_veh.id, 'acta_' || p_tipo, case when p_tipo = 'entrega' then v_id end, case when p_tipo = 'recepcion' then v_id end,
            x->>'posicion', coalesce(nullif(x->>'estado',''), 'ok'), _num(x->>'labrado_mm'), nullif(upper(trim(x->>'marca')),''),
            nullif(upper(trim(x->>'serie')),''), nullif(trim(x->>'observacion'),''));
  end loop;

  -- Asignación del chofer y lectura de la unidad
  if p_tipo = 'entrega' then
    update vehiculos set conductor_asignado_id = v_cond.id where id = v_veh.id;
  else
    update vehiculos set conductor_asignado_id = null where id = v_veh.id and conductor_asignado_id = v_cond.id;
  end if;
  update vehiculos set lectura_actual = (p->>'lectura')::numeric, lectura_actual_fecha = v_fecha where id = v_veh.id and lectura_actual <= (p->>'lectura')::numeric;

  if p_tipo = 'entrega' then return jsonb_build_object('acta_id', v_id, 'numero', v_num); end if;

  -- ---------- Recepción: novedades frente a la última entrega
  if v_ref.id is not null then
    -- Accesorios: estaban OK al entregar y ahora faltan o están dañados
    insert into actas_novedades (acta_recepcion_id, acta_entrega_id, vehiculo_id, conductor_id, tipo, item_checklist_id, descripcion, antes, ahora, valor, descuento)
    select v_id, v_ref.id, v_veh.id, v_cond.id, 'accesorio', i.id,
           i.nombre || case when r.resultado = 'falta' then ' — falta' else ' — dañado' end || coalesce(': ' || r.observacion, ''),
           'ok', r.resultado, i.valor_reposicion, 'pendiente'
      from checklist_recepcion r join checklist_entrega e on e.item_checklist_id = r.item_checklist_id and e.acta_entrega_id = v_ref.id and e.resultado = 'ok'
      join items_checklist i on i.id = r.item_checklist_id
     where r.acta_recepcion_id = v_id and r.resultado in ('falta','danado');
    -- Llantas que empeoraron o cambiaron de serie
    insert into actas_novedades (acta_recepcion_id, acta_entrega_id, vehiculo_id, conductor_id, tipo, posicion, descripcion, antes, ahora)
    select v_id, v_ref.id, v_veh.id, v_cond.id, 'llanta', n.posicion,
           'Llanta ' || n.posicion || ': ' || case when gravedad_llanta(n.estado) > gravedad_llanta(a.estado)
                then nombre_estado_llanta(a.estado) || ' → ' || nombre_estado_llanta(n.estado)
                else 'cambió la serie ' || a.serie || ' → ' || coalesce(n.serie, '(sin serie)') end
             || coalesce(' (' || n.observacion || ')', ''),
           nombre_estado_llanta(a.estado) || coalesce(' · ' || a.serie, ''), nombre_estado_llanta(n.estado) || coalesce(' · ' || n.serie, '')
      from llantas_registro n join llantas_registro a on a.acta_entrega_id = v_ref.id and a.posicion = n.posicion and not a.anulado
     where n.acta_recepcion_id = v_id and not n.anulado
       and (gravedad_llanta(n.estado) > gravedad_llanta(a.estado) or (a.serie is not null and n.serie is distinct from a.serie));
  end if;
  -- Daños nuevos (los marcados en la recepción)
  insert into actas_novedades (acta_recepcion_id, acta_entrega_id, vehiculo_id, conductor_id, tipo, descripcion, ahora)
  select v_id, v_ref.id, v_veh.id, v_cond.id, 'dano', 'Daño nuevo #' || d.numero_marca || ' (' || d.vista || ', ' || d.tipo_dano || ')' || coalesce(': ' || d.descripcion, ''), d.tipo_dano
    from danos_vehiculo d where d.acta_recepcion_id = v_id and not d.anulado;

  select count(*) filter (where tipo = 'accesorio'), count(*) filter (where tipo = 'dano'), count(*) filter (where tipo = 'llanta'),
         coalesce(sum(valor) filter (where tipo = 'accesorio'), 0)
    into v_n_acc, v_n_dano, v_n_llanta, v_total from actas_novedades where acta_recepcion_id = v_id;

  -- Daños y llantas → hallazgos en la OT de la unidad (se abre si no hay una abierta)
  if v_n_dano + v_n_llanta > 0 then
    select * into v_ot from ordenes_trabajo where vehiculo_id = v_veh.id and estado <> 'entregado' and not anulado order by fecha_apertura desc limit 1;
    if v_ot.id is null then
      insert into ordenes_trabajo (numero, id_local, formato, vehiculo_id, conductor_id, lectura, motivo_ingreso, prioridad, inmovilizado, estado,
                                   fecha_apertura, combustible, centro_costo_id, cliente_id, observaciones_recepcion)
      values (siguiente_numero('OT'), gen_random_uuid(), 'segmentos', v_veh.id, v_cond.id, (p->>'lectura')::numeric, 'correctivo', 'media', false, 'recepcion',
              v_fecha, p->>'combustible', v_veh.centro_costo_id, case when v_veh.propiedad = 'rentado' then v_veh.cliente_id end,
              'Abierta por el acta de recepción ' || v_num || ': novedades del chofer ' || v_cond.nombres || ' ' || v_cond.apellidos || '.')
      returning * into v_ot;
    end if;
    for v_nov in select * from actas_novedades where acta_recepcion_id = v_id and tipo in ('dano','llanta') loop
      insert into ot_hallazgos (orden_trabajo_id, descripcion, taller, estado)
      values (v_ot.id, 'Acta ' || v_num || ' · ' || v_nov.descripcion, case when v_nov.tipo = 'llanta' then 'mecanica' else 'soldadura' end, 'pendiente')
      returning id into v_h;
      update actas_novedades set orden_trabajo_id = v_ot.id, hallazgo_id = v_h where id = v_nov.id;
    end loop;
    update actas_recepcion set orden_trabajo_id = v_ot.id where id = v_id;
  end if;

  return jsonb_build_object('acta_id', v_id, 'numero', v_num, 'referencia', (select numero from actas_entrega where id = v_ref.id),
    'accesorios', v_n_acc, 'danos', v_n_dano, 'llantas', v_n_llanta, 'descuento', v_total, 'ot_numero', v_ot.numero, 'ot_id', v_ot.id);
end $$;

-- Descuentos: el jefe (o quien gestiona personal) marca aplicado o justificado.
create or replace function resolver_descuentos(p_ids uuid[], p_estado text, p_comentario text default null) returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if not (es_jefe() or tiene_permiso('gestion_personal')) then raise exception 'Los descuentos los resuelve el supervisor o el maestro.'; end if;
  if p_estado not in ('pendiente','aplicado','justificado') then raise exception 'Estado no válido.'; end if;
  if p_estado = 'justificado' and coalesce(trim(p_comentario), '') = '' then raise exception 'Escriba por qué no se descuenta.'; end if;
  update actas_novedades set descuento = p_estado, comentario_descuento = nullif(trim(p_comentario), ''),
         resuelto_por = case when p_estado = 'pendiente' then null else usuario_actual() end, resuelto_en = case when p_estado = 'pendiente' then null else now() end
   where id = any(p_ids) and tipo = 'accesorio' and not anulado;
  get diagnostics n = row_count;
  return n;
end $$;

-- Valor a descontar (el jefe puede corregirlo antes de aplicar).
create or replace function corregir_valor_descuento(p_id uuid, p_valor numeric) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not (es_jefe() or tiene_permiso('gestion_personal')) then raise exception 'Solo el supervisor o el maestro.'; end if;
  if p_valor is not null and p_valor < 0 then raise exception 'El valor no puede ser negativo.'; end if;
  update actas_novedades set valor = p_valor where id = p_id and tipo = 'accesorio' and descuento = 'pendiente';
  if not found then raise exception 'Solo se corrige un descuento pendiente.'; end if;
end $$;

-- ------------------------------------------------- Llantas en la OT
-- p_momento: 'ot_ingreso' (reemplaza el estado al ingreso) | 'ot_novedad' (agrega novedades)
-- p_filas: [{posicion, estado, labrado_mm, marca, serie, accion, ot_repuesto_id, observacion}]
create or replace function guardar_llantas_ot(p_ot uuid, p_momento text, p_filas jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare v_ot ordenes_trabajo; x jsonb; n int := 0;
begin
  if not tiene_permiso('operar_ot') then raise exception 'Solo el supervisor registra las llantas de la OT.'; end if;
  if p_momento not in ('ot_ingreso','ot_novedad') then raise exception 'Momento no válido.'; end if;
  select * into v_ot from ordenes_trabajo where id = p_ot;
  if v_ot.id is null or v_ot.anulado or v_ot.estado = 'entregado' then raise exception 'La OT está cerrada o anulada.'; end if;
  if v_ot.vehiculo_id is null then raise exception 'La OT no tiene unidad.'; end if;
  if p_momento = 'ot_ingreso' then
    update llantas_registro set anulado = true, anulado_motivo = 'Reemplazado por un nuevo registro al ingreso'
     where orden_trabajo_id = p_ot and momento = 'ot_ingreso' and not anulado;
  end if;
  for x in select * from jsonb_array_elements(coalesce(p_filas,'[]'::jsonb)) loop
    if p_momento = 'ot_novedad' and coalesce(x->>'accion','ninguna') = 'cambio' and nullif(x->>'ot_repuesto_id','') is not null
       and not exists (select 1 from ot_repuestos where id = (x->>'ot_repuesto_id')::uuid and orden_trabajo_id = p_ot and not anulado) then
      raise exception 'El despacho elegido no es de esta OT.';
    end if;
    insert into llantas_registro (vehiculo_id, momento, orden_trabajo_id, posicion, estado, labrado_mm, marca, serie, accion, ot_repuesto_id, observacion)
    values (v_ot.vehiculo_id, p_momento, p_ot, x->>'posicion', coalesce(nullif(x->>'estado',''),'ok'), _num(x->>'labrado_mm'),
            nullif(upper(trim(x->>'marca')),''), nullif(upper(trim(x->>'serie')),''),
            case when p_momento = 'ot_novedad' then coalesce(nullif(x->>'accion',''),'ninguna') else 'ninguna' end,
            nullif(x->>'ot_repuesto_id','')::uuid, nullif(trim(x->>'observacion'),''));
    n := n + 1;
  end loop;
  return n;
end $$;

create or replace function anular_llanta(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare r llantas_registro;
begin
  select * into r from llantas_registro where id = p_id and not anulado;
  if r.id is null then raise exception 'Registro no encontrado.'; end if;
  if r.orden_trabajo_id is null or not tiene_permiso('operar_ot') then raise exception 'Solo se anulan las llantas de una OT, y las anula el supervisor.'; end if;
  if coalesce(length(trim(p_motivo)),0) < 3 then raise exception 'Escriba el motivo.'; end if;
  update llantas_registro set anulado = true, anulado_motivo = trim(p_motivo) where id = p_id;
end $$;

-- ------------------------------------------------- Vistas
-- Último estado conocido de cada llanta de cada unidad (para precargar actas y OT).
-- Después de un cambio, una reparación o una calibración en la OT, la llanta queda OK.
drop view if exists v_llantas_actual;
create view v_llantas_actual as
select distinct on (l.vehiculo_id, l.posicion) l.vehiculo_id, l.posicion,
       case when l.accion in ('cambio','reparacion','calibracion') then 'ok' else l.estado end as estado,
       l.labrado_mm, l.marca, l.serie, l.momento, l.creado_en as fecha,
       coalesce(ae.numero, ar.numero, o.numero) as documento
  from llantas_registro l
  left join actas_entrega ae on ae.id = l.acta_entrega_id
  left join actas_recepcion ar on ar.id = l.acta_recepcion_id
  left join ordenes_trabajo o on o.id = l.orden_trabajo_id
 where not l.anulado
 order by l.vehiculo_id, l.posicion, l.creado_en desc;
alter view v_llantas_actual set (security_invoker = true);
grant select on v_llantas_actual to authenticated;

drop view if exists v_actas;
create view v_actas with (security_invoker = true) as
select 'recepcion'::text as tipo, a.id, a.numero, a.fecha_hora, a.vehiculo_id, v.codigo, v.placa,
       a.conductor_id, c.nombres || ' ' || c.apellidos as conductor, c.telefono as conductor_telefono,
       a.recibido_por as responsable_id, a.lectura, a.combustible, a.motivo, a.estado, a.anulado, a.anulado_motivo,
       u.nombre_completo as responsable, c.cedula as conductor_cedula, a.observaciones,
       (select count(*) from actas_novedades n where n.acta_recepcion_id = a.id and not n.anulado) as novedades,
       (select coalesce(sum(n.valor), 0) from actas_novedades n where n.acta_recepcion_id = a.id and not n.anulado and n.tipo = 'accesorio' and n.descuento in ('pendiente','aplicado')) as descuento,
       o.numero as ot_numero, a.orden_trabajo_id, ref.numero as referencia
  from actas_recepcion a join vehiculos v on v.id = a.vehiculo_id join conductores c on c.id = a.conductor_id
  left join usuarios u on u.id = a.recibido_por left join ordenes_trabajo o on o.id = a.orden_trabajo_id
  left join actas_entrega ref on ref.id = a.acta_entrega_ref_id
union all
select 'entrega', e.id, e.numero, e.fecha_hora, e.vehiculo_id, v.codigo, v.placa,
       e.conductor_id, c.nombres || ' ' || c.apellidos, c.telefono,
       e.entregado_por, e.lectura, e.combustible, e.motivo, e.estado, e.anulado, e.anulado_motivo,
       u.nombre_completo, c.cedula, e.observaciones, 0, 0, null, null, null
  from actas_entrega e join vehiculos v on v.id = e.vehiculo_id join conductores c on c.id = e.conductor_id
  left join usuarios u on u.id = e.entregado_por;
grant select on v_actas to authenticated;

create or replace view v_actas_novedades as
select n.id, n.tipo, n.descripcion, n.antes, n.ahora, n.valor, n.descuento, n.comentario_descuento, n.resuelto_en, n.posicion, n.anulado,
       a.id as acta_recepcion_id, a.numero as acta_numero, a.fecha_hora, a.motivo, ref.numero as entrega_numero, ref.fecha_hora as entrega_fecha,
       n.vehiculo_id, v.codigo as vehiculo, v.placa, n.conductor_id, c.cedula, c.nombres || ' ' || c.apellidos as conductor,
       i.nombre as accesorio, o.numero as ot_numero, n.orden_trabajo_id, ur.nombre_completo as resuelto_por, uc.nombre_completo as controlista
  from actas_novedades n
  join actas_recepcion a on a.id = n.acta_recepcion_id
  left join actas_entrega ref on ref.id = n.acta_entrega_id
  join vehiculos v on v.id = n.vehiculo_id
  join conductores c on c.id = n.conductor_id
  left join items_checklist i on i.id = n.item_checklist_id
  left join ordenes_trabajo o on o.id = n.orden_trabajo_id
  left join usuarios ur on ur.id = n.resuelto_por
  left join usuarios uc on uc.id = a.recibido_por
 where not a.anulado;
alter view v_actas_novedades set (security_invoker = true);
grant select on v_actas_novedades to authenticated;

-- Al anular una recepción, sus novedades dejan de contar.
create or replace function tg_acta_recepcion_anulada() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.anulado and not old.anulado then
    update actas_novedades set anulado = true, anulado_motivo = 'Acta ' || new.numero || ' anulada: ' || new.anulado_motivo where acta_recepcion_id = new.id and not anulado;
    update llantas_registro set anulado = true, anulado_motivo = 'Acta ' || new.numero || ' anulada' where acta_recepcion_id = new.id and not anulado;
  end if;
  return new;
end $$;
drop trigger if exists t5_anulada on actas_recepcion;
create trigger t5_anulada after update on actas_recepcion for each row execute function tg_acta_recepcion_anulada();
create or replace function tg_acta_entrega_anulada() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.anulado and not old.anulado then
    update llantas_registro set anulado = true, anulado_motivo = 'Acta ' || new.numero || ' anulada' where acta_entrega_id = new.id and not anulado;
  end if;
  return new;
end $$;
drop trigger if exists t5_anulada on actas_entrega;
create trigger t5_anulada after update on actas_entrega for each row execute function tg_acta_entrega_anulada();

-- ------------------------------------------------- Permisos de ejecución
grant execute on function registrar_acta_completa(text, jsonb), resolver_descuentos(uuid[], text, text), corregir_valor_descuento(uuid, numeric),
      guardar_llantas_ot(uuid, text, jsonb), anular_llanta(uuid, text), gravedad_llanta(text), nombre_estado_llanta(text) to authenticated;
revoke execute on function registrar_acta_completa(text, jsonb), resolver_descuentos(uuid[], text, text), corregir_valor_descuento(uuid, numeric),
       guardar_llantas_ot(uuid, text, jsonb), anular_llanta(uuid, text) from public, anon;
