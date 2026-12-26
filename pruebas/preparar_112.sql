-- Prepara la prueba 112 (inventario visual y plan de compra): artículos inventados de fluidos, filtros,
-- baterías y motores de arranque, con saldo y consumo de meses anteriores.
reset role;
insert into articulos (id, codigo, nombre, tipo, minimo, maximo) values
  ('aaaaaaaa-0112-0000-0000-000000000001', 'F112A', 'ACEITE 15W40 MOTOR DIESEL', 'CONTABLE', 50, 300),
  ('aaaaaaaa-0112-0000-0000-000000000002', 'F112B', 'ACEITE 85W140 DIFERENCIAL', 'CONTABLE', 20, 100),
  ('aaaaaaaa-0112-0000-0000-000000000003', 'F112C', 'REFRIGERANTE VERDE', 'CONTABLE', 10, 60),
  ('aaaaaaaa-0112-0000-0000-000000000004', 'F112D', 'FILTRO DE ACEITE LF9009', 'CONTABLE', 5, 30),
  ('aaaaaaaa-0112-0000-0000-000000000005', 'F112E', 'FILTRO DE COMBUSTIBLE FF5488', 'CONTABLE', 5, 30),
  ('aaaaaaaa-0112-0000-0000-000000000006', 'F112F', 'FILTRO SEPARADOR DE AGUA FS1040', 'CONTABLE', 5, 30),
  ('aaaaaaaa-0112-0000-0000-000000000007', 'F112G', 'FILTRO DE AIRE PRIMARIO AF25', 'CONTABLE', 2, 10),
  ('aaaaaaaa-0112-0000-0000-000000000008', 'F112H', 'BATERIA 12V 27 PLACAS', 'CONTABLE', 2, 8),
  ('aaaaaaaa-0112-0000-0000-000000000009', 'F112I', 'MOTOR DE ARRANQUE 24V', 'CONTABLE', 1, 3),
  ('aaaaaaaa-0112-0000-0000-000000000010', 'F112J', 'RETEN DE ACEITE CIGUEÑAL', 'CONTABLE', null, null),
  ('aaaaaaaa-0112-0000-0000-000000000011', 'F112K', 'GRASA MULTIPROPOSITO', 'CONTABLE', null, null)
on conflict do nothing;
insert into articulos_costos (articulo_id, costo) values
  ('aaaaaaaa-0112-0000-0000-000000000001', 4.5), ('aaaaaaaa-0112-0000-0000-000000000002', 6),
  ('aaaaaaaa-0112-0000-0000-000000000003', 3), ('aaaaaaaa-0112-0000-0000-000000000004', 12),
  ('aaaaaaaa-0112-0000-0000-000000000005', 15), ('aaaaaaaa-0112-0000-0000-000000000006', 18),
  ('aaaaaaaa-0112-0000-0000-000000000007', 40), ('aaaaaaaa-0112-0000-0000-000000000008', 120),
  ('aaaaaaaa-0112-0000-0000-000000000009', 350)
on conflict do nothing;
insert into movimientos_inventario (fecha, articulo_id, origen, entrada, salida)
select current_date - 40, id, 'manual', e, 0 from (values
  ('aaaaaaaa-0112-0000-0000-000000000001'::uuid, 400), ('aaaaaaaa-0112-0000-0000-000000000002'::uuid, 80), ('aaaaaaaa-0112-0000-0000-000000000003'::uuid, 50),
  ('aaaaaaaa-0112-0000-0000-000000000004'::uuid, 30), ('aaaaaaaa-0112-0000-0000-000000000005'::uuid, 20), ('aaaaaaaa-0112-0000-0000-000000000006'::uuid, 3),
  ('aaaaaaaa-0112-0000-0000-000000000007'::uuid, 6), ('aaaaaaaa-0112-0000-0000-000000000008'::uuid, 5), ('aaaaaaaa-0112-0000-0000-000000000009'::uuid, 0)) v(id, e)
where e > 0;
insert into movimientos_inventario (fecha, articulo_id, origen, entrada, salida, observacion) values
  (current_date - 20, 'aaaaaaaa-0112-0000-0000-000000000001', 'manual', 0, 180, 'Prueba 112: consumo'),
  (current_date - 20, 'aaaaaaaa-0112-0000-0000-000000000004', 'manual', 0, 12, 'Prueba 112: consumo'),
  (current_date - 20, 'aaaaaaaa-0112-0000-0000-000000000005', 'manual', 0, 12, 'Prueba 112: consumo'),
  (current_date - 10, 'aaaaaaaa-0112-0000-0000-000000000002', 'manual', 0, 65, 'Prueba 112: consumo');
