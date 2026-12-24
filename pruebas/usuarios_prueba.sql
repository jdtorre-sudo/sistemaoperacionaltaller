insert into auth.users (id,email,raw_user_meta_data) values
 ('00000000-0000-0000-0000-0000000000a1','admin@taller.local','{"nombre_completo":"Juan Diego Torres"}'),
 ('11111111-1111-1111-1111-111111111111','jefe@taller.local','{"nombre_completo":"Jorge Salazar"}'),
 ('22222222-2222-2222-2222-222222222222','tecnico@taller.local','{"nombre_completo":"Carlos Mora"}'),
 ('33333333-3333-3333-3333-333333333333','bodega@taller.local','{"nombre_completo":"Luis Bodega"}'),
 ('44444444-4444-4444-4444-444444444444','compras@taller.local','{"nombre_completo":"Ana Compras"}'),
 ('55555555-5555-5555-5555-555555555555','control@taller.local','{"nombre_completo":"Pablo Control"}'),
 ('66666666-6666-6666-6666-666666666666','proveedor@taller.local','{"nombre_completo":"Taller Externo Pruebas"}'),
 ('77777777-7777-7777-7777-777777777777','lider@taller.local','{"nombre_completo":"Raúl Líder Soldadura"}'),
 ('88888888-8888-8888-8888-888888888888','gerente@taller.local','{"nombre_completo":"Gabriela Gerente"}'),
 ('99999999-9999-9999-9999-999999999999','ventas@taller.local','{"nombre_completo":"Víctor Ventas"}'),
 ('59595959-5959-5959-5959-595959595959','coordinador@taller.local','{"nombre_completo":"Coordinadora Flota"}'),
 ('61616161-6161-6161-6161-616161616161','operador@taller.local','{"nombre_completo":"Omar Operador"}'),
 ('62626262-6262-6262-6262-626262626262','supmc@taller.local','{"nombre_completo":"Sara Supervisora MC"}'),
 ('63636363-6363-6363-6363-636363636363','jefemc@taller.local','{"nombre_completo":"Damián Jefe Montacargas"}'),
 ('86868686-8686-8686-8686-868686868686','analista@taller.local','{"nombre_completo":"Andrea Analista"}'),
 ('89898989-8989-8989-8989-898989898989','solumar@taller.local','{"nombre_completo":"Sonia Solumar"}'),
 ('10101010-1010-1010-1010-101010101010','bodsold@taller.local','{"nombre_completo":"Bruno Bodega Soldadura"}'),
 ('10301030-1030-1030-1030-103010301030','rrhh@taller.local','{"nombre_completo":"Rita Recursos Humanos"}');
update usuarios set taller = 'soldadura' where correo = 'lider@taller.local';
update usuarios set proveedor_id = (select id from proveedores order by nombre limit 1) where correo = 'proveedor@taller.local';
update usuarios set activo = true, rol = case correo when 'admin@taller.local' then 'maestro' when 'jefe@taller.local' then 'supervisor'
  when 'tecnico@taller.local' then 'tecnico' when 'compras@taller.local' then 'compras' when 'control@taller.local' then 'controlista' when 'proveedor@taller.local' then 'proveedor' when 'lider@taller.local' then 'lider_taller' when 'gerente@taller.local' then 'gerente' when 'ventas@taller.local' then 'ventas' when 'coordinador@taller.local' then 'coordinador_flota' when 'operador@taller.local' then 'operador_montacargas' when 'supmc@taller.local' then 'supervisor_montacargas' when 'jefemc@taller.local' then 'jefe_montacargas' when 'analista@taller.local' then 'analista' when 'solumar@taller.local' then 'solumar' when 'bodsold@taller.local' then 'bodega_soldadura' when 'rrhh@taller.local' then 'rrhh' else 'bodega' end;
-- Desde el 067 montacargas es un permiso por usuario: el supervisor de pruebas lo tiene dado (las pruebas 061/064 lo usan; la 067 se lo quita)
update usuarios set permisos_extra = array_append(permisos_extra, 'montacargas') where correo = 'jefe@taller.local' and not ('montacargas' = any(permisos_extra));
update tecnicos set usuario_id = '22222222-2222-2222-2222-222222222222' where nombres = 'Carlos Mora';
