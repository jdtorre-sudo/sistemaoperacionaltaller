-- Prueba del 044: tipo por línea, qué vende cada proveedor e invitaciones por tipo. Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP 1
insert into proveedores (id, nombre, ruc, tipo, vende) values
  ('44440000-0000-0000-0000-00000000000a', 'Ferretería Insumos SA', '0991111111001', 'repuestos', '{insumo,epp}')
on conflict (id) do nothing;
update proveedores set vende = '{repuesto}' where nombre = 'Importadora de Repuestos Andina';
update usuarios set proveedor_id = '44440000-0000-0000-0000-00000000000a' where id = '66666666-6666-6666-6666-666666666666';
set role authenticated;
set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';   -- compras
select guardar_solicitud_compra(jsonb_build_object('tipo', 'repuesto', 'prioridad', 'alta', 'taller', 'mecanica', 'lineas', jsonb_build_array(
  jsonb_build_object('descripcion', 'CABLE DE CAMBIO DR001 NMR', 'cantidad', 2),
  jsonb_build_object('descripcion', 'MOTOR DE ARRANQUE FRR', 'cantidad', 2, 'tipo', 'repuesto'),
  jsonb_build_object('descripcion', 'GUANTES DE NITRILO', 'cantidad', 60, 'tipo', 'epp'),
  jsonb_build_object('descripcion', 'WAIPE', 'cantidad', 10, 'tipo', 'insumo'))))->>'id';
\set sc '(select id from compras_solicitudes order by creado_en desc limit 1)'
do $$ begin
  assert (select string_agg(tipo, ',' order by numero_linea) from compras_lineas where solicitud_id = (select id from compras_solicitudes order by creado_en desc limit 1)) = 'repuesto,repuesto,epp,insumo',
         'cada línea con su tipo (la que no lo trae toma el de la SC)';
end $$;
-- Invitación por tipo: insumos y EPP a la ferretería; repuestos a la importadora
select invitar_proveedores(:sc, null, array['44440000-0000-0000-0000-00000000000a']::uuid[], null, null, array['insumo']);
select invitar_proveedores(:sc, null, array['44440000-0000-0000-0000-00000000000a']::uuid[], null, null, array['epp']);
select invitar_proveedores(:sc, null, array[(select id from proveedores where nombre = 'Importadora de Repuestos Andina')], null, null, array['repuesto']);
do $$ declare ok boolean := false; begin
  assert (select tipos is null and cardinality(lineas) = 2 from proveedor_invitaciones where proveedor_id = '44440000-0000-0000-0000-00000000000a'), 'la segunda invitación suma sus líneas a la misma (desde el 045 queda como lista de líneas)';
  assert (select count(*) from proveedor_invitaciones where proveedor_id = '44440000-0000-0000-0000-00000000000a') = 1, 'sin duplicar la invitación';
  begin perform invitar_proveedores((select id from compras_solicitudes order by creado_en desc limit 1), null, array['44440000-0000-0000-0000-00000000000a']::uuid[], null, null, array['herramienta']);
  exception when others then ok := true; end;
  assert ok, 'no se invita a un tipo que la SC no tiene';
end $$;
-- El proveedor solo ve y cotiza sus líneas
reset role;
select id as motor from compras_lineas where descripcion = 'MOTOR DE ARRANQUE FRR' order by creado_en desc limit 1 \gset
set role authenticated;
set request.jwt.claim.sub = '66666666-6666-6666-6666-666666666666';
set taller.motor = :'motor';
do $$ declare inv jsonb := portal_inicio()->'invitaciones'->0; ok boolean := false; begin
  assert (select string_agg(x->>'descripcion', ',' order by x->>'descripcion') from jsonb_array_elements(inv->'lineas') x) = 'GUANTES DE NITRILO,WAIPE', 'la ferretería ve solo guantes y waipe';
  begin perform portal_cotizar((inv->>'id')::uuid, jsonb_build_object('precios', jsonb_build_array(jsonb_build_object('linea_id', current_setting('taller.motor'), 'precio_unitario', 100))));
  exception when others then ok := true; end;
  assert ok, 'no puede cotizar una línea de repuesto';
  perform portal_cotizar((inv->>'id')::uuid, jsonb_build_object('precios', jsonb_build_array(jsonb_build_object('linea_id', (select x->>'id' from jsonb_array_elements(inv->'lineas') x where x->>'descripcion' = 'WAIPE'), 'precio_unitario', 1.5))));
end $$;
reset role;
do $$ begin assert (select subtotal from compras_cotizaciones c join proveedores p on p.id = c.proveedor_id where p.nombre = 'Ferretería Insumos SA') = 15, 'cotizó el waipe: 10 × 1,50'; end $$;
-- Un proveedor sin clasificar sigue apareciendo para todo; la invitación vieja (sin tipos) ve todas las líneas
do $$ begin assert (select vende = '{}' from proveedores where nombre = 'Rectificadora El Pistón'), 'sin clasificar = vacío'; end $$;
select 'PRUEBA 044 OK';
