-- 129: el tablero de costo por km toma solo el recorrido diario de Hunter.
-- Desde el 125 el sistema lee cada hora el odómetro de Hunter (hunter_odometro). Esta función arma el recorrido de
-- cada día ya terminado: última lectura del día − última lectura del día anterior. Solo días con lectura el día
-- anterior (el primer día no es completo) y solo hasta ayer (hoy todavía no termina).
-- Devuelve {"AAAA-MM-DD": {"DC001": 250.4, ...}} con el código del carro en el SOT. Solo lectura.
set statement_timeout = 0;

create or replace function recorrido_para_tablero(p_desde date default null) returns jsonb
language sql stable security definer set search_path = public as $$
  with r as (
    select h.fecha, v.codigo, round(h.odo_fin_km - p.odo_fin_km, 1) as km
      from hunter_odometro h
      join hunter_odometro p on p.vehiculo_id = h.vehiculo_id and p.fecha = h.fecha - 1
      join vehiculos v on v.id = h.vehiculo_id
     where ve_costo_km()
       and h.fecha < (now() at time zone 'America/Guayaquil')::date
       and h.fecha >= coalesce(p_desde, '2000-01-01'::date)
       and v.codigo is not null
  )
  select coalesce(jsonb_object_agg(fecha::text, dia), '{}'::jsonb)
    from (select fecha, jsonb_object_agg(codigo, km) as dia from r where km > 0 and km < 2000 group by fecha) d
$$;
revoke all on function recorrido_para_tablero(date) from public, anon;
grant execute on function recorrido_para_tablero(date) to authenticated;
comment on function recorrido_para_tablero(date) is '129: recorrido diario de Hunter (días terminados, con lectura el día anterior) para el tablero de costo por km. Maestro o analista.';

notify pgrst, 'reload schema';
select 'Listo 129: el tablero de costo por km toma solo el recorrido diario de Hunter.' as resultado;
