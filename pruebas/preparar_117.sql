-- Prepara la prueba de pantalla del 117: batería y filtro inventados, OT abierta del DP176 con un trabajo. Antes: reiniciar_bd.sh + preparar_fase13.sql.
\set ON_ERROR_STOP 1
insert into articulos (id, codigo, nombre, tipo) values
  ('aaaaaaaa-0117-0000-0000-000000000001', 'BAT-T117', 'BATERIA 12V 27 PLACAS PRUEBA', 'CONTABLE'),
  ('aaaaaaaa-0117-0000-0000-000000000002', 'FIL-T117', 'FILTRO DE ACEITE PRUEBA 117', 'CONTABLE');
insert into articulos_costos (articulo_id, costo) values ('aaaaaaaa-0117-0000-0000-000000000001', 120), ('aaaaaaaa-0117-0000-0000-000000000002', 10);
insert into saldo_inicial (articulo_id, conteo_fisico) values ('aaaaaaaa-0117-0000-0000-000000000001', 3), ('aaaaaaaa-0117-0000-0000-000000000002', 5);

set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';  -- supervisor
select (abrir_ot(jsonb_build_object('id_local','dddddddd-0117-0000-0000-000000000001',
  'vehiculo_id',(select id from vehiculos where codigo='DP176'),'lectura',999999,'motivo_ingreso','correctivo'))->>'ot_id') as ot \gset
select guardar_trabajo(jsonb_build_object('orden_trabajo_id',:'ot',
  'intervencion_id',(select i.id from intervenciones i join sistemas s on s.id = i.sistema_id where s.taller = 'mecanica' limit 1),
  'cantidad',1,'origen','preventivo','tecnicos',jsonb_build_array(jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='M01')))))->>'trabajo_id' as trabajo \gset

reset role;
