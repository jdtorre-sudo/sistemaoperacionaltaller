-- =====================================================================
-- 047 · Avisos (notificaciones): la campanita del encabezado y, si se activa, el aviso en el celular.
-- El sistema crea el aviso solo (no hay que hacer nada) cuando:
--   · una solicitud de compra queda POR APROBAR            → maestro
--   · el maestro la aprueba o la devuelve                    → quien la propuso (compras)
--   · llega lo pedido (recepción parcial o total)            → quien pidió la compra
--   · un proveedor cotiza, sube factura o marca avance       → compras (y quien lo invitó)
--   · se invita a un proveedor a cotizar                     → los usuarios de ese proveedor
--   · compras acepta o rechaza la factura del proveedor      → los usuarios de ese proveedor
--   · llega un mensaje privado en el chat                    → la otra persona
--   · una OT pasa a CONTROL DE CALIDAD                       → supervisores y líderes de taller
-- A nadie le llega aviso de lo que hizo él mismo. Si ya tiene un aviso igual sin leer, se actualiza (no se repite).
-- Los avisos no se borran: quedan como leídos.
-- El aviso al celular lo manda Cloudflare (functions/api/avisos.js) cuando Supabase le avisa de un aviso nuevo
-- (Database → Webhooks). Ver docs/AVISOS_CELULAR.md. (Después de 046.) Se puede correr más de una vez.
-- =====================================================================

create table if not exists notificaciones (
  id          uuid primary key default gen_random_uuid(),
  usuario_id  uuid not null references usuarios(id),
  tipo        text not null,
  titulo      text not null,
  texto       text,
  enlace      text,
  clave       text,
  veces       int not null default 1,
  creado_en   timestamptz not null default now(),
  actualizado_en timestamptz,
  leida_en    timestamptz
);
create index if not exists notificaciones_usuario on notificaciones (usuario_id, creado_en desc);
create unique index if not exists notificaciones_sin_leer_clave on notificaciones (usuario_id, clave) where leida_en is null and clave is not null;
comment on table notificaciones is 'Avisos de cada usuario (campanita). Los crea el sistema con _notificar. No se borran: se marcan leídos (leida_en). clave evita repetir el mismo aviso mientras no se lea.';

create table if not exists notif_suscripciones (
  id          uuid primary key default gen_random_uuid(),
  usuario_id  uuid not null references usuarios(id),
  endpoint    text not null unique,
  p256dh      text not null,
  auth        text not null,
  equipo      text,
  activo      boolean not null default true,
  ultimo_error text,
  creado_en   timestamptz not null default now(),
  actualizado_en timestamptz
);
comment on table notif_suscripciones is 'Equipos (celular o computadora) donde cada usuario activó los avisos. Si el equipo ya no responde, queda activo = false.';

drop trigger if exists t0_sin_borrar on notificaciones;
create trigger t0_sin_borrar before delete on notificaciones for each row execute function tg_prohibir_borrado();
drop trigger if exists t0_sin_borrar on notif_suscripciones;
create trigger t0_sin_borrar before delete on notif_suscripciones for each row execute function tg_prohibir_borrado();

alter table notificaciones enable row level security;
drop policy if exists leer on notificaciones;
create policy leer on notificaciones for select to authenticated using (usuario_id = (select usuario_actual()));
grant select on notificaciones to authenticated;
revoke insert, update, delete on notificaciones from authenticated, anon;
alter table notif_suscripciones enable row level security;
drop policy if exists leer on notif_suscripciones;
create policy leer on notif_suscripciones for select to authenticated using (usuario_id = (select usuario_actual()));
grant select on notif_suscripciones to authenticated;
revoke insert, update, delete on notif_suscripciones from authenticated, anon;
-- Cloudflare (con la clave de servicio) lee los equipos y marca los que ya no responden
grant select, update on notif_suscripciones to service_role;
grant select on notificaciones to service_role;

-- ¿Ese usuario tiene el permiso? (la misma regla que tiene_permiso, pero para otra persona)
do $$
declare v_def text;
begin
  v_def := pg_get_functiondef('tiene_permiso(text)'::regprocedure);
  v_def := replace(v_def, 'public.tiene_permiso(p_permiso text)', 'public._permiso_de(p_usuario uuid, p_permiso text)');
  v_def := replace(v_def, 'usuario_actual()', 'p_usuario');
  if position('_permiso_de' in v_def) = 0 or position('usuario_actual()' in v_def) > 0 then raise exception '047: no se pudo preparar _permiso_de'; end if;
  execute v_def;
end $$;
revoke all on function _permiso_de(uuid, text) from public, anon, authenticated;

-- Crear (o refrescar) un aviso para una persona
create or replace function _notificar(p_usuario uuid, p_tipo text, p_titulo text, p_texto text default null, p_enlace text default null, p_clave text default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_usuario is null or p_usuario is not distinct from usuario_actual() then return; end if;
  if not exists (select 1 from usuarios where id = p_usuario and activo) then return; end if;
  if p_clave is not null then
    update notificaciones set titulo = p_titulo, texto = p_texto, enlace = coalesce(p_enlace, enlace), veces = veces + 1, actualizado_en = now()
     where usuario_id = p_usuario and clave = p_clave and leida_en is null;
    if found then return; end if;
  end if;
  insert into notificaciones (usuario_id, tipo, titulo, texto, enlace, clave) values (p_usuario, p_tipo, left(p_titulo, 200), left(p_texto, 500), p_enlace, p_clave);
end $$;

-- A todos los que tienen un permiso (maestro y gerente solo si nadie más lo tiene, para no llenarlos de avisos)
create or replace function _notificar_permiso(p_permiso text, p_tipo text, p_titulo text, p_texto text default null, p_enlace text default null, p_clave text default null) returns void
language plpgsql security definer set search_path = public as $$
declare u uuid; v_hay boolean;
begin
  v_hay := exists (select 1 from usuarios where activo and rol not in ('maestro','gerente','proveedor') and _permiso_de(id, p_permiso));
  for u in select id from usuarios where activo and rol <> 'proveedor' and _permiso_de(id, p_permiso) and (rol not in ('maestro','gerente') or not v_hay) loop
    perform _notificar(u, p_tipo, p_titulo, p_texto, p_enlace, p_clave);
  end loop;
end $$;

create or replace function _notificar_rol(p_roles text[], p_tipo text, p_titulo text, p_texto text default null, p_enlace text default null, p_clave text default null) returns void
language plpgsql security definer set search_path = public as $$
declare u uuid;
begin
  for u in select id from usuarios where activo and rol = any(p_roles) loop
    perform _notificar(u, p_tipo, p_titulo, p_texto, p_enlace, p_clave);
  end loop;
end $$;

create or replace function _notificar_proveedor(p_proveedor uuid, p_tipo text, p_titulo text, p_texto text default null, p_clave text default null) returns void
language plpgsql security definer set search_path = public as $$
declare u uuid;
begin
  for u in select id from usuarios where activo and rol = 'proveedor' and proveedor_id = p_proveedor loop
    perform _notificar(u, p_tipo, p_titulo, p_texto, '/proveedor', p_clave);
  end loop;
end $$;
revoke all on function _notificar(uuid, text, text, text, text, text), _notificar_permiso(text, text, text, text, text, text),
       _notificar_rol(text[], text, text, text, text, text), _notificar_proveedor(uuid, text, text, text, text) from public, anon, authenticated;

-- ============================================================ Eventos
-- Compras: por aprobar, aprobada, devuelta, recibida
create or replace function tg_avisos_compra() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_enl text := '/compras/sc/' || new.id; v_total numeric;
begin
  if new.anulado or new.estado is not distinct from old.estado then return new; end if;
  if new.estado = 'por_aprobar' then
    select total into v_total from compras_cotizaciones where id = new.cotizacion_id;
    perform _notificar_rol(array['maestro'], 'compra_por_aprobar', new.numero || ' espera su aprobación',
            'Compra de $' || coalesce(to_char(v_total, 'FM999G999G990D00'), '—') || coalesce(' · ' || nullif(new.justificacion, ''), ''), v_enl, 'compra:' || new.id);
  elsif old.estado = 'por_aprobar' and new.estado = 'aprobado' then
    perform _notificar(new.propuesto_por, 'compra_aprobada', new.numero || ' fue aprobada', 'Ya puede emitir la orden de compra.', v_enl, 'compra:' || new.id);
  end if;
  -- el proveedor que ganó (si tiene usuario en el portal)
  if new.estado = 'aprobado' and new.cotizacion_id is not null then
    perform _notificar_proveedor((select proveedor_id from compras_cotizaciones where id = new.cotizacion_id), 'adjudicado',
            'Se le adjudicó: ' || new.numero, 'Entre a su portal: ahí marca el avance y sube la factura.', 'adjudicado:' || new.id);
  end if;
  if new.estado in ('por_aprobar', 'aprobado') then return new;
  elsif old.estado = 'por_aprobar' and new.estado = 'cotizando' then
    perform _notificar(new.propuesto_por, 'compra_devuelta', new.numero || ' fue devuelta', new.comentario_aprobacion, v_enl, 'compra:' || new.id);
  elsif new.estado in ('recibido_parcial', 'recibido') then
    perform _notificar(new.creado_por, 'compra_recibida', 'Llegó lo pedido en ' || new.numero,
            case when new.estado = 'recibido' then 'Se recibió todo.' else 'Se recibió una parte; lo demás sigue pendiente.' end, v_enl, 'compra:' || new.id);
  end if;
  return new;
end $$;
drop trigger if exists t9_avisos on compras_solicitudes;
create trigger t9_avisos after update of estado on compras_solicitudes for each row execute function tg_avisos_compra();

-- Portal de proveedores: invitación nueva; cotizó, subió factura o marcó avance; factura revisada
create or replace function tg_avisos_invitacion() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_que text; v_enl text; v_prov text; v_tit text; v_txt text;
begin
  if new.anulado then return new; end if;
  if new.solicitud_id is not null then
    select numero, '/compras/sc/' || id into v_que, v_enl from compras_solicitudes where id = new.solicitud_id;
  else
    select o.numero, '/ot/' || o.id into v_que, v_enl from ot_terceros t join ordenes_trabajo o on o.id = t.orden_trabajo_id where t.id = new.tercero_id;
    v_que := 'trabajo externo de ' || coalesce(v_que, 'una OT');
  end if;
  if tg_op = 'INSERT' then
    if new.solicitud_id is not null and exists (select 1 from compras_solicitudes where id = new.solicitud_id and estado not in ('solicitado','cotizando','por_aprobar'))
       or new.tercero_id is not null and exists (select 1 from ot_terceros where id = new.tercero_id and estado <> 'cotizando') then
      perform _notificar_proveedor(new.proveedor_id, 'adjudicado', 'Se le adjudicó: ' || v_que, 'Entre a su portal: ahí marca el avance y sube la factura.', 'invitacion:' || new.id);
      return new;
    end if;
    perform _notificar_proveedor(new.proveedor_id, 'invitacion', 'Le invitamos a cotizar: ' || v_que,
            coalesce(nullif(new.mensaje, ''), 'Entre a su portal para ver lo que se necesita.') || coalesce(' · Hasta el ' || to_char(new.fecha_limite, 'DD/MM/YYYY'), ''), 'invitacion:' || new.id);
    return new;
  end if;
  -- lo que hace compras con la factura → al proveedor
  if new.factura_estado is distinct from old.factura_estado and new.factura_estado in ('aceptada', 'rechazada') then
    perform _notificar_proveedor(new.proveedor_id, 'factura_revisada',
            'Su factura ' || coalesce(new.factura_numero, '') || ' fue ' || new.factura_estado, coalesce(new.factura_comentario, v_que), 'invitacion:' || new.id);
    return new;
  end if;
  -- lo que hace el proveedor → a compras y a quien lo invitó
  if proveedor_actual() is null then return new; end if;
  select coalesce(nullif(nombre_comercial, ''), nombre) into v_prov from proveedores where id = new.proveedor_id;
  if new.factura_estado = 'por_revisar' and (old.factura_estado is distinct from 'por_revisar' or new.factura_numero is distinct from old.factura_numero) then
    v_tit := v_prov || ' subió su factura'; v_txt := 'Factura ' || coalesce(new.factura_numero, '') || ' · ' || v_que || ' · por revisar';
  elsif new.avance is distinct from old.avance then
    v_tit := v_prov || ' avisa: ' || replace(new.avance, '_', ' '); v_txt := v_que || coalesce(' · ' || nullif(new.avance_nota, ''), '');
  else
    return new;
  end if;
  perform _notificar_permiso('compras', 'proveedor', v_tit, v_txt, v_enl, 'prov:' || new.id);
  if not coalesce(_permiso_de(new.creado_por, 'compras'), false) then
    perform _notificar(new.creado_por, 'proveedor', v_tit, v_txt, v_enl, 'prov:' || new.id);
  end if;
  return new;
end $$;
drop trigger if exists t9_avisos on proveedor_invitaciones;
create trigger t9_avisos after insert or update on proveedor_invitaciones for each row execute function tg_avisos_invitacion();

-- El proveedor cotizó (o cambió su cotización) desde el portal → compras y quien lo invitó
create or replace function tg_avisos_cotizacion() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_prov text; v_que text; v_enl text; v_inv uuid; v_quien uuid;
begin
  if new.anulado or proveedor_actual() is null and coalesce(current_setting('taller.portal', true), '') <> 'si' then return new; end if;
  select coalesce(nullif(nombre_comercial, ''), nombre) into v_prov from proveedores where id = new.proveedor_id;
  if tg_table_name = 'compras_cotizaciones' then
    select numero, '/compras/sc/' || id into v_que, v_enl from compras_solicitudes where id = new.solicitud_id;
    select id, creado_por into v_inv, v_quien from proveedor_invitaciones where solicitud_id = new.solicitud_id and proveedor_id = new.proveedor_id and not anulado limit 1;
  else
    select 'trabajo externo de ' || o.numero, '/ot/' || o.id into v_que, v_enl
      from ot_terceros t join ordenes_trabajo o on o.id = t.orden_trabajo_id where t.id = (to_jsonb(new)->>'tercero_id')::uuid;
    select id, creado_por into v_inv, v_quien from proveedor_invitaciones where tercero_id = (to_jsonb(new)->>'tercero_id')::uuid and proveedor_id = new.proveedor_id and not anulado limit 1;
  end if;
  perform _notificar_permiso('compras', 'proveedor', v_prov || ' cotizó', coalesce(v_que, '') || ' · ya puede comparar', v_enl, 'prov:' || coalesce(v_inv, new.id));
  if not coalesce(_permiso_de(v_quien, 'compras'), false) then
    perform _notificar(v_quien, 'proveedor', v_prov || ' cotizó', coalesce(v_que, '') || ' · ya puede comparar', v_enl, 'prov:' || coalesce(v_inv, new.id));
  end if;
  return new;
end $$;
drop trigger if exists t9_avisos on compras_cotizaciones;
create trigger t9_avisos after insert or update on compras_cotizaciones for each row execute function tg_avisos_cotizacion();
drop trigger if exists t9_avisos on ot_cotizaciones;
create trigger t9_avisos after insert or update on ot_cotizaciones for each row execute function tg_avisos_cotizacion();

-- Chat: mensaje privado → la otra persona (un solo aviso por conversación mientras no lo lea)
create or replace function tg_avisos_chat() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_otro uuid; v_autor text;
begin
  if new.canal not like 'dm:%' or new.anulado then return new; end if;
  v_otro := _canal_dm_otro(new.canal, new.autor_id);
  select nombre_completo into v_autor from usuarios where id = new.autor_id;
  perform _notificar(v_otro, 'chat', 'Mensaje de ' || coalesce(v_autor, 'alguien'), left(new.texto, 140), '/mensajes', 'chat:' || new.canal);
  return new;
end $$;
create or replace function _canal_dm_otro(p_canal text, p_yo uuid) returns uuid
language sql immutable as $$
  select nullif(replace(replace(replace(p_canal, 'dm:', ''), p_yo::text, ''), ':', ''), '')::uuid
$$;
drop trigger if exists t9_avisos on chat_mensajes;
create trigger t9_avisos after insert on chat_mensajes for each row execute function tg_avisos_chat();

-- Al leer la conversación, su aviso queda leído
create or replace function tg_avisos_chat_leido() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  update notificaciones set leida_en = now() where usuario_id = new.usuario_id and clave = 'chat:' || new.canal and leida_en is null;
  return new;
end $$;
drop trigger if exists t9_avisos on chat_lecturas;
create trigger t9_avisos after insert or update on chat_lecturas for each row execute function tg_avisos_chat_leido();

-- OT lista para control de calidad → supervisores y líderes de taller
create or replace function tg_avisos_ot() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_veh text;
begin
  if new.estado = 'control_calidad' and old.estado is distinct from 'control_calidad' and not new.anulado then
    select codigo into v_veh from vehiculos where id = new.vehiculo_id;
    perform _notificar_rol(array['supervisor', 'lider_taller'], 'ot_calidad', new.numero || ' lista para control de calidad',
            coalesce('Unidad ' || v_veh, 'Fabricación') || ' · revise y apruebe la calidad.', '/ot/' || new.id, 'ot:' || new.id);
  end if;
  return new;
end $$;
drop trigger if exists t9_avisos on ordenes_trabajo;
create trigger t9_avisos after update of estado on ordenes_trabajo for each row execute function tg_avisos_ot();

-- ============================================================ Lo que usa la pantalla
create or replace function mis_avisos(p_limite int default 30) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'sin_leer', (select count(*) from notificaciones where usuario_id = usuario_actual() and leida_en is null),
    'avisos', coalesce((select jsonb_agg(to_jsonb(n) - 'usuario_id' - 'clave' order by coalesce(n.actualizado_en, n.creado_en) desc)
                          from (select * from notificaciones where usuario_id = usuario_actual()
                                 order by (leida_en is null) desc, coalesce(actualizado_en, creado_en) desc limit greatest(1, least(p_limite, 100))) n), '[]'::jsonb))
$$;

-- Marcar leídos: unos (p_ids), los de una pantalla (p_enlace) o todos (sin nada)
create or replace function marcar_avisos_leidos(p_ids uuid[] default null, p_enlace text default null) returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  update notificaciones set leida_en = now()
   where usuario_id = usuario_actual() and leida_en is null
     and (p_ids is null or id = any(p_ids)) and (p_enlace is null or enlace = p_enlace);
  get diagnostics n = row_count;
  return n;
end $$;

-- Equipos donde se reciben avisos al celular
create or replace function guardar_equipo_avisos(p_endpoint text, p_p256dh text, p_auth text, p_equipo text default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  if usuario_actual() is null then raise exception 'Sesión no válida.'; end if;
  if coalesce(p_endpoint, '') !~ '^https://' or coalesce(p_p256dh, '') = '' or coalesce(p_auth, '') = '' then raise exception 'Datos del equipo incompletos.'; end if;
  insert into notif_suscripciones (usuario_id, endpoint, p256dh, auth, equipo)
  values (usuario_actual(), p_endpoint, p_p256dh, p_auth, left(p_equipo, 200))
  on conflict (endpoint) do update set usuario_id = excluded.usuario_id, p256dh = excluded.p256dh, auth = excluded.auth,
         equipo = excluded.equipo, activo = true, ultimo_error = null, actualizado_en = now();
end $$;

create or replace function quitar_equipo_avisos(p_endpoint text) returns void
language plpgsql security definer set search_path = public as $$
begin
  update notif_suscripciones set activo = false, actualizado_en = now(), ultimo_error = 'Desactivado por el usuario'
   where endpoint = p_endpoint and usuario_id = usuario_actual();
end $$;

do $$
declare f text;
begin
  foreach f in array array['mis_avisos(int)','marcar_avisos_leidos(uuid[],text)','guardar_equipo_avisos(text,text,text,text)','quitar_equipo_avisos(text)'] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

-- El proveedor también ve su campanita
do $$
declare v_def text;
begin
  v_def := pg_get_functiondef('antes_de_cada_consulta()'::regprocedure);
  if position('/rpc/mis_avisos' in v_def) = 0 then
    v_def := replace(v_def, '''/rpc/chat_anular'',', '''/rpc/chat_anular'', ''/rpc/mis_avisos'', ''/rpc/marcar_avisos_leidos'', ''/rpc/guardar_equipo_avisos'', ''/rpc/quitar_equipo_avisos'',');
    if position('/rpc/mis_avisos' in v_def) = 0 then raise exception '047: no se pudo abrir la campanita a los proveedores'; end if;
    execute v_def;
  end if;
end $$;

notify pgrst, 'reload schema';
