-- Datos inventados para la prueba de pantalla del 121: cotización VC-121 facturada, creada por el maestro (vendedor queda Víctor, de Ventas).
\set ON_ERROR_STOP 1
-- 1. El maestro crea una cotización: el vendedor queda el único de Ventas (Víctor), no el maestro
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';  -- el maestro crea (directo, como la función de crear)
insert into ventas_cotizaciones (id, numero, fecha, cliente_id, estado, factura_fecha, factura_numero, vendedor_id, vehiculo_texto)
values ('c1210000-0000-0000-0000-000000000001', 'VC-121', '2026-11-03', (select id from clientes order by nombre limit 1), 'facturada', '2026-11-05', '121-1',
        '00000000-0000-0000-0000-0000000000a1', 'Camión cliente');
reset role;
insert into ventas_cotizacion_lineas (cotizacion_id, tipo, descripcion, cantidad, costo_unitario, precio_lista, precio_unitario, subtotal)
values ('c1210000-0000-0000-0000-000000000001', 'articulo', 'Repuestos', 1, 1800, 3000, 3000, 3000);
do $$ begin assert (select vendedor_id from ventas_cotizaciones where numero = 'VC-121') = '99999999-9999-9999-9999-999999999999', 'el vendedor debe ser Víctor (Ventas)'; end $$;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
do $$ declare r jsonb := comisiones_mes('2026-11-01'); begin
  assert not exists (select 1 from jsonb_array_elements(r->'vendedores') x where x->>'nombre' = 'Juan Diego Torres'), 'el maestro no sale como vendedor';
  assert (select (x->>'comision')::numeric from jsonb_array_elements(r->'vendedores') x where x->>'nombre' = 'Víctor Ventas') > 0, 'Víctor cobra';
end $$;
