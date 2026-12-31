-- Prueba del 050: medida de las líneas de compra (Unidades, Litros, Galones). Antes: reiniciar_bd.sh
\set ON_ERROR_STOP on
set role authenticated;
select set_config('request.jwt.claims', '{"sub":"33333333-3333-3333-3333-333333333333","role":"authenticated"}', false);
select guardar_solicitud_compra(jsonb_build_object('justificacion', 'Prueba 050', 'lineas', jsonb_build_array(
  jsonb_build_object('descripcion', 'Aceite 15W40', 'cantidad', 5, 'unidad', 'galones', 'tipo', 'insumo'),
  jsonb_build_object('descripcion', 'Refrigerante', 'cantidad', 4, 'unidad', 'Litros', 'tipo', 'insumo'),
  jsonb_build_object('descripcion', 'Filtro', 'cantidad', 2, 'tipo', 'repuesto')))) is not null as creada;
reset role;
do $$ declare m text[]; ok boolean := false; begin
  select array_agg(unidad order by numero_linea) into m from compras_lineas l join compras_solicitudes s on s.id = l.solicitud_id where s.justificacion = 'Prueba 050';
  assert m = array['GL','LT','UND'], 'se guarda como GL, LT y UND: ' || m::text;
  begin
    update compras_lineas set unidad = 'CAJA' where descripcion = 'Filtro' and solicitud_id = (select id from compras_solicitudes where justificacion = 'Prueba 050');
  exception when others then ok := sqlerrm like 'La medida «CAJA» no está en la lista%'; end;  -- 133: la lista sale de Maestros → Unidades de medida
  assert ok, 'otra medida inventada se rechaza';
  raise notice 'PRUEBA 050 OK';
end $$;
