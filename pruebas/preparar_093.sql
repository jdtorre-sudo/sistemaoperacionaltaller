-- Prepara la prueba de pantalla del 093: OT de DP1034 (rentado) con su trabajo terminado y 3 cotizaciones de Ventas.
-- Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP 1
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select (abrir_ot(jsonb_build_object('id_local','09309309-0000-0000-0000-00000000000a','vehiculo_id',(select id from vehiculos where codigo='DP1034'),
  'lectura',50000,'motivo_ingreso','correctivo','solicitudes','[{"descripcion":"Ruido en frenos","taller_sugerido":"mecanica"}]'::jsonb))->>'ot_id') as ot \gset
\echo :ot
select guardar_trabajo(jsonb_build_object('orden_trabajo_id',:'ot','intervencion_id',(select id from intervenciones where nombre = 'MONTAJE DE ENFRIADOR DE ACEITE' limit 1),
  'cantidad',1,'origen','preventivo','tecnicos',jsonb_build_array(jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='M01'))))) is not null as trabajo;
reset role;
update ot_trabajos set estado = 'terminado' where orden_trabajo_id = :'ot';
-- Cotizaciones de Ventas: una de la unidad, una del cliente sin unidad, una rechazada
insert into ventas_cotizaciones (id, numero, cliente_id, vehiculo_id, estado, total)
select '09309309-1111-0000-0000-000000000001', 'CV-T093-1', cliente_id, id, 'aceptada', 120 from vehiculos where codigo = 'DP1034';
insert into ventas_cotizaciones (id, numero, cliente_id, vehiculo_texto, estado, total)
select '09309309-1111-0000-0000-000000000002', 'CV-T093-2', cliente_id, 'Unidad del cliente', 'enviada', 80 from vehiculos where codigo = 'DP1034';
insert into ventas_cotizaciones (id, numero, cliente_id, vehiculo_id, estado, total)
select '09309309-1111-0000-0000-000000000003', 'CV-T093-3', cliente_id, id, 'rechazada', 99 from vehiculos where codigo = 'DP1034';

set role authenticated;
