-- =====================================================================================================
-- 117 · Control de baterías por número de serie (decisión del dueño, dic-2026):
--  · Cada batería se identifica por su NÚMERO DE SERIE DE FÁBRICA y tiene su historia: en bodega, instalada
--    en qué carro, retirada (casco) y qué se hizo con ella.
--  · Al despachar una batería en la OT, bodega escribe la serie de la nueva (debe estar registrada en bodega)
--    y RECIBE LA VIEJA (casco): su serie, su estado y su foto. Sin casco no sale la nueva.
--  · El técnico (o bodega o el supervisor) sube la FOTO DE LA BATERÍA INSTALADA donde se vea la serie.
--    La OT no se cierra mientras falte esa foto.
--  · El casco queda en bodega con estado: por decidir, para reclamo de garantía, para recargar, chatarra,
--    o salida (vendida / entregada al proveedor: se anota a quién y por qué).
--  · El kardex no deja sacar una batería a un carro por otro camino (movimientos, rescates): solo desde la OT.
--  Nada se borra: se anula con motivo. Ejecutar una vez en Supabase → SQL Editor. Se puede repetir sin daño.
-- =====================================================================================================

-- ------------------------------------------------- 1. ¿Es batería?
create or replace function es_bateria(p_articulo uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(
    (select categoria = 'bateria' from inventario_visual where articulo_id = p_articulo),
    (select translate(upper(trim(nombre)), 'ÁÉÍÓÚ', 'AEIOU') ~ '^BATERIA' from articulos where id = p_articulo),
    false)
$$;
grant execute on function es_bateria(uuid) to authenticated;
comment on function es_bateria(uuid) is '117: el artículo es una batería (clasificado como batería en la vista visual de Saldo actual, o su nombre empieza con BATERÍA).';

create or replace function _serie_bateria(p text) returns text language sql immutable as $$
  select nullif(regexp_replace(upper(coalesce(p, '')), '[^A-Z0-9]', '', 'g'), '')
$$;

-- ------------------------------------------------- 2. Tablas
create table if not exists baterias (
  id               uuid primary key default gen_random_uuid(),
  serie            text not null,
  articulo_id      uuid references articulos(id),
  estado           text not null default 'bodega' check (estado in ('bodega','instalada','casco','reclamo','recargar','chatarra','salida')),
  vehiculo_id      uuid references vehiculos(id),
  origen           text not null default 'compra' check (origen in ('compra','existente')),
  fecha_ingreso    date not null default ((now() at time zone 'America/Guayaquil')::date),
  instalada_en     timestamptz,
  observacion      text,
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  check (estado <> 'instalada' or vehiculo_id is not null),
  check (not anulado or coalesce(length(trim(anulado_motivo)), 0) > 0)
);
create unique index if not exists baterias_serie_un on baterias (serie) where not anulado;
create index if not exists baterias_veh on baterias (vehiculo_id) where not anulado;
comment on table baterias is '117: cada batería por su número de serie de fábrica: estado (bodega, instalada, casco, reclamo, recargar, chatarra, salida) y en qué carro está.';
comment on column baterias.serie is 'Número de serie de fábrica, en mayúsculas y sin espacios ni guiones.';
comment on column baterias.origen is 'compra = entró nueva a bodega; existente = ya estaba en un carro antes del control (se registró al retirarla o en el inventario inicial).';

create table if not exists baterias_movimientos (
  id               uuid primary key default gen_random_uuid(),
  bateria_id       uuid not null references baterias(id),
  tipo             text not null check (tipo in ('ingreso','inventario','instalacion','retiro','estado')),
  vehiculo_id      uuid references vehiculos(id),
  orden_trabajo_id uuid references ordenes_trabajo(id),
  ot_repuesto_id   uuid references ot_repuestos(id),
  casco_id         uuid references baterias(id),
  estado_antes     text,
  estado_despues   text,
  foto_instalada   text,
  foto_casco       text,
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
create index if not exists baterias_mov_bat on baterias_movimientos (bateria_id, creado_en desc);
create index if not exists baterias_mov_ot on baterias_movimientos (orden_trabajo_id) where not anulado;
create index if not exists baterias_mov_rep on baterias_movimientos (ot_repuesto_id) where not anulado;
comment on table baterias_movimientos is '117: historia de cada batería: ingreso a bodega, inventario inicial, instalación (con el casco retirado y sus fotos), retiro y cambios de estado.';
comment on column baterias_movimientos.foto_instalada is 'Ruta de la foto de la batería instalada en el carro, donde se ve la serie (obligatoria para cerrar la OT).';
comment on column baterias_movimientos.foto_casco is 'Ruta de la foto de la batería vieja (casco) que se recibió en bodega.';

alter table baterias enable row level security;
alter table baterias_movimientos enable row level security;
drop policy if exists baterias_leer on baterias;
create policy baterias_leer on baterias for select using ((select rol_actual()) is not null);
drop policy if exists baterias_mov_leer on baterias_movimientos;
create policy baterias_mov_leer on baterias_movimientos for select using ((select rol_actual()) is not null);
grant select on baterias, baterias_movimientos to authenticated;

drop trigger if exists t0_sin_borrar on baterias;
create trigger t0_sin_borrar before delete on baterias for each row execute function tg_prohibir_borrado();
drop trigger if exists t1_columnas_comunes on baterias;
create trigger t1_columnas_comunes before insert or update on baterias for each row execute function tg_columnas_comunes();
drop trigger if exists t2_anulacion on baterias;
create trigger t2_anulacion before update on baterias for each row execute function tg_anulacion();
drop trigger if exists t9_auditoria on baterias;
create trigger t9_auditoria after insert or update on baterias for each row execute function tg_auditoria();
drop trigger if exists t0_sin_borrar on baterias_movimientos;
create trigger t0_sin_borrar before delete on baterias_movimientos for each row execute function tg_prohibir_borrado();
drop trigger if exists t1_columnas_comunes on baterias_movimientos;
create trigger t1_columnas_comunes before insert or update on baterias_movimientos for each row execute function tg_columnas_comunes();
drop trigger if exists t2_anulacion on baterias_movimientos;
create trigger t2_anulacion before update on baterias_movimientos for each row execute function tg_anulacion();
drop trigger if exists t9_auditoria on baterias_movimientos;
create trigger t9_auditoria after insert or update on baterias_movimientos for each row execute function tg_auditoria();

-- ------------------------------------------------- 3. Registrar baterías nuevas en bodega
create or replace function registrar_baterias(p_articulo uuid, p_series text[], p_observacion text default null) returns int
language plpgsql security definer set search_path = public as $$
declare s text; v_id uuid; n int := 0; v_ya baterias;
begin
  if not (tiene_permiso('bodega') or es_maestro()) then raise exception 'Solo bodega registra baterías.'; end if;
  if not es_bateria(p_articulo) then raise exception 'Ese artículo no es una batería.'; end if;
  if coalesce(array_length(p_series, 1), 0) = 0 then raise exception 'Escriba al menos una serie.'; end if;
  foreach s in array p_series loop
    s := _serie_bateria(s);
    continue when s is null;
    if length(s) < 4 then raise exception 'La serie % es muy corta.', s; end if;
    select * into v_ya from baterias where serie = s and not anulado;
    if v_ya.id is not null then raise exception 'La serie % ya está registrada (estado: %).', s, v_ya.estado; end if;
    insert into baterias (serie, articulo_id, estado, origen, observacion) values (s, p_articulo, 'bodega', 'compra', nullif(trim(p_observacion), ''))
    returning id into v_id;
    insert into baterias_movimientos (bateria_id, tipo, estado_despues, observacion) values (v_id, 'ingreso', 'bodega', nullif(trim(p_observacion), ''));
    n := n + 1;
  end loop;
  if n = 0 then raise exception 'Escriba al menos una serie.'; end if;
  return n;
end $$;
grant execute on function registrar_baterias(uuid, text[], text) to authenticated;

-- Inventario inicial: baterías que ya están puestas en los carros
create or replace function registrar_bateria_instalada(p_serie text, p_vehiculo uuid, p_articulo uuid default null, p_observacion text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare s text := _serie_bateria(p_serie); v_id uuid; v_ya baterias;
begin
  if not (tiene_permiso('bodega') or tiene_permiso('operar_ot') or es_maestro()) then raise exception 'Sin permiso para registrar baterías.'; end if;
  if s is null or length(s) < 4 then raise exception 'Escriba la serie de la batería.'; end if;
  if p_vehiculo is null then raise exception 'Elija el carro.'; end if;
  select * into v_ya from baterias where serie = s and not anulado;
  if v_ya.id is not null then raise exception 'La serie % ya está registrada (estado: %).', s, v_ya.estado; end if;
  insert into baterias (serie, articulo_id, estado, vehiculo_id, origen, instalada_en, observacion)
  values (s, p_articulo, 'instalada', p_vehiculo, 'existente', now(), nullif(trim(p_observacion), '')) returning id into v_id;
  insert into baterias_movimientos (bateria_id, tipo, vehiculo_id, estado_despues, observacion)
  values (v_id, 'inventario', p_vehiculo, 'instalada', coalesce(nullif(trim(p_observacion), ''), 'Inventario inicial: ya estaba en el carro'));
  return v_id;
end $$;
grant execute on function registrar_bateria_instalada(text, uuid, uuid, text) to authenticated;

-- ------------------------------------------------- 4. Despachar una batería en la OT (con el casco)
-- p = los mismos datos de despachar_repuesto + serie_nueva, serie_casco, estado_casco, foto_casco
create or replace function despachar_bateria(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_ot ordenes_trabajo; v_nueva baterias; v_casco baterias; v_res jsonb; v_rep uuid; v_mov uuid;
        s_nueva text := _serie_bateria(p->>'serie_nueva'); s_casco text := _serie_bateria(p->>'serie_casco');
        v_est text := coalesce(nullif(p->>'estado_casco', ''), 'casco');
begin
  if not tiene_permiso('bodega') then raise exception 'Solo bodega despacha baterías.'; end if;
  select * into v_ot from ordenes_trabajo where id = (p->>'orden_trabajo_id')::uuid;
  if v_ot.id is null then raise exception 'OT no encontrada.'; end if;
  if v_ot.vehiculo_id is null then raise exception 'La OT no tiene carro: una batería se despacha a un carro.'; end if;
  if not es_bateria((p->>'articulo_id')::uuid) then raise exception 'Ese artículo no es una batería.'; end if;
  if coalesce((p->>'cantidad')::numeric, 0) <> 1 then raise exception 'Las baterías se despachan de una en una (cada una con su serie y su casco).'; end if;
  -- la nueva
  if s_nueva is null then raise exception 'Escriba la serie de la batería nueva.'; end if;
  select * into v_nueva from baterias where serie = s_nueva and not anulado for update;
  if v_nueva.id is null then raise exception 'La serie % no está registrada en bodega. Regístrela primero en Inventarios → Baterías.', s_nueva; end if;
  if v_nueva.estado <> 'bodega' then raise exception 'La batería % no está en bodega (estado: %).', s_nueva, v_nueva.estado; end if;
  if v_nueva.articulo_id is not null and v_nueva.articulo_id <> (p->>'articulo_id')::uuid then
    raise exception 'La serie % está registrada como otro artículo (%).', s_nueva, (select codigo || ' ' || nombre from articulos where id = v_nueva.articulo_id);
  end if;
  -- el casco (la vieja): obligatorio
  if s_casco is null then raise exception 'Reciba la batería vieja (casco): escriba su serie. Sin casco no sale la nueva.'; end if;
  if s_casco = s_nueva then raise exception 'La serie del casco no puede ser la misma de la nueva.'; end if;
  if coalesce(p->>'foto_casco', '') = '' then raise exception 'Falta la foto del casco (la batería vieja).'; end if;
  if v_est not in ('casco','reclamo','recargar','chatarra') then raise exception 'Estado del casco no válido.'; end if;
  select * into v_casco from baterias where serie = s_casco and not anulado for update;
  if v_casco.id is not null then
    if v_casco.estado = 'instalada' and v_casco.vehiculo_id <> v_ot.vehiculo_id then
      raise exception 'El casco % figura instalado en %: revise la serie.', s_casco, (select codigo from vehiculos where id = v_casco.vehiculo_id);
    end if;
    if v_casco.estado not in ('instalada') then raise exception 'El casco % no figura instalado en un carro (estado: %): revise la serie.', s_casco, v_casco.estado; end if;
  else
    insert into baterias (serie, articulo_id, estado, vehiculo_id, origen, instalada_en, observacion)
    values (s_casco, null, 'instalada', v_ot.vehiculo_id, 'existente', null, 'Registrada al retirarla en la OT ' || v_ot.numero) returning * into v_casco;
  end if;

  -- despacho normal (kardex): el kardex solo deja sacar baterías a un carro por aquí
  perform set_config('taller.bateria', 'si', true);
  v_res := despachar_repuesto(p);
  perform set_config('taller.bateria', '', true);
  v_rep := (v_res->>'id')::uuid;

  update baterias set estado = v_est, vehiculo_id = null where id = v_casco.id;
  insert into baterias_movimientos (bateria_id, tipo, vehiculo_id, orden_trabajo_id, ot_repuesto_id, estado_antes, estado_despues, foto_casco, observacion)
  values (v_casco.id, 'retiro', v_ot.vehiculo_id, v_ot.id, v_rep, 'instalada', v_est, p->>'foto_casco', 'Retirada en la OT ' || v_ot.numero || ' (cambio por ' || s_nueva || ')');
  update baterias set estado = 'instalada', vehiculo_id = v_ot.vehiculo_id, instalada_en = now() where id = v_nueva.id;
  insert into baterias_movimientos (bateria_id, tipo, vehiculo_id, orden_trabajo_id, ot_repuesto_id, casco_id, estado_antes, estado_despues, foto_casco, observacion)
  values (v_nueva.id, 'instalacion', v_ot.vehiculo_id, v_ot.id, v_rep, v_casco.id, 'bodega', 'instalada', p->>'foto_casco', 'Instalada en la OT ' || v_ot.numero || ' (casco ' || s_casco || ')')
  returning id into v_mov;
  return v_res || jsonb_build_object('bateria_movimiento_id', v_mov);
end $$;
grant execute on function despachar_bateria(jsonb) to authenticated;

-- Foto de la batería instalada (la sube el técnico, bodega o el supervisor)
create or replace function foto_bateria_instalada(p_movimiento uuid, p_ruta text) returns void
language plpgsql security definer set search_path = public as $$
declare m baterias_movimientos;
begin
  if not (tiene_permiso('bodega') or tiene_permiso('operar_ot') or rol_actual() in ('tecnico','lider_taller') or es_maestro()) then raise exception 'Sin permiso.'; end if;
  if coalesce(p_ruta, '') = '' then raise exception 'Falta la foto.'; end if;
  select * into m from baterias_movimientos where id = p_movimiento and tipo = 'instalacion' and not anulado;
  if m.id is null then raise exception 'Instalación no encontrada.'; end if;
  update baterias_movimientos set foto_instalada = p_ruta where id = m.id;
end $$;
grant execute on function foto_bateria_instalada(uuid, text) to authenticated;

-- Cambiar el estado de un casco (o volver a bodega una recargada)
create or replace function cambiar_estado_bateria(p_id uuid, p_estado text, p_observacion text) returns void
language plpgsql security definer set search_path = public as $$
declare b baterias;
begin
  if not (tiene_permiso('bodega') or es_maestro()) then raise exception 'Solo bodega cambia el estado de una batería.'; end if;
  select * into b from baterias where id = p_id and not anulado for update;
  if b.id is null then raise exception 'Batería no encontrada.'; end if;
  if b.estado = 'instalada' then raise exception 'Está instalada en un carro: se retira al cambiarla en una OT.'; end if;
  if p_estado not in ('casco','reclamo','recargar','chatarra','salida','bodega') then raise exception 'Estado no válido.'; end if;
  if p_estado = b.estado then raise exception 'Ya está en ese estado.'; end if;
  if p_estado in ('salida','chatarra','bodega') and coalesce(length(trim(p_observacion)), 0) < 5 then
    raise exception 'Escriba el detalle (a quién se entregó, por qué, o la recarga hecha).';
  end if;
  if p_estado = 'bodega' and b.estado <> 'recargar' then raise exception 'A bodega (para usarse otra vez) solo vuelve una batería recargada.'; end if;
  update baterias set estado = p_estado where id = b.id;
  insert into baterias_movimientos (bateria_id, tipo, estado_antes, estado_despues, observacion) values (b.id, 'estado', b.estado, p_estado, nullif(trim(p_observacion), ''));
end $$;
grant execute on function cambiar_estado_bateria(uuid, text, text) to authenticated;

create or replace function anular_bateria(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare b baterias;
begin
  if not (tiene_permiso('bodega') or es_maestro()) then raise exception 'Sin permiso.'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 5 then raise exception 'Escriba el motivo.'; end if;
  select * into b from baterias where id = p_id and not anulado;
  if b.id is null then raise exception 'Batería no encontrada.'; end if;
  if exists (select 1 from baterias_movimientos where bateria_id = b.id and tipo in ('instalacion','retiro') and not anulado) then
    raise exception 'Ya tiene instalaciones o retiros en OT: no se anula (cambie su estado).';
  end if;
  update baterias set anulado = true, anulado_motivo = trim(p_motivo), anulado_por = usuario_actual(), anulado_en = now() where id = b.id;
end $$;
grant execute on function anular_bateria(uuid, text) to authenticated;

-- ------------------------------------------------- 5. Candados
-- 5a. El kardex no deja sacar una batería a un carro por fuera de despachar_bateria
create or replace function tg_kardex_bateria() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if coalesce(new.salida, 0) > 0 and (new.vehiculo_id is not null or coalesce(trim(new.movil), '') <> '')
     and coalesce(current_setting('taller.importando', true), '') = ''
     and coalesce(current_setting('taller.bateria', true), '') <> 'si'
     and coalesce(new.ajuste, '') = ''
     and es_bateria(new.articulo_id) then
    raise exception 'Las baterías salen a un carro solo desde la OT, con el botón "Un repuesto": se escribe su serie y se recibe el casco (la vieja).';
  end if;
  return new;
end $$;
drop trigger if exists t3_kardex_bateria on movimientos_inventario;
create trigger t3_kardex_bateria before insert on movimientos_inventario for each row execute function tg_kardex_bateria();

-- 5b. La línea de una batería no se corrige (cantidad o artículo): se anula o se devuelve
create or replace function tg_repuesto_bateria() returns trigger
language plpgsql security definer set search_path = public as $$
declare m baterias_movimientos;
begin
  select * into m from baterias_movimientos where ot_repuesto_id = new.id and tipo = 'instalacion' and not anulado;
  if m.id is null then return new; end if;
  if not new.anulado and (new.articulo_id <> old.articulo_id or new.cantidad <> old.cantidad) then
    raise exception 'La línea de una batería no se corrige: anúlela o devuélvala y despache otra vez.';
  end if;
  if new.anulado and not old.anulado then perform _deshacer_instalacion_bateria(m.id, 'Línea de repuesto anulada: ' || coalesce(new.anulado_motivo, '')); end if;
  return new;
end $$;

create or replace function _deshacer_instalacion_bateria(p_mov uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare m baterias_movimientos; r baterias_movimientos;
begin
  select * into m from baterias_movimientos where id = p_mov and not anulado;
  if m.id is null then return; end if;
  -- la nueva vuelve a bodega
  update baterias set estado = 'bodega', vehiculo_id = null, instalada_en = null where id = m.bateria_id and estado = 'instalada';
  update baterias_movimientos set anulado = true, anulado_motivo = p_motivo, anulado_por = usuario_actual(), anulado_en = now() where id = m.id;
  insert into baterias_movimientos (bateria_id, tipo, vehiculo_id, orden_trabajo_id, estado_antes, estado_despues, observacion)
  values (m.bateria_id, 'estado', m.vehiculo_id, m.orden_trabajo_id, 'instalada', 'bodega', 'Vuelve a bodega: ' || p_motivo);
  -- el casco vuelve a figurar en el carro (si no se movió después)
  select * into r from baterias_movimientos where ot_repuesto_id = m.ot_repuesto_id and tipo = 'retiro' and not anulado;
  if r.id is not null then
    update baterias set estado = 'instalada', vehiculo_id = r.vehiculo_id where id = r.bateria_id and estado = r.estado_despues;
    update baterias_movimientos set anulado = true, anulado_motivo = p_motivo, anulado_por = usuario_actual(), anulado_en = now() where id = r.id;
  end if;
end $$;
drop trigger if exists t5_repuesto_bateria on ot_repuestos;
create trigger t5_repuesto_bateria before update on ot_repuestos for each row execute function tg_repuesto_bateria();

-- 5c. Devolver la batería a bodega deshace la instalación
create or replace function tg_devolucion_bateria() returns trigger
language plpgsql security definer set search_path = public as $$
declare m baterias_movimientos;
begin
  select * into m from baterias_movimientos where ot_repuesto_id = new.repuesto_id and tipo = 'instalacion' and not anulado;
  if m.id is not null then perform _deshacer_instalacion_bateria(m.id, 'Devuelta a bodega: ' || coalesce(new.motivo, '')); end if;
  return new;
end $$;
drop trigger if exists t5_devolucion_bateria on ot_repuestos_devoluciones;
create trigger t5_devolucion_bateria after insert on ot_repuestos_devoluciones for each row execute function tg_devolucion_bateria();

-- ------------------------------------------------- 6. La OT no se cierra sin la foto de la batería instalada
create or replace function _ot_baterias_pendientes(p_ot uuid) returns int
language sql stable security definer set search_path = public as $$
  select count(*)::int from baterias_movimientos where orden_trabajo_id = p_ot and tipo = 'instalacion' and not anulado and coalesce(foto_instalada, '') = ''
$$;

create or replace function condiciones_cierre_ot(p_ot uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  with o as (select * from ordenes_trabajo where id = p_ot),
  t as (select taller, count(*) filter (where estado in ('pendiente','en_proceso')) as abiertos, count(*) filter (where estado <> 'no_realizado') as hechos
          from ot_trabajos where orden_trabajo_id = p_ot and not anulado group by taller)
  select jsonb_build_array(
    jsonb_build_object('k', 'trabajos', 'n', 'Trabajos terminados o no realizados', 'ok', coalesce((select sum(abiertos) from t), 0) = 0),
    -- 091: lo que reporta el chofer es informativo: no obliga a tener un trabajo para cerrar
    jsonb_build_object('k', 'chofer', 'n', 'Solicitudes del chofer (informativas)', 'aplica', false, 'ok', true),
    jsonb_build_object('k', 'algo', 'n', 'Al menos un trabajo o una inspección', 'ok', exists (select 1 from ot_trabajos where orden_trabajo_id = p_ot and not anulado) or exists (select 1 from ot_inspecciones where orden_trabajo_id = p_ot and not anulado)),
    -- 092: los terceros son informativos: la factura, la OC y las fechas se llenan cuando se pueda
    jsonb_build_object('k', 'terceros', 'n', 'Trabajos de terceros (informativo)', 'aplica', false, 'ok', true),
    -- 100: la revisión de 20 puntos del mecánico reemplaza el control de calidad de mecánica
    jsonb_build_object('k', 'qc_mecanica', 'n', 'Revisión de 20 puntos del mecánico (hay trabajos de mecánica)', 'aplica', _ot_exige_revision(p_ot),
      'ok', not _ot_exige_revision(p_ot) or exists (select 1 from ot_control_calidad where orden_trabajo_id = p_ot and taller = 'mecanica' and resultado = 'aprobado' and not anulado)),
    jsonb_build_object('k', 'qc_soldadura', 'n', 'Control de calidad de soldadura aprobado (hay trabajos de suspensión, frenos o embrague)', 'aplica', _ot_exige_calidad(p_ot, 'soldadura'),
      'ok', not _ot_exige_calidad(p_ot, 'soldadura') or exists (select 1 from ot_control_calidad where orden_trabajo_id = p_ot and taller = 'soldadura' and resultado = 'aprobado' and not anulado)),
    -- 089: el acta de entrega ya no es obligatoria (se puede hacer igual)
    jsonb_build_object('k', 'acta', 'n', 'Acta de entrega (opcional)', 'aplica', false, 'ok', true),
    -- 093: carro rentado = debe tener una cotización de Ventas ligada (o la excepción del maestro o gerente)
    jsonb_build_object('k', 'cotizacion', 'n', 'Cotización de Ventas ligada (carro rentado)', 'aplica', _ot_rentado(p_ot),
      'ok', not _ot_rentado(p_ot) or exists (select 1 from ventas_cotizaciones q where q.orden_trabajo_id = p_ot and not q.anulado and q.estado <> 'rechazada')
            or (select sin_cotizacion_motivo is not null from ordenes_trabajo where id = p_ot)),
    -- 117: cada batería despachada debe tener la foto instalada (con la serie)
    jsonb_build_object('k', 'baterias', 'n', 'Foto de cada batería instalada (con la serie)', 'aplica', exists (select 1 from baterias_movimientos where orden_trabajo_id = p_ot and tipo = 'instalacion' and not anulado),
      'ok', _ot_baterias_pendientes(p_ot) = 0)
  )
$$;

-- ------------------------------------------------- 7. Vistas
drop view if exists v_baterias;
create view v_baterias as
select b.id, b.serie, b.estado, b.origen, b.fecha_ingreso, b.instalada_en, b.observacion, b.creado_en,
       b.articulo_id, a.codigo as articulo_codigo, a.nombre as articulo_nombre,
       b.vehiculo_id, v.codigo as vehiculo_codigo, v.placa as vehiculo_placa,
       (select count(*) from baterias_movimientos m where m.bateria_id = b.id and m.tipo = 'instalacion' and not m.anulado) as instalaciones,
       (select m.orden_trabajo_id from baterias_movimientos m where m.bateria_id = b.id and not m.anulado and m.orden_trabajo_id is not null order by m.creado_en desc limit 1) as ultima_ot_id,
       (select o.numero from baterias_movimientos m join ordenes_trabajo o on o.id = m.orden_trabajo_id where m.bateria_id = b.id and not m.anulado order by m.creado_en desc limit 1) as ultima_ot,
       exists (select 1 from baterias_movimientos m where m.bateria_id = b.id and m.tipo = 'instalacion' and not m.anulado and coalesce(m.foto_instalada, '') = '') as falta_foto
  from baterias b
  left join articulos a on a.id = b.articulo_id
  left join vehiculos v on v.id = b.vehiculo_id
 where not b.anulado and (select rol_actual()) is not null;
grant select on v_baterias to authenticated;

drop view if exists v_baterias_movimientos;
create view v_baterias_movimientos as
select m.id, m.bateria_id, b.serie, m.tipo, m.estado_antes, m.estado_despues, m.foto_instalada, m.foto_casco, m.observacion, m.creado_en, m.anulado, m.anulado_motivo,
       m.vehiculo_id, v.codigo as vehiculo_codigo, m.orden_trabajo_id, o.numero as ot_numero, m.ot_repuesto_id,
       m.casco_id, c.serie as casco_serie, u.nombre_completo as usuario
  from baterias_movimientos m
  join baterias b on b.id = m.bateria_id
  left join vehiculos v on v.id = m.vehiculo_id
  left join ordenes_trabajo o on o.id = m.orden_trabajo_id
  left join baterias c on c.id = m.casco_id
  left join usuarios u on u.id = m.creado_por
 where (select rol_actual()) is not null;
grant select on v_baterias_movimientos to authenticated;

-- Control: saldo del kardex de cada artículo batería vs. baterías con serie en bodega
create or replace function control_baterias() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(x order by x->>'nombre'), '[]'::jsonb) from (
    select jsonb_build_object('articulo_id', s.id, 'codigo', s.codigo, 'nombre', s.nombre, 'saldo', s.saldo,
             'con_serie', (select count(*) from baterias b where b.articulo_id = s.id and b.estado = 'bodega' and not b.anulado)) as x
      from v_saldos_articulo s where es_bateria(s.id) and (coalesce(s.saldo, 0) <> 0 or exists (select 1 from baterias b where b.articulo_id = s.id and not b.anulado))
  ) q
$$;
grant execute on function control_baterias() to authenticated;

select 'Listo 117: control de baterías por serie. Artículos que son batería: ' || (select count(*) from articulos where not anulado and es_bateria(id)) as resultado;
