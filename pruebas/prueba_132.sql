-- Prueba del 132: cierre de bodega de soldadura en la OT (lo hace el líder de soldadura).
-- Antes: reiniciar_bd.sh (con el 132) y prueba_101.sql (deja una OT abierta con insumos de soldadura). Datos inventados.
\set ON_ERROR_STOP 1
select id as ot from ordenes_trabajo where id_local = 'dddddddd-0101-0000-0000-000000000001' \gset
select id as ele from soldadura_articulos where codigo = 'ELE-T101' \gset

\echo '--- 1. Aplica porque hay insumos de soldadura; el bodeguero general no lo puede hacer'
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
do $$ declare ok boolean := false; begin
  assert (select (x->>'aplica')::boolean and not (x->>'puede')::boolean from jsonb_array_elements(cierres_ot((select id from ordenes_trabajo where id_local = 'dddddddd-0101-0000-0000-000000000001'))) x where x->>'area' = 'bodega_soldadura'), 'aplica y el bodeguero no puede';
  begin perform cerrar_area_ot((select id from ordenes_trabajo where id_local = 'dddddddd-0101-0000-0000-000000000001'), 'bodega_soldadura'); exception when others then ok := sqlerrm like '%líder de soldadura%'; end;
  assert ok, 'el bodeguero general no cierra la bodega de soldadura';
  assert (select x->>'ok' = 'false' from jsonb_array_elements(condiciones_cierre_ot((select id from ordenes_trabajo where id_local = 'dddddddd-0101-0000-0000-000000000001'))) x where x->>'k' = 'cierre_bodega_soldadura'), 'para cerrar la OT falta el cierre de bodega de soldadura';
end $$;

\echo '--- 2. El líder de soldadura cierra; ya no se despacha, devuelve ni anula'
set request.jwt.claim.sub = '77777777-7777-7777-7777-777777777777';
select cerrar_area_ot(:'ot', 'bodega_soldadura', 'insumos revisados') is not null as ok \gset
do $$ declare ok boolean; v_ot uuid := (select id from ordenes_trabajo where id_local = 'dddddddd-0101-0000-0000-000000000001'); v_d uuid; begin
  ok := false; begin perform despachar_soldadura(jsonb_build_object('articulo_id', (select id from soldadura_articulos where codigo = 'ELE-T101'), 'cantidad', 1, 'orden_trabajo_id', v_ot));
    exception when others then ok := sqlerrm like 'El cierre de bodega de soldadura%'; end;
  assert ok, 'no se despacha más';
  select id into v_d from soldadura_movimientos where orden_trabajo_id = v_ot and origen = 'despacho_ot' and not anulado limit 1;
  ok := false; begin perform devolver_soldadura_ot(jsonb_build_object('despacho_id', v_d, 'cantidad', 1)); exception when others then ok := sqlerrm like 'El cierre de bodega de soldadura%'; end;
  assert ok, 'no se devuelve';
  assert (select x->>'ok' = 'true' from jsonb_array_elements(condiciones_cierre_ot(v_ot)) x where x->>'k' = 'cierre_bodega_soldadura'), 'la condición de cierre de la OT ya está';
end $$;

\echo '--- 3. Reabrir con motivo y volver a despachar'
select reabrir_area_ot(:'ot', 'bodega_soldadura', 'Faltó un electrodo') is not null as ok \gset
select despachar_soldadura(jsonb_build_object('articulo_id', :'ele', 'cantidad', 1, 'orden_trabajo_id', :'ot')) is not null as ok \gset
select cerrar_area_ot(:'ot', 'bodega_soldadura') is not null as ok \gset
do $$ begin
  assert (select count(*) from ot_cierres_area where orden_trabajo_id = (select id from ordenes_trabajo where id_local = 'dddddddd-0101-0000-0000-000000000001') and area = 'bodega_soldadura') = 2, 'quedó el reabierto (anulado) y el nuevo';
end $$;
\echo 'PRUEBA 132 OK'
