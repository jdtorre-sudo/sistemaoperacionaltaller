-- =====================================================================
-- 034 · El proveedor adjunta el PDF (y el archivo XML) de su factura desde su portal.
-- Compras los abre o descarga al revisar la factura. (Después de 033.) Se puede correr más de una vez.
-- Los archivos se guardan en la base (tabla aparte, para no hacer lentas las consultas). Nada se borra:
-- al volver a subir, el adjunto anterior se anula con motivo.
-- =====================================================================

create table if not exists facturas_adjuntos (
  id               uuid primary key default gen_random_uuid(),
  invitacion_id    uuid not null references proveedor_invitaciones(id),
  tipo             text not null check (tipo in ('pdf','xml')),
  nombre           text not null,
  bytes            integer,
  contenido        text not null,
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create index if not exists facturas_adjuntos_inv on facturas_adjuntos (invitacion_id) where not anulado;
comment on table facturas_adjuntos is 'PDF y XML de la factura que sube el proveedor en su portal. contenido = base64 (PDF) o el texto del XML. Se leen con ver_factura_adjunto().';
do $$ begin perform aplicar_reglas_comunes(); end $$;

-- La bitácora no copia el archivo (solo sus datos): se quita la columna "contenido" de lo que se registra.
create or replace function tg_auditoria() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_accion text;
begin
  if importando() then return null; end if;
  if tg_op = 'INSERT' then
    v_accion := 'crear';
  elsif to_jsonb(new) ? 'anulado' and (to_jsonb(new)->>'anulado')::boolean
        and not (to_jsonb(old)->>'anulado')::boolean then
    v_accion := 'anular';
  else
    v_accion := 'modificar';
  end if;
  insert into bitacora_auditoria (tabla, registro_id, accion, datos_antes, datos_despues, usuario_id)
  values (tg_table_name, (to_jsonb(new)->>'id')::uuid, v_accion,
          case when tg_op = 'UPDATE' then to_jsonb(old) - 'contenido' end, to_jsonb(new) - 'contenido', usuario_actual());
  return null;
end $$;

alter table facturas_adjuntos enable row level security;
revoke all on facturas_adjuntos from authenticated;   -- solo por funciones

create or replace function _guardar_adjunto_factura(p_inv uuid, p_tipo text, a jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare v_datos text := coalesce(a->>'datos', ''); v_bytes int;
begin
  if v_datos = '' then return; end if;
  v_bytes := coalesce(_num(a->>'bytes')::int, length(v_datos));
  if v_bytes > 3 * 1024 * 1024 then raise exception 'El archivo % pesa más de 3 MB.', upper(p_tipo); end if;
  if p_tipo = 'pdf' and left(v_datos, 5) <> 'JVBER' then raise exception 'El archivo no es un PDF.'; end if;
  update facturas_adjuntos set anulado = true, anulado_motivo = 'Reemplazado por un archivo nuevo', anulado_por = usuario_actual(), anulado_en = now()
   where invitacion_id = p_inv and tipo = p_tipo and not anulado;
  insert into facturas_adjuntos (invitacion_id, tipo, nombre, bytes, contenido)
  values (p_inv, p_tipo, left(coalesce(nullif(trim(a->>'nombre'), ''), 'factura.' || p_tipo), 120), v_bytes, v_datos);
end $$;
revoke all on function _guardar_adjunto_factura(uuid, text, jsonb) from public, authenticated;

-- El proveedor sube su factura. p: { numero, fecha, valor, xml, ruc, clave_acceso, pdf: {nombre, datos(base64), bytes}, xml_archivo: {nombre, datos(texto)} }
create or replace function portal_factura(p_invitacion uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare i proveedor_invitaciones;
begin
  select * into i from proveedor_invitaciones where id = p_invitacion and proveedor_id = proveedor_actual() and not anulado;
  if i.id is null then raise exception 'Solicitud no encontrada.'; end if;
  if not _invitacion_adjudicada(i) then raise exception 'La factura se sube cuando el trabajo le fue adjudicado.'; end if;
  if i.factura_estado = 'aceptada' then raise exception 'La factura ya fue aceptada.'; end if;
  if coalesce(trim(p->>'numero'), '') = '' or coalesce(_num(p->>'valor'), 0) <= 0 then raise exception 'Escriba el número y el valor de la factura (o cargue el XML).'; end if;
  if coalesce(p->'pdf'->>'datos', '') = '' and coalesce(nullif(p->>'xml', ''), p->'xml_archivo'->>'datos', '') = ''
     and not exists (select 1 from facturas_adjuntos where invitacion_id = i.id and not anulado) then
    raise exception 'Adjunte el PDF o el XML de la factura.';
  end if;
  update proveedor_invitaciones set factura_numero = trim(p->>'numero'), factura_fecha = nullif(p->>'fecha', '')::date, factura_valor = _num(p->>'valor'),
         factura_xml = coalesce(nullif(p->>'xml', ''), factura_xml), factura_ruc = nullif(trim(p->>'ruc'), ''), factura_clave_acceso = nullif(trim(p->>'clave_acceso'), ''),
         factura_estado = 'por_revisar', factura_comentario = null where id = i.id;
  perform _guardar_adjunto_factura(i.id, 'pdf', p->'pdf');
  perform _guardar_adjunto_factura(i.id, 'xml', coalesce(p->'xml_archivo', case when nullif(p->>'xml', '') is not null then jsonb_build_object('nombre', 'factura_' || trim(p->>'numero') || '.xml', 'datos', p->>'xml') end));
end $$;

-- Lista de adjuntos (sin el contenido). Para compras/jefes por invitación; el proveedor usa portal_mis_adjuntos().
create or replace function adjuntos_factura(p_invitaciones uuid[]) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'invitacion_id', a.invitacion_id, 'tipo', a.tipo, 'nombre', a.nombre, 'bytes', a.bytes, 'creado_en', a.creado_en) order by a.tipo), '[]')
    from facturas_adjuntos a
   where a.invitacion_id = any(p_invitaciones) and not a.anulado and (tiene_permiso('compras') or es_jefe())
$$;

create or replace function portal_mis_adjuntos() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'invitacion_id', a.invitacion_id, 'tipo', a.tipo, 'nombre', a.nombre, 'bytes', a.bytes)), '[]')
    from facturas_adjuntos a join proveedor_invitaciones i on i.id = a.invitacion_id
   where i.proveedor_id = proveedor_actual() and proveedor_actual() is not null and not a.anulado
$$;

-- Contenido de un adjunto (para abrir o descargar).
create or replace function ver_factura_adjunto(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a facturas_adjuntos;
begin
  select f.* into a from facturas_adjuntos f join proveedor_invitaciones i on i.id = f.invitacion_id
   where f.id = p_id and not f.anulado and (tiene_permiso('compras') or es_jefe() or (i.proveedor_id = proveedor_actual() and proveedor_actual() is not null));
  if a.id is null then raise exception 'Archivo no encontrado.'; end if;
  return jsonb_build_object('nombre', a.nombre, 'tipo', a.tipo, 'datos', a.contenido);
end $$;
create or replace function portal_ver_adjunto(p_id uuid) returns jsonb
language sql stable security definer set search_path = public as $$ select ver_factura_adjunto(p_id) $$;

do $$
declare f text;
begin
  foreach f in array array['portal_factura(uuid,jsonb)','adjuntos_factura(uuid[])','portal_mis_adjuntos()','ver_factura_adjunto(uuid)','portal_ver_adjunto(uuid)'] loop
    execute format('revoke all on function %s from public', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
notify pgrst, 'reload schema';
