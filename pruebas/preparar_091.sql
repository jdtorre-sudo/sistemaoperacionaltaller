-- Datos inventados para la prueba 091. Antes: reiniciar_bd.sh.
-- · OT A (DP176) abierta anoche a las 21:00 con dos solicitudes del chofer: una con trabajo y otra solo informativa (presión de llanta).
-- · OT B (DP151) abierta hoy a las 10:00 (de día).
-- · SID: una de «chofer liberado», una de «asignada a mantenimiento» y dos por inspección visual de hoy (orden 1.º y 2.º).
-- · Cuadrilla: una revisión de hoy hecha por Pablo Control y un cambio de estado hecho por él.
-- 095: por defecto solo entran los turnos del coordinador; esta prueba usa también inspecciones reprobadas.
update sid_config set origenes = array['COORDINADOR','INSPECCION_REPROBADA'] where id = 1;
\set ON_ERROR_STOP 1
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select abrir_ot(jsonb_build_object('id_local','09109109-0000-0000-0000-00000000000a','vehiculo_id',(select id from vehiculos where codigo='DP176'),
  'lectura',99100,'motivo_ingreso','correctivo','conductor_id',(select id from conductores order by apellidos limit 1),
  'solicitudes','[{"descripcion":"PRESIÓN BAJA LLANTA 3","taller_sugerido":"mecanica"},{"descripcion":"Fuga de aceite","taller_sugerido":"mecanica"}]'::jsonb))->>'ot_numero' as ot_a;
select guardar_trabajo(jsonb_build_object('orden_trabajo_id',(select id from ordenes_trabajo where id_local='09109109-0000-0000-0000-00000000000a'),
  'intervencion_id',(select id from intervenciones where nombre = 'MONTAJE DE ENFRIADOR DE ACEITE' limit 1),'cantidad',1,'origen','chofer',
  'solicitud_id',(select s.id from ot_solicitudes s join ordenes_trabajo o on o.id=s.orden_trabajo_id where o.id_local='09109109-0000-0000-0000-00000000000a' and s.descripcion='Fuga de aceite'),
  'tecnicos',jsonb_build_array(jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='M01')))))->>'horas_estandar' as horas_a;
update ot_trabajos set estado = 'terminado' where orden_trabajo_id = (select id from ordenes_trabajo where id_local='09109109-0000-0000-0000-00000000000a');
select abrir_ot(jsonb_build_object('id_local','09109109-0000-0000-0000-00000000000b','vehiculo_id',(select id from vehiculos where codigo='DP151'),
  'lectura',360000,'motivo_ingreso','correctivo','conductor_id',(select id from conductores order by apellidos limit 1),
  'solicitudes','[{"descripcion":"Luz quemada","taller_sugerido":"mecanica"}]'::jsonb))->>'ot_numero' as ot_b;
reset role;
update ordenes_trabajo set fecha_apertura = (((now() at time zone 'America/Guayaquil')::date - 1) + time '21:00') at time zone 'America/Guayaquil'
 where id_local = '09109109-0000-0000-0000-00000000000a';
update ordenes_trabajo set fecha_apertura = (((now() at time zone 'America/Guayaquil')::date) + time '10:00') at time zone 'America/Guayaquil'
 where id_local = '09109109-0000-0000-0000-00000000000b';

-- SID
insert into sid_turnos (id, sid_id, origen, prioridad, motivo, movil_codigo, vehiculo_id, chofer_nombre, fallas, estado, fecha_solicitud)
select '09109109-1111-0000-0000-000000000001', 9101, 'COORDINADOR', 'ALTA', 'Conductor Juan Prueba Inventado liberado el 22/12/2026 08:00',
       v.codigo, v.id, 'JUAN PRUEBA', '{}', 'nuevo', now() - interval '3 hours' from vehiculos v where v.codigo = 'DP1034';
insert into sid_turnos (id, sid_id, origen, prioridad, motivo, movil_codigo, vehiculo_id, chofer_nombre, fallas, estado, fecha_solicitud)
select '09109109-1111-0000-0000-000000000002', 9102, 'COORDINADOR', 'ALTA', 'Unidad asignada a MANTENIMIENTO desde Control de Flota',
       v.codigo, v.id, 'PEDRO PRUEBA', '{}', 'nuevo', now() - interval '2 hours'
  from vehiculos v where v.codigo not in ('DP176','DP151','DP1034') and v.propiedad = 'propio' order by v.codigo limit 1;
insert into sid_turnos (id, sid_id, origen, prioridad, motivo, movil_codigo, vehiculo_id, chofer_nombre, fallas, estado, fecha_solicitud, puntaje)
select ('09109109-2222-0000-0000-00000000000' || n)::uuid, 9110 + n, 'INSPECCION_REPROBADA', 'MEDIA', 'Inspección reprobada', v.codigo, v.id,
       'CHOFER INSPECCION ' || n, array['Llanta 2: Presión baja'], 'nuevo',
       greatest(date_trunc('day', now() at time zone 'America/Guayaquil') at time zone 'America/Guayaquil' + interval '1 minute', now() - interval '40 minutes') + (n * interval '5 minutes'), 70
  from (select row_number() over (order by codigo desc) n, id, codigo from vehiculos where codigo in ('DP176', 'DP151')) v;

-- Cuadrilla: revisión de hoy y un cambio de estado, hechos por Pablo Control (el usuario lo pone el sistema solo)
set request.jwt.claim.sub = '55555555-5555-5555-5555-555555555555';
insert into cuadrilla_revisiones (vehiculo_id, fecha_hora, lugar, resultado, observacion)
select id, now() - interval '30 minutes', 'Patio norte', 'observaciones', 'Falta un cono' from vehiculos where codigo = 'DP1034';
update vehiculos set estado = 'disponible', estado_desde = current_date where codigo = 'DP1034';
reset request.jwt.claim.sub;
