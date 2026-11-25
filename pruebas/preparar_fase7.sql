-- Datos para probar Compras (Fase 7). Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP 1
insert into articulos (id, codigo, nombre, tipo, minimo, maximo) values ('aaaaaaaa-7777-0000-0000-000000000001', 'FIL01', 'FILTRO DE ACEITE', 'CONTABLE', 5, 10);
insert into articulos_costos (articulo_id, costo) values ('aaaaaaaa-7777-0000-0000-000000000001', 10);
insert into movimientos_inventario (fecha, articulo_id, entrada, salida, origen) values (current_date - 5, 'aaaaaaaa-7777-0000-0000-000000000001', 2, 0, 'manual');
insert into proveedores (nombre, tipo) values ('Repuestos El Sol', 'repuestos'), ('Importadora Andina', 'repuestos');
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select abrir_ot(jsonb_build_object('id_local','77777777-0000-0000-0000-000000000001','vehiculo_id',(select id from vehiculos where codigo='DP176'),
  'lectura',99100,'motivo_ingreso','correctivo','solicitudes','[{"descripcion":"Cambio de aceite","taller_sugerido":"mecanica"}]'::jsonb))->>'ot_numero';
reset role;
update ordenes_trabajo set inmovilizado = true where id_local = '77777777-0000-0000-0000-000000000001';
