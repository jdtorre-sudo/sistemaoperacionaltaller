-- Prueba del 039: trabajos por bloques de 0:30 (bloques × 0:30), el tempario solo como referencia. Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP 1
-- Desde el 089 el bloque por defecto es de 10 minutos; esta prueba revisa la lógica con bloques de 30.
update configuracion set valor = '30' where clave = 'minutos_bloque_trabajo';
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select abrir_ot(jsonb_build_object('id_local','39393939-0000-0000-0000-000000000001','vehiculo_id',(select id from vehiculos where codigo='DP176'),'lectura',99999,'motivo_ingreso','correctivo',
  'solicitudes','[{"descripcion":"Frenos","taller_sugerido":"mecanica"}]'::jsonb))->>'ot_numero';
\set ot '(select id from ordenes_trabajo where id_local=''39393939-0000-0000-0000-000000000001'')'
\set inter '(select i.id from intervenciones i join sistemas s on s.id = i.sistema_id where s.taller = ''mecanica'' and s.aplica_complejidad and i.horas_estandar = 4 limit 1)'
select guardar_trabajo(jsonb_build_object('orden_trabajo_id', :ot, 'intervencion_id', :inter, 'cantidad', 5, 'origen', 'chofer',
  'solicitud_id', (select id from ot_solicitudes where orden_trabajo_id = :ot limit 1),
  'tecnicos', jsonb_build_array(jsonb_build_object('tecnico_id', (select id from tecnicos where codigo = 'M01')))))->>'horas_estandar' as horas;
do $$ declare t ot_trabajos; ok boolean := false; begin
  select * into t from ot_trabajos where numero_linea = 1;
  assert t.modo_horas = 'bloques', 'los trabajos nuevos van por bloques';
  assert t.horas_unitarias = 0.5 and t.horas_estandar = 2.5, '0:30 × 5 = 2:30';
  assert t.horas_tempario = 4, 'guarda el tiempo del tempario como referencia';
  assert t.complejidad_id is null and t.multiplicador = 1, 'sin complejidad';
  assert (select horas from ot_trabajo_tecnicos where trabajo_id = t.id) = 2.5, 'el técnico produce 2:30';
  begin update ot_trabajos set cantidad = 2.5 where id = t.id; exception when others then ok := true; end;
  assert ok, 'los bloques son enteros';
  update ot_trabajos set cantidad = 3 where id = t.id;
  assert (select horas_estandar from ot_trabajos where id = t.id) = 1.5, 'cambiar los bloques recalcula: 0:30 × 3 = 1:30';
end $$;
-- Un trabajo anterior (modo tempario) no cambia su cálculo
reset role;
alter table ot_trabajos alter column modo_horas set default 'tempario';
set role authenticated;
select guardar_trabajo(jsonb_build_object('orden_trabajo_id', :ot, 'intervencion_id', :inter, 'cantidad', 1, 'origen', 'chofer',
  'solicitud_id', (select id from ot_solicitudes where orden_trabajo_id = :ot limit 1),
  'tecnicos', jsonb_build_array(jsonb_build_object('tecnico_id', (select id from tecnicos where codigo = 'M01')))))->>'horas_estandar';
reset role;
alter table ot_trabajos alter column modo_horas set default 'bloques';
set role authenticated;
do $$ begin
  assert (select modo_horas || '|' || horas_estandar from ot_trabajos where numero_linea = 2) = 'tempario|4.00', 'el trabajo antiguo sigue con tempario × complejidad (moderado × 1)';
  update ot_trabajos set estado = 'en_proceso' where numero_linea = 2;
  assert (select modo_horas || '|' || horas_estandar from ot_trabajos where numero_linea = 2) = 'tempario|4.00', 'al editarlo no cambia de modo';
end $$;
reset role;
-- El bloque se puede cambiar en Parámetros (ej. 15 minutos): aplica a los trabajos nuevos
update configuracion set valor = '15' where clave = 'minutos_bloque_trabajo';
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select guardar_trabajo(jsonb_build_object('orden_trabajo_id', :ot, 'intervencion_id', :inter, 'cantidad', 2, 'origen', 'chofer',
  'solicitud_id', (select id from ot_solicitudes where orden_trabajo_id = :ot limit 1),
  'tecnicos', jsonb_build_array(jsonb_build_object('tecnico_id', (select id from tecnicos where codigo = 'M01')))))->>'horas_estandar';
do $$ begin assert (select horas_estandar from ot_trabajos where numero_linea = 3) = 0.5, 'bloque de 0:15 × 2 = 0:30'; end $$;
-- Se asigna sin tiempo (0 bloques) y no se puede terminar hasta registrarlo
select guardar_trabajo(jsonb_build_object('orden_trabajo_id', :ot, 'intervencion_id', :inter, 'cantidad', 0, 'origen', 'chofer',
  'solicitud_id', (select id from ot_solicitudes where orden_trabajo_id = :ot limit 1),
  'tecnicos', jsonb_build_array(jsonb_build_object('tecnico_id', (select id from tecnicos where codigo = 'M01')))))->>'horas_estandar';
do $$ declare ok boolean := false; begin
  assert (select horas_estandar from ot_trabajos where numero_linea = 4) = 0, 'asignado sin tiempo: 0:00';
  begin update ot_trabajos set estado = 'terminado' where numero_linea = 4; exception when others then ok := true; end;
  assert ok, 'no se termina sin registrar el tiempo';
  update ot_trabajos set cantidad = 4 where numero_linea = 4;
  update ot_trabajos set estado = 'terminado' where numero_linea = 4;
  assert (select estado || '|' || horas_estandar from ot_trabajos where numero_linea = 4) = 'terminado|1.00', 'con 4 bloques de 0:15 = 1:00 ya se termina';
end $$;
reset role;
select 'PRUEBA 039 OK';
