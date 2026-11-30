-- Prueba del 033: bodega de controlistas, nombre comercial, proveedor en reparación, revisión del técnico,
-- piezas entre unidades y salidas masivas para el S3. Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP 1
insert into articulos (id, codigo, nombre, tipo, subcentro) values
  ('aaaaaaaa-3333-0000-0000-000000000001', 'SAE15W40', 'SAE 15W40 (GL)', 'CONTABLE', 'PREVENTIVO'),
  ('aaaaaaaa-3333-0000-0000-000000000002', 'PENETRANTE', 'PENETRANTE', 'CONTABLE', null),
  ('aaaaaaaa-3333-0000-0000-000000000003', 'GUAIPE', 'GUAIPE', 'EXTRACONTABLE', null);
insert into articulos_costos (articulo_id, costo) values ('aaaaaaaa-3333-0000-0000-000000000001', 20), ('aaaaaaaa-3333-0000-0000-000000000002', 4);
insert into saldo_inicial (articulo_id, conteo_fisico) values ('aaaaaaaa-3333-0000-0000-000000000001', 100), ('aaaaaaaa-3333-0000-0000-000000000002', 50), ('aaaaaaaa-3333-0000-0000-000000000003', 30);
insert into proveedores (id, nombre, tipo, nombre_comercial) values ('bbbbbbbb-3333-0000-0000-000000000001', 'VERGARA OTTO LUGO', 'taller_externo', 'TRUCKING');
set role authenticated;

-- ===== Bodega de controlistas
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
select transferir_a_controlistas('{"articulo_id":"aaaaaaaa-3333-0000-0000-000000000001","cantidad":10}') is not null as transferido;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select abrir_ot(jsonb_build_object('id_local','33333333-0000-0000-0000-000000000033','vehiculo_id',(select id from vehiculos where codigo='DP176'),'lectura',99999,'motivo_ingreso','preventivo',
  'solicitudes','[{"descripcion":"Cambio de aceite","taller_sugerido":"mecanica"}]'::jsonb))->>'ot_numero' as ot;
set request.jwt.claim.sub = '55555555-5555-5555-5555-555555555555';
do $$ declare r jsonb; ok boolean := false; begin
  assert (select saldo from v_saldos_controlistas where codigo = 'SAE15W40') = 10, 'el controlista ve 10 en su bodega';
  begin perform transferir_a_controlistas('{"articulo_id":"aaaaaaaa-3333-0000-0000-000000000001","cantidad":1}'); exception when others then ok := true; end;
  assert ok, 'el controlista no transfiere (lo hace bodega)';
  ok := false; begin perform consumir_controlistas('{"articulo_id":"aaaaaaaa-3333-0000-0000-000000000001","cantidad":2}'); exception when others then ok := true; end;
  assert ok, 'el uso exige la unidad';
  r := consumir_controlistas(jsonb_build_object('articulo_id','aaaaaaaa-3333-0000-0000-000000000001','cantidad',4,'vehiculo_id',(select id from vehiculos where codigo='DP176'),'lugar','Patio norte'));
  assert r->>'orden_trabajo_id' is not null, 'se carga sola a la OT abierta de la unidad';
  r := consumir_controlistas(jsonb_build_object('articulo_id','aaaaaaaa-3333-0000-0000-000000000001','cantidad',1,'vehiculo_id',(select id from vehiculos where codigo='DC014')));
  assert r->>'orden_trabajo_id' is null, 'unidad sin OT: queda solo en la unidad';
  perform devolver_de_controlistas('{"articulo_id":"aaaaaaaa-3333-0000-0000-000000000001","cantidad":5}');
  assert (select saldo from v_saldos_controlistas where codigo = 'SAE15W40') = 0, '10 − 4 − 1 − 5 = 0';
end $$;
reset role;
do $$ begin
  assert (select saldo from v_saldos_articulo where codigo = 'SAE15W40') = 95, 'kardex: 100 − 10 + 5 = 95';
end $$;
set role authenticated;
set request.jwt.claim.sub = '88888888-8888-8888-8888-888888888888';
do $$ begin
  assert (select repuestos_mecanica from v_ot_costos where orden_trabajo_id = (select id from ordenes_trabajo where id_local = '33333333-0000-0000-0000-000000000033')) = 80, 'la OT carga 4 × $20';
end $$;

-- ===== Revisión del técnico (checklist y daños)
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
do $$ declare v uuid := (select id from ordenes_trabajo where id_local = '33333333-0000-0000-0000-000000000033'); r jsonb; ok boolean := false; it uuid := (select id from items_checklist where activo order by orden limit 1);
  it2 uuid := (select id from items_checklist where activo order by orden offset 1 limit 1); begin
  begin perform guardar_revision_ot(jsonb_build_object('orden_trabajo_id', v, 'checklist', jsonb_build_array(jsonb_build_object('item_checklist_id', it, 'resultado', 'danado')))); exception when others then ok := true; end;
  assert ok, 'dañado sin observación = error';
  r := guardar_revision_ot(jsonb_build_object('orden_trabajo_id', v, 'checklist', jsonb_build_array(jsonb_build_object('item_checklist_id', it, 'resultado', 'ok'), jsonb_build_object('item_checklist_id', it2, 'resultado', 'falta', 'observacion', 'No tiene')),
       'danos', jsonb_build_array(jsonb_build_object('numero_marca', 1, 'vista', 'frontal', 'posicion_x', 0.5, 'posicion_y', 0.5, 'tipo_dano', 'golpe', 'descripcion', 'Parachoques'))));
  assert (r->>'checklist')::int = 2 and (r->>'danos')::int = 1, 'el técnico registra la revisión';
  -- volver a guardar corrige, no duplica
  perform guardar_revision_ot(jsonb_build_object('orden_trabajo_id', v, 'checklist', jsonb_build_array(jsonb_build_object('item_checklist_id', it2, 'resultado', 'ok'))));
  assert (select count(*) from ot_checklist where orden_trabajo_id = v) = 2 and (select resultado from ot_checklist where orden_trabajo_id = v and item_checklist_id = it2) = 'ok', 'se corrige sin duplicar';
  assert (select revision_por from ordenes_trabajo where id = v) = '22222222-2222-2222-2222-222222222222', 'queda quién hizo la revisión';
end $$;

-- ===== Piezas entre unidades
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
do $$ declare vid uuid; ok boolean := false; begin
  vid := guardar_pieza_entre_unidades(jsonb_build_object('vehiculo_origen_id', (select id from vehiculos where codigo='DC014'), 'vehiculo_destino_id', (select id from vehiculos where codigo='DP176'),
          'pieza', 'motor de arranque', 'motivo', 'DP176 en ruta, DC014 parado'));
  assert (select estado = 'por_reponer' and pieza = 'MOTOR DE ARRANQUE' and ot_numero is not null from v_piezas_entre_unidades where id = vid), 'queda por reponer, ligada a la OT de destino';
  begin perform cerrar_pieza_entre_unidades(vid, 'repuesta', ''); exception when others then ok := true; end;
  assert ok, 'al reponer hay que decir cómo';
  perform cerrar_pieza_entre_unidades(vid, 'repuesta', 'Compra SC-2026-00010');
  assert (select estado from piezas_entre_unidades where id = vid) = 'repuesta', 'repuesta';
  ok := false; begin perform guardar_pieza_entre_unidades(jsonb_build_object('vehiculo_origen_id', (select id from vehiculos where codigo='DC014'), 'vehiculo_destino_id', (select id from vehiculos where codigo='DC014'), 'pieza', 'x')); exception when others then ok := true; end;
  assert ok, 'origen y destino distintos';
end $$;

-- ===== Proveedor en la solicitud de reparación
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
do $$ declare r jsonb; begin
  r := guardar_solicitud_compra(jsonb_build_object('origen', 'bodega', 'tipo', 'reparacion', 'prioridad', 'media', 'justificacion', 'Reparar alternador',
         'lineas', jsonb_build_array(jsonb_build_object('descripcion', 'Reparación de alternador', 'cantidad', 1))));
  perform asignar_proveedor_solicitud((r->>'id')::uuid, 'bbbbbbbb-3333-0000-0000-000000000001');
  assert (select proveedor_id from compras_solicitudes where id = (r->>'id')::uuid) = 'bbbbbbbb-3333-0000-0000-000000000001', 'la reparación queda con su proveedor (TRUCKING)';
end $$;

-- ===== Salidas masivas para el S3
reset role;
insert into movimientos_inventario (fecha, articulo_id, salida, movil, observacion) values
  (current_date, 'aaaaaaaa-3333-0000-0000-000000000001', 2, 'CUADRILLA', 'prueba'), (current_date, 'aaaaaaaa-3333-0000-0000-000000000001', 3, 'cuadrilla', 'prueba'),
  (current_date, 'aaaaaaaa-3333-0000-0000-000000000002', 1, 'BARRIO LINDO', 'prueba'), (current_date, 'aaaaaaaa-3333-0000-0000-000000000003', 5, 'CUADRILLA', 'prueba'),
  (current_date, 'aaaaaaaa-3333-0000-0000-000000000002', 7, 'DC001', 'prueba');
update movimientos_inventario set s3 = 'S3-OLD' where articulo_id = 'aaaaaaaa-3333-0000-0000-000000000002' and movil = 'DC001';
set role authenticated;
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
do $$ declare r jsonb := salidas_syscompsa(current_date - 1, current_date); f jsonb; ids uuid[]; n int; begin
  select x into f from jsonb_array_elements(r->'filas') x where x->>'no_parte' = 'SAE15W40' and x->>'centro' = 'CUADRILLA';
  assert (f->>'cantidad')::numeric = 5 and f->>'subcentro' = 'PREVENTIVO', 'CUADRILLA: 2 + 3 = 5 galones, subcentro del artículo: ' || r::text;
  assert not exists (select 1 from jsonb_array_elements(r->'filas') x where x->>'no_parte' = 'GUAIPE'), 'los extracontables no van';
  assert not exists (select 1 from jsonb_array_elements(r->'filas') x where x->>'centro' = 'DC001' and x->>'no_parte' = 'PENETRANTE'), 'lo que ya tiene S3 no va';
  assert exists (select 1 from jsonb_array_elements(r->'filas') x where x->>'no_parte' = 'PENETRANTE' and x->>'centro' = 'BARRIO LINDO' and x->>'subcentro' = 'CORRECTIVO'), 'sin subcentro = CORRECTIVO';
  select array_agg(x::text::uuid) into ids from jsonb_array_elements_text(r->'ids') x;
  n := marcar_s3_masivo(ids, 'S3-777');
  assert n = (r->>'movimientos')::int, 'todas quedan con el S3';
  assert jsonb_array_length(salidas_syscompsa(current_date - 1, current_date)->'filas') = 0, 'ya no se vuelven a listar';
end $$;
set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';
do $$ declare ok boolean := false; begin
  begin perform salidas_syscompsa(current_date, current_date); exception when others then ok := true; end;
  assert ok, 'solo bodega';
end $$;
reset role;
select 'PRUEBA 033 OK';
