-- =====================================================================================================
-- 116 · Plan de compra: el aceite salía carísimo porque la ficha técnica pide los líquidos en LITROS y,
--       cuando no se llenó «cantidad en unidad del kardex», se tomaban esos litros como si fueran galones
--       o tanques del kardex. Esta vista ahora dice si esa cantidad se llenó de verdad, para que el sistema
--       convierta los litros a la unidad del artículo (galón, balde de 5 gal, tanque de 55 gal) por su nombre.
--  Solo agrega una columna al final de la vista (no cambia datos). Ejecutar una vez; se puede repetir.
-- =====================================================================================================

create or replace view v_ficha_tecnica as
select v.id as vehiculo_id, v.codigo, v.placa, v.marca, v.modelo, f.id as ficha_id,
       c.id as componente_id, c.nombre as componente, c.tipo, c.unidad, c.sistema, c.orden,
       case when iv.id is not null then 'vehiculo' else 'modelo' end as origen,
       case when iv.id is not null then iv.cantidad else im.cantidad end as cantidad,
       case when iv.id is not null then iv.especificacion else im.especificacion end as especificacion,
       a.id as articulo_id, a.codigo as articulo_codigo, a.nombre as articulo_nombre,
       case when a.id is null then null else coalesce(case when iv.id is not null then iv.cantidad_articulo else im.cantidad_articulo end,
            case when iv.id is not null then iv.cantidad else im.cantidad end) end as cantidad_articulo,
       v.fuera_cuadrilla,
       (case when iv.id is not null then iv.cantidad_articulo else im.cantidad_articulo end) is not null as cantidad_articulo_llena
  from vehiculos v
  left join fichas_mantenimiento f on not f.anulado and f.marca = upper(trim(v.marca)) and f.modelo = upper(trim(v.modelo))
  cross join componentes_ficha c
  left join fichas_mantenimiento_items im on im.ficha_id = f.id and im.componente_id = c.id and not im.anulado
  left join fichas_mantenimiento_items iv on iv.vehiculo_id = v.id and iv.componente_id = c.id and not iv.anulado
  left join articulos a on a.id = case when iv.id is not null then iv.articulo_id else im.articulo_id end
 where c.activo and (iv.id is not null or im.id is not null)
   and (select rol_actual()) is not null;
grant select on v_ficha_tecnica to authenticated;
comment on column v_ficha_tecnica.cantidad_articulo_llena is '116: true si en la ficha se escribió la cantidad en la unidad del kardex; si es false, cantidad_articulo repite la cantidad de la ficha (litros) y el plan de compra la convierte por el nombre del artículo.';

select 'Listo 116: líquidos de la ficha con la cantidad del kardex sin llenar (se convertirán de litros): '
       || (select count(*) from fichas_mantenimiento_items i join componentes_ficha c on c.id = i.componente_id
            where not i.anulado and i.articulo_id is not null and i.cantidad_articulo is null and c.tipo = 'liquido') as resultado;
