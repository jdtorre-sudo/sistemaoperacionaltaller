-- Datos para probar el taller de fricción en el navegador. Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP 1
insert into articulos (id, codigo, nombre, tipo) values
  ('aaaaaaaa-2727-0000-0000-000000000001', 'BANDA-ZAP', 'BANDA PARA ZAPATA 7"', 'CONTABLE'),
  ('aaaaaaaa-2727-0000-0000-000000000002', 'REMACHE', 'REMACHE DE COBRE', 'CONTABLE'),
  ('aaaaaaaa-2727-0000-0000-000000000003', 'ZAP-REC', 'ZAPATA DE FRENO RECONSTRUIDA', 'EXTRACONTABLE');
insert into articulos_costos (articulo_id, costo) values ('aaaaaaaa-2727-0000-0000-000000000001', 15), ('aaaaaaaa-2727-0000-0000-000000000002', 0.10);
insert into saldo_inicial (articulo_id, conteo_fisico) values ('aaaaaaaa-2727-0000-0000-000000000001', 20), ('aaaaaaaa-2727-0000-0000-000000000002', 500);
update tecnicos set especialidad = 'friccion' where usuario_id = '22222222-2222-2222-2222-222222222222';
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select abrir_ot(jsonb_build_object('id_local','27272727-0000-0000-0000-000000000001','vehiculo_id',(select id from vehiculos where codigo='DP176'),'lectura',99950,'motivo_ingreso','correctivo',
  'solicitudes','[{"descripcion":"Frenos","taller_sugerido":"mecanica"}]'::jsonb))->>'ot_numero';
reset role;
