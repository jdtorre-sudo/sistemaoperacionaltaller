set client_min_messages = warning;
-- =====================================================================
-- 052 · Enviar el acta al chofer con un enlace al PDF
-- Al tocar "Enviar al chofer", el sistema guarda el PDF del acta en el
-- almacenamiento privado (carpeta actas_pdf/) y abre WhatsApp en el chat
-- del chofer con un enlace privado que vence a los 30 días.
-- Quien registra actas (permiso operar_ot o actas) puede guardar esos PDF.
-- Nada se borra: cada envío deja su propio archivo.
-- =====================================================================

-- PDF con firmas pesa más que una foto: el límite sube a 2 MB por archivo.
update storage.buckets set file_size_limit = greatest(coalesce(file_size_limit, 0), 2097152)
 where id = 'archivos';

drop policy if exists "archivos_subir_actas_pdf" on storage.objects;
create policy "archivos_subir_actas_pdf" on storage.objects for insert to authenticated
  with check (bucket_id = 'archivos' and name like 'actas_pdf/%'
              and (public.tiene_permiso('operar_ot') or public.tiene_permiso('actas')));

notify pgrst, 'reload schema';
