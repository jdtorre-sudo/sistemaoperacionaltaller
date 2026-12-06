-- Prueba del 051: inhabilitar códigos y conteo formal con fecha de corte. Antes: reiniciar_bd.sh
\set ON_ERROR_STOP 1
insert into articulos (id, codigo, nombre, tipo) values
  ('cccccccc-0000-0000-0000-000000000001', 'FLT-051', 'FILTRO 051', 'CONTABLE'),
  ('cccccccc-0000-0000-0000-000000000002', 'ACE-051', 'ACEITE 051 (GL)', 'CONTABLE'),
  ('cccccccc-0000-0000-0000-000000000003', 'ABR-051', 'ABRAZADERA 051', 'CONTABLE'),
  ('cccccccc-0000-0000-0000-000000000004', 'GUA-051', 'GUAIPE 051', 'EXTRACONTABLE');
insert into saldo_inicial (articulo_id, conteo_fisico) values ('cccccccc-0000-0000-0000-000000000001', 10), ('cccccccc-0000-0000-0000-000000000003', 93);
-- movimientos antes y después del corte (04/12)
insert into movimientos_inventario (fecha, articulo_id, entrada, salida, observacion) values
  ('2026-12-03', 'cccccccc-0000-0000-0000-000000000001', 5, 0, 'Prueba'),   -- saldo al 04/12 = 15
  ('2026-12-05', 'cccccccc-0000-0000-0000-000000000001', 0, 2, 'Prueba');   -- después del conteo
select _cargar_conteo_formal(jsonb_build_object('nombre', 'Conteo formal prueba', 'fecha', '2026-12-04', 'responsable', 'Bodega',
  'contados', jsonb_build_array(jsonb_build_object('cod', 'flt-051', 'fisico', 12, 'obs', 'Hoja 1/1'),
                                jsonb_build_object('cod', 'ACE-051', 'fisico', null, 'obs', 'REVISAR UNIDAD'),
                                jsonb_build_object('cod', 'GUA-051', 'fisico', 4),
                                jsonb_build_object('cod', 'NO-EXISTE', 'fisico', 1)),
  'inhabilitar', jsonb_build_array(jsonb_build_object('cod', 'ABR-051', 'obs', 'Anotado NO')))) as r \gset
\echo :r
select set_config('prueba.r', :'r', false);
do $$ declare r jsonb := current_setting('prueba.r')::jsonb; begin
  assert r->'no_encontrados' = '["NO-EXISTE"]', 'reporta el código que no está';
  assert r->'no_contables' = '["GUA-051"]', 'no carga extracontables';
  assert (r->>'lineas')::int = 3 and (r->>'inhabilitados')::int = 1, 'líneas e inhabilitados';
  assert (select calculado from inv_toma_lineas where articulo_id = 'cccccccc-0000-0000-0000-000000000001') = 15, 'compara con el saldo al 04/12, no el de hoy';
  assert (select estado from inv_tomas where nombre = 'Conteo formal prueba') = 'POR APROBAR', 'queda por aprobar';
  assert (select inhabilitado from articulos where codigo = 'ABR-051'), 'quedó inhabilitado';
end $$;
-- Volver a cargar el mismo conteo: no
do $$ begin perform _cargar_conteo_formal('{"nombre":"Conteo formal prueba","fecha":"2026-12-04"}'); raise exception 'no debía'; exception when others then assert sqlerrm like 'Ya existe%', sqlerrm; end $$;

select (select id from inv_tomas where nombre = 'Conteo formal prueba') as toma,
       (select id from inv_toma_lineas where articulo_id = 'cccccccc-0000-0000-0000-000000000002') as linea_ace \gset
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select fijar_clave_aprobacion('4321');
-- El código inhabilitado no recibe movimientos ni se pide en compras
do $$ begin insert into movimientos_inventario (fecha, articulo_id, salida, observacion) values (current_date, 'cccccccc-0000-0000-0000-000000000003', 1, 'Prueba'); raise exception 'no debía';
  exception when others then assert sqlerrm like '%inhabilitado%', sqlerrm; end $$;
-- Bodega confirma la unidad del aceite (vuelve a conteo, escribe y reenvía)
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
select cambiar_estado_toma(:'toma', 'EN CONTEO');
select registrar_conteo_toma(:'linea_ace', 26.3, 'Confirmado (prueba)');
select cambiar_estado_toma(:'toma', 'POR APROBAR');
-- Entra un movimiento con fecha anterior al corte antes de aprobar: se toma en cuenta
reset role;
insert into movimientos_inventario (fecha, articulo_id, entrada) values ('2026-12-02', 'cccccccc-0000-0000-0000-000000000001', 1);   -- saldo al 04/12 = 16
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select aprobar_toma(:'toma', '4321') as ajustes;
reset role;
do $$ begin
  assert _saldo_articulo('cccccccc-0000-0000-0000-000000000001', '2026-12-04') = 12, 'al 04/12 queda el conteo';
  assert _saldo_articulo('cccccccc-0000-0000-0000-000000000001') = 10, 'hoy = conteo − salida del 05/12';
  assert _saldo_articulo('cccccccc-0000-0000-0000-000000000002', '2026-12-04') = 26.3, 'el aceite queda con lo confirmado';
  assert _saldo_articulo('cccccccc-0000-0000-0000-000000000003') = 0, 'el inhabilitado queda en 0 (ajuste permitido)';
  assert (select fecha from movimientos_inventario where ajuste = 'CONTEO' and articulo_id = 'cccccccc-0000-0000-0000-000000000001') = '2026-12-04', 'el ajuste queda con fecha del corte';
end $$;
-- Habilitar e inhabilitar desde la pantalla (bodega)
set role authenticated;
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
do $$ begin perform inhabilitar_articulo('cccccccc-0000-0000-0000-000000000001', ' '); raise exception 'no debía'; exception when others then assert sqlerrm like '%motivo%', sqlerrm; end $$;
select inhabilitar_articulo('cccccccc-0000-0000-0000-000000000001', 'Código repetido');
do $$ begin assert (select inhabilitado and inhabilitado_motivo = 'Código repetido' from v_saldos_articulo where id = 'cccccccc-0000-0000-0000-000000000001'), 'la vista lo muestra'; end $$;
select habilitar_articulo('cccccccc-0000-0000-0000-000000000003');
insert into movimientos_inventario (fecha, articulo_id, entrada) values (current_date, 'cccccccc-0000-0000-0000-000000000003', 1);
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';   -- técnico: no
do $$ begin perform inhabilitar_articulo('cccccccc-0000-0000-0000-000000000003', 'x'); raise exception 'no debía'; exception when others then assert sqlerrm like 'Solo bodega%', sqlerrm; end $$;
reset role;
\echo PRUEBA 051 OK
