-- 102: personitas (tanda del 24-dic-2026). Ejecutar en Supabase → SQL Editor, después del 101. Se puede correr más de una vez.
--  1. Estado de los técnicos en vivo (v_estado_tecnicos): ocupado (tiene trabajos abiertos en una OT), disponible o ausente,
--     con su foto y el detalle de la OT y la unidad en la que trabaja.
--  2. Semáforo de producción por técnico: dos parámetros (verde desde 85 %, amarillo desde 70 %; debajo, rojo).
--  3. La foto de cada persona se guarda como las demás fotos (tabla archivos, tabla_origen = tecnicos, categoría perfil).
-- No cambia ni borra datos existentes.

do $$ begin
  if to_regclass('public.soldadura_articulos') is null then raise exception 'Primero ejecute el 101 (bodega de soldadura).'; end if;
end $$;

-- ------------------------------------------------- 1. Semáforo de producción
insert into configuracion (clave, valor, tipo_dato, descripcion) values
  ('semaforo_utilizacion_verde', '85', 'numero', 'Producción por técnico (102): desde este % de utilización la personita sale en VERDE (está bien).'),
  ('semaforo_utilizacion_amarillo', '70', 'numero', 'Producción por técnico (102): desde este % sale en AMARILLO (debe mejorar). Debajo, ROJO (está mal).')
on conflict (clave) do nothing;

-- ------------------------------------------------- 2. Estado de los técnicos
-- ¿Quién lo ve? Los que operan la OT (supervisor, líderes, jefe de montacargas), gestión de personal y los jefes.
create or replace function ve_estado_tecnicos() returns boolean
language sql stable security definer set search_path = public as $$
  select es_jefe() or tiene_permiso('operar_ot') or tiene_permiso('gestion_personal') or tiene_permiso('bodega') $$;
grant execute on function ve_estado_tecnicos() to authenticated;

create or replace view v_estado_tecnicos as
with hoy as (select (now() at time zone 'America/Guayaquil')::date as d),
act as (
  select tt.tecnico_id,
         jsonb_agg(jsonb_build_object(
           'ot_id', o.id, 'ot_numero', o.numero, 'ot_estado', o.estado, 'motivo', o.motivo_ingreso,
           'vehiculo', v.codigo, 'placa', v.placa, 'trabajo_id', tr.id, 'linea', tr.numero_linea, 'taller', tr.taller,
           'sistema', tr.sistema_nombre, 'trabajo', tr.intervencion_nombre, 'estado', tr.estado,
           'horas', tr.horas_estandar, 'fecha_programada', tr.fecha_programada, 'asignado_en', tt.creado_en)
           order by (tr.estado = 'en_proceso') desc, o.numero, tr.numero_linea) as trabajos,
         count(*) filter (where tr.estado = 'en_proceso') as en_proceso,
         count(*) as abiertos,
         count(distinct o.id) as ots
    from ot_trabajo_tecnicos tt
    join ot_trabajos tr on tr.id = tt.trabajo_id and not tr.anulado and tr.estado in ('pendiente','en_proceso')
    join ordenes_trabajo o on o.id = tr.orden_trabajo_id and not o.anulado and o.estado <> 'entregado'
    left join vehiculos v on v.id = o.vehiculo_id
   where not tt.anulado and (tr.fecha_programada is null or tr.fecha_programada <= (select d from hoy))
   group by tt.tecnico_id)
select t.id, t.codigo, t.nombres, t.especialidad, t.cargo, t.tipo_personal,
       (select a.ruta from archivos a where a.tabla_origen = 'tecnicos' and a.registro_origen_id = t.id and a.categoria = 'perfil'
          and a.tipo = 'foto' and not a.anulado order by a.creado_en desc limit 1) as foto,
       asi.estado as asistencia, asi.hora_entrada, au.tipo as ausencia,
       coalesce(act.abiertos, 0) as trabajos_abiertos, coalesce(act.en_proceso, 0) as trabajos_en_proceso, coalesce(act.ots, 0) as ots,
       coalesce(act.trabajos, '[]'::jsonb) as trabajos,
       case when au.tipo is not null or asi.estado in ('falta','permiso','dia_libre','vacaciones','licencia_medica','no_programado') then 'ausente'
            when coalesce(act.abiertos, 0) > 0 then 'ocupado'
            else 'disponible' end as estado
  from tecnicos t
  cross join hoy
  left join asistencia asi on asi.tecnico_id = t.id and asi.fecha = hoy.d
  left join lateral (select x.tipo from ausencias x where x.tecnico_id = t.id and not x.anulado and x.estado = 'aprobado'
                       and hoy.d between x.desde and x.hasta order by x.desde desc limit 1) au on true
  left join act on act.tecnico_id = t.id
 where t.activo and t.tipo_personal = 'tecnico' and (select ve_estado_tecnicos());
comment on view v_estado_tecnicos is '102: estado de cada técnico hoy: ocupado (trabajos abiertos en OT abiertas, con el detalle), disponible o ausente (asistencia o ausencia aprobada). Foto = última foto de perfil.';
grant select on v_estado_tecnicos to authenticated;

notify pgrst, 'reload schema';
select 'Listo 102: estado de los técnicos con personitas y semáforo de producción.' as resultado;
