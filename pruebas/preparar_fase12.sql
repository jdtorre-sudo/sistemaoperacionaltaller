-- Datos para probar la Fase 12 en el navegador. Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP 1
insert into articulos (id, codigo, nombre, tipo) values ('aaaaaaaa-1212-0000-0000-000000000001', 'FIL12', 'FILTRO DE ACEITE HINO', 'CONTABLE'),
                                                       ('aaaaaaaa-1212-0000-0000-000000000002', 'LLA12', 'LLANTA 11R22.5', 'CONTABLE');
insert into articulos_costos (articulo_id, costo) values ('aaaaaaaa-1212-0000-0000-000000000001', 10), ('aaaaaaaa-1212-0000-0000-000000000002', 300);
select asignar_lineas_venta();
update configuracion set valor = '20' where clave = 'venta_costo_hora_mecanica';
update vehiculos set conductor_asignado_id = null, propiedad = 'propio', cliente_id = null where codigo = 'DP1034';
update proveedores set tipo_contribuyente = 'persona_natural_obligada', concepto_retencion = 'servicios', dias_credito = 15, criticidad = 'A' where nombre like 'Importadora%';
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select abrir_ot(jsonb_build_object('id_local','12121212-0000-0000-0000-000000000001','vehiculo_id',(select id from vehiculos where codigo='DP176'),'lectura',99900,'motivo_ingreso','correctivo',
  'solicitudes','[{"descripcion":"Ruido en frenos","taller_sugerido":"mecanica"}]'::jsonb))->>'ot_numero';
reset role;
insert into ot_terceros (orden_trabajo_id, numero_linea, descripcion, taller, proveedor_id, estado, monto_aprobado, factura_numero, factura_valor, factura_fecha)
values ((select id from ordenes_trabajo limit 1), 1, 'Rectificación de cabezote', 'mecanica', (select id from proveedores where nombre like 'Importadora%'), 'facturado', 230, '001-001-000777', 230, current_date - 20);
