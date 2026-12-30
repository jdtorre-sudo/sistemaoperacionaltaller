-- Prepara la prueba de pantalla del 127: Hunter ve DC001 (reportando) y DC003 (sin reporte hace 3 días); DC007 no está.
update vehiculos set estado = 'activo' where codigo in ('DC001', 'DC003', 'DC007');
select hunter_recibir(jsonb_build_object('activos', jsonb_build_array(
  jsonb_build_object('Alias', 'DC001--GSA4512', 'Odometro', 191000000, 'FechaHora', to_char(now() at time zone 'UTC', 'YYYY-MM-DD HH24:MI:SS.0')),
  jsonb_build_object('Alias', 'X (GSA-4410)', 'Odometro', 80000000, 'FechaHora', to_char((now() - interval '3 days') at time zone 'UTC', 'YYYY-MM-DD HH24:MI:SS.0')))));
