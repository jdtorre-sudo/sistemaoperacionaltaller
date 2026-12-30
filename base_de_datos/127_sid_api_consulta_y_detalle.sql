-- =====================================================================================================
-- 127 · API de consulta de Taller para SID + envío completo de trabajos, mecánicos y tiempos a SID
--  1) Expone funciones de SOLO LECTURA (solo service_role, llamadas por Cloudflare /api/sid_consulta)
--     para que SID consulte en tiempo real el estado de la flota en el taller:
--       · sid_api_resumen_flota(codigo, estado, dias_cerradas): turnos (nuevos, programados, rechazados),
--         OT activas (con o sin turno previo de SID), fase actual, % de avance, trabajos, mecánicos reales,
--         tiempos transcurridos/restantes, unidades paradas con pronóstico y OT entregadas recientes con resumen.
--       · sid_api_detalle_vehiculo(identificador): ficha completa de una unidad (código o placa).
--       · sid_api_turnos(estado, dias): historial y estado de turnos con reagendamientos y rechazos.
--  2) Enriquece el envío automático de avisos del taller hacia SID (sid_eventos) sin tocar ni romper
--     ninguna pantalla ni regla actual del taller:
--       · Envía los trabajos reales de la OT (ot_trabajos) y sus mecánicos asignados (ot_trabajo_tecnicos)
--         al endpoint POST /turnos/{sid_id}/trabajos/ (con deduplicación en cola para no llenar la base).
--       · Envía mecánicos reales, porcentaje de avance y fecha estimada de entrega (fecha_compromiso o
--         pronóstico de parado) en cada cambio de fase.
--       · Envía un resumen completo al entregar la OT (trabajos terminados, mecánicos, horas y repuestos).
--  Nada se borra. Todos los triggers están protegidos contra errores para nunca frenar la operación del taller.
--  Ejecutar en Supabase → SQL Editor, después del 126. Se puede repetir sin daño.
-- =====================================================================================================

do $$ begin
  if not exists (select 1 from information_schema.tables where table_schema = 'public' and table_name = 'sid_eventos') then
    raise exception 'Falta correr primero 073_sid_turnos.sql (y siguientes). Córralos y vuelva a correr este 127.';
  end if;
end $$;

-- ===================================================================== 1) Permitir acción 'trabajos' en sid_eventos
do $$
declare r record;
begin
  for r in
    select conname from pg_constraint
     where conrelid = 'public.sid_eventos'::regclass
       and contype = 'c'
       and pg_get_constraintdef(oid) like '%vincular%'
       and pg_get_constraintdef(oid) like '%finalizar%'
  loop
    execute format('alter table public.sid_eventos drop constraint if exists %I', r.conname);
  end loop;
  alter table public.sid_eventos
    add constraint sid_eventos_accion_check
    check (accion in ('vincular','aprobar','rechazar','iniciar','fase','finalizar','trabajos'));
end $$;

comment on table sid_eventos is 'Cola de avisos del taller a SID (073/127): vincular, aprobar, rechazar, iniciar, fase, trabajos, finalizar. Cloudflare (/api/sid) los manda en orden por turno; los errores se reintentan (hasta 8 veces).';

-- ===================================================================== 2) Ayudas internas para enriquecer datos de OT → SID

-- Mecánicos reales asignados a los trabajos de la OT (o el jefe de taller si aún no hay trabajos)
create or replace function _sid_ot_mecanicos_texto(p_ot uuid) returns text
language sql stable security definer set search_path = public as $$
  with tecs as (
    select distinct te.codigo, te.nombres
      from ot_trabajos t
      join ot_trabajo_tecnicos tt on tt.trabajo_id = t.id and not tt.anulado
      join tecnicos te on te.id = tt.tecnico_id
     where t.orden_trabajo_id = p_ot and not t.anulado
  )
  select coalesce(
    nullif((select string_agg(nombres, ', ' order by codigo) from tecs), ''),
    nullif((select u.nombre_completo from ordenes_trabajo o join usuarios u on u.id = o.jefe_taller_id where o.id = p_ot), ''),
    'Taller Distrilógico'
  )
$$;

-- Fecha estimada de entrega (prioriza pronóstico vigente en tabla parados; si no, fecha_compromiso de la OT)
create or replace function _sid_ot_fecha_estimada(p_ot uuid) returns timestamptz
language sql stable security definer set search_path = public as $$
  with o as (select id, vehiculo_id, fecha_compromiso, estado from ordenes_trabajo where id = p_ot),
  p as (
    select coalesce(pa.pronostico_actual, pa.pronostico_inicial) as pronostico
      from parados pa, o
     where not pa.anulado
       and (pa.orden_trabajo_id = o.id or (o.estado <> 'entregado' and pa.vehiculo_id = o.vehiculo_id and pa.estado = 'parado'))
     order by (pa.orden_trabajo_id = o.id) desc, pa.fecha_parada desc
     limit 1
  ),
  f as (
    select coalesce((select pronostico from p), (select fecha_compromiso from o)) as dia
  )
  select case when dia is not null
              then ((dia::text || ' 18:00:00')::timestamp at time zone 'America/Guayaquil')
              else null end
    from f
$$;

-- Porcentaje de avance calculado por trabajos reales (o sugerido por fase si aún no se cargan trabajos)
create or replace function _sid_ot_porcentaje_avance(p_ot uuid, p_estado text) returns integer
language sql stable security definer set search_path = public as $$
  with agg as (
    select count(*) filter (where estado <> 'no_realizado') as total,
           count(*) filter (where estado = 'terminado') as terminados,
           count(*) filter (where estado = 'en_proceso') as en_proceso
      from ot_trabajos
     where orden_trabajo_id = p_ot and not anulado
  )
  select case
    when p_estado = 'entregado' then 100
    when p_estado = 'listo_entrega' then 95
    when (select total from agg) > 0 then
      least(95, greatest(20, round(20 + (((select terminados from agg) + 0.4 * (select en_proceso from agg)) / (select total from agg)) * 75)::int))
    else case p_estado
      when 'recepcion'           then 20
      when 'diagnostico'         then 35
      when 'cotizando'           then 40
      when 'esperando_repuestos' then 45
      when 'en_reparacion'       then 65
      when 'control_calidad'     then 85
      else 50 end
  end
$$;

-- Estado de trabajo de Taller → estado esperado por SID
create or replace function _sid_estado_trabajo(p_estado text, p_anulado boolean) returns text
language sql immutable as $$
  select case
    when coalesce(p_anulado, false) or p_estado = 'no_realizado' then 'CANCELADO'
    when p_estado = 'terminado'  then 'COMPLETADO'
    when p_estado = 'en_proceso' then 'EN_PROCESO'
    else 'PENDIENTE'
  end
$$;

-- Payload JSON de trabajos listo para POST /taller/api/v1/integracion/turnos/{id}/trabajos/
create or replace function _sid_ot_trabajos_payload(p_ot uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'reemplazar_pendientes', true,
    'trabajos', coalesce((
      select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
        'external_trabajo_id', t.id::text,
        'categoria', left(upper(coalesce(t.taller, 'taller') || ' - ' || coalesce(t.sistema_nombre, 'GENERAL')), 80),
        'descripcion', left(concat_ws(' · ', nullif(t.sistema_nombre, ''), nullif(t.elemento_nombre, ''), nullif(t.intervencion_nombre, '')), 255),
        'minutos_estandar', greatest(0, round(coalesce(nullif(t.horas_tempario, 0), nullif(t.horas_estandar, 0), 0.5) * 60)::int),
        'minutos_reales', round(coalesce(nullif(t.horas_registradas, 0), t.horas_estandar, 0) * 60, 2),
        'estado', _sid_estado_trabajo(t.estado, t.anulado),
        'mecanico_nombre', nullif((
          select string_agg(te.nombres, ', ' order by te.codigo)
            from ot_trabajo_tecnicos tt
            join tecnicos te on te.id = tt.tecnico_id
           where tt.trabajo_id = t.id and not tt.anulado
        ), ''),
        'fecha_inicio', _sid_texto_fecha(t.creado_en),
        'fecha_fin', _sid_texto_fecha(t.terminado_en),
        'observaciones', nullif(trim(concat_ws(' | ',
          nullif(t.observacion, ''),
          case when t.estado = 'no_realizado' then 'No realizado: ' || coalesce(t.motivo_no_realizado, '') end
        )), '')
      )) order by t.numero_linea, t.creado_en)
      from ot_trabajos t
      where t.orden_trabajo_id = p_ot
        and (not t.anulado or t.actualizado_en > now() - interval '7 days')
    ), '[]'::jsonb)
  )
$$;

-- Resumen legible de cierre de OT para SID (trabajos realizados, mecánicos, horas y repuestos)
create or replace function _sid_ot_resumen_cierre(p_ot uuid) returns text
language sql stable security definer set search_path = public as $$
  with o as (select numero, horas_parado, fecha_apertura, diagnostico from ordenes_trabajo where id = p_ot),
  tr as (
    select count(*) filter (where estado = 'terminado') as ok_n,
           count(*) filter (where estado = 'no_realizado') as no_n,
           string_agg(concat_ws(' - ', sistema_nombre, intervencion_nombre), '; ' order by numero_linea)
             filter (where estado = 'terminado') as lista_ok
      from ot_trabajos where orden_trabajo_id = p_ot and not anulado
  ),
  rep as (
    select count(*) as rep_n,
           string_agg(a.nombre || ' x' || trim(trailing '.' from trim(trailing '0' from r.cantidad::text)), ', ' order by r.numero_linea) as lista_rep
      from ot_repuestos r join articulos a on a.id = r.articulo_id
     where r.orden_trabajo_id = p_ot and not r.anulado
  ),
  sol as (
    select string_agg(s.descripcion || ': ' || s.estado, '; ' order by s.numero_linea) as lista_sol
      from ot_solicitudes s where s.orden_trabajo_id = p_ot and not s.anulado
  )
  select left(concat_ws(' | ',
    (select numero from o),
    case when coalesce((select ok_n from tr), 0) > 0
         then 'Trabajos (' || (select ok_n from tr) || '): ' || left(coalesce((select lista_ok from tr), ''), 800)
         when nullif((select lista_sol from sol), '') is not null
         then 'Solicitudes: ' || left((select lista_sol from sol), 600) end,
    case when coalesce((select no_n from tr), 0) > 0
         then 'No realizados: ' || (select no_n from tr) end,
    case when nullif(_sid_ot_mecanicos_texto(p_ot), '') is not null
         then 'Técnicos: ' || _sid_ot_mecanicos_texto(p_ot) end,
    case when coalesce((select rep_n from rep), 0) > 0
         then 'Repuestos (' || (select rep_n from rep) || '): ' || left(coalesce((select lista_rep from rep), ''), 350) end
  ), 1500)
$$;

-- Encolar evento deduplicado: si ya existe un evento pendiente de la misma acción para el mismo turno,
-- actualiza su cuerpo en vez de crear filas repetidas (cuida el espacio de la base).
create or replace function _sid_encolar_dedup(p_turno uuid, p_accion text, p_cuerpo jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare v_id bigint;
begin
  select id into v_id from sid_eventos
   where turno_id = p_turno and accion = p_accion and estado = 'pendiente'
   order by id desc limit 1;
  if v_id is not null then
    update sid_eventos set cuerpo = coalesce(p_cuerpo, '{}') where id = v_id;
  else
    perform _sid_encolar(p_turno, p_accion, p_cuerpo);
  end if;
end $$;

-- ===================================================================== 3) Enriquecer triggers de OT, trabajos y técnicos → SID

-- Actualiza tg_sid_ot (reemplaza la versión de 073): ahora envía % avance, mecánicos reales,
-- fecha estimada de entrega, sincroniza trabajos y arma un resumen completo al entregar.
create or replace function tg_sid_ot() returns trigger
language plpgsql security definer set search_path = public as $$
declare v sid_turnos; v_est timestamptz; v_mec text; v_pct int;
begin
  if not exists (select 1 from sid_turnos where orden_trabajo_id = new.id and estado = 'en_ot') then return new; end if;
  begin
    v_est := _sid_ot_fecha_estimada(new.id);
    v_mec := _sid_ot_mecanicos_texto(new.id);
    v_pct := _sid_ot_porcentaje_avance(new.id, new.estado);

    for v in select * from sid_turnos where orden_trabajo_id = new.id and estado = 'en_ot' loop
      if new.anulado and not old.anulado then
        update sid_turnos set estado = 'programado', orden_trabajo_id = null, hora_programada = coalesce(hora_programada, now()),
               observacion = 'La ' || new.numero || ' se anuló: ' || coalesce(new.anulado_motivo, ''), actualizado_en = now()
         where id = v.id;
        perform _sid_encolar(v.id, 'fase', jsonb_build_object(
          'fase_mantenimiento', 'OTRA', 'fase_personalizada', 'OT anulada, por reprogramar',
          'observaciones', 'La ' || new.numero || ' se anuló: ' || coalesce(new.anulado_motivo, ''),
          'responsable_nombre', _sid_responsable()));
      elsif new.estado = 'entregado' and old.estado <> 'entregado' then
        -- Mandar fotografía final de trabajos antes de cerrar el turno en SID
        perform _sid_encolar_dedup(v.id, 'trabajos', _sid_ot_trabajos_payload(new.id));
        update sid_turnos set estado = 'cerrado', actualizado_en = now() where id = v.id;
        perform _sid_encolar(v.id, 'finalizar', jsonb_strip_nulls(jsonb_build_object(
          'tipo_mantenimiento', case new.motivo_ingreso when 'preventivo' then 'PREVENTIVO' when 'rescate' then 'EMERGENCIA' else 'CORRECTIVO' end,
          'descripcion', _sid_ot_resumen_cierre(new.id),
          'observaciones', 'Unidad entregada por el taller (' || new.numero || ')' ||
            case when new.horas_parado is not null then ' · Tiempo en taller: ' || new.horas_parado || ' h' else '' end,
          'responsable_nombre', _sid_responsable())));
      elsif new.estado <> 'entregado' and ((new.estado is distinct from old.estado) or (new.fecha_compromiso is distinct from old.fecha_compromiso)) then
        perform _sid_encolar_dedup(v.id, 'fase', _sid_fase(new.estado) || jsonb_strip_nulls(jsonb_build_object(
          'porcentaje_avance', v_pct,
          'fecha_estimada_entrega', _sid_texto_fecha(v_est),
          'mecanico_nombre', v_mec,
          'observaciones', new.numero || ': ' || new.estado ||
            case when v_est is not null then ' · Entrega est.: ' || to_char(v_est at time zone 'America/Guayaquil', 'DD/MM/YYYY') else '' end,
          'responsable_nombre', _sid_responsable())));
      end if;
    end loop;
  exception when others then
    -- Nunca frenar la operación del taller si fallara el encolado a SID
    perform sid_registrar_error('Aviso OT→SID (' || coalesce(new.numero, '') || '): ' || sqlerrm);
  end;
  return new;
end $$;

drop trigger if exists t8_sid_ot on ordenes_trabajo;
create trigger t8_sid_ot
  after update of estado, anulado, fecha_compromiso on ordenes_trabajo
  for each row execute function tg_sid_ot();

-- Trigger en ot_trabajos: cada alta o cambio de estado/tiempo sincroniza trabajos hacia SID (deduplicado)
create or replace function tg_sid_ot_trabajos() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_ot uuid := coalesce(new.orden_trabajo_id, old.orden_trabajo_id); v sid_turnos; v_payload jsonb;
begin
  if v_ot is null or not exists (select 1 from sid_turnos where orden_trabajo_id = v_ot and estado = 'en_ot') then
    return coalesce(new, old);
  end if;
  begin
    v_payload := _sid_ot_trabajos_payload(v_ot);
    for v in select * from sid_turnos where orden_trabajo_id = v_ot and estado = 'en_ot' loop
      perform _sid_encolar_dedup(v.id, 'trabajos', v_payload);
    end loop;
  exception when others then
    perform sid_registrar_error('Aviso trabajos→SID: ' || sqlerrm);
  end;
  return coalesce(new, old);
end $$;

drop trigger if exists t9_sid_ot_trabajos on ot_trabajos;
create trigger t9_sid_ot_trabajos
  after insert or update of estado, horas_estandar, horas_registradas, anulado, observacion, terminado_en on ot_trabajos
  for each row execute function tg_sid_ot_trabajos();

-- Trigger en ot_trabajo_tecnicos: al asignar/cambiar técnico de un trabajo, actualiza trabajos en SID
create or replace function tg_sid_ot_trabajo_tecnicos() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_ot uuid; v sid_turnos; v_payload jsonb;
begin
  select orden_trabajo_id into v_ot from ot_trabajos where id = coalesce(new.trabajo_id, old.trabajo_id);
  if v_ot is null or not exists (select 1 from sid_turnos where orden_trabajo_id = v_ot and estado = 'en_ot') then
    return coalesce(new, old);
  end if;
  begin
    v_payload := _sid_ot_trabajos_payload(v_ot);
    for v in select * from sid_turnos where orden_trabajo_id = v_ot and estado = 'en_ot' loop
      perform _sid_encolar_dedup(v.id, 'trabajos', v_payload);
    end loop;
  exception when others then
    perform sid_registrar_error('Aviso técnicos→SID: ' || sqlerrm);
  end;
  return coalesce(new, old);
end $$;

drop trigger if exists t9_sid_ot_trabajo_tecnicos on ot_trabajo_tecnicos;
create trigger t9_sid_ot_trabajo_tecnicos
  after insert or update of tecnico_id, porcentaje, anulado on ot_trabajo_tecnicos
  for each row execute function tg_sid_ot_trabajo_tecnicos();

-- ===================================================================== 4) API DE CONSULTA (SOLO LECTURA) PARA SID
-- Helper interno que serializa una OT completa (fase, trabajos, mecánicos, tiempos, parados, historial y cierre)
create or replace function _sid_api_serializar_ot(p_ot uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  with o as (
    select ot.*,
           v.codigo as veh_codigo, v.placa as veh_placa, v.marca as veh_marca, v.modelo as veh_modelo,
           v.propiedad as veh_propiedad, v.estado as veh_estado_taller, v.lectura_actual as veh_km,
           tv.nombre as veh_tipo, tv.prefijo_codigo as veh_prefijo,
           nullif(trim(coalesce(co.nombres, '') || ' ' || coalesce(co.apellidos, '')), '') as chofer_nombre,
           coalesce(nullif(co.telefono_wa, ''), co.telefono) as chofer_telefono,
           uj.nombre_completo as jefe_nombre
      from ordenes_trabajo ot
      left join vehiculos v on v.id = ot.vehiculo_id
      left join tipos_vehiculo tv on tv.id = v.tipo_vehiculo_id
      left join conductores co on co.id = ot.conductor_id
      left join usuarios uj on uj.id = ot.jefe_taller_id
     where ot.id = p_ot
  ),
  pa as (
    select p.id, p.fecha_parada, p.pronostico_inicial, p.pronostico_actual, p.dias_estandar,
           p.responsable, p.observacion, p.repuestos_faltantes, p.taller_externo, p.estado,
           pt.nombre as tipo_dano,
           coalesce((
             select jsonb_agg(jsonb_build_object(
               'fecha', _sid_texto_fecha(ps.fecha_hora), 'texto', ps.texto, 'automatico', ps.automatico
             ) order by ps.fecha_hora desc)
               from (select * from parados_seguimiento s where s.parado_id = p.id order by s.fecha_hora desc limit 5) ps
           ), '[]'::jsonb) as seguimiento
      from parados p
      left join parados_tipos pt on pt.id = p.tipo_id, o
     where not p.anulado
       and (p.orden_trabajo_id = o.id or (o.estado <> 'entregado' and p.vehiculo_id = o.vehiculo_id and p.estado = 'parado'))
     order by (p.orden_trabajo_id = o.id) desc, p.fecha_parada desc
     limit 1
  ),
  tr_rows as (
    select t.id, t.numero_linea, t.taller, t.sistema_nombre, t.elemento_nombre, t.intervencion_nombre,
           t.estado, t.origen, t.horas_estandar, t.horas_tempario, t.horas_registradas,
           t.observacion, t.motivo_no_realizado, t.creado_en, t.terminado_en, t.fecha_programada,
           coalesce((
             select jsonb_agg(jsonb_build_object(
               'codigo', te.codigo, 'nombre', te.nombres, 'especialidad', te.especialidad,
               'porcentaje', tt.porcentaje, 'horas', tt.horas
             ) order by te.codigo)
               from ot_trabajo_tecnicos tt
               join tecnicos te on te.id = tt.tecnico_id
              where tt.trabajo_id = t.id and not tt.anulado
           ), '[]'::jsonb) as tecnicos
      from ot_trabajos t
     where t.orden_trabajo_id = p_ot and not t.anulado
     order by t.numero_linea, t.creado_en
  ),
  tr_stats as (
    select count(*) as total,
           count(*) filter (where estado = 'pendiente') as pendientes,
           count(*) filter (where estado = 'en_proceso') as en_proceso,
           count(*) filter (where estado = 'terminado') as terminados,
           count(*) filter (where estado = 'no_realizado') as no_realizados,
           round(coalesce(sum(coalesce(nullif(horas_tempario, 0), horas_estandar, 0)) filter (where estado <> 'no_realizado'), 0)::numeric, 2) as horas_estandar_total,
           round(coalesce(sum(coalesce(nullif(horas_registradas, 0), horas_estandar, 0)) filter (where estado <> 'no_realizado'), 0)::numeric, 2) as horas_registradas_total,
           round(coalesce(sum(greatest(0, coalesce(nullif(horas_tempario, 0), horas_estandar, 0) - coalesce(nullif(horas_registradas, 0), 0)))
                          filter (where estado in ('pendiente', 'en_proceso')), 0)::numeric, 2) as horas_restantes_estimadas
      from tr_rows
  ),
  mecs as (
    select distinct te.codigo, te.nombres as nombre, te.especialidad
      from ot_trabajos t
      join ot_trabajo_tecnicos tt on tt.trabajo_id = t.id and not tt.anulado
      join tecnicos te on te.id = tt.tecnico_id
     where t.orden_trabajo_id = p_ot and not t.anulado
  )
  select jsonb_build_object(
    'ot_id', o.id,
    'ot_numero', o.numero,
    'estado', o.estado,
    'estado_label', case o.estado
      when 'recepcion'           then 'En Recepción'
      when 'diagnostico'         then 'En Diagnóstico'
      when 'cotizando'           then 'Cotizando'
      when 'esperando_repuestos' then 'Esperando Repuestos'
      when 'en_reparacion'       then 'En Reparación'
      when 'control_calidad'     then 'Control de Calidad'
      when 'listo_entrega'       then 'Listo para Entrega'
      when 'entregado'           then 'Entregado / Cerrado'
      else o.estado end,
    'fase_sid', _sid_fase(o.estado),
    'prioridad', upper(coalesce(o.prioridad, 'MEDIA')),
    'motivo_ingreso', o.motivo_ingreso,
    'inmovilizado', o.inmovilizado,
    'es_parado', exists (select 1 from pa) or coalesce(o.programa = 'unidad_parada', false),
    'locacion', o.locacion,
    'diagnostico', o.diagnostico,
    'falla_reportada', o.falla_reportada,
    'observaciones_recepcion', o.observaciones_recepcion,
    'reaperturas', coalesce(o.reaperturas, 0),
    'vehiculo', jsonb_build_object(
      'codigo', o.veh_codigo, 'placa', o.veh_placa, 'tipo', o.veh_tipo, 'prefijo', o.veh_prefijo,
      'marca', o.veh_marca, 'modelo', o.veh_modelo, 'propiedad', o.veh_propiedad,
      'estado_taller', o.veh_estado_taller, 'kilometraje_ingreso', o.lectura, 'kilometraje_actual', o.veh_km
    ),
    'chofer', jsonb_build_object('nombre', o.chofer_nombre, 'telefono', o.chofer_telefono),
    'jefe_taller', o.jefe_nombre,
    'sid_turno_ids', coalesce((select jsonb_agg(st.sid_id order by st.sid_id) from sid_turnos st where st.orden_trabajo_id = o.id), '[]'::jsonb),
    'fechas', jsonb_build_object(
      'apertura', _sid_texto_fecha(o.fecha_apertura),
      'compromiso', o.fecha_compromiso,
      'entrega_estimada', _sid_texto_fecha(_sid_ot_fecha_estimada(o.id)),
      'cierre', _sid_texto_fecha(o.fecha_cierre),
      'horas_en_taller', coalesce(o.horas_parado, round((extract(epoch from (coalesce(o.fecha_cierre, now()) - o.fecha_apertura)) / 3600)::numeric, 1))
    ),
    'mecanicos', coalesce((select jsonb_agg(jsonb_build_object('codigo', codigo, 'nombre', nombre, 'especialidad', especialidad) order by codigo) from mecs), '[]'::jsonb),
    'mecanico_principal', _sid_ot_mecanicos_texto(o.id),
    'avance', jsonb_build_object(
      'porcentaje', _sid_ot_porcentaje_avance(o.id, o.estado),
      'trabajos_total', (select total from tr_stats),
      'pendientes', (select pendientes from tr_stats),
      'en_proceso', (select en_proceso from tr_stats),
      'terminados', (select terminados from tr_stats),
      'no_realizados', (select no_realizados from tr_stats),
      'horas_estandar_total', (select horas_estandar_total from tr_stats),
      'horas_registradas_total', (select horas_registradas_total from tr_stats),
      'horas_restantes_estimadas', (select horas_restantes_estimadas from tr_stats)
    ),
    'parado', (select to_jsonb(pa) from pa),
    'solicitudes_chofer', coalesce((
      select jsonb_agg(jsonb_build_object(
        'linea', s.numero_linea, 'descripcion', s.descripcion, 'taller', s.taller_sugerido,
        'estado', s.estado, 'motivo', s.motivo
      ) order by s.numero_linea)
        from ot_solicitudes s where s.orden_trabajo_id = o.id and not s.anulado
    ), '[]'::jsonb),
    'hallazgos', coalesce((
      select jsonb_agg(jsonb_build_object(
        'linea', h.numero_linea, 'descripcion', h.descripcion, 'taller', h.taller,
        'estado', h.estado, 'comentario', h.comentario
      ) order by h.numero_linea)
        from ot_hallazgos h where h.orden_trabajo_id = o.id and not h.anulado
    ), '[]'::jsonb),
    'trabajos', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', r.id, 'linea', r.numero_linea, 'taller', r.taller,
        'sistema', r.sistema_nombre, 'elemento', r.elemento_nombre, 'intervencion', r.intervencion_nombre,
        'descripcion', concat_ws(' · ', nullif(r.sistema_nombre, ''), nullif(r.elemento_nombre, ''), nullif(r.intervencion_nombre, '')),
        'estado', r.estado, 'estado_sid', _sid_estado_trabajo(r.estado, false), 'origen', r.origen,
        'horas_estandar', coalesce(nullif(r.horas_tempario, 0), r.horas_estandar, 0),
        'horas_registradas', coalesce(nullif(r.horas_registradas, 0), r.horas_estandar, 0),
        'minutos_estandar', round(coalesce(nullif(r.horas_tempario, 0), r.horas_estandar, 0) * 60)::int,
        'minutos_reales', round(coalesce(nullif(r.horas_registradas, 0), r.horas_estandar, 0) * 60, 2),
        'creado_en', _sid_texto_fecha(r.creado_en),
        'terminado_en', _sid_texto_fecha(r.terminado_en),
        'fecha_programada', r.fecha_programada,
        'observacion', r.observacion,
        'motivo_no_realizado', r.motivo_no_realizado,
        'tecnicos', r.tecnicos
      ) order by r.numero_linea, r.creado_en) from tr_rows r
    ), '[]'::jsonb),
    'imprevistos', coalesce((
      select jsonb_agg(jsonb_build_object(
        'motivo', i.motivo, 'detalle', i.detalle, 'minutos', i.minutos, 'estado', i.estado
      ) order by i.creado_en desc)
        from ot_imprevistos i where i.orden_trabajo_id = o.id and not i.anulado
    ), '[]'::jsonb),
    'terceros', coalesce((
      select jsonb_agg(jsonb_build_object(
        'descripcion', te.descripcion, 'taller', te.taller, 'estado', te.estado,
        'proveedor', coalesce(nullif(pr.nombre_comercial, ''), pr.nombre),
        'fecha_salida', te.fecha_salida, 'fecha_retorno', te.fecha_retorno, 'observacion', te.observacion
      ) order by te.numero_linea)
        from ot_terceros te left join proveedores pr on pr.id = te.proveedor_id
       where te.orden_trabajo_id = o.id and not te.anulado
    ), '[]'::jsonb),
    'repuestos', coalesce((
      select jsonb_agg(jsonb_build_object(
        'codigo', a.codigo, 'nombre', a.nombre, 'cantidad', rp.cantidad, 'taller', rp.taller
      ) order by rp.numero_linea)
        from ot_repuestos rp join articulos a on a.id = rp.articulo_id
       where rp.orden_trabajo_id = o.id and not rp.anulado
    ), '[]'::jsonb),
    'control_calidad', coalesce((
      select jsonb_agg(jsonb_build_object(
        'taller', qc.taller, 'resultado', qc.resultado, 'observacion', qc.observacion, 'fecha', _sid_texto_fecha(qc.creado_en)
      ) order by qc.creado_en desc)
        from ot_control_calidad qc where qc.orden_trabajo_id = o.id and not qc.anulado
    ), '[]'::jsonb),
    'acta_entrega', (
      select jsonb_build_object(
        'fecha', _sid_texto_fecha(ae.fecha_hora), 'km_salida', ae.km_salida,
        'combustible', ae.combustible, 'recibe_nombre', ae.recibe_nombre, 'observaciones', ae.observaciones
      )
        from ot_actas_entrega ae where ae.orden_trabajo_id = o.id and not ae.anulado
       order by ae.fecha_hora desc limit 1
    ),
    'historial_fases', coalesce((
      select jsonb_agg(jsonb_build_object(
        'estado_anterior', h.estado_anterior, 'estado_nuevo', h.estado_nuevo,
        'fecha', _sid_texto_fecha(h.fecha_hora),
        'responsable', coalesce(u.nombre_completo, 'Sistema'),
        'comentario', h.comentario
      ) order by h.fecha_hora desc, h.id desc)
        from historial_estados_ot h left join usuarios u on u.id = h.usuario_id
       where h.orden_trabajo_id = o.id
    ), '[]'::jsonb),
    'resumen_cierre', case when o.estado = 'entregado' then _sid_ot_resumen_cierre(o.id) else null end
  )
  from o
$$;

-- 4.1) Resumen general de la flota en Taller (OTs abiertas, turnos SID y OTs entregadas recientes)
create or replace function sid_api_resumen_flota(
  p_codigo text default null,
  p_estado text default null,
  p_dias_cerradas integer default 7
) returns jsonb
language sql stable security definer set search_path = public as $$
  with filtro as (
    select nullif(upper(trim(coalesce(p_codigo, ''))), '') as q_cod,
           nullif(lower(trim(coalesce(p_estado, ''))), '') as q_est,
           greatest(0, least(coalesce(p_dias_cerradas, 7), 60)) as dias
  ),
  abiertas as (
    select o.id, o.estado, o.fecha_apertura, o.inmovilizado,
           case lower(coalesce(o.prioridad, 'media')) when 'alta' then 1 when 'media' then 2 else 3 end as prio_ord
      from ordenes_trabajo o
      left join vehiculos v on v.id = o.vehiculo_id, filtro f
     where not o.anulado
       and o.vehiculo_id is not null
       and o.estado <> 'entregado'
       and (f.q_cod is null or upper(coalesce(v.codigo, '')) like '%' || f.q_cod || '%'
                            or upper(replace(coalesce(v.placa, ''), '-', '')) like '%' || replace(f.q_cod, '-', '') || '%'
                            or upper(o.numero) like '%' || f.q_cod || '%')
       and (f.q_est is null or o.estado = f.q_est)
     order by o.inmovilizado desc, prio_ord asc, o.fecha_apertura asc
     limit 150
  ),
  cerradas as (
    select o.id, o.fecha_cierre
      from ordenes_trabajo o
      left join vehiculos v on v.id = o.vehiculo_id, filtro f
     where not o.anulado
       and o.vehiculo_id is not null
       and o.estado = 'entregado'
       and f.dias > 0
       and o.fecha_cierre >= now() - make_interval(days => f.dias)
       and (f.q_cod is null or upper(coalesce(v.codigo, '')) like '%' || f.q_cod || '%'
                            or upper(replace(coalesce(v.placa, ''), '-', '')) like '%' || replace(f.q_cod, '-', '') || '%'
                            or upper(o.numero) like '%' || f.q_cod || '%')
     order by o.fecha_cierre desc
     limit 50
  ),
  turnos_q as (
    select t.id, t.sid_id, t.origen, t.origen_texto, t.prioridad, t.motivo, t.fecha_solicitud,
           t.movil_codigo, t.movil_placa, t.chofer_nombre, t.chofer_telefono, t.solicitante,
           t.fallas, t.estado, t.estado_sid, t.hora_programada, t.turno, t.programado_en,
           t.observacion, t.rechazo_motivo, t.reagendado_veces, t.reagendado_en, t.hora_anterior,
           t.orden_trabajo_id, o.numero as ot_numero, o.estado as ot_estado, t.actualizado_en,
           case t.estado when 'nuevo' then 1 when 'programado' then 2 when 'en_ot' then 3 when 'rechazado' then 4 else 5 end as ord_est,
           coalesce(t.hora_programada, t.fecha_solicitud) as ord_fecha
      from sid_turnos t
      left join ordenes_trabajo o on o.id = t.orden_trabajo_id, filtro f
     where (t.estado in ('nuevo', 'programado', 'en_ot')
            or coalesce(t.actualizado_en, t.recibido_en) >= now() - interval '10 days')
       and (f.q_cod is null or upper(coalesce(t.movil_codigo, '')) like '%' || f.q_cod || '%'
                            or upper(replace(coalesce(t.movil_placa, ''), '-', '')) like '%' || replace(f.q_cod, '-', '') || '%')
     order by ord_est asc, ord_fecha asc
     limit 150
  )
  select jsonb_build_object(
    'status', 'ok',
    'generado_en', _sid_texto_fecha(now()),
    'contadores', jsonb_build_object(
      'en_taller', (select count(*) from ordenes_trabajo where not anulado and vehiculo_id is not null and estado <> 'entregado'),
      'recepcion', (select count(*) from ordenes_trabajo where not anulado and vehiculo_id is not null and estado = 'recepcion'),
      'diagnostico', (select count(*) from ordenes_trabajo where not anulado and vehiculo_id is not null and estado = 'diagnostico'),
      'cotizando', (select count(*) from ordenes_trabajo where not anulado and vehiculo_id is not null and estado = 'cotizando'),
      'esperando_repuestos', (select count(*) from ordenes_trabajo where not anulado and vehiculo_id is not null and estado = 'esperando_repuestos'),
      'en_reparacion', (select count(*) from ordenes_trabajo where not anulado and vehiculo_id is not null and estado = 'en_reparacion'),
      'control_calidad', (select count(*) from ordenes_trabajo where not anulado and vehiculo_id is not null and estado = 'control_calidad'),
      'listo_entrega', (select count(*) from ordenes_trabajo where not anulado and vehiculo_id is not null and estado = 'listo_entrega'),
      'paradas', (select count(*) from parados where not anulado and estado = 'parado'),
      'turnos_nuevos', (select count(*) from sid_turnos where estado = 'nuevo'),
      'turnos_programados', (select count(*) from sid_turnos where estado = 'programado'),
      'turnos_en_ot', (select count(*) from sid_turnos where estado = 'en_ot'),
      'turnos_rechazados_7d', (select count(*) from sid_turnos where estado = 'rechazado' and coalesce(actualizado_en, recibido_en) >= now() - interval '7 days'),
      'entregadas_periodo', (select count(*) from cerradas)
    ),
    'ordenes_activas', coalesce((select jsonb_agg(_sid_api_serializar_ot(id) order by inmovilizado desc, prio_ord asc, fecha_apertura asc) from abiertas), '[]'::jsonb),
    'turnos', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', id, 'sid_id', sid_id, 'origen', origen, 'origen_texto', origen_texto,
        'prioridad', upper(coalesce(prioridad, 'MEDIA')), 'motivo', motivo, 'fallas', fallas,
        'fecha_solicitud', _sid_texto_fecha(fecha_solicitud),
        'movil_codigo', movil_codigo, 'movil_placa', movil_placa,
        'chofer_nombre', chofer_nombre, 'chofer_telefono', chofer_telefono, 'solicitante', solicitante,
        'estado', estado, 'estado_sid', estado_sid, 'turno', turno,
        'hora_programada', _sid_texto_fecha(hora_programada),
        'programado_en', _sid_texto_fecha(programado_en),
        'reagendado_veces', coalesce(reagendado_veces, 0),
        'hora_anterior', _sid_texto_fecha(hora_anterior),
        'observacion', observacion, 'rechazo_motivo', rechazo_motivo,
        'ot_id', orden_trabajo_id, 'ot_numero', ot_numero, 'ot_estado', ot_estado
      ) order by ord_est asc, ord_fecha asc) from turnos_q
    ), '[]'::jsonb),
    'ordenes_cerradas_recientes', coalesce((select jsonb_agg(_sid_api_serializar_ot(id) order by fecha_cierre desc) from cerradas), '[]'::jsonb)
  )
$$;

-- 4.2) Detalle completo de una unidad específica (por código DP050, 50 o placa)
create or replace function sid_api_detalle_vehiculo(p_identificador text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_raw text := upper(trim(coalesce(p_identificador, '')));
        v_clean text := replace(replace(v_raw, '-', ''), ' ', '');
        v_veh vehiculos;
        v_ot_activa uuid;
begin
  if v_raw = '' then
    return jsonb_build_object('status', 'error', 'error', 'Indique código o placa del vehículo.');
  end if;

  select * into v_veh from vehiculos
   where upper(codigo) = v_raw
      or upper(replace(replace(coalesce(placa, ''), '-', ''), ' ', '')) = v_clean
      or (v_raw ~ '^\d+$' and upper(codigo) in ('DP' || lpad(v_raw, 3, '0'), 'DP' || v_raw))
   limit 1;

  if v_veh.id is null then
    return jsonb_build_object('status', 'error', 'error', 'Vehículo "' || p_identificador || '" no encontrado en Taller.');
  end if;

  select id into v_ot_activa from ordenes_trabajo
   where vehiculo_id = v_veh.id and not anulado and estado <> 'entregado'
   order by fecha_apertura desc limit 1;

  return jsonb_build_object(
    'status', 'ok',
    'generado_en', _sid_texto_fecha(now()),
    'vehiculo', jsonb_build_object(
      'id', v_veh.id, 'codigo', v_veh.codigo, 'placa', v_veh.placa,
      'marca', v_veh.marca, 'modelo', v_veh.modelo, 'anio', v_veh.anio,
      'estado_taller', v_veh.estado, 'estado_flota', v_veh.estado_flota,
      'estado_flota_label', v_veh.estado_flota_label,
      'kilometraje_actual', v_veh.lectura_actual,
      'en_taller', (v_ot_activa is not null)
    ),
    'orden_activa', case when v_ot_activa is not null then _sid_api_serializar_ot(v_ot_activa) else null end,
    'turnos', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', t.id, 'sid_id', t.sid_id, 'origen', t.origen, 'prioridad', upper(coalesce(t.prioridad, 'MEDIA')),
        'motivo', t.motivo, 'fallas', t.fallas, 'estado', t.estado,
        'fecha_solicitud', _sid_texto_fecha(t.fecha_solicitud),
        'hora_programada', _sid_texto_fecha(t.hora_programada), 'turno', t.turno,
        'reagendado_veces', coalesce(t.reagendado_veces, 0),
        'observacion', t.observacion, 'rechazo_motivo', t.rechazo_motivo,
        'ot_numero', o.numero, 'ot_estado', o.estado
      ) order by t.fecha_solicitud desc)
        from (select * from sid_turnos st where st.vehiculo_id = v_veh.id or upper(st.movil_codigo) = upper(v_veh.codigo) order by st.fecha_solicitud desc limit 10) t
        left join ordenes_trabajo o on o.id = t.orden_trabajo_id
    ), '[]'::jsonb),
    'ultimas_ordenes_entregadas', coalesce((
      select jsonb_agg(_sid_api_serializar_ot(x.id) order by x.fecha_cierre desc)
        from (select id, fecha_cierre from ordenes_trabajo where vehiculo_id = v_veh.id and not anulado and estado = 'entregado' order by fecha_cierre desc limit 5) x
    ), '[]'::jsonb)
  );
end $$;

-- 4.3) Consulta específica de turnos recibidos por Taller
create or replace function sid_api_turnos(
  p_estado text default null,
  p_dias integer default 15
) returns jsonb
language sql stable security definer set search_path = public as $$
  with filtro as (
    select nullif(lower(trim(coalesce(p_estado, ''))), '') as q_est,
           greatest(1, least(coalesce(p_dias, 15), 90)) as dias
  ),
  filas as (
    select t.id, t.sid_id, t.origen, t.origen_texto, upper(coalesce(t.prioridad, 'MEDIA')) as prioridad, t.motivo, t.fallas,
           _sid_texto_fecha(t.fecha_solicitud) as fecha_solicitud, t.movil_codigo, t.movil_placa, t.chofer_nombre, t.chofer_telefono,
           t.solicitante, t.estado, t.estado_sid, _sid_texto_fecha(t.hora_programada) as hora_programada, t.turno,
           _sid_texto_fecha(t.programado_en) as programado_en,
           coalesce(t.reagendado_veces, 0) as reagendado_veces, _sid_texto_fecha(t.reagendado_en) as reagendado_en,
           _sid_texto_fecha(t.hora_anterior) as hora_anterior, t.observacion, t.rechazo_motivo,
           t.orden_trabajo_id, o.numero as ot_numero, o.estado as ot_estado,
           case when o.id is not null then _sid_ot_porcentaje_avance(o.id, o.estado) else null end as ot_porcentaje,
           case when o.id is not null then _sid_ot_mecanicos_texto(o.id) else null end as ot_mecanicos,
           case when o.id is not null then _sid_texto_fecha(_sid_ot_fecha_estimada(o.id)) else null end as ot_entrega_estimada
      from sid_turnos t
      left join ordenes_trabajo o on o.id = t.orden_trabajo_id, filtro f
     where (t.estado in ('nuevo', 'programado', 'en_ot')
            or coalesce(t.actualizado_en, t.recibido_en) >= now() - make_interval(days => f.dias))
       and (f.q_est is null or t.estado = f.q_est)
     order by coalesce(t.hora_programada, t.fecha_solicitud) desc
     limit 200
  )
  select jsonb_build_object(
    'status', 'ok',
    'generado_en', _sid_texto_fecha(now()),
    'total', (select count(*) from filas),
    'turnos', coalesce((select jsonb_agg(to_jsonb(filas) order by coalesce(hora_programada, fecha_solicitud) desc) from filas), '[]'::jsonb)
  )
$$;

-- Permisos estrictos: las funciones internas y las de consulta API solo las llama service_role (Cloudflare)
revoke all on function
  _sid_ot_mecanicos_texto(uuid),
  _sid_ot_fecha_estimada(uuid),
  _sid_ot_porcentaje_avance(uuid, text),
  _sid_estado_trabajo(text, boolean),
  _sid_ot_trabajos_payload(uuid),
  _sid_ot_resumen_cierre(uuid),
  _sid_encolar_dedup(uuid, text, jsonb),
  _sid_api_serializar_ot(uuid),
  sid_api_resumen_flota(text, text, integer),
  sid_api_detalle_vehiculo(text),
  sid_api_turnos(text, integer)
  from public, anon, authenticated;

grant execute on function
  sid_api_resumen_flota(text, text, integer),
  sid_api_detalle_vehiculo(text),
  sid_api_turnos(text, integer)
  to service_role;

notify pgrst, 'reload schema';
select 'Listo 127: API de consulta para SID (/api/sid_consulta) y envío completo de trabajos, mecánicos y tiempos.' as resultado;
