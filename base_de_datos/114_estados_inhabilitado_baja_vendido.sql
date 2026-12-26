-- =====================================================================================================
-- 114 · Estados nuevos de las unidades: INHABILITADO, DADO DE BAJA y VENDIDO.
--  · inhabilitado = no se puede usar por ahora (papeles, decisión de la empresa…), pero sigue en la flota.
--  · baja         = dado de baja: salió de la flota para siempre (chatarra, siniestro…).
--  · vendido      = se vendió (distinto de «En venta», que todavía es nuestro).
--  Los pone a mano el maestro en Maestros → Vehículos (campo Estado). Nada se borra: el historial queda.
--  Las funciones automáticas (abrir/liberar parados, cuadrilla, chofer asignado) ya NO cambian el estado
--  de una unidad inhabilitada, dada de baja o vendida: solo una persona lo cambia en Maestros.
--  No entran al pronóstico de cambios ni al plan de compra (eso ya pasaba con todo lo que no es Activo).
--  Ejecutar una vez en Supabase → SQL Editor. Se puede repetir sin daño.
-- =====================================================================================================

alter table vehiculos drop constraint if exists vehiculos_estado_check;
alter table vehiculos add constraint vehiculos_estado_check
  check (estado in ('activo','disponible','parado','venta','tramite','inhabilitado','baja','vendido'));
comment on column vehiculos.estado is 'activo (con chofer, en operación) | disponible (revisada por la cuadrilla, lista para asignación) | parado | venta (en venta) | tramite | inhabilitado (no se usa por ahora) | baja (dado de baja) | vendido. Los tres últimos solo los cambia una persona en Maestros → Vehículos (114).';

-- Protege los tres estados: si el cambio viene de una función automática (corre como dueño de la base,
-- no como el usuario conectado), la unidad se queda como estaba.
create or replace function tg_vehiculo_estado_fijo() returns trigger
language plpgsql as $$
begin
  if old.estado in ('inhabilitado','baja','vendido') and new.estado is distinct from old.estado
     and current_user not in ('authenticated', 'anon') then
    new.estado := old.estado;
    new.estado_desde := old.estado_desde;
  end if;
  return new;
end $$;
comment on function tg_vehiculo_estado_fijo() is '114: una unidad inhabilitada, dada de baja o vendida solo cambia de estado si una persona lo cambia en Maestros → Vehículos; las funciones automáticas no la tocan.';
drop trigger if exists t1_vehiculo_estado_fijo on vehiculos;
create trigger t1_vehiculo_estado_fijo before update of estado on vehiculos for each row execute function tg_vehiculo_estado_fijo();

select 'Listo 114: estados Inhabilitado, Dado de baja y Vendido. Unidades por estado: '
       || coalesce((select string_agg(estado || ' ' || n, ', ' order by estado) from (select estado, count(*) n from vehiculos group by estado) x), '—') as resultado;
