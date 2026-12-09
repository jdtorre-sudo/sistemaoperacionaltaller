-- 057: sincronizar la flota cada 10 minutos sin llenar la bitácora.
-- Antes, cada envío guardaba en la bitácora de auditoría 2 copias completas de CADA unidad (aunque nada cambiara),
-- porque siempre se renueva la hora "sincronizado_en". Ahora la bitácora ignora las modificaciones donde
-- solo cambian columnas de control (hora de sincronización, fecha/usuario de última modificación).
-- Nada se borra: solo se deja de guardar "cambios" que no cambian nada.

create or replace function tg_auditoria() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_accion text;
begin
  if importando() then return null; end if;
  -- Sin cambios reales: no se registra (solo cambió la hora de sincronización o de última modificación)
  if tg_op = 'UPDATE' and (to_jsonb(new) - array['sincronizado_en', 'actualizado_en', 'actualizado_por'])
                          = (to_jsonb(old) - array['sincronizado_en', 'actualizado_en', 'actualizado_por']) then
    return null;
  end if;
  if tg_op = 'INSERT' then
    v_accion := 'crear';
  elsif to_jsonb(new) ? 'anulado' and (to_jsonb(new)->>'anulado')::boolean
        and not (to_jsonb(old)->>'anulado')::boolean then
    v_accion := 'anular';
  else
    v_accion := 'modificar';
  end if;
  insert into bitacora_auditoria (tabla, registro_id, accion, datos_antes, datos_despues, usuario_id)
  values (tg_table_name, (to_jsonb(new)->>'id')::uuid, v_accion,
          case when tg_op = 'UPDATE' then to_jsonb(old) - 'contenido' end, to_jsonb(new) - 'contenido', usuario_actual());
  return null;
end $$;

select 'Listo 057: la bitácora ya no guarda envíos de la flota sin cambios' as resultado;
