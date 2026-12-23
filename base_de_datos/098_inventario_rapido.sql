-- 098: Inventarios más rápido. No cambia ningún dato ni ningún cálculo: solo la forma de leerlos.
--  · Antes, para armar los resúmenes (Resumen, Conteos, Cierre, Componentes, Análisis de compras…) la app bajaba
--    todo el kardex en bloques de 1.000 (decenas de viajes seguidos a internet), y lo repetía después de cada acción.
--    Ahora lo baja en UN solo viaje (función foto_kardex) y después solo trae lo que cambió.
--  · La búsqueda de Movimientos y sus listas ya no recalculan el «saldo después del movimiento» de todo el kardex:
--    lo calculan solo para las filas que se muestran (índice nuevo por artículo y fecha).
-- Ejecutar en Supabase → SQL Editor, después del 097. Se puede correr más de una vez.

do $$ begin
  if not exists (select 1 from information_schema.columns where table_name = 'ordenes_trabajo' and column_name = 'reaperturas') then
    raise exception 'Falta correr primero 097_reabrir_ot.sql. Córralo y vuelva a correr este 098.';
  end if;
  if not exists (select 1 from information_schema.columns where table_name = 'v_movimientos_inventario' and column_name = 'saldo_despues') then
    raise exception 'Falta correr primero 071_kardex_saldo_corrido.sql. Córralo y vuelva a correr este 098.';
  end if;
end $$;

-- Índice para sumar rápido los movimientos de un artículo en orden (saldo corrido)
create index if not exists movimientos_kardex_orden on movimientos_inventario (articulo_id, fecha, creado_en, id) where not anulado;

-- Vista liviana: lo mismo que v_movimientos_inventario pero sin los dos saldos (que son lo caro)
create or replace view v_movimientos_base as
select m.id, m.id_kardex, m.fecha, m.articulo_id, a.codigo, a.nombre as articulo, a.tipo,
       m.entrada, m.salida, m.ot_referencia, m.orden_trabajo_id, o.numero as ot_numero,
       m.movil, m.vehiculo_id, m.proveedor, m.factura, m.e2, m.s3, m.km, m.llanta, m.motivo_llanta,
       m.kit_embrague, m.frenos, m.aceite, m.inyeccion, m.observacion, m.ajuste, m.ajuste_toma, m.ajuste_mes,
       m.origen, coalesce(u.nombre_completo, m.kardex_registro) as registro,
       coalesce(m.actualizado_en, m.creado_en) as modificado_en, m.kardex_modificado,
       m.anulado, m.anulado_motivo,
       case when (select tiene_permiso('ver_costos')) and a.tipo = 'CONTABLE' then c.costo end as costo,
       case when (select tiene_permiso('ver_costos')) and a.tipo = 'CONTABLE'
            then round((m.entrada + m.salida) * coalesce(c.costo, 0), 2) end as valor,
       m.creado_en
  from movimientos_inventario m
  join articulos a on a.id = m.articulo_id
  left join articulos_costos c on c.articulo_id = a.id
  left join ordenes_trabajo o on o.id = m.orden_trabajo_id
  left join usuarios u on u.id = coalesce(m.actualizado_por, m.creado_por) and m.origen <> 'kardex'
 where (select rol_actual()) is not null;
grant select on v_movimientos_base to authenticated;

-- Saldo de hoy del artículo y saldo después de un movimiento (para una sola fila)
create or replace function _kardex_saldo_hoy(p_art uuid) returns numeric language sql stable security definer set search_path = public as $$
  select round(coalesce((select sum(conteo_fisico) from saldo_inicial where articulo_id = p_art and not anulado), 0)
             + coalesce((select sum(entrada - salida) from movimientos_inventario where articulo_id = p_art and not anulado), 0), 3)
$$;
create or replace function _kardex_saldo_despues(p_art uuid, p_fecha date, p_creado timestamptz, p_id uuid) returns numeric language sql stable security definer set search_path = public as $$
  select round(coalesce((select sum(conteo_fisico) from saldo_inicial where articulo_id = p_art and not anulado), 0)
             + coalesce((select sum(entrada - salida) from movimientos_inventario
                          where articulo_id = p_art and not anulado and (fecha, creado_en, id) <= (p_fecha, p_creado, p_id)), 0), 3)
$$;

-- Búsqueda de Movimientos: mismos filtros y mismo resultado, pero los saldos solo para las filas mostradas
create or replace function buscar_movimientos(p jsonb, p_limite int default 300) returns jsonb
language plpgsql stable set search_path = public as $$
declare v jsonb; q text := nullif(trim(p->>'q'), '');
begin
  with f as (
    select * from v_movimientos_base m
     where (coalesce(p->>'anulados', '') = '1' or not m.anulado)
       and (nullif(p->>'desde', '') is null or m.fecha >= (p->>'desde')::date)
       and (nullif(p->>'hasta', '') is null or m.fecha <= (p->>'hasta')::date)
       and (nullif(p->>'articulo', '') is null or m.articulo_id = (p->>'articulo')::uuid)
       and (nullif(p->>'tipo', '') is null or m.tipo = p->>'tipo')
       and (coalesce(p->>'dir', '') <> 'E' or m.entrada > 0)
       and (coalesce(p->>'dir', '') <> 'S' or m.salida > 0)
       and (coalesce(p->>'s3', '') <> '1' or (m.salida > 0 and m.tipo = 'CONTABLE' and coalesce(m.s3, '') = '' and m.ajuste is null and m.ajuste_mes is null))
       and (coalesce(p->>'aj', '') <> '1' or m.ajuste is not null or m.ajuste_mes is not null)
       and (coalesce(p->>'aj', '') <> '0' or (m.ajuste is null and m.ajuste_mes is null))
       and (nullif(p->>'movil', '') is null or m.movil ilike '%' || (p->>'movil') || '%')
       and (nullif(p->>'ot', '') is null or coalesce(m.ot_referencia, m.ot_numero, '') ilike '%' || (p->>'ot') || '%')
       and (nullif(p->>'registro', '') is null or m.registro = p->>'registro')
       and (q is null or concat_ws(' ', m.codigo, m.articulo, m.ot_referencia, m.ot_numero, m.movil, m.proveedor, m.factura, m.s3, m.e2, m.observacion, m.registro) ilike '%' || q || '%')
  )
  select jsonb_build_object(
    'total', (select count(*) from f),
    'entradas', (select coalesce(sum(entrada), 0) from f),
    'salidas', (select coalesce(sum(salida), 0) from f),
    'valor_salidas', case when tiene_permiso('ver_costos') then
        (select coalesce(sum(case when salida > 0 and ajuste is null and ajuste_mes is null then valor else 0 end), 0) from f) end,
    'filas', coalesce((select jsonb_agg(to_jsonb(x) - 'creado_en' || jsonb_build_object(
                 'saldo_articulo', _kardex_saldo_hoy(x.articulo_id),
                 'saldo_despues', case when x.anulado then null else _kardex_saldo_despues(x.articulo_id, x.fecha, x.creado_en, x.id) end))
               from (select * from f order by fecha desc, modificado_en desc, id_kardex desc nulls first limit p_limite) x), '[]'::jsonb))
  into v;
  return v;
end $$;

-- Reglas de seguridad (RLS) más rápidas en TODAS las tablas: «¿quién es el usuario?» se pregunta una vez por consulta
-- y no una vez por cada fila. Mismo resultado: solo se envuelven las llamadas sin datos de la fila, como
-- rol_actual() o tiene_permiso('bodega'), en (select …). Las que usan datos de la fila no se tocan.
do $$
declare r record; v_q text; v_c text; n int := 0;
  pat constant text := '(?<!SELECT )\m(rol_actual|usuario_actual|tecnico_actual|es_jefe|es_maestro|es_gerencia|puede_parados|tiene_permiso|ve_[a-z_]+)\(((''[^'']*''::text)?)\)';
begin
  for r in select pol.polname, c.relname, pg_get_expr(pol.polqual, pol.polrelid) as q, pg_get_expr(pol.polwithcheck, pol.polrelid) as c
             from pg_policy pol join pg_class c on c.oid = pol.polrelid join pg_namespace s on s.oid = c.relnamespace
            where s.nspname = 'public' loop
    v_q := regexp_replace(r.q, pat, '(SELECT \1(\2))', 'g');
    v_c := regexp_replace(r.c, pat, '(SELECT \1(\2))', 'g');
    if v_q is distinct from r.q or v_c is distinct from r.c then
      execute format('alter policy %I on public.%I', r.polname, r.relname)
           || case when r.q is not null then ' using (' || v_q || ')' else '' end
           || case when r.c is not null then ' with check (' || v_c || ')' else '' end;
      n := n + 1;
    end if;
  end loop;
  raise notice '098: % reglas de seguridad optimizadas.', n;
end $$;

-- Las listas de Movimientos leen la tabla completa: que no revisen la regla fila por fila (ya exige usuario activo)
-- Listas de Movimientos (móviles, proveedores, quién registró, llantas) sin recalcular saldos
create or replace function opciones_inventario() returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'moviles', (select coalesce(jsonb_agg(x order by x), '[]') from (
                  select codigo as x from vehiculos union select distinct movil from movimientos_inventario where movil is not null and not anulado) z),
    'proveedores', (select coalesce(jsonb_agg(x order by x), '[]') from (select distinct proveedor as x from movimientos_inventario where coalesce(proveedor, '') <> '' and not anulado) z),
    'registros', (select coalesce(jsonb_agg(x order by x), '[]') from (select distinct registro as x from v_movimientos_base where registro is not null) z),
    'llantas', (select coalesce(jsonb_agg(x order by x), '[]') from (select distinct llanta as x from movimientos_inventario where coalesce(llanta, '') <> '' and not anulado) z))
  where rol_actual() is not null
$$;

-- Todo el kardex (y el km diario de la flota) en un solo viaje, en formato compacto.
-- Con p_desde trae solo los movimientos creados o cambiados desde esa hora (también los anulados, para quitarlos).
create or replace function foto_kardex(p_desde timestamptz default null) returns jsonb
language sql stable set search_path = public as $$
  select jsonb_build_object(
    'hasta', now(),
    'movs', coalesce((select jsonb_agg(jsonb_build_array(m.id, m.fecha, m.articulo_id, m.entrada, m.salida, m.ot_referencia, m.ot_numero,
               m.orden_trabajo_id, m.movil, m.km, m.s3, m.e2, m.factura, m.proveedor, m.ajuste, m.ajuste_mes, m.kit_embrague, m.frenos,
               m.aceite, m.motivo_llanta, m.inyeccion, m.llanta, m.observacion, m.registro, m.modificado_en, m.origen, m.anulado) order by m.id)
             from v_movimientos_base m
            where case when p_desde is null then not m.anulado else m.modificado_en >= p_desde end), '[]'::jsonb),
    'odos', coalesce((select jsonb_agg(jsonb_build_array(o.fecha, v.codigo, o.km))
             from odometro_diario o join vehiculos v on v.id = o.vehiculo_id), '[]'::jsonb))
  where rol_actual() is not null
$$;
grant execute on function foto_kardex(timestamptz), buscar_movimientos(jsonb, int), opciones_inventario() to authenticated;

notify pgrst, 'reload schema';
select 'Listo 098: Inventarios carga más rápido (mismos datos y cálculos).' as resultado;
