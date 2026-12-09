-- 058: botón "Sincronizar ahora" de la flota.
-- El sistema no puede leer la API de flota (solo la PC de la oficina entra). Por eso el botón deja un
-- PEDIDO; la PC pregunta cada minuto "¿hay pedido?" (consulta liviana, no toca el servidor de flota) y,
-- si lo hay, sincroniza en ese momento. Además sigue sincronizando sola cada 10 minutos.
-- Nada se borra: el pedido queda con la hora en que se atendió.

alter table flota_claves_pc add column if not exists ultima_consulta timestamptz;
comment on column flota_claves_pc.ultima_consulta is 'Última vez que la PC preguntó si hay pedido (sirve para saber si la PC está prendida).';

create table if not exists flota_pedidos_sincronizar (
  id          uuid primary key default gen_random_uuid(),
  pedido_en   timestamptz not null default now(),
  pedido_por  uuid references usuarios(id),
  atendido_en timestamptz
);
comment on table flota_pedidos_sincronizar is 'Pedidos de "Sincronizar ahora" (botón en Flota). La PC de la oficina los atiende en menos de 1 minuto.';
alter table flota_pedidos_sincronizar enable row level security;   -- sin políticas: se usa solo por funciones
revoke all on flota_pedidos_sincronizar from anon, authenticated;
drop trigger if exists t0_sin_borrar on flota_pedidos_sincronizar;
create trigger t0_sin_borrar before delete on flota_pedidos_sincronizar for each row execute function tg_prohibir_borrado();

-- Cualquier usuario con sesión pide sincronizar (si ya hay un pedido pendiente, no se repite)
create or replace function pedir_sincronizacion_flota() returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if usuario_actual() is null then raise exception 'Inicie sesión para pedir la sincronización.'; end if;
  if not exists (select 1 from flota_pedidos_sincronizar where atendido_en is null and pedido_en > now() - interval '15 minutes') then
    insert into flota_pedidos_sincronizar (pedido_por) values (usuario_actual());
  end if;
  return estado_sincronizacion_pc();
end $$;

-- Para la pantalla: si la PC está conectada y si hay un pedido esperando
create or replace function estado_sincronizacion_pc() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'ultima_consulta', (select ultima_consulta from flota_claves_pc where activa order by creada_en desc limit 1),
    'ultimo_envio',    (select ultima_vez from flota_claves_pc where activa order by creada_en desc limit 1),
    'pedido_pendiente', exists (select 1 from flota_pedidos_sincronizar where atendido_en is null and pedido_en > now() - interval '15 minutes'))
  where usuario_actual() is not null
$$;

-- La PC pregunta cada minuto (solo con su clave, por Cloudflare): ¿hay pedido?
create or replace function consulta_flota_pc(p_clave text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare v_id uuid;
begin
  select id into v_id from flota_claves_pc
   where activa and coalesce(p_clave, '') <> '' and clave_cifrada = crypt(p_clave, clave_cifrada) limit 1;
  if v_id is null then raise exception 'Clave de la PC no válida. Genere una nueva en Flota → Sistema de flota y póngala en la PC.'; end if;
  update flota_claves_pc set ultima_consulta = now() where id = v_id;
  return jsonb_build_object('sincronizar', exists (select 1 from flota_pedidos_sincronizar where atendido_en is null and pedido_en > now() - interval '15 minutes'));
end $$;

-- Al sincronizar desde la PC, los pedidos pendientes quedan atendidos
create or replace function sincronizar_flota_pc(p jsonb, p_clave text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare v_id uuid; r jsonb;
begin
  select id into v_id from flota_claves_pc
   where activa and coalesce(p_clave, '') <> '' and clave_cifrada = crypt(p_clave, clave_cifrada) limit 1;
  if v_id is null then raise exception 'Clave de la PC no válida. Genere una nueva en Flota → Sistema de flota y póngala en la PC.'; end if;
  update flota_claves_pc set ultima_vez = now(), ultima_consulta = now(), usos = usos + 1 where id = v_id;
  r := sincronizar_flota(p, 'pc');
  update flota_pedidos_sincronizar set atendido_en = now() where atendido_en is null;
  return r;
end $$;

revoke all on function pedir_sincronizacion_flota(), estado_sincronizacion_pc(), consulta_flota_pc(text), sincronizar_flota_pc(jsonb, text) from public, anon;
revoke all on function consulta_flota_pc(text), sincronizar_flota_pc(jsonb, text) from authenticated;   -- solo la PC (por Cloudflare)
grant execute on function pedir_sincronizacion_flota(), estado_sincronizacion_pc() to authenticated;
grant execute on function consulta_flota_pc(text), sincronizar_flota_pc(jsonb, text) to service_role;

notify pgrst, 'reload schema';

select 'Listo 058: botón Sincronizar ahora (la PC lo atiende en menos de 1 minuto)' as resultado;
