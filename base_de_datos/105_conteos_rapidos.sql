-- =====================================================================================
-- 105 · Conteos de bodega más rápidos
-- Exige: 104.
-- La pantalla de Conteos ya no necesita bajar todo el kardex: pide la lista de conteos con
-- sus totales ya sumados (esta vista) y, al abrir uno, solo las líneas de ese conteo.
-- Los totales respetan el conteo a ciegas igual que antes (mientras se cuenta a ciegas no
-- se conoce el saldo del kardex, así que "con diferencia" y "valor" no se muestran).
-- No cambia datos. Se puede ejecutar más de una vez.
-- =====================================================================================

create or replace view v_tomas_resumen as
select t.id, t.fecha, t.nombre, t.responsable, t.estado, t.ciego, t.creado_en, t.enviado_por, t.enviado_fecha,
       t.aprobado_por, t.aprobado_fecha, t.n_ajustes,
       count(l.id)::int as n,
       count(l.fisico)::int as cont,
       count(*) filter (where l.fisico is not null and round(l.fisico - coalesce(l.calculado, 0), 3) <> 0)::int as dif,
       coalesce(sum(case when l.fisico is not null and l.tipo = 'CONTABLE'
                         then round(l.fisico - coalesce(l.calculado, 0), 3) * coalesce(l.costo, 0) end), 0) as val
  from inv_tomas t
  left join v_conteo_lineas l on l.toma_id = t.id
 where (select tiene_permiso('bodega'))
 group by t.id;
grant select on v_tomas_resumen to authenticated;

-- Para pedir las líneas de un solo conteo rápido (ya existe desde el 104; se repite por si acaso)
create index if not exists ix_inv_toma_lineas_toma on inv_toma_lineas (toma_id);

notify pgrst, 'reload schema';
select 'Listo 105: Conteos sin bajar todo el kardex' as resultado;
