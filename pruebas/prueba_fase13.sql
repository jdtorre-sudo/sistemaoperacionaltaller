-- Prueba de la Fase 13: ficha técnica de mantenimiento y análisis de compras. Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP 1
insert into articulos (id, codigo, nombre, tipo, minimo, maximo) values
  ('aaaaaaaa-1313-0000-0000-000000000001', 'AC1540', 'ACEITE 15W40 GALON', 'CONTABLE', null, null),
  ('aaaaaaaa-1313-0000-0000-000000000002', 'FA-HINO', 'FILTRO DE ACEITE HINO 500', 'CONTABLE', 2, 10),
  ('aaaaaaaa-1313-0000-0000-000000000003', 'LIJA80', 'LIJA 80', 'EXTRACONTABLE', null, null);
insert into articulos_costos (articulo_id, costo) values ('aaaaaaaa-1313-0000-0000-000000000001', 20), ('aaaaaaaa-1313-0000-0000-000000000002', 12);
insert into saldo_inicial (articulo_id, conteo_fisico) values ('aaaaaaaa-1313-0000-0000-000000000001', 10), ('aaaaaaaa-1313-0000-0000-000000000002', 30), ('aaaaaaaa-1313-0000-0000-000000000003', 5);
-- Consumo: filtro 6 en los últimos 3 meses y 2 en los 3 anteriores (sube); aceite 30 en 6 meses parejo
insert into movimientos_inventario (fecha, articulo_id, salida, movil, observacion)
select (now() at time zone 'America/Guayaquil')::date - d, 'aaaaaaaa-1313-0000-0000-000000000002', 1, 'DC014', 'prueba' from unnest(array[5,20,35,50,65,80,100,150]) d;
insert into movimientos_inventario (fecha, articulo_id, salida, movil, observacion)
select (now() at time zone 'America/Guayaquil')::date - d, 'aaaaaaaa-1313-0000-0000-000000000001', 5, 'DC014', 'prueba' from unnest(array[10,40,70,100,130,160]) d;
-- un ajuste de conteo NO es consumo
select set_config('taller.importando', 'si', false);
insert into movimientos_inventario (fecha, articulo_id, salida, ajuste, observacion) values ((now() at time zone 'America/Guayaquil')::date - 3, 'aaaaaaaa-1313-0000-0000-000000000001', 4, 'CONTEO', 'conteo');
select set_config('taller.importando', '', false);
-- Una compra del filtro: pedida hace 20 días, recibida a los 4 días a $11,50; y otra pendiente de 6 unidades
insert into proveedores (id, nombre, tipo) values ('bbbbbbbb-1313-0000-0000-000000000001', 'Filtros del Pacífico', 'repuestos'), ('bbbbbbbb-1313-0000-0000-000000000002', 'Lubricantes Andes', 'repuestos');
insert into compras_solicitudes (id, numero, fecha, origen, tipo, estado, aprobado_en) values
  ('cccccccc-1313-0000-0000-000000000001', 'SC-T-1', (now() at time zone 'America/Guayaquil')::date - 20, 'bodega', 'repuesto', 'recibido', now() - interval '19 days'),
  ('cccccccc-1313-0000-0000-000000000002', 'SC-T-2', (now() at time zone 'America/Guayaquil')::date - 2, 'bodega', 'repuesto', 'ordenado', now() - interval '1 day');
insert into compras_lineas (id, solicitud_id, numero_linea, articulo_id, descripcion, cantidad) values
  ('dddddddd-1313-0000-0000-000000000001', 'cccccccc-1313-0000-0000-000000000001', 1, 'aaaaaaaa-1313-0000-0000-000000000002', 'FILTRO', 10),
  ('dddddddd-1313-0000-0000-000000000002', 'cccccccc-1313-0000-0000-000000000002', 1, 'aaaaaaaa-1313-0000-0000-000000000002', 'FILTRO', 6);
insert into compras_cotizaciones (id, solicitud_id, proveedor_id, fecha) values
  ('eeeeeeee-1313-0000-0000-000000000001', 'cccccccc-1313-0000-0000-000000000001', 'bbbbbbbb-1313-0000-0000-000000000001', (now() at time zone 'America/Guayaquil')::date - 19),
  ('eeeeeeee-1313-0000-0000-000000000002', 'cccccccc-1313-0000-0000-000000000001', 'bbbbbbbb-1313-0000-0000-000000000002', (now() at time zone 'America/Guayaquil')::date - 19),
  ('eeeeeeee-1313-0000-0000-000000000003', 'cccccccc-1313-0000-0000-000000000002', 'bbbbbbbb-1313-0000-0000-000000000001', (now() at time zone 'America/Guayaquil')::date - 1);
insert into compras_cotizacion_items (cotizacion_id, linea_id, precio_unitario) values
  ('eeeeeeee-1313-0000-0000-000000000001', 'dddddddd-1313-0000-0000-000000000001', 11.5),
  ('eeeeeeee-1313-0000-0000-000000000002', 'dddddddd-1313-0000-0000-000000000001', 13),
  ('eeeeeeee-1313-0000-0000-000000000003', 'dddddddd-1313-0000-0000-000000000002', 12.25);
update compras_solicitudes set cotizacion_id = 'eeeeeeee-1313-0000-0000-000000000001' where id = 'cccccccc-1313-0000-0000-000000000001';
update compras_solicitudes set cotizacion_id = 'eeeeeeee-1313-0000-0000-000000000003' where id = 'cccccccc-1313-0000-0000-000000000002';
insert into compras_recepciones (id, solicitud_id, fecha) values ('ffffffff-1313-0000-0000-000000000001', 'cccccccc-1313-0000-0000-000000000001', (now() at time zone 'America/Guayaquil')::date - 16);
insert into compras_recepcion_items (recepcion_id, linea_id, cantidad) values ('ffffffff-1313-0000-0000-000000000001', 'dddddddd-1313-0000-0000-000000000001', 10);
set role authenticated;

-- ===== Ficha técnica (bodega)
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
select guardar_ficha_mantenimiento(jsonb_build_object('marca', ' hino ', 'modelo', '500 fm', 'items', jsonb_build_array(
  jsonb_build_object('componente', 'Aceite de motor', 'cantidad', 18, 'especificacion', '15W40', 'articulo_codigo', 'ac1540', 'cantidad_articulo', '4,75'),
  jsonb_build_object('componente', 'FILTRO DE ACEITE', 'cantidad', 1, 'articulo_id', 'aaaaaaaa-1313-0000-0000-000000000002'),
  jsonb_build_object('componente', 'FILTRO SECANTE', 'cantidad', 1)))) is not null as ficha;
do $$ declare v uuid := (select id from vehiculos where codigo = 'DC014'); ok boolean := false; begin
  assert (select count(*) from fichas_mantenimiento where marca = 'HINO' and modelo = '500 FM') = 1, 'marca y modelo en mayúsculas';
  assert (select cantidad from v_ficha_tecnica where codigo = 'DC014' and componente = 'ACEITE DE MOTOR') = 18, 'el carro hereda los litros del modelo';
  assert (select articulo_codigo from v_ficha_tecnica where codigo = 'DC014' and componente = 'ACEITE DE MOTOR') = 'AC1540', 'artículo por código';
  assert (select cantidad_articulo from v_ficha_tecnica where codigo = 'DC014' and componente = 'ACEITE DE MOTOR') = 4.75, '18 L = 4,75 galones del kardex';
  assert (select cantidad_articulo from v_ficha_tecnica where codigo = 'DC014' and componente = 'FILTRO DE ACEITE') = 1, 'sin conversión = la misma cantidad';
  -- excepción: este carro lleva 20 litros y no lleva secante
  perform guardar_ficha_vehiculo(jsonb_build_object('vehiculo_id', v, 'items', jsonb_build_array(
    jsonb_build_object('componente', 'ACEITE DE MOTOR', 'cantidad', 20, 'especificacion', '15W40'),
    jsonb_build_object('componente', 'FILTRO SECANTE', 'cantidad', 0))));
  assert (select cantidad from v_ficha_tecnica where codigo = 'DC014' and componente = 'ACEITE DE MOTOR') = 20 and
         (select origen from v_ficha_tecnica where codigo = 'DC014' and componente = 'ACEITE DE MOTOR') = 'vehiculo', 'la excepción manda';
  assert (select cantidad from v_ficha_tecnica where codigo = 'DC014' and componente = 'FILTRO DE ACEITE') = 1, 'lo demás sigue del modelo';
  -- volver al modelo
  perform guardar_ficha_vehiculo(jsonb_build_object('vehiculo_id', v, 'items', jsonb_build_array(jsonb_build_object('componente', 'ACEITE DE MOTOR', 'usar_modelo', true))));
  assert (select cantidad from v_ficha_tecnica where codigo = 'DC014' and componente = 'ACEITE DE MOTOR') = 18, 'volvió a lo del modelo';
  assert (select con_excepcion from v_fichas_modelos where marca = 'HINO' and modelo = '500 FM') = 1, 'un carro con excepción (secante)';
  -- quitar un componente de la ficha del modelo
  perform guardar_ficha_mantenimiento(jsonb_build_object('marca', 'HINO', 'modelo', '500 FM', 'items', jsonb_build_array(jsonb_build_object('componente', 'FILTRO SECANTE', 'cantidad', null))));
  assert (select componentes from v_fichas_modelos where marca = 'HINO' and modelo = '500 FM') = 2, 'quitado de la ficha';
  begin perform guardar_ficha_mantenimiento(jsonb_build_object('marca', 'HINO', 'modelo', '500 FM', 'items', jsonb_build_array(jsonb_build_object('componente', 'NO EXISTE', 'cantidad', 1)))); exception when others then ok := true; end;
  assert ok, 'componente desconocido = error';
end $$;
-- carga por plantilla: una fila mala no detiene las demás
do $$ declare r jsonb := cargar_fichas_mantenimiento(jsonb_build_object('filas', jsonb_build_array(
  jsonb_build_object('fila', 2, 'marca', 'Volvo', 'modelo', 'FH 460', 'componente', 'ACEITE DE MOTOR', 'cantidad', '36', 'especificacion', '15W40'),
  jsonb_build_object('fila', 3, 'marca', 'Volvo', 'modelo', 'FH 460', 'componente', 'FILTRO DE ACEITE', 'cantidad', '2', 'articulo_codigo', 'NO-EXISTE'),
  jsonb_build_object('fila', 4, 'marca', 'Volvo', 'modelo', 'FH 460', 'componente', 'REFRIGERANTE', 'cantidad', ''),
  jsonb_build_object('fila', 5, 'marca', 'Kenworth', 'modelo', 'T800', 'componente', 'ACEITE DE CAJA', 'cantidad', '12,5')))); begin
  assert (r->>'fichas')::int = 2 and (r->>'items')::int = 2, 'dos fichas y dos líneas: ' || r::text;
  assert jsonb_array_length(r->'errores') = 1 and (r->'errores'->0->>'fila')::int = 3, 'la fila 3 tiene error';
  assert (select cantidad from v_ficha_tecnica where codigo = 'DC007' and componente = 'ACEITE DE CAJA') = 12.5, 'coma decimal';
end $$;
-- el técnico no edita fichas
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
do $$ declare ok boolean := false; begin
  begin perform guardar_ficha_mantenimiento(jsonb_build_object('marca', 'X', 'modelo', 'Y')); exception when others then ok := true; end;
  assert ok, 'el técnico no edita fichas';
  assert (select count(*) from v_ficha_tecnica where codigo = 'DC014') = 3, 'pero sí las ve (incluye el secante en 0 = no lleva)';
  ok := false; begin perform analisis_compras(); exception when others then ok := true; end;
  assert ok, 'el técnico no ve el análisis de compras';
end $$;

-- ===== Análisis de compras (compras)
set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';
do $$ declare r jsonb := analisis_compras('{"meses": 6}'); f jsonb; a jsonb; l jsonb; begin
  select x into f from jsonb_array_elements(r->'articulos') x where x->>'codigo' = 'FA-HINO';
  select x into a from jsonb_array_elements(r->'articulos') x where x->>'codigo' = 'AC1540';
  select x into l from jsonb_array_elements(r->'articulos') x where x->>'codigo' = 'LIJA80';
  assert l is null, 'sin consumo ni mínimo no aparece';
  assert (f->>'c3')::numeric = 6 and (f->>'c3_ant')::numeric = 2 and (f->>'c12')::numeric = 8, 'consumo del filtro: ' || f::text;
  assert (f->>'tendencia')::numeric = 200, 'tendencia +200 %';
  assert (f->>'mensual')::numeric = 1.333, '8 en 6 meses = 1,333/mes';
  assert (f->>'dias_entrega')::numeric = 4 and f->>'dias_entrega_fuente' = 'articulo', 'entrega real de 4 días';
  assert (f->>'en_camino')::numeric = 6 and f->>'solicitudes' = 'SC-T-2', 'seis ya pedidos';
  assert (f->>'saldo')::numeric = 22, '30 − 8';
  assert (a->>'c6')::numeric = 30 and (a->>'saldo')::numeric = -24, 'el ajuste de conteo no cuenta como consumo, pero sí baja el saldo';
  assert (a->>'dias_entrega')::numeric = 4 and a->>'dias_entrega_fuente' = 'promedio', 'sin historial usa el promedio de todas';
  assert (f->>'precio')::numeric = 12.25 and f->>'proveedor' = 'Filtros del Pacífico', 'último precio elegido';
  assert a->>'abc' = 'A' and f->>'abc' = 'B', 'ABC por valor consumido: ' || coalesce(a->>'abc', '-') || coalesce(f->>'abc', '-');
  assert f->>'costo' is null, 'compras no ve el costo del kardex';
  assert (r->'parametros'->>'cobertura_dias')::int = 30, 'parámetros';
end $$;
do $$ declare r jsonb := historial_precios_articulo('aaaaaaaa-1313-0000-0000-000000000002'); begin
  assert jsonb_array_length(r) = 3, 'tres precios cotizados';
  assert (select count(*) from jsonb_array_elements(r) x where (x->>'elegida')::boolean) = 2, 'dos elegidos';
end $$;
do $$ declare r jsonb := gasto_compras((now() at time zone 'America/Guayaquil')::date - 60, (now() at time zone 'America/Guayaquil')::date); begin
  assert (r->>'total')::numeric = 188.50, '10 × 11,50 + 6 × 12,25 = 188,50: ' || r::text;
  assert (r->'por_proveedor'->0->>'proveedor') = 'Filtros del Pacífico' and (r->'por_proveedor'->0->>'dias_entrega')::numeric = 4, 'por proveedor';
  assert (r->'por_linea'->0->>'linea') is not null, 'por línea';
end $$;
-- Compras puede leer el kardex (análisis y demanda preventiva) pero no aplica mín/máx
do $$ declare ok boolean := false; begin
  assert ve_kardex(), 'compras lee el kardex';
  begin perform aplicar_minmax('{"items":[{"articulo_id":"aaaaaaaa-1313-0000-0000-000000000002","minimo":3,"maximo":8}]}'); exception when others then ok := true; end;
  assert ok, 'compras no cambia mín/máx';
end $$;

-- ===== Bodega aplica mínimo y máximo
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
do $$ declare ok boolean := false; begin
  assert aplicar_minmax('{"items":[{"articulo_id":"aaaaaaaa-1313-0000-0000-000000000002","minimo":3,"maximo":8},{"articulo_id":"aaaaaaaa-1313-0000-0000-000000000001","minimo":"40,5","maximo":80}]}') = 2, 'dos aplicados';
  assert (select minimo from articulos where codigo = 'AC1540') = 40.5, 'coma decimal';
  assert aplicar_minmax('{"items":[{"articulo_id":"aaaaaaaa-1313-0000-0000-000000000002","minimo":3,"maximo":8}]}') = 0, 'sin cambios = 0';
  begin perform aplicar_minmax('{"items":[{"articulo_id":"aaaaaaaa-1313-0000-0000-000000000002","minimo":9,"maximo":8}]}'); exception when others then ok := true; end;
  assert ok, 'máximo menor que mínimo = error';
  ok := false; begin perform gasto_compras(current_date - 30, current_date); exception when others then ok := true; end;
  assert ok, 'bodega no ve el gasto (sin ver costos)';
end $$;

-- ===== Gerente: ve costos en el análisis
set request.jwt.claim.sub = '88888888-8888-8888-8888-888888888888';
do $$ declare r jsonb := analisis_compras(); begin
  assert (select (x->>'costo')::numeric from jsonb_array_elements(r->'articulos') x where x->>'codigo' = 'FA-HINO') = 12, 'el gerente ve el costo';
end $$;
reset role;
select 'PRUEBA FASE 13 OK' as resultado;
