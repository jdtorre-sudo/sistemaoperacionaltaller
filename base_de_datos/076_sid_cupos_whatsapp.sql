-- =====================================================================
-- 076 · Cupo de turnos por día (capacidad del taller) y turno nocturno.
-- El taller atiende como máximo 25 unidades de día por fecha (parámetro cupo_turnos_dia). Al programar
-- una solicitud de SID se ve cuántos cupos quedan; si el día está lleno no deja programar y propone el
-- siguiente día con cupo o el turno nocturno (parámetro cupo_turnos_noche, lo pone el maestro).
-- Una unidad cuenta una sola vez por día aunque tenga varias solicitudes. Nada se borra.
-- (Después de 075.)
-- =====================================================================

insert into configuracion (clave, valor, tipo_dato, descripcion)
select * from (values
 ('cupo_turnos_dia', '25', 'numero', 'Solicitudes de SID: cuántas unidades se reciben por día en el turno de día (capacidad del taller).'),
 ('cupo_turnos_noche', '0', 'numero', 'Solicitudes de SID: cuántas unidades se reciben por noche en el turno nocturno (0 = no hay turno nocturno).')
) x(c, v, t, d) where not exists (select 1 from configuracion y where y.clave = x.c);

alter table sid_turnos add column if not exists turno text not null default 'dia';
alter table sid_turnos drop constraint if exists sid_turnos_turno_check;
alter table sid_turnos add constraint sid_turnos_turno_check check (turno in ('dia', 'noche'));
comment on column sid_turnos.turno is 'Turno en que se programó la llegada: dia o noche (076).';

-- Unidades ya programadas para una fecha y turno (sin contar las solicitudes p_excluir)
create or replace function _sid_cupo_usado(p_fecha date, p_turno text, p_excluir uuid[] default '{}') returns integer
language sql stable security definer set search_path = public as $$
  select count(distinct coalesce(vehiculo_id::text, movil_codigo, id::text))::int from sid_turnos
   where turno = p_turno and estado in ('programado', 'en_ot', 'cerrado') and hora_programada is not null
     and (hora_programada at time zone 'America/Guayaquil')::date = p_fecha and not (id = any(coalesce(p_excluir, '{}')))
$$;

-- Cupos de los próximos días (para la pantalla)
create or replace function sid_cupos(p_desde date default null, p_dias integer default 7) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('fecha', d::date,
           'dia_usados', _sid_cupo_usado(d::date, 'dia'), 'dia_cupo', _cfg_num('cupo_turnos_dia', 25)::int,
           'noche_usados', _sid_cupo_usado(d::date, 'noche'), 'noche_cupo', _cfg_num('cupo_turnos_noche', 0)::int) order by d), '[]')
    from generate_series(coalesce(p_desde, (now() at time zone 'America/Guayaquil')::date),
                         coalesce(p_desde, (now() at time zone 'America/Guayaquil')::date) + greatest(least(coalesce(p_dias, 7), 31), 1) - 1, interval '1 day') d
   where usuario_actual() is not null
$$;

-- Programar ahora pide el turno (día o noche) y respeta el cupo
drop function if exists sid_programar(uuid[], timestamptz, text);
create or replace function sid_programar(p_ids uuid[], p_hora timestamptz, p_observacion text default null, p_turno text default 'dia') returns integer
language plpgsql security definer set search_path = public as $$
declare v sid_turnos; n int := 0; v_fecha date; v_cupo int; v_usados int; v_nuevas int; v_libre date; v_obs text;
begin
  if not tiene_permiso('operar_ot') then raise exception 'Solo el asesor de servicios o el maestro programan las solicitudes de flota.'; end if;
  if p_hora is null then raise exception 'Elija la fecha y hora de llegada al taller.'; end if;
  if p_hora < now() - interval '1 day' then raise exception 'La fecha de llegada ya pasó.'; end if;
  if coalesce(p_turno, '') not in ('dia', 'noche') then raise exception 'Elija turno de día o de noche.'; end if;
  v_fecha := (p_hora at time zone 'America/Guayaquil')::date;
  v_cupo := _cfg_num(case when p_turno = 'noche' then 'cupo_turnos_noche' else 'cupo_turnos_dia' end, case when p_turno = 'noche' then 0 else 25 end)::int;
  v_usados := _sid_cupo_usado(v_fecha, p_turno, p_ids);
  -- unidades de esta selección que todavía no ocupan cupo ese día y turno
  select count(distinct k) into v_nuevas from (
    select coalesce(t.vehiculo_id::text, t.movil_codigo, t.id::text) k from sid_turnos t where t.id = any(p_ids)
    except
    select coalesce(o.vehiculo_id::text, o.movil_codigo, o.id::text) from sid_turnos o
     where o.turno = p_turno and o.estado in ('programado', 'en_ot', 'cerrado') and o.hora_programada is not null
       and (o.hora_programada at time zone 'America/Guayaquil')::date = v_fecha and not (o.id = any(p_ids))) x;
  if v_usados + v_nuevas > v_cupo then
    select d::date into v_libre from generate_series(v_fecha + 1, v_fecha + 30, interval '1 day') d
     where _sid_cupo_usado(d::date, p_turno) + v_nuevas <= v_cupo order by d limit 1;
    raise exception 'El % ya tiene % de % cupos del turno de %. %', to_char(v_fecha, 'DD/MM/YYYY'), v_usados, v_cupo,
      case when p_turno = 'noche' then 'noche' else 'día' end,
      case when v_cupo = 0 then 'No hay turno nocturno: el maestro pone el cupo en Parámetros (cupo_turnos_noche).'
           when v_libre is not null then 'El siguiente día con cupo es el ' || to_char(v_libre, 'DD/MM/YYYY') || case when p_turno = 'dia' then ', o use el turno nocturno.' else '.' end
           else 'No hay cupo en los próximos 30 días.' end;
  end if;
  v_obs := nullif(trim(concat_ws('. ', case when p_turno = 'noche' then 'Turno nocturno' end, nullif(trim(p_observacion), ''))), '');
  for v in select * from sid_turnos where id = any(p_ids) for update loop
    if v.estado not in ('nuevo', 'programado') then raise exception 'La solicitud de % ya está %.', v.movil_codigo, v.estado; end if;
    update sid_turnos set estado = 'programado', hora_programada = p_hora, turno = p_turno, programado_por = usuario_actual(), programado_en = now(),
           observacion = nullif(trim(p_observacion), ''), actualizado_en = now(), actualizado_por = usuario_actual()
     where id = v.id;
    perform _sid_encolar(v.id, 'aprobar', jsonb_strip_nulls(jsonb_build_object(
      'hora_llegada_programada', _sid_texto_fecha(p_hora), 'observaciones', v_obs, 'responsable_nombre', _sid_responsable())));
    n := n + 1;
  end loop;
  return n;
end $$;

create or replace view v_sid_turnos with (security_invoker = true) as
select t.id, t.sid_id, t.origen, t.origen_texto, t.prioridad, t.motivo, t.fecha_solicitud, t.movil_codigo, t.movil_placa,
       t.vehiculo_id, v.codigo as vehiculo_codigo, v.propiedad, t.chofer_nombre, t.chofer_telefono, t.conductor_id, t.solicitante,
       t.puntaje, t.km_inspeccion, t.fallas, t.fallas_conductor, t.accesorios, t.fotos, t.estado_sid, t.fase_sid, t.estado,
       t.hora_programada, t.programado_en, t.observacion, t.rechazo_motivo, t.orden_trabajo_id, o.numero as ot_numero, o.estado as ot_estado,
       (select o2.id from ordenes_trabajo o2 where o2.vehiculo_id = t.vehiculo_id and o2.estado <> 'entregado' and not o2.anulado limit 1) as ot_abierta_id,
       (select o2.numero from ordenes_trabajo o2 where o2.vehiculo_id = t.vehiculo_id and o2.estado <> 'entregado' and not o2.anulado limit 1) as ot_abierta_numero,
       (select count(*) from sid_eventos e where e.turno_id = t.id and e.estado in ('pendiente','enviando','error')) as avisos_pendientes,
       (select e.respuesta from sid_eventos e where e.turno_id = t.id and e.estado in ('error','fallido') order by e.id desc limit 1) as ultimo_error,
       t.recibido_en, t.turno
from sid_turnos t
left join vehiculos v on v.id = t.vehiculo_id
left join ordenes_trabajo o on o.id = t.orden_trabajo_id;
grant select on v_sid_turnos to authenticated;

revoke all on function _sid_cupo_usado(date, text, uuid[]) from public, anon, authenticated;
revoke all on function sid_cupos(date, integer), sid_programar(uuid[], timestamptz, text, text) from public, anon;
grant execute on function sid_cupos(date, integer), sid_programar(uuid[], timestamptz, text, text) to authenticated;
notify pgrst, 'reload schema';
