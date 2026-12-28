-- Prueba 061: montacargas (asignación, checklist 360, tablero), margen en la línea libre y comisiones. Antes: reiniciar_bd.sh (con 061).
\set ON_ERROR_STOP 1
select id as mc from vehiculos where codigo = 'MC002' \gset

-- ---------- Asignación
set role authenticated; set request.jwt.claim.sub = '61616161-6161-6161-6161-616161616161';  -- operador sin equipo
do $$ begin perform registrar_inspeccion_mc(jsonb_build_object('vehiculo_id', (select id from vehiculos where codigo = 'MC002'), 'horometro', 100, 'items', '[]'::jsonb));
  raise exception 'debió fallar'; exception when others then assert sqlerrm like '%no está asignado a usted%', sqlerrm; end $$;
do $$ begin perform asignar_operador_mc((select id from vehiculos where codigo = 'MC002'), '61616161-6161-6161-6161-616161616161');
  raise exception 'debió fallar'; exception when others then assert sqlerrm like 'Solo el supervisor de montacarguistas%', sqlerrm; end $$;
do $$ begin perform tablero_montacargas(); raise exception 'debió fallar'; exception when others then assert sqlerrm like '%es para supervisores%', sqlerrm; end $$;
set request.jwt.claim.sub = '62626262-6262-6262-6262-626262626262';  -- supervisora de montacarguistas
do $$ begin perform asignar_operador_mc((select id from vehiculos where codigo = 'DC001'), '61616161-6161-6161-6161-616161616161');
  raise exception 'debió fallar'; exception when others then assert sqlerrm like '%no es un montacargas%', sqlerrm; end $$;
do $$ begin perform asignar_operador_mc((select id from vehiculos where codigo = 'MC002'), '22222222-2222-2222-2222-222222222222');
  raise exception 'debió fallar'; exception when others then assert sqlerrm like '%Operador de montacargas%', sqlerrm; end $$;
select asignar_operador_mc(:'mc', '61616161-6161-6161-6161-616161616161', 'Turno mañana');
do $$ begin perform asignar_operador_mc((select id from vehiculos where codigo = 'MC002'), '61616161-6161-6161-6161-616161616161');
  raise exception 'debió fallar'; exception when others then assert sqlerrm like '%ya está asignado%', sqlerrm; end $$;

-- ---------- Checklist 360
set request.jwt.claim.sub = '61616161-6161-6161-6161-616161616161';  -- operador
do $$ begin assert jsonb_array_length(mis_montacargas()) = 1, 'el operador ve su equipo'; end $$;
-- Falta un punto
do $$ begin perform registrar_inspeccion_mc(jsonb_build_object('vehiculo_id', (select id from vehiculos where codigo = 'MC002'), 'horometro', 100,
    'items', (select jsonb_agg(jsonb_build_object('item_id', id, 'estado', 'bien')) from mc_checklist_items where activo and orden > 1)));
  raise exception 'debió fallar'; exception when others then assert sqlerrm like 'Falta revisar%', sqlerrm; end $$;
-- Falla sin explicar
do $$ begin perform registrar_inspeccion_mc(jsonb_build_object('vehiculo_id', (select id from vehiculos where codigo = 'MC002'), 'horometro', 100,
    'items', (select jsonb_agg(jsonb_build_object('item_id', id, 'estado', case when orden = 2 then 'falla' else 'bien' end)) from mc_checklist_items where activo)));
  raise exception 'debió fallar'; exception when others then assert sqlerrm like 'Explique la falla%', sqlerrm; end $$;
-- Todo bien: apto 100
do $$ declare r jsonb; begin
  r := registrar_inspeccion_mc(jsonb_build_object('vehiculo_id', (select id from vehiculos where codigo = 'MC002'), 'horometro', 8500, 'turno', 'Mañana',
    'items', (select jsonb_agg(jsonb_build_object('item_id', id, 'estado', 'bien')) from mc_checklist_items where activo)));
  assert r->>'resultado' = 'apto' and (r->>'calificacion')::numeric = 100, r::text;
end $$;
-- Horómetro menor: no
do $$ begin perform registrar_inspeccion_mc(jsonb_build_object('vehiculo_id', (select id from vehiculos where codigo = 'MC002'), 'horometro', 8400,
    'items', (select jsonb_agg(jsonb_build_object('item_id', id, 'estado', 'bien')) from mc_checklist_items where activo)));
  raise exception 'debió fallar'; exception when others then assert sqlerrm like '%menor que el de la última%', sqlerrm; end $$;
-- Freno de servicio falla (crítico) + espejos con observación + extintor no aplica → NO APTO
do $$ declare r jsonb; v_max numeric; v_pts numeric; begin
  r := registrar_inspeccion_mc(jsonb_build_object('vehiculo_id', (select id from vehiculos where codigo = 'MC002'), 'horometro', 8508.5,
    'items', (select jsonb_agg(jsonb_build_object('item_id', id,
       'estado', case descripcion when 'Freno de servicio' then 'falla' when 'Espejos' then 'observacion' when 'Extintor cargado y vigente' then 'na' else 'bien' end,
       'comentario', case descripcion when 'Freno de servicio' then 'Pedal se va al fondo' when 'Espejos' then 'Espejo derecho flojo' end)) from mc_checklist_items where activo)));
  select sum(case when critico then 2 else 1 end) into v_max from mc_checklist_items where activo and descripcion <> 'Extintor cargado y vigente';
  v_pts := v_max - 2 - 0.5;
  assert r->>'resultado' = 'no_apto' and (r->>'criticas')::int = 1 and (r->>'fallas')::int = 1 and (r->>'observaciones')::int = 1, r::text;
  assert (r->>'calificacion')::numeric = round(v_pts / v_max * 100, 1), 'calificación: ' || r::text || ' esperado ' || round(v_pts / v_max * 100, 1);
end $$;
reset role; reset request.jwt.claim.sub;
do $$ begin
  assert (select lectura_actual from vehiculos where codigo = 'MC002') = 8508.5, 'el horómetro del equipo se actualiza';
  assert not exists (select 1 from notificaciones n join usuarios u on u.id = n.usuario_id where u.correo = 'supmc@taller.local' and n.tipo like 'mc_%' and n.tipo <> 'mc_asignado'), 'la supervisora de montacarguistas ya no recibe avisos de revisiones (064)';
  assert exists (select 1 from notificaciones n join usuarios u on u.id = n.usuario_id where u.correo = 'jefe@taller.local' and n.tipo = 'mc_no_apto'), 'aviso de NO APTO al supervisor del taller';
  assert exists (select 1 from notificaciones n join usuarios u on u.id = n.usuario_id where u.correo = 'operador@taller.local' and n.tipo = 'mc_asignado'), 'aviso al operador de su asignación';
end $$;

-- ---------- Tablero y novedades (supervisor del taller; desde 064 la supervisora de montacarguistas solo asigna)
set role authenticated; set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
do $$ declare t jsonb; e jsonb; begin
  t := tablero_montacargas();
  select x into e from jsonb_array_elements(t->'equipos') x where x->>'codigo' = 'MC002';
  assert e->>'operador' = 'Omar Operador' and (e->>'revisado_hoy')::boolean and e->>'ultimo_resultado' = 'no_apto' and (e->>'novedades')::int = 2, e::text;
  assert jsonb_array_length(t->'novedades') = 2, 'dos novedades abiertas';
  assert (t->'novedades'->0->>'descripcion') = 'Freno de servicio' and t->'novedades'->0->>'asignado' = 'Omar Operador' and t->'novedades'->0->>'reportado_por' = 'Omar Operador', 'la crítica va primero con su responsable';
  assert (t->'resumen'->>'criticas')::int = 1 and (t->'resumen'->>'no_aptos')::int = 1, t->>'resumen';
  assert exists (select 1 from jsonb_array_elements(t->'operadores') o where o->>'nombre' = 'Omar Operador' and (o->>'revisiones')::int = 2 and (o->>'no_aptos')::int = 1), 'cumplimiento por operador';
end $$;
do $$ begin perform atender_novedad_mc((select it.id from mc_inspeccion_items it where it.descripcion = 'Freno de servicio' and it.estado = 'falla'), ' ');
  raise exception 'debió fallar'; exception when others then assert sqlerrm like 'Escriba qué se hizo%', sqlerrm; end $$;
select atender_novedad_mc((select it.id from mc_inspeccion_items it where it.descripcion = 'Freno de servicio' and it.estado = 'falla'), 'Se purgaron frenos en taller');
do $$ begin assert jsonb_array_length(tablero_montacargas()->'novedades') = 1, 'queda una novedad'; end $$;
-- Quitar operador: la asignación se cierra, no se borra
set request.jwt.claim.sub = '62626262-6262-6262-6262-626262626262';
select asignar_operador_mc(:'mc', null, 'Vacaciones');
reset role; reset request.jwt.claim.sub;
do $$ begin
  assert (select count(*) from mc_asignaciones where vehiculo_id = (select id from vehiculos where codigo = 'MC002')) = 1
     and (select hasta from mc_asignaciones where vehiculo_id = (select id from vehiculos where codigo = 'MC002')) is not null, 'asignación cerrada con fecha';
end $$;
set role authenticated; set request.jwt.claim.sub = '61616161-6161-6161-6161-616161616161';
do $$ begin perform anular_inspeccion_mc((select id from mc_inspecciones limit 1), 'x'); raise exception 'debió fallar';
  exception when others then assert sqlerrm like 'Las revisiones las anula%', sqlerrm; end $$;
do $$ begin assert (select count(*) from mc_inspecciones) = 2, 'el operador ve sus revisiones'; end $$;
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';  -- técnico
do $$ begin assert (select count(*) from mc_inspecciones) = 0, 'el técnico no ve revisiones'; end $$;
do $$ begin perform guardar_item_checklist_mc('{"grupo":"X","descripcion":"Nuevo punto"}'); raise exception 'debió fallar';
  exception when others then assert sqlerrm like 'El checklist lo cambia%', sqlerrm; end $$;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';  -- desde 064 el checklist lo cambia el maestro
select guardar_item_checklist_mc('{"grupo":"Cabina y seguridad","descripcion":"Arnés del operador","critico":true}') as item \gset
select guardar_item_checklist_mc(jsonb_build_object('id', :'item', 'grupo', 'Cabina y seguridad', 'descripcion', 'Arnés del operador', 'activo', false));
select anular_inspeccion_mc((select id from mc_inspecciones order by fecha limit 1), 'Registrada por error');
reset role; reset request.jwt.claim.sub;
do $$ begin
  assert (select count(*) from mc_checklist_items where descripcion = 'Arnés del operador' and not activo) = 1, 'el punto se desactiva, no se borra';
  assert (select count(*) from mc_inspecciones where anulado and anulado_motivo = 'Registrada por error') = 1, 'revisión anulada con motivo';
end $$;

-- ---------- Línea libre con margen
set role authenticated; set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select abrir_ot(jsonb_build_object('id_local', gen_random_uuid(), 'vehiculo_id', (select id from vehiculos where codigo = 'DC001'), 'lectura', 999999, 'motivo_ingreso', 'correctivo')) ->> 'ot_id' as ot \gset
set request.jwt.claim.sub = '99999999-9999-9999-9999-999999999999';  -- ventas
do $$ declare r jsonb; begin
  r := precio_linea_libre('llanta 9.5', null, 100);
  assert r->>'codigo' = 'LLA' and (r->>'margen_objetivo')::numeric = 18 and (r->>'precio_lista')::numeric = 122 and (r->>'precio_minimo')::numeric = 108.70, r::text;
  r := precio_linea_libre('Filtro de aire especial', null, null);
  assert r->>'codigo' = 'FIL' and r->'precio_lista' = 'null'::jsonb, r::text;
  r := precio_linea_libre('Pintura de la cabina', (select id from lineas_venta where codigo = 'OTR'), 50);
  assert r->>'codigo' = 'OTR' and not (r->>'sugerida')::boolean, 'se puede elegir otra línea';
  assert linea_venta_por_texto('Trabajo raro sin palabra') = (select id from lineas_venta where codigo = 'OTR'), 'sin coincidencia: Otros';
end $$;
-- Sin precio: lo pone con el margen objetivo de Llantas
select guardar_linea_venta_ot(jsonb_build_object('orden_trabajo_id', :'ot', 'descripcion', 'Llanta 9.5 para montacargas', 'cantidad', 2, 'costo_unitario', 100)) as l1 \gset
do $$ begin perform guardar_linea_venta_ot(jsonb_build_object('orden_trabajo_id', (select id from ordenes_trabajo order by numero desc limit 1), 'descripcion', 'Llanta 9.5', 'cantidad', 1, 'costo_unitario', 100, 'precio_unitario', 105));
  raise exception 'debió fallar'; exception when others then assert sqlerrm like '%bajo el mínimo de Llantas%108.7%', sqlerrm; end $$;
select guardar_linea_venta_ot(jsonb_build_object('orden_trabajo_id', :'ot', 'descripcion', 'Gestión de garantía', 'cantidad', 1, 'precio_unitario', 20)) as l2 \gset
reset role; reset request.jwt.claim.sub;
do $$ begin
  assert (select l.codigo from ot_lineas_ventas o join lineas_venta l on l.id = o.linea_venta_id where o.descripcion = 'Llanta 9.5 para montacargas') = 'LLA', 'línea Llantas por la palabra';
  assert (select precio_unitario from ot_lineas_ventas where descripcion = 'Llanta 9.5 para montacargas') = 122, 'precio con margen 18 % (redondeado)';
  assert (select total from ot_lineas_ventas where descripcion = 'Llanta 9.5 para montacargas') = 244, 'total';
  assert (select margen_pct from ot_lineas_ventas where descripcion = 'Llanta 9.5 para montacargas') = 18.03, 'margen guardado';
  assert (select l.codigo from ot_lineas_ventas o join lineas_venta l on l.id = o.linea_venta_id where o.descripcion = 'Gestión de garantía') = 'OTR', 'sin costo ni palabra: Otros, precio libre';
end $$;
set role authenticated; set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';  -- supervisor: no ve el costo
do $$ begin perform (select costo_unitario from ot_lineas_ventas limit 1); raise exception 'debió fallar';
  exception when others then assert sqlerrm like 'permission denied%', sqlerrm; end $$;
do $$ begin assert (select count(*) from ot_lineas_ventas) = 2, 'pero ve las líneas'; end $$;
reset role; reset request.jwt.claim.sub;

-- ---------- Comisiones (noviembre 2026)
set session_replication_role = replica;  -- datos de prueba directos
insert into ventas_cotizaciones (id, numero, fecha, cliente_id, estado, factura_fecha, factura_numero, vendedor_id, orden_trabajo_id, vehiculo_texto) values
  ('c0000000-0000-0000-0000-000000000001', 'VC-T1', '2026-11-03', (select id from clientes order by nombre limit 1), 'facturada', '2026-11-05', '001-1', '99999999-9999-9999-9999-999999999999', :'ot', 'Camión cliente'),
  ('c0000000-0000-0000-0000-000000000002', 'VC-T2', '2026-11-10', (select id from clientes order by nombre limit 1), 'finalizada', '2026-11-12', '001-2', '99999999-9999-9999-9999-999999999999', null, 'Camión cliente'),
  ('c0000000-0000-0000-0000-000000000003', 'VC-T3', '2026-11-10', (select id from clientes order by nombre limit 1), 'facturada', '2026-11-20', '001-3', '88888888-8888-8888-8888-888888888888', null, 'Camión cliente'),
  ('c0000000-0000-0000-0000-000000000004', 'VC-T4', '2026-11-10', (select id from clientes order by nombre limit 1), 'aceptada', null, null, '99999999-9999-9999-9999-999999999999', null, 'Camión cliente'),
  ('c0000000-0000-0000-0000-000000000005', 'VC-T5', '2026-10-10', (select id from clientes order by nombre limit 1), 'facturada', '2026-10-30', '001-0', '99999999-9999-9999-9999-999999999999', null, 'Camión cliente');
insert into ventas_cotizacion_lineas (cotizacion_id, tipo, descripcion, cantidad, costo_unitario, precio_lista, precio_unitario, subtotal) values
  -- Víctor: venta 6000, costo 3600 → margen 40 % → 2 % + 1,5 % = 3,5 % = $210
  ('c0000000-0000-0000-0000-000000000001', 'trabajo', 'Mano de obra', 1, 400, 1000, 1000, 1000),
  ('c0000000-0000-0000-0000-000000000001', 'articulo', 'Repuestos', 1, 2000, 3000, 3000, 3000),
  ('c0000000-0000-0000-0000-000000000002', 'articulo', 'Llantas', 1, 1200, 2000, 2000, 2000),
  -- Gabriela: venta 1800 → no llega a $2.000
  ('c0000000-0000-0000-0000-000000000003', 'articulo', 'Filtros', 1, 1116, 1800, 1800, 1800),
  -- Aceptada sin facturar y de octubre: no cuentan
  ('c0000000-0000-0000-0000-000000000004', 'articulo', 'X', 1, 1, 9999, 9999, 9999),
  ('c0000000-0000-0000-0000-000000000005', 'articulo', 'X', 1, 1, 9999, 9999, 9999);
-- Técnicos de la OT de VC-T1: Pedro 3 h, Wilson 1 h
insert into ot_trabajos (id, orden_trabajo_id, numero_linea, taller, sistema_id, intervencion_id, sistema_nombre, intervencion_nombre, horas_unitarias, origen)
select 'd0000000-0000-0000-0000-000000000001', :'ot', 99, 'mecanica', s.id, i.id, 'x', 'x', 1, 'preventivo'
  from intervenciones i join sistemas s on s.taller = 'mecanica' limit 1;
insert into ot_trabajo_tecnicos (trabajo_id, tecnico_id, porcentaje, horas) values
  ('d0000000-0000-0000-0000-000000000001', (select id from tecnicos where nombres = 'Pedro Zambrano'), 75, 3),
  ('d0000000-0000-0000-0000-000000000001', (select id from tecnicos where nombres = 'Wilson Cedeño'), 25, 1);
set session_replication_role = origin;

set role authenticated; set request.jwt.claim.sub = '99999999-9999-9999-9999-999999999999';
do $$ begin perform comisiones_mes('2026-11-01'); raise exception 'debió fallar'; exception when others then assert sqlerrm like '%solo las ve el maestro%', sqlerrm; end $$;
do $$ begin perform guardar_parametros_comisiones('{"comision_tecnico_pct_mo":5}'); raise exception 'debió fallar'; exception when others then assert sqlerrm like '%las configura el maestro%', sqlerrm; end $$;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';  -- maestro
select guardar_parametros_comisiones(jsonb_build_object('comision_jefe_usuario', '00000000-0000-0000-0000-0000000000a1'));
do $$ declare r jsonb; v jsonb; begin
  r := comisiones_mes('2026-11-15');
  select x into v from jsonb_array_elements(r->'vendedores') x where x->>'nombre' = 'Víctor Ventas';
  assert (v->>'venta')::numeric = 6000 and (v->>'margen_pct')::numeric = 40 and (v->>'pct_total')::numeric = 3.5 and (v->>'comision')::numeric = 210, v::text;
  -- (121) Gabriela es gerente, no vendedora: su venta sale como «Sin vendedor», sin bono
  select x into v from jsonb_array_elements(r->'vendedores') x where x->>'nombre' like 'Sin vendedor%';
  assert (v->>'comision')::numeric = 0 and v->>'explicacion' like 'Sin vendedor%', v::text;
  -- Técnicos: 3 % de $1.000 de mano de obra = $30, repartido 3 a 1
  assert (select (x->>'comision')::numeric from jsonb_array_elements(r->'tecnicos') x where x->>'nombre' = 'Pedro Zambrano') = 22.50, r->>'tecnicos';
  assert (select (x->>'comision')::numeric from jsonb_array_elements(r->'tecnicos') x where x->>'nombre' = 'Wilson Cedeño') = 7.50, r->>'tecnicos';
  assert (r->>'mo_sin_tecnico')::numeric = 0, 'toda la mano de obra tiene técnico';
  -- Jefe: utilidad del mes 7800 − 4716 = 3084; margen 39,5 % ≥ 33 → 2 % = 61,68
  assert (r->'jefe'->>'utilidad')::numeric = 3084 and (r->'jefe'->>'comision')::numeric = 61.68 and r->'jefe'->>'nombre' = 'Juan Diego Torres', r->>'jefe';
  assert (r->>'total')::numeric = 210 + 30 + 61.68, 'total ' || (r->>'total');
  assert jsonb_array_length(r->'facturas') = 3, 'solo las facturadas del mes';
end $$;
-- Casos del Excel con los mismos parámetros: margen bajo 33 % anula; venta alta paga 3 %
select guardar_parametros_comisiones('{"comision_margen_minimo":41,"comision_margen_alto":45}');
do $$ declare r jsonb; begin
  r := comisiones_mes('2026-11-01');
  assert (select (x->>'comision')::numeric from jsonb_array_elements(r->'vendedores') x where x->>'nombre' = 'Víctor Ventas') = 0, 'margen bajo el mínimo anula el bono';
  assert (r->'jefe'->>'comision')::numeric = 0, 'jefe sin comisión si el margen del mes no llega';
end $$;
do $$ begin perform guardar_parametros_comisiones('{"comision_margen_minimo":50,"comision_margen_alto":45}'); raise exception 'debió fallar';
  exception when others then assert sqlerrm like 'El margen mínimo no puede%', sqlerrm; end $$;
select guardar_parametros_comisiones('{"comision_margen_minimo":33,"comision_margen_alto":40,"comision_venta_alta":5000}');
do $$ declare r jsonb; begin
  r := comisiones_mes('2026-11-01');
  assert (select (x->>'pct_total')::numeric from jsonb_array_elements(r->'vendedores') x where x->>'nombre' = 'Víctor Ventas') = 4.5, 'venta alta + margen objetivo = 4,5 %';
end $$;
reset role; reset request.jwt.claim.sub;
select 'Prueba 061: TODO OK' as resultado;
