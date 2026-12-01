-- =====================================================================
-- 040 · Recepción unificada: el asesor registra en la recepción lo que dice el chofer y los hallazgos.
-- Los hallazgos ya no se aprueban: quedan "por atender" hasta que se registra su trabajo (o se descartan).
-- El técnico asignado (y el líder de taller) también puede anotar hallazgos cuando revisa la unidad.
-- (Después de 039.) Se puede correr más de una vez.
-- =====================================================================

comment on column ot_hallazgos.estado is 'pendiente = por atender | aprobado = atendido (tiene trabajo con origen hallazgo) | descartado. Ya no hay aprobación previa.';

-- Abrir la OT: además de la solicitud del chofer, acepta los hallazgos de la recepción. p.hallazgos: [{descripcion, taller}]
create or replace function abrir_ot(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_ot ordenes_trabajo; v_veh vehiculos; v_abierta text; v_tipo text := coalesce(p->>'motivo_ingreso','correctivo');
        v_item jsonb; v_dano jsonb; v_sol jsonb; n int := 0;
begin
  if not tiene_permiso('operar_ot') then raise exception 'Su usuario no puede abrir órdenes de trabajo.'; end if;
  select * into v_ot from ordenes_trabajo where id_local = (p->>'id_local')::uuid;
  if found then return jsonb_build_object('ot_id', v_ot.id, 'ot_numero', v_ot.numero); end if;
  if nullif(p->>'vehiculo_id','') is not null then
    select * into v_veh from vehiculos where id = (p->>'vehiculo_id')::uuid;
    if not found then raise exception 'Vehículo no encontrado.'; end if;
    if p->>'lectura' is null then raise exception 'Falta el kilometraje (u horómetro) de ingreso.'; end if;
    if (p->>'lectura')::numeric < v_veh.lectura_actual then
      raise exception 'La lectura (%) es menor a la última registrada para % (%).', p->>'lectura', v_veh.codigo, v_veh.lectura_actual;
    end if;
    select numero into v_abierta from ordenes_trabajo where vehiculo_id = v_veh.id and estado <> 'entregado' and not anulado limit 1;
    if v_abierta is not null then
      raise exception 'El vehículo % ya tiene la orden % abierta. Ciérrela o anúlela antes de abrir otra.', v_veh.codigo, v_abierta;
    end if;
  elsif v_tipo <> 'fabricacion' then
    raise exception 'Elija el vehículo. Solo una OT de fabricación para stock puede ir sin vehículo.';
  end if;
  if v_tipo = 'fabricacion' and coalesce(trim(p->>'fabricacion_descripcion'), '') = '' and v_veh.id is null then
    raise exception 'Describa qué se fabrica (ej. 5 portallantas).';
  end if;

  insert into ordenes_trabajo (numero, id_local, formato, vehiculo_id, conductor_id, lectura, motivo_ingreso, falla_reportada,
         prioridad, inmovilizado, estado, jefe_taller_id, fecha_apertura, combustible, fabricacion_descripcion, fabricacion_cantidad,
         centro_costo_id, cliente_id, observaciones_recepcion)
  values (siguiente_numero('OT'), (p->>'id_local')::uuid, 'segmentos', v_veh.id, nullif(p->>'conductor_id','')::uuid,
          (p->>'lectura')::numeric, v_tipo, p->>'falla_reportada', coalesce(p->>'prioridad','media'),
          coalesce((p->>'inmovilizado')::boolean, false), 'recepcion',
          case when rol_actual() = 'supervisor' then usuario_actual() end,
          coalesce((p->>'fecha_hora')::timestamptz, now()), nullif(p->>'combustible',''),
          nullif(p->>'fabricacion_descripcion',''), nullif(p->>'fabricacion_cantidad','')::int,
          v_veh.centro_costo_id, case when v_veh.propiedad = 'rentado' then v_veh.cliente_id end, nullif(p->>'observaciones','') )
  returning * into v_ot;

  for v_item in select * from jsonb_array_elements(coalesce(p->'checklist','[]'::jsonb)) loop
    if v_item->>'resultado' is not null then
      insert into ot_checklist (orden_trabajo_id, item_checklist_id, resultado, observacion)
      values (v_ot.id, (v_item->>'item_checklist_id')::uuid, v_item->>'resultado', v_item->>'observacion');
    end if;
  end loop;
  for v_dano in select * from jsonb_array_elements(coalesce(p->'danos','[]'::jsonb)) loop
    insert into danos_vehiculo (vehiculo_id, orden_trabajo_id, numero_marca, vista, posicion_x, posicion_y, tipo_dano, descripcion)
    values (v_veh.id, v_ot.id, (v_dano->>'numero_marca')::int, v_dano->>'vista', (v_dano->>'posicion_x')::numeric,
            (v_dano->>'posicion_y')::numeric, v_dano->>'tipo_dano', v_dano->>'descripcion');
  end loop;
  for v_sol in select * from jsonb_array_elements(coalesce(p->'solicitudes','[]'::jsonb)) loop
    if coalesce(trim(v_sol->>'descripcion'),'') <> '' then
      n := n + 1;
      insert into ot_solicitudes (orden_trabajo_id, numero_linea, descripcion, taller_sugerido)
      values (v_ot.id, n, trim(v_sol->>'descripcion'), coalesce(v_sol->>'taller_sugerido','mecanica'));
    end if;
  end loop;
  -- Hallazgos que el asesor ve al recibir la unidad (sin aprobación)
  for v_sol in select * from jsonb_array_elements(coalesce(p->'hallazgos','[]'::jsonb)) loop
    if coalesce(trim(v_sol->>'descripcion'),'') <> '' then
      insert into ot_hallazgos (orden_trabajo_id, descripcion, taller)
      values (v_ot.id, trim(v_sol->>'descripcion'), coalesce(v_sol->>'taller','mecanica'));
    end if;
  end loop;
  insert into historial_estados_ot (orden_trabajo_id, estado_anterior, estado_nuevo, fecha_hora, usuario_id, comentario)
  values (v_ot.id, null, 'recepcion', v_ot.fecha_apertura, usuario_actual(), 'Ingreso al taller');
  if v_veh.id is not null then
    update vehiculos set lectura_actual = v_ot.lectura, lectura_actual_fecha = v_ot.fecha_apertura,
           conductor_asignado_id = coalesce(conductor_asignado_id, v_ot.conductor_id)
     where id = v_veh.id and lectura_actual <= v_ot.lectura;
  end if;
  return jsonb_build_object('ot_id', v_ot.id, 'ot_numero', v_ot.numero);
end $$;

-- Anotar un hallazgo: quien opera la OT, el técnico asignado a la OT o el líder de taller.
create or replace function registrar_hallazgo_ot(p_ot uuid, p_descripcion text, p_taller text default 'mecanica') returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if not (tiene_permiso('operar_ot') or asignado_a_ot(p_ot) or rol_actual() = 'lider_taller') then
    raise exception 'Los hallazgos los anotan el asesor, el líder de taller o el técnico asignado a la OT.';
  end if;
  if not ot_abierta(p_ot) then raise exception 'La OT está cerrada o anulada.'; end if;
  if coalesce(length(trim(p_descripcion)), 0) < 3 then raise exception 'Describa el hallazgo.'; end if;
  if p_taller not in ('mecanica','soldadura') then raise exception 'Taller no válido.'; end if;
  insert into ot_hallazgos (orden_trabajo_id, descripcion, taller) values (p_ot, trim(p_descripcion), p_taller) returning id into v_id;
  return v_id;
end $$;
revoke all on function registrar_hallazgo_ot(uuid, text, text) from public, anon;
grant execute on function registrar_hallazgo_ot(uuid, text, text) to authenticated;
notify pgrst, 'reload schema';
