-- Prueba del 047: avisos (campanita). Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP 1
update usuarios set proveedor_id = (select id from proveedores where nombre like 'Rectificadora%') where id = '66666666-6666-6666-6666-666666666666';
update configuracion set valor = '100' where clave = 'limite_aprobacion_compras';
set role authenticated;
-- 1. Compras crea una SC e invita a Rectificadora → aviso al proveedor
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';   -- bodega pide
select guardar_solicitud_compra(jsonb_build_object('justificacion', 'Avisos', 'lineas', jsonb_build_array(
  jsonb_build_object('descripcion', 'BOMBA', 'cantidad', 2))))->>'numero';
reset role;
select s.id as sc, l.id as lin from compras_solicitudes s join compras_lineas l on l.solicitud_id = s.id where s.justificacion = 'Avisos' \gset
set role authenticated;
set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';   -- compras
select invitar_proveedores(:'sc', null, array[(select id from proveedores where nombre like 'Rectificadora%')], 'Urgente', null) is not null;
reset role;
select id as inv from proveedor_invitaciones where solicitud_id = :'sc' \gset
do $$ begin
  assert (select count(*) from notificaciones where usuario_id = '66666666-6666-6666-6666-666666666666' and tipo = 'invitacion') = 1, 'el proveedor recibe la invitación';
  assert not exists (select 1 from notificaciones where usuario_id = '44444444-4444-4444-4444-444444444444'), 'compras no se avisa a sí misma';
end $$;
-- 2. El proveedor cotiza dos veces → un solo aviso a compras (se refresca), no al maestro ni al gerente
set role authenticated;
set request.jwt.claim.sub = '66666666-6666-6666-6666-666666666666';
select portal_cotizar(:'inv', jsonb_build_object('iva_pct', 15, 'precios', jsonb_build_array(jsonb_build_object('linea_id', :'lin', 'precio_unitario', 90))))->>'id' is not null;
select portal_cotizar(:'inv', jsonb_build_object('iva_pct', 15, 'precios', jsonb_build_array(jsonb_build_object('linea_id', :'lin', 'precio_unitario', 80))))->>'id' is not null;
-- el proveedor también ve su campanita (pasa por el filtro del portal)
select (mis_avisos()->>'sin_leer')::int >= 1 as proveedor_ve_avisos;
reset role;
do $$ begin
  assert (select count(*) from notificaciones where usuario_id = '44444444-4444-4444-4444-444444444444' and tipo = 'proveedor' and leida_en is null) = 1, 'compras: un solo aviso de cotización';
  assert (select veces from notificaciones where usuario_id = '44444444-4444-4444-4444-444444444444' and tipo = 'proveedor') >= 2, 'el aviso se refrescó';
  assert not exists (select 1 from notificaciones where usuario_id in ('00000000-0000-0000-0000-0000000000a1', '88888888-8888-8888-8888-888888888888') and tipo = 'proveedor'), 'maestro y gerente no reciben las cotizaciones (hay alguien de compras)';
end $$;
-- 3. Compras elige (pasa el límite) → aviso al maestro; el maestro aprueba → aviso a compras y al proveedor
set role authenticated;
set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';
select elegir_cotizacion_compra((select id from compras_cotizaciones where solicitud_id = :'sc'))->>'estado';
reset role;
do $$ begin
  assert (select count(*) from notificaciones where usuario_id = '00000000-0000-0000-0000-0000000000a1' and tipo = 'compra_por_aprobar' and titulo like '%espera su aprobación') = 1, 'el maestro recibe el por aprobar';
end $$;
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select resolver_aprobacion_compra(:'sc', true, 'ok');
-- al abrir la SC, el maestro marca leído su aviso
select marcar_avisos_leidos(null, '/compras/sc/' || :'sc') as leidos_maestro;
reset role;
do $$ begin
  assert (select count(*) from notificaciones where usuario_id = '44444444-4444-4444-4444-444444444444' and tipo = 'compra_aprobada') = 1, 'compras sabe que se aprobó';
  assert (select count(*) from notificaciones where usuario_id = '66666666-6666-6666-6666-666666666666' and tipo = 'adjudicado') = 1, 'el proveedor sabe que ganó';
  assert not exists (select 1 from notificaciones where usuario_id = '00000000-0000-0000-0000-0000000000a1' and leida_en is null), 'el aviso del maestro quedó leído';
end $$;
-- 4. Chat privado: un aviso por conversación; al leerla, queda leído
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select chat_enviar(_canal_dm('11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222'), 'Hola Carlos') is not null;
select chat_enviar(_canal_dm('11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222'), '¿Ya terminó?') is not null;
select chat_enviar('general', 'Aviso general') is not null;
reset role;
do $$ begin
  assert (select count(*) from notificaciones where usuario_id = '22222222-2222-2222-2222-222222222222' and tipo = 'chat') = 1, 'un solo aviso por conversación';
  assert (select texto from notificaciones where usuario_id = '22222222-2222-2222-2222-222222222222' and tipo = 'chat') = '¿Ya terminó?', 'muestra el último mensaje';
  assert (select count(*) from notificaciones where tipo = 'chat') = 1, 'el canal General no genera avisos';
end $$;
set role authenticated;
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
select chat_marcar_leido(_canal_dm('11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222'));
reset role;
do $$ begin
  assert not exists (select 1 from notificaciones where usuario_id = '22222222-2222-2222-2222-222222222222' and tipo = 'chat' and leida_en is null), 'al leer el chat el aviso queda leído';
end $$;
-- 5. OT a control de calidad → supervisor y líder
insert into ordenes_trabajo (numero, vehiculo_id, motivo_ingreso, estado) values ('OT-AVISO', (select id from vehiculos limit 1), 'correctivo', 'en_reparacion');
update ordenes_trabajo set estado = 'control_calidad' where numero = 'OT-AVISO';
do $$ begin
  assert exists (select 1 from notificaciones where usuario_id = '11111111-1111-1111-1111-111111111111' and tipo = 'ot_calidad'), 'el supervisor recibe la OT para calidad';
  assert exists (select 1 from notificaciones where usuario_id = '77777777-7777-7777-7777-777777777777' and tipo = 'ot_calidad'), 'el líder también';
end $$;
-- 6. Equipos para avisos al celular
set role authenticated;
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
select guardar_equipo_avisos('https://fcm.googleapis.com/fcm/send/abc', 'BPk', 'aut', 'Android');
select guardar_equipo_avisos('https://fcm.googleapis.com/fcm/send/abc', 'BPk2', 'aut2', 'Android');
select count(*) = 1 as un_equipo from notif_suscripciones;
select quitar_equipo_avisos('https://fcm.googleapis.com/fcm/send/abc');
\set ON_ERROR_STOP 0
select guardar_equipo_avisos('http://malo', 'x', 'y');
insert into notificaciones (usuario_id, tipo, titulo) values ('22222222-2222-2222-2222-222222222222', 'x', 'falso');
\set ON_ERROR_STOP 1
-- todos marcan leído lo suyo
select (mis_avisos()->>'sin_leer')::int as sin_leer_tecnico;
select marcar_avisos_leidos() >= 0;
reset role;
do $$ begin
  assert (select not activo from notif_suscripciones), 'el equipo quedó desactivado';
  assert not exists (select 1 from notificaciones where titulo = 'falso'), 'nadie crea avisos a mano';
end $$;
select 'PRUEBA 047 OK';
