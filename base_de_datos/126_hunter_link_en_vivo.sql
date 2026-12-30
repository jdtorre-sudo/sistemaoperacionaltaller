-- =====================================================================================================
-- 126 · Ver un carro en vivo en Hunter (link de seguimiento, operación «CrearLinkSeguimiento» de XService)
--  · En Flota y parados → Unidades → el carro: botón «Ver en vivo (Hunter)». Abre la página de Hunter con la
--    ubicación del carro en tiempo real. El link dura 4 horas.
--  · Esto SÍ crea un link dentro de la cuenta de Hunter (es lo único que se crea; no cambia carros, km ni datos).
--    Para no crear links de más: si ya hay un link vigente de ese carro (le quedan más de 15 minutos), se reusa.
--  · Pueden pedirlo: maestro, gerente, supervisor, líder de taller y coordinador de flota.
--  · Cada link queda guardado (quién lo pidió, cuándo y hasta cuándo sirve). Nada se borra.
--  Ejecutar después del 125. Se puede repetir sin daño. Usa HUNTER_USUARIO y HUNTER_CLAVE de Cloudflare (125).
-- =====================================================================================================

create or replace function puede_ver_ubicacion() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(es_maestro() or es_jefe() or rol_actual() in ('lider_taller', 'coordinador_flota'), false)
$$;
revoke all on function puede_ver_ubicacion() from public, anon;
grant execute on function puede_ver_ubicacion() to authenticated;
comment on function puede_ver_ubicacion() is '126: quién puede pedir el link en vivo de Hunter: maestro, gerente, supervisor, líder de taller y coordinador de flota.';

create table if not exists hunter_links (
  id             uuid primary key default gen_random_uuid(),
  vehiculo_id    uuid not null references vehiculos(id),
  link           text not null,
  vigente_hasta  timestamptz not null,
  pedido_por     uuid references usuarios(id),
  creado_en      timestamptz not null default now(),
  creado_por     uuid,
  actualizado_en timestamptz,
  actualizado_por uuid
);
create index if not exists hunter_links_vehiculo_ix on hunter_links (vehiculo_id, vigente_hasta desc);
comment on table hunter_links is '126: links de seguimiento en vivo creados en Hunter (CrearLinkSeguimiento): de qué carro, quién lo pidió y hasta cuándo sirve.';
alter table hunter_links enable row level security;
drop policy if exists hunter_links_leer on hunter_links;
create policy hunter_links_leer on hunter_links for select using ((select puede_ver_ubicacion()));
grant select on hunter_links to authenticated;
drop trigger if exists t0_sin_borrar on hunter_links;
create trigger t0_sin_borrar before delete on hunter_links for each row execute function tg_prohibir_borrado();
drop trigger if exists t1_columnas_comunes on hunter_links;
create trigger t1_columnas_comunes before insert or update on hunter_links for each row execute function tg_columnas_comunes();

-- Lo llama Cloudflare con la sesión del usuario: si ya hay link vigente lo devuelve; si no, los datos para crearlo.
create or replace function hunter_link_pedir(p_vehiculo uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v vehiculos; l hunter_links;
begin
  if not puede_ver_ubicacion() then
    raise exception 'Ver la ubicación en vivo es para maestro, gerente, supervisor, líder de taller y coordinador de flota.';
  end if;
  select * into v from vehiculos where id = p_vehiculo;
  if v.id is null then raise exception 'No existe ese carro.'; end if;
  select * into l from hunter_links where vehiculo_id = v.id and vigente_hasta > now() + interval '15 minutes'
   order by vigente_hasta desc limit 1;
  if l.id is not null then
    return jsonb_build_object('link', l.link, 'vigente_hasta', l.vigente_hasta, 'nuevo', false);
  end if;
  if coalesce(v.placa, '') = '' and coalesce(v.numero_chasis, '') = '' and coalesce(v.numero_motor, '') = '' then
    raise exception 'El carro % no tiene placa, chasis ni motor en Maestros → Vehículos: Hunter lo busca por esos datos.', v.codigo;
  end if;
  return jsonb_build_object('crear', true, 'usuario_id', usuario_actual(), 'codigo', v.codigo,
    'placa', nullif(v.placa, ''), 'chasis', nullif(v.numero_chasis, ''), 'motor', nullif(v.numero_motor, ''));
end $$;
revoke all on function hunter_link_pedir(uuid) from public, anon;
grant execute on function hunter_link_pedir(uuid) to authenticated;

-- Lo llama Cloudflare (clave de servicio) cuando Hunter devolvió el link.
create or replace function hunter_link_guardar(p_vehiculo uuid, p_link text, p_hasta timestamptz, p_usuario uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare l hunter_links;
begin
  if coalesce(p_link, '') !~ '^https?://[^\s<>"]+$' then raise exception 'Hunter no devolvió un link válido.'; end if;
  insert into hunter_links (vehiculo_id, link, vigente_hasta, pedido_por, creado_por)
  values (p_vehiculo, p_link, p_hasta, p_usuario, p_usuario) returning * into l;
  return jsonb_build_object('link', l.link, 'vigente_hasta', l.vigente_hasta, 'nuevo', true);
end $$;
revoke all on function hunter_link_guardar(uuid, text, timestamptz, uuid) from public, anon, authenticated;
grant execute on function hunter_link_guardar(uuid, text, timestamptz, uuid) to service_role;

notify pgrst, 'reload schema';
select 'Listo 126: botón «Ver en vivo (Hunter)» en la ficha de cada carro (Flota y parados).' as resultado;
