-- Prueba del 097: el maestro reabre una OT cerrada con una observación.
-- Antes: reiniciar_bd.sh (y todos los scripts hasta el 097). Usa la unidad de prueba DP162.
\set ON_ERROR_STOP 1
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select (abrir_ot(jsonb_build_object('id_local','09709709-0000-0000-0000-00000000000a','vehiculo_id',(select id from vehiculos where codigo='DP162'),
  'lectura',300000,'motivo_ingreso','correctivo','solicitudes','[{"descripcion":"Revisar luces","taller_sugerido":"mecanica"}]'::jsonb))->>'ot_id') as ot \gset
select guardar_trabajo(jsonb_build_object('orden_trabajo_id',:'ot','intervencion_id',(select id from intervenciones where nombre = 'MONTAJE DE ENFRIADOR DE ACEITE' limit 1),
  'cantidad',1,'origen','preventivo','tecnicos',jsonb_build_array(jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='M01'))))) is not null as trabajo;
reset role;
update ot_trabajos set estado = 'terminado' where orden_trabajo_id = :'ot';
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
-- Desde el 100 se pide la revisión de 20 puntos del mecánico para cerrar
select registrar_revision_mecanico(jsonb_build_object('orden_trabajo_id', :'ot', 'items',
  (select jsonb_agg(jsonb_build_object('item', valor, 'grupo', descripcion, 'estado', 'bien')) from listas_valores where lista='checklist_calidad' and taller='mecanica' and activo))) is not null as revision;
select cambiar_estado_ot(:'ot', 'listo_entrega');
-- 128: los cierres de área
select count(cerrar_area_ot(:'ot', x->>'area')) >= 0 as cierres_128 from jsonb_array_elements(cierres_ot(:'ot')) x where (x->>'aplica')::boolean and not (x->>'cerrado')::boolean;
select cambiar_estado_ot(:'ot', 'entregado');

\set ON_ERROR_STOP 0
\echo '--- ESPERADO: el supervisor no puede reabrir'
select reabrir_ot(:'ot', 'Faltó ajustar un faro');
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
\echo '--- ESPERADO: sin observación no se reabre'
select reabrir_ot(:'ot', '  ');
\set ON_ERROR_STOP 1
select reabrir_ot(:'ot', 'Faltó ajustar un faro') = 'listo_entrega' as vuelve_a_listo;
-- 128: al reabrir, los cierres de área quedan anulados con el motivo
reset role;
select count(*) filter (where not anulado) = 0 and count(*) filter (where anulado_motivo = 'OT reabierta: Faltó ajustar un faro') > 0 as cierres_anulados from ot_cierres_area where orden_trabajo_id = :'ot' \gset
\if :cierres_anulados \else \echo 'FALLA: los cierres no se anularon al reabrir' \\ select 1/0; \endif
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
reset role;
select (estado = 'listo_entrega' and fecha_cierre is null and reaperturas = 1 and reabierta_motivo = 'Faltó ajustar un faro'
        and reabierta_por = '00000000-0000-0000-0000-0000000000a1') as bien from ordenes_trabajo where id = :'ot' \gset
\if :bien
\else
  \echo 'FALLA: la OT no quedó bien reabierta'
  select 1/0;
\endif
\echo '--- reabierta se puede trabajar y volver a cerrar'
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select ot_abierta(:'ot') as abierta;
-- 128: los cierres de área
select count(cerrar_area_ot(:'ot', x->>'area')) >= 0 as cierres_128 from jsonb_array_elements(cierres_ot(:'ot')) x where (x->>'aplica')::boolean and not (x->>'cerrado')::boolean;
select cambiar_estado_ot(:'ot', 'entregado');
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
\set ON_ERROR_STOP 0
\echo '--- ESPERADO: no se reabre si la unidad tiene otra OT abierta'
reset role;
insert into ordenes_trabajo (numero, vehiculo_id, estado, motivo_ingreso, lectura, fecha_apertura)
select 'OT-T097-B', id, 'recepcion', 'correctivo', 300001, now() from vehiculos where codigo = 'DP162';
set role authenticated;
select reabrir_ot(:'ot', 'Segundo intento');
\set ON_ERROR_STOP 1
reset role;
select 'Prueba 097: TODO OK' as resultado from ordenes_trabajo where id = :'ot' and reaperturas = 1 and estado = 'entregado';
