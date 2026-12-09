set client_min_messages = warning;
-- =====================================================================
-- 054 · Km diario automático para el registro de componentes
-- Cada vez que sube el km de una unidad (sincronización con el sistema de
-- flota cada hora, actas u órdenes de trabajo) se guarda la lectura del día.
-- Con la diferencia entre días, Inventarios → Registro de componentes calcula
-- el recorrido sin tener que subir el reporte de Hunter. Si para un día y una
-- unidad hay dato de Hunter, manda Hunter.
-- =====================================================================

create table if not exists odometro_diario (
  fecha        date not null,
  vehiculo_id  uuid not null references vehiculos(id),
  km           numeric(12,1) not null,
  actualizado_en timestamptz not null default now(),
  primary key (fecha, vehiculo_id)
);
comment on table odometro_diario is 'Última lectura de km (u horas) de cada unidad en cada día (hora de Ecuador). Se llena sola cuando sube vehiculos.lectura_actual.';
comment on column odometro_diario.km is 'Lectura más alta del día (odómetro u horómetro).';
alter table odometro_diario enable row level security;
drop policy if exists leer on odometro_diario;
create policy leer on odometro_diario for select to authenticated using ((select rol_actual()) is not null);
revoke insert, update, delete on odometro_diario from authenticated, anon;

create or replace function tg_odometro_diario() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if coalesce(new.lectura_actual, 0) > 0 and (tg_op = 'INSERT' or new.lectura_actual is distinct from old.lectura_actual) then
    insert into odometro_diario (fecha, vehiculo_id, km)
    values ((coalesce(new.lectura_actual_fecha, now()) at time zone 'America/Guayaquil')::date, new.id, new.lectura_actual)
    on conflict (fecha, vehiculo_id) do update set km = greatest(odometro_diario.km, excluded.km), actualizado_en = now();
  end if;
  return new;
end $$;
drop trigger if exists t9_odometro_diario on vehiculos;
create trigger t9_odometro_diario after insert or update of lectura_actual on vehiculos
  for each row execute function tg_odometro_diario();

-- Punto de partida: la lectura de hoy de cada unidad
insert into odometro_diario (fecha, vehiculo_id, km)
select (now() at time zone 'America/Guayaquil')::date, id, lectura_actual from vehiculos where coalesce(lectura_actual, 0) > 0
on conflict (fecha, vehiculo_id) do nothing;

create or replace view v_odometro_diario with (security_invoker = true) as
select o.fecha::text || ' ' || v.codigo as id, o.fecha, v.codigo, o.km from odometro_diario o join vehiculos v on v.id = o.vehiculo_id;
grant select on v_odometro_diario to authenticated;

notify pgrst, 'reload schema';
