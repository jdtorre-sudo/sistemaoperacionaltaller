-- 095: de SID solo entran los TURNOS del coordinador (origen_solicitud = COORDINADOR,
--      «Revisión Solicitada por Coordinador (Base Turnos)»), como indicó el programador de SID.
--      La «Inspección Visual Reprobada» (INSPECCION_REPROBADA: la que llena el chofer en viaje, en camaronera o planta)
--      ya no entra al taller.
--  · Las de inspección que ya estaban y todavía no tienen OT se ocultan del tablero y no ocupan cupo (no se borran
--    ni se cancelan, y a SID no se le avisa nada). Las que ya tienen OT siguen igual.
--  · Queda como ajuste: sid_config.origenes (por defecto solo COORDINADOR). Para volver a recibir las inspecciones:
--      update sid_config set origenes = array['COORDINADOR','INSPECCION_REPROBADA'] where id = 1;
-- Ejecutar en Supabase → SQL Editor, después del 094. Se puede correr más de una vez.

do $$ begin
  if not exists (select 1 from information_schema.columns where table_name = 'intervenciones' and column_name = 'horas_4x4') then
    raise exception 'Falta correr primero 094_tempario_montacargas.sql. Córralo y vuelva a correr este 095.';
  end if;
end $$;

alter table sid_config add column if not exists origenes text[] not null default array['COORDINADOR'];
comment on column sid_config.origenes is 'Tipos de solicitud de SID (origen_solicitud) que entran al taller. Por defecto solo COORDINADOR = turnos (095).';

create or replace function _sid_origen_visible(p_origen text, p_ot uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select p_ot is not null or coalesce(p_origen, 'OTRO') = any(coalesce((select origenes from sid_config where id = 1), array['COORDINADOR']))
$$;
grant execute on function _sid_origen_visible(text, uuid) to authenticated;

CREATE OR REPLACE FUNCTION public.sid_recibir_turnos(p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare c sid_config; t jsonb; v sid_turnos; v_fecha timestamptz; v_veh uuid; v_cond uuid; v_iv jsonb;
        n_nuevos int := 0; n_omitidos int := 0; n_act int := 0; n_cancel int := 0; v_fallas text[]; v_estado text;
begin
  select * into c from sid_config where id = 1;
  if not c.activo then return jsonb_build_object('activo', false); end if;
  for t in select * from jsonb_array_elements(coalesce(p->'turnos', '[]')) loop
    v_iv := case when jsonb_typeof(t->'inspeccion_visual') = 'object' then t->'inspeccion_visual' end;
    v_fecha := _sid_fecha(t->>'fecha_solicitud');
    select * into v from sid_turnos where sid_id = (t->>'id')::int;
    if v.id is null then
      -- Solo entran los creados desde la fecha de conexión y que siguen vivos en SID
      if v_fecha is null or v_fecha < c.desde or coalesce(t->>'estado', '') not in ('PENDIENTE', 'APROBADO') then continue; end if;
      -- 095: solo los turnos del coordinador (Base Turnos); la inspección visual reprobada (en viaje) no entra al taller
      if not (coalesce(t->>'origen_solicitud', 'OTRO') = any(c.origenes)) then n_omitidos := n_omitidos + 1; continue; end if;
      select id into v_veh from vehiculos where upper(codigo) = upper(t->'movil'->>'codigo') limit 1;
      if v_veh is null then select id into v_veh from vehiculos where upper(placa) = upper(t->'movil'->>'placa') limit 1; end if;
      if coalesce(t->'chofer'->>'id', '') ~ '^\d+$' then
        select id into v_cond from conductores where externo_id = (t->'chofer'->>'id')::int limit 1;
      end if;
      if v_cond is null and nullif(t->'chofer'->>'cedula', '') is not null then
        select id into v_cond from conductores where cedula = t->'chofer'->>'cedula' limit 1;
      end if;
      v_fallas := coalesce((select array_agg(trim(x)) from jsonb_array_elements_text(coalesce(v_iv->'fallas_vehiculo', '[]')) x where trim(x) <> ''), '{}');
      if cardinality(v_fallas) = 0 and nullif(trim(t->>'motivo_mantenimiento'), '') is not null then
        v_fallas := array[trim(t->>'motivo_mantenimiento')];
      end if;
      insert into sid_turnos (sid_id, origen, origen_texto, prioridad, motivo, fecha_solicitud, movil_codigo, movil_placa, vehiculo_id,
             chofer_nombre, chofer_telefono, conductor_id, solicitante, puntaje, km_inspeccion, fallas, fallas_conductor, accesorios, fotos,
             estado_sid, fase_sid, estado, hora_programada, datos, actualizado_sid_en)
      values ((t->>'id')::int, coalesce(t->>'origen_solicitud', 'OTRO'), t->>'origen_solicitud_display', t->>'prioridad',
             nullif(trim(t->>'motivo_mantenimiento'), ''), v_fecha, t->'movil'->>'codigo', t->'movil'->>'placa', v_veh,
             nullif(t->'chofer'->>'nombre', ''), nullif(coalesce(nullif(t->'chofer'->>'telefono_wa', ''), t->'chofer'->>'celular'), ''), v_cond,
             nullif(t->'solicitante'->>'nombre', ''), (v_iv->>'puntaje')::int, (v_iv->>'kilometraje')::numeric, v_fallas,
             coalesce((select array_agg(x) from jsonb_array_elements_text(coalesce(v_iv->'fallas_conductor', '[]')) x), '{}'),
             (select string_agg(a->>'accesorios_faltantes', ' · ') from jsonb_array_elements(case when jsonb_typeof(t->'alertas_accesorios') = 'array' then t->'alertas_accesorios' else '[]' end) a
               where nullif(a->>'accesorios_faltantes', '') is not null),
             coalesce(v_iv->'fotos', '[]'), t->>'estado', t->>'fase_mantenimiento',
             case when t->>'estado' = 'APROBADO' then 'programado' else 'nuevo' end, _sid_fecha(t->>'hora_llegada_programada'),
             t, _sid_fecha(t->>'actualizado'))
      returning * into v;
      perform _sid_encolar(v.id, 'vincular', jsonb_build_object('external_id', v.id::text));
      perform _notificar_permiso('operar_ot', 'sid', 'Solicitud de flota: ' || coalesce(v.movil_codigo, 's/c'),
        coalesce(v.origen_texto, v.origen) || ' · ' || cardinality(v.fallas) || ' falla(s)', '/flota/solicitudes', 'sid:' || coalesce(v.movil_codigo, v.id::text));
      n_nuevos := n_nuevos + 1;
    else
      v_estado := v.estado;
      -- Cancelado o rechazado en SID antes de entrar al taller: se cierra aquí también
      if t->>'estado' in ('CANCELADO', 'RECHAZADO') and v.estado in ('nuevo', 'programado') then
        v_estado := 'cancelado'; n_cancel := n_cancel + 1;
      end if;
      update sid_turnos set estado_sid = t->>'estado', fase_sid = t->>'fase_mantenimiento', datos = t, estado = v_estado,
             observacion = case when v_estado = 'cancelado' and v.estado <> 'cancelado' then 'Cancelado o rechazado en SID' else observacion end,
             actualizado_sid_en = _sid_fecha(t->>'actualizado')
       where id = v.id and (datos is distinct from t or estado <> v_estado);
      if found then n_act := n_act + 1; end if;
    end if;
  end loop;
  update sid_config set ultimo_ok = now(), ultimo_error = null,
         ultimo_server_time = coalesce(nullif(p->>'server_time', ''), ultimo_server_time) where id = 1;
  return jsonb_build_object('nuevos', n_nuevos, 'actualizados', n_act, 'cancelados', n_cancel, 'omitidos_por_tipo', n_omitidos);
end $function$;

CREATE OR REPLACE FUNCTION public._sid_cupo_usado(p_fecha date, p_turno text, p_excluir uuid[] DEFAULT '{}'::uuid[])
 RETURNS integer
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select count(distinct coalesce(vehiculo_id::text, movil_codigo, id::text))::int from sid_turnos
   where turno = p_turno and estado in ('programado', 'en_ot', 'cerrado') and hora_programada is not null
     and (hora_programada at time zone 'America/Guayaquil')::date = p_fecha and not (id = any(coalesce(p_excluir, '{}')))
     and _sid_origen_visible(origen, orden_trabajo_id)  -- 095
$function$;

create or replace view v_sid_turnos with (security_invoker = true) as
 SELECT t.id,
    t.sid_id,
    t.origen,
    t.origen_texto,
    t.prioridad,
    t.motivo,
    t.fecha_solicitud,
    t.movil_codigo,
    t.movil_placa,
    t.vehiculo_id,
    v.codigo AS vehiculo_codigo,
    v.propiedad,
    t.chofer_nombre,
    t.chofer_telefono,
    t.conductor_id,
    t.solicitante,
    t.puntaje,
    t.km_inspeccion,
    t.fallas,
    t.fallas_conductor,
    t.accesorios,
    t.fotos,
    t.estado_sid,
    t.fase_sid,
    t.estado,
    t.hora_programada,
    t.programado_en,
    t.observacion,
    t.rechazo_motivo,
    t.orden_trabajo_id,
    o.numero AS ot_numero,
    o.estado AS ot_estado,
    ( SELECT o2.id
           FROM ordenes_trabajo o2
          WHERE ((o2.vehiculo_id = t.vehiculo_id) AND (o2.estado <> 'entregado'::text) AND (NOT o2.anulado))
         LIMIT 1) AS ot_abierta_id,
    ( SELECT o2.numero
           FROM ordenes_trabajo o2
          WHERE ((o2.vehiculo_id = t.vehiculo_id) AND (o2.estado <> 'entregado'::text) AND (NOT o2.anulado))
         LIMIT 1) AS ot_abierta_numero,
    ( SELECT count(*) AS count
           FROM sid_eventos e
          WHERE ((e.turno_id = t.id) AND (e.estado = ANY (ARRAY['pendiente'::text, 'enviando'::text, 'error'::text])))) AS avisos_pendientes,
    ( SELECT e.respuesta
           FROM sid_eventos e
          WHERE ((e.turno_id = t.id) AND (e.estado = ANY (ARRAY['error'::text, 'fallido'::text])))
          ORDER BY e.id DESC
         LIMIT 1) AS ultimo_error,
    t.recibido_en,
    t.turno,
    t.reagendado_veces,
    t.reagendado_en,
    t.hora_anterior,
    t.actualizado_en AS cambiado_en,
    _sid_tipo_acta(t.motivo) AS para_acta,
    a.numero AS acta_numero,
    a.tipo AS acta_tipo,
    a.id AS acta_id,
    ((_sid_tipo_acta(t.motivo) IS NOT NULL) AND ((t.acta_resuelta_en IS NOT NULL) OR (a.id IS NOT NULL))) AS acta_resuelta,
    t.acta_resuelta_en,
    t.acta_nota,
    ua.nombre_completo AS acta_resuelta_por,
        CASE
            WHEN (t.origen = 'INSPECCION_REPROBADA'::text) THEN row_number() OVER (PARTITION BY (t.origen = 'INSPECCION_REPROBADA'::text), (((t.fecha_solicitud AT TIME ZONE 'America/Guayaquil'::text))::date) ORDER BY t.fecha_solicitud, t.sid_id)
            ELSE NULL::bigint
        END AS orden_inspeccion
   FROM ((((sid_turnos t
     LEFT JOIN vehiculos v ON ((v.id = t.vehiculo_id)))
     LEFT JOIN ordenes_trabajo o ON ((o.id = t.orden_trabajo_id)))
     LEFT JOIN usuarios ua ON ((ua.id = t.acta_resuelta_por)))
     LEFT JOIN LATERAL ( SELECT x.tipo,
            x.id,
            x.numero,
            x.fecha_hora
           FROM ( SELECT 'recepcion'::text AS tipo,
                    r.id,
                    r.numero,
                    r.fecha_hora
                   FROM actas_recepcion r
                  WHERE ((r.vehiculo_id = t.vehiculo_id) AND (NOT r.anulado) AND (r.fecha_hora >= (t.fecha_solicitud - '02:00:00'::interval)))
                UNION ALL
                 SELECT 'entrega'::text,
                    e.id,
                    e.numero,
                    e.fecha_hora
                   FROM actas_entrega e
                  WHERE ((e.vehiculo_id = t.vehiculo_id) AND (NOT e.anulado) AND (e.fecha_hora >= (t.fecha_solicitud - '02:00:00'::interval)))) x
          WHERE (_sid_tipo_acta(t.motivo) IS NOT NULL)
          ORDER BY (x.tipo = 'recepcion'::text) DESC, x.fecha_hora
         LIMIT 1) a ON (true))
  WHERE _sid_origen_visible(t.origen, t.orden_trabajo_id);  -- 095

notify pgrst, 'reload schema';
select 'Listo 095: de SID solo entran los turnos del coordinador. Ocultas (inspección sin OT): '
       || (select count(*) from sid_turnos where not _sid_origen_visible(origen, orden_trabajo_id)) as resultado;
