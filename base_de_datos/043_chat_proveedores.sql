-- =====================================================================
-- 043 · Chat con los proveedores.
-- Cada usuario proveedor conversa en privado con quienes atienden compras: usuarios de compras (o con el permiso
-- extra de compras), el gerente y el maestro. No ve el canal General ni al resto del personal, y el resto del
-- personal no ve a los proveedores en su lista. Nada se borra: quitar deja "(mensaje quitado)".
-- (Después de 042.) Se puede correr más de una vez.
-- =====================================================================

-- Rol del usuario para el chat (rol_actual() no incluye a los proveedores a propósito)
create or replace function _chat_mi_rol() returns text
language sql stable security definer set search_path = public as $$
  select rol from usuarios where id = usuario_actual() and activo
$$;

-- Quién atiende a los proveedores en el chat
create or replace function _chat_atiende_proveedores(p_usuario uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select u.activo and (u.rol in ('maestro','gerente','compras') or 'compras' = any(u.permisos_extra))
                     from usuarios u where u.id = p_usuario), false)
$$;

-- Dos personas pueden conversar si ninguna es proveedor, o si una es proveedor y la otra atiende a proveedores.
create or replace function _chat_par_valido(a uuid, b uuid) returns boolean
language sql stable security definer set search_path = public as $$
  with x as (select (select rol from usuarios where id = a and activo) ra, (select rol from usuarios where id = b and activo) rb)
  select coalesce(a <> b and ra is not null and rb is not null and (
           (ra <> 'proveedor' and rb <> 'proveedor')
        or (ra = 'proveedor' and rb <> 'proveedor' and _chat_atiende_proveedores(b))
        or (rb = 'proveedor' and ra <> 'proveedor' and _chat_atiende_proveedores(a))), false)
    from x
$$;

-- La otra persona de una conversación privada (dm:<a>:<b>)
create or replace function _chat_otro(p_canal text, p_yo uuid) returns uuid
language sql immutable as $$
  select case when p_canal like 'dm:%:%' then
    nullif(replace(replace(replace(p_canal, 'dm:', ''), p_yo::text, ''), ':', ''), '')::uuid end
$$;

create or replace function chat_permitido(p_canal text) returns boolean
language sql stable security definer set search_path = public as $$
  select case
    when _chat_mi_rol() is null then false
    when p_canal = 'general' then _chat_mi_rol() <> 'proveedor'
    when p_canal like 'dm:%' and position(usuario_actual()::text in p_canal) > 0 then
      -- La conversación se puede LEER siempre que sea suya (aunque la otra persona ya no esté activa)
      true
    else false end
$$;

create or replace function chat_enviar(p_canal text, p_texto text) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid; v_otro uuid;
begin
  if coalesce(length(trim(p_texto)), 0) = 0 then raise exception 'Escriba el mensaje.'; end if;
  if not chat_permitido(p_canal) then raise exception 'No puede escribir en esta conversación.'; end if;
  if p_canal like 'dm:%' then
    v_otro := _chat_otro(p_canal, usuario_actual());
    if v_otro is null or not _chat_par_valido(usuario_actual(), v_otro) then raise exception 'Esa persona no está disponible en el chat.'; end if;
  end if;
  insert into chat_mensajes (canal, autor_id, texto) values (p_canal, usuario_actual(), left(trim(p_texto), 2000)) returning id into v_id;
  insert into chat_lecturas (usuario_id, canal, leido_hasta) values (usuario_actual(), p_canal, now())
  on conflict (usuario_id, canal) do update set leido_hasta = now();
  return v_id;
end $$;

-- Conversaciones: General (no para proveedores) + una por cada persona con la que puede conversar.
-- Para el proveedor, el nombre trae "Compras"; para compras, el nombre del usuario proveedor trae su empresa.
create or replace function chat_conversaciones() returns jsonb
language sql stable security definer set search_path = public as $$
  with yo as (select usuario_actual() u, _chat_mi_rol() r),
  canales as (
    select 'general'::text canal, null::uuid persona_id, 'General (todos)'::text nombre, null::text rol, null::text empresa
      from yo where yo.r <> 'proveedor'
    union all
    select _canal_dm(yo.u, x.id), x.id, x.nombre_completo, x.rol, p.nombre
      from usuarios x cross join yo left join proveedores p on p.id = x.proveedor_id
     where _chat_par_valido(yo.u, x.id))
  select case when (select u from yo) is null or (select r from yo) is null then '[]'::jsonb else coalesce(jsonb_agg(jsonb_build_object(
           'canal', c.canal, 'persona_id', c.persona_id, 'nombre', c.nombre, 'rol', c.rol, 'empresa', c.empresa,
           'ultimo', (select jsonb_build_object('texto', case when m.anulado then '(mensaje quitado)' else left(m.texto, 80) end, 'en', m.creado_en, 'autor_id', m.autor_id)
                        from chat_mensajes m where m.canal = c.canal order by m.creado_en desc limit 1),
           'sin_leer', (select count(*) from chat_mensajes m, yo where m.canal = c.canal and not m.anulado and m.autor_id <> yo.u
                          and m.creado_en > coalesce((select leido_hasta from chat_lecturas l where l.usuario_id = yo.u and l.canal = c.canal), '-infinity'::timestamptz)))
         order by c.persona_id is not null, c.rol = 'proveedor', c.nombre), '[]') end
    from canales c
$$;

do $$
declare f text;
begin
  foreach f in array array['_chat_mi_rol()','_chat_atiende_proveedores(uuid)','_chat_par_valido(uuid,uuid)','_chat_otro(text,uuid)','chat_permitido(text)','chat_enviar(text,text)','chat_conversaciones()'] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
-- El proveedor solo puede usar su portal y sus contraseñas (029); desde el 043 también las funciones del chat.
create or replace function antes_de_cada_consulta() returns void
language plpgsql stable security definer set search_path = public as $$
declare v_ruta text := coalesce(current_setting('request.path', true), '');
begin
  if exists (select 1 from usuarios where id = usuario_actual() and rol = 'proveedor')
     and not (v_ruta like '/rpc/portal\_%' or v_ruta = '/usuarios' or v_ruta in ('/rpc/puede_cambiar_mi_clave', '/rpc/registrar_cambio_clave')
              or v_ruta in ('/rpc/chat_conversaciones', '/rpc/chat_enviar', '/rpc/chat_marcar_leido', '/rpc/chat_anular', '/v_chat_mensajes')) then
    raise exception 'Acceso no permitido para proveedores.' using errcode = '42501';
  end if;
end $$;
notify pgrst, 'reload config';

comment on function chat_conversaciones() is 'Conversaciones del usuario: General (menos proveedores) y una privada por cada persona permitida (los proveedores solo con compras, gerente y maestro).';
notify pgrst, 'reload schema';
