-- Prueba del 041: sincronización con el sistema de flota (datos inventados en flota_api_prueba.json). Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP 1
\set flota `cat pruebas/flota_api_prueba.json`
do $$ begin perform set_config('prueba.lectura_dp176', (select lectura_actual::text from vehiculos where codigo = 'DP176'), false); end $$;
-- Solo el maestro (o la tarea automática): el supervisor no
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
\set ON_ERROR_STOP 0
select sincronizar_flota(:'flota'::jsonb, 'archivo');
\set ON_ERROR_STOP 1
do $$ begin assert (select count(*) from flota_sincronizaciones) = 0, 'el supervisor no sincroniza'; end $$;
reset role;
reset request.jwt.claim.sub;
-- La tarea automática (conexión directa)
select sincronizar_flota(:'flota'::jsonb) as primera;
do $$ declare v vehiculos; begin
  select * into v from vehiculos where codigo = 'DP176';
  assert v.externo_id = 9001 and v.estado_flota_label = 'EN CAMARONERA' and v.turno_hoy->>'destino' = 'DURAN', 'la unidad existente se liga y trae su estado de flota y el turno';
  assert v.lectura_actual = 999999, 'el km sube al del sistema de flota';
  assert (select cedula || '|' || apellidos || '|' || nombres || '|' || telefono_wa from conductores where id = v.conductor_asignado_id) = '0999999991|PRUEBA PEREZ|JUAN CARLOS|593991112233', 'chofer creado (apellidos y nombres) con su WhatsApp y asignado';
  assert (select estado from vehiculos where codigo = 'DP999') = 'activo' and (select marca from vehiculos where codigo = 'DP999') = 'HINO', 'unidad nueva creada (el estado del taller no viene del sistema de flota)';
  assert (select conductor_asignado_id from vehiculos where codigo = 'DP998') is null, 'sin chofer';
  assert (select nuevas || '|' || choferes_nuevos from flota_sincronizaciones) = '2|2', 'bitácora: 2 nuevas, 2 choferes nuevos';
end $$;
-- Segunda vez: no cambia nada; el km del taller nunca baja
update vehiculos set lectura_actual = 1000500 where codigo = 'DP176';
select sincronizar_flota(:'flota'::jsonb) as segunda;
do $$ begin
  assert (select lectura_actual from vehiculos where codigo = 'DP176') = 1000500, 'el km no baja';
  assert (select actualizadas + nuevas + cambios_chofer from flota_sincronizaciones order by creado_en desc limit 1) = 0, 'sin cambios';
end $$;
-- Cambio de chofer y unidad que deja de venir
select sincronizar_flota(jsonb_set(:'flota'::jsonb, '{unidades}', jsonb_build_array(jsonb_set((:'flota'::jsonb)->'unidades'->0, '{tiene_chofer}', 'false')))) as tercera;
do $$ begin
  assert (select conductor_asignado_id from vehiculos where codigo = 'DP176') is null, 'el sistema de flota quitó el chofer';
  assert (select cambios_chofer || '|' || no_vinieron || '|' || (detalle->'no_vinieron')::text from flota_sincronizaciones order by creado_en desc limit 1) = '1|2|["DP998", "DP999"]', 'cambio de chofer y 2 que ya no vienen (no se borran)';
  assert (select count(*) from vehiculos where codigo in ('DP998','DP999')) = 2, 'no se borra nada';
end $$;
select 'PRUEBA 041 OK';
