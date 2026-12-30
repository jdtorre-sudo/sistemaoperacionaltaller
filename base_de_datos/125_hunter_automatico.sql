-- =====================================================================================================
-- 125 · Km de Hunter automático (XService de Hunter, consulta «ConsultarActivo»)
--  · La tarea automática de cada 5 minutos (la misma de SID) le pide a Hunter, una vez por hora de 06:00 a 23:00,
--    el odómetro de todos los carros de la cuenta. Solo LEE: no cambia nada en Hunter.
--  · Cada carro se reconoce por su nombre en Hunter (Maestros → Vehículos), su placa, su chasis o su código.
--    Solo se usan carros que ya existen; no se crean carros.
--  · Se guarda una fila por carro y por día (primera y última lectura: hunter_odometro) y con eso se calcula
--    cuántos km recorrió cada carro ese día, que pasa solo al Registro de componentes (tabla recorrido_hunter),
--    igual que cuando se pegaba el reporte de Hunter.
--  · No reemplaza el km del sistema de flota (SID) ni el del odómetro real.
--  · Nada se borra. Estas tablas no van a la bitácora de auditoría (cambian cada hora y llenarían el espacio).
--  Necesita en Cloudflare (Variables, tipo Secret): HUNTER_USUARIO y HUNTER_CLAVE (los de XService).
--  Ejecutar después del 124. Se puede repetir sin daño.
-- =====================================================================================================

create table if not exists hunter_odometro (
  id             uuid primary key default gen_random_uuid(),
  fecha          date not null,
  vehiculo_id    uuid not null references vehiculos(id),
  alias_hunter   text,
  odo_inicio_km  numeric not null,
  odo_fin_km     numeric not null,
  hora_inicio    timestamptz,
  hora_fin       timestamptz,
  creado_en      timestamptz not null default now(),
  creado_por     uuid,
  actualizado_en timestamptz,
  actualizado_por uuid,
  unique (fecha, vehiculo_id)
);
comment on table hunter_odometro is '125: odómetro de Hunter (XService) por carro y por día: primera y última lectura del día, en km. De aquí sale el recorrido diario.';
comment on column hunter_odometro.odo_inicio_km is 'Primera lectura del odómetro de Hunter en ese día (km).';
comment on column hunter_odometro.odo_fin_km is 'Última lectura del odómetro de Hunter en ese día (km).';
comment on column hunter_odometro.hora_fin is 'Fecha y hora del último reporte del GPS (según Hunter) de esa lectura.';

create table if not exists hunter_nube (
  id              integer primary key default 1 check (id = 1),
  ultimo_intento  timestamptz,
  ultimo_ok       timestamptz,
  ultimo_error    text,
  ultimo_error_en timestamptz,
  pedido_en       timestamptz,
  total           int,
  reconocidas     int,
  no_reconocidas  jsonb not null default '[]'::jsonb
);
insert into hunter_nube (id) values (1) on conflict (id) do nothing;
comment on table hunter_nube is '125: estado de la conexión con Hunter: última consulta, último resultado correcto, último error y carros de Hunter que no se reconocieron.';

alter table hunter_odometro enable row level security;
alter table hunter_nube enable row level security;
drop policy if exists hunter_odometro_leer on hunter_odometro;
create policy hunter_odometro_leer on hunter_odometro for select using ((select rol_actual()) is not null);
drop policy if exists hunter_nube_leer on hunter_nube;
create policy hunter_nube_leer on hunter_nube for select using ((select rol_actual()) is not null);
grant select on hunter_odometro, hunter_nube to authenticated;
drop trigger if exists t0_sin_borrar on hunter_odometro;
create trigger t0_sin_borrar before delete on hunter_odometro for each row execute function tg_prohibir_borrado();
drop trigger if exists t1_columnas_comunes on hunter_odometro;
create trigger t1_columnas_comunes before insert or update on hunter_odometro for each row execute function tg_columnas_comunes();
drop trigger if exists t0_sin_borrar on hunter_nube;
create trigger t0_sin_borrar before delete on hunter_nube for each row execute function tg_prohibir_borrado();

-- ¿Toca consultar Hunter? Una vez por hora de 06:00 a 23:00, o enseguida si alguien tocó «Actualizar ahora».
create or replace function hunter_debe(p_forzar boolean default false) returns boolean
language plpgsql security definer set search_path = public as $$
declare f hunter_nube; v_hora int := extract(hour from now() at time zone 'America/Guayaquil'); v_toca boolean;
begin
  select * into f from hunter_nube where id = 1 for update;
  v_toca := (f.ultimo_intento is null or f.ultimo_intento < now() - interval '1 minute') and (
       p_forzar
    or (f.pedido_en is not null and f.pedido_en > coalesce(f.ultimo_intento, '-infinity') and f.pedido_en > now() - interval '15 minutes')
    or (v_hora between 6 and 22 and (f.ultimo_intento is null or f.ultimo_intento < now() - interval '55 minutes')));
  if v_toca then update hunter_nube set ultimo_intento = now() where id = 1; end if;
  return v_toca;
end $$;
revoke all on function hunter_debe(boolean) from public, anon, authenticated;
grant execute on function hunter_debe(boolean) to service_role;

create or replace function hunter_error(p_error text) returns void
language sql security definer set search_path = public as $$
  update hunter_nube set ultimo_error = left(p_error, 500), ultimo_error_en = now() where id = 1
$$;
revoke all on function hunter_error(text) from public, anon, authenticated;
grant execute on function hunter_error(text) to service_role;

-- «Actualizar ahora» (maestro o bodega): la próxima pasada de la tarea consulta Hunter enseguida.
create or replace function hunter_pedir() returns void
language plpgsql security definer set search_path = public as $$
begin
  if not (es_maestro() or tiene_permiso('bodega')) then raise exception 'Solo el maestro o bodega piden la lectura de Hunter.'; end if;
  update hunter_nube set pedido_en = now() where id = 1;
end $$;
revoke all on function hunter_pedir() from public, anon;
grant execute on function hunter_pedir() to authenticated;

create or replace function _placa_norm(p text) returns text language sql immutable as $$
  select nullif(regexp_replace(upper(coalesce(p, '')), '[^A-Z0-9]', '', 'g'), '')
$$;

-- Recibe la respuesta de ConsultarActivo: {"activos": [{"Alias","Etiqueta","Chasis","Odometro"(metros),"FechaHora"(UTC)}, …]}
create or replace function hunter_recibir(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a jsonb; v vehiculos; v_alias text; v_etq text; v_placa text; v_km numeric; v_hora timestamptz; v_fecha date;
        n int := 0; n_ok int := 0; v_no jsonb := '[]'::jsonb; v_dias jsonb := '{}'::jsonb; h hunter_odometro; v_prev numeric; v_rec numeric;
        d record; v_km_dia jsonb;
begin
  perform set_config('taller.importando', 'si', true);
  for a in select * from jsonb_array_elements(coalesce(p->'activos', '[]'::jsonb)) loop
    n := n + 1;
    v_alias := nullif(trim(a->>'Alias'), ''); v_etq := nullif(trim(a->>'Etiqueta'), '');
    v_km := round((nullif(a->>'Odometro', '')::numeric) / 1000, 1);
    v_hora := coalesce(nullif(a->>'FechaHora', '')::timestamp at time zone 'UTC', now());
    v_placa := (regexp_match(upper(coalesce(v_alias, '') || ' ' || coalesce(v_etq, '')), '([A-Z]{3})-?(\d{3,4})'))[1]
            || (regexp_match(upper(coalesce(v_alias, '') || ' ' || coalesce(v_etq, '')), '([A-Z]{3})-?(\d{3,4})'))[2];
    select * into v from vehiculos x
     where (v_alias is not null and upper(trim(x.nombre_hunter)) in (upper(v_alias), upper(coalesce(v_etq, ''))))
        or (v_placa is not null and _placa_norm(x.placa) = v_placa)
        or (nullif(trim(a->>'Chasis'), '') is not null and upper(trim(x.numero_chasis)) = upper(trim(a->>'Chasis')))
        or (x.codigo is not null and clave_movil(x.codigo) in (clave_movil(v_alias), clave_movil(v_etq)))
     order by (upper(trim(x.nombre_hunter)) = upper(coalesce(v_alias, ''))) desc nulls last, (_placa_norm(x.placa) = v_placa) desc nulls last
     limit 1;
    if v.id is null or v_km is null or v_km <= 0 then
      if v.id is null then v_no := v_no || to_jsonb(coalesce(v_alias, v_etq, a->>'Chasis', '¿sin nombre?')); end if;
      continue;
    end if;
    n_ok := n_ok + 1;
    v_fecha := (v_hora at time zone 'America/Guayaquil')::date;
    insert into hunter_odometro (fecha, vehiculo_id, alias_hunter, odo_inicio_km, odo_fin_km, hora_inicio, hora_fin)
    values (v_fecha, v.id, v_alias, v_km, v_km, v_hora, v_hora)
    on conflict (fecha, vehiculo_id) do update
       set odo_fin_km = greatest(hunter_odometro.odo_fin_km, excluded.odo_fin_km),
           hora_fin = greatest(hunter_odometro.hora_fin, excluded.hora_fin), alias_hunter = excluded.alias_hunter
     where excluded.odo_fin_km > hunter_odometro.odo_fin_km or excluded.hora_fin > hunter_odometro.hora_fin
    returning * into h;
    if h.id is null then select * into h from hunter_odometro where fecha = v_fecha and vehiculo_id = v.id; end if;
    -- recorrido del día = última lectura del día − última lectura del día anterior (o la primera de hoy si ayer no hay)
    select odo_fin_km into v_prev from hunter_odometro where vehiculo_id = v.id and fecha = v_fecha - 1;
    v_rec := round(h.odo_fin_km - coalesce(v_prev, h.odo_inicio_km), 1);
    if v_rec >= 0 and v_rec < 2000 then
      v_dias := jsonb_set(v_dias, array[v_fecha::text], coalesce(v_dias->(v_fecha::text), '{}'::jsonb) || jsonb_build_object(clave_movil(v.codigo), v_rec), true);
    end if;
  end loop;
  -- pasa al Registro de componentes (mismo formato que el reporte pegado: {"fecha": {"DC1": km}})
  for d in select key as f, value as km from jsonb_each(v_dias) loop
    v_km_dia := (select coalesce(jsonb_object_agg(k, val), '{}'::jsonb) from jsonb_each(d.km) e(k, val) where (val)::numeric > 0);
    continue when v_km_dia = '{}'::jsonb;
    insert into recorrido_hunter (fecha, km) values (d.f::date, v_km_dia)
    on conflict (fecha) do update set km = recorrido_hunter.km || excluded.km where not (recorrido_hunter.km @> excluded.km);
  end loop;
  update hunter_nube set ultimo_ok = now(), ultimo_error = null, total = n, reconocidas = n_ok, no_reconocidas = v_no where id = 1;
  return jsonb_build_object('activos', n, 'reconocidas', n_ok, 'no_reconocidas', jsonb_array_length(v_no));
end $$;
revoke all on function hunter_recibir(jsonb) from public, anon, authenticated;
grant execute on function hunter_recibir(jsonb) to service_role;
comment on function hunter_recibir(jsonb) is '125: guarda el odómetro de Hunter (ConsultarActivo) por carro y día y pasa el recorrido diario a recorrido_hunter.';

notify pgrst, 'reload schema';
select 'Listo 125: el km de Hunter se leerá solo cada hora (06:00 a 23:00). Falta poner HUNTER_USUARIO y HUNTER_CLAVE en Cloudflare.' as resultado;
