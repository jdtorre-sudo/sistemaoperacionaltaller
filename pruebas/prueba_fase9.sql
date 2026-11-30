-- Prueba de la Fase 9 (reparaciones, factura XML/OC, aprobación de bodega, saldo, rescates y portal de proveedores).
-- Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP 1
insert into articulos (id, codigo, nombre, tipo) values ('aaaaaaaa-9999-0000-0000-000000000001', 'ALT01', 'ALTERNADOR 24V', 'CONTABLE'),
                                                       ('aaaaaaaa-9999-0000-0000-000000000002', 'FIL09', 'FILTRO DE AIRE', 'CONTABLE');
insert into articulos_costos (articulo_id, costo) values ('aaaaaaaa-9999-0000-0000-000000000001', 200), ('aaaaaaaa-9999-0000-0000-000000000002', 20);
insert into movimientos_inventario (fecha, articulo_id, entrada, salida, origen) values (current_date - 3, 'aaaaaaaa-9999-0000-0000-000000000002', 5, 0, 'manual');
\set prov '(select id from proveedores where nombre like ''Importadora%'')'
\set prov2 '(select id from proveedores where nombre like ''Rectificadora%'')'
set role authenticated;

-- ===== 4. Saldo y 3. cambios de bodega con aprobación
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select abrir_ot(jsonb_build_object('id_local','99999999-0000-0000-0000-000000000001','vehiculo_id',(select id from vehiculos where codigo='DP176'),'lectura',99100,'motivo_ingreso','correctivo',
  'solicitudes','[{"descripcion":"Filtro","taller_sugerido":"mecanica"}]'::jsonb))->>'ot_numero';
\set ot '(select id from ordenes_trabajo where id_local=''99999999-0000-0000-0000-000000000001'')'
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
do $$ declare ok boolean := false; begin
  begin perform despachar_repuesto(jsonb_build_object('orden_trabajo_id', (select id from ordenes_trabajo where id_local='99999999-0000-0000-0000-000000000001'),
    'articulo_id', 'aaaaaaaa-9999-0000-0000-000000000001', 'cantidad', 1, 'tecnico_id', (select id from tecnicos where codigo='M01'), 'taller', 'mecanica')); exception when others then ok := true; end;
  assert ok, 'no se despacha un artículo con saldo 0';
  ok := false;
  begin perform despachar_repuesto(jsonb_build_object('orden_trabajo_id', (select id from ordenes_trabajo where id_local='99999999-0000-0000-0000-000000000001'),
    'articulo_id', 'aaaaaaaa-9999-0000-0000-000000000002', 'cantidad', 6, 'tecnico_id', (select id from tecnicos where codigo='M01'), 'taller', 'mecanica')); exception when others then ok := true; end;
  assert ok, 'ni más de lo que hay (hay 5)';
end $$;
select despachar_repuesto(jsonb_build_object('orden_trabajo_id', :ot, 'articulo_id', 'aaaaaaaa-9999-0000-0000-000000000002', 'cantidad', 2,
  'tecnico_id', (select id from tecnicos where codigo='M01'), 'taller', 'mecanica'))->>'saldo';
\set rep '(select id from v_ot_repuestos where articulo_id=''aaaaaaaa-9999-0000-0000-000000000002'')'
select editar_repuesto(:rep, jsonb_build_object('cantidad', 1, 'taller', 'mecanica', 'motivo_cambio', 'Se despachó uno de más'))->>'pendiente';
do $$ begin
  assert (select cantidad from v_ot_repuestos where articulo_id = 'aaaaaaaa-9999-0000-0000-000000000002') = 2, 'el cambio de bodega no se aplica sin aprobación';
  assert (select count(*) from ot_repuestos_cambios where estado = 'pendiente') = 1, 'queda una solicitud de cambio pendiente';
end $$;
-- El supervisor no aprueba; el maestro sí
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
do $$ declare ok boolean := false; begin
  begin perform resolver_cambio_repuesto((select id from ot_repuestos_cambios limit 1), true); exception when others then ok := true; end;
  assert ok, 'el supervisor no aprueba cambios de bodega';
end $$;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select resolver_cambio_repuesto((select id from ot_repuestos_cambios limit 1), true, 'Ok');
do $$ begin
  assert (select cantidad from v_ot_repuestos where articulo_id = 'aaaaaaaa-9999-0000-0000-000000000002') = 1, 'el maestro aprobó: cantidad corregida';
  assert (select salida from movimientos_inventario where origen = 'ot' and articulo_id = 'aaaaaaaa-9999-0000-0000-000000000002') = 1, 'y la salida del kardex también';
end $$;
-- Con el permiso extra, otro usuario puede aprobar (se le activa al supervisor)
reset role;
update usuarios set permisos_extra = array['aprobar_cambios_bodega'] where correo = 'jefe@taller.local';
set role authenticated;
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
select anular_repuesto(:rep, 'No se usó');
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select resolver_cambio_repuesto((select id from ot_repuestos_cambios where estado = 'pendiente'), true);
do $$ begin assert (select anulado from v_ot_repuestos where articulo_id = 'aaaaaaaa-9999-0000-0000-000000000002'), 'anulación aprobada por el supervisor con el permiso'; end $$;
reset role;
update usuarios set permisos_extra = '{}' where correo = 'jefe@taller.local';
set role authenticated;

-- ===== 1-2. Servicio de reparación: envío, recepción sin OC, factura con OC y XML
set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';
select guardar_solicitud_compra(jsonb_build_object('tipo', 'reparacion', 'vehiculo_id', (select id from vehiculos where codigo='DP151'), 'justificacion', 'Reparar alternador para stock',
  'lineas', jsonb_build_array(jsonb_build_object('articulo_id', 'aaaaaaaa-9999-0000-0000-000000000001', 'cantidad', 1))))->>'numero' as sc;
\set sc '(select id from compras_solicitudes where tipo=''reparacion'')'
select invitar_proveedores(:sc, null, array[(select id from proveedores where nombre like 'Importadora%'), (select id from proveedores where nombre like 'Rectificadora%')], 'Cotizar reparación', current_date + 2);
select registrar_envio_compra(:sc, current_date, 'GR-001', null);

-- ===== 6. El proveedor cotiza desde el portal
set request.jwt.claim.sub = '66666666-6666-6666-6666-666666666666';
do $$ declare r jsonb := portal_inicio(); ok boolean := false; begin
  assert jsonb_array_length(r->'invitaciones') = 1, 'el proveedor ve su invitación';
  assert r->'invitaciones'->0->>'documento' like 'SC-%', 'con el número de la solicitud';
  assert rol_actual() is null, 'el proveedor no es personal interno';
  assert (select count(*) from ordenes_trabajo) = 0 and (select count(*) from vehiculos) = 0, 'no lee las tablas del sistema';
  perform set_config('request.path', '/ordenes_trabajo', true);
  begin perform antes_de_cada_consulta(); exception when others then ok := true; end;
  assert ok, 'la API le bloquea todo lo que no sea el portal';
  perform set_config('request.path', '/rpc/portal_inicio', true);
  perform antes_de_cada_consulta();
end $$;
select portal_cotizar((portal_inicio()->'invitaciones'->0->>'id')::uuid,
  jsonb_build_object('referencia', 'PRO-77', 'plazo', 3, 'precios', (select jsonb_agg(jsonb_build_object('linea_id', l->>'id', 'precio_unitario', 120)) from jsonb_array_elements(portal_inicio()->'invitaciones'->0->'lineas') l)))->>'subtotal';
set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';
do $$ begin assert (select count(*) from compras_cotizaciones) = 1 and (select origen from compras_cotizaciones) = 'proveedor', 'la proforma entra al cuadro comparativo'; end $$;
set request.jwt.claim.sub = '66666666-6666-6666-6666-666666666666';
-- Proforma por su cuenta
select portal_proforma('{"referencia":"PRO-80","descripcion":"Reparación de bomba de agua","unidad_texto":"dc001","items":[{"descripcion":"Reparación bomba de agua","cantidad":1,"precio_unitario":90},{"descripcion":"Kit de sellos","cantidad":2,"precio_unitario":15}]}');

-- Compras elige y recibe sin OC
set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';
select elegir_cotizacion_compra((select id from compras_cotizaciones))->>'estado';
set request.jwt.claim.sub = '66666666-6666-6666-6666-666666666666';
select portal_avance((portal_inicio()->'invitaciones'->0->>'id')::uuid, 'terminado', 'Listo para retirar');
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
select recibir_compra(jsonb_build_object('solicitud_id', :sc, 'documento', 'GR-PROV-5', 'items', (select jsonb_agg(jsonb_build_object('linea_id', id, 'cantidad', 1)) from compras_lineas where solicitud_id = (select id from compras_solicitudes where tipo='reparacion'))))->>'estado';
do $$ begin
  assert (select estado from compras_solicitudes where tipo = 'reparacion') = 'recibido', 'se recibe sin OC';
  assert (select entrada from movimientos_inventario where origen = 'compra' and articulo_id = 'aaaaaaaa-9999-0000-0000-000000000001') = 1, 'el alternador reparado entra al kardex';
  assert (select observacion from movimientos_inventario where origen = 'compra') like 'Reparación SC-%', 'como reparación';
end $$;
-- Pendiente por facturar: solo maestro y compras
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
do $$ declare ok boolean := false; begin
  begin perform pendiente_por_facturar(current_date - 30, current_date); exception when others then ok := true; end;
  assert ok, 'el supervisor no ve el pendiente por facturar';
end $$;
set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';
do $$ declare r jsonb := pendiente_por_facturar(current_date - 30, current_date); begin
  assert (r->>'pendiente')::numeric = 138, 'pendiente por facturar: 120 + IVA';
  assert (r->>'pendiente_terminado')::numeric = 138, 'y está terminado (recibido)';
  assert (r->>'proformas_recibidas')::int = 1, 'una proforma por revisar';
end $$;
-- El proveedor sube su factura; compras la acepta con la OC de Alpwin
set request.jwt.claim.sub = '66666666-6666-6666-6666-666666666666';
select portal_factura((portal_inicio()->'invitaciones'->0->>'id')::uuid, '{"numero":"001-001-000123","fecha":"2026-11-26","valor":138,"ruc":"0995555666001","clave_acceso":"2611202601099555566600110010010000001231234567811","xml":"<factura/>"}');
-- 034: adjuntos de la factura (PDF y XML)
do $$ declare inv uuid := (portal_inicio()->'invitaciones'->0->>'id')::uuid; ok boolean := false; begin
  assert jsonb_array_length(portal_mis_adjuntos()) = 1 and portal_mis_adjuntos()->0->>'tipo' = 'xml', 'el XML de la factura queda adjunto';
  assert portal_ver_adjunto((portal_mis_adjuntos()->0->>'id')::uuid)->>'datos' = '<factura/>', 'el proveedor abre su XML';
  begin perform portal_factura(inv, '{"numero":"001-001-000123","valor":138,"pdf":{"nombre":"f.pdf","datos":"SG9sYQ=="}}'); exception when others then ok := true; end;
  assert ok, 'un archivo que no es PDF se rechaza';
  perform portal_factura(inv, '{"numero":"001-001-000123","fecha":"2026-11-26","valor":138,"xml":"<factura/>","pdf":{"nombre":"factura 123.pdf","datos":"JVBERi0xLjQK","bytes":9}}');
  assert jsonb_array_length(portal_mis_adjuntos()) = 2, 'PDF + XML (el XML anterior queda anulado, no borrado)';
end $$;
reset role;
do $$ begin
  assert (select count(*) from facturas_adjuntos where anulado) = 1, 'el adjunto reemplazado queda anulado';
  assert not exists (select 1 from bitacora_auditoria where tabla = 'facturas_adjuntos' and datos_despues ? 'contenido'), 'la bitácora no copia el archivo';
end $$;
set role authenticated;
set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';
do $$ declare l jsonb := adjuntos_factura(array(select id from proveedor_invitaciones)); begin
  assert jsonb_array_length(l) = 2, 'compras ve los dos archivos';
  assert ver_factura_adjunto((select (x->>'id')::uuid from jsonb_array_elements(l) x where x->>'tipo' = 'pdf'))->>'datos' = 'JVBERi0xLjQK', 'y abre el PDF';
end $$;
set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';
select resolver_factura_proveedor((select id from proveedor_invitaciones where factura_estado = 'por_revisar'), true, null, 'OC-ALP-901');
do $$ declare r jsonb := pendiente_por_facturar(current_date - 30, current_date); begin
  assert (select estado || '|' || oc_numero || '|' || factura_valor from compras_solicitudes where tipo = 'reparacion') = 'facturado|OC-ALP-901|138.00', 'factura aceptada con su OC';
  assert (r->>'pendiente')::numeric = 0 and (r->>'facturado_periodo')::numeric = 138, 'ya no está pendiente y cuenta como facturado';
end $$;
-- Factura con XML de otro RUC: avisa
select guardar_solicitud_compra('{"tipo":"insumo","lineas":[{"descripcion":"Guaipe","cantidad":10}]}')->>'numero';
select guardar_cotizacion_compra(jsonb_build_object('solicitud_id', (select id from compras_solicitudes where tipo='insumo'), 'proveedor_id', (select id from proveedores where nombre like 'Rectificadora%'),
  'precios', (select jsonb_agg(jsonb_build_object('linea_id', id, 'precio_unitario', 2)) from compras_lineas where solicitud_id = (select id from compras_solicitudes where tipo='insumo'))))->>'id';
select elegir_cotizacion_compra((select id from compras_cotizaciones where solicitud_id = (select id from compras_solicitudes where tipo='insumo')))->>'estado';
do $$ begin
  assert (registrar_factura_compra((select id from compras_solicitudes where tipo='insumo'), '{"numero":"F-9","valor":23,"ruc":"0990000000001","oc_numero":"OC-1"}')->>'aviso') like '%RUC%', 'avisa si el RUC del XML no es el del proveedor';
end $$;
-- Proforma propia → nueva solicitud con su cotización
select vincular_proforma((select id from proveedor_proformas), 'nueva_solicitud', null, 'servicio')->>'numero';
do $$ begin
  assert (select subtotal from compras_cotizaciones where origen = 'proveedor' and solicitud_id = (select solicitud_id from proveedor_proformas)) = 120, 'la proforma crea la solicitud con la cotización (90 + 2×15)';
end $$;

-- ===== 5. Rescate en ruta
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select guardar_rescate(jsonb_build_object('vehiculo_id', (select id from vehiculos where codigo='DC001'), 'ubicacion', 'Vía a la Costa km 18', 'falla_reportada', 'No arranca',
  'tecnicos', jsonb_build_array((select id from tecnicos where codigo='M01'))))->>'numero' as rc;
\set rc '(select id from rescates limit 1)'
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
select registrar_bitacora_rescate(:rc, 'salida', 'Salgo con el filtro y herramientas');
select registrar_bitacora_rescate(:rc, 'diagnostico', 'Filtro de aire tapado, motor no aspira');
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
select despachar_rescate(jsonb_build_object('rescate_id', :rc, 'articulo_id', 'aaaaaaaa-9999-0000-0000-000000000002', 'cantidad', 3, 'tecnico_id', (select id from tecnicos where codigo='M01')))->>'saldo';
do $$ declare ok boolean := false; begin
  begin perform despachar_rescate(jsonb_build_object('rescate_id', (select id from rescates limit 1), 'articulo_id', 'aaaaaaaa-9999-0000-0000-000000000002', 'cantidad', 5)); exception when others then ok := true; end;
  assert ok, 'tampoco al rescate se despacha sin saldo';
end $$;
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
select registrar_bitacora_rescate(:rc, 'remolque', 'Se cambió el filtro pero la bomba falla: va remolcada al taller');
do $$ declare ok boolean := false; begin
  assert (select estado from rescates) = 'requiere_taller', 'la bitácora cambia el estado';
  begin perform cerrar_rescate((select id from rescates limit 1), '{"resultado":"requiere_taller"}'); exception when others then ok := true; end;
  assert ok, 'el técnico no cierra el rescate';
end $$;
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
select liquidar_rescate(:rc, (select jsonb_agg(jsonb_build_object('id', id, 'usado', 1)) from rescate_repuestos));
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select cerrar_rescate(:rc, jsonb_build_object('resultado', 'requiere_taller', 'abrir_ot', true, 'horas', jsonb_build_array(jsonb_build_object('tecnico_id', (select id from tecnicos where codigo='M01'), 'horas', 3.5))))->>'ot_numero';
do $$ begin
  assert (select devuelto from rescate_repuestos) = 2, 'liquidación: se usó 1, vuelven 2';
  assert (select saldo from v_saldos_articulo where id = 'aaaaaaaa-9999-0000-0000-000000000002') = 4, 'saldo: 5 − 1 de la OT (anulada, vuelve) − 1 usado en el rescate = 4';
  assert (select estado from rescates) = 'cerrado' and (select ot_numero from v_rescates) like 'OT-%', 'rescate cerrado con su OT';
  assert (select observaciones_recepcion from ordenes_trabajo where id = (select orden_trabajo_id from rescates)) like '%Filtro de aire tapado%', 'la OT trae la bitácora';
  assert (select horas from v_rescates) = 3.5, 'horas reales del técnico';
end $$;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
do $$ begin
  assert (select (x->>'rescates')::numeric from jsonb_array_elements(tablero_mecanica(current_date - 30, current_date)->'unidades') x where x->>'codigo' = 'DC001') = 20, 'el repuesto usado en el rescate es costo de la unidad';
  raise notice 'Fase 9: TODO OK';
end $$;
