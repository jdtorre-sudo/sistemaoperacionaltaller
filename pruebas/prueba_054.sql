-- Prueba del km diario automático (054). Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP 1
do $$ declare v uuid := (select id from vehiculos where codigo = 'DP151'); n0 int; begin
  n0 := (select count(*) from odometro_diario where vehiculo_id = v);
  update vehiculos set lectura_actual = 500000, lectura_actual_fecha = now() - interval '2 days' where id = v;
  update vehiculos set lectura_actual = 500600, lectura_actual_fecha = now() - interval '1 day' where id = v;
  update vehiculos set lectura_actual = 500900, lectura_actual_fecha = now() where id = v;
  update vehiculos set lectura_actual = 501000, lectura_actual_fecha = now() where id = v;
  assert (select km from odometro_diario where vehiculo_id = v and fecha = (now() at time zone 'America/Guayaquil')::date) = 501000, 'el día guarda la lectura más alta';
  assert (select count(*) from odometro_diario where vehiculo_id = v) >= 3, 'una fila por día';
  assert (select count(*) from v_odometro_diario where codigo = 'DP151') >= 3, 'la vista muestra el código';
end $$;
\echo 'Prueba 054 (km diario automático): TODO OK'
