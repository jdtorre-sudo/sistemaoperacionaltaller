-- Prepara prueba_123.cjs: DP151 con cambio de aceite hace 2 días en 400.300 km, odómetro real hoy 400.900
-- y un Hunter que marca más (500 km/día): el km actual debe ser el odómetro (400.900), no el estimado (401.800).
\i pruebas/preparar_054.sql
insert into cambios_componentes (movil, sistema, fecha, km, nota, origen)
values ('DP151', 'aceite', (now() at time zone 'America/Guayaquil')::date - 2, 400300, 'cambio de prueba 123', 'Manual');
insert into recorrido_hunter (fecha, km) select (now() at time zone 'America/Guayaquil')::date - d, '{"DP151": 500}'::jsonb from generate_series(0, 2) d
on conflict (fecha) do update set km = excluded.km;
