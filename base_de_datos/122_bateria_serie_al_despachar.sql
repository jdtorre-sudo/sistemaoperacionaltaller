-- =====================================================================================================
-- 122 · Baterías: la serie de la NUEVA se escribe al despacharla en la OT (pedido del dueño, dic-2026).
--  · Antes la serie tenía que estar registrada antes en Inventarios → Baterías; si no, no se podía despachar.
--  · Ahora bodega escribe la serie al despachar: si ya estaba registrada en bodega se usa esa; si no existe,
--    se registra en ese momento (queda con su historia: «Registrada al despacharla en la OT …»).
--  · Transición: la serie de la VIEJA (casco) ya no es obligatoria. Si se deja vacía, se toma la batería
--    registrada en esa posición del carro; si el carro no tiene ninguna registrada, el casco queda como
--    «sin serie» (SINSERIE-…) para poder seguirlo en bodega. La foto del casco también es opcional (si no hay foto, no se revisa el casco).
--  · Si la serie ya está instalada en otro carro o es de otro artículo, no deja (como antes).
--  Ejecutar después del 117 (o del 117 completo). Se puede repetir sin daño.
-- =====================================================================================================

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
  -- 122: si la serie no está registrada, se registra aquí mismo (entra a bodega y sale en este despacho)
  if v_nueva.id is null then
    if length(s_nueva) < 4 then raise exception 'La serie % es muy corta: revísela.', s_nueva; end if;
    insert into baterias (serie, articulo_id, estado, origen, observacion)
    values (s_nueva, (p->>'articulo_id')::uuid, 'bodega', 'compra', 'Registrada al despacharla en la OT ' || v_ot.numero) returning * into v_nueva;
    insert into baterias_movimientos (bateria_id, tipo, estado_despues, orden_trabajo_id, observacion)
    values (v_nueva.id, 'ingreso', 'bodega', v_ot.id, 'Serie escrita al despachar en la OT ' || v_ot.numero);
  end if;
  if v_nueva.estado <> 'bodega' then raise exception 'La batería % no está en bodega (estado: %).', s_nueva, v_nueva.estado; end if;
  if v_nueva.articulo_id is not null and v_nueva.articulo_id <> (p->>'articulo_id')::uuid then
    raise exception 'La serie % está registrada como otro artículo (%).', s_nueva, (select codigo || ' ' || nombre from articulos where id = v_nueva.articulo_id);
  end if;
  -- el casco (la vieja): la serie es opcional (122, transición); la foto sigue obligatoria
  if s_casco is null and v_pos is not null then
    select serie into s_casco from baterias where vehiculo_id = v_ot.vehiculo_id and estado = 'instalada' and posicion = v_pos and not anulado limit 1;
  end if;
  if s_casco is null then
    s_casco := 'SINSERIE' || regexp_replace(upper(coalesce(v_ot.numero, '')), '[^A-Z0-9]', '', 'g') || 'P' || coalesce(v_pos::text, '0');
    while exists (select 1 from baterias where serie = s_casco and not anulado) loop
      s_casco := s_casco || 'X';
    end loop;
  end if;
  if s_casco = s_nueva then raise exception 'La serie del casco no puede ser la misma de la nueva.'; end if;
  if v_est not in ('casco','reclamo','recargar','chatarra') then raise exception 'Estado del casco no válido.'; end if;
  select * into v_casco from baterias where serie = s_casco and not anulado for update;
  if v_casco.id is not null then
    if v_casco.estado = 'instalada' and v_casco.vehiculo_id <> v_ot.vehiculo_id then
      raise exception 'El casco % figura instalado en %: revise la serie.', s_casco, (select codigo from vehiculos where id = v_casco.vehiculo_id);
    end if;
    if v_casco.estado not in ('instalada') then raise exception 'El casco % no figura instalado en un carro (estado: %): revise la serie.', s_casco, v_casco.estado; end if;
  else
    insert into baterias (serie, articulo_id, estado, vehiculo_id, origen, instalada_en, observacion)
    values (s_casco, null, 'instalada', v_ot.vehiculo_id, 'existente', null,
            case when s_casco like 'SINSERIE%' then 'Casco sin serie (no se escribió) retirado en la OT ' || v_ot.numero else 'Registrada al retirarla en la OT ' || v_ot.numero end) returning * into v_casco;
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

-- Para cerrar la OT: la revisión del casco solo se pide si se subió su foto
create or replace function _ot_baterias_pendientes(p_ot uuid) returns int
language sql stable security definer set search_path = public as $$
  select count(*)::int from baterias_movimientos where orden_trabajo_id = p_ot and tipo = 'instalacion' and not anulado
     and (coalesce(foto_instalada, '') = '' or rev_instalada is distinct from 'coincide'
          or (coalesce(foto_casco, '') <> '' and rev_casco is distinct from 'coincide'))
$$;

-- El par: la serie del casco puede venir vacía; solo se revisa que no se repita la que sí se escribió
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
  if (select count(distinct _serie_bateria(e->>'serie_casco')) <> count(_serie_bateria(e->>'serie_casco')) from jsonb_array_elements(p->'pares') e) then raise exception 'Repitió la serie de un casco.'; end if;
  for x in select * from jsonb_array_elements(p->'pares') loop
    v_r := despachar_bateria((p - 'pares') || x || jsonb_build_object('cantidad', 1));
    v_out := v_out || jsonb_build_array(v_r);
  end loop;
  return jsonb_build_object('lineas', v_out, 'saldo', v_r->'saldo');
end $$;
grant execute on function despachar_baterias(jsonb) to authenticated;

notify pgrst, 'reload schema';
select 'Listo 122: la serie de la nueva se escribe al despachar y la del casco y su foto son opcionales.' as resultado;
