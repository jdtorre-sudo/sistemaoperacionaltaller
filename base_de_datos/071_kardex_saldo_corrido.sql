-- =====================================================================
-- 071 · Movimientos: saldo después de cada movimiento (saldo corrido)
-- ---------------------------------------------------------------------
-- En Inventarios → Movimientos la columna “Saldo actual de artículo”
-- mostraba el saldo de HOY del artículo, igual en todas las filas, y
-- parecía que no bajaba con cada despacho. Ahora cada fila trae además
-- el saldo que quedó DESPUÉS de ese movimiento (como un kardex):
--   saldo inicial (conteo 1-ago) + entradas − salidas hasta esa fila,
--   en orden de fecha y de registro. Las filas anuladas no cuentan.
-- No cambia ningún dato: solo agrega una columna a la vista.
-- Ejecutar después del 070.
-- =====================================================================

create or replace view v_movimientos_inventario as
select m.id, m.id_kardex, m.fecha, m.articulo_id, a.codigo, a.nombre as articulo, a.tipo,
       m.entrada, m.salida, m.ot_referencia, m.orden_trabajo_id, o.numero as ot_numero,
       m.movil, m.vehiculo_id, m.proveedor, m.factura, m.e2, m.s3, m.km, m.llanta, m.motivo_llanta,
       m.kit_embrague, m.frenos, m.aceite, m.inyeccion, m.observacion, m.ajuste, m.ajuste_toma, m.ajuste_mes,
       m.origen, coalesce(u.nombre_completo, m.kardex_registro) as registro,
       coalesce(m.actualizado_en, m.creado_en) as modificado_en, m.kardex_modificado,
       m.anulado, m.anulado_motivo, s.saldo as saldo_articulo,
       case when (select tiene_permiso('ver_costos')) and a.tipo = 'CONTABLE' then c.costo end as costo,
       case when (select tiene_permiso('ver_costos')) and a.tipo = 'CONTABLE' then round((m.entrada + m.salida) * coalesce(c.costo, 0), 2) end as valor,
       r.saldo_despues
  from movimientos_inventario m
  join articulos a on a.id = m.articulo_id
  left join articulos_costos c on c.articulo_id = a.id
  left join ordenes_trabajo o on o.id = m.orden_trabajo_id
  left join usuarios u on u.id = coalesce(m.actualizado_por, m.creado_por) and m.origen <> 'kardex'
  left join (select q.articulo_id, round(sum(q.v), 3) as saldo
               from (select articulo_id, conteo_fisico as v from saldo_inicial where not anulado
                     union all
                     select articulo_id, entrada - salida from movimientos_inventario where not anulado) q
              group by q.articulo_id) s on s.articulo_id = m.articulo_id
  -- saldo corrido: saldo inicial + (entradas − salidas) hasta esa fila, en orden de fecha y de registro
  left join (select mm.id,
                    round(coalesce(si.ini, 0) + sum(mm.entrada - mm.salida) over (partition by mm.articulo_id order by mm.fecha, mm.creado_en, mm.id), 3) as saldo_despues
               from movimientos_inventario mm
               left join (select articulo_id, sum(conteo_fisico) as ini from saldo_inicial where not anulado group by articulo_id) si on si.articulo_id = mm.articulo_id
              where not mm.anulado) r on r.id = m.id
 where (select rol_actual()) is not null;

comment on view v_movimientos_inventario is
  'Movimientos del kardex. saldo_articulo = saldo de hoy del artículo; saldo_despues = saldo que quedó después de ese movimiento (071).';

notify pgrst, 'reload schema';
select '071 listo: en Movimientos cada fila muestra el saldo que quedó después de ese movimiento.' as resultado;
