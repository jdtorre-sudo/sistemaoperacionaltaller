-- =====================================================================================================
-- 119 · Baterías: carros de 2 baterías (decisión del dueño, dic-2026).
--  1. POSICIÓN: cada batería instalada dice si es la batería 1 o la 2 del carro (no puede haber dos en la misma
--     posición). La nueva toma la posición del casco que reemplaza. Se ve cuántos días estuvo en uso cada una.
--  2. CAMBIAR EL PAR: en la OT se pueden despachar las 2 baterías en una sola ventana (las 2 nuevas con sus 2 cascos);
--     se guardan juntas: si una falla, no se guarda ninguna.
--  3. CONTROL POR CARRO: cada carro dice cuántas baterías lleva (2 por defecto; el maestro lo cambia) y la pantalla
--     avisa los carros con menos (faltan registrar) o más baterías de las que lleva.
--  Requiere el 117 y el 118. Ejecutar una vez en Supabase → SQL Editor. Se puede repetir sin daño.
-- =====================================================================================================

alter table vehiculos add column if not exists num_baterias smallint not null default 2;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'vehiculos_num_baterias_check') then
    alter table vehiculos add constraint vehiculos_num_baterias_check check (num_baterias between 0 and 4);
  end if;
end $$;
comment on column vehiculos.num_baterias is '119: cuántas baterías lleva el carro (2 por defecto).';

alter table baterias add column if not exists posicion smallint check (posicion between 1 and 4);
alter table baterias add column if not exists retirada_en timestamptz;
alter table baterias_movimientos add column if not exists posicion smallint;
comment on column baterias.posicion is '119: posición en el carro (batería 1 o 2) mientras está instalada.';
comment on column baterias.retirada_en is '119: cuándo se retiró del carro (para saber cuántos días estuvo en uso).';
create unique index if not exists baterias_posicion_un on baterias (vehiculo_id, posicion) where estado = 'instalada' and not anulado and posicion is not null;

-- Cuántas baterías lleva un carro (solo el maestro)
create or replace function fijar_num_baterias(p_vehiculo uuid, p_num int) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not es_maestro() then raise exception 'Solo el maestro cambia cuántas baterías lleva un carro.'; end if;
  if p_num is null or p_num < 0 or p_num > 4 then raise exception 'Escriba de 0 a 4.'; end if;
  update vehiculos set num_baterias = p_num where id = p_vehiculo;
end $$;
grant execute on function fijar_num_baterias(uuid, int) to authenticated;

-- Inventario inicial con posición
drop function if exists registrar_bateria_instalada(text, uuid, uuid, text);
create or replace function registrar_bateria_instalada(p_serie text, p_vehiculo uuid, p_articulo uuid default null, p_observacion text default null, p_posicion int default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare s text := _serie_bateria(p_serie); v_id uuid; v_ya baterias; v_num smallint; v_hay int;
begin
  if not (tiene_permiso('bodega') or tiene_permiso('operar_ot') or es_maestro()) then raise exception 'Sin permiso para registrar baterías.'; end if;
  if s is null or length(s) < 4 then raise exception 'Escriba la serie de la batería.'; end if;
  if p_vehiculo is null then raise exception 'Elija el carro.'; end if;
  select * into v_ya from baterias where serie = s and not anulado;
  if v_ya.id is not null then raise exception 'La serie % ya está registrada (estado: %).', s, v_ya.estado; end if;
  select num_baterias into v_num from vehiculos where id = p_vehiculo;
  select count(*) into v_hay from baterias where vehiculo_id = p_vehiculo and estado = 'instalada' and not anulado;
  if v_hay >= coalesce(v_num, 2) then
    raise exception 'Ese carro lleva % batería(s) y ya tiene % registrada(s). Si cambió una, hágalo en una OT.', coalesce(v_num, 2), v_hay;
  end if;
  if p_posicion is not null and (p_posicion < 1 or p_posicion > greatest(coalesce(v_num, 2), 1)) then raise exception 'Posición no válida.'; end if;
  if p_posicion is not null and exists (select 1 from baterias where vehiculo_id = p_vehiculo and estado = 'instalada' and posicion = p_posicion and not anulado) then
    raise exception 'La posición % de ese carro ya tiene batería.', p_posicion;
  end if;
  insert into baterias (serie, articulo_id, estado, vehiculo_id, origen, instalada_en, observacion, posicion)
  values (s, p_articulo, 'instalada', p_vehiculo, 'existente', null, nullif(trim(p_observacion), ''), p_posicion) returning id into v_id;
  insert into baterias_movimientos (bateria_id, tipo, vehiculo_id, estado_despues, posicion, observacion)
  values (v_id, 'inventario', p_vehiculo, 'instalada', p_posicion, coalesce(nullif(trim(p_observacion), ''), 'Inventario inicial: ya estaba en el carro'));
  return v_id;
end $$;
grant execute on function registrar_bateria_instalada(text, uuid, uuid, text, int) to authenticated;

-- Despacho de una batería con posición (redefinida desde el 117)
create or replace function despachar_bateria(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_ot ordenes_trabajo; v_nueva baterias; v_casco baterias; v_res jsonb; v_rep uuid; v_mov uuid;
        s_nueva text := _serie_bateria(p->>'serie_nueva'); s_casco text := _serie_bateria(p->>'serie_casco');
        v_est text := coalesce(nullif(p->>'estado_casco', ''), 'casco');
        v_pos smallint := nullif(p->>'posicion', '')::smallint; v_num smallint;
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

  -- 119: posición (1 o 2): la que se eligió o la que tenía el casco
  v_pos := coalesce(v_pos, v_casco.posicion);
  select num_baterias into v_num from vehiculos where id = v_ot.vehiculo_id;
  if v_pos is not null and (v_pos < 1 or v_pos > greatest(coalesce(v_num, 2), 1)) then
    raise exception 'Posición % no válida: el carro lleva % batería(s).', v_pos, coalesce(v_num, 2);
  end if;
  if v_pos is not null and exists (select 1 from baterias where vehiculo_id = v_ot.vehiculo_id and estado = 'instalada' and posicion = v_pos and not anulado and id <> v_casco.id) then
    raise exception 'En la posición % del carro figura otra batería (%): el casco debe ser esa.', v_pos,
      (select serie from baterias where vehiculo_id = v_ot.vehiculo_id and estado = 'instalada' and posicion = v_pos and not anulado and id <> v_casco.id limit 1);
  end if;

  -- despacho normal (kardex): el kardex solo deja sacar baterías a un carro por aquí
  perform set_config('taller.bateria', 'si', true);
  v_res := despachar_repuesto(p);
  perform set_config('taller.bateria', '', true);
  v_rep := (v_res->>'id')::uuid;

  update baterias set estado = v_est, vehiculo_id = null, posicion = null, retirada_en = now() where id = v_casco.id;
  insert into baterias_movimientos (bateria_id, tipo, vehiculo_id, orden_trabajo_id, ot_repuesto_id, estado_antes, estado_despues, foto_casco, posicion, observacion)
  values (v_casco.id, 'retiro', v_ot.vehiculo_id, v_ot.id, v_rep, 'instalada', v_est, p->>'foto_casco', v_pos, 'Retirada en la OT ' || v_ot.numero || ' (cambio por ' || s_nueva || ')');
  update baterias set estado = 'instalada', vehiculo_id = v_ot.vehiculo_id, instalada_en = now(), retirada_en = null, posicion = v_pos where id = v_nueva.id;
  insert into baterias_movimientos (bateria_id, tipo, vehiculo_id, orden_trabajo_id, ot_repuesto_id, casco_id, estado_antes, estado_despues, foto_casco, posicion, observacion)
  values (v_nueva.id, 'instalacion', v_ot.vehiculo_id, v_ot.id, v_rep, v_casco.id, 'bodega', 'instalada', p->>'foto_casco', v_pos, 'Instalada en la OT ' || v_ot.numero || ' (casco ' || s_casco || ')')
  returning id into v_mov;
  return v_res || jsonb_build_object('bateria_movimiento_id', v_mov);
end $$;
grant execute on function despachar_bateria(jsonb) to authenticated;

-- Despachar el par (o varias) en una sola vez: p = datos comunes + "pares": [{serie_nueva, serie_casco, estado_casco, foto_casco, posicion}, …]
create or replace function despachar_baterias(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare x jsonb; v_out jsonb := '[]'::jsonb; v_n int := jsonb_array_length(coalesce(p->'pares', '[]'::jsonb)); v_pos int[] := '{}'; v_r jsonb;
begin
  if v_n = 0 then raise exception 'Agregue al menos una batería.'; end if;
  for x in select * from jsonb_array_elements(p->'pares') loop
    if nullif(x->>'posicion', '') is not null then
      if (x->>'posicion')::int = any(v_pos) then raise exception 'Las dos baterías no pueden ir en la misma posición.'; end if;
      v_pos := v_pos || (x->>'posicion')::int;
    end if;
  end loop;
  if (select count(distinct _serie_bateria(e->>'serie_nueva')) from jsonb_array_elements(p->'pares') e) < v_n then raise exception 'Repitió la serie de una batería nueva.'; end if;
  if (select count(distinct _serie_bateria(e->>'serie_casco')) from jsonb_array_elements(p->'pares') e) < v_n then raise exception 'Repitió la serie de un casco.'; end if;
  for x in select * from jsonb_array_elements(p->'pares') loop
    v_r := despachar_bateria((p - 'pares') || x || jsonb_build_object('cantidad', 1));
    v_out := v_out || jsonb_build_array(v_r);
  end loop;
  return jsonb_build_object('lineas', v_out, 'saldo', v_r->'saldo');
end $$;
grant execute on function despachar_baterias(jsonb) to authenticated;

-- Anular o devolver: la nueva vuelve a bodega sin posición; el casco vuelve a su posición en el carro
create or replace function _deshacer_instalacion_bateria(p_mov uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare m baterias_movimientos; r baterias_movimientos;
begin
  select * into m from baterias_movimientos where id = p_mov and not anulado;
  if m.id is null then return; end if;
  update baterias set estado = 'bodega', vehiculo_id = null, instalada_en = null, posicion = null where id = m.bateria_id and estado = 'instalada';
  update baterias_movimientos set anulado = true, anulado_motivo = p_motivo, anulado_por = usuario_actual(), anulado_en = now() where id = m.id;
  insert into baterias_movimientos (bateria_id, tipo, vehiculo_id, orden_trabajo_id, estado_antes, estado_despues, observacion)
  values (m.bateria_id, 'estado', m.vehiculo_id, m.orden_trabajo_id, 'instalada', 'bodega', 'Vuelve a bodega: ' || p_motivo);
  select * into r from baterias_movimientos where ot_repuesto_id = m.ot_repuesto_id and tipo = 'retiro' and not anulado;
  if r.id is not null then
    update baterias set estado = 'instalada', vehiculo_id = r.vehiculo_id, posicion = r.posicion, retirada_en = null where id = r.bateria_id and estado = r.estado_despues;
    update baterias_movimientos set anulado = true, anulado_motivo = p_motivo, anulado_por = usuario_actual(), anulado_en = now() where id = r.id;
  end if;
end $$;

-- Vistas (columnas nuevas al final)
drop view if exists v_baterias;
create view v_baterias as
select b.id, b.serie, b.estado, b.origen, b.fecha_ingreso, b.instalada_en, b.observacion, b.creado_en,
       b.articulo_id, a.codigo as articulo_codigo, a.nombre as articulo_nombre,
       b.vehiculo_id, v.codigo as vehiculo_codigo, v.placa as vehiculo_placa,
       (select count(*) from baterias_movimientos m where m.bateria_id = b.id and m.tipo = 'instalacion' and not m.anulado) as instalaciones,
       (select m.orden_trabajo_id from baterias_movimientos m where m.bateria_id = b.id and not m.anulado and m.orden_trabajo_id is not null order by m.creado_en desc limit 1) as ultima_ot_id,
       (select o.numero from baterias_movimientos m join ordenes_trabajo o on o.id = m.orden_trabajo_id where m.bateria_id = b.id and not m.anulado order by m.creado_en desc limit 1) as ultima_ot,
       exists (select 1 from baterias_movimientos m where m.bateria_id = b.id and m.tipo = 'instalacion' and not m.anulado and coalesce(m.foto_instalada, '') = '') as falta_foto,
       exists (select 1 from baterias_movimientos m where m.tipo = 'instalacion' and not m.anulado and (
                 (m.bateria_id = b.id and coalesce(m.foto_instalada, '') <> '' and m.rev_instalada is null)
              or (m.casco_id = b.id and coalesce(m.foto_casco, '') <> '' and m.rev_casco is null))) as por_revisar,
       exists (select 1 from baterias_movimientos m where m.tipo = 'instalacion' and not m.anulado and (
                 (m.bateria_id = b.id and m.rev_instalada = 'no_coincide') or (m.casco_id = b.id and m.rev_casco = 'no_coincide'))) as no_coincide,
       b.posicion, b.retirada_en,
       case when b.instalada_en is not null then (coalesce(b.retirada_en, now())::date - b.instalada_en::date) end as dias_uso
  from baterias b
  left join articulos a on a.id = b.articulo_id
  left join vehiculos v on v.id = b.vehiculo_id
 where not b.anulado and (select rol_actual()) is not null;
grant select on v_baterias to authenticated;

-- Control por carro: cuántas lleva vs. cuántas tiene registradas (sin dados de baja ni vendidos)
create or replace function control_baterias_vehiculos() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(x order by x->>'codigo'), '[]'::jsonb) from (
    select jsonb_build_object('vehiculo_id', v.id, 'codigo', v.codigo, 'placa', v.placa, 'estado', v.estado, 'lleva', v.num_baterias,
             'registradas', (select count(*) from baterias b where b.vehiculo_id = v.id and b.estado = 'instalada' and not b.anulado),
             'series', (select coalesce(jsonb_agg(jsonb_build_object('serie', b.serie, 'posicion', b.posicion) order by b.posicion nulls last, b.serie), '[]'::jsonb)
                          from baterias b where b.vehiculo_id = v.id and b.estado = 'instalada' and not b.anulado)) as x
      from vehiculos v
     where coalesce(v.estado, '') not in ('baja','vendido') and (select rol_actual()) is not null
  ) q
$$;
grant execute on function control_baterias_vehiculos() to authenticated;

select 'Listo 119: baterías por posición, cambio del par y control por carro. Carros con baterías registradas: ' ||
  (select count(distinct vehiculo_id) from baterias where estado = 'instalada' and not anulado) as resultado;
