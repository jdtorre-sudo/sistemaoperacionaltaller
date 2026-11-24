-- Prepara la prueba de la 3c: clave de aprobación (4321) y permiso aprobar_ajustes para bodega.
-- Requiere el kardex importado (prueba_importar_kardex.mjs) sobre una base con datos de ejemplo.
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select fijar_clave_aprobacion('4321');
reset role;
update usuarios set permisos_extra = array['aprobar_ajustes'] where correo = 'bodega@taller.local';
