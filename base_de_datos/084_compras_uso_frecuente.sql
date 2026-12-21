-- =====================================================================================================
-- 084 · Compras → Análisis: solo los artículos de uso frecuente
-- -----------------------------------------------------------------------------------------------------
-- En el kardex hay cientos de artículos que salieron una sola vez (reparados, de segunda, cosas sueltas).
-- Ahora el análisis marca «frecuente» a los que se despacharon en al menos 2 meses distintos del último
-- año (parámetro compras_meses_frecuente), o que tienen mínimo, ya están pedidos o están en una ficha
-- técnica. La pantalla muestra solo esos; los ocasionales se ven con un botón. No se borra nada.
-- Necesita el 026 y el 083. Se puede correr varias veces.
-- =====================================================================================================

insert into configuracion (clave, valor, tipo_dato, descripcion) values
 ('compras_meses_frecuente', '2', 'numero', 'Análisis de compras: un artículo es de uso frecuente si salió de bodega en al menos estos meses distintos del último año. Los demás se ven aparte (uso ocasional).')
on conflict (clave) do nothing;

CREATE OR REPLACE FUNCTION public.analisis_compras(p jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_hoy date := (now() at time zone 'America/Guayaquil')::date;
  v_meses int := greatest(1, least(12, coalesce(_num(p->>'meses'), parametro_num('compras_meses_analisis', 6))::int));
  v_frec int := greatest(1, parametro_num('compras_meses_frecuente', 2)::int);
  v_costos boolean := tiene_permiso('ver_costos'); v_precios boolean := ve_precios_compra();
  v_ent_global numeric; r jsonb;
begin
  if not ve_analisis_compras() then raise exception 'El análisis de compras es para compras, bodega y los jefes.'; end if;

  -- Tiempo de entrega promedio de todas las compras de artículos del último año (respaldo cuando el artículo no tiene historial).
  select round(avg(dias)) into v_ent_global from (
    select (select min(rc.fecha) from compras_recepciones rc where rc.solicitud_id = s.id and not rc.anulado) - s.fecha as dias
      from compras_solicitudes s
     where not s.anulado and s.fecha > v_hoy - 365
       and exists (select 1 from compras_lineas l where l.solicitud_id = s.id and l.articulo_id is not null and not l.anulado)) x
   where dias is not null and dias >= 0;

  with sal as (
    select articulo_id, fecha, salida from movimientos_inventario
     where not anulado and salida > 0 and ajuste is null and ajuste_mes is null and fecha > v_hoy - 365
  ), cons as (
    select articulo_id,
           sum(salida) filter (where fecha > v_hoy - 91) as c3,
           sum(salida) filter (where fecha > v_hoy - 182) as c6,
           sum(salida) as c12,
           sum(salida) filter (where fecha > v_hoy - 182 and fecha <= v_hoy - 91) as c3_ant,
           sum(salida) filter (where fecha > v_hoy - (v_meses * 365 / 12)) as cv,
           count(distinct date_trunc('month', fecha)) filter (where fecha > v_hoy - (v_meses * 365 / 12)) as meses_con,
           count(distinct date_trunc('month', fecha)) as meses_12,
           max(fecha) as ultima_salida
      from sal group by articulo_id
  ), ent as (
    select l.articulo_id, round(avg(x.dias)) as dias, count(*) as compras
      from compras_lineas l
      join compras_solicitudes s on s.id = l.solicitud_id and not s.anulado and s.fecha > v_hoy - 365
      cross join lateral (select min(rc.fecha) - s.fecha as dias from compras_recepciones rc
                           join compras_recepcion_items ri on ri.recepcion_id = rc.id and ri.linea_id = l.id
                          where not rc.anulado) x
     where not l.anulado and l.articulo_id is not null and x.dias is not null and x.dias >= 0
     group by l.articulo_id
  ), camino as (
    select l.articulo_id, sum(greatest(l.cantidad - coalesce((select sum(ri.cantidad) from compras_recepcion_items ri
                                 join compras_recepciones rc on rc.id = ri.recepcion_id and not rc.anulado where ri.linea_id = l.id), 0), 0)) as cantidad,
           string_agg(distinct s.numero, ', ') as solicitudes
      from compras_lineas l join compras_solicitudes s on s.id = l.solicitud_id
     where not l.anulado and not s.anulado and l.articulo_id is not null
       and s.estado in ('solicitado','cotizando','por_aprobar','aprobado','ordenado','recibido_parcial')
     group by l.articulo_id
  ), precio as (
    select distinct on (l.articulo_id) l.articulo_id, ci.precio_unitario as precio, pr.nombre as proveedor, c.fecha
      from compras_lineas l
      join compras_solicitudes s on s.id = l.solicitud_id and not s.anulado
      join compras_cotizaciones c on c.id = s.cotizacion_id and not c.anulado
      join compras_cotizacion_items ci on ci.cotizacion_id = c.id and ci.linea_id = l.id
      join proveedores pr on pr.id = c.proveedor_id
     where not l.anulado and l.articulo_id is not null
     order by l.articulo_id, c.fecha desc, c.creado_en desc
  ), base as (
    select a.id, a.codigo, a.nombre, a.tipo, lv.nombre as linea, sa.saldo, a.minimo, a.maximo,
           coalesce(c.c3, 0) as c3, coalesce(c.c6, 0) as c6, coalesce(c.c12, 0) as c12, coalesce(c.c3_ant, 0) as c3_ant,
           round(coalesce(c.cv, 0) / v_meses, 3) as mensual,
           round(coalesce(c.cv, 0) / (v_meses * 365.0 / 12), 4) as diario,
           coalesce(c.meses_con, 0) as meses_con_consumo, c.ultima_salida, coalesce(c.meses_12, 0) as meses_12,
           exists (select 1 from fichas_mantenimiento_items fi where fi.articulo_id = a.id and not fi.anulado) as en_ficha,
           e.dias as dias_entrega_articulo, e.compras as compras_12m,
           coalesce(ca.cantidad, 0) as en_camino, ca.solicitudes,
           coalesce(ac.costo, 0) as costo_int, pc.precio, pc.proveedor, pc.fecha as precio_fecha
      from articulos a
      join v_saldos_articulo sa on sa.id = a.id
      left join lineas_venta lv on lv.id = a.linea_venta_id
      left join cons c on c.articulo_id = a.id
      left join ent e on e.articulo_id = a.id
      left join camino ca on ca.articulo_id = a.id
      left join precio pc on pc.articulo_id = a.id
      left join articulos_costos ac on ac.articulo_id = a.id
     where not a.anulado and (coalesce(c.c12, 0) > 0 or a.minimo is not null or coalesce(ca.cantidad, 0) > 0 or exists (select 1 from fichas_mantenimiento_items fi where fi.articulo_id = a.id and not fi.anulado))
  ), abc as (
    select b.*, b.c12 * greatest(b.costo_int, coalesce(b.precio, 0)) as valor12,
           sum(b.c12 * greatest(b.costo_int, coalesce(b.precio, 0))) over (order by b.c12 * greatest(b.costo_int, coalesce(b.precio, 0)) desc, b.id) as acumulado,
           sum(b.c12 * greatest(b.costo_int, coalesce(b.precio, 0))) over () as total
      from base b
  )
  select jsonb_build_object(
    'parametros', jsonb_build_object('meses', v_meses, 'cobertura_dias', parametro_num('compras_cobertura_dias', 30), 'seguridad_dias', parametro_num('compras_seguridad_dias', 7),
                                     'dias_entrega', parametro_num('compras_dias_entrega', 7), 'dias_entrega_promedio', v_ent_global,
                                     'horizonte_preventivo', parametro_num('compras_horizonte_preventivo', 30), 'meses_frecuente', v_frec, 'costos', v_costos, 'precios', v_precios),
    'articulos', coalesce(jsonb_agg(jsonb_build_object(
      'id', id, 'codigo', codigo, 'nombre', nombre, 'tipo', tipo, 'linea', linea, 'saldo', saldo, 'minimo', minimo, 'maximo', maximo,
      'c3', c3, 'c6', c6, 'c12', c12, 'c3_ant', c3_ant, 'mensual', mensual, 'diario', diario,
      'tendencia', case when c3_ant > 0 then round((c3 - c3_ant) / c3_ant * 100) when c3 > 0 then 100 end,
      'meses_con_consumo', meses_con_consumo, 'ultima_salida', ultima_salida, 'meses_12', meses_12, 'en_ficha', en_ficha,
      'frecuente', meses_12 >= v_frec or minimo is not null or en_camino > 0 or en_ficha,
      'dias_entrega', coalesce(dias_entrega_articulo, v_ent_global, parametro_num('compras_dias_entrega', 7)),
      'dias_entrega_fuente', case when dias_entrega_articulo is not null then 'articulo' when v_ent_global is not null then 'promedio' else 'parametro' end,
      'compras_12m', coalesce(compras_12m, 0), 'en_camino', en_camino, 'solicitudes', solicitudes,
      'abc', case when valor12 <= 0 or total <= 0 then null when acumulado - valor12 < total * 0.8 then 'A' when acumulado - valor12 < total * 0.95 then 'B' else 'C' end,
      'costo', case when v_costos and tipo = 'CONTABLE' then costo_int end,
      'valor_12m', case when v_costos or v_precios then round(valor12, 2) end,
      'precio', case when v_precios then precio end, 'proveedor', case when v_precios then proveedor end, 'precio_fecha', case when v_precios then precio_fecha end
    ) order by nombre), '[]'::jsonb))
    into r from abc;
  return r;
end $function$;

select 'Listo 084: el análisis de compras muestra solo los artículos de uso frecuente.' as resultado;
