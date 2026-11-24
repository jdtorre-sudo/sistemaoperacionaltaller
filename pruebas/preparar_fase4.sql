-- Prepara una OT con un trabajo de mecánica terminado (para probar terceros, control de calidad, acta y cierre).
\set ON_ERROR_STOP 1
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select abrir_ot(jsonb_build_object('id_local','cdcdcdcd-0000-0000-0000-000000000001','vehiculo_id',(select id from vehiculos where codigo='DP176'),
  'lectura',99100,'motivo_ingreso','correctivo','conductor_id',(select id from conductores order by apellidos limit 1),
  'solicitudes','[{"descripcion":"Patina el embrague","taller_sugerido":"mecanica"}]'::jsonb))->>'ot_numero' as ot;
select guardar_trabajo(jsonb_build_object('orden_trabajo_id',(select id from ordenes_trabajo where id_local='cdcdcdcd-0000-0000-0000-000000000001'),
  'intervencion_id',(select id from intervenciones where nombre like 'CAMBIO DE KIT DE EMBRAGUE%' limit 1),'cantidad',1,'origen','chofer',
  'solicitud_id',(select s.id from ot_solicitudes s join ordenes_trabajo o on o.id=s.orden_trabajo_id where o.id_local='cdcdcdcd-0000-0000-0000-000000000001'),
  'tecnicos',jsonb_build_array(jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='M01')))))->>'horas_estandar' as horas;
update ot_trabajos set estado = 'terminado' where orden_trabajo_id = (select id from ordenes_trabajo where id_local='cdcdcdcd-0000-0000-0000-000000000001');
reset role;
update proveedores set tipo = 'ambos';
