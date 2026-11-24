-- Prepara una OT con un trabajo de mecánica (kit de embrague, técnico M01) para probar la pantalla de bodega.
-- Requiere el kardex importado (prueba_importar_kardex.mjs) sobre una base con datos de ejemplo.
\set ON_ERROR_STOP 1
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select abrir_ot(jsonb_build_object('id_local','eeeeeeee-0000-0000-0000-000000000001',
  'vehiculo_id',(select id from vehiculos where codigo='DP176'),'lectura',98700,'motivo_ingreso','correctivo',
  'solicitudes','[{"descripcion":"Patina el embrague","taller_sugerido":"mecanica"}]'::jsonb))->>'ot_numero' as ot;
select guardar_trabajo(jsonb_build_object('orden_trabajo_id',(select id from ordenes_trabajo where id_local='eeeeeeee-0000-0000-0000-000000000001'),
  'intervencion_id',(select id from intervenciones where nombre like 'CAMBIO DE KIT DE EMBRAGUE%' limit 1),'cantidad',1,'origen','chofer',
  'solicitud_id',(select s.id from ot_solicitudes s join ordenes_trabajo o on o.id=s.orden_trabajo_id where o.id_local='eeeeeeee-0000-0000-0000-000000000001'),
  'tecnicos',jsonb_build_array(jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='M01')))))->>'horas_estandar' as horas;
