-- 100: mejoras de la OT (tanda del 23-dic-2026). Ejecutar en Supabase → SQL Editor, después del 099. Se puede correr más de una vez.
--  1. OT de unidad PARADA: la lista de OT trae «unidad_parada» (se pinta en rojo y tiene su apartado «Parados»).
--  2. Revisión de 20 puntos del mecánico: reemplaza el control de calidad de mecánica. La hace el mecánico
--     (encendido, niveles, luces, suspensión, frenos, accesorios, testigos, asientos, cabina). Cada punto: bien / mal / no aplica.
--     Lo que está «mal» queda como hallazgo de la OT. Se exige para cerrar una OT con unidad que tuvo trabajos de mecánica.
--  3. Llanta despachada desde la OT: guarda la marca y la serie (como en la novedad de llanta manual).
--  4. Fecha (día programado) para cada trabajo de la OT: para unidades paradas que se arreglan día a día.
--  5. OT de reparación de repuestos para stock (sin unidad, ej. baterías) y el bodeguero registra en la OT lo que entra a bodega.
--  6. (Pantalla) Tiempo de los trabajos sumado y novedad al pasar el estándar: no cambia la base (usa los imprevistos de siempre).
-- No cambia ni borra datos existentes.

do $$ begin
  if not exists (select 1 from pg_class where relname = 'v_trabajos_por_tecnico') then
    raise exception 'Falta correr primero 099_mcp_asistentes.sql. Córralo y vuelva a correr este 100.';
  end if;
end $$;

-- ------------------------------------------------- 1. Unidad parada en la lista de OT
create or replace function _ot_unidad_parada(p_ot uuid, p_vehiculo uuid, p_abierta boolean, p_programa text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(p_programa = 'unidad_parada', false)
      or exists (select 1 from parados p where not p.anulado
                   and (p.orden_trabajo_id = p_ot or (p_abierta and p.vehiculo_id = p_vehiculo and p.estado = 'parado')))
$$;
grant execute on function _ot_unidad_parada(uuid, uuid, boolean, text) to authenticated;
comment on function _ot_unidad_parada(uuid, uuid, boolean, text) is 'La OT es de una unidad parada: viene marcada «unidad parada», tiene un registro de parada ligado, o (si está abierta) la unidad tiene una parada abierta.';

do $$
declare d text := pg_get_viewdef('v_ot_lista');
begin
  if d not like '%unidad_parada%' then
    if d not like '%AS es_montacargas%' then raise exception 'v_ot_lista no tiene la forma esperada (falta es_montacargas).'; end if;
    d := replace(d, 'AS es_montacargas', 'AS es_montacargas, _ot_unidad_parada(o.id, o.vehiculo_id, o.estado <> ''entregado'' and not o.anulado, o.programa) AS unidad_parada');
    execute 'create or replace view v_ot_lista with (security_invoker = true) as ' || d;
  end if;
end $$;
grant select on v_ot_lista to authenticated;

-- ------------------------------------------------- 2. Revisión de 20 puntos del mecánico
-- Los 20 puntos van en Maestros → Listas → checklist de control de calidad (mecánica); «descripción» = grupo.
update listas_valores set activo = false
 where lista = 'checklist_calidad' and taller = 'mecanica' and descripcion is null and activo
   and lower(valor) in ('prueba de ruta realizada', 'sin fugas (aceite, aire, refrigerante)', 'torque de ruedas verificado', 'sin testigos encendidos en tablero');
insert into listas_valores (lista, valor, descripcion, taller, orden)
select 'checklist_calidad', v, g, 'mecanica', o from (values
  ('Arranque y encendido del motor', 'Encendido', 1), ('Motor sin ruidos ni humo anormal', 'Encendido', 2),
  ('Aceite de motor', 'Niveles de líquidos', 3), ('Refrigerante', 'Niveles de líquidos', 4), ('Líquido de frenos / embrague', 'Niveles de líquidos', 5),
  ('Líquido de dirección / hidráulico', 'Niveles de líquidos', 6), ('Sin fugas visibles', 'Niveles de líquidos', 7),
  ('Luces delanteras (altas y bajas)', 'Luces', 8), ('Direccionales y parqueo', 'Luces', 9), ('Luces de freno y retro', 'Luces', 10),
  ('Amortiguadores, muelles y bolsas de aire', 'Suspensión', 11), ('Dirección y terminales sin juego', 'Suspensión', 12),
  ('Freno de servicio (prueba)', 'Frenos', 13), ('Freno de parqueo', 'Frenos', 14), ('Presión de aire / pedal de freno', 'Frenos', 15),
  ('Pito, plumas y espejos', 'Accesorios', 16), ('Extintor, triángulos y herramientas', 'Accesorios', 17),
  ('Testigos del tablero sin alertas', 'Testigos de tablero', 18), ('Asientos y cinturones', 'Asientos', 19),
  ('Cabina: puertas, vidrios y limpieza', 'Cabina', 20)) x(v, g, o)
on conflict do nothing;

-- p: {orden_trabajo_id, items:[{item, grupo, estado: bien|mal|na, obs}], observacion}
create or replace function registrar_revision_mecanico(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_ot uuid := (p->>'orden_trabajo_id')::uuid; v_items jsonb := coalesce(p->'items', '[]'::jsonb);
        v_lista text[]; x jsonb; v_id uuid; n_mal int := 0; v_tec text; v_hall int := 0;
begin
  if not ot_abierta(v_ot) then raise exception 'La OT está cerrada o anulada: ya no se modifica.'; end if;
  if not (tecnico_actual() is not null or es_jefe() or tiene_permiso('operar_ot') or taller_lider() = 'mecanica') then
    raise exception 'La revisión de 20 puntos la hace el mecánico (o el supervisor).';
  end if;
  if not exists (select 1 from ot_trabajos where orden_trabajo_id = v_ot and not anulado and taller = 'mecanica' and estado <> 'no_realizado') then
    raise exception 'La OT no tiene trabajos de mecánica para revisar.';
  end if;
  if exists (select 1 from ot_trabajos where orden_trabajo_id = v_ot and not anulado and taller = 'mecanica' and estado in ('pendiente','en_proceso')) then
    raise exception 'Hay trabajos de mecánica pendientes o en proceso: termínelos antes de la revisión final.';
  end if;
  select array_agg(lower(valor)) into v_lista from listas_valores where lista = 'checklist_calidad' and taller = 'mecanica' and activo;
  if exists (select 1 from unnest(coalesce(v_lista, '{}')) l
              where not exists (select 1 from jsonb_array_elements(v_items) i where lower(i->>'item') = l and i->>'estado' in ('bien','mal','na'))) then
    raise exception 'Faltan puntos por revisar: marque cada uno como bien, mal o no aplica.';
  end if;
  for x in select * from jsonb_array_elements(v_items) loop
    if x->>'estado' not in ('bien','mal','na') then raise exception 'Punto «%»: marque bien, mal o no aplica.', x->>'item'; end if;
    if x->>'estado' = 'mal' then
      n_mal := n_mal + 1;
      if coalesce(trim(x->>'obs'), '') = '' then raise exception 'Punto «%» está mal: escriba qué se encontró.', x->>'item'; end if;
    end if;
  end loop;
  -- Una nueva revisión reemplaza la anterior
  update ot_control_calidad set anulado = true, anulado_motivo = 'Reemplazada por una nueva revisión'
   where orden_trabajo_id = v_ot and taller = 'mecanica' and not anulado;
  insert into ot_control_calidad (orden_trabajo_id, taller, resultado, items, observacion)
  values (v_ot, 'mecanica', 'aprobado', v_items,
          concat_ws(' · ', case when n_mal > 0 then n_mal || ' punto(s) con novedad (quedan como hallazgos)' else 'Todo bien' end, nullif(trim(p->>'observacion'), '')))
  returning id into v_id;
  -- Lo que está mal queda como hallazgo pendiente de la OT
  v_tec := coalesce((select nombres from tecnicos where id = tecnico_actual()), (select nombre_completo from usuarios where id = usuario_actual()), '');
  for x in select * from jsonb_array_elements(v_items) where value->>'estado' = 'mal' loop
    if not exists (select 1 from ot_hallazgos where orden_trabajo_id = v_ot and not anulado and estado = 'pendiente'
                     and descripcion = 'Revisión final: ' || (x->>'item') || ' — ' || trim(x->>'obs')) then
      insert into ot_hallazgos (orden_trabajo_id, descripcion, taller, comentario)
      values (v_ot, 'Revisión final: ' || (x->>'item') || ' — ' || trim(x->>'obs'), 'mecanica', 'Encontrado en la revisión de 20 puntos por ' || v_tec);
      v_hall := v_hall + 1;
    end if;
  end loop;
  return jsonb_build_object('id', v_id, 'con_novedad', n_mal, 'hallazgos', v_hall);
end $$;
grant execute on function registrar_revision_mecanico(jsonb) to authenticated;
comment on function registrar_revision_mecanico(jsonb) is '100: revisión de 20 puntos del mecánico (reemplaza el control de calidad de mecánica). Lo que está mal queda como hallazgo pendiente.';

create or replace function _ot_exige_revision(p_ot uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from ordenes_trabajo o where o.id = p_ot and o.vehiculo_id is not null)
     and exists (select 1 from ot_trabajos where orden_trabajo_id = p_ot and not anulado and taller = 'mecanica' and estado <> 'no_realizado')
$$;
grant execute on function _ot_exige_revision(uuid) to authenticated;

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
            or (select sin_cotizacion_motivo is not null from ordenes_trabajo where id = p_ot))
  )
$$;

-- ------------------------------------------------- 3. Marca y serie de la llanta despachada
alter table ot_repuestos add column if not exists llanta_marca text;
alter table ot_repuestos add column if not exists llanta_serie text;
comment on column ot_repuestos.llanta_marca is '100: marca de la llanta despachada a la OT.';
comment on column ot_repuestos.llanta_serie is '100: serie de la llanta despachada a la OT.';

create or replace function datos_llanta_repuesto(p_id uuid, p_marca text, p_serie text) returns void
language plpgsql security definer set search_path = public as $$
declare r ot_repuestos;
begin
  select * into r from ot_repuestos where id = p_id and not anulado;
  if r.id is null then raise exception 'Línea de repuesto no encontrada.'; end if;
  if not (tiene_permiso('bodega') or tiene_permiso('operar_ot')) then raise exception 'Solo bodega o el supervisor registran los datos de la llanta.'; end if;
  if not ot_abierta(r.orden_trabajo_id) then raise exception 'La OT está cerrada o anulada: ya no se modifica.'; end if;
  update ot_repuestos set llanta_marca = nullif(upper(trim(p_marca)), ''), llanta_serie = nullif(upper(trim(p_serie)), '') where id = p_id;
end $$;
grant execute on function datos_llanta_repuesto(uuid, text, text) to authenticated;

do $$
declare d text := pg_get_viewdef('v_ot_repuestos');
begin
  if d not like '%llanta_marca%' then
    if d not like '%END AS costo_total%' then raise exception 'v_ot_repuestos no tiene la forma esperada (falta costo_total).'; end if;
    d := replace(d, 'END AS costo_total', 'END AS costo_total, r.llanta_marca, r.llanta_serie');
    execute 'create or replace view v_ot_repuestos as ' || d;
  end if;
end $$;
grant select on v_ot_repuestos to authenticated;

-- ------------------------------------------------- 4. Fecha programada de cada trabajo
alter table ot_trabajos add column if not exists fecha_programada date;
comment on column ot_trabajos.fecha_programada is '100: día en que se programa (o se hizo) el trabajo; útil en unidades paradas que se arreglan día a día.';
do $$
declare d text := pg_get_viewdef('v_ot_trabajos');
begin
  if d not like '%fecha_programada%' then
    if d not like '%AS hallazgo_descripcion%' then raise exception 'v_ot_trabajos no tiene la forma esperada.'; end if;
    d := replace(d, 'AS hallazgo_descripcion', 'AS hallazgo_descripcion, t.fecha_programada');
    execute 'create or replace view v_ot_trabajos with (security_invoker = true) as ' || d;
  end if;
end $$;
grant select on v_ot_trabajos to authenticated;

-- ------------------------------------------------- 5. OT de reparación de repuestos para stock (sin unidad)
alter table ordenes_trabajo drop constraint if exists ordenes_trabajo_motivo_ingreso_check;
alter table ordenes_trabajo add constraint ordenes_trabajo_motivo_ingreso_check
  check (motivo_ingreso in ('preventivo','correctivo','siniestro','llantas','fabricacion','renovado','inspeccion','rescate','reparacion_stock'));
alter table ordenes_trabajo drop constraint if exists ordenes_trabajo_vehiculo_check;
alter table ordenes_trabajo add constraint ordenes_trabajo_vehiculo_check
  check (vehiculo_id is not null or motivo_ingreso in ('fabricacion','reparacion_stock'));
CREATE OR REPLACE FUNCTION public.abrir_ot(p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
  elsif v_tipo not in ('fabricacion', 'reparacion_stock') then
    raise exception 'Elija el vehículo. Solo una OT de fabricación o de reparación de repuestos para stock puede ir sin vehículo.';
  end if;
  if v_tipo in ('fabricacion', 'reparacion_stock') and coalesce(trim(p->>'fabricacion_descripcion'), '') = '' and v_veh.id is null then
    raise exception '%', case v_tipo when 'fabricacion' then 'Describa qué se fabrica (ej. 5 portallantas).' else 'Describa qué se repara (ej. 4 baterías).' end;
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
  -- 073: solicitudes de flota (SID) que llegan con esta OT
  if jsonb_typeof(p->'sid_turnos') = 'array' and jsonb_array_length(p->'sid_turnos') > 0 then
    perform _sid_ligar_ot(v_ot.id, (select array_agg(x::uuid) from jsonb_array_elements_text(p->'sid_turnos') x));
  end if;
  return jsonb_build_object('ot_id', v_ot.id, 'ot_numero', v_ot.numero);
end $function$;

CREATE OR REPLACE FUNCTION public.cambiar_tipo_ot(p_ot uuid, p_tipo text, p_motivo text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_ot ordenes_trabajo; v_nombres constant jsonb := '{"preventivo":"Preventivo","correctivo":"Correctivo","siniestro":"Golpe / siniestro","llantas":"Llantas","fabricacion":"Fabricación","renovado":"Renovado","inspeccion":"Inspección","reparacion_stock":"Reparación para stock"}';
begin
  if rol_actual() not in ('supervisor', 'gerente', 'maestro') then raise exception 'Solo el supervisor o el maestro cambian el tipo de la OT.'; end if;
  select * into v_ot from ordenes_trabajo where id = p_ot;
  if v_ot.id is null then raise exception 'OT no encontrada.'; end if;
  if not ot_abierta(p_ot) then raise exception 'La OT está cerrada o anulada: ya no se puede modificar.'; end if;
  if coalesce(trim(p_motivo), '') = '' then raise exception 'Escriba el motivo del cambio.'; end if;
  if v_nombres->>p_tipo is null then raise exception 'Tipo de OT no válido.'; end if;
  if p_tipo = v_ot.motivo_ingreso then raise exception 'La OT ya es de ese tipo.'; end if;
  if p_tipo in ('fabricacion', 'reparacion_stock') or v_ot.motivo_ingreso in ('fabricacion', 'reparacion_stock') then
    raise exception 'Una OT de fabricación o de reparación para stock (sin unidad) no se cambia a otro tipo ni al revés: anule y abra una nueva.';
  end if;
  update ordenes_trabajo set motivo_ingreso = p_tipo where id = p_ot;
  insert into historial_estados_ot (orden_trabajo_id, estado_anterior, estado_nuevo, usuario_id, comentario)
  values (p_ot, v_ot.estado, v_ot.estado, usuario_actual(),
          'Tipo cambiado: ' || (v_nombres->>v_ot.motivo_ingreso) || ' → ' || (v_nombres->>p_tipo) || '. Motivo: ' || trim(p_motivo));
end $function$;

-- El bodeguero registra en la OT lo reparado (o fabricado) que entra a bodega: es una entrada del kardex ligada a la OT.
-- p: {orden_trabajo_id, articulo_id, cantidad, fecha?, observacion?}
create or replace function ingresar_reparado_ot(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_ot ordenes_trabajo; v_art articulos; v_c numeric := (p->>'cantidad')::numeric; v_id uuid;
begin
  if not tiene_permiso('bodega') then raise exception 'Lo que entra a bodega lo registra el bodeguero.'; end if;
  select * into v_ot from ordenes_trabajo where id = (p->>'orden_trabajo_id')::uuid;
  if v_ot.id is null or v_ot.anulado then raise exception 'OT no encontrada o anulada.'; end if;
  if v_ot.motivo_ingreso not in ('fabricacion', 'reparacion_stock') then raise exception 'Solo las OT de reparación o fabricación para stock ingresan a bodega.'; end if;
  select * into v_art from articulos where id = (p->>'articulo_id')::uuid;
  if v_art.id is null then raise exception 'Elija el artículo que entra a bodega.'; end if;
  if v_c is null or v_c <= 0 then raise exception 'La cantidad debe ser mayor a 0.'; end if;
  insert into movimientos_inventario (fecha, articulo_id, entrada, salida, orden_trabajo_id, ot_referencia, observacion, origen)
  values (coalesce(nullif(p->>'fecha', '')::date, (now() at time zone 'America/Guayaquil')::date), v_art.id, v_c, 0, v_ot.id, v_ot.numero,
          'Reparado en taller (' || v_ot.numero || ')' || coalesce(' · ' || nullif(trim(p->>'observacion'), ''), ''), 'manual')
  returning id into v_id;
  return jsonb_build_object('id', v_id);
end $$;
grant execute on function ingresar_reparado_ot(jsonb) to authenticated;
comment on function ingresar_reparado_ot(jsonb) is '100: entrada al kardex de lo reparado o fabricado en una OT sin unidad (la registra bodega desde la OT). Se anula como cualquier movimiento manual del kardex.';

notify pgrst, 'reload schema';
select 'Listo 100: OT de unidades paradas, revisión de 20 puntos, marca de llanta, fecha por trabajo y OT de reparación para stock.' as resultado;
