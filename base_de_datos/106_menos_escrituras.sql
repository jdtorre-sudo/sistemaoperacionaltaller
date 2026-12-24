-- =====================================================================================
-- 106 · Menos trabajo para la base (sincronizaciones automáticas)
-- Exige: 105.
-- Problema: la sincronización automática de la flota (cada 4-5 minutos de 6:00 a 22:00) volvía a
-- escribir TODAS las unidades (dos veces) y TODOS los choferes aunque nada hubiera cambiado:
-- unas 750 filas cada vez, cientos de miles al día. Eso gastaba el presupuesto de disco de Supabase
-- y ponía lento todo el sistema. Además recalculaba las alertas de actas en cada pasada, y la regla
-- de "días sin chofer" de la cuadrilla corría cada minuto por cada pantalla de SID abierta.
-- Ahora: (1) solo se escribe la unidad o el chofer que cambió; (2) las alertas de actas se
-- recalculan como máximo cada 15 minutos (el botón "Revisar ahora" de Actas sigue al instante);
-- (3) la regla de la cuadrilla, cuando la llama el servidor automático, corre como máximo cada 10 minutos.
-- No cambia datos ni resultados. Se puede ejecutar más de una vez.
-- =====================================================================================

-- Reloj de tareas automáticas: recuerda cuándo corrió cada una por última vez.
-- (Tabla interna sin bitácora a propósito: registrarlo en la bitácora sería justamente más escritura.)
create table if not exists tareas_reloj (
  tarea  text primary key,
  ultima timestamptz not null
);
alter table tareas_reloj enable row level security;
drop trigger if exists t0_sin_borrar on tareas_reloj;
create trigger t0_sin_borrar before delete on tareas_reloj for each row execute function tg_prohibir_borrado();

-- ¿Toca correr la tarea? Devuelve true (y anota la hora) si pasó el intervalo desde la última vez.
create or replace function _toca_tarea(p_tarea text, p_cada interval) returns boolean
language plpgsql security definer set search_path = public as $$
declare v boolean;
begin
  insert into tareas_reloj (tarea, ultima) values (p_tarea, now())
  on conflict (tarea) do update set ultima = now() where tareas_reloj.ultima < now() - p_cada
  returning true into v;
  return coalesce(v, false);
end $$;
revoke execute on function _toca_tarea(text, interval) from public, anon, authenticated;

-- Sincronización de flota: igual que antes, pero sin reescribir lo que no cambió
CREATE OR REPLACE FUNCTION public.sincronizar_flota(p jsonb, p_origen text DEFAULT 'automatica'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare u jsonb; ch jsonb; v vehiculos; antes vehiculos; c conductores; v_tipo uuid; v_pref text; v_km numeric; v_cod text; v_placa text;
        n_tot int := 0; n_new int := 0; n_upd int := 0; n_km int := 0; n_ch_new int := 0; n_ch_cambio int := 0;
        v_vistos uuid[] := '{}'; v_nuevas text[] := '{}'; v_cambio_ch text[] := '{}'; v_no_vinieron text[]; v_palabras text[]; v_cond uuid; r jsonb;
begin
  -- Solo la tarea automática (conexión directa a la base) o el maestro
  if usuario_actual() is not null and not es_maestro() then raise exception 'La sincronización de la flota la hace la tarea automática o el maestro.'; end if;
  if jsonb_typeof(p->'unidades') is distinct from 'array' then raise exception 'La respuesta no trae la lista de unidades.'; end if;
  if jsonb_array_length(p->'unidades') = 0 then raise exception 'La respuesta vino sin unidades: no se sincroniza (por seguridad).'; end if;
  for u in select * from jsonb_array_elements(p->'unidades') loop
    v_cod := upper(trim(u->>'codigo')); v_placa := nullif(upper(trim(u->>'placa')), '');
    continue when coalesce(v_cod, '') = '';
    n_tot := n_tot + 1;
    v_km := nullif(_num(u->>'kilometraje_actual'), 0);
    v_pref := substring(v_cod from '^[A-Z]+');
    select id into v_tipo from tipos_vehiculo where prefijo_codigo = v_pref order by nombre limit 1;
    -- Chofer: por cédula
    v_cond := null; ch := u->'chofer';
    if coalesce((u->>'tiene_chofer')::boolean, false) and length(coalesce(trim(ch->>'cedula'), '')) >= 10 then
      select * into c from conductores where cedula = trim(ch->>'cedula');
      if c.id is null then
        v_palabras := regexp_split_to_array(upper(trim(ch->>'nombre')), '\s+');
        insert into conductores (cedula, apellidos, nombres, telefono, telefono_wa, externo_id, activo, sincronizado_en)
        values (trim(ch->>'cedula'),
                array_to_string(v_palabras[1:least(2, greatest(array_length(v_palabras, 1) - 1, 1))], ' '),
                coalesce(nullif(array_to_string(v_palabras[least(2, greatest(array_length(v_palabras, 1) - 1, 1)) + 1:], ' '), ''), array_to_string(v_palabras, ' ')),
                nullif(trim(ch->>'celular'), ''), nullif(trim(ch->>'telefono_wa'), ''), nullif(ch->>'id', '')::int, true, now())
        returning * into c;
        n_ch_new := n_ch_new + 1;
      else
        update conductores set telefono = coalesce(nullif(trim(ch->>'celular'), ''), telefono), telefono_wa = coalesce(nullif(trim(ch->>'telefono_wa'), ''), telefono_wa),
               externo_id = coalesce(nullif(ch->>'id', '')::int, externo_id), activo = true, sincronizado_en = now()
         where id = c.id and (telefono, telefono_wa, externo_id, activo) is distinct from (coalesce(nullif(trim(ch->>'celular'), ''), telefono), coalesce(nullif(trim(ch->>'telefono_wa'), ''), telefono_wa), coalesce(nullif(ch->>'id', '')::int, externo_id), true) returning * into c;
        -- 106: si no cambió nada no se escribe; se vuelve a leer el chofer
        if c.id is null then select * into c from conductores where cedula = trim(ch->>'cedula'); end if;
      end if;
      v_cond := c.id;
    end if;
    -- Unidad: por id externo, código o placa
    select * into antes from vehiculos where externo_id = nullif(u->>'id', '')::int;
    if antes.id is null then select * into antes from vehiculos where upper(codigo) = v_cod; end if;
    if antes.id is null and v_placa is not null then select * into antes from vehiculos where upper(placa) = v_placa; end if;
    if antes.id is null then
      if v_tipo is null then raise exception 'La unidad % tiene un prefijo (%) que no está en Maestros → Tipos de vehículo.', v_cod, v_pref; end if;
      insert into vehiculos (codigo, placa, tipo_vehiculo_id, marca, modelo, anio, numero_chasis, numero_motor, color, lectura_actual, lectura_actual_fecha,
                             tonelaje, capacidad_bines, conductor_asignado_id, externo_id, estado, propiedad)
      values (v_cod, v_placa, v_tipo, nullif(trim(u->>'marca'), ''), nullif(trim(u->>'modelo'), ''), nullif(u->>'anio', '')::int,
              nullif(trim(u->>'chasis'), ''), nullif(trim(u->>'motor'), ''), nullif(trim(u->>'color'), ''), coalesce(v_km, 0), case when v_km is not null then now() end,
              nullif(_num(u->>'tonelaje'), 0), nullif(u->>'capacidad_bines', '')::int, v_cond, nullif(u->>'id', '')::int, 'activo', 'propio')
      returning * into v;
      n_new := n_new + 1; v_nuevas := v_nuevas || v_cod;
    else
      update vehiculos set
        externo_id = coalesce(nullif(u->>'id', '')::int, externo_id),
        placa = case when v_placa is not null and not exists (select 1 from vehiculos x where upper(x.placa) = v_placa and x.id <> antes.id) then v_placa else placa end,
        marca = coalesce(nullif(trim(u->>'marca'), ''), marca), modelo = coalesce(nullif(trim(u->>'modelo'), ''), modelo),
        anio = coalesce(nullif(u->>'anio', '')::int, anio), numero_chasis = coalesce(nullif(trim(u->>'chasis'), ''), numero_chasis),
        numero_motor = coalesce(nullif(trim(u->>'motor'), ''), numero_motor), color = coalesce(nullif(trim(u->>'color'), ''), color),
        tonelaje = coalesce(nullif(_num(u->>'tonelaje'), 0), tonelaje), capacidad_bines = coalesce(nullif(u->>'capacidad_bines', '')::int, capacidad_bines),
        -- el km solo sube (nunca se baja lo que registró el taller)
        lectura_actual = case when v_km > coalesce(lectura_actual, 0) then v_km else lectura_actual end,
        lectura_actual_fecha = case when v_km > coalesce(lectura_actual, 0) then now() else lectura_actual_fecha end,
        conductor_asignado_id = case when v_cond is distinct from antes.conductor_flota_id then v_cond else antes.conductor_asignado_id end,
        conductor_flota_id = v_cond
       where id = antes.id and (externo_id, placa, marca, modelo, anio, numero_chasis, numero_motor, color, tonelaje, capacidad_bines, lectura_actual, lectura_actual_fecha, conductor_asignado_id, conductor_flota_id) is distinct from (coalesce(nullif(u->>'id', '')::int, externo_id), case when v_placa is not null and not exists (select 1 from vehiculos x where upper(x.placa) = v_placa and x.id <> antes.id) then v_placa else placa end, coalesce(nullif(trim(u->>'marca'), ''), marca), coalesce(nullif(trim(u->>'modelo'), ''), modelo), coalesce(nullif(u->>'anio', '')::int, anio), coalesce(nullif(trim(u->>'chasis'), ''), numero_chasis), coalesce(nullif(trim(u->>'motor'), ''), numero_motor), coalesce(nullif(trim(u->>'color'), ''), color), coalesce(nullif(_num(u->>'tonelaje'), 0), tonelaje), coalesce(nullif(u->>'capacidad_bines', '')::int, capacidad_bines), case when v_km > coalesce(lectura_actual, 0) then v_km else lectura_actual end, case when v_km > coalesce(lectura_actual, 0) then now() else lectura_actual_fecha end, case when v_cond is distinct from antes.conductor_flota_id then v_cond else antes.conductor_asignado_id end, v_cond) returning * into v;
      -- 106: sin cambios no se escribe nada (antes se reescribían todas las unidades cada pocos minutos)
      if v.id is null then v := antes; end if;
      if v.lectura_actual is distinct from antes.lectura_actual then n_km := n_km + 1; end if;
      if v.conductor_asignado_id is distinct from antes.conductor_asignado_id then n_ch_cambio := n_ch_cambio + 1; v_cambio_ch := v_cambio_ch || v_cod; end if;
      if (v.placa, v.marca, v.modelo, v.anio, v.numero_chasis, v.numero_motor, v.color, v.tonelaje, v.capacidad_bines, v.lectura_actual, v.conductor_asignado_id)
         is distinct from (antes.placa, antes.marca, antes.modelo, antes.anio, antes.numero_chasis, antes.numero_motor, antes.color, antes.tonelaje, antes.capacidad_bines, antes.lectura_actual, antes.conductor_asignado_id) then
        n_upd := n_upd + 1;
      end if;
    end if;
    -- Información del sistema de flota (no cambia el estado del taller)
    update vehiculos set estado_flota = nullif(u->>'estado_flota', ''), estado_flota_label = nullif(u->>'estado_flota_label', ''),
           observaciones_flota = nullif(trim(u->>'observaciones_flota'), ''), es_fga = (u->>'es_fga')::boolean, tiene_rastreo = (u->>'tiene_rastreo')::boolean,
           asignado_logistica = (u->>'asignado_a_logistica')::boolean, tipo_combustible = nullif(u->>'tipo_combustible', ''),
           turno_hoy = case when jsonb_typeof(u->'turno_hoy') = 'object' then u->'turno_hoy' end, sincronizado_en = now()
     where id = v.id and (estado_flota, estado_flota_label, observaciones_flota, es_fga, tiene_rastreo, asignado_logistica, tipo_combustible, turno_hoy) is distinct from (nullif(u->>'estado_flota', ''), nullif(u->>'estado_flota_label', ''), nullif(trim(u->>'observaciones_flota'), ''), (u->>'es_fga')::boolean, (u->>'tiene_rastreo')::boolean, (u->>'asignado_a_logistica')::boolean, nullif(u->>'tipo_combustible', ''), case when jsonb_typeof(u->'turno_hoy') = 'object' then u->'turno_hoy' end);
    v_vistos := v_vistos || v.id;
  end loop;
  -- Unidades del taller que el sistema de flota ya no trae (solo se informa; nada se borra)
  select coalesce(array_agg(codigo order by codigo), '{}') into v_no_vinieron from vehiculos
   where externo_id is not null and id <> all(v_vistos) and estado not in ('venta');
  r := jsonb_build_object('total', n_tot, 'nuevas', n_new, 'actualizadas', n_upd, 'km_actualizados', n_km, 'choferes_nuevos', n_ch_new,
                          'cambios_chofer', n_ch_cambio, 'no_vinieron', coalesce(array_length(v_no_vinieron, 1), 0));
  insert into flota_sincronizaciones (origen, total, nuevas, actualizadas, km_actualizados, choferes_nuevos, cambios_chofer, no_vinieron, detalle)
  values (case when p_origen in ('archivo', 'pc') then p_origen else 'automatica' end, n_tot, n_new, n_upd, n_km, n_ch_new, n_ch_cambio, coalesce(array_length(v_no_vinieron, 1), 0),
          jsonb_build_object('nuevas', to_jsonb(v_nuevas), 'cambio_chofer', to_jsonb(v_cambio_ch), 'no_vinieron', to_jsonb(v_no_vinieron),
                             'fecha_consulta', p->>'fecha_consulta', 'resumen', p->'resumen'));
  -- 106: las alertas de actas se recalculan como máximo cada 15 minutos (el botón "Revisar ahora" sigue igual)
  if _toca_tarea('alertas_actas', interval '15 minutes') then perform revisar_alertas_actas(); end if;
  return r;
end $function$

;

-- Regla de la cuadrilla (días sin chofer): la automática como máximo cada 10 minutos
CREATE OR REPLACE FUNCTION public.cuadrilla_aplicar_regla_dias()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare d numeric := parametro_num('cuadrilla_dias_sin_chofer', 4); n int := 0; x record; v_tipo parados_tipos; v_hoy date := (now() at time zone 'America/Guayaquil')::date; v_par uuid;
begin
  -- 106: la llamada automática (servidor de SID, cada minuto por cada pantalla abierta) corre como máximo
  -- cada 10 minutos; cuando la pide una persona (tablero de camiones, al cambiar la regla) corre al instante
  if usuario_actual() is null and not _toca_tarea('cuadrilla_regla_dias', interval '10 minutes') then return 0; end if;
  if coalesce(d, 0) <= 0 then return 0; end if;
  select * into v_tipo from parados_tipos where nombre = 'MISCELÁNEA';
  if v_tipo.id is null then select * into v_tipo from parados_tipos where nombre ilike 'MISCEL%' limit 1; end if;
  if v_tipo.id is null then return 0; end if;
  for x in
    select ve.id, ve.codigo, r.fecha_hora
      from vehiculos ve
      join lateral (select * from cuadrilla_revisiones c where c.vehiculo_id = ve.id and not c.anulado order by c.fecha_hora desc limit 1) r on true
     where ve.propiedad = 'propio' and ve.conductor_asignado_id is null and ve.estado in ('activo','disponible') and not _es_montacargas(ve.id) and not ve.fuera_cuadrilla
       and r.resultado in ('lista','observaciones')
       and v_hoy - (r.fecha_hora at time zone 'America/Guayaquil')::date > d
       and coalesce(ve.conductor_cambio_en, '-infinity'::timestamptz) <= r.fecha_hora
       and not exists (select 1 from ordenes_trabajo o where o.vehiculo_id = ve.id and not o.anulado and (o.estado <> 'entregado' or o.fecha_cierre > r.fecha_hora))
       and not exists (select 1 from parados p where p.vehiculo_id = ve.id and not p.anulado and (p.estado = 'parado' or p.creado_en > r.fecha_hora))
     for update of ve skip locked
  loop
    insert into parados (vehiculo_id, tipo_id, categoria, turno, fecha_parada, dias_estandar, observacion, origen)
    values (x.id, v_tipo.id, 'SIN CHOFER', 'dia', v_hoy, v_tipo.dias_estandar,
            'Revisada por la cuadrilla el ' || to_char(x.fecha_hora at time zone 'America/Guayaquil', 'DD/MM/YYYY') || ' y sin chofer en ' || d::int || ' días: vuelve a revisión de la cuadrilla.', 'sin_chofer')
    returning id into v_par;
    update vehiculos set estado = 'parado', estado_desde = v_hoy where id = x.id;
    insert into parados_seguimiento (parado_id, texto, automatico) values (v_par, 'Entra sola a parados: pasaron ' || d::int || ' días desde la revisión de la cuadrilla y no tiene chofer.', true);
    n := n + 1;
  end loop;
  return n;
end $function$

;

notify pgrst, 'reload schema';
select 'Listo 106: sincronizaciones sin reescribir lo que no cambió' as resultado;
