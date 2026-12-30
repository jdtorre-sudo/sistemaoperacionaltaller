-- Prueba del 127 («REVISAR RASTREO»). Antes: reiniciar_bd.sh (instala hasta el último script).
\set ON_ERROR_STOP 1
update vehiculos set estado = 'activo' where codigo in ('DC001', 'DC003', 'DC007');
update vehiculos set estado = 'parado' where codigo = 'DC014';
update vehiculos set estado = 'venta' where codigo = 'DR010';
\echo '--- sin lectura de Hunter todavía: no se marca nada'
select count(*) = 0 as ok0 from v_rastreo where rastreo is not null \gset
\if :ok0 \else \echo 'FALLA: marcó sin haber leído Hunter' \\ select 1/0; \endif
-- Hunter ve: DC001 reportando ahora, DC003 con último reporte hace 3 días; DC007, DC014 y DR010 no están
select hunter_recibir(jsonb_build_object('activos', jsonb_build_array(
  jsonb_build_object('Alias', 'DC001--GSA4512', 'Odometro', 191000000, 'FechaHora', to_char(now() at time zone 'UTC', 'YYYY-MM-DD HH24:MI:SS.0')),
  jsonb_build_object('Alias', 'X (GSA-4410)', 'Odometro', 80000000, 'FechaHora', to_char((now() - interval '3 days') at time zone 'UTC', 'YYYY-MM-DD HH24:MI:SS.0')))));
select string_agg(codigo || '=' || coalesce(rastreo, '-'), ' ' order by codigo) as r from v_rastreo where codigo in ('DC001','DC003','DC007','DC014','DR010') \gset
\echo :r
select :'r' = 'DC001=ok DC003=sin_reporte DC007=no_en_hunter DC014=no_en_hunter DR010=-' as ok1 \gset
\if :ok1 \else \echo 'FALLA: el estado del rastreo no es el esperado' \\ select 1/0; \endif
\echo '--- montacargas no se marcan'
select count(*) = 0 as ok2 from v_rastreo where vehiculo_id = any (_ids_montacargas()) and rastreo is not null \gset
\if :ok2 \else \echo 'FALLA: marcó un montacargas' \\ select 1/0; \endif
\echo '--- si DC001 deja de aparecer en la siguiente lectura, pasa a no_en_hunter'
update hunter_activos set visto_en = now() - interval '2 hours' where vehiculo_id = (select id from vehiculos where codigo = 'DC001');
update hunter_nube set ultimo_ok = now() - interval '1 hour';
select rastreo = 'no_en_hunter' as ok3 from v_rastreo where codigo = 'DC001' \gset
\if :ok3 \else \echo 'FALLA: no detectó que desapareció de Hunter' \\ select 1/0; \endif
\echo '--- si la lectura de Hunter no funciona hace más de 3 horas, no se marca nada'
update hunter_nube set ultimo_ok = now() - interval '4 hours';
select count(*) = 0 as ok4 from v_rastreo where rastreo is not null \gset
\if :ok4 \else \echo 'FALLA: dio avisos con Hunter caído' \\ select 1/0; \endif
\echo '--- no llena la bitácora'
select count(*) = 0 as ok5 from bitacora_auditoria where tabla = 'hunter_activos' \gset
\if :ok5 \else \echo 'FALLA: llenó la bitácora' \\ select 1/0; \endif
\echo 'PRUEBA 127 OK'
