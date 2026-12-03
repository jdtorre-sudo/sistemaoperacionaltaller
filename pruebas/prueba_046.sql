-- Prueba del 046: adjudicar aunque falten precios (líneas pendientes por cotizar o rechazadas). Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP 1
update usuarios set proveedor_id = (select id from proveedores where nombre like 'Rectificadora%') where id = '66666666-6666-6666-6666-666666666666';
set role authenticated;
set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';   -- compras
select guardar_solicitud_compra(jsonb_build_object('justificacion', 'Parcial', 'lineas', jsonb_build_array(
  jsonb_build_object('descripcion', 'FARO RH', 'cantidad', 12), jsonb_build_object('descripcion', 'FARO LH', 'cantidad', 6),
  jsonb_build_object('descripcion', 'VOLANTE', 'cantidad', 5), jsonb_build_object('descripcion', 'SILICON', 'cantidad', 8),
  jsonb_build_object('descripcion', 'RETENEDOR', 'cantidad', 1))))->>'numero';
reset role;
select s.id as sc, max(l.id::text) filter (where l.descripcion = 'FARO RH') as rh, max(l.id::text) filter (where l.descripcion = 'FARO LH') as lh,
       max(l.id::text) filter (where l.descripcion = 'VOLANTE') as vol, max(l.id::text) filter (where l.descripcion = 'SILICON') as sil, max(l.id::text) filter (where l.descripcion = 'RETENEDOR') as ret
  from compras_solicitudes s join compras_lineas l on l.solicitud_id = s.id where s.justificacion = 'Parcial' group by s.id \gset
set role authenticated;
-- Importadora cotiza los faros; Rectificadora (por el portal) cotiza faros y silicón
select guardar_cotizacion_compra(jsonb_build_object('solicitud_id', :'sc', 'proveedor_id', (select id from proveedores where nombre like 'Importadora%'), 'iva_pct', 15,
  'precios', jsonb_build_array(jsonb_build_object('linea_id', :'rh', 'precio_unitario', 12.5), jsonb_build_object('linea_id', :'lh', 'precio_unitario', 12.5))))->>'subtotal';
select invitar_proveedores(:'sc', null, array[(select id from proveedores where nombre like 'Rectificadora%')], null, null, null, array[:'rh', :'lh', :'sil']::uuid[]);
reset role;
select id as inv from proveedor_invitaciones where solicitud_id = :'sc' \gset
set role authenticated;
set request.jwt.claim.sub = '66666666-6666-6666-6666-666666666666';
select portal_cotizar(:'inv', jsonb_build_object('iva_pct', 15, 'precios', jsonb_build_array(jsonb_build_object('linea_id', :'rh', 'precio_unitario', 30),
  jsonb_build_object('linea_id', :'lh', 'precio_unitario', 30), jsonb_build_object('linea_id', :'sil', 'precio_unitario', 4.5))))->>'id' is not null;
set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';
-- Sin decir qué pasa con todas las líneas, no deja
\set ON_ERROR_STOP 0
select adjudicar_parcial(:'sc', jsonb_build_array(jsonb_build_object('linea_id', :'rh', 'cotizacion_id', (select id from compras_cotizaciones where solicitud_id = :'sc' and origen <> 'proveedor'))));
select adjudicar_parcial(:'sc', jsonb_build_array(jsonb_build_object('linea_id', :'ret', 'accion', 'rechazar', 'motivo', '')));
\set ON_ERROR_STOP 1
-- Elige la Importadora para los faros; volante y silicón quedan pendientes; el retenedor se rechaza
select adjudicar_parcial(:'sc', jsonb_build_array(
  jsonb_build_object('linea_id', :'rh', 'cotizacion_id', (select id from compras_cotizaciones c where solicitud_id = :'sc' and c.proveedor_id = (select id from proveedores where nombre like 'Importadora%'))),
  jsonb_build_object('linea_id', :'lh', 'cotizacion_id', (select id from compras_cotizaciones c where solicitud_id = :'sc' and c.proveedor_id = (select id from proveedores where nombre like 'Importadora%'))),
  jsonb_build_object('linea_id', :'vol', 'accion', 'pendiente'), jsonb_build_object('linea_id', :'sil', 'accion', 'pendiente'),
  jsonb_build_object('linea_id', :'ret', 'accion', 'rechazar', 'motivo', 'Ya no hace falta'))) as r \gset
reset role;
set taller.sc = :'sc';
do $$ declare o compras_solicitudes; p compras_solicitudes; begin
  select * into o from compras_solicitudes where id = current_setting('taller.sc')::uuid;
  select * into p from compras_solicitudes where solicitud_origen_id = o.id;
  assert o.estado = 'aprobado' and o.monto_aprobado = 258.75, 'la SC original queda aprobada solo con los faros: 225 + IVA = 258,75 (' || o.estado || ' ' || o.monto_aprobado || ')';
  assert (select count(*) from compras_lineas where solicitud_id = o.id and not anulado) = 2, 'en la original quedan los 2 faros';
  assert (select anulado_motivo from compras_lineas where solicitud_id = o.id and descripcion = 'RETENEDOR') = 'Rechazada: Ya no hace falta', 'el retenedor queda rechazado con su motivo';
  assert p.estado = 'cotizando', 'la SC de pendientes sigue en cotización';
  assert (select string_agg(descripcion, ',' order by numero_linea) from compras_lineas where solicitud_id = p.id and not anulado) = 'VOLANTE,SILICON', 'volante y silicón pasan a la SC nueva';
  assert (select count(*) from compras_cotizaciones where solicitud_id = p.id) = 1 and (select subtotal from compras_cotizaciones where solicitud_id = p.id) = 36, 'la cotización con precio del silicón pasa (8 × 4,50)';
  assert (select cardinality(lineas) from proveedor_invitaciones where solicitud_id = p.id) = 1, 'el proveedor invitado sigue viendo el silicón en la SC nueva';
  assert (select cotizacion_compra_id is not null from proveedor_invitaciones where solicitud_id = p.id), 'y su cotización queda enlazada';
end $$;
-- El proveedor ve en su portal la SC nueva solo con el silicón
set role authenticated;
set request.jwt.claim.sub = '66666666-6666-6666-6666-666666666666';
do $$ begin
  assert exists (select 1 from jsonb_array_elements(portal_inicio()->'invitaciones') x, jsonb_array_elements(x->'lineas') y where y->>'descripcion' = 'SILICON'), 'el proveedor ve el silicón pendiente';
end $$;
reset role;
select 'PRUEBA 046 OK';
