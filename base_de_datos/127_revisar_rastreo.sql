-- =====================================================================================================
-- 127 · «REVISAR RASTREO»: carros activos, disponibles (sin chofer) o parados que no aparecen en Hunter, o que
--       aparecen pero Hunter no recibe reporte de ellos hace más de 24 horas (el GPS puede estar dañado o desconectado).
--  · No aplica a carros en venta, trámite, inhabilitados, dados de baja, vendidos ni a montacargas.
--  · Si la lectura de Hunter no funcionó en las últimas 3 horas, no se marca nada (para no dar avisos falsos).
--  · Se ve en Flota y parados → Unidades (etiqueta roja y filtro), en la ficha del carro y en el recuadro de Hunter.
--  · La lectura de cada hora (125) guarda en hunter_activos qué carros vio Hunter y su último reporte. Nada se borra.
--  Ejecutar después del 126. Se puede repetir sin daño.
-- =====================================================================================================

create table if not exists hunter_activos (
  vehiculo_id    uuid primary key references vehiculos(id),
  alias          text,
  ultimo_reporte timestamptz,
  visto_en       timestamptz not null default now()
);
comment on table hunter_activos is '127: carros del SOT que aparecen en la cuenta de Hunter: nombre en Hunter, último reporte del GPS (según Hunter) y cuándo se vio en la lectura.';
alter table hunter_activos enable row level security;
drop policy if exists hunter_activos_leer on hunter_activos;
create policy hunter_activos_leer on hunter_activos for select using ((select rol_actual()) is not null);
grant select on hunter_activos to authenticated;
drop trigger if exists t0_sin_borrar on hunter_activos;
create trigger t0_sin_borrar before delete on hunter_activos for each row execute function tg_prohibir_borrado();

create or replace function hunter_recibir(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a jsonb; v vehiculos; v_alias text; v_etq text; v_placa text; v_km numeric; v_hora timestamptz; v_fecha date;
        n int := 0; n_ok int := 0; v_no jsonb := '[]'::jsonb; v_dias jsonb := '{}'::jsonb; h hunter_odometro; v_prev numeric; v_rec numeric;
        d record; v_km_dia jsonb; v_rep timestamptz;
begin
  perform set_config('taller.importando', 'si', true);
  for a in select * from jsonb_array_elements(coalesce(p->'activos', '[]'::jsonb)) loop
    n := n + 1;
    v_alias := nullif(trim(a->>'Alias'), ''); v_etq := nullif(trim(a->>'Etiqueta'), '');
    v_km := round((nullif(a->>'Odometro', '')::numeric) / 1000, 1);
    v_rep := nullif(a->>'FechaHora', '')::timestamp at time zone 'UTC';
    v_hora := coalesce(v_rep, now());
    v_placa := (regexp_match(upper(coalesce(v_alias, '') || ' ' || coalesce(v_etq, '')), '([A-Z]{3})-?(\d{3,4})'))[1]
            || (regexp_match(upper(coalesce(v_alias, '') || ' ' || coalesce(v_etq, '')), '([A-Z]{3})-?(\d{3,4})'))[2];
    select * into v from vehiculos x
     where (v_alias is not null and upper(trim(x.nombre_hunter)) in (upper(v_alias), upper(coalesce(v_etq, ''))))
        or (v_placa is not null and _placa_norm(x.placa) = v_placa)
        or (nullif(trim(a->>'Chasis'), '') is not null and upper(trim(x.numero_chasis)) = upper(trim(a->>'Chasis')))
        or (x.codigo is not null and clave_movil(x.codigo) in (clave_movil(v_alias), clave_movil(v_etq)))
     order by (upper(trim(x.nombre_hunter)) = upper(coalesce(v_alias, ''))) desc nulls last, (_placa_norm(x.placa) = v_placa) desc nulls last
     limit 1;
    -- 127: el carro está en Hunter; se guarda cuándo reportó por última vez (para «REVISAR RASTREO»)
    if v.id is not null then
      insert into hunter_activos (vehiculo_id, alias, ultimo_reporte, visto_en) values (v.id, v_alias, v_rep, now())
      on conflict (vehiculo_id) do update set alias = excluded.alias, visto_en = excluded.visto_en,
        ultimo_reporte = greatest(hunter_activos.ultimo_reporte, excluded.ultimo_reporte);
    end if;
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
comment on function hunter_recibir(jsonb) is '125/127: guarda el odómetro de Hunter por carro y día, pasa el recorrido diario a recorrido_hunter y anota en hunter_activos qué carros vio y su último reporte.';

create or replace view v_rastreo with (security_invoker = true) as
with n as (select ultimo_ok from hunter_nube where id = 1)
select v.id as vehiculo_id, v.codigo, v.placa, v.estado, h.alias as alias_hunter, h.ultimo_reporte, h.visto_en,
  case
    when v.estado not in ('activo', 'disponible', 'parado') or v.id = any (_ids_montacargas()) then null
    when (select ultimo_ok from n) is null or (select ultimo_ok from n) < now() - interval '3 hours' then null
    when h.vehiculo_id is null or h.visto_en < (select ultimo_ok from n) - interval '10 minutes' then 'no_en_hunter'
    when h.ultimo_reporte is null or h.ultimo_reporte < now() - interval '24 hours' then 'sin_reporte'
    else 'ok' end as rastreo
from vehiculos v left join hunter_activos h on h.vehiculo_id = v.id;
comment on view v_rastreo is '127: estado del rastreo de cada carro: ok, no_en_hunter (no aparece en la cuenta de Hunter) o sin_reporte (Hunter no recibe reporte hace más de 24 h). Vacío = no aplica (venta, baja, montacargas…) o la lectura de Hunter no está funcionando.';
grant select on v_rastreo to authenticated;

notify pgrst, 'reload schema';
select 'Listo 127: «REVISAR RASTREO» en Flota y parados. Se llena con la próxima lectura de Hunter (máximo 1 hora, o «Actualizar ahora»).' as resultado;
