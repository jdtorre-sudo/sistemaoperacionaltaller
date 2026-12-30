-- Prueba de la Fase 4: terceros con cotizaciones y aprobación (semana y monto), control de calidad,
-- acta de entrega, cierre de la OT y costos. Base recién creada con datos de ejemplo y usuarios_prueba.sql.
\set ON_ERROR_STOP 1
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';  -- supervisor
select abrir_ot(jsonb_build_object('id_local','abababab-0000-0000-0000-000000000001','vehiculo_id',(select id from vehiculos where codigo='DP176'),
  'lectura',99000,'motivo_ingreso','correctivo','solicitudes','[{"descripcion":"Frenos largos","taller_sugerido":"mecanica"}]'::jsonb))->>'ot_numero' as ot;
select id as ot from ordenes_trabajo where id_local='abababab-0000-0000-0000-000000000001' \gset
select guardar_trabajo(jsonb_build_object('orden_trabajo_id',:'ot','intervencion_id',(select id from intervenciones where nombre like 'CAMBIO DE KIT DE EMBRAGUE%' limit 1),
  'cantidad',1,'origen','chofer','solicitud_id',(select id from ot_solicitudes where orden_trabajo_id=:'ot'),
  'tecnicos',jsonb_build_array(jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='M01')))))->>'horas_estandar' as horas;
select id as trabajo from ot_trabajos where orden_trabajo_id=:'ot' \gset
select id as prov1 from proveedores order by nombre limit 1 \gset
select id as prov2 from proveedores order by nombre offset 1 limit 1 \gset

-- ===== Terceros
select guardar_tercero(jsonb_build_object('orden_trabajo_id',:'ot','descripcion','Rectificar volante','trabajo_id',:'trabajo','proveedor_id',:'prov1')) as t1 \gset
select guardar_cotizacion(jsonb_build_object('tercero_id',:'t1','proveedor_id',:'prov1','subtotal',200,'plazo_dias',3)) as c1 \gset
select guardar_cotizacion(jsonb_build_object('tercero_id',:'t1','proveedor_id',:'prov2','subtotal',180,'plazo_dias',5,'garantia','30 días')) as c2 \gset
select numero_linea, taller, estado, jsonb_array_length(cotizaciones) as cotizaciones, cotizaciones->0->>'total' as mas_barata_207 from v_ot_terceros where id=:'t1';
select aprobar_cotizacion(:'c2')->>'semana' as aprobados_semana_1;
\echo '--- ESPERADO: ya aprobada, no admite otra cotización'
\set ON_ERROR_STOP 0
select guardar_cotizacion(jsonb_build_object('tercero_id',:'t1','proveedor_id',:'prov1','subtotal',1));
\set ON_ERROR_STOP 1
select seguimiento_tercero(:'t1', '{"oc_numero":"OC-1","fecha_salida":"2026-11-20"}'::jsonb) as en_taller;
\echo '--- ESPERADO: retorno antes de la salida'
\set ON_ERROR_STOP 0
select seguimiento_tercero(:'t1', '{"fecha_salida":"2026-11-20","fecha_retorno":"2026-11-19"}'::jsonb);
\set ON_ERROR_STOP 1
select seguimiento_tercero(:'t1', '{"oc_numero":"OC-1","fecha_salida":"2026-11-20","fecha_retorno":"2026-11-22","factura_numero":"F-9","factura_valor":215,"garantia_dias":30}'::jsonb) as facturado;
-- Monto mayor al del supervisor ($300)
select guardar_tercero(jsonb_build_object('orden_trabajo_id',:'ot','descripcion','Reparar caja','taller','mecanica')) as t2 \gset
select guardar_cotizacion(jsonb_build_object('tercero_id',:'t2','proveedor_id',:'prov1','subtotal',500)) as c3 \gset
\echo '--- ESPERADO: supera el monto del supervisor'
\set ON_ERROR_STOP 0
select aprobar_cotizacion(:'c3');
\set ON_ERROR_STOP 1
-- Límite semanal (2): segundo trabajo (barato) sí; el tercero ya no para el supervisor
select guardar_tercero(jsonb_build_object('orden_trabajo_id',:'ot','descripcion','Tornear tambor','taller','mecanica')) as t3 \gset
select guardar_cotizacion(jsonb_build_object('tercero_id',:'t3','proveedor_id',:'prov1','subtotal',50)) as c4 \gset
select aprobar_cotizacion(:'c4')->>'semana' as aprobados_semana_2;
select guardar_tercero(jsonb_build_object('orden_trabajo_id',:'ot','descripcion','Soldar tanque','taller','soldadura')) as t4 \gset
select guardar_cotizacion(jsonb_build_object('tercero_id',:'t4','proveedor_id',:'prov2','subtotal',40)) as c5 \gset
\echo '--- ESPERADO: límite semanal alcanzado para el supervisor'
\set ON_ERROR_STOP 0
select aprobar_cotizacion(:'c5');
\set ON_ERROR_STOP 1
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';  -- maestro sí aprueba
select aprobar_cotizacion(:'c5')->>'nivel' as nivel_maestro;
select aprobar_cotizacion(:'c3')->>'nivel' as monto_maestro;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select anular_tercero(:'t2', 'Se reparó en el taller');
select seguimiento_tercero(:'t3', '{"fecha_salida":"2026-11-21","fecha_retorno":"2026-11-22"}'::jsonb) as retornado;
select seguimiento_tercero(:'t4', '{"fecha_salida":"2026-11-21","fecha_retorno":"2026-11-22"}'::jsonb) as retornado;

-- ===== Control de calidad
\echo '--- ESPERADO: trabajo en proceso, no se aprueba el control'
update ot_trabajos set estado = 'en_proceso' where id = :'trabajo';
\set ON_ERROR_STOP 0
select registrar_control_calidad(jsonb_build_object('orden_trabajo_id',:'ot','taller','mecanica','resultado','aprobado','items','[]'::jsonb));
\set ON_ERROR_STOP 1
update ot_trabajos set estado = 'terminado' where id = :'trabajo';
\echo '--- ESPERADO: punto del checklist sin OK'
\set ON_ERROR_STOP 0
select registrar_control_calidad(jsonb_build_object('orden_trabajo_id',:'ot','taller','mecanica','resultado','aprobado','items','[{"item":"Prueba de ruta","ok":false}]'::jsonb));
\set ON_ERROR_STOP 1
-- Rechazo: el trabajo vuelve a en proceso
select registrar_control_calidad(jsonb_build_object('orden_trabajo_id',:'ot','taller','mecanica','resultado','rechazado','trabajo_id',:'trabajo','motivo','Ruido al embragar')) is not null as rechazo;
select estado as en_proceso from ot_trabajos where id=:'trabajo';
update ot_trabajos set estado = 'terminado' where id = :'trabajo';
select registrar_control_calidad(jsonb_build_object('orden_trabajo_id',:'ot','taller','mecanica','resultado','aprobado','items','[{"item":"Prueba de ruta","ok":true}]'::jsonb)) is not null as aprobado;
-- 128: los cierres de mecánica, soldadura y bodega (los hace el maestro)
select count(cerrar_area_ot(:'ot', x->>'area')) >= 0 as cierres_128 from jsonb_array_elements(cierres_ot(:'ot')) x where (x->>'aplica')::boolean and not (x->>'cerrado')::boolean;
\echo '--- condiciones de cierre (falta el acta)'
select x->>'n' as condicion, x->>'ok' as ok from jsonb_array_elements(condiciones_cierre_ot(:'ot')) x;
\echo '--- desde 089 el acta es opcional: todas las condiciones ya están en OK'
select bool_and((x->>'ok')::boolean) as todas_ok from jsonb_array_elements(condiciones_cierre_ot(:'ot')) x \gset
\if :todas_ok
\else
  \echo 'FALLA: el acta debería ser opcional'
  select 1/0;
\endif
-- 092: un tercero sin terminar (cotizando) ya no impide cerrar
select guardar_tercero(jsonb_build_object('orden_trabajo_id',:'ot','descripcion','Pintura de compuerta','taller','mecanica')) as t5 \gset
select bool_and((x->>'ok')::boolean) as todas_ok_092 from jsonb_array_elements(condiciones_cierre_ot(:'ot')) x \gset
\if :todas_ok_092
\else
  \echo 'FALLA: los terceros deberían ser informativos (092)'
  select 1/0;
\endif
\set ON_ERROR_STOP 0
\echo '--- ESPERADO: km de salida menor al de ingreso'
select registrar_acta_entrega(jsonb_build_object('orden_trabajo_id',:'ot','km_salida',100,'combustible','F','recibe_nombre','JUAN','firma_recibe','data:image/png;base64,AAA','firma_entrega','data:image/png;base64,BBB'));
\echo '--- ESPERADO: faltan firmas'
select registrar_acta_entrega(jsonb_build_object('orden_trabajo_id',:'ot','km_salida',99050,'combustible','F','recibe_nombre','JUAN'));
\set ON_ERROR_STOP 1
select registrar_acta_entrega(jsonb_build_object('orden_trabajo_id',:'ot','km_salida',99050,'combustible','3/4','recibe_nombre','JUAN PÉREZ',
  'checklist','[{"item":"Extintor","ok":true}]'::jsonb,'firma_recibe','data:image/png;base64,AAA','firma_entrega','data:image/png;base64,BBB')) is not null as acta;
select cambiar_estado_ot(:'ot', 'entregado');
select estado, horas_parado is not null as con_horas from ordenes_trabajo where id=:'ot';
select jsonb_array_length(tiempos_estado_ot(:'ot')) > 0 as tiempos;
\echo '--- ESPERADO: OT cerrada no admite terceros'
\set ON_ERROR_STOP 0
select guardar_tercero(jsonb_build_object('orden_trabajo_id',:'ot','descripcion','x','taller','mecanica'));
\set ON_ERROR_STOP 1
-- 092: con la OT cerrada sí se completa el seguimiento (la factura llega después)
select seguimiento_tercero(:'t3', '{"fecha_salida":"2026-11-21","fecha_retorno":"2026-11-22","factura_numero":"F-092","factura_valor":50}'::jsonb) as facturado_con_ot_cerrada;

-- ===== Costos
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select repuestos_mecanica, terceros_mecanica, terceros_soldadura, mano_obra_mecanica, total from v_ot_costos where orden_trabajo_id=:'ot';
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';  -- técnico: sin costos
select count(*) as costos_0 from v_ot_costos where orden_trabajo_id=:'ot';
select descripcion, monto_aprobado, factura_valor, jsonb_array_length(cotizaciones) as cotiz_0 from v_ot_terceros where id=:'t1';
