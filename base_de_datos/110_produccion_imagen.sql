-- =====================================================================
-- 110 · Imagen de producción por taller (mecánica y soldadura)
-- Datos para las 2 imágenes de WhatsApp de Tableros → Producción por técnico:
--  · por taller: carros atendidos, trabajos terminados y, por técnico,
--    sus trabajos y carros en ese taller (mismo criterio que las horas:
--    trabajos terminados en el período, sin anular);
--  · por técnico: días de vacaciones, día libre, licencia médica (enfermo),
--    permiso, falta y "no programado" en el período, según la asistencia y,
--    para los días sin asistencia registrada, las ausencias aprobadas.
-- Solo lee: no cambia ningún dato. Se puede correr más de una vez.
-- =====================================================================

create or replace function produccion_imagen(p_desde date, p_hasta date) returns jsonb
language sql stable security definer set search_path = public as $$
  with base as (
    select tr.taller, tt.tecnico_id, tr.id trabajo_id, o.vehiculo_id
      from ot_trabajo_tecnicos tt
      join ot_trabajos tr on tr.id = tt.trabajo_id
      join ordenes_trabajo o on o.id = tr.orden_trabajo_id
     where not tt.anulado and not tr.anulado and tr.estado = 'terminado'
       and (tr.terminado_en at time zone 'America/Guayaquil')::date between p_desde and p_hasta
  ),
  talleres as (
    select x.taller, jsonb_build_object(
             'carros_total', (select count(distinct vehiculo_id) from base b where b.taller = x.taller),
             'trabajos_total', (select count(distinct trabajo_id) from base b where b.taller = x.taller),
             'por_tecnico', coalesce((select jsonb_object_agg(tecnico_id, jsonb_build_object('trabajos', nt, 'carros', nc))
                                        from (select tecnico_id, count(distinct trabajo_id) nt, count(distinct vehiculo_id) nc
                                                from base b where b.taller = x.taller group by tecnico_id) y), '{}'::jsonb)) d
      from (values ('mecanica'), ('soldadura')) x(taller)
  ),
  -- días con asistencia registrada que no fueron de trabajo
  dias_asis as (
    select tecnico_id, fecha, estado from asistencia
     where fecha between p_desde and p_hasta and estado not in ('presente', 'atraso')
  ),
  -- ausencias aprobadas en días sin asistencia registrada
  dias_aus as (
    select a.tecnico_id, g::date fecha, a.tipo estado
      from ausencias a
      cross join lateral generate_series(greatest(a.desde, p_desde), least(a.hasta, p_hasta), interval '1 day') g
     where not a.anulado and a.estado = 'aprobado' and a.desde <= p_hasta and a.hasta >= p_desde
       and not exists (select 1 from asistencia s where s.tecnico_id = a.tecnico_id and s.fecha = g::date)
  ),
  nov as (
    select tecnico_id, jsonb_object_agg(estado, n) d
      from (select tecnico_id, estado, count(distinct fecha) n
              from (select * from dias_asis union all select * from dias_aus) u group by tecnico_id, estado) z
     group by tecnico_id
  )
  select case when not tiene_permiso('gestion_personal') then null else jsonb_build_object(
    'talleres', (select jsonb_object_agg(taller, d) from talleres),
    'novedades', coalesce((select jsonb_object_agg(tecnico_id, d) from nov), '{}'::jsonb)
  ) end
$$;
revoke execute on function produccion_imagen(date, date) from public, anon;
grant execute on function produccion_imagen(date, date) to authenticated;

notify pgrst, 'reload schema';
select 'Listo 110: imagen de producción por taller' as resultado;
