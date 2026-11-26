-- Prueba de actas de entrega/recepción, llantas y descuentos (Fase 8). Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP 1
update items_checklist set valor_reposicion = 35 where nombre = 'Extintor vigente';
\set veh '(select id from vehiculos where codigo=''DP151'')'
\set cond '(select id from conductores where cedula is not null order by apellidos limit 1)'
\set firma '''data:image/png;base64,iVBORw0KGgo='''
set role authenticated;
-- 1) El controlista entrega la unidad (todo OK, llantas con serie)
set request.jwt.claim.sub = '55555555-5555-5555-5555-555555555555';
select registrar_acta_completa('entrega', jsonb_build_object('id_local', '88888888-0000-0000-0000-000000000001', 'vehiculo_id', :veh, 'conductor_id', :cond,
  'fecha_hora', (now() - interval '5 days')::text, 'lectura', 360000, 'combustible', '3/4', 'motivo', 'reingreso',
  'checklist', (select jsonb_agg(jsonb_build_object('item_checklist_id', id, 'resultado', 'ok')) from items_checklist where activo),
  'llantas', '[{"posicion":"E1-I","estado":"ok","serie":"aa111","labrado_mm":12},{"posicion":"E1-D","estado":"ok"},{"posicion":"E2-IE","estado":"ok"},{"posicion":"E2-II","estado":"ok"},{"posicion":"E2-DI","estado":"ok"},{"posicion":"E2-DE","estado":"ok"},{"posicion":"R1","estado":"ok"}]'::jsonb,
  'firma_conductor', :firma, 'firma_responsable', :firma)) ->> 'numero' as entrega;
do $$ begin
  assert (select conductor_asignado_id from vehiculos where codigo = 'DP151') = (select id from conductores where cedula is not null order by apellidos limit 1), 'la unidad queda asignada al chofer';
  assert (select lectura_actual from vehiculos where codigo = 'DP151') = 360000, 'se actualiza el km';
  assert (select count(*) from llantas_registro where momento = 'acta_entrega') = 7, '7 llantas registradas';
end $$;

-- 2) Recepción: falta el extintor, una llanta cortada, otra con serie cambiada y un daño nuevo
select registrar_acta_completa('recepcion', jsonb_build_object('id_local', '88888888-0000-0000-0000-000000000002', 'vehiculo_id', :veh, 'conductor_id', :cond,
  'lectura', 361500, 'combustible', '1/4', 'motivo', 'salida_libre',
  'checklist', (select jsonb_agg(jsonb_build_object('item_checklist_id', id, 'resultado', case when nombre = 'Extintor vigente' then 'falta' else 'ok' end)) from items_checklist where activo),
  'llantas', '[{"posicion":"E1-I","estado":"ok","serie":"BB222"},{"posicion":"E1-D","estado":"ok"},{"posicion":"E2-IE","estado":"corte","observacion":"chichón lateral"},{"posicion":"E2-II","estado":"ok"},{"posicion":"E2-DI","estado":"ok"},{"posicion":"E2-DE","estado":"ok"},{"posicion":"R1","estado":"ok"}]'::jsonb,
  'danos', '[{"numero_marca":1,"vista":"izquierda","posicion_x":0.4,"posicion_y":0.5,"tipo_dano":"golpe","descripcion":"Compuerta abollada"}]'::jsonb,
  'firma_conductor', :firma, 'firma_responsable', :firma)) as r \gset
\echo :r
do $$ declare r jsonb := (select jsonb_build_object('n', count(*)) from actas_novedades); begin
  assert (select count(*) from actas_novedades where tipo = 'accesorio') = 1, 'un accesorio perdido';
  assert (select valor || '|' || descuento from actas_novedades where tipo = 'accesorio') = '35.00|pendiente', 'con su valor de reposición, pendiente de descuento';
  assert (select count(*) from actas_novedades where tipo = 'llanta') = 2, 'dos novedades de llantas (corte y serie cambiada)';
  assert (select count(*) from actas_novedades where tipo = 'dano') = 1, 'un daño nuevo';
  assert (select count(*) from ot_hallazgos h join ordenes_trabajo o on o.id = h.orden_trabajo_id join vehiculos v on v.id = o.vehiculo_id where v.codigo = 'DP151' and not o.anulado and o.estado <> 'entregado') = 3,
         'la OT de la unidad recibe 3 hallazgos (2 llantas a mecánica, 1 daño a soldadura)';
  assert (select count(*) from ot_hallazgos where taller = 'soldadura' and descripcion like 'Acta AR-%Compuerta%') = 1, 'el daño va a soldadura';
  assert (select conductor_asignado_id from vehiculos where codigo = 'DP151') is null, 'la unidad queda sin chofer';
end $$;
-- Reintento desde la cola: no duplica
do $$ begin
  assert (registrar_acta_completa('recepcion', jsonb_build_object('id_local', '88888888-0000-0000-0000-000000000002'))->>'repetida')::boolean, 'reintento no duplica';
end $$;
-- El controlista no resuelve descuentos ni registra llantas de la OT
do $$ declare ok boolean := false; begin
  begin perform resolver_descuentos(array(select id from actas_novedades where tipo = 'accesorio'), 'aplicado'); exception when others then ok := true; end;
  assert ok, 'el controlista no aplica descuentos';
  ok := false;
  begin perform guardar_llantas_ot((select orden_trabajo_id from actas_recepcion limit 1), 'ot_ingreso', '[]'); exception when others then ok := true; end;
  assert ok, 'ni registra llantas en la OT';
end $$;

-- 3) El supervisor aplica el descuento y registra las llantas en la OT
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select resolver_descuentos(array(select id from actas_novedades where tipo = 'accesorio'), 'aplicado', 'Rol de diciembre');
select guardar_llantas_ot((select orden_trabajo_id from actas_recepcion limit 1), 'ot_ingreso',
  (select jsonb_agg(jsonb_build_object('posicion', posicion, 'estado', estado, 'serie', serie)) from v_llantas_actual where vehiculo_id = (select id from vehiculos where codigo = 'DP151')));
select guardar_llantas_ot((select orden_trabajo_id from actas_recepcion limit 1), 'ot_novedad', '[{"posicion":"E2-IE","estado":"corte","accion":"cambio","serie":"CC333","observacion":"Se cambió por llanta nueva"}]');
do $$ begin
  assert (select descuento from actas_novedades where tipo = 'accesorio') = 'aplicado', 'descuento aplicado';
  assert (select count(*) from llantas_registro where momento = 'ot_ingreso' and not anulado) = 7, 'estado al ingreso a la OT';
  assert (select serie || '|' || estado from v_llantas_actual where posicion = 'E2-IE') = 'CC333|ok', 'después del cambio en la OT la llanta queda OK con la serie nueva';
end $$;
-- El técnico no hace actas
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
do $$ declare ok boolean := false; begin
  begin perform registrar_acta_completa('entrega', '{"id_local":"88888888-0000-0000-0000-000000000009"}'); exception when others then ok := true; end;
  assert ok, 'el técnico no registra actas';
  assert (select count(*) from actas_novedades) = 0, 'ni ve los descuentos';
end $$;
-- 4) Anular la recepción anula sus novedades
set request.jwt.claim.sub = '55555555-5555-5555-5555-555555555555';
update actas_recepcion set anulado = true, anulado_motivo = 'Prueba de anulación' where id_local = '88888888-0000-0000-0000-000000000002';
do $$ begin
  assert (select count(*) from actas_novedades where not anulado) = 0, 'novedades anuladas con el acta';
  assert (select count(*) from v_actas where tipo = 'recepcion' and not anulado) = 0, 'el acta quedó anulada';
  raise notice 'Actas y llantas: TODO OK';
end $$;
