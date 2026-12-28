-- Prueba 121: vendedor por cotización (solo rol Ventas cobra comisión). Antes: reiniciar_bd.sh. Datos inventados.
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
do $$ begin assert (select vendedor_id from v_ventas_cotizaciones where numero = 'VC-121') is not null and (select elaborado_por from v_ventas_cotizaciones where numero = 'VC-121') = 'Juan Diego Torres', 'vista con vendedor_id y elaborado_por'; end $$;

-- 2. Cambiar a «sin vendedor»: solo maestro o gerente, con motivo; la venta sale sin bono
set request.jwt.claim.sub = '99999999-9999-9999-9999-999999999999';  -- ventas
do $$ begin perform cambiar_vendedor_venta('c1210000-0000-0000-0000-000000000001', null, 'Venta de la empresa'); raise exception 'debió fallar';
exception when others then assert sqlerrm like '%maestro o el gerente%', sqlerrm; end $$;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
do $$ begin perform cambiar_vendedor_venta('c1210000-0000-0000-0000-000000000001', null, 'no'); raise exception 'debió fallar';
exception when others then assert sqlerrm like '%motivo%', sqlerrm; end $$;
do $$ begin perform cambiar_vendedor_venta('c1210000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-0000000000a1', 'La hizo el maestro'); raise exception 'debió fallar';
exception when others then assert sqlerrm like '%rol Ventas%', sqlerrm; end $$;
select cambiar_vendedor_venta('c1210000-0000-0000-0000-000000000001', null, 'Venta directa de la empresa');
do $$ declare r jsonb := comisiones_mes('2026-11-01'); v jsonb; begin
  select x into v from jsonb_array_elements(r->'vendedores') x where x->>'nombre' like 'Sin vendedor%';
  assert v is not null and (v->>'comision')::numeric = 0, coalesce(v::text, 'no sale sin vendedor');
  assert (select observacion from ventas_cotizaciones where numero = 'VC-121') like '%vendedor: Víctor Ventas → sin vendedor%', 'queda anotado';
end $$;
-- 3. Volver a ponerle vendedor
select cambiar_vendedor_venta('c1210000-0000-0000-0000-000000000001', '99999999-9999-9999-9999-999999999999', 'Sí la gestionó Víctor');
do $$ begin assert (select count(*) from vendedores_ventas()) = 1, 'lista de vendedores'; end $$;
-- 4. (121b) Un supervisor con el permiso extra Ventas también es vendedor (como Steven); el maestro y el gerente no
reset role; update usuarios set permisos_extra = array_append(coalesce(permisos_extra, '{}'), 'ventas') where id = '11111111-1111-1111-1111-111111111111';
update usuarios set permisos_extra = array_append(coalesce(permisos_extra, '{}'), 'ventas') where id = '88888888-8888-8888-8888-888888888888';
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
do $$ begin assert (select count(*) from vendedores_ventas()) = 2, 'Víctor y el supervisor con permiso Ventas';
  assert not exists (select 1 from vendedores_ventas() where id = '88888888-8888-8888-8888-888888888888'), 'el gerente no es vendedor'; end $$;
select cambiar_vendedor_venta('c1210000-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111', 'La venta la hizo el supervisor con permiso Ventas');
do $$ begin assert (select count(*) from jsonb_array_elements(comisiones_mes('2026-11-01')->'vendedores') x where x->>'vendedor_id' = '11111111-1111-1111-1111-111111111111') = 1, 'cobra el supervisor-vendedor'; end $$;
\echo 'PRUEBA 121 OK'
