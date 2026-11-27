set client_min_messages = warning;
-- =====================================================================
-- 025 · Fotos en todos los módulos (Google Drive o Cloudflare R2)
--   Cualquier usuario interno activo puede registrar fotos (bodega, compras, controlistas, técnicos…);
--   los proveedores no. Las anula quien la subió o un jefe. Se puede ejecutar más de una vez.
-- =====================================================================
drop policy if exists crear on archivos;
create policy crear on archivos for insert to authenticated with check ((select rol_actual()) is not null);
drop policy if exists modificar on archivos;
create policy modificar on archivos for update to authenticated using (creado_por = (select usuario_actual()) or (select es_jefe()));
comment on table archivos is 'Índice de firmas y fotos. La imagen vive en Google Drive (carpeta "Fotos Taller Distrilogico") o en Cloudflare R2; aquí queda la ruta, el registro al que pertenece y quién la subió.';
comment on column archivos.ruta is 'módulo/año/mes/documento/categoría/archivo.jpg (ej. ot/2026/11/OT-2026-00001/recepcion/….jpg).';
