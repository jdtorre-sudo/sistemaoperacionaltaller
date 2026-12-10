set client_min_messages = warning;
-- =====================================================================
-- 060b · Permiso de lectura que faltaba en las tablas nuevas de 059 y 060
-- Supabase no da acceso automático a las tablas creadas por SQL (ver 012).
-- Sin esto salía "permission denied for table planes_mantenimiento" al
-- cargar la receta preventiva, y las alertas de actas o las líneas de
-- ventas no se podían leer. Lo que cada usuario ve lo siguen decidiendo
-- las reglas por rol (RLS). Solo se da permiso de LEER: escribir sigue
-- siendo únicamente por las funciones del sistema. Se puede correr varias veces.
-- =====================================================================

grant select on parametros_actas, actas_alertas, planes_mantenimiento, planes_mantenimiento_tareas,
                ot_recetas_cargadas, ot_lineas_ventas, v_actas_por_unidad to authenticated;

notify pgrst, 'reload schema';
select 'Listo 060b: permisos de lectura de recetas, alertas de actas y líneas de ventas' as resultado;
