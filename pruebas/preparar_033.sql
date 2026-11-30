-- Datos para probar el 033 en el navegador. Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP 1
insert into articulos (id, codigo, nombre, tipo, subcentro) values
  ('aaaaaaaa-3333-0000-0000-000000000001', 'SAE15W40', 'ACEITE SAE 15W40 (GL)', 'CONTABLE', 'PREVENTIVO'),
  ('aaaaaaaa-3333-0000-0000-000000000002', 'PENETRANTE', 'PENETRANTE', 'CONTABLE', null),
  ('aaaaaaaa-3333-0000-0000-000000000003', 'GUAIPE', 'GUAIPE', 'EXTRACONTABLE', null);
insert into articulos_costos (articulo_id, costo) values ('aaaaaaaa-3333-0000-0000-000000000001', 20), ('aaaaaaaa-3333-0000-0000-000000000002', 4);
insert into saldo_inicial (articulo_id, conteo_fisico) values ('aaaaaaaa-3333-0000-0000-000000000001', 100), ('aaaaaaaa-3333-0000-0000-000000000002', 50), ('aaaaaaaa-3333-0000-0000-000000000003', 30);
insert into proveedores (id, nombre, tipo, nombre_comercial) values ('bbbbbbbb-3333-0000-0000-000000000001', 'VERGARA OTTO LUGO', 'taller_externo', 'TRUCKING');
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select abrir_ot(jsonb_build_object('id_local','33333333-0000-0000-0000-000000000033','vehiculo_id',(select id from vehiculos where codigo='DP176'),'lectura',99999,'motivo_ingreso','correctivo',
  'solicitudes','[{"descripcion":"Revisar frenos","taller_sugerido":"mecanica"}]'::jsonb))->>'ot_numero' as ot;
