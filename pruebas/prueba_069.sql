-- Prueba del 069: cerrar una SC que bodega ingresó a mano (sin duplicar el kardex).
-- Antes: reiniciar_bd.sh y preparar_fase9.sql.
\set ON_ERROR_STOP 1
set client_min_messages = warning;
set role authenticated;
set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';
select guardar_solicitud_compra('{"tipo":"repuesto","justificacion":"Prueba069","lineas":[{"articulo_id":"aaaaaaaa-9999-0000-0000-000000000002","cantidad":4},{"articulo_id":"aaaaaaaa-9999-0000-0000-000000000001","cantidad":1}]}')->>'numero' as sc;
\set sc '(select id from compras_solicitudes where justificacion = ''Prueba069'')'
\set fil '(select id from compras_lineas where solicitud_id = (select id from compras_solicitudes where justificacion = ''Prueba069'') and articulo_id = ''aaaaaaaa-9999-0000-0000-000000000002'')'
\set alt '(select id from compras_lineas where solicitud_id = (select id from compras_solicitudes where justificacion = ''Prueba069'') and articulo_id = ''aaaaaaaa-9999-0000-0000-000000000001'')'
select guardar_cotizacion_compra(jsonb_build_object('solicitud_id', :sc, 'proveedor_id', (select id from proveedores where nombre like 'Importadora%'), 'iva_pct', 15,
  'precios', jsonb_build_array(jsonb_build_object('linea_id', :fil, 'precio_unitario', 10), jsonb_build_object('linea_id', :alt, 'precio_unitario', 30))))->>'subtotal';
-- 1. Todavía no aprobada: no se puede cerrar
do $$ declare ok boolean := false; begin
  begin perform cerrar_compra_ingreso_manual((select id from compras_solicitudes where justificacion = 'Prueba069'), 'ingreso manual'); exception when others then ok := sqlerrm like '%no está por recibir%'; end;
  assert ok, 'sin aprobar no se cierra';
end $$;
select elegir_cotizacion_compra((select id from compras_cotizaciones where solicitud_id = :sc), null)->>'estado' as estado;

-- 2. Bodega recibe 1 filtro por la SC (entra al kardex) y el resto lo ingresó a mano
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
select recibir_compra(jsonb_build_object('solicitud_id', :sc, 'documento', 'GR-69', 'items', jsonb_build_array(jsonb_build_object('linea_id', :fil, 'cantidad', 1))))->>'estado' as estado;
-- bodega no puede usar el cierre por ingreso manual
do $$ declare ok boolean := false; begin
  begin perform cerrar_compra_ingreso_manual((select id from compras_solicitudes where justificacion = 'Prueba069'), 'ingreso manual'); exception when others then ok := sqlerrm like '%compras o el maestro%'; end;
  assert ok, 'bodega no cierra por ingreso manual';
end $$;

reset role;
create temp table antes as select count(*) n from movimientos_inventario where not anulado;
grant select on antes to authenticated;
set role authenticated;

set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';
do $$ declare ok boolean := false; begin
  begin perform cerrar_compra_ingreso_manual((select id from compras_solicitudes where justificacion = 'Prueba069'), ' '); exception when others then ok := sqlerrm like '%motivo%'; end;
  assert ok, 'pide motivo';
end $$;
select cerrar_compra_ingreso_manual(:sc, 'bodega lo ingresó a mano el 10/12') as r;
do $$ declare s compras_solicitudes; begin
  select * into s from compras_solicitudes where justificacion = 'Prueba069';
  assert s.estado = 'recibido', 'queda recibida: ' || s.estado;
  assert (select count(*) from movimientos_inventario where not anulado) = (select n from antes), 'el kardex no se toca';
  assert (select count(*) from compras_recepciones where solicitud_id = s.id and ingreso_manual) = 1, 'una recepción marcada como ingreso manual';
  assert (select sum(ri.cantidad) from compras_recepcion_items ri join compras_recepciones r on r.id = ri.recepcion_id where r.solicitud_id = s.id and r.ingreso_manual) = 4, 'cubre lo pendiente: 3 filtros + 1 alternador';
  assert (select bool_and(ri.movimiento_id is null) from compras_recepcion_items ri join compras_recepciones r on r.id = ri.recepcion_id where r.ingreso_manual), 'sin movimientos';
  assert s.monto_aprobado = 80.50, 'el monto no baja (sí llegó todo): ' || s.monto_aprobado;
end $$;
-- 3. Ya recibida: no se repite
do $$ declare ok boolean := false; begin
  begin perform cerrar_compra_ingreso_manual((select id from compras_solicitudes where justificacion = 'Prueba069'), 'otra vez'); exception when others then ok := true; end;
  assert ok, 'no se cierra dos veces';
end $$;
-- 4. Se puede anular (vuelve a por recibir) sin tocar el kardex
select anular_recepcion_compra((select id from compras_recepciones where ingreso_manual and solicitud_id = :sc), 'me equivoqué de SC');
do $$ begin
  assert (select estado from compras_solicitudes where justificacion = 'Prueba069') = 'recibido_parcial', 'vuelve a recibido parcial';
  assert (select count(*) from movimientos_inventario where not anulado) = (select n from antes), 'el kardex sigue igual';
end $$;
\echo Prueba 069: TODO OK
