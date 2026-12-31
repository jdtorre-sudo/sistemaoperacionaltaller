-- Prueba del 128: documento por artículo en la recepción, 3 cierres de la OT, OT de cuadrilla e ingresos al sistema.
-- Antes: reiniciar_bd.sh y preparar_fase9.sql. Datos inventados.
\set ON_ERROR_STOP 1
select id as u_jefe from usuarios where correo = 'jefe@taller.local' \gset
select id as u_lider from usuarios where correo = 'lider@taller.local' \gset
select id as u_bod from usuarios where correo = 'bodega@taller.local' \gset
select id as u_ctl from usuarios where correo = 'control@taller.local' \gset
select id as u_tec from usuarios where correo = 'tecnico@taller.local' \gset
select id as u_adm from usuarios where correo = 'admin@taller.local' \gset

\echo '--- 1. Compras: cada artículo llega con su documento'
set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';
select guardar_solicitud_compra('{"tipo":"repuesto","justificacion":"Prueba128","lineas":[{"articulo_id":"aaaaaaaa-9999-0000-0000-000000000002","cantidad":4},{"articulo_id":"aaaaaaaa-9999-0000-0000-000000000001","cantidad":1}]}')->>'numero' as sc;
\set sc '(select id from compras_solicitudes where justificacion = ''Prueba128'')'
\set l1 '(select id from compras_lineas where solicitud_id = (select id from compras_solicitudes where justificacion = ''Prueba128'') and articulo_id = ''aaaaaaaa-9999-0000-0000-000000000002'')'
\set l2 '(select id from compras_lineas where solicitud_id = (select id from compras_solicitudes where justificacion = ''Prueba128'') and articulo_id = ''aaaaaaaa-9999-0000-0000-000000000001'')'
select guardar_cotizacion_compra(jsonb_build_object('solicitud_id', :sc, 'proveedor_id', (select id from proveedores where nombre like 'Importadora%'), 'iva_pct', 15,
  'precios', jsonb_build_array(jsonb_build_object('linea_id', :l1, 'precio_unitario', 10), jsonb_build_object('linea_id', :l2, 'precio_unitario', 30))))->>'subtotal';
select elegir_cotizacion_compra((select id from compras_cotizaciones where solicitud_id = :sc), null)->>'estado';
select recibir_compra(jsonb_build_object('solicitud_id', :sc, 'documento_tipo', 'factura', 'documento', '001-0099', 'items', jsonb_build_array(
  jsonb_build_object('linea_id', :l1, 'cantidad', 4, 'documento_tipo', 'nota_entrega', 'documento', 'NE-55'),
  jsonb_build_object('linea_id', :l2, 'cantidad', 1))))->>'estado';
do $$ begin
  assert (select string_agg(ri.documento_tipo || ':' || ri.documento, ' ' order by ri.documento) from compras_recepcion_items ri join compras_lineas l on l.id = ri.linea_id join compras_solicitudes s on s.id = l.solicitud_id where s.justificacion = 'Prueba128')
         = 'factura:001-0099 nota_entrega:NE-55', 'cada artículo con su documento (y el general para el que no trae)';
  assert (select count(*) from movimientos_inventario where factura = 'NE NE-55') = 1, 'el kardex muestra la nota de entrega del artículo';
end $$;
select documento_item_recepcion((select ri.id from compras_recepcion_items ri where ri.documento = 'NE-55'), 'guia_remision', 'GR-77');
do $$ begin
  assert (select count(*) from compras_recepcion_items where documento_tipo = 'guia_remision' and documento = 'GR-77') = 1, 'se corrige el documento';
  assert (select count(*) from movimientos_inventario where factura = 'Guía GR-77') = 1, 'y el kardex también';
end $$;

\echo '--- 2. OT de cuadrilla: solo con el permiso «Abrir OT de cuadrilla»'
set request.jwt.claim.sub = :'u_ctl';
do $$ declare ok boolean := false; begin
  begin perform abrir_ot(jsonb_build_object('id_local', gen_random_uuid(), 'vehiculo_id', (select id from vehiculos where codigo = 'DC014'), 'lectura', 999999, 'motivo_ingreso', 'cuadrilla'));
  exception when others then ok := sqlerrm like '%no puede abrir%'; end;
  assert ok, 'sin el permiso, el controlista no abre OT';
end $$;
reset request.jwt.claim.sub;
update usuarios set permisos_extra = array_append(permisos_extra, 'ot_cuadrilla') where correo = 'control@taller.local';
set request.jwt.claim.sub = :'u_ctl';
do $$ declare ok boolean := false; begin
  begin perform abrir_ot(jsonb_build_object('id_local', gen_random_uuid(), 'vehiculo_id', (select id from vehiculos where codigo = 'DC014'), 'lectura', 999999, 'motivo_ingreso', 'correctivo'));
  exception when others then ok := sqlerrm like '%no puede abrir%'; end;
  assert ok, 'con el permiso abre solo OT de cuadrilla, no correctivas';
end $$;
select abrir_ot(jsonb_build_object('id_local', gen_random_uuid(), 'vehiculo_id', (select id from vehiculos where codigo = 'DC014'), 'lectura', 999999, 'motivo_ingreso', 'cuadrilla',
  'solicitudes', jsonb_build_array(jsonb_build_object('descripcion', 'Luces de freno no encienden', 'taller_sugerido', 'mecanica'))))->>'ot_numero' as ot_num \gset
select id as ot from ordenes_trabajo where numero = :'ot_num' \gset
select count(*) = 1 and bool_and(falla like 'Luces%') as ok from ot_cuadrilla_lista() \gset
\if :ok \else \echo 'FALLA: el controlista no ve su OT de cuadrilla' \\ select 1/0; \endif

\echo '--- 3. Tres cierres'
reset request.jwt.claim.sub;
insert into ot_trabajos (orden_trabajo_id, numero_linea, taller, intervencion_id, sistema_nombre, intervencion_nombre, cantidad, horas_unitarias, horas_estandar, estado, origen)
select :'ot', x.n, x.t, (select i.id from intervenciones i join sistemas s on s.id = i.sistema_id where s.taller = x.t and i.activo limit 1), 'Sistema', 'Prueba', 1, 1, 1, 'pendiente', 'preventivo'
  from (values (1, 'mecanica'), (2, 'soldadura')) x(n, t);
insert into ot_repuestos (orden_trabajo_id, numero_linea, articulo_id, cantidad, taller) values (:'ot', 1, 'aaaaaaaa-9999-0000-0000-000000000002', 1, 'mecanica');
set request.jwt.claim.sub = :'u_jefe';
select string_agg((x->>'area') || '=' || (x->>'aplica') || '/' || (x->>'puede'), ' ') as r from jsonb_array_elements(cierres_ot(:'ot')) x \gset
\echo :r
select :'r' = 'mecanica=true/true soldadura=true/false bodega=true/false bodega_soldadura=false/false' as ok \gset
\if :ok \else \echo 'FALLA: aplica / quién puede' \\ select 1/0; \endif
do $$ declare ok boolean := false; begin
  begin perform cerrar_area_ot((select id from ordenes_trabajo where motivo_ingreso = 'cuadrilla'), 'mecanica'); exception when others then ok := sqlerrm like '%Trabajos de mecánica terminados%'; end;
  assert ok, 'no cierra mecánica con trabajos pendientes';
end $$;
update ot_trabajos set estado = 'terminado', terminado_en = now() where orden_trabajo_id = :'ot' and taller = 'mecanica';
reset request.jwt.claim.sub;
insert into ot_control_calidad (orden_trabajo_id, taller, resultado) values (:'ot', 'mecanica', 'aprobado');
set request.jwt.claim.sub = :'u_jefe';
select cerrar_area_ot(:'ot', 'mecanica', 'listo') is not null as ok \gset
do $$ declare ok boolean := false; begin
  begin insert into ot_trabajos (orden_trabajo_id, numero_linea, taller, intervencion_id, sistema_nombre, intervencion_nombre, cantidad, horas_unitarias, horas_estandar, estado, origen)
        select (select id from ordenes_trabajo where motivo_ingreso = 'cuadrilla'), 3, 'mecanica', i.id, 'S', i.nombre, 1, 1, 1, 'pendiente', 'preventivo' from intervenciones i join sistemas s on s.id = i.sistema_id where s.taller = 'mecanica' and i.activo limit 1;
  exception when others then ok := sqlerrm like 'El cierre de mecánica%'; end;
  assert ok, 'después del cierre de mecánica no se agregan trabajos de mecánica';
  begin update ot_trabajos set observacion = 'cambio' where orden_trabajo_id = (select id from ordenes_trabajo where motivo_ingreso = 'cuadrilla') and taller = 'mecanica'; ok := false;
  exception when others then ok := sqlerrm like 'El cierre de mecánica%'; end;
  assert ok, 'ni se cambian';
  begin perform cerrar_area_ot((select id from ordenes_trabajo where motivo_ingreso = 'cuadrilla'), 'soldadura'); ok := false; exception when others then ok := sqlerrm like '%líder de soldadura%'; end;
  assert ok, 'el jefe de patio no cierra soldadura';
end $$;
-- soldadura sigue abierta: el jefe aún puede cambiar trabajos de soldadura
update ot_trabajos set observacion = 'ok' where orden_trabajo_id = :'ot' and taller = 'soldadura';
update ot_trabajos set estado = 'terminado', terminado_en = now() where orden_trabajo_id = :'ot' and taller = 'soldadura';
set request.jwt.claim.sub = :'u_lider';
select cerrar_area_ot(:'ot', 'soldadura') is not null as ok \gset
set request.jwt.claim.sub = :'u_jefe';
do $$ declare ok boolean := false; begin
  begin perform cambiar_estado_ot((select id from ordenes_trabajo where motivo_ingreso = 'cuadrilla'), 'entregado', 'cierre'); exception when others then ok := sqlerrm like '%Cierre de bodega%'; end;
  assert ok, 'sin el cierre de bodega no se cierra la OT';
end $$;
set request.jwt.claim.sub = :'u_bod';
select cerrar_area_ot(:'ot', 'bodega') is not null as ok \gset
do $$ declare ok boolean := false; begin
  begin insert into ot_repuestos (orden_trabajo_id, numero_linea, articulo_id, cantidad, taller) values ((select id from ordenes_trabajo where motivo_ingreso = 'cuadrilla'), 2, 'aaaaaaaa-9999-0000-0000-000000000002', 1, 'mecanica');
  exception when others then ok := sqlerrm like 'El cierre de bodega%'; end;
  assert ok, 'después del cierre de bodega no se agregan repuestos';
end $$;
\echo '--- reabrir con motivo y volver a cerrar'
do $$ declare ok boolean := false; begin
  begin perform reabrir_area_ot((select id from ordenes_trabajo where motivo_ingreso = 'cuadrilla'), 'bodega', ''); exception when others then ok := sqlerrm like '%por qué%'; end;
  assert ok, 'reabrir pide motivo';
end $$;
select reabrir_area_ot(:'ot', 'bodega', 'Faltó un filtro') is not null as ok \gset
insert into ot_repuestos (orden_trabajo_id, numero_linea, articulo_id, cantidad, taller) values (:'ot', 2, 'aaaaaaaa-9999-0000-0000-000000000002', 1, 'mecanica');
select cerrar_area_ot(:'ot', 'bodega') is not null as ok \gset
reset request.jwt.claim.sub;
select count(*) = 1 as ok from ot_cierres_area where orden_trabajo_id = :'ot' and area = 'bodega' and anulado and anulado_motivo = 'Faltó un filtro' \gset
\if :ok \else \echo 'FALLA: el cierre reabierto no quedó anulado con su motivo' \\ select 1/0; \endif
set request.jwt.claim.sub = :'u_jefe';
select cambiar_estado_ot(:'ot', 'entregado', 'Cierre de la OT');
select estado = 'entregado' as ok from ordenes_trabajo where id = :'ot' \gset
\if :ok \else \echo 'FALLA: con los 3 cierres no se cerró la OT' \\ select 1/0; \endif

\echo '--- 4. Ingresos al sistema'
set request.jwt.claim.sub = :'u_tec';
select registrar_ingreso('clave', 'Celular · Chrome');
select registrar_ingreso('reanudo', 'Celular · Chrome');
set request.jwt.claim.sub = :'u_jefe';
do $$ declare ok boolean := false; begin
  begin perform * from actividad_usuarios(current_date, current_date); exception when others then ok := sqlerrm like 'Solo el maestro%'; end;
  assert ok, 'el jefe no ve los ingresos';
end $$;
set request.jwt.claim.sub = :'u_adm';
select ingresos = 1 as ok from actividad_usuarios(current_date, current_date) where usuario_id = :'u_tec' \gset
\if :ok \else \echo 'FALLA: el ingreso del técnico no se contó una vez' \\ select 1/0; \endif
select jsonb_array_length(actividad_usuario(:'u_jefe', current_date, current_date)->'acciones') > 0 as ok \gset
\if :ok \else \echo 'FALLA: no salen las acciones del jefe' \\ select 1/0; \endif
\echo 'PRUEBA 128 OK'
