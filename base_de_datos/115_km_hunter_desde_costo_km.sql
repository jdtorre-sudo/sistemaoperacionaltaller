-- =====================================================================================================
-- 115 · Los km de Hunter que se cargan en el tablero «Costo de mantenimiento vs km» pasan solos al
--       Registro de componentes (tabla recorrido_hunter), para no tener que adjuntar el mismo archivo dos veces.
--  · Solo se pasan los km de unidades que existen en Maestros → Vehículos (no crea carros nuevos).
--  · Por cada día, los km de cada unidad reemplazan a los que había de esa unidad ese día (como al adjuntarlo
--    en el kardex); lo demás del día no se toca. Nada se borra.
--  Ejecutar una vez en Supabase → SQL Editor. Se puede repetir sin daño.
-- =====================================================================================================

create or replace function cargar_recorrido_tablero(p_dias jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare d record; v_km jsonb; n int := 0; v_claves text[];
begin
  if not (es_maestro() or tiene_permiso('bodega')) then raise exception 'Solo el maestro o bodega cargan los km de Hunter.'; end if;
  select array_agg(distinct clave_movil(codigo)) into v_claves from vehiculos where codigo is not null;
  for d in select key as f, value as km from jsonb_each(coalesce(p_dias, '{}'::jsonb)) loop
    continue when d.f !~ '^\d{4}-\d{2}-\d{2}$' or jsonb_typeof(d.km) <> 'object';
    select coalesce(jsonb_object_agg(clave_movil(k), round((v)::numeric, 2)), '{}'::jsonb) into v_km
      from jsonb_each_text(d.km) as e(k, v)
     where v ~ '^[0-9]+(\.[0-9]+)?$' and (v)::numeric > 0 and clave_movil(k) = any (v_claves);
    continue when v_km = '{}'::jsonb;
    insert into recorrido_hunter (fecha, km) values (d.f::date, v_km)
    on conflict (fecha) do update set km = recorrido_hunter.km || excluded.km
     where not (recorrido_hunter.km @> excluded.km);
    n := n + 1;
  end loop;
  return jsonb_build_object('dias', n);
end $$;
revoke all on function cargar_recorrido_tablero(jsonb) from public, anon;
grant execute on function cargar_recorrido_tablero(jsonb) to authenticated;
comment on function cargar_recorrido_tablero(jsonb) is '115: pasa los km de Hunter del tablero de costo por km ({"AAAA-MM-DD": {"DC001": 250, …}}) a recorrido_hunter, solo de unidades que existen.';

-- Fechas que ya tiene el Registro de componentes (para mandar solo lo que falta).
create or replace function fechas_recorrido_hunter() returns setof date
language sql stable security definer set search_path = public as $$
  select fecha from recorrido_hunter where (es_maestro() or tiene_permiso('bodega')) order by fecha
$$;
revoke all on function fechas_recorrido_hunter() from public, anon;
grant execute on function fechas_recorrido_hunter() to authenticated;

select 'Listo 115: los km de Hunter del tablero de costo por km pasan solos al Registro de componentes. Días con km hoy: '
       || (select count(*) from recorrido_hunter) as resultado;
