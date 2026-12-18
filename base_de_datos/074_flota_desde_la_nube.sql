-- =====================================================================
-- 074 · La flota (unidades, km y choferes) ya no necesita la PC de la oficina.
-- La API de unidades pasó a la misma dirección https de SID y responde desde internet. Ahora la trae
-- Cloudflare (/api/sid) cada 10 minutos de 06:00 a 23:00 y cuando alguien toca "Sincronizar ahora".
-- La PC puede seguir prendida (no estorba) o retirarse. Nada se borra. Se puede correr más de una vez.
-- (Después de 073.)
-- =====================================================================

create table if not exists flota_nube (
  id              integer primary key default 1 check (id = 1),
  ultimo_intento  timestamptz,
  ultimo_ok       timestamptz,
  ultimo_error    text,
  ultimo_error_en timestamptz
);
insert into flota_nube (id) values (1) on conflict (id) do nothing;
comment on table flota_nube is 'Sincronización de la flota desde Cloudflare (074): última consulta, último resultado correcto y último error.';
alter table flota_nube enable row level security;   -- sin políticas: se usa solo por funciones
revoke all on flota_nube from anon, authenticated;

-- ¿Toca traer las unidades? (cada 10 min de 06:00 a 23:00 hora de Ecuador, o si hay un pedido de "Sincronizar ahora")
create or replace function flota_nube_debe(p_forzar boolean default false) returns boolean
language plpgsql security definer set search_path = public as $$
declare f flota_nube; v_hora int := extract(hour from now() at time zone 'America/Guayaquil'); v_toca boolean;
begin
  select * into f from flota_nube where id = 1 for update;
  v_toca := (f.ultimo_intento is null or f.ultimo_intento < now() - interval '30 seconds') and (
       p_forzar
    or exists (select 1 from flota_pedidos_sincronizar where atendido_en is null and pedido_en > now() - interval '15 minutes')
    or (v_hora between 6 and 22 and (f.ultimo_intento is null or f.ultimo_intento < now() - interval '9 minutes')));
  if v_toca then update flota_nube set ultimo_intento = now() where id = 1; end if;
  return v_toca;
end $$;

-- Guarda lo que trajo Cloudflare (mismo proceso que la PC y la tarea automática) y atiende los pedidos
create or replace function sincronizar_flota_nube(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r jsonb;
begin
  r := sincronizar_flota(p, 'automatica');
  update flota_pedidos_sincronizar set atendido_en = now() where atendido_en is null;
  update flota_nube set ultimo_ok = now(), ultimo_error = null where id = 1;
  return r;
end $$;

create or replace function flota_nube_error(p_error text) returns void
language sql security definer set search_path = public as $$
  update flota_nube set ultimo_error = left(p_error, 500), ultimo_error_en = now() where id = 1
$$;

-- Para la pantalla: estado de la PC y, ahora, de la sincronización por internet
create or replace function estado_sincronizacion_pc() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'ultima_consulta', (select ultima_consulta from flota_claves_pc where activa order by creada_en desc limit 1),
    'ultimo_envio',    (select ultima_vez from flota_claves_pc where activa order by creada_en desc limit 1),
    'pedido_pendiente', exists (select 1 from flota_pedidos_sincronizar where atendido_en is null and pedido_en > now() - interval '15 minutes'),
    'nube_ultimo_ok', (select ultimo_ok from flota_nube where id = 1),
    'nube_ultimo_error', (select ultimo_error from flota_nube where id = 1),
    'nube_ultimo_error_en', (select ultimo_error_en from flota_nube where id = 1))
  where usuario_actual() is not null
$$;

revoke all on function flota_nube_debe(boolean), sincronizar_flota_nube(jsonb), flota_nube_error(text) from public, anon, authenticated;
grant execute on function flota_nube_debe(boolean), sincronizar_flota_nube(jsonb), flota_nube_error(text) to service_role;
grant execute on function estado_sincronizacion_pc() to authenticated;

notify pgrst, 'reload schema';
