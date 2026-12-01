-- Prueba del 040: recepción con solicitud del chofer y hallazgos (sin aprobación); el técnico asignado anota hallazgos;
-- pieza entre unidades con artículo del kardex o línea libre. Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP 1
insert into articulos (id, codigo, nombre, tipo) values ('aaaaaaaa-4040-0000-0000-000000000001', 'ARR24', 'MOTOR DE ARRANQUE 24V', 'CONTABLE');
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select abrir_ot(jsonb_build_object('id_local','40404040-0000-0000-0000-000000000001','vehiculo_id',(select id from vehiculos where codigo='DP176'),'lectura',99999,'motivo_ingreso','correctivo',
  'solicitudes','[{"descripcion":"No frena bien","taller_sugerido":"mecanica"}]'::jsonb,
  'hallazgos','[{"descripcion":"Llanta delantera lisa","taller":"mecanica"},{"descripcion":"Guardafango roto","taller":"soldadura"}]'::jsonb))->>'ot_numero';
\set ot '(select id from ordenes_trabajo where id_local=''40404040-0000-0000-0000-000000000001'')'
do $$ begin
  assert (select count(*) from ot_hallazgos where estado = 'pendiente') = 2, 'los hallazgos de la recepción entran por atender (sin aprobación)';
  assert (select count(*) from ot_solicitudes) = 1, 'y la solicitud del chofer';
end $$;
-- El técnico (sin asignar) no anota; asignado sí
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
do $$ declare ok boolean := false; begin
  begin perform registrar_hallazgo_ot((select id from ordenes_trabajo where id_local='40404040-0000-0000-0000-000000000001'), 'Fuga de aceite', 'mecanica'); exception when others then ok := true; end;
  assert ok, 'el técnico no asignado no anota hallazgos';
end $$;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select guardar_trabajo(jsonb_build_object('orden_trabajo_id', :ot, 'intervencion_id', (select i.id from intervenciones i join sistemas s on s.id = i.sistema_id where s.taller = 'mecanica' limit 1),
  'cantidad', 0, 'origen', 'chofer', 'solicitud_id', (select id from ot_solicitudes limit 1),
  'tecnicos', jsonb_build_array(jsonb_build_object('tecnico_id', (select id from tecnicos where usuario_id = '22222222-2222-2222-2222-222222222222')))))->>'horas_estandar';
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
select registrar_hallazgo_ot(:ot, 'Fuga de aceite en el cárter', 'mecanica') is not null as anotado;
do $$ begin assert (select count(*) from ot_hallazgos where estado = 'pendiente') = 3, 'el técnico asignado anota su hallazgo'; end $$;
-- Pieza entre unidades: del kardex y libre
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select guardar_pieza_entre_unidades(jsonb_build_object('vehiculo_origen_id', (select id from vehiculos where codigo='DC014'), 'vehiculo_destino_id', (select id from vehiculos where codigo='DP176'),
  'pieza', 'MOTOR DE ARRANQUE 24V', 'articulo_id', 'aaaaaaaa-4040-0000-0000-000000000001')) is not null;
select guardar_pieza_entre_unidades(jsonb_build_object('vehiculo_origen_id', (select id from vehiculos where codigo='DC014'), 'vehiculo_destino_id', (select id from vehiculos where codigo='DP176'),
  'pieza', 'Espejo lateral')) is not null;
do $$ begin
  assert (select string_agg(coalesce(articulo_codigo, 'LIBRE') || ':' || pieza, ' | ' order by pieza) from v_piezas_entre_unidades) = 'LIBRE:ESPEJO LATERAL | ARR24:MOTOR DE ARRANQUE 24V', 'una del kardex y una libre';
end $$;
reset role;
select 'PRUEBA 040 OK';
