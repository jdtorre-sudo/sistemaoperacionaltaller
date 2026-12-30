-- Prueba del 093: la OT de un carro rentado pide una cotización de Ventas ligada para cerrarse.
-- Antes: reiniciar_bd.sh. DP1034 es rentado en los datos de prueba.
\set ON_ERROR_STOP 1
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select (abrir_ot(jsonb_build_object('id_local','09309309-0000-0000-0000-00000000000a','vehiculo_id',(select id from vehiculos where codigo='DP1034'),
  'lectura',50000,'motivo_ingreso','correctivo','solicitudes','[{"descripcion":"Ruido en frenos","taller_sugerido":"mecanica"}]'::jsonb))->>'ot_id') as ot \gset
select guardar_trabajo(jsonb_build_object('orden_trabajo_id',:'ot','intervencion_id',(select id from intervenciones where nombre = 'MONTAJE DE ENFRIADOR DE ACEITE' limit 1),
  'cantidad',1,'origen','preventivo','tecnicos',jsonb_build_array(jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='M01'))))) is not null as trabajo;
reset role;
update ot_trabajos set estado = 'terminado' where orden_trabajo_id = :'ot';
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
-- Desde el 100 se pide la revisión de 20 puntos del mecánico para cerrar
select registrar_revision_mecanico(jsonb_build_object('orden_trabajo_id', :'ot', 'items',
  (select jsonb_agg(jsonb_build_object('item', valor, 'grupo', descripcion, 'estado', 'bien')) from listas_valores where lista='checklist_calidad' and taller='mecanica' and activo))) is not null as revision;
reset role;
-- Cotizaciones de Ventas: una de la unidad, una del cliente sin unidad, una rechazada
insert into ventas_cotizaciones (id, numero, cliente_id, vehiculo_id, estado, total)
select '09309309-1111-0000-0000-000000000001', 'CV-T093-1', cliente_id, id, 'aceptada', 120 from vehiculos where codigo = 'DP1034';
insert into ventas_cotizaciones (id, numero, cliente_id, vehiculo_texto, estado, total)
select '09309309-1111-0000-0000-000000000002', 'CV-T093-2', cliente_id, 'Unidad del cliente', 'enviada', 80 from vehiculos where codigo = 'DP1034';
insert into ventas_cotizaciones (id, numero, cliente_id, vehiculo_id, estado, total)
select '09309309-1111-0000-0000-000000000003', 'CV-T093-3', cliente_id, id, 'rechazada', 99 from vehiculos where codigo = 'DP1034';

set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
\echo '--- la condición de cotización aplica y falta'
select x->>'ok' as ok_debe_ser_false from jsonb_array_elements(condiciones_cierre_ot(:'ot')) x where x->>'k' = 'cotizacion' and (x->>'aplica')::boolean;
\set ON_ERROR_STOP 0
\echo '--- ESPERADO: no se cierra sin cotización'
select cambiar_estado_ot(:'ot', 'entregado');
\echo '--- ESPERADO: la rechazada no se liga'
select ligar_cotizacion_ot(:'ot', '09309309-1111-0000-0000-000000000003');
\echo '--- ESPERADO: el supervisor no autoriza cerrar sin cotización'
select ot_sin_cotizacion(:'ot', 'Garantía');
\set ON_ERROR_STOP 1
select count(*) as candidatas_debe_ser_2 from cotizaciones_para_ot(:'ot');
select ligar_cotizacion_ot(:'ot', '09309309-1111-0000-0000-000000000002');
select bool_and((x->>'ok')::boolean) as todas_ok from jsonb_array_elements(condiciones_cierre_ot(:'ot')) x where x->>'k' not like 'cierre\_%' \gset
\if :todas_ok
\else
  \echo 'FALLA: con la cotización ligada debería poder cerrar'
  select 1/0;
\endif
-- quitarla (con motivo) vuelve a bloquear; la excepción del gerente desbloquea
select desligar_cotizacion_ot('09309309-1111-0000-0000-000000000002', 'Era de otro trabajo');
select x->>'ok' as ok_otra_vez_false from jsonb_array_elements(condiciones_cierre_ot(:'ot')) x where x->>'k' = 'cotizacion';
reset role;
select observacion like '%se quitó de la%Era de otro trabajo%' as motivo_guardado from ventas_cotizaciones where numero = 'CV-T093-2';
set role authenticated;
set request.jwt.claim.sub = '88888888-8888-8888-8888-888888888888';
select ot_sin_cotizacion(:'ot', 'Garantía del trabajo anterior');
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select x->>'ok' as ok_por_excepcion from jsonb_array_elements(condiciones_cierre_ot(:'ot')) x where x->>'k' = 'cotizacion';
set request.jwt.claim.sub = '88888888-8888-8888-8888-888888888888';
select ot_sin_cotizacion(:'ot', null);
-- Ventas también liga
set request.jwt.claim.sub = '99999999-9999-9999-9999-999999999999';
select ligar_cotizacion_ot(:'ot', '09309309-1111-0000-0000-000000000001');
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
-- 128: los cierres de área
select count(cerrar_area_ot(:'ot', x->>'area')) >= 0 as cierres_128 from jsonb_array_elements(cierres_ot(:'ot')) x where (x->>'aplica')::boolean and not (x->>'cerrado')::boolean;
select cambiar_estado_ot(:'ot', 'entregado');
reset role;
select estado as entregado from ordenes_trabajo where id = :'ot';
\set ON_ERROR_STOP 0
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
\echo '--- ESPERADO: con la OT cerrada no se quita la cotización'
select desligar_cotizacion_ot('09309309-1111-0000-0000-000000000001', 'x x x');
\set ON_ERROR_STOP 1
reset role;
-- Una OT de flota propia no pide cotización
select count(*) as propia_no_aplica_0 from ordenes_trabajo o, jsonb_array_elements(condiciones_cierre_ot(o.id)) x
 where o.vehiculo_id = (select id from vehiculos where propiedad = 'propio' limit 1) and x->>'k' = 'cotizacion' and (x->>'aplica')::boolean;
\echo 'PRUEBA 093 OK'
