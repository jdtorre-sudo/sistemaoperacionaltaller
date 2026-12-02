-- =====================================================================
-- 041 · Sincronización con el sistema de flota de la empresa (API "flota/unidades").
-- Una tarea automática de GitHub lee la API cada hora y llama a sincronizar_flota() con la respuesta.
-- El sistema de flota MANDA en: código, placa, datos del vehículo, kilometraje, chofer asignado y su teléfono.
-- El taller MANDA en: si la unidad está en taller o parada (estado). El "estado de flota" de ellos se guarda como información.
-- Nada se borra: una unidad que deja de venir solo se informa. (Después de 040.) Se puede correr más de una vez.
-- =====================================================================

alter table vehiculos add column if not exists externo_id integer;
alter table vehiculos add column if not exists estado_flota text;
alter table vehiculos add column if not exists estado_flota_label text;
alter table vehiculos add column if not exists observaciones_flota text;
alter table vehiculos add column if not exists es_fga boolean;
alter table vehiculos add column if not exists tiene_rastreo boolean;
alter table vehiculos add column if not exists asignado_logistica boolean;
alter table vehiculos add column if not exists tipo_combustible text;
alter table vehiculos add column if not exists turno_hoy jsonb;
alter table vehiculos add column if not exists sincronizado_en timestamptz;
create unique index if not exists vehiculos_externo on vehiculos (externo_id) where externo_id is not null;
comment on column vehiculos.externo_id is 'Id de la unidad en el sistema de flota de la empresa (sincronización).';
comment on column vehiculos.estado_flota_label is 'Estado según el sistema de flota (CHOFER LIBRE, EN CAMARONERA, TALLER PARADO…). Informativo: el estado del taller es "estado".';
comment on column vehiculos.turno_hoy is 'Asignación del día según el sistema de flota (cliente, camaronera, destino, bines).';

alter table conductores add column if not exists externo_id integer;
alter table conductores add column if not exists telefono_wa text;
alter table conductores add column if not exists sincronizado_en timestamptz;
comment on column conductores.telefono_wa is 'Número para WhatsApp con código de país (ej. 5939…), del sistema de flota.';

create table if not exists flota_sincronizaciones (
  id                  uuid primary key default gen_random_uuid(),
  origen              text not null check (origen in ('automatica','archivo')),
  total               integer not null default 0,
  nuevas              integer not null default 0,
  actualizadas        integer not null default 0,
  km_actualizados     integer not null default 0,
  choferes_nuevos     integer not null default 0,
  cambios_chofer      integer not null default 0,
  no_vinieron         integer not null default 0,
  detalle             jsonb not null default '{}',
  creado_en           timestamptz not null default now(),
  creado_por          uuid references usuarios(id),
  actualizado_en      timestamptz,
  actualizado_por     uuid references usuarios(id)
);
comment on table flota_sincronizaciones is 'Bitácora de cada sincronización con el sistema de flota: cuántas unidades llegaron, nuevas, cambios de km y de chofer.';
do $$ begin perform aplicar_reglas_comunes(); end $$;
alter table flota_sincronizaciones enable row level security;
drop policy if exists leer on flota_sincronizaciones;
create policy leer on flota_sincronizaciones for select to authenticated using ((select es_jefe()));
grant select on flota_sincronizaciones to authenticated;
revoke insert, update, delete on flota_sincronizaciones from authenticated;

-- p = la respuesta completa de la API ({ status, resumen, unidades: [...] }). p_origen: 'automatica' | 'archivo'.
create or replace function sincronizar_flota(p jsonb, p_origen text default 'automatica') returns jsonb
language plpgsql security definer set search_path = public as $$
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
         where id = c.id returning * into c;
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
        conductor_asignado_id = v_cond
       where id = antes.id returning * into v;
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
     where id = v.id;
    v_vistos := v_vistos || v.id;
  end loop;
  -- Unidades del taller que el sistema de flota ya no trae (solo se informa; nada se borra)
  select coalesce(array_agg(codigo order by codigo), '{}') into v_no_vinieron from vehiculos
   where externo_id is not null and id <> all(v_vistos) and estado not in ('venta');
  r := jsonb_build_object('total', n_tot, 'nuevas', n_new, 'actualizadas', n_upd, 'km_actualizados', n_km, 'choferes_nuevos', n_ch_new,
                          'cambios_chofer', n_ch_cambio, 'no_vinieron', coalesce(array_length(v_no_vinieron, 1), 0));
  insert into flota_sincronizaciones (origen, total, nuevas, actualizadas, km_actualizados, choferes_nuevos, cambios_chofer, no_vinieron, detalle)
  values (case when p_origen = 'archivo' then 'archivo' else 'automatica' end, n_tot, n_new, n_upd, n_km, n_ch_new, n_ch_cambio, coalesce(array_length(v_no_vinieron, 1), 0),
          jsonb_build_object('nuevas', to_jsonb(v_nuevas), 'cambio_chofer', to_jsonb(v_cambio_ch), 'no_vinieron', to_jsonb(v_no_vinieron),
                             'fecha_consulta', p->>'fecha_consulta', 'resumen', p->'resumen'));
  return r;
end $$;
revoke all on function sincronizar_flota(jsonb, text) from public, anon;
grant execute on function sincronizar_flota(jsonb, text) to authenticated;
notify pgrst, 'reload schema';
