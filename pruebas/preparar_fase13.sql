-- Datos para probar la Fase 13 en el navegador. Antes: reiniciar_bd.sh.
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
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
-- Ficha del HINO 500 FM y cambios de aceite: DC014 vencido; los 500 FC (DP176, DP1034) se proyectan en ~10 días
select guardar_ficha_mantenimiento(jsonb_build_object('marca', 'HINO', 'modelo', '500 FM', 'items', jsonb_build_array(
  jsonb_build_object('componente', 'ACEITE DE MOTOR', 'cantidad', 18, 'especificacion', '15W40', 'articulo_codigo', 'AC1540', 'cantidad_articulo', 4.75),
  jsonb_build_object('componente', 'FILTRO DE ACEITE', 'cantidad', 1, 'articulo_codigo', 'FA-HINO'))));
reset role;
insert into cambios_componentes (movil, sistema, fecha, origen) values
  ('DC014', 'aceite', (now() at time zone 'America/Guayaquil')::date - 70, 'Manual'),
  ('DP176', 'aceite', (now() at time zone 'America/Guayaquil')::date - 50, 'Manual'),
  ('DP1034', 'aceite', (now() at time zone 'America/Guayaquil')::date - 50, 'Manual');
