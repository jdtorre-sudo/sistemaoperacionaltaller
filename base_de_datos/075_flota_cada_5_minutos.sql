-- =====================================================================
-- 075 · La flota (unidades, km y choferes) se trae cada 5 minutos (antes cada 10), de 06:00 a 23:00.
-- Solo cambia la espera de flota_nube_debe (074). La tarea de GitHub "Conexion con SID" pasa a cada
-- 5 minutos, así que también las solicitudes de SID llegan más rápido. Se puede correr más de una vez.
-- (Después de 074.)
-- =====================================================================
create or replace function flota_nube_debe(p_forzar boolean default false) returns boolean
language plpgsql security definer set search_path = public as $$
declare f flota_nube; v_hora int := extract(hour from now() at time zone 'America/Guayaquil'); v_toca boolean;
begin
  select * into f from flota_nube where id = 1 for update;
  v_toca := (f.ultimo_intento is null or f.ultimo_intento < now() - interval '30 seconds') and (
       p_forzar
    or exists (select 1 from flota_pedidos_sincronizar where atendido_en is null and pedido_en > now() - interval '15 minutes')
    or (v_hora between 6 and 22 and (f.ultimo_intento is null or f.ultimo_intento < now() - interval '4 minutes')));
  if v_toca then update flota_nube set ultimo_intento = now() where id = 1; end if;
  return v_toca;
end $$;
revoke all on function flota_nube_debe(boolean) from public, anon, authenticated;
grant execute on function flota_nube_debe(boolean) to service_role;
notify pgrst, 'reload schema';
