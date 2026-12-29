-- Prepara la prueba del Excel del kardex de un artículo (datos inventados): 1 artículo con 3 entradas y 2 salidas en fechas distintas.
insert into articulos (id, codigo, nombre, tipo) values ('aaaaaaaa-0124-0000-0000-000000000001', 'KX124', 'KX124 FILTRO PRUEBA EXCEL', 'EXTRACONTABLE');
insert into movimientos_inventario (fecha, articulo_id, origen, entrada, salida, observacion, movil) values
  ('2026-09-05', 'aaaaaaaa-0124-0000-0000-000000000001', 'manual', 10, 0, 'compra septiembre', null),
  ('2026-10-10', 'aaaaaaaa-0124-0000-0000-000000000001', 'manual', 0, 3, 'salida octubre', 'DC001'),
  ('2026-11-15', 'aaaaaaaa-0124-0000-0000-000000000001', 'manual', 5, 0, 'compra noviembre', null),
  ('2026-11-20', 'aaaaaaaa-0124-0000-0000-000000000001', 'manual', 0, 4, 'salida noviembre', 'DC002'),
  ('2026-12-01', 'aaaaaaaa-0124-0000-0000-000000000001', 'manual', 2, 0, 'compra diciembre', null);
