-- =====================================================================
-- 042 · Personal de apoyo en asistencia y vacaciones, tope de tiempo sin novedad, acta de entrega flexible y chat interno.
-- (Después de 041.) Se puede correr más de una vez. Nada se borra.
-- =====================================================================

-- ------------------------------------------------- 1. Personal de apoyo (compras, bodega, controlistas, ventas, supervisores…)
-- Se registran como colaboradores "administrativos" en la misma lista del personal: tienen asistencia, vacaciones, libres y
-- horas extras, pero NO cuentan en trabajos, producción, indicador de tiempo estándar ni en la nómina del taller.
alter table tecnicos add column if not exists tipo_personal text not null default 'tecnico';
alter table tecnicos drop constraint if exists tecnicos_tipo_personal_check;
alter table tecnicos add constraint tecnicos_tipo_personal_check check (tipo_personal in ('tecnico','administrativo'));
alter table tecnicos alter column especialidad drop not null;
comment on column tecnicos.tipo_personal is 'tecnico = trabaja en las OT (producción, nómina del taller) | administrativo = personal de apoyo: solo asistencia, vacaciones, libres y horas extras.';

-- Crea el colaborador de cada usuario interno que todavía no tiene uno (menos proveedores)
create or replace function _personal_de_usuarios() returns integer
language plpgsql security definer set search_path = public as $$
declare u usuarios; n int := 0; v_sig int;
begin
  -- Los técnicos y líderes se registran en Maestros → Técnicos (y se vinculan a su usuario): aquí solo el personal de apoyo
  for u in select * from usuarios x where x.activo and x.rol is not null and x.rol not in ('proveedor','tecnico','lider_taller')
             and not exists (select 1 from tecnicos t where t.usuario_id = x.id) loop
    select coalesce(max(substring(codigo from '^A(\d+)$')::int), 0) + 1 into v_sig from tecnicos where codigo ~ '^A\d+$';
    insert into tecnicos (usuario_id, nombres, codigo, especialidad, tipo_personal, cargo, activo)
    values (u.id, coalesce(nullif(trim(u.nombre_completo), ''), u.correo), 'A' || lpad(v_sig::text, 2, '0'), null, 'administrativo',
            case u.rol when 'compras' then 'Compras' when 'bodega' then 'Bodega' when 'controlista' then 'Controlista' when 'ventas' then 'Ventas'
                       when 'supervisor' then 'Supervisor' when 'gerente' then 'Gerente' when 'maestro' then 'Maestro' else null end, true);
    n := n + 1;
  end loop;
  return n;
end $$;
revoke all on function _personal_de_usuarios() from public, anon, authenticated;

create or replace function tg_usuario_personal() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  perform _personal_de_usuarios();
  return null;
end $$;
drop trigger if exists t7_usuario_personal on usuarios;
create trigger t7_usuario_personal after insert or update of activo, rol, nombre_completo on usuarios for each row execute function tg_usuario_personal();
do $$ begin perform _personal_de_usuarios(); end $$;

-- La nómina del taller y el indicador de tiempo estándar son solo de los técnicos
CREATE OR REPLACE FUNCTION public._calcular_nomina(p_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare n nominas;
begin
  select * into n from nominas where id = p_id;
  insert into nomina_lineas (nomina_id, tecnico_id, piso_calculado)
  select n.id, t.id, 'BASE' from tecnicos t
   where t.activo and t.tipo_personal = 'tecnico' and (exists (select 1 from tecnicos_nomina x where x.tecnico_id = t.id) or exists (select 1 from asistencia a where a.tecnico_id = t.id and a.fecha between n.desde and n.hasta))
  on conflict (nomina_id, tecnico_id) do nothing;
  update nomina_lineas l set codigo = t.codigo, nombres = t.nombres, cargo = t.cargo, especialidad = t.especialidad, fecha_ingreso = t.fecha_ingreso,
         acta_herramientas = x.acta_herramientas, horas_presentes = u.horas_presentes, horas_estandar = u.horas_estandar,
         horas_imprevistos = round(u.imprevistos_min / 60.0, 2), indicador = u.utilizacion,
         piso_calculado = _piso(u.utilizacion, n, coalesce(x.aplica_bono, true)),
         sueldo_base = coalesce(x.sueldo_base, 0), valor_hora = round(coalesce(x.sueldo_base, 0) / 30 / 8, 4),
         incentivo_noche = case when l.actualizado_en is null or l.incentivo_noche = 0 then coalesce(x.incentivo_noche, 0) else l.incentivo_noche end,
         horas_extras_50 = coalesce(h.h50, 0), horas_extras_100 = coalesce(h.h100, 0)
    from tecnicos t
    left join tecnicos_nomina x on x.tecnico_id = t.id
    left join lateral (select * from utilizacion_personal(n.desde, n.hasta) up where up.tecnico_id = t.id) u on true
    left join lateral (select sum(horas) filter (where recargo = 50) h50, sum(horas) filter (where recargo = 100) h100 from horas_extras
                        where tecnico_id = t.id and estado = 'validada' and not anulado and fecha between n.desde and n.hasta) h on true
   where l.nomina_id = n.id and t.id = l.tecnico_id;
  update nomina_lineas l set
         variable = case coalesce(l.piso_manual, l.piso_calculado) when 'PISO 0' then x.bono_piso0 when 'PISO 1' then x.bono_piso0 + x.bono_piso1
                         when 'PISO 2' then x.bono_piso0 + x.bono_piso1 + x.bono_piso2 else 0 end,
         valor_horas_extras = round(l.valor_hora * (l.horas_extras_50 * 1.5 + l.horas_extras_100 * 2), 2)
    from tecnicos_nomina x where x.tecnico_id = l.tecnico_id and l.nomina_id = n.id;
  update nomina_lineas set variable = 0, valor_horas_extras = 0 where nomina_id = n.id and not exists (select 1 from tecnicos_nomina x where x.tecnico_id = nomina_lineas.tecnico_id);
  update nomina_lineas set total = sueldo_base + variable + valor_horas_extras + incentivo_noche + ajuste where nomina_id = n.id;
end $function$

;

CREATE OR REPLACE FUNCTION public.utilizacion_personal(p_desde date, p_hasta date)
 RETURNS TABLE(tecnico_id uuid, codigo text, nombres text, especialidad text, horas_presentes numeric, horas_estandar numeric, utilizacion numeric, dias_presente bigint, faltas bigint, atrasos bigint, imprevistos_min numeric)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select t.id, t.codigo, t.nombres, t.especialidad,
         coalesce(a.hp, 0), coalesce(e.he, 0),
         case when coalesce(a.hp, 0) > 0 then round((coalesce(e.he, 0) + coalesce(i.mins, 0) / 60.0) / a.hp * 100, 1) end,
         coalesce(a.dp, 0), coalesce(a.fa, 0), coalesce(a.at, 0), coalesce(i.mins, 0)
    from tecnicos t
    left join lateral (select sum(horas_presentes) hp, count(*) filter (where estado in ('presente','atraso','permiso')) dp,
                              count(*) filter (where estado = 'falta') fa, count(*) filter (where estado = 'atraso') at
                         from asistencia where tecnico_id = t.id and fecha between p_desde and p_hasta) a on true
    left join lateral (select sum(tt.horas) he from ot_trabajo_tecnicos tt join ot_trabajos tr on tr.id = tt.trabajo_id
                        where tt.tecnico_id = t.id and not tt.anulado and not tr.anulado and tr.estado = 'terminado'
                          and (tr.terminado_en at time zone 'America/Guayaquil')::date between p_desde and p_hasta) e on true
    left join lateral (select sum(im.minutos) mins from ot_imprevistos im
                        where im.tecnico_id = t.id and not im.anulado and im.estado = 'aprobado'
                          and (im.creado_en at time zone 'America/Guayaquil')::date between p_desde and p_hasta) i on true
   where t.activo and t.tipo_personal = 'tecnico' and (tiene_permiso('gestion_personal') or t.id = tecnico_actual())
   order by t.codigo
$function$

;

-- ------------------------------------------------- 3. Tope del tiempo registrado (bloques) sin novedad
alter table ot_trabajos add column if not exists horas_registradas numeric(8,2);
alter table ot_trabajos add column if not exists excede_sin_novedad boolean not null default false;
comment on column ot_trabajos.horas_registradas is 'Bloques × 0:30 que se registraron (en modo bloques).';
comment on column ot_trabajos.excede_sin_novedad is 'Se registró más tiempo que el tempario sin un imprevisto aprobado: se reconoce solo el tempario (horas_estandar).';

create or replace function tg_ot_trabajo() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_sis sistemas; v_int intervenciones; v_el elementos; v_com complejidades;
begin
  if tg_op = 'UPDATE' then new.modo_horas := old.modo_horas; end if;   -- el modo no cambia después de creado
  if tg_op = 'INSERT' or new.intervencion_id is distinct from old.intervencion_id or new.elemento_id is distinct from old.elemento_id then
    select * into v_int from intervenciones where id = new.intervencion_id;
    select * into v_sis from sistemas where id = v_int.sistema_id;
    if v_int.id is null then raise exception 'Intervención no encontrada.'; end if;
    if tg_op = 'INSERT' and not v_int.activo then raise exception 'La intervención "%" está desactivada en el catálogo.', v_int.nombre; end if;
    new.sistema_id := v_sis.id; new.taller := v_sis.taller; new.sistema_nombre := v_sis.nombre;
    new.intervencion_nombre := v_int.nombre; new.horas_tempario := v_int.horas_estandar;
    new.horas_unitarias := case when new.modo_horas = 'bloques' then round(parametro_num('minutos_bloque_trabajo', 30) / 60.0, 2) else v_int.horas_estandar end;
    if new.elemento_id is not null then
      select * into v_el from elementos where id = new.elemento_id;
      if v_el.sistema_id is distinct from v_sis.id then raise exception 'El elemento no pertenece a la cápsula %.', v_sis.nombre; end if;
      new.elemento_nombre := v_el.nombre;
    else
      new.elemento_nombre := null;
    end if;
  else
    select * into v_sis from sistemas where id = new.sistema_id;
  end if;
  if new.modo_horas = 'bloques' then
    -- Por bloques no hay complejidad: el tiempo real ya se refleja en el número de bloques
    if new.cantidad <> round(new.cantidad) then raise exception 'Los bloques de tiempo van en números enteros (1, 2, 3…).'; end if;
    if new.estado = 'terminado' and new.cantidad = 0 then
      raise exception 'Registre el tiempo del trabajo #% (bloques de 0:30) antes de marcarlo terminado.', new.numero_linea;
    end if;
    new.complejidad_id := null; new.complejidad_nombre := null; new.multiplicador := 1;
    -- Tope: si pasa el tiempo del tempario sin una novedad (imprevisto) aprobada en el trabajo, solo se le reconoce el tempario
    new.horas_registradas := round(new.horas_unitarias * new.cantidad, 2);
    new.excede_sin_novedad := coalesce(new.horas_tempario, 0) > 0 and new.horas_registradas > new.horas_tempario
      and not exists (select 1 from ot_imprevistos im where im.trabajo_id = new.id and not im.anulado and im.estado = 'aprobado');
  elsif v_sis.aplica_complejidad then
    if new.complejidad_id is null then
      select * into v_com from complejidades where codigo = 'moderado';
      new.complejidad_id := v_com.id;
    end if;
    if tg_op = 'INSERT' or new.complejidad_id is distinct from old.complejidad_id then
      select * into v_com from complejidades where id = new.complejidad_id;
      new.complejidad_nombre := v_com.nombre; new.multiplicador := coalesce(v_com.multiplicador, 1);
    end if;
  else
    new.complejidad_id := null; new.complejidad_nombre := null; new.multiplicador := 1;
  end if;
  new.horas_estandar := case when new.modo_horas = 'bloques' and new.excede_sin_novedad then new.horas_tempario
                             else round(new.horas_unitarias * new.cantidad * new.multiplicador, 2) end;
  if new.taller <> 'soldadura' then new.material_base := null; end if;
  if new.estado = 'terminado' and (tg_op = 'INSERT' or old.estado <> 'terminado') then
    new.terminado_en := now(); new.terminado_por := usuario_actual();
  elsif new.estado <> 'terminado' then
    new.terminado_en := null; new.terminado_por := null;
  end if;
  return new;
end $$;

-- Al aprobar o anular un imprevisto de un trabajo, se recalcula el tope de ese trabajo
create or replace function tg_imprevisto_recalcula_trabajo() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.trabajo_id is not null and ot_abierta(new.orden_trabajo_id) then
    update ot_trabajos set cantidad = cantidad where id = new.trabajo_id and modo_horas = 'bloques';
  end if;
  return null;
end $$;
drop trigger if exists t8_recalcula_trabajo on ot_imprevistos;
create trigger t8_recalcula_trabajo after insert or update of estado, anulado on ot_imprevistos for each row execute function tg_imprevisto_recalcula_trabajo();

-- Rellena los trabajos por bloques que ya existen
do $$
begin
  alter table ot_trabajos disable trigger user;
  update ot_trabajos set horas_registradas = round(horas_unitarias * cantidad, 2) where modo_horas = 'bloques' and horas_registradas is null;
  alter table ot_trabajos enable trigger user;
exception when others then
  alter table ot_trabajos enable trigger user;
  raise;
end $$;

-- La vista de trabajos de la OT trae también el tiempo registrado y si pasó el tempario sin novedad.
drop view if exists v_ot_trabajos;
create view v_ot_trabajos with (security_invoker = true) as
select t.*,
       coalesce((select jsonb_agg(jsonb_build_object('tecnico_id', tt.tecnico_id, 'codigo', te.codigo, 'nombre', te.nombres,
                                                     'porcentaje', tt.porcentaje, 'horas', tt.horas) order by te.codigo)
                   from ot_trabajo_tecnicos tt join tecnicos te on te.id = tt.tecnico_id
                  where tt.trabajo_id = t.id and not tt.anulado), '[]'::jsonb) as tecnicos,
       s.numero_linea as solicitud_linea, s.descripcion as solicitud_descripcion,
       h.numero_linea as hallazgo_linea, h.descripcion as hallazgo_descripcion
  from ot_trabajos t
  left join ot_solicitudes s on s.id = t.solicitud_id
  left join ot_hallazgos h on h.id = t.hallazgo_id;
grant select on v_ot_trabajos to authenticated;
revoke all on v_ot_trabajos from anon;

-- ------------------------------------------------- 6. Acta de entrega: solo firma y checklist (chofer, km y combustible opcionales)
create or replace function registrar_acta_entrega(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_ot ordenes_trabajo; v_id uuid; v_km numeric := _num(p->>'km_salida');
begin
  select * into v_ot from ordenes_trabajo where id = (p->>'orden_trabajo_id')::uuid;
  perform _ot_editable(v_ot.id);
  if v_ot.vehiculo_id is null then raise exception 'Esta OT no tiene vehículo (fabricación): no lleva acta de entrega.'; end if;
  if v_km is not null and v_km < v_ot.lectura then raise exception 'El km de salida (%) no puede ser menor al de ingreso (%).', v_km, v_ot.lectura; end if;
  if nullif(p->>'combustible', '') is not null and p->>'combustible' not in ('E','1/4','1/2','3/4','F') then raise exception 'Nivel de combustible no válido.'; end if;
  if jsonb_array_length(coalesce(p->'checklist', '[]'::jsonb)) = 0 then raise exception 'Marque el checklist de entrega.'; end if;
  if coalesce(p->>'firma_recibe', '') not like 'data:image/%' and coalesce(p->>'firma_entrega', '') not like 'data:image/%' then
    raise exception 'Falta la firma: firme al menos quien entrega (o quien recibe).';
  end if;
  update ot_actas_entrega set anulado = true, anulado_motivo = 'Reemplazada por una nueva acta' where orden_trabajo_id = v_ot.id and not anulado;
  insert into ot_actas_entrega (orden_trabajo_id, km_salida, combustible, conductor_id, recibe_nombre, checklist, observaciones, firma_recibe, firma_entrega, entregado_por)
  values (v_ot.id, v_km, nullif(p->>'combustible', ''), nullif(p->>'conductor_id', '')::uuid, nullif(trim(p->>'recibe_nombre'), ''), coalesce(p->'checklist', '[]'::jsonb),
          nullif(trim(p->>'observaciones'), ''), nullif(p->>'firma_recibe', ''), nullif(p->>'firma_entrega', ''), usuario_actual())
  returning id into v_id;
  if v_km is not null then
    update vehiculos set lectura_actual = v_km, lectura_actual_fecha = now() where id = v_ot.vehiculo_id and coalesce(lectura_actual, 0) < v_km;
  end if;
  -- Del acta pasa a control de calidad
  if v_ot.estado in ('recepcion','en_proceso','esperando_repuestos') then
    update ordenes_trabajo set estado = 'control_calidad' where id = v_ot.id;
    insert into historial_estados_ot (orden_trabajo_id, estado_anterior, estado_nuevo, usuario_id, comentario)
    values (v_ot.id, v_ot.estado, 'control_calidad', usuario_actual(), 'Acta de entrega firmada');
  end if;
  return v_id;
end $$;
alter table ot_actas_entrega alter column km_salida drop not null;
alter table ot_actas_entrega alter column combustible drop not null;
alter table ot_actas_entrega alter column recibe_nombre drop not null;
alter table ot_actas_entrega alter column firma_recibe drop not null;
alter table ot_actas_entrega alter column firma_entrega drop not null;

-- ------------------------------------------------- 4. Chat interno (todos menos proveedores)
create table if not exists chat_mensajes (
  id               uuid primary key default gen_random_uuid(),
  canal            text not null,
  autor_id         uuid not null references usuarios(id),
  texto            text not null check (length(trim(texto)) between 1 and 2000),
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
create index if not exists chat_mensajes_canal on chat_mensajes (canal, creado_en desc);
create table if not exists chat_lecturas (
  usuario_id       uuid not null references usuarios(id),
  canal            text not null,
  leido_hasta      timestamptz not null default now(),
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  primary key (usuario_id, canal)
);
comment on table chat_mensajes is 'Chat interno. canal = general (todos) o dm:<usuario1>:<usuario2> (conversación entre dos). Los mensajes no se borran: se anulan.';
do $$ begin perform aplicar_reglas_comunes(); end $$;

create or replace function chat_permitido(p_canal text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(rol_actual() not in ('proveedor'), false)
     and (p_canal = 'general' or (p_canal like 'dm:%' and position(usuario_actual()::text in p_canal) > 0))
$$;
alter table chat_mensajes enable row level security;
drop policy if exists leer on chat_mensajes;
create policy leer on chat_mensajes for select to authenticated using ((select chat_permitido(canal)));
grant select on chat_mensajes to authenticated;
revoke insert, update, delete on chat_mensajes from authenticated;
alter table chat_lecturas enable row level security;
drop policy if exists leer on chat_lecturas;
create policy leer on chat_lecturas for select to authenticated using (usuario_id = (select usuario_actual()));
grant select on chat_lecturas to authenticated;
revoke insert, update, delete on chat_lecturas from authenticated;

create or replace function _canal_dm(a uuid, b uuid) returns text language sql immutable as $$
  select 'dm:' || least(a::text, b::text) || ':' || greatest(a::text, b::text)
$$;

create or replace function chat_enviar(p_canal text, p_texto text) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid; v_otro uuid;
begin
  if coalesce(length(trim(p_texto)), 0) = 0 then raise exception 'Escriba el mensaje.'; end if;
  if not chat_permitido(p_canal) then raise exception 'No puede escribir en esta conversación.'; end if;
  if p_canal like 'dm:%' then
    v_otro := replace(replace(replace(p_canal, 'dm:', ''), usuario_actual()::text, ''), ':', '')::uuid;
    if not exists (select 1 from usuarios where id = v_otro and activo and rol <> 'proveedor') then raise exception 'Esa persona no está disponible en el chat.'; end if;
  end if;
  insert into chat_mensajes (canal, autor_id, texto) values (p_canal, usuario_actual(), left(trim(p_texto), 2000)) returning id into v_id;
  insert into chat_lecturas (usuario_id, canal, leido_hasta) values (usuario_actual(), p_canal, now())
  on conflict (usuario_id, canal) do update set leido_hasta = now();
  return v_id;
end $$;

create or replace function chat_marcar_leido(p_canal text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not chat_permitido(p_canal) then return; end if;
  insert into chat_lecturas (usuario_id, canal, leido_hasta) values (usuario_actual(), p_canal, now())
  on conflict (usuario_id, canal) do update set leido_hasta = now();
end $$;

create or replace function chat_anular(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  update chat_mensajes set anulado = true, anulado_motivo = 'Borrado por quien lo escribió', texto = texto
   where id = p_id and (autor_id = usuario_actual() or es_maestro()) and not anulado;
  if not found then raise exception 'Solo puede quitar sus propios mensajes.'; end if;
end $$;

-- Conversaciones del usuario: general + una por cada compañero, con el último mensaje y cuántos no ha leído
create or replace function chat_conversaciones() returns jsonb
language sql stable security definer set search_path = public as $$
  with yo as (select usuario_actual() u),
  canales as (
    select 'general'::text canal, null::uuid persona_id, 'General (todos)'::text nombre, null::text rol
    union all
    select _canal_dm(yo.u, x.id), x.id, x.nombre_completo, x.rol from usuarios x, yo where x.activo and x.rol <> 'proveedor' and x.id <> yo.u)
  select case when rol_actual() is null or rol_actual() = 'proveedor' then '[]'::jsonb else coalesce(jsonb_agg(jsonb_build_object(
           'canal', c.canal, 'persona_id', c.persona_id, 'nombre', c.nombre, 'rol', c.rol,
           'ultimo', (select jsonb_build_object('texto', case when m.anulado then '(mensaje quitado)' else left(m.texto, 80) end, 'en', m.creado_en, 'autor_id', m.autor_id)
                        from chat_mensajes m where m.canal = c.canal order by m.creado_en desc limit 1),
           'sin_leer', (select count(*) from chat_mensajes m, yo where m.canal = c.canal and not m.anulado and m.autor_id <> yo.u
                          and m.creado_en > coalesce((select leido_hasta from chat_lecturas l where l.usuario_id = yo.u and l.canal = c.canal), '-infinity'::timestamptz)))
         order by c.persona_id is not null, c.nombre), '[]') end
    from canales c
$$;

create or replace view v_chat_mensajes as
select m.id, m.canal, m.autor_id, u.nombre_completo as autor, u.rol as autor_rol,
       case when m.anulado then null else m.texto end as texto, m.anulado, m.creado_en
  from chat_mensajes m join usuarios u on u.id = m.autor_id
 where (select chat_permitido(m.canal));
grant select on v_chat_mensajes to authenticated;

do $$
declare f text;
begin
  foreach f in array array['chat_enviar(text,text)','chat_marcar_leido(text)','chat_anular(uuid)','chat_conversaciones()','chat_permitido(text)','_canal_dm(uuid,uuid)','registrar_acta_entrega(jsonb)'] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
notify pgrst, 'reload schema';
