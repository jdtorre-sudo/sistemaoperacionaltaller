set client_min_messages = warning;
-- =====================================================================
-- 056 · Sincronizar la flota desde una PC de la oficina
-- El servidor del sistema de flota no deja entrar a GitHub (está en EE.UU.):
-- la conexión se queda esperando. Una PC en Ecuador sí entra. Esa PC lee la
-- API cada hora y manda los datos a la dirección /api/flota del sistema del
-- taller (Cloudflare), con una clave propia. Aquí:
--   - la clave de la PC (cifrada; se puede cambiar; nada se borra),
--   - sincronizar_flota_pc(p, clave): valida la clave y sincroniza,
--   - el origen "pc" en la bitácora de sincronizaciones.
-- =====================================================================

create table if not exists flota_claves_pc (
  id            uuid primary key default gen_random_uuid(),
  clave_cifrada text not null,
  activa        boolean not null default true,
  creada_en     timestamptz not null default now(),
  creada_por    uuid references usuarios(id),
  ultima_vez    timestamptz,
  usos          integer not null default 0
);
comment on table flota_claves_pc is 'Claves de la PC que sincroniza la flota (cifradas con bcrypt). Solo una activa; las anteriores quedan desactivadas.';
alter table flota_claves_pc enable row level security;   -- sin políticas: nadie la lee desde la app
revoke all on flota_claves_pc from anon, authenticated;
drop trigger if exists t0_sin_borrar on flota_claves_pc;
create trigger t0_sin_borrar before delete on flota_claves_pc for each row execute function tg_prohibir_borrado();

-- El maestro (o el editor SQL) genera una clave nueva: se muestra UNA vez; la anterior deja de servir.
create or replace function generar_clave_flota_pc() returns text
language plpgsql security definer set search_path = public, extensions as $$
declare v text := translate(encode(gen_random_bytes(18), 'base64'), '+/=', '-_');
begin
  if usuario_actual() is not null and not es_maestro() then raise exception 'Solo el maestro puede generar la clave de la PC.'; end if;
  update flota_claves_pc set activa = false where activa;
  insert into flota_claves_pc (clave_cifrada, creada_por) values (crypt(v, gen_salt('bf')), usuario_actual());
  return v;
end $$;

-- Para la pantalla: desde cuándo hay clave y cuándo mandó datos la PC por última vez
create or replace function estado_clave_flota_pc() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('creada_en', creada_en, 'ultima_vez', ultima_vez, 'usos', usos)
    from flota_claves_pc where activa and es_maestro() order by creada_en desc limit 1
$$;

-- La usa /api/flota (Cloudflare, con la clave de servicio): valida la clave y sincroniza
create or replace function sincronizar_flota_pc(p jsonb, p_clave text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare v_id uuid;
begin
  select id into v_id from flota_claves_pc
   where activa and coalesce(p_clave, '') <> '' and clave_cifrada = crypt(p_clave, clave_cifrada) limit 1;
  if v_id is null then raise exception 'Clave de la PC no válida. Genere una nueva en Flota → Sistema de flota y póngala en la PC.'; end if;
  update flota_claves_pc set ultima_vez = now(), usos = usos + 1 where id = v_id;
  return sincronizar_flota(p, 'pc');
end $$;

revoke all on function generar_clave_flota_pc(), estado_clave_flota_pc(), sincronizar_flota_pc(jsonb, text) from public, anon;
grant execute on function generar_clave_flota_pc(), estado_clave_flota_pc() to authenticated;
revoke execute on function sincronizar_flota_pc(jsonb, text) from authenticated;
grant execute on function sincronizar_flota_pc(jsonb, text) to service_role;

-- Origen "pc" en la bitácora
alter table flota_sincronizaciones drop constraint if exists flota_sincronizaciones_origen_check;
alter table flota_sincronizaciones add constraint flota_sincronizaciones_origen_check check (origen in ('automatica', 'archivo', 'pc'));
do $do$
declare v_def text := pg_get_functiondef('sincronizar_flota(jsonb, text)'::regprocedure);
        v_viejo text := $t$case when p_origen = 'archivo' then 'archivo' else 'automatica' end$t$;
begin
  if position(v_viejo in v_def) = 0 then
    if position($t$p_origen in ('archivo', 'pc')$t$ in v_def) > 0 then return; end if;
    raise exception '056: no se encontró el origen en sincronizar_flota.';
  end if;
  execute replace(v_def, v_viejo, $t$case when p_origen in ('archivo', 'pc') then p_origen else 'automatica' end$t$);
end $do$;

notify pgrst, 'reload schema';
