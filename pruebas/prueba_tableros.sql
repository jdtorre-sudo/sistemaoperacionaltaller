-- Prueba de los tableros de la Fase 6. Antes: reiniciar_bd.sh y preparar_fase6.sql.
\set ON_ERROR_STOP 1
set role authenticated;
-- Maestro (ve costos)
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
do $$
declare t jsonb := tablero_taller(current_date - 30, current_date); s jsonb := tablero_soldadura(current_date - 30, current_date);
        m jsonb := tablero_mecanica(current_date - 30, current_date); c jsonb := tablero_clientes(current_date - 30, current_date);
        u jsonb;
begin
  assert jsonb_array_length(t->'atrasadas') = 1, 'una OT atrasada';
  assert jsonb_array_length(t->'retrabajos') = 1, 'un retrabajo (mismo embrague en DP151)';
  assert (t->>'cumplimiento')::numeric = 100, 'la OT entregada cumplió la fecha';
  assert (t->>'pct_hallazgos')::numeric = 25, '1 de 4 trabajos viene de hallazgo';
  assert (t->>'inmovilizadas')::int = 1, 'una OT inmovilizada';
  assert (s->>'trabajos')::int = 2 and (s->>'gasto')::numeric = 156.90, 'soldadura: 2 trabajos, gasto 156,90';
  assert (select (x->>'gasto')::numeric from jsonb_array_elements(s->'por_causa') x where x->>'k' = 'Corrosión') = 150.60, 'corrosión = 3 planchas × 45 + mano de obra';
  assert (s->'fabricar_comprar'->0->>'conviene') = 'Pieza nueva', 'reparar costó más del 55 % de la pieza nueva';
  select x into u from jsonb_array_elements(m->'unidades') x where x->>'codigo' = 'DP151';
  assert (u->>'km')::numeric = 1000 and (u->>'costo_km')::numeric = 0.052, 'DP151: 52 $ ÷ 1000 km';
  assert jsonb_array_length(c->'clientes') = 1 and (c->'clientes'->0->'insumos'->0->>'total')::numeric = 135, 'cliente con la plancha cobrada';
  raise notice 'Tableros del maestro: OK';
end $$;
-- Supervisor: sin costos, pero ve el kardex en modo lectura
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
do $$
declare s jsonb := tablero_soldadura(current_date - 30, current_date); c jsonb := tablero_clientes(current_date - 30, current_date);
begin
  assert s->'gasto' = 'null'::jsonb and s->'fabricar_comprar' = 'null'::jsonb, 'el supervisor no ve dólares';
  assert c->'clientes'->0->'insumos'->0->'costo_unitario' = 'null'::jsonb, 'ni el costo de los insumos';
  assert (select count(*) from recorrido_hunter) = 5, 'el supervisor lee los km de Hunter (lectura del kardex)';
  assert (select count(*) from v_costos_trabajo) = 0, 'v_costos_trabajo vacía sin ver_costos';
  raise notice 'Tableros del supervisor: OK';
end $$;
-- Técnico: su producción e historial, nada más
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
do $$
declare p jsonb := produccion_tecnico(null, current_date - 30, current_date); ok boolean := false;
begin
  assert (p->>'horas')::numeric = 8 and (p->>'trabajos')::int = 2, 'M01: 2 embragues = 8 h';
  assert (p->>'utilizacion')::numeric = round(8 / 9.0 * 100, 1), 'utilización: 8 h estándar ÷ 9 h presentes';
  assert (select count(*) from historial_tecnico(null, current_date - 30, current_date)) = 2, 'historial de M01';
  begin perform tablero_taller(current_date - 30, current_date); exception when others then ok := true; end;
  assert ok, 'el técnico no ve los tableros';
  ok := false;
  begin perform produccion_tecnico((select id from tecnicos where codigo = 'S01'), current_date - 30, current_date); exception when others then ok := true; end;
  assert ok, 'ni la producción de otro técnico';
  assert (select count(*) from recorrido_hunter) = 0, 'ni el kardex';
  assert (select count(*) from contactos_taller()) = (select count(*) from tecnicos where activo), 'pero sí el directorio (técnicos y personal de apoyo)';
  assert (select count(*) from contactos_taller() where contacto_emergencia is not null and codigo <> 'M01') = 0, 'sin los contactos de emergencia de otros';
  raise notice 'Portal del técnico: OK';
end $$;
-- Fecha de compromiso
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select fijar_fecha_compromiso((select id from ordenes_trabajo where id_local = '66666666-0000-0000-0000-000000000003'), current_date + 2);
do $$ begin
  assert jsonb_array_length(tablero_taller(current_date - 30, current_date)->'atrasadas') = 0, 'con fecha de compromiso nueva ya no está atrasada';
  raise notice 'Fecha de compromiso: OK';
end $$;
