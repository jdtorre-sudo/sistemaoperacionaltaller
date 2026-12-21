-- Datos inventados para la prueba 089: dos OT (una con embrague, otra sin frenos/suspensión/embrague),
-- un acta de entrega para editar y una revisión 360 de montacargas para que la revise Solumar.
\set ON_ERROR_STOP 1
update conductores set telefono = '0964567890' where id = (select id from conductores order by apellidos limit 1);
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
-- OT A: embrague (pide control de calidad)
select abrir_ot(jsonb_build_object('id_local','08908908-0000-0000-0000-00000000000a','vehiculo_id',(select id from vehiculos where codigo='DP176'),
  'lectura',99100,'motivo_ingreso','correctivo','conductor_id',(select id from conductores order by apellidos limit 1),
  'solicitudes','[{"descripcion":"Patina el embrague","taller_sugerido":"mecanica"}]'::jsonb))->>'ot_numero' as ot_a;
select guardar_trabajo(jsonb_build_object('orden_trabajo_id',(select id from ordenes_trabajo where id_local='08908908-0000-0000-0000-00000000000a'),
  'intervencion_id',(select id from intervenciones where nombre like 'CAMBIO DE KIT DE EMBRAGUE%' limit 1),'cantidad',3,'origen','chofer',
  'solicitud_id',(select s.id from ot_solicitudes s join ordenes_trabajo o on o.id=s.orden_trabajo_id where o.id_local='08908908-0000-0000-0000-00000000000a'),
  'tecnicos',jsonb_build_array(jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='M01')))))->>'horas_estandar' as horas_a;
update ot_trabajos set estado = 'terminado' where orden_trabajo_id = (select id from ordenes_trabajo where id_local='08908908-0000-0000-0000-00000000000a');
-- OT B: enfriador de aceite (no pide calidad ni acta)
select abrir_ot(jsonb_build_object('id_local','08908908-0000-0000-0000-00000000000b','vehiculo_id',(select id from vehiculos where codigo='DP151'),
  'lectura',360000,'motivo_ingreso','correctivo','conductor_id',(select id from conductores order by apellidos limit 1),
  'solicitudes','[{"descripcion":"Fuga de aceite","taller_sugerido":"mecanica"}]'::jsonb))->>'ot_numero' as ot_b;
select guardar_trabajo(jsonb_build_object('orden_trabajo_id',(select id from ordenes_trabajo where id_local='08908908-0000-0000-0000-00000000000b'),
  'intervencion_id',(select id from intervenciones where nombre = 'MONTAJE DE ENFRIADOR DE ACEITE' limit 1),'cantidad',0,'origen','chofer',
  'solicitud_id',(select s.id from ot_solicitudes s join ordenes_trabajo o on o.id=s.orden_trabajo_id where o.id_local='08908908-0000-0000-0000-00000000000b'),
  'tecnicos',jsonb_build_array(jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='M01')))))->>'horas_estandar' as horas_b;
reset role;
-- Acta de entrega de DP1034 para corregir
insert into actas_entrega (numero, vehiculo_id, lectura, combustible, conductor_id, entregado_por, motivo, observaciones, estado)
select 'AE-P089', v.id, 12345, '1/2', (select id from conductores order by apellidos limit 1), '11111111-1111-1111-1111-111111111111', 'asignacion', 'Entrega de prueba', 'firmada'
  from vehiculos v where v.codigo = 'DP1034' and not exists (select 1 from actas_entrega where numero = 'AE-P089');
insert into checklist_entrega (acta_entrega_id, item_checklist_id, resultado)
select a.id, i.id, 'ok' from actas_entrega a, items_checklist i
 where a.numero = 'AE-P089' and i.nombre in ('Extintor vigente', 'Botiquín')
   and not exists (select 1 from checklist_entrega c where c.acta_entrega_id = a.id and c.item_checklist_id = i.id);
-- Revisión 360 de MC002 hecha por el operador
insert into mc_inspecciones (vehiculo_id, operador_id, horometro, calificacion, resultado, fallas, observaciones, comentario, creado_por)
select v.id, '61616161-6161-6161-6161-616161616161', 1500, 92.5, 'observado', 0, 1, 'Revisión de prueba 089', '61616161-6161-6161-6161-616161616161'
  from vehiculos v where v.codigo = 'MC002' and not exists (select 1 from mc_inspecciones where comentario = 'Revisión de prueba 089');
insert into mc_inspeccion_items (inspeccion_id, descripcion, grupo, critico, estado, comentario)
select i.id, 'Nivel de aceite hidráulico', 'Fluidos', false, 'observacion', 'Un poco bajo'
  from mc_inspecciones i where i.comentario = 'Revisión de prueba 089' and not exists (select 1 from mc_inspeccion_items x where x.inspeccion_id = i.id);
-- OT C: de rescate (unidad varada en ruta)
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select abrir_ot(jsonb_build_object('id_local','08908908-0000-0000-0000-00000000000c','vehiculo_id',(select v.id from vehiculos v join tipos_vehiculo t on t.id = v.tipo_vehiculo_id
     where t.diagrama <> 'montacargas' and v.codigo not in ('DP176','DP151','DP1034') and not exists (select 1 from ordenes_trabajo o where o.vehiculo_id = v.id and o.estado <> 'entregado' and not o.anulado) order by v.codigo limit 1),
  'lectura',(select v.lectura_actual from vehiculos v join tipos_vehiculo t on t.id = v.tipo_vehiculo_id
     where t.diagrama <> 'montacargas' and v.codigo not in ('DP176','DP151','DP1034') and not exists (select 1 from ordenes_trabajo o where o.vehiculo_id = v.id and o.estado <> 'entregado' and not o.anulado) order by v.codigo limit 1),
  'motivo_ingreso','rescate','solicitudes','[{"descripcion":"Se apagó en la vía y no arranca","taller_sugerido":"mecanica"}]'::jsonb))->>'ot_numero' as ot_c;
reset role;
