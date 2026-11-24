set client_min_messages = warning;
-- =====================================================================
-- 012 · Permisos de acceso a las tablas para usuarios con sesión
-- Los proyectos nuevos de Supabase ya no dan acceso automático a las
-- tablas creadas por SQL. Sin esto, la aplicación no puede leer nada
-- (por ejemplo: "Su usuario existe pero no tiene ficha activa").
-- Lo que cada usuario ve o cambia lo siguen decidiendo las reglas por
-- rol (RLS). Nadie recibe permiso de borrar: los registros se anulan.
-- Solo se dan permisos sobre tablas; las vistas tienen sus propios
-- permisos en los archivos anteriores.
-- =====================================================================

grant usage on schema public to authenticated;

do $$
declare t record;
begin
  for t in select table_name from information_schema.tables
           where table_schema = 'public' and table_type = 'BASE TABLE' loop
    execute format('grant select, insert, update on %I to authenticated', t.table_name);
    execute format('revoke delete, truncate on %I from authenticated, anon', t.table_name);
  end loop;
end $$;

grant usage, select on all sequences in schema public to authenticated;

-- (Las tablas nuevas de fases futuras traerán sus propios permisos.)
alter default privileges in schema public grant usage, select on sequences to authenticated;

notify pgrst, 'reload schema';
