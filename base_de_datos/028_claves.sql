-- =====================================================================
-- 028 · Contraseñas
--   El maestro pone y cambia las contraseñas (como hasta ahora).
--   Cada usuario puede cambiar la suya (con su contraseña actual), si el
--   parámetro permitir_cambio_clave = si. Queda registrado quién la cambió y cuándo.
--   Las contraseñas NUNCA se guardan legibles: nadie puede verlas.
-- Se puede correr más de una vez.
-- =====================================================================
alter table usuarios add column if not exists clave_cambiada_en timestamptz;
alter table usuarios add column if not exists clave_cambiada_por text;
alter table usuarios drop constraint if exists usuarios_clave_cambiada_por_check;
alter table usuarios add constraint usuarios_clave_cambiada_por_check check (clave_cambiada_por in ('maestro','usuario'));
comment on column usuarios.clave_cambiada_en is 'Última vez que se cambió la contraseña (no se guarda la contraseña).';
comment on column usuarios.clave_cambiada_por is 'maestro = la puso el maestro; usuario = la cambió la propia persona.';

insert into configuracion (clave, valor, tipo_dato, descripcion) values
 ('permitir_cambio_clave', 'si', 'texto', 'si = cada usuario puede cambiar su propia contraseña desde su cuenta; no = solo el maestro las cambia.')
on conflict (clave) do nothing;

create or replace function puede_cambiar_mi_clave() returns boolean
language sql stable security definer set search_path = public as $$
  select usuario_actual() is not null and coalesce(lower(parametro_texto('permitir_cambio_clave', 'si')), 'si') in ('si','sí')
$$;

-- La llama la función de Cloudflare después de cambiar la contraseña.
-- Sin p_id: la propia persona. Con p_id: el maestro a otro usuario.
create or replace function registrar_cambio_clave(p_id uuid default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_id is null or p_id = usuario_actual() then
    if usuario_actual() is null then raise exception 'Sesión no válida.'; end if;
    update usuarios set clave_cambiada_en = now(), clave_cambiada_por = 'usuario' where id = usuario_actual();
  else
    if not es_maestro() then raise exception 'Solo el maestro cambia la contraseña de otra persona.'; end if;
    update usuarios set clave_cambiada_en = now(), clave_cambiada_por = 'maestro' where id = p_id;
  end if;
end $$;

revoke all on function puede_cambiar_mi_clave() from public;
revoke all on function registrar_cambio_clave(uuid) from public;
grant execute on function puede_cambiar_mi_clave() to authenticated;
grant execute on function registrar_cambio_clave(uuid) to authenticated;

