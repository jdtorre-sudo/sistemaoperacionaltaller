-- Prueba del 045: invitar a cotizar líneas marcadas. Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP 1
insert into proveedores (id, nombre, ruc, tipo) values ('45450000-0000-0000-0000-00000000000a', 'Ferretería Insumos SA', '0991111111001', 'repuestos') on conflict (id) do nothing;
update usuarios set proveedor_id = '45450000-0000-0000-0000-00000000000a' where id = '66666666-6666-6666-6666-666666666666';
set role authenticated;
set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';   -- compras
select guardar_solicitud_compra(jsonb_build_object('tipo', 'repuesto', 'lineas', jsonb_build_array(
  jsonb_build_object('descripcion', 'MOTOR DE ARRANQUE FRR', 'cantidad', 1),
  jsonb_build_object('descripcion', 'CABLE DE CAMBIO', 'cantidad', 2),
  jsonb_build_object('descripcion', 'WAIPE', 'cantidad', 10, 'tipo', 'insumo'))))->>'numero';
reset role;
select s.id as sc, (select id from compras_lineas where solicitud_id = s.id and descripcion = 'MOTOR DE ARRANQUE FRR') as motor,
       (select id from compras_lineas where solicitud_id = s.id and descripcion = 'CABLE DE CAMBIO') as cable,
       (select id from compras_lineas where solicitud_id = s.id and descripcion = 'WAIPE') as waipe
  from compras_solicitudes s order by creado_en desc limit 1 \gset
set role authenticated;
-- 1. Se le invita solo al cable
select invitar_proveedores(:'sc', null, array['45450000-0000-0000-0000-00000000000a']::uuid[], null, null, null, array[:'cable']::uuid[]);
reset role;
select id as inv from proveedor_invitaciones limit 1 \gset
set role authenticated;
set request.jwt.claim.sub = '66666666-6666-6666-6666-666666666666';
do $$ begin
  assert (select string_agg(x->>'descripcion', ',') from jsonb_array_elements(portal_inicio()->'invitaciones'->0->'lineas') x) = 'CABLE DE CAMBIO', 've solo la línea marcada';
end $$;
\set ON_ERROR_STOP 0
select portal_cotizar(:'inv', jsonb_build_object('precios', jsonb_build_array(jsonb_build_object('linea_id', :'motor', 'precio_unitario', 100))));
\set ON_ERROR_STOP 1
reset role;
do $$ begin assert (select count(*) from compras_cotizaciones) = 0, 'no cotiza una línea no marcada'; end $$;
-- 2. Se le suma el waipe: misma invitación, dos líneas
set role authenticated;
set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';
select invitar_proveedores(:'sc', null, array['45450000-0000-0000-0000-00000000000a']::uuid[], null, null, null, array[:'waipe']::uuid[]);
reset role;
do $$ begin
  assert (select count(*) from proveedor_invitaciones) = 1, 'no duplica la invitación';
  assert (select cardinality(lineas) from proveedor_invitaciones) = 2, 'suma la línea nueva';
end $$;
-- 3. Una invitación por tipo (044) que luego recibe una línea suelta: queda como lista de líneas
update proveedor_invitaciones set lineas = null, tipos = '{insumo}';
set role authenticated;
select invitar_proveedores(:'sc', null, array['45450000-0000-0000-0000-00000000000a']::uuid[], null, null, null, array[:'motor']::uuid[]);
reset role;
do $$ begin
  assert (select tipos is null and cardinality(lineas) = 2 from proveedor_invitaciones), 'insumo (waipe) + motor = 2 líneas';
end $$;
-- 4. Una línea de otra SC no se acepta
set role authenticated;
\set ON_ERROR_STOP 0
select invitar_proveedores(:'sc', null, array['45450000-0000-0000-0000-00000000000a']::uuid[], null, null, null, array['00000000-0000-0000-0000-000000000001']::uuid[]);
\set ON_ERROR_STOP 1
-- 5. El proveedor cotiza sus dos líneas
set request.jwt.claim.sub = '66666666-6666-6666-6666-666666666666';
select portal_cotizar(:'inv', jsonb_build_object('precios', jsonb_build_array(
  jsonb_build_object('linea_id', :'motor', 'precio_unitario', 100), jsonb_build_object('linea_id', :'waipe', 'precio_unitario', 1.5))))->>'id' is not null as cotizo;
reset role;
do $$ begin assert (select subtotal from compras_cotizaciones) = 115, 'cotizó motor 100 + waipe 15'; end $$;
-- 6. Cada línea con su unidad; la SC toma el tipo y la unidad de sus líneas
select id as v1 from vehiculos order by codigo limit 1 \gset
select id as v2 from vehiculos order by codigo offset 1 limit 1 \gset
set role authenticated;
set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';
select guardar_solicitud_compra(jsonb_build_object('justificacion', 'Prueba 045 unidades', 'lineas', jsonb_build_array(
  jsonb_build_object('descripcion', 'FILTRO', 'cantidad', 1, 'tipo', 'repuesto', 'vehiculo_id', :'v1'),
  jsonb_build_object('descripcion', 'GRASA', 'cantidad', 1, 'tipo', 'insumo', 'vehiculo_id', :'v1'),
  jsonb_build_object('descripcion', 'TRAPO', 'cantidad', 1, 'tipo', 'insumo', 'vehiculo_id', :'v1'))))->>'id' as sc2 \gset
reset role;
do $$ declare s record; begin
  select * into s from compras_solicitudes where justificacion = 'Prueba 045 unidades';
  assert s.tipo = 'insumo', 'la SC toma el tipo que más se repite en sus líneas';
  assert s.vehiculo_id = (select id from vehiculos order by codigo limit 1), 'todas las líneas son de la misma unidad: la SC queda con esa unidad';
  assert (select count(*) from compras_lineas where solicitud_id = s.id and vehiculo_id is not null) = 3, 'cada línea guarda su unidad';
end $$;
set role authenticated;
select guardar_solicitud_compra(jsonb_build_object('id', :'sc2', 'justificacion', 'Prueba 045 unidades', 'lineas', (select jsonb_agg(jsonb_build_object('id', l.id, 'descripcion', l.descripcion, 'cantidad', 1,
  'tipo', case when l.descripcion = 'FILTRO' then 'reparacion' else l.tipo end, 'vehiculo_id', case when l.descripcion = 'TRAPO' then :'v2' else :'v1' end) order by l.numero_linea)
  from compras_lineas l where l.solicitud_id = :'sc2')))->>'id' is not null as ok;
reset role;
set taller.sc2 = :'sc2';
do $$ declare s record; begin
  select * into s from compras_solicitudes where id = current_setting('taller.sc2')::uuid;
  assert s.tipo = 'reparacion', 'si una línea es reparación, la SC es de reparación';
  assert s.vehiculo_id is null, 'líneas de distintas unidades: la SC no tiene una sola unidad';
end $$;
select 'PRUEBA 045 OK';
