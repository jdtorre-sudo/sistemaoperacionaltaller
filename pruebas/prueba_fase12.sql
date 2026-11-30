-- Prueba de la Fase 12: gerente, ventas, parados, cuadrilla, tablero del día y cartera. Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP 1
insert into articulos (id, codigo, nombre, tipo) values ('aaaaaaaa-1212-0000-0000-000000000001', 'FIL12', 'FILTRO DE ACEITE HINO', 'CONTABLE'),
                                                       ('aaaaaaaa-1212-0000-0000-000000000002', 'LLA12', 'LLANTA 11R22.5', 'CONTABLE');
insert into articulos_costos (articulo_id, costo) values ('aaaaaaaa-1212-0000-0000-000000000001', 10), ('aaaaaaaa-1212-0000-0000-000000000002', 300);
select asignar_lineas_venta() >= 2 as lineas_asignadas;
update configuracion set valor = '20' where clave = 'venta_costo_hora_mecanica';
insert into clientes (nombre, ruc, tipo) values ('Transportes Externos S.A.', '0999999999001', 'empresa');
set role authenticated;

-- ===== Roles
set request.jwt.claim.sub = '88888888-8888-8888-8888-888888888888';
do $$ declare ok boolean := false; begin
  assert tiene_permiso('ver_costos') and tiene_permiso('cartera') and es_jefe() and not es_maestro(), 'el gerente ve costos y cartera, no es maestro';
  assert not tiene_permiso('editar_catalogos'), 'el gerente no cambia Maestros';
  begin update lineas_venta set margen_objetivo = 50 where codigo = 'REP'; exception when others then ok := true; end;
  assert ok or (select margen_objetivo from lineas_venta where codigo = 'REP') = 30, 'el gerente no cambia los márgenes';
end $$;

-- ===== Ventas
set request.jwt.claim.sub = '99999999-9999-9999-9999-999999999999';
do $$ begin
  assert (select linea from v_articulos_venta where codigo = 'FIL12') = 'Filtros' and (select linea from v_articulos_venta where codigo = 'LLA12') = 'Llantas', 'líneas por palabras';
  assert (select precio_lista from v_articulos_venta where codigo = 'FIL12') = 15.40, 'filtro: 10 ÷ (1 − 35 %) = 15,38 → redondeo 15,40';
  assert (select costo from v_articulos_venta where codigo = 'FIL12') is null, 'Ventas no ve el costo';
  assert (select count(*) from cartera_documentos) = 0, 'Ventas no ve la cartera';
end $$;
\set cli '(select id from clientes where ruc = ''0999999999001'')'
select guardar_cotizacion_venta(jsonb_build_object('cliente_id', :cli, 'vehiculo_texto', 'Camión HINO GBA-1234', 'lineas', jsonb_build_array(
  jsonb_build_object('tipo','articulo','articulo_id','aaaaaaaa-1212-0000-0000-000000000001','cantidad',2),
  jsonb_build_object('tipo','articulo','articulo_id','aaaaaaaa-1212-0000-0000-000000000002','cantidad',1,'descuento_pct',5),
  jsonb_build_object('tipo','trabajo','intervencion_id',(select i.id from intervenciones i join sistemas s on s.id = i.sistema_id where s.taller='mecanica' and i.horas_estandar = 2 limit 1),'cantidad',1),
  jsonb_build_object('tipo','libre','descripcion','Traslado de la unidad','cantidad',1,'precio',25))))->>'numero' as cotizacion;
do $$ declare q record; ok boolean := false; begin
  select * into q from v_ventas_cotizaciones limit 1;
  assert (select precio_lista from v_ventas_lineas where descripcion like 'LLA12%') = 365.90, 'llanta: 300 ÷ (1 − 18 %) = 365,85 → 365,90';
  assert (select precio_unitario from v_ventas_lineas where descripcion like 'LLA12%') = 347.61, 'con 5 % de descuento';
  assert (select precio_lista from v_ventas_lineas where tipo = 'trabajo') = 30, 'mano de obra: 2 h × $15 de la tarifa = $30 (el precio de la hora ya trae la ganancia)';
  assert q.con_descuento and q.costo is null, 'tiene descuento; Ventas no ve el costo';
  -- descuento que deja la línea sin rentabilidad
  begin perform guardar_cotizacion_venta(jsonb_build_object('cliente_id', q.cliente_id, 'vehiculo_texto', 'X', 'lineas', jsonb_build_array(
    jsonb_build_object('tipo','articulo','articulo_id','aaaaaaaa-1212-0000-0000-000000000002','cantidad',1,'descuento_pct',15))));
  exception when others then ok := true; end;
  assert ok, 'no deja bajar del margen mínimo de llantas (8 %)';
end $$;
select enviar_cotizacion_venta((select id from ventas_cotizaciones limit 1)) as al_enviar;
do $$ declare ok boolean := false; begin
  assert (select estado from ventas_cotizaciones limit 1) = 'por_aprobar', 'con descuento queda por aprobar';
  begin perform aprobar_descuento_venta((select id from ventas_cotizaciones limit 1), true); exception when others then ok := true; end;
  assert ok, 'Ventas no aprueba su propio descuento';
end $$;
set request.jwt.claim.sub = '88888888-8888-8888-8888-888888888888';
select aprobar_descuento_venta((select id from ventas_cotizaciones limit 1), true, 'Cliente frecuente');
do $$ begin assert (select margen_pct from v_ventas_cotizaciones limit 1) > 0, 'el gerente ve el margen'; end $$;
set request.jwt.claim.sub = '99999999-9999-9999-9999-999999999999';
select responder_cotizacion_venta((select id from ventas_cotizaciones limit 1), true);
select registrar_factura_venta((select id from ventas_cotizaciones limit 1), '001-002-000004567', current_date);
do $$ begin
  assert (select estado from ventas_cotizaciones limit 1) = 'facturada', 'facturada';
  assert ((tablero_ventas(current_date - 30, current_date))->>'facturado')::numeric > 0, 'tablero de ventas';
end $$;

-- ===== Parados y flota
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
\set veh '(select id from vehiculos where codigo = ''DP176'')'
select guardar_parado(jsonb_build_object('vehiculo_id', :veh, 'tipo_id', (select id from parados_tipos where nombre = 'MISCELÁNEA'), 'categoria', 'FRENOS',
  'fecha_parada', current_date - 8, 'pronostico_inicial', current_date - 2, 'responsable', 'BOLÍVAR', 'observacion', 'Revestimiento de zapatas')) is not null;
do $$ declare ok boolean := false; begin
  assert (select estado from vehiculos where codigo = 'DP176') = 'parado', 'la unidad queda parada';
  assert (select dias_parado from v_parados limit 1) = 8 and (select atraso from v_parados limit 1) = 3, '8 días parado, 3 de atraso (estándar 5)';
  assert (select lucro_cesante from v_parados limit 1) = 8 * 13.87, 'lucro cesante = días × 13,87';
  begin perform guardar_parado(jsonb_build_object('vehiculo_id', (select id from vehiculos where codigo = 'DP176'), 'tipo_id', (select id from parados_tipos limit 1))); exception when others then ok := true; end;
  assert ok, 'no se duplica una unidad ya parada';
end $$;
select guardar_parado(jsonb_build_object('id', (select id from parados limit 1), 'tipo_id', (select id from parados_tipos where nombre = 'MISCELÁNEA'), 'categoria', 'FRENOS',
  'pronostico_inicial', current_date - 2, 'pronostico_actual', current_date + 3, 'seguimiento', 'Llegaron las zapatas')) is not null;
do $$ begin assert (select count(*) from parados_seguimiento) = 3, 'entrada + cambio de pronóstico + seguimiento'; end $$;
select liberar_parado((select id from parados limit 1), 'Reparada');
do $$ begin
  assert (select estado from vehiculos where codigo = 'DP176') in ('activo','disponible'), 'sale de parados';
  assert jsonb_array_length(ficha_vehiculo((select id from vehiculos where codigo = 'DP176'))->'parados') = 1, 'la ficha muestra el parado';
end $$;

-- ===== Cuadrilla
reset role;
update vehiculos set conductor_asignado_id = null, estado = 'activo' where codigo in ('DP176', 'DP1034');
update vehiculos set propiedad = 'propio', cliente_id = null where codigo = 'DP1034';
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
do $$ begin assert (select count(*) from v_cuadrilla_pendientes where codigo in ('DP176','DP1034')) = 2, 'unidades sin chofer y no paradas por atacar'; end $$;
select crear_recorrido(jsonb_build_object('lugar', 'Patio norte', 'vehiculos', jsonb_build_array((select id from vehiculos where codigo='DP176'), (select id from vehiculos where codigo='DP1034')))) is not null;
set request.jwt.claim.sub = '55555555-5555-5555-5555-555555555555';
select registrar_revision_cuadrilla(jsonb_build_object('id_local', gen_random_uuid(), 'recorrido_id', (select id from cuadrilla_recorridos), 'vehiculo_id', (select id from vehiculos where codigo='DP176'),
  'resultado', 'lista', 'checklist', '[]'::jsonb))->>'resultado';
select registrar_revision_cuadrilla(jsonb_build_object('id_local', gen_random_uuid(), 'recorrido_id', (select id from cuadrilla_recorridos), 'vehiculo_id', (select id from vehiculos where codigo='DP1034'),
  'resultado', 'no_apta', 'observacion', 'Fuga de aceite en el motor', 'parado', jsonb_build_object('categoria', 'MOTOR')))->>'parado_id' is not null as parado;
do $$ begin
  assert (select estado from vehiculos where codigo = 'DP176') = 'disponible', 'lista → disponible para asignación';
  assert (select estado from vehiculos where codigo = 'DP1034') = 'parado', 'no apta → parada';
  assert (select origen from parados where estado = 'parado') = 'cuadrilla', 'entra a parados desde la cuadrilla';
end $$;
reset role;
update vehiculos set conductor_asignado_id = (select id from conductores limit 1) where codigo = 'DP176';
do $$ begin assert (select estado from vehiculos where codigo = 'DP176') = 'activo', 'al asignar chofer pasa a activo'; end $$;
set role authenticated;

-- ===== Tablero del día y llamados
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select registrar_llamado((select id from vehiculos where codigo='DP176'), 'Revisar frenos')->>'llamados';
select registrar_llamado((select id from vehiculos where codigo='DP176'))->>'llamados' as segundo_llamado;
do $$ begin assert jsonb_array_length(tablero_dia()->'llamados') = 1 and (tablero_dia()->'llamados'->0->>'llamados')::int = 2, '2do llamado'; end $$;
select abrir_ot(jsonb_build_object('id_local', gen_random_uuid(), 'vehiculo_id', (select id from vehiculos where codigo='DP176'), 'lectura', 999999, 'motivo_ingreso', 'preventivo'))->>'ot_numero';
do $$ declare t jsonb := tablero_dia(); begin
  assert jsonb_array_length(t->'llamados') = 0, 'al abrir la OT el llamado se cierra';
  assert (select count(*) from jsonb_array_elements(t->'filas') f where f->>'codigo' = 'DP176' and f->>'programa' = 'programado' and f->>'estado_taller' = 'EN ATENCIÓN') = 1, 'OT en el tablero, programada';
  assert (t->>'parados_total')::int = 1, 'un parado';
end $$;
select datos_tablero_ot((select id from ordenes_trabajo where vehiculo_id = (select id from vehiculos where codigo='DP176') and estado <> 'entregado'), '{"locacion":"LAVADORA","prioridad_flota":"PR. PESCA"}');
do $$ begin assert (select count(*) from jsonb_array_elements(tablero_dia()->'filas') f where f->>'locacion' = 'LAVADORA') = 1, 'locación editada'; end $$;

-- ===== Cartera
do $$ begin assert (select count(*) from cartera_documentos) = 0, 'el supervisor no ve la cartera'; end $$;
reset role;
update proveedores set tipo_contribuyente = 'persona_natural_obligada', concepto_retencion = 'servicios', dias_credito = 15, criticidad = 'A' where nombre like 'Importadora%';
-- Un tercero de OT ya facturado
insert into ot_terceros (orden_trabajo_id, numero_linea, descripcion, taller, proveedor_id, estado, monto_aprobado, factura_numero, factura_valor, factura_fecha, oc_numero)
values ((select id from ordenes_trabajo limit 1), 1, 'Rectificación de cabezote', 'mecanica', (select id from proveedores where nombre like 'Importadora%'), 'facturado', 230, '001-001-000777', 230, current_date - 20, 'OC-55');
set role authenticated;
set request.jwt.claim.sub = '88888888-8888-8888-8888-888888888888';
select sincronizar_cartera() as traidas;
do $$ declare d cartera_documentos; begin
  select * into d from cartera_documentos where numero_factura = '001-001-000777';
  assert d.subtotal = 200 and d.iva = 30, 'base 200 + IVA 30';
  assert d.ret_renta = 5.50 and d.ret_iva = 21, 'retención: 2,75 % de 200 = 5,50; 70 % del IVA = 21';
  assert d.valor_pagar = 203.50, 'a pagar 230 − 5,50 − 21';
  assert d.vencimiento = current_date - 5 and d.criticidad = 'A', 'vence a 15 días (ya vencida), criticidad A del proveedor';
  assert (tablero_cartera()->>'vencido')::numeric = 203.50, 'vencido';
end $$;
select registrar_documento_cartera(jsonb_build_object('proveedor_id', (select id from proveedores where nombre like 'Rectificadora%'), 'numero', '002-001-000045', 'fecha', current_date, 'total', 115, 'oc_numero', 'OC-56')) is not null;
select programar_pagos(array(select id from cartera_documentos), current_date + 3)->>'documentos' as programadas;
select aprobar_plan_pagos((select id from cartera_planes));
select registrar_pago_cartera(array(select id from cartera_documentos where numero_factura = '001-001-000777'), current_date, 'TRF-889');
do $$ begin
  assert (select estado from cartera_documentos where numero_factura = '001-001-000777') = 'pagada', 'pagada';
  assert (select estado from cartera_documentos where numero_factura = '002-001-000045') = 'programada', 'la otra sigue programada';
  assert (select estado from cartera_planes) = 'aprobado', 'plan aprobado';
end $$;
reset role;
select 'PRUEBA FASE 12 OK';
