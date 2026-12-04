-- =====================================================================
-- 049 · Tablero "Costo de mantenimiento vs km": qué es inventario.
-- Inventario = los artículos CONTABLES del kardex del sistema (los que tienen código de inventario).
-- Una compra para stock sin código contable (por ejemplo, materiales de GERONETO) se toma como gasto.
-- El tablero pide aquí la lista de códigos contables vigentes (no anulados). Solo el maestro.
-- Se puede correr más de una vez.
-- =====================================================================
create or replace function costo_km_codigos_inventario() returns text[]
language plpgsql stable security definer set search_path = public as $$
begin
  if not es_maestro() then raise exception 'Este tablero es solo para el maestro.'; end if;
  return coalesce((select array_agg(distinct upper(trim(codigo)) order by upper(trim(codigo)))
                     from articulos
                    where tipo = 'CONTABLE' and not anulado and coalesce(trim(codigo), '') <> ''), '{}');
end $$;
comment on function costo_km_codigos_inventario() is 'Códigos de los artículos contables del kardex (inventario) para el tablero de costo por km. Solo el maestro.';
revoke all on function costo_km_codigos_inventario() from public, anon;
grant execute on function costo_km_codigos_inventario() to authenticated;
