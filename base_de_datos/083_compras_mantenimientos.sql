-- =====================================================================================================
-- 083 · Compras → Análisis: cuánto comprar para los cambios de aceite programados
-- -----------------------------------------------------------------------------------------------------
-- 1. El análisis de compras también trae los artículos que están en una ficha técnica aunque todavía
--    no tengan consumo ni mínimo (así se sabe su saldo y se pueden pedir).
-- 2. La ficha técnica dice si la unidad está «fuera del tablero» (no es de la empresa, script 080):
--    esas unidades no suman en la compra de los mantenimientos.
-- Necesita el 026 y el 080. Se puede correr varias veces.
-- =====================================================================================================

do $$
declare v_def text;
begin
  v_def := pg_get_functiondef('analisis_compras(jsonb)'::regprocedure);
  if position('fichas_mantenimiento_items fi' in v_def) = 0 then
    v_def := replace(v_def, 'or a.minimo is not null or coalesce(ca.cantidad, 0) > 0)',
      'or a.minimo is not null or coalesce(ca.cantidad, 0) > 0'
      || ' or exists (select 1 from fichas_mantenimiento_items fi where fi.articulo_id = a.id and not fi.anulado))');
    if position('fichas_mantenimiento_items fi' in v_def) = 0 then raise exception 'No se pudo ajustar el análisis de compras (¿falta el script 026?).'; end if;
    execute v_def;
  end if;
end $$;

-- Ficha que le toca a cada vehículo (igual que en el 026) + si está fuera del tablero.
create or replace view v_ficha_tecnica as
select v.id as vehiculo_id, v.codigo, v.placa, v.marca, v.modelo, f.id as ficha_id,
       c.id as componente_id, c.nombre as componente, c.tipo, c.unidad, c.sistema, c.orden,
       case when iv.id is not null then 'vehiculo' else 'modelo' end as origen,
       case when iv.id is not null then iv.cantidad else im.cantidad end as cantidad,
       case when iv.id is not null then iv.especificacion else im.especificacion end as especificacion,
       a.id as articulo_id, a.codigo as articulo_codigo, a.nombre as articulo_nombre,
       case when a.id is null then null else coalesce(case when iv.id is not null then iv.cantidad_articulo else im.cantidad_articulo end,
            case when iv.id is not null then iv.cantidad else im.cantidad end) end as cantidad_articulo,
       v.fuera_cuadrilla
  from vehiculos v
  left join fichas_mantenimiento f on not f.anulado and f.marca = upper(trim(v.marca)) and f.modelo = upper(trim(v.modelo))
  cross join componentes_ficha c
  left join fichas_mantenimiento_items im on im.ficha_id = f.id and im.componente_id = c.id and not im.anulado
  left join fichas_mantenimiento_items iv on iv.vehiculo_id = v.id and iv.componente_id = c.id and not iv.anulado
  left join articulos a on a.id = case when iv.id is not null then iv.articulo_id else im.articulo_id end
 where c.activo and (iv.id is not null or im.id is not null)
   and (select rol_actual()) is not null;
grant select on v_ficha_tecnica to authenticated;

select 'Listo 083: el análisis de compras ya calcula lo que piden los cambios de aceite programados.' as resultado;
