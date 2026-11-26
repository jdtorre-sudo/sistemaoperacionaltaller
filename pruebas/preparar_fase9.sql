-- Datos para probar la Fase 9 en el navegador. Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP 1
insert into articulos (id, codigo, nombre, tipo) values ('aaaaaaaa-9999-0000-0000-000000000001', 'ALT01', 'ALTERNADOR 24V', 'CONTABLE'),
                                                       ('aaaaaaaa-9999-0000-0000-000000000002', 'FIL09', 'FILTRO DE AIRE', 'CONTABLE');
insert into articulos_costos (articulo_id, costo) values ('aaaaaaaa-9999-0000-0000-000000000001', 200), ('aaaaaaaa-9999-0000-0000-000000000002', 20);
insert into movimientos_inventario (fecha, articulo_id, entrada, salida, origen) values (current_date - 3, 'aaaaaaaa-9999-0000-0000-000000000002', 5, 0, 'manual');
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select abrir_ot(jsonb_build_object('id_local','99999999-0000-0000-0000-000000000001','vehiculo_id',(select id from vehiculos where codigo='DP176'),'lectura',99100,'motivo_ingreso','correctivo',
  'solicitudes','[{"descripcion":"Filtro","taller_sugerido":"mecanica"}]'::jsonb))->>'ot_numero';
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
select despachar_repuesto(jsonb_build_object('orden_trabajo_id', (select id from ordenes_trabajo where id_local='99999999-0000-0000-0000-000000000001'),
  'articulo_id', 'aaaaaaaa-9999-0000-0000-000000000002', 'cantidad', 2, 'tecnico_id', (select id from tecnicos where codigo='M01'), 'taller', 'mecanica'))->>'saldo';
