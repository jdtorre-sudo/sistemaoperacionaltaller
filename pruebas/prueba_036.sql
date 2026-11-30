-- Prueba del 036: el proveedor ve y factura lo adjudicado aunque compras haya cargado la cotización (sin invitarlo por el portal).
-- Antes: reiniciar_bd.sh y preparar_fase9.sql.
\set ON_ERROR_STOP 1
set role authenticated;
set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';
select guardar_solicitud_compra('{"tipo":"servicio","justificacion":"Alineación","lineas":[{"descripcion":"Alineación y balanceo","cantidad":1}]}')->>'numero';
select guardar_cotizacion_compra(jsonb_build_object('solicitud_id', (select id from compras_solicitudes where tipo='servicio'), 'proveedor_id', (select id from proveedores where nombre like 'Importadora%'),
  'precios', (select jsonb_agg(jsonb_build_object('linea_id', id, 'precio_unitario', 50)) from compras_lineas where solicitud_id = (select id from compras_solicitudes where tipo='servicio'))))->>'id';
select elegir_cotizacion_compra((select id from compras_cotizaciones))->>'estado';
set request.jwt.claim.sub = '66666666-6666-6666-6666-666666666666';
do $$ begin assert jsonb_array_length(portal_inicio()->'invitaciones') = 0, 'antes: el proveedor no veía nada'; end $$;
select portal_actualizar() as nuevas;
do $$ declare i jsonb := portal_inicio()->'invitaciones'->0; begin
  assert (i->>'adjudicada')::boolean and i->>'factura_estado' = 'sin_factura', 'ahora lo ve adjudicado y por facturar';
  assert (i->'mi_cotizacion'->>'total')::numeric = 57.5, 'con el precio que cargó compras (50 + IVA)';
  perform portal_factura((i->>'id')::uuid, '{"numero":"001-002-000010","valor":57.5,"pdf":{"nombre":"f.pdf","datos":"JVBERi0xLjQK"}}');
  assert portal_inicio()->'invitaciones'->0->>'factura_estado' = 'por_revisar', 'subió su factura';
  assert portal_actualizar() = 0, 'no se duplica';
end $$;
reset role;
select 'PRUEBA 036 OK';
