-- Prueba del 129: recorrido diario de Hunter para el tablero de costo por km. Datos inventados. Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP 1
reset request.jwt.claim.sub;
insert into hunter_odometro (fecha, vehiculo_id, alias_hunter, odo_inicio_km, odo_fin_km)
select (now() at time zone 'America/Guayaquil')::date - x.d, (select id from vehiculos where codigo = 'DC001'), 'PRUEBA129', x.i, x.f
  from (values (3, 1000, 1100), (2, 1100, 1350), (1, 1350, 1420.5), (0, 1420.5, 1500)) x(d, i, f);
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select recorrido_para_tablero() as r \gset
\echo :r
do $$ declare r jsonb := recorrido_para_tablero(); h date := (now() at time zone 'America/Guayaquil')::date; begin
  assert r->((h - 3)::text) is null, 'el primer día (sin lectura del día anterior) no se manda';
  assert (r->((h - 2)::text)->>'DC001')::numeric = 250, 'anteayer: 1350 - 1100 = 250';
  assert (r->((h - 1)::text)->>'DC001')::numeric = 70.5, 'ayer: 1420,5 - 1350 = 70,5';
  assert r->(h::text) is null, 'hoy no se manda (el día no termina)';
end $$;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select recorrido_para_tablero() = '{}'::jsonb as jefe_no_ve \gset
\if :jefe_no_ve \else \echo 'FALLA: el jefe no debería ver el recorrido' \\ select 1/0; \endif
reset request.jwt.claim.sub;
\echo 'PRUEBA 129 OK'
