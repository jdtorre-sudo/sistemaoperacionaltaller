-- Prueba del 043: chat con proveedores. Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP 1
set role authenticated;
-- El proveedor ve a compras, gerente y maestro; no General ni al resto
set request.jwt.claim.sub = '66666666-6666-6666-6666-666666666666';
do $$ declare c jsonb := chat_conversaciones(); begin
  assert not exists (select 1 from jsonb_array_elements(c) x where x->>'canal' = 'general'), 'el proveedor no tiene General';
  assert (select string_agg(x->>'rol', ',' order by x->>'rol') from jsonb_array_elements(c) x) = 'compras,gerente,maestro', 'conversa con compras, gerente y maestro';
end $$;
select chat_enviar(_canal_dm('66666666-6666-6666-6666-666666666666', '44444444-4444-4444-4444-444444444444'), 'Buenas, la factura ya está subida') is not null;
do $$ declare ok boolean := false; begin
  begin perform chat_enviar('general', 'hola'); exception when others then ok := true; end;
  assert ok, 'no escribe en General';
  ok := false;
  begin perform chat_enviar(_canal_dm('66666666-6666-6666-6666-666666666666', '33333333-3333-3333-3333-333333333333'), 'hola bodega'); exception when others then ok := true; end;
  assert ok, 'no escribe a bodega';
  assert (select count(*) from v_chat_mensajes) = 1, 'solo ve su conversación';
end $$;
-- Compras lo ve con el nombre de la empresa y responde
set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';
do $$ declare c jsonb := chat_conversaciones(); begin
  assert (select (x->>'sin_leer')::int from jsonb_array_elements(c) x where x->>'rol' = 'proveedor') = 1, 'compras tiene 1 sin leer del proveedor';
  assert (select x->>'empresa' from jsonb_array_elements(c) x where x->>'rol' = 'proveedor') is not null, 'con el nombre de la empresa';
end $$;
select chat_enviar(_canal_dm('66666666-6666-6666-6666-666666666666', '44444444-4444-4444-4444-444444444444'), 'Recibida, gracias') is not null;
-- Bodega no ve a los proveedores ni su conversación
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
do $$ begin
  assert not exists (select 1 from jsonb_array_elements(chat_conversaciones()) x where x->>'rol' = 'proveedor'), 'bodega no ve proveedores en su lista';
  assert (select count(*) from v_chat_mensajes where canal like '%66666666%') = 0, 'ni sus mensajes';
end $$;
-- Bodega con permiso extra de compras sí lo atiende
reset role;
update usuarios set permisos_extra = array_append(permisos_extra, 'compras') where id = '33333333-3333-3333-3333-333333333333';
set role authenticated;
do $$ begin assert exists (select 1 from jsonb_array_elements(chat_conversaciones()) x where x->>'rol' = 'proveedor'), 'con permiso de compras, bodega atiende proveedores'; end $$;
-- El chat interno sigue igual
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
do $$ begin
  assert exists (select 1 from jsonb_array_elements(chat_conversaciones()) x where x->>'canal' = 'general'), 'el técnico sigue con General';
  assert not exists (select 1 from jsonb_array_elements(chat_conversaciones()) x where x->>'rol' = 'proveedor'), 'y sin proveedores';
end $$;
reset role;
select 'PRUEBA 043 OK';
