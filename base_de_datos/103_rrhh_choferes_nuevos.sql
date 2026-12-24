-- 103: RRHH, choferes nuevos y revisiones 360 para técnicos de montacargas (tanda del 24-dic-2026).
-- Ejecutar en Supabase → SQL Editor, después del 102. Se puede correr más de una vez.
--  1. Rol «Recursos humanos» (rrhh): ve las actas de los controlistas (sin crearlas ni cambiarlas) y maneja
--     el módulo de CHOFERES NUEVOS: registro de cada postulante y su proceso (entrevista, prueba de manejo,
--     documentos, inducción, listo), con fechas para la agenda, unidad separada para su ingreso y su ficha de chofer.
--  2. Acta de ENTREGA a un chofer nuevo: su proceso pasa solo a «Asignado» con la unidad y la fecha de ingreso.
--     Acta de RECEPCIÓN: la unidad queda SIN chofer (antes solo si era el mismo chofer).
--     La sincronización de flota ya no deshace lo que hizo el acta: solo cambia el chofer cuando el sistema
--     de flota trae un chofer distinto al que traía la vez anterior.
--  3. Permiso extra «Ver revisiones 360 de montacargas» (para técnicos como los de montacargas): solo consulta.
-- No cambia ni borra datos existentes.

do $$ begin
  if to_regclass('public.v_estado_tecnicos') is null then raise exception 'Primero ejecute el 102 (personitas).'; end if;
end $$;

-- ------------------------------------------------- 1. Rol, permisos y listas
alter table usuarios drop constraint if exists usuarios_rol_check;
alter table usuarios add constraint usuarios_rol_check check (rol in ('maestro','gerente','supervisor','bodega','tecnico','compras','controlista','proveedor',
  'lider_taller','ventas','coordinador_flota','operador_montacargas','supervisor_montacargas','jefe_montacargas','analista','solumar','bodega_soldadura','rrhh'));
comment on column usuarios.rol is 'maestro | gerente (todo menos Maestros, usuarios y parámetros) | supervisor | bodega (bodega matriz) | tecnico | compras | controlista | proveedor | lider_taller | ventas | coordinador_flota (solo consulta) | operador_montacargas | supervisor_montacargas | jefe_montacargas | analista | solumar | bodega_soldadura | rrhh (103: choferes nuevos y consulta de actas)';

alter table usuarios drop constraint if exists usuarios_permisos_extra_check;
alter table usuarios add constraint usuarios_permisos_extra_check check (permisos_extra <@ array['bodega_soldadura','bodega','aprobar_ajustes','gestion_personal','ver_costos',
  'editar_catalogos','compras','actas','aprobar_cambios_bodega','ventas','cartera','montacargas','lineas_ot','rrhh','revisiones_360']);

CREATE OR REPLACE FUNCTION public.tiene_permiso(p_permiso text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce((
    select u.rol = 'maestro'
        or p_permiso = any(u.permisos_extra)
        or (u.rol = 'gerente' and p_permiso in ('operar_ot','gestion_personal','actas','ver_costos','aprobar_cambios_bodega','ventas','cartera','bodega','compras','montacargas','lineas_ot','bodega_soldadura','rrhh'))
        or (u.rol = 'supervisor' and p_permiso in ('operar_ot','gestion_personal','actas'))
        or (u.rol = 'lider_taller' and p_permiso in ('operar_ot'))
        or (u.rol = 'bodega' and p_permiso in ('bodega'))
        or (u.rol = 'bodega_soldadura' and p_permiso in ('bodega_soldadura'))
        or (u.rol = 'compras' and p_permiso in ('compras'))
        or (u.rol = 'controlista' and p_permiso in ('actas'))
        or (u.rol = 'ventas' and p_permiso in ('ventas','lineas_ot'))
        or (u.rol = 'jefe_montacargas' and p_permiso in ('operar_ot','montacargas'))
        or (u.rol = 'rrhh' and p_permiso in ('rrhh'))
      from usuarios u where u.id = usuario_actual() and u.activo and u.rol <> 'proveedor'), false)
$function$;

-- Numeración CN-2026-00001 para los choferes nuevos
do $$ declare d text; begin
  select pg_get_constraintdef(oid) into d from pg_constraint where conrelid = 'contadores_documento'::regclass and conname = 'contadores_documento_tipo_documento_check';
  if d is not null and position('''CN''' in d) = 0 then
    alter table contadores_documento drop constraint contadores_documento_tipo_documento_check;
    execute 'alter table contadores_documento add constraint contadores_documento_tipo_documento_check ' || replace(d, 'ARRAY[', 'ARRAY[''CN''::text, ');
  end if;
end $$;

-- Lista de documentos que se piden al chofer nuevo (se cambia en Maestros → Listas)
do $$ declare d text; begin
  select pg_get_constraintdef(oid) into d from pg_constraint where conrelid = 'listas_valores'::regclass and conname = 'listas_valores_lista_check';
  if d is not null and position('documento_chofer_nuevo' in d) = 0 then
    alter table listas_valores drop constraint listas_valores_lista_check;
    execute 'alter table listas_valores add constraint listas_valores_lista_check ' || replace(d, 'ARRAY[', 'ARRAY[''documento_chofer_nuevo''::text, ');
  end if;
end $$;
insert into listas_valores (lista, valor, descripcion, orden)
select 'documento_chofer_nuevo', v, dsc, o from (values
  ('Cédula', 'Copia a color de la cédula', 1),
  ('Licencia de conducir', 'Tipo de licencia acorde a la unidad y vigente', 2),
  ('Puntos de licencia (ANT)', 'Consulta de puntos y multas en la ANT', 3),
  ('Récord policial', 'Certificado de antecedentes penales', 4),
  ('Certificado médico', 'Examen médico ocupacional', 5),
  ('Hoja de vida y referencias', 'Con referencias laborales verificadas', 6),
  ('Contrato firmado', 'Contrato de trabajo firmado', 7),
  ('Aviso de entrada IESS', 'Afiliación al IESS', 8)) x(v, dsc, o)
where not exists (select 1 from listas_valores where lista = 'documento_chofer_nuevo');

insert into configuracion (clave, valor, tipo_dato, descripcion) values
  ('dias_periodo_prueba_chofer', '90', 'numero', 'Choferes nuevos (103): días del período de prueba desde la fecha de ingreso (la agenda avisa el seguimiento a los 30 días y el fin de la prueba).')
on conflict (clave) do nothing;

-- ------------------------------------------------- 2. Choferes nuevos
create table if not exists choferes_nuevos (
  id                    uuid primary key default gen_random_uuid(),
  numero                text unique,
  cedula                text not null check (length(trim(cedula)) >= 10),
  nombres               text not null check (length(trim(nombres)) > 1),
  apellidos             text,
  telefono              text,
  correo                text,
  ciudad                text,
  fuente                text check (fuente in ('referido','redes_sociales','bolsa_empleo','hoja_de_vida','reingreso','otro')),
  referido_por          text,
  tipo_licencia         text,
  licencia_vence        date,
  experiencia_anios     numeric(4,1),
  etapa                 text not null default 'postulante'
                        check (etapa in ('postulante','entrevista','prueba_manejo','documentos','induccion','listo','asignado','descartado')),
  etapa_en              timestamptz not null default now(),
  entrevista_fecha      timestamptz,
  entrevista_resultado  text check (entrevista_resultado in ('aprobado','no_aprobado')),
  entrevista_nota       text,
  prueba_fecha          timestamptz,
  prueba_resultado      text check (prueba_resultado in ('aprobado','no_aprobado')),
  prueba_nota           text,
  documentos            jsonb not null default '{}'::jsonb,
  induccion_fecha       timestamptz,
  induccion_ok          boolean not null default false,
  fecha_ingreso         date,
  vehiculo_reservado_id uuid references vehiculos(id),
  conductor_id          uuid references conductores(id),
  vehiculo_asignado_id  uuid references vehiculos(id),
  acta_entrega_id       uuid references actas_entrega(id),
  asignado_en           timestamptz,
  descartado_motivo     text,
  observaciones         text,
  anulado               boolean not null default false,
  anulado_motivo        text,
  anulado_por           uuid references usuarios(id),
  anulado_en            timestamptz,
  creado_en             timestamptz not null default now(),
  creado_por            uuid references usuarios(id) default usuario_actual(),
  actualizado_en        timestamptz,
  actualizado_por       uuid references usuarios(id)
);
comment on table choferes_nuevos is '103: choferes nuevos por contratación (módulo RRHH). Etapas: postulante → entrevista → prueba_manejo → documentos → induccion → listo → asignado (lo pone el acta de entrega) | descartado (con motivo). documentos = {"Cédula": true, …} según la lista documento_chofer_nuevo. vehiculo_reservado_id = unidad separada para su ingreso.';
create unique index if not exists choferes_nuevos_cedula_activa on choferes_nuevos (cedula) where not anulado and etapa not in ('descartado','asignado');
create unique index if not exists choferes_nuevos_unidad_reservada on choferes_nuevos (vehiculo_reservado_id) where vehiculo_reservado_id is not null and not anulado;

alter table choferes_nuevos enable row level security;
drop policy if exists leer on choferes_nuevos;
create policy leer on choferes_nuevos for select to authenticated using ((select tiene_permiso('rrhh')));
grant select on choferes_nuevos to authenticated;
-- Se escribe solo con las funciones de abajo (no hay políticas de insertar ni cambiar)

drop trigger if exists t0_sin_borrar on choferes_nuevos;
create trigger t0_sin_borrar before delete on choferes_nuevos for each row execute function tg_prohibir_borrado();
drop trigger if exists t1_columnas_comunes on choferes_nuevos;
create trigger t1_columnas_comunes before insert or update on choferes_nuevos for each row execute function tg_columnas_comunes();
drop trigger if exists t2_anulacion on choferes_nuevos;
create trigger t2_anulacion before update on choferes_nuevos for each row execute function tg_anulacion();
drop trigger if exists t9_auditoria on choferes_nuevos;
create trigger t9_auditoria after insert or update on choferes_nuevos for each row execute function tg_auditoria();

create or replace function _rrhh_exigir() returns void language plpgsql stable security definer set search_path = public as $$
begin
  if not tiene_permiso('rrhh') then raise exception 'Los choferes nuevos los maneja Recursos humanos.'; end if;
end $$;

/** Crea o actualiza un chofer nuevo (datos, fechas de la agenda, resultados, documentos e inducción). */
create or replace function guardar_chofer_nuevo(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v choferes_nuevos; v_id uuid := nullif(p->>'id', '')::uuid; v_ced text := regexp_replace(coalesce(p->>'cedula', ''), '\D', '', 'g');
begin
  perform _rrhh_exigir();
  if length(v_ced) < 10 then raise exception 'La cédula debe tener 10 dígitos.'; end if;
  if length(trim(coalesce(p->>'nombres', ''))) < 2 then raise exception 'Escriba los nombres.'; end if;
  if exists (select 1 from choferes_nuevos where cedula = v_ced and not anulado and etapa not in ('descartado','asignado') and id is distinct from v_id) then
    raise exception 'Ya hay un chofer nuevo en proceso con la cédula %.', v_ced; end if;
  if v_id is null then
    insert into choferes_nuevos (numero, cedula, nombres) values (siguiente_numero('CN'), v_ced, upper(trim(p->>'nombres'))) returning * into v;
  else
    select * into v from choferes_nuevos where id = v_id for update;
    if v.id is null then raise exception 'Chofer nuevo no encontrado.'; end if;
    if v.anulado then raise exception 'Este registro está anulado.'; end if;
  end if;
  update choferes_nuevos set
    cedula = v_ced, nombres = upper(trim(p->>'nombres')), apellidos = nullif(upper(trim(p->>'apellidos')), ''),
    telefono = nullif(trim(p->>'telefono'), ''), correo = nullif(lower(trim(p->>'correo')), ''), ciudad = nullif(trim(p->>'ciudad'), ''),
    fuente = nullif(p->>'fuente', ''), referido_por = nullif(trim(p->>'referido_por'), ''),
    tipo_licencia = nullif(upper(trim(p->>'tipo_licencia')), ''), licencia_vence = nullif(p->>'licencia_vence', '')::date,
    experiencia_anios = _num(p->>'experiencia_anios'),
    entrevista_fecha = nullif(p->>'entrevista_fecha', '')::timestamptz, entrevista_resultado = nullif(p->>'entrevista_resultado', ''), entrevista_nota = nullif(trim(p->>'entrevista_nota'), ''),
    prueba_fecha = nullif(p->>'prueba_fecha', '')::timestamptz, prueba_resultado = nullif(p->>'prueba_resultado', ''), prueba_nota = nullif(trim(p->>'prueba_nota'), ''),
    documentos = coalesce(p->'documentos', documentos),
    induccion_fecha = nullif(p->>'induccion_fecha', '')::timestamptz, induccion_ok = coalesce((p->>'induccion_ok')::boolean, induccion_ok),
    fecha_ingreso = nullif(p->>'fecha_ingreso', '')::date, observaciones = nullif(trim(p->>'observaciones'), '')
   where id = v.id;
  return v.id;
end $$;

/** Qué le falta para estar «listo» (vacío = nada). */
create or replace function _chofer_nuevo_faltantes(v choferes_nuevos) returns text[]
language sql stable security definer set search_path = public as $$
  select array_remove(array[
    case when v.entrevista_resultado is distinct from 'aprobado' then 'entrevista aprobada' end,
    case when v.prueba_resultado is distinct from 'aprobado' then 'prueba de manejo aprobada' end,
    case when not v.induccion_ok then 'inducción' end,
    case when v.licencia_vence is not null and v.licencia_vence < current_date then 'licencia vigente' end]
    || coalesce((select array_agg('documento: ' || l.valor order by l.orden) from listas_valores l
                  where l.lista = 'documento_chofer_nuevo' and l.activo and coalesce((v.documentos->>l.valor)::boolean, false) = false), '{}'), null)
$$;

/** Mueve el chofer nuevo de etapa. «listo» exige todo lo del proceso; «descartado» exige motivo; «asignado» lo pone el acta de entrega. */
create or replace function mover_chofer_nuevo(p_id uuid, p_etapa text, p_motivo text default null) returns void
language plpgsql security definer set search_path = public as $$
declare v choferes_nuevos; f text[];
begin
  perform _rrhh_exigir();
  select * into v from choferes_nuevos where id = p_id for update;
  if v.id is null or v.anulado then raise exception 'Chofer nuevo no encontrado.'; end if;
  if v.etapa = 'asignado' then raise exception 'Ya tiene unidad asignada por acta de entrega.'; end if;
  if p_etapa = 'asignado' then raise exception 'Pasa a «Asignado» solo cuando el controlista hace el acta de entrega de la unidad.'; end if;
  if p_etapa not in ('postulante','entrevista','prueba_manejo','documentos','induccion','listo','descartado') then raise exception 'Etapa no válida.'; end if;
  if p_etapa = 'descartado' and length(trim(coalesce(p_motivo, ''))) < 3 then raise exception 'Escriba por qué se descarta.'; end if;
  if p_etapa = 'listo' then
    f := _chofer_nuevo_faltantes(v);
    if array_length(f, 1) > 0 then raise exception 'Le falta: %.', array_to_string(f, ', '); end if;
  end if;
  update choferes_nuevos set etapa = p_etapa, etapa_en = now(),
         descartado_motivo = case when p_etapa = 'descartado' then trim(p_motivo) else null end,
         vehiculo_reservado_id = case when p_etapa = 'descartado' then null else vehiculo_reservado_id end
   where id = p_id;
end $$;

/** Separa (o libera, con null) una unidad propia sin chofer para el ingreso del chofer nuevo. */
create or replace function reservar_unidad_chofer_nuevo(p_id uuid, p_vehiculo uuid) returns void
language plpgsql security definer set search_path = public as $$
declare v choferes_nuevos; ve vehiculos; otro text;
begin
  perform _rrhh_exigir();
  select * into v from choferes_nuevos where id = p_id for update;
  if v.id is null or v.anulado then raise exception 'Chofer nuevo no encontrado.'; end if;
  if v.etapa in ('asignado','descartado') then raise exception 'Este chofer ya no está en proceso.'; end if;
  if p_vehiculo is not null then
    select * into ve from vehiculos where id = p_vehiculo;
    if ve.id is null then raise exception 'Unidad no encontrada.'; end if;
    if ve.propiedad is distinct from 'propio' or _es_montacargas(ve.id) then raise exception 'Solo se separan camiones propios.'; end if;
    if ve.conductor_asignado_id is not null then raise exception 'La unidad % ya tiene chofer.', ve.codigo; end if;
    select numero || ' · ' || nombres into otro from choferes_nuevos where vehiculo_reservado_id = p_vehiculo and id <> p_id and not anulado;
    if otro is not null then raise exception 'La unidad % ya está separada para %.', ve.codigo, otro; end if;
  end if;
  update choferes_nuevos set vehiculo_reservado_id = p_vehiculo where id = p_id;
end $$;

/** Crea la ficha de chofer (tabla conductores) del chofer nuevo, para que el controlista pueda hacerle el acta de entrega.
    Si ya existe un chofer con esa cédula, solo lo enlaza. */
create or replace function crear_conductor_chofer_nuevo(p_id uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare v choferes_nuevos; c uuid;
begin
  perform _rrhh_exigir();
  select * into v from choferes_nuevos where id = p_id for update;
  if v.id is null or v.anulado then raise exception 'Chofer nuevo no encontrado.'; end if;
  if v.etapa = 'descartado' then raise exception 'Está descartado.'; end if;
  select id into c from conductores where cedula = v.cedula;
  if c is null then
    insert into conductores (cedula, nombres, apellidos, telefono, tipo_licencia, licencia_vence, activo)
    values (v.cedula, v.nombres, coalesce(v.apellidos, ''), v.telefono, v.tipo_licencia, v.licencia_vence, true) returning id into c;
  else
    update conductores set activo = true, telefono = coalesce(telefono, v.telefono), tipo_licencia = coalesce(tipo_licencia, v.tipo_licencia),
           licencia_vence = coalesce(v.licencia_vence, licencia_vence) where id = c;
  end if;
  update choferes_nuevos set conductor_id = c where id = p_id;
  return c;
end $$;

create or replace function anular_chofer_nuevo(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform _rrhh_exigir();
  if length(trim(coalesce(p_motivo, ''))) < 3 then raise exception 'Escriba el motivo de la anulación.'; end if;
  update choferes_nuevos set anulado = true, anulado_motivo = trim(p_motivo), vehiculo_reservado_id = null where id = p_id and not anulado;
  if not found then raise exception 'No se encontró o ya estaba anulado.'; end if;
end $$;

do $$ declare f text; begin
  foreach f in array array['guardar_chofer_nuevo(jsonb)','mover_chofer_nuevo(uuid,text,text)','reservar_unidad_chofer_nuevo(uuid,uuid)',
                           'crear_conductor_chofer_nuevo(uuid)','anular_chofer_nuevo(uuid,text)'] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

-- El acta de ENTREGA al chofer nuevo cierra su proceso: queda «asignado» con la unidad y la fecha de ingreso.
-- Si la unidad estaba separada para otro chofer nuevo, esa separación se libera (la unidad ya tiene chofer).
create or replace function tg_acta_entrega_chofer_nuevo() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_ced text;
begin
  if new.anulado then return new; end if;
  select cedula into v_ced from conductores where id = new.conductor_id;
  update choferes_nuevos set etapa = 'asignado', etapa_en = now(), conductor_id = new.conductor_id, vehiculo_asignado_id = new.vehiculo_id,
         acta_entrega_id = new.id, asignado_en = now(), vehiculo_reservado_id = null,
         fecha_ingreso = coalesce(fecha_ingreso, (new.fecha_hora at time zone 'America/Guayaquil')::date)
   where not anulado and etapa not in ('asignado','descartado') and (conductor_id = new.conductor_id or cedula = v_ced);
  update choferes_nuevos set vehiculo_reservado_id = null,
         observaciones = trim(coalesce(observaciones, '') || ' · La unidad separada se entregó a otro chofer en el acta ' || new.numero || '.')
   where vehiculo_reservado_id = new.vehiculo_id and not anulado;
  return new;
end $$;
drop trigger if exists t6_chofer_nuevo on actas_entrega;
create trigger t6_chofer_nuevo after insert on actas_entrega for each row execute function tg_acta_entrega_chofer_nuevo();

-- Vista con todo lo que usa la pantalla (agenda incluida)
create or replace view v_choferes_nuevos as
select c.*, coalesce(c.apellidos || ' ', '') || c.nombres as nombre_completo,
       vr.codigo as reservada_codigo, vr.placa as reservada_placa, va.codigo as asignada_codigo, va.placa as asignada_placa,
       ae.numero as acta_numero, co.cedula is not null as tiene_ficha_chofer,
       (select count(*) from listas_valores l where l.lista = 'documento_chofer_nuevo' and l.activo) as documentos_total,
       (select count(*) from listas_valores l where l.lista = 'documento_chofer_nuevo' and l.activo and coalesce((c.documentos->>l.valor)::boolean, false)) as documentos_ok,
       _chofer_nuevo_faltantes(c) as faltantes,
       case when c.fecha_ingreso is not null then c.fecha_ingreso + (select coalesce(nullif(valor, '')::int, 90) from configuracion where clave = 'dias_periodo_prueba_chofer') end as fin_prueba,
       (now()::date - (c.etapa_en at time zone 'America/Guayaquil')::date) as dias_en_etapa
  from choferes_nuevos c
  left join vehiculos vr on vr.id = c.vehiculo_reservado_id
  left join vehiculos va on va.id = c.vehiculo_asignado_id
  left join actas_entrega ae on ae.id = c.acta_entrega_id
  left join conductores co on co.id = c.conductor_id
 where (select tiene_permiso('rrhh'));
grant select on v_choferes_nuevos to authenticated;

-- Camiones propios sin chofer (para separar a los nuevos ingresos)
create or replace view v_unidades_para_nuevos as
select ve.id, ve.codigo, ve.placa, ve.marca, ve.modelo, ve.anio, ve.estado, tv.nombre as tipo,
       cn.id as reservada_para_id, cn.numero as reservada_para_numero, coalesce(cn.apellidos || ' ', '') || cn.nombres as reservada_para
  from vehiculos ve
  left join tipos_vehiculo tv on tv.id = ve.tipo_vehiculo_id
  left join choferes_nuevos cn on cn.vehiculo_reservado_id = ve.id and not cn.anulado
 where ve.propiedad = 'propio' and ve.conductor_asignado_id is null and ve.estado in ('activo','disponible')
   and coalesce(tv.diagrama, '') <> 'montacargas' and (select tiene_permiso('rrhh'));
grant select on v_unidades_para_nuevos to authenticated;

-- RRHH también lee las novedades de las actas (las demás tablas de actas ya las lee cualquier usuario interno)
drop policy if exists leer on actas_novedades;
create policy leer on actas_novedades for select to authenticated
  using ((select tiene_permiso('actas')) or (select tiene_permiso('operar_ot')) or (select tiene_permiso('gestion_personal')) or (select tiene_permiso('rrhh')));

-- ------------------------------------------------- 3. Actas y chofer de la unidad
-- Recepción: la unidad queda sin chofer (cualquiera que fuera). Entrega: queda con el chofer del acta (como antes).
do $$ declare d text; begin
  select pg_get_functiondef('registrar_acta_completa(text,jsonb)'::regprocedure) into d;
  if position('conductor_asignado_id = null where id = v_veh.id and conductor_asignado_id = v_cond.id;' in d) > 0 then
    execute replace(d, 'conductor_asignado_id = null where id = v_veh.id and conductor_asignado_id = v_cond.id;',
                       'conductor_asignado_id = null where id = v_veh.id and conductor_asignado_id is not null;');
  end if;
end $$;

do $$ declare d text; begin
  select pg_get_functiondef(p.oid) into d from pg_proc p where p.proname = 'firmar_acta' and p.pronamespace = 'public'::regnamespace limit 1;
  if d is not null and position('conductor_asignado_id = null where id = v_veh and conductor_asignado_id = v_cond;' in d) > 0 then
    execute replace(d, 'conductor_asignado_id = null where id = v_veh and conductor_asignado_id = v_cond;',
                       'conductor_asignado_id = null where id = v_veh and conductor_asignado_id is not null;');
  end if;
end $$;

-- Flota: recordar el último chofer que trajo el sistema de flota para no deshacer lo que hizo un acta
alter table vehiculos add column if not exists conductor_flota_id uuid references conductores(id);
comment on column vehiculos.conductor_flota_id is '103: último chofer que trajo la sincronización de flota. La sincronización cambia el chofer de la unidad solo si el sistema de flota trae uno distinto a este (así no deshace el acta de entrega o recepción hecha en el taller).';
update vehiculos set conductor_flota_id = conductor_asignado_id where conductor_flota_id is null and conductor_asignado_id is not null;

-- Acepta saltos de línea de Windows (\r\n) y espacios de más: así funciona aunque el 041 se haya pegado desde Windows
do $$ declare d text; p text := 'conductor_asignado_id\s*=\s*v_cond(\s*?)(\r?\n)(\s*)where\s+id\s*=\s*antes\.id'; begin
  select pg_get_functiondef('sincronizar_flota(jsonb,text)'::regprocedure) into d;
  if position('conductor_flota_id' in d) > 0 then return; end if;
  if d !~ p then
    raise exception 'No se pudo ajustar sincronizar_flota. Copie este texto y envíelo al programador: %',
      coalesce(substring(d from position('lectura_actual_fecha = case' in d) for 260), left(d, 200));
  end if;
  execute regexp_replace(d, p,
    'conductor_asignado_id = case when v_cond is distinct from antes.conductor_flota_id then v_cond else antes.conductor_asignado_id end,\2        conductor_flota_id = v_cond\1\2\3where id = antes.id');
end $$;

-- ------------------------------------------------- 4. Revisiones 360 de montacargas: permiso de solo consulta
drop policy if exists leer on mc_inspecciones;
create policy leer on mc_inspecciones for select to authenticated
  using (tiene_permiso('montacargas') or tiene_permiso('operar_ot') or rol_actual() = 'solumar' or tiene_permiso('revisiones_360')
         or operador_id = usuario_actual() or asignado_id = usuario_actual());

notify pgrst, 'reload schema';
select 'Listo 103: rol RRHH con choferes nuevos, actas que cambian el chofer y revisiones 360 para técnicos de montacargas.' as resultado;
