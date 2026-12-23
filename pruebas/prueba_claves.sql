-- Prueba de contraseñas: registro de quién la cambió y parámetro para permitir el cambio propio. Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP 1
set role authenticated;
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
do $$ declare ok boolean := false; begin
  assert puede_cambiar_mi_clave(), 'por defecto sí';
  perform registrar_cambio_clave();
  assert (select clave_cambiada_por from usuarios where id = usuario_actual()) = 'usuario', 'cambiada por el usuario';
  begin perform registrar_cambio_clave('33333333-3333-3333-3333-333333333333'); exception when others then ok := true; end;
  assert ok, 'no registra la de otro';
end $$;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
do $$ begin
  perform registrar_cambio_clave('22222222-2222-2222-2222-222222222222');
  assert (select clave_cambiada_por from usuarios where id = '22222222-2222-2222-2222-222222222222') = 'maestro', 'la puso el maestro';
end $$;
reset role; update configuracion set valor = 'no' where clave = 'permitir_cambio_clave'; set role authenticated;
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
do $$ begin assert not puede_cambiar_mi_clave(), 'apagado'; end $$;
reset role; select 'OK claves';
