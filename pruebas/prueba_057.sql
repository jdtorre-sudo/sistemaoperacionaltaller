-- Prueba del 057: enviar la misma flota varias veces no llena la bitácora. Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP 1
\set flota `cat pruebas/flota_api_prueba.json`
\i base_de_datos/057_flota_cada_10_minutos.sql
select sincronizar_flota(:'flota'::jsonb) as primera;
do $$ begin perform set_config('prueba.n', (select count(*)::text from bitacora_auditoria where tabla in ('vehiculos', 'conductores')), false); end $$;
select sincronizar_flota(:'flota'::jsonb) as segunda;
select sincronizar_flota(:'flota'::jsonb) as tercera;
do $$ begin
  assert (select count(*) from bitacora_auditoria where tabla in ('vehiculos', 'conductores')) = current_setting('prueba.n')::bigint,
         'repetir el envío sin cambios no agrega nada a la bitácora';
  assert (select sincronizado_en > now() - interval '1 minute' from vehiculos where codigo = 'DP176'), 'la hora de sincronización sí se renueva';
  assert (select count(*) from flota_sincronizaciones) = 3, 'cada envío queda en el historial de sincronizaciones';
end $$;
-- Un cambio real sí se registra
update vehiculos set lectura_actual = lectura_actual + 5 where codigo = 'DP176';
do $$ begin
  assert (select count(*) from bitacora_auditoria where tabla in ('vehiculos', 'conductores')) = current_setting('prueba.n')::bigint + 1, 'un cambio real sí queda en la bitácora';
end $$;
select 'PRUEBA 057 OK';
