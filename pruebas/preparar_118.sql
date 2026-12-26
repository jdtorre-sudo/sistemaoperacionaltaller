-- Prepara la prueba de pantalla del 118: una batería cambiada en la OT del 117 con la foto instalada subida por el técnico.
-- Antes: reiniciar_bd.sh, preparar_fase13.sql y preparar_117.sql. Datos inventados.
\set ON_ERROR_STOP 1
set role authenticated;
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';  -- bodega
select id as ot from ordenes_trabajo where id_local = 'dddddddd-0117-0000-0000-000000000001' \gset
select registrar_baterias('aaaaaaaa-0117-0000-0000-000000000001', array['RV1001']);
select (despachar_bateria(jsonb_build_object('orden_trabajo_id',:'ot','articulo_id','aaaaaaaa-0117-0000-0000-000000000001','cantidad',1,
  'tecnico_id',(select id from tecnicos where codigo='M01'),'trabajo_id',(select id from ot_trabajos where orden_trabajo_id = :'ot' limit 1),
  'serie_nueva','RV1001','serie_casco','CASCO900','estado_casco','casco','foto_casco','ot/2026/12/casco.jpg')))->>'bateria_movimiento_id' as mov \gset
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';  -- técnico
select foto_bateria_instalada(:'mov', 'ot/2026/12/instalada.jpg');
reset role;
