-- Prueba del 037: proveedor por línea (la solicitud se divide), líneas bloqueadas con cotizaciones,
-- entrega incompleta (cerrar lo pendiente) y devoluciones al proveedor. Antes: reiniciar_bd.sh y preparar_fase9.sql.
\set ON_ERROR_STOP 1
set role authenticated;
set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';
select guardar_solicitud_compra('{"tipo":"repuesto","justificacion":"Stock","lineas":[{"articulo_id":"aaaaaaaa-9999-0000-0000-000000000002","cantidad":4},{"articulo_id":"aaaaaaaa-9999-0000-0000-000000000001","cantidad":1}]}')->>'numero' as sc;
\set sc '(select id from compras_solicitudes where justificacion = ''Stock'')'
\set fil '(select id from compras_lineas where solicitud_id = (select id from compras_solicitudes where justificacion = ''Stock'') and articulo_id = ''aaaaaaaa-9999-0000-0000-000000000002'')'
\set alt '(select id from compras_lineas where solicitud_id = (select id from compras_solicitudes where justificacion = ''Stock'') and articulo_id = ''aaaaaaaa-9999-0000-0000-000000000001'')'
select guardar_cotizacion_compra(jsonb_build_object('solicitud_id', :sc, 'proveedor_id', (select id from proveedores where nombre like 'Importadora%'), 'iva_pct', 15,
  'precios', jsonb_build_array(jsonb_build_object('linea_id', :fil, 'precio_unitario', 10), jsonb_build_object('linea_id', :alt, 'precio_unitario', 300))))->>'subtotal';
select guardar_cotizacion_compra(jsonb_build_object('solicitud_id', :sc, 'proveedor_id', (select id from proveedores where nombre like 'Rectificadora%'), 'iva_pct', 15,
  'precios', jsonb_build_array(jsonb_build_object('linea_id', :fil, 'precio_unitario', 8), jsonb_build_object('linea_id', :alt, 'precio_unitario', 320))))->>'subtotal';

-- 4. Con cotizaciones, bodega ya no cambia las líneas
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
do $$ declare ok boolean := false; begin
  begin perform guardar_solicitud_compra(jsonb_build_object('id', (select id from compras_solicitudes where justificacion = 'Stock'), 'lineas', '[{"descripcion":"Otra cosa","cantidad":1}]'::jsonb)); exception when others then ok := true; end;
  assert ok, 'bodega no agrega líneas cuando ya hay cotizaciones';
end $$;

-- 1. Proveedor por línea: el filtro a Rectificadora (más barato) y el alternador a Importadora
set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';
select adjudicar_por_linea(:sc, jsonb_build_array(
  jsonb_build_object('linea_id', :fil, 'cotizacion_id', (select c.id from compras_cotizaciones c join proveedores p on p.id = c.proveedor_id where p.nombre like 'Rectificadora%')),
  jsonb_build_object('linea_id', :alt, 'cotizacion_id', (select c.id from compras_cotizaciones c join proveedores p on p.id = c.proveedor_id where p.nombre like 'Importadora%'))), null)->>'estado' as estado;
do $$ begin
  assert (select count(*) from compras_solicitudes where estado = 'aprobado') = 2, 'quedan dos compras aprobadas (una por proveedor)';
  assert (select count(*) from compras_solicitudes where solicitud_origen_id is not null) = 1, 'una salió de la otra';
  assert (select string_agg(p.nombre || '=' || s.monto_aprobado, ' | ' order by p.nombre) from compras_solicitudes s join compras_cotizaciones c on c.id = s.cotizacion_id join proveedores p on p.id = c.proveedor_id)
         like 'Importadora%=345.00 | Rectificadora%=36.80', 'cada una con su proveedor y su monto: 300 + IVA y 4 × 8 + IVA';
  assert (select count(*) from compras_lineas where not anulado) = 2 and (select count(*) from compras_lineas where anulado) = 1, 'la línea que pasó a la otra queda anulada (no borrada)';
end $$;

-- 4. Aprobada: nadie agrega líneas
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
do $$ declare ok boolean := false; begin
  begin insert into compras_lineas (solicitud_id, numero_linea, descripcion, cantidad) values ((select id from compras_solicitudes where solicitud_origen_id is not null), 9, 'x', 1); exception when others then ok := true; end;
  assert ok, 'aprobada: no se agregan líneas';
end $$;

-- 3. Entrega incompleta: llegan 2 de 4 filtros y el resto no llegará
\set rect '(select id from compras_solicitudes where solicitud_origen_id is not null)'
\set lrect '(select id from compras_lineas where solicitud_id = (select id from compras_solicitudes where solicitud_origen_id is not null) and not anulado)'
select recibir_compra(jsonb_build_object('solicitud_id', :rect, 'documento', 'GR-1', 'items', jsonb_build_array(jsonb_build_object('linea_id', :lrect, 'cantidad', 2))))->>'estado';
do $$ begin assert (select pendiente from v_compras_lineas where solicitud_id = (select id from compras_solicitudes where solicitud_origen_id is not null)) = 2, 'quedan 2 pendientes'; end $$;
set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';
select cerrar_pendiente_compra(:rect, 'El proveedor no tiene más stock')->>'estado';
do $$ begin
  assert (select estado || '|' || monto_aprobado from compras_solicitudes where solicitud_origen_id is not null) = 'recibido|18.40', 'cerrada como recibida y el monto baja a lo que llegó (2 × 8 + IVA)';
  assert (select cancelado from v_compras_lineas where solicitud_id = (select id from compras_solicitudes where solicitud_origen_id is not null)) = 2, 'se ve lo cancelado';
end $$;

-- 2. Devoluciones: 1 fallado que el proveedor repone; luego 1 con nota de crédito
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
select devolver_a_proveedor(jsonb_build_object('solicitud_id', :rect, 'tipo', 'reposicion', 'motivo', 'Vino roto', 'items', jsonb_build_array(jsonb_build_object('linea_id', :lrect, 'cantidad', 1))))->>'estado';
do $$ begin
  assert (select estado from compras_solicitudes where solicitud_origen_id is not null) = 'recibido_parcial', 'si lo repone, vuelve a quedar por recibir';
  assert (select pendiente from v_compras_lineas where solicitud_id = (select id from compras_solicitudes where solicitud_origen_id is not null)) = 1, 'pendiente 1 (el que repone)';
  assert (select count(*) from movimientos_inventario where observacion like 'Devolución a proveedor%' and salida = 1) = 1, 'sale del kardex';
end $$;
select recibir_compra(jsonb_build_object('solicitud_id', :rect, 'documento', 'GR-2', 'items', jsonb_build_array(jsonb_build_object('linea_id', :lrect, 'cantidad', 1))))->>'estado';
do $$ declare ok boolean := false; begin
  begin perform devolver_a_proveedor(jsonb_build_object('solicitud_id', (select id from compras_solicitudes where solicitud_origen_id is not null), 'tipo', 'nota_credito', 'motivo', 'Sobrante',
          'items', jsonb_build_array(jsonb_build_object('linea_id', (select id from compras_lineas where solicitud_id = (select id from compras_solicitudes where solicitud_origen_id is not null) and not anulado), 'cantidad', 3)))); exception when others then ok := true; end;
  assert ok, 'no se devuelve más de lo recibido';
end $$;
select devolver_a_proveedor(jsonb_build_object('solicitud_id', :rect, 'tipo', 'nota_credito', 'motivo', 'Sobrante', 'documento', 'GR-DEV-1', 'items', jsonb_build_array(jsonb_build_object('linea_id', :lrect, 'cantidad', 1))))->>'valor';
do $$ begin
  assert (select estado || '|' || monto_aprobado from compras_solicitudes where solicitud_origen_id is not null) = 'recibido|9.20', 'con nota de crédito baja lo que se paga (18,40 − 9,20) y no queda pendiente';
end $$;
set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';
select nota_credito_devolucion((select id from compras_devoluciones where tipo = 'nota_credito'), 'NC-001-55', current_date);
do $$ begin assert (select nota_credito_numero from compras_devoluciones where tipo = 'nota_credito') = 'NC-001-55', 'nota de crédito registrada'; end $$;
reset role;
select 'PRUEBA 037 OK';
