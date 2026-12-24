-- Prepara la prueba 105 (Conteos rápidos): clave de aprobación 4321, permiso aprobar_ajustes para bodega
-- y 5 artículos inventados: 3 con movimiento reciente (entran al conteo "últimos 30 días") y 2 sin movimiento.
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select fijar_clave_aprobacion('4321');
reset role;
update usuarios set permisos_extra = array['aprobar_ajustes'] where correo = 'bodega@taller.local';
insert into articulos (id, codigo, nombre, tipo) values
  ('aaaaaaaa-0105-0000-0000-000000000001', 'C105A', 'C105 FILTRO ACEITE', 'CONTABLE'),
  ('aaaaaaaa-0105-0000-0000-000000000002', 'C105B', 'C105 FILTRO AIRE', 'CONTABLE'),
  ('aaaaaaaa-0105-0000-0000-000000000003', 'C105C', 'C105 ZAPATA', 'CONTABLE'),
  ('aaaaaaaa-0105-0000-0000-000000000004', 'C105D', 'C105 SIN MOVIMIENTO 1', 'CONTABLE'),
  ('aaaaaaaa-0105-0000-0000-000000000005', 'C105E', 'C105 SIN MOVIMIENTO 2', 'CONTABLE');
insert into articulos_costos (articulo_id, costo) values ('aaaaaaaa-0105-0000-0000-000000000002', 10);
insert into movimientos_inventario (fecha, articulo_id, origen, entrada, salida) values
  (current_date - 3, 'aaaaaaaa-0105-0000-0000-000000000001', 'manual', 10, 0),
  (current_date - 3, 'aaaaaaaa-0105-0000-0000-000000000002', 'manual', 8, 0),
  (current_date - 5, 'aaaaaaaa-0105-0000-0000-000000000003', 'manual', 4, 0);
