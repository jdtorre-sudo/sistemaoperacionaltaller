-- Datos para prueba_051.cjs: artículos y un conteo formal cargado con fecha de corte.
insert into articulos (id, codigo, nombre, tipo) values
  ('cccccccc-0000-0000-0000-000000000001', 'FLT-051', 'FILTRO 051', 'CONTABLE'),
  ('cccccccc-0000-0000-0000-000000000003', 'ABR-051', 'ABRAZADERA 051', 'CONTABLE');
insert into saldo_inicial (articulo_id, conteo_fisico) values ('cccccccc-0000-0000-0000-000000000001', 10), ('cccccccc-0000-0000-0000-000000000003', 93);
select _cargar_conteo_formal(jsonb_build_object('nombre', 'Conteo formal prueba', 'fecha', '2026-12-04', 'responsable', 'Bodega',
  'contados', jsonb_build_array(jsonb_build_object('cod', 'FLT-051', 'fisico', 12, 'obs', 'Hoja 1/1')),
  'inhabilitar', jsonb_build_array(jsonb_build_object('cod', 'ABR-051', 'obs', 'Anotado NO'))));
