-- =====================================================================
-- 109 · Producción de técnicos: trabajos y carros atendidos
-- Para la imagen de WhatsApp (Tableros → Producción por técnico):
-- cuántos trabajos terminó cada técnico en el período, en cuántos carros
-- distintos, y el total de carros atendidos por el taller.
-- Usa el mismo criterio que las horas de producción (utilizacion_personal):
-- trabajos terminados en el período, sin anular.
-- Solo lee: no cambia ningún dato. Se puede correr más de una vez.
-- =====================================================================

create or replace function produccion_trabajos_carros(p_desde date, p_hasta date) returns jsonb
language sql stable security definer set search_path = public as $$
  with base as (
    select tt.tecnico_id, tr.id trabajo_id, o.vehiculo_id
      from ot_trabajo_tecnicos tt
      join ot_trabajos tr on tr.id = tt.trabajo_id
      join ordenes_trabajo o on o.id = tr.orden_trabajo_id
     where not tt.anulado and not tr.anulado and tr.estado = 'terminado'
       and (tr.terminado_en at time zone 'America/Guayaquil')::date between p_desde and p_hasta
  )
  select case when not tiene_permiso('gestion_personal') then null else jsonb_build_object(
    'carros_total', (select count(distinct vehiculo_id) from base),
    'trabajos_total', (select count(distinct trabajo_id) from base),
    'por_tecnico', coalesce((select jsonb_object_agg(tecnico_id, jsonb_build_object('trabajos', n_trab, 'carros', n_car))
                               from (select tecnico_id, count(distinct trabajo_id) n_trab, count(distinct vehiculo_id) n_car
                                       from base group by tecnico_id) x), '{}'::jsonb)
  ) end
$$;
revoke execute on function produccion_trabajos_carros(date, date) from public, anon;
grant execute on function produccion_trabajos_carros(date, date) to authenticated;

notify pgrst, 'reload schema';
select 'Listo 109: trabajos y carros por técnico' as resultado;
