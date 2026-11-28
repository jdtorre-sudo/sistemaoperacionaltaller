-- =====================================================================
-- 029 · El proveedor también puede cambiar su contraseña desde su portal.
-- (Después de 028_claves.sql.) Se puede correr más de una vez.
-- =====================================================================
-- El proveedor solo puede usar su portal: se le permiten también las dos funciones de su contraseña.
create or replace function antes_de_cada_consulta() returns void
language plpgsql stable security definer set search_path = public as $$
declare v_ruta text := coalesce(current_setting('request.path', true), '');
begin
  if exists (select 1 from usuarios where id = usuario_actual() and rol = 'proveedor')
     and not (v_ruta like '/rpc/portal\_%' or v_ruta = '/usuarios' or v_ruta in ('/rpc/puede_cambiar_mi_clave', '/rpc/registrar_cambio_clave')) then
    raise exception 'Acceso no permitido para proveedores.' using errcode = '42501';
  end if;
end $$;
notify pgrst, 'reload config';
