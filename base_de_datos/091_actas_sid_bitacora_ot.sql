-- 091: mejoras de SID, actas, OT y cuadrilla.
--  1. Las solicitudes de SID que son para actas ("Conductor … liberado" y "Unidad asignada a MANTENIMIENTO / TALLER PARADO
--     desde Control de Flota") se ven en el módulo de Actas de los controlistas. Se dan por atendidas solas cuando se hace
--     un acta de esa unidad después de la solicitud, o el controlista las marca con una nota.
--  2. Cada solicitud por inspección visual lleva su número de orden del día (1.º, 2.º…): quién llenó primero.
--  3. Las solicitudes del chofer en la OT son informativas: ya no obligan a poner un trabajo para cerrar la OT.
--  4. Cuadrilla: bitácora diaria de revisiones y cambios de estado, con el usuario que lo hizo.
-- No borra nada.

-- Necesita el 090 (tablero de turnos). Si falta, se avisa claro y no se cambia nada.
do $$ begin
  if not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'sid_turnos' and column_name = 'reagendado_veces') then
    raise exception 'Falta correr primero 090_tablero_turnos.sql (y antes el 075 y el 076). Córralos y vuelva a correr este 091.';
  end if;
end $$;

-- ===================================================================== 1. SID para actas
alter table sid_turnos add column if not exists acta_resuelta_en timestamptz;
alter table sid_turnos add column if not exists acta_resuelta_por uuid references usuarios(id);
alter table sid_turnos add column if not exists acta_nota text;
comment on column sid_turnos.acta_resuelta_en is 'Cuándo el controlista marcó a mano la solicitud de acta como atendida (091).';
comment on column sid_turnos.acta_nota is 'Nota del controlista al marcar la solicitud de acta como atendida (091).';

-- Qué solicitudes son para actas: 'liberado' (solo actas) o 'mantenimiento' (actas y taller)
create or replace function _sid_tipo_acta(p_motivo text) returns text
language sql immutable as $$
  select case
    when coalesce(p_motivo, '') ~* 'liberad' then 'liberado'
    when coalesce(p_motivo, '') ~* 'asignada\s+a\s+(mantenimiento|taller\s+parado)' then 'mantenimiento'
  end
$$;

create or replace view v_sid_turnos with (security_invoker = true) as
select t.id, t.sid_id, t.origen, t.origen_texto, t.prioridad, t.motivo, t.fecha_solicitud, t.movil_codigo, t.movil_placa,
       t.vehiculo_id, v.codigo as vehiculo_codigo, v.propiedad, t.chofer_nombre, t.chofer_telefono, t.conductor_id, t.solicitante,
       t.puntaje, t.km_inspeccion, t.fallas, t.fallas_conductor, t.accesorios, t.fotos, t.estado_sid, t.fase_sid, t.estado,
       t.hora_programada, t.programado_en, t.observacion, t.rechazo_motivo, t.orden_trabajo_id, o.numero as ot_numero, o.estado as ot_estado,
       (select o2.id from ordenes_trabajo o2 where o2.vehiculo_id = t.vehiculo_id and o2.estado <> 'entregado' and not o2.anulado limit 1) as ot_abierta_id,
       (select o2.numero from ordenes_trabajo o2 where o2.vehiculo_id = t.vehiculo_id and o2.estado <> 'entregado' and not o2.anulado limit 1) as ot_abierta_numero,
       (select count(*) from sid_eventos e where e.turno_id = t.id and e.estado in ('pendiente','enviando','error')) as avisos_pendientes,
       (select e.respuesta from sid_eventos e where e.turno_id = t.id and e.estado in ('error','fallido') order by e.id desc limit 1) as ultimo_error,
       t.recibido_en, t.turno,
       t.reagendado_veces, t.reagendado_en, t.hora_anterior, t.actualizado_en as cambiado_en,
       -- 091
       _sid_tipo_acta(t.motivo) as para_acta,
       a.numero as acta_numero, a.tipo as acta_tipo, a.id as acta_id,
       (_sid_tipo_acta(t.motivo) is not null and (t.acta_resuelta_en is not null or a.id is not null)) as acta_resuelta,
       t.acta_resuelta_en, t.acta_nota, ua.nombre_completo as acta_resuelta_por,
       case when t.origen = 'INSPECCION_REPROBADA' then row_number() over (
         partition by t.origen = 'INSPECCION_REPROBADA', (t.fecha_solicitud at time zone 'America/Guayaquil')::date
         order by t.fecha_solicitud, t.sid_id) end as orden_inspeccion
from sid_turnos t
left join vehiculos v on v.id = t.vehiculo_id
left join ordenes_trabajo o on o.id = t.orden_trabajo_id
left join usuarios ua on ua.id = t.acta_resuelta_por
left join lateral (
  select x.* from (
    select 'recepcion'::text as tipo, r.id, r.numero, r.fecha_hora from actas_recepcion r
     where r.vehiculo_id = t.vehiculo_id and not r.anulado and r.fecha_hora >= t.fecha_solicitud - interval '2 hours'
    union all
    select 'entrega', e.id, e.numero, e.fecha_hora from actas_entrega e
     where e.vehiculo_id = t.vehiculo_id and not e.anulado and e.fecha_hora >= t.fecha_solicitud - interval '2 hours'
  ) x
  where _sid_tipo_acta(t.motivo) is not null
  order by x.tipo = 'recepcion' desc, x.fecha_hora limit 1
) a on true;
grant select on v_sid_turnos to authenticated;

-- El controlista marca a mano una solicitud de acta como atendida (por ejemplo, el acta se hizo en papel o no aplica)
create or replace function sid_acta_resolver(p_id uuid, p_nota text) returns void
language plpgsql security definer set search_path = public as $$
declare v sid_turnos;
begin
  if not (tiene_permiso('actas') or es_maestro()) then raise exception 'Solo el controlista o el maestro marcan las solicitudes de acta.'; end if;
  if coalesce(length(trim(p_nota)), 0) < 3 then raise exception 'Escriba una nota (qué se hizo o por qué no hace falta el acta).'; end if;
  select * into v from sid_turnos where id = p_id for update;
  if not found then raise exception 'Solicitud no encontrada.'; end if;
  if _sid_tipo_acta(v.motivo) is null then raise exception 'Esta solicitud no es de actas.'; end if;
  update sid_turnos set acta_resuelta_en = now(), acta_resuelta_por = usuario_actual(), acta_nota = trim(p_nota),
         actualizado_en = now(), actualizado_por = usuario_actual()
   where id = p_id;
end $$;
revoke all on function sid_acta_resolver(uuid, text) from public;
grant execute on function sid_acta_resolver(uuid, text) to authenticated;

-- ===================================================================== 3. Solicitudes del chofer informativas
create or replace function condiciones_cierre_ot(p_ot uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  with o as (select * from ordenes_trabajo where id = p_ot),
  t as (select taller, count(*) filter (where estado in ('pendiente','en_proceso')) as abiertos, count(*) filter (where estado <> 'no_realizado') as hechos
          from ot_trabajos where orden_trabajo_id = p_ot and not anulado group by taller)
  select jsonb_build_array(
    jsonb_build_object('k', 'trabajos', 'n', 'Trabajos terminados o no realizados', 'ok', coalesce((select sum(abiertos) from t), 0) = 0),
    -- 091: lo que reporta el chofer es informativo: no obliga a tener un trabajo para cerrar
    jsonb_build_object('k', 'chofer', 'n', 'Solicitudes del chofer (informativas)', 'aplica', false, 'ok', true),
    jsonb_build_object('k', 'algo', 'n', 'Al menos un trabajo o una inspección', 'ok', exists (select 1 from ot_trabajos where orden_trabajo_id = p_ot and not anulado) or exists (select 1 from ot_inspecciones where orden_trabajo_id = p_ot and not anulado)),
    jsonb_build_object('k', 'terceros', 'n', 'Terceros retornados, facturados o anulados', 'ok', not exists (select 1 from ot_terceros where orden_trabajo_id = p_ot and not anulado and estado in ('cotizando','aprobado','en_taller'))),
    -- 089: el control de calidad solo se exige con trabajos de suspensión, frenos o embrague
    jsonb_build_object('k', 'qc_mecanica', 'n', 'Control de calidad de mecánica aprobado (hay trabajos de suspensión, frenos o embrague)', 'aplica', _ot_exige_calidad(p_ot, 'mecanica'),
      'ok', not _ot_exige_calidad(p_ot, 'mecanica') or exists (select 1 from ot_control_calidad where orden_trabajo_id = p_ot and taller = 'mecanica' and resultado = 'aprobado' and not anulado)),
    jsonb_build_object('k', 'qc_soldadura', 'n', 'Control de calidad de soldadura aprobado (hay trabajos de suspensión, frenos o embrague)', 'aplica', _ot_exige_calidad(p_ot, 'soldadura'),
      'ok', not _ot_exige_calidad(p_ot, 'soldadura') or exists (select 1 from ot_control_calidad where orden_trabajo_id = p_ot and taller = 'soldadura' and resultado = 'aprobado' and not anulado)),
    -- 089: el acta de entrega ya no es obligatoria (se puede hacer igual)
    jsonb_build_object('k', 'acta', 'n', 'Acta de entrega (opcional)', 'aplica', false, 'ok', true)
  )
$$;

create or replace function cambiar_estado_ot(p_ot uuid, p_estado text, p_comentario text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
declare v_ot ordenes_trabajo; v_falta text;
begin
  if not tiene_permiso('operar_ot') then raise exception 'Solo el supervisor puede cambiar el estado de la OT.'; end if;
  select * into v_ot from ordenes_trabajo where id = p_ot for update;
  if not found then raise exception 'OT no encontrada.'; end if;
  if v_ot.anulado then raise exception 'La OT está anulada.'; end if;
  if v_ot.estado = 'entregado' then raise exception 'La OT ya está cerrada.'; end if;
  if p_estado = v_ot.estado then return; end if;
  if v_ot.formato = 'segmentos' then
    if p_estado in ('listo_entrega','entregado') and exists (
         select 1 from ot_trabajos where orden_trabajo_id = p_ot and not anulado and estado in ('pendiente','en_proceso')) then
      raise exception 'Hay trabajos pendientes o en proceso. Márquelos como terminados o no realizados antes de pasar a "%".',
        case when p_estado = 'entregado' then 'Entregado / cerrado' else 'Listo para entrega' end;
    end if;
    -- 091: las solicitudes del chofer sin trabajo ya no impiden cerrar (son informativas)
    if p_estado = 'entregado' then
      select string_agg(x->>'n', '; ') into v_falta from jsonb_array_elements(condiciones_cierre_ot(p_ot)) x where not (x->>'ok')::boolean;
      if v_falta is not null then raise exception 'Para cerrar la OT falta: %.', v_falta; end if;
    end if;
  else
    if p_estado in ('listo_entrega','entregado') and exists (
         select 1 from lineas_trabajo where orden_trabajo_id = p_ot and not anulado and estado <> 'terminada') then
      raise exception 'Hay trabajos sin terminar. Termínelos o anúlelos antes de pasar a "%".',
        case when p_estado = 'entregado' then 'Entregado / cerrado' else 'Listo para entrega' end;
    end if;
  end if;
  if p_estado = 'entregado' then
    update ordenes_trabajo set
       estado = 'entregado', fecha_cierre = now(),
       horas_parado = round((extract(epoch from (now() - fecha_apertura)) / 3600)::numeric, 1),
       total_horas_internas = case when formato = 'segmentos'
         then (select coalesce(sum(horas_estandar),0) from ot_trabajos where orden_trabajo_id = p_ot and not anulado and estado = 'terminado')
         else (select coalesce(sum(h.horas),0) from registros_horas h join lineas_trabajo l on l.id = h.linea_trabajo_id
                where l.orden_trabajo_id = p_ot and not h.anulado and not l.anulado) end
     where id = p_ot;
  else
    update ordenes_trabajo set estado = p_estado where id = p_ot;
  end if;
  insert into historial_estados_ot (orden_trabajo_id, estado_anterior, estado_nuevo, usuario_id, comentario)
  values (p_ot, v_ot.estado, p_estado, usuario_actual(), p_comentario);
end $function$;


-- ===================================================================== 4. Bitácora diaria de la cuadrilla
-- Revisiones de la cuadrilla y cambios de estado de las unidades de un día, con quién lo hizo.
create or replace function cuadrilla_bitacora(p_fecha date)
returns table (hora timestamptz, tipo text, vehiculo_id uuid, codigo text, placa text, resultado text,
               estado text, estado_anterior text, detalle text, usuario text)
language sql stable security definer set search_path = public as $$
  select * from (
    select r.fecha_hora, 'revision'::text, r.vehiculo_id, ve.codigo, ve.placa, r.resultado,
           (select h.estado from historial_estados_vehiculo h where h.vehiculo_id = r.vehiculo_id
             and h.creado_en <= greatest(r.fecha_hora, r.creado_en) + interval '1 minute' order by h.creado_en desc limit 1),
           null::text,
           concat_ws(' · ', nullif(r.observacion, ''), nullif(r.lugar, ''),
             case when jsonb_array_length(coalesce(r.danos, '[]')) > 0 then jsonb_array_length(r.danos) || ' daño(s)' end),
           coalesce(u.nombre_completo, 'Sistema')
      from cuadrilla_revisiones r join vehiculos ve on ve.id = r.vehiculo_id left join usuarios u on u.id = r.creado_por
     where not r.anulado and (r.fecha_hora at time zone 'America/Guayaquil')::date = p_fecha
    union all
    select h.creado_en, 'estado', h.vehiculo_id, ve.codigo, ve.placa, null,
           h.estado,
           (select h2.estado from historial_estados_vehiculo h2 where h2.vehiculo_id = h.vehiculo_id and h2.creado_en < h.creado_en order by h2.creado_en desc limit 1),
           null, coalesce(u.nombre_completo, 'Sistema')
      from historial_estados_vehiculo h join vehiculos ve on ve.id = h.vehiculo_id left join usuarios u on u.id = h.creado_por
     where (h.creado_en at time zone 'America/Guayaquil')::date = p_fecha
  ) x
  where (select puede_parados())
  order by 1 desc
$$;
revoke all on function cuadrilla_bitacora(date) from public;
grant execute on function cuadrilla_bitacora(date) to authenticated;

notify pgrst, 'reload schema';
select 'Listo 091: SID para actas, orden de inspección, solicitudes informativas y bitácora de cuadrilla.' as resultado;
