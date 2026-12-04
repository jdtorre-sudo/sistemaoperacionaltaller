-- =====================================================================
-- 048 · Tablero "Costo de mantenimiento vs km" (solo el maestro).
-- El tablero (public/costo-km.html) es el mismo que se usaba como archivo HTML, con los mismos cálculos.
-- Sus datos (OC, S3, km, históricos, premisas…) ya no van dentro del archivo: se guardan aquí,
-- comprimidos, y solo el maestro puede leerlos o cambiarlos. Una sola fila: la versión vigente.
-- (Los respaldos semanales de la base guardan las versiones anteriores.) Se puede correr más de una vez.
-- =====================================================================
create table if not exists tablero_costo_km (
  id              int primary key default 1 check (id = 1),
  datos_gz        text not null,
  bytes           int,
  actualizado_en  timestamptz not null default now(),
  actualizado_por uuid references usuarios(id)
);
comment on table tablero_costo_km is 'Datos del tablero Costo de mantenimiento vs km (JSON comprimido con gzip, en base64). Solo el maestro, por costo_km_leer y costo_km_guardar.';
alter table tablero_costo_km enable row level security;
revoke all on tablero_costo_km from anon, authenticated;
drop trigger if exists t0_sin_borrar on tablero_costo_km;
create trigger t0_sin_borrar before delete on tablero_costo_km for each row execute function tg_prohibir_borrado();

create or replace function costo_km_leer() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not es_maestro() then raise exception 'Este tablero es solo para el maestro.'; end if;
  return (select jsonb_build_object('datos_gz', t.datos_gz, 'bytes', t.bytes, 'actualizado_en', t.actualizado_en,
                                    'actualizado_por', (select nombre_completo from usuarios where id = t.actualizado_por))
            from tablero_costo_km t where id = 1);
end $$;

create or replace function costo_km_guardar(p_datos_gz text, p_bytes int default null) returns timestamptz
language plpgsql security definer set search_path = public as $$
declare v timestamptz := now();
begin
  if not es_maestro() then raise exception 'Este tablero es solo para el maestro.'; end if;
  if coalesce(length(p_datos_gz), 0) < 20 then raise exception 'No llegaron los datos del tablero.'; end if;
  insert into tablero_costo_km (id, datos_gz, bytes, actualizado_en, actualizado_por) values (1, p_datos_gz, p_bytes, v, usuario_actual())
  on conflict (id) do update set datos_gz = excluded.datos_gz, bytes = excluded.bytes, actualizado_en = v, actualizado_por = excluded.actualizado_por;
  return v;
end $$;
revoke all on function costo_km_leer(), costo_km_guardar(text, int) from public, anon;
grant execute on function costo_km_leer(), costo_km_guardar(text, int) to authenticated;
notify pgrst, 'reload schema';
