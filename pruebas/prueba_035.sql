-- Prueba del 035: cartera con "Pendiente de gestión" (sin OC o en revisión de compras) y "Por pagar" (con OC).
-- Antes: reiniciar_bd.sh y preparar_034.sql (una reparación adjudicada a Importadora en el portal).
\set ON_ERROR_STOP 1
set role authenticated;
-- El proveedor sube su factura: entra a la cartera en gestión (compras la revisa)
set request.jwt.claim.sub = '66666666-6666-6666-6666-666666666666';
select portal_factura((portal_inicio()->'invitaciones'->0->>'id')::uuid, '{"numero":"001-001-000900","fecha":"2026-11-20","valor":138,"pdf":{"nombre":"f.pdf","datos":"JVBERi0xLjQK"}}');
set request.jwt.claim.sub = '88888888-8888-8888-8888-888888888888';
select sincronizar_cartera() as traidas;
do $$ declare ok boolean := false; begin
  assert (select estado || '|' || falta from v_cartera where numero_factura = '001-001-000900') = 'por_gestionar|revision', 'la factura del portal entra en gestión: falta que compras la revise';
  assert (tablero_cartera()->>'por_pagar')::numeric = 0 and (tablero_cartera()->>'documentos_gestion')::int = 1, 'no suma a por pagar; sí a pendiente de gestión';
  begin perform programar_pagos(array(select id from cartera_documentos), current_date + 2); exception when others then ok := true; end;
  assert ok, 'lo que está en gestión no se programa';
  ok := false; begin perform registrar_pago_cartera(array(select id from cartera_documentos), current_date, 'TRF'); exception when others then ok := true; end;
  assert ok, 'ni se paga';
  assert jsonb_array_length(adjuntos_factura(array(select invitacion_id from cartera_documentos))) = 1, 'el gerente ve el PDF desde la cartera';
end $$;
-- Compras la acepta sin OC: sigue en gestión, ahora por la OC
set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';
select resolver_factura_proveedor((select id from proveedor_invitaciones where factura_estado = 'por_revisar'), true, null, null) is not null;
set request.jwt.claim.sub = '88888888-8888-8888-8888-888888888888';
select sincronizar_cartera();
do $$ begin assert (select estado || '|' || falta from v_cartera where numero_factura = '001-001-000900') = 'por_gestionar|oc', 'aceptada sin OC: falta la OC'; end $$;
-- Se pone la OC desde la cartera: pasa a por pagar y la OC queda también en la compra
select poner_oc_cartera((select id from cartera_documentos where numero_factura = '001-001-000900'), 'OC-ALP-77') as estado;
do $$ begin
  assert (select estado from cartera_documentos where numero_factura = '001-001-000900') = 'pendiente', 'con OC pasa a por pagar';
  assert (select oc_numero from compras_solicitudes where tipo = 'reparacion') = 'OC-ALP-77', 'la OC queda en la compra';
  assert (tablero_cartera()->>'por_pagar')::numeric > 0 and (tablero_cartera()->>'documentos_gestion')::int = 0, 'ya suma a por pagar';
end $$;
select programar_pagos(array(select id from cartera_documentos), current_date + 2)->>'documentos' as programadas;
-- Factura manual sin OC: en gestión; con OC: por pagar
select registrar_documento_cartera(jsonb_build_object('proveedor_id', (select id from proveedores where nombre like 'Rectificadora%'), 'numero', '002-001-000046', 'total', 115)) is not null;
select registrar_documento_cartera(jsonb_build_object('proveedor_id', (select id from proveedores where nombre like 'Rectificadora%'), 'numero', '002-001-000047', 'total', 115, 'oc_numero', 'OC-9')) is not null;
do $$ begin
  assert (select estado from cartera_documentos where numero_factura = '002-001-000046') = 'por_gestionar', 'manual sin OC: en gestión';
  assert (select estado from cartera_documentos where numero_factura = '002-001-000047') = 'pendiente', 'manual con OC: por pagar';
end $$;
reset role;
select 'PRUEBA 035 OK';
