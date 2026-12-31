-- 133: supervisor de reemplazo, horas en h:mm en el tempario, unidades de medida y cambiar el trabajo en la OT.
--  1) Supervisor de reemplazo: en la asistencia se marca «Supervisor de reemplazo» al técnico que cubre al supervisor.
--     Ese día cuenta al 100 % en su productividad (horas estándar = horas presentes, no se le cuentan trabajos ni
--     imprevistos de ese día) SIEMPRE QUE uno de los supervisores titulares esté libre ese día (día libre, vacaciones,
--     licencia, falta, no programado o una ausencia aprobada que no sea un permiso por horas). Los supervisores
--     titulares se marcan en Maestros → Técnicos («Supervisor de taller titular»).
--  3) Unidades de medida: tabla unidades_medida (Maestros) con UND, LT, GL, KG, M, M2 y las que ya se usaban.
--  4) Cambiar el trabajo (la intervención) de una línea de la OT sin anularla: cambiar_intervencion_trabajo().
-- Ejecutar después del 132. Se puede repetir sin daño.
set statement_timeout = 0;

-- ======================================================================= 1) Supervisor de reemplazo
alter table asistencia add column if not exists supervisor_reemplazo boolean not null default false;
alter table asistencia add column if not exists reemplazo_autorizado boolean not null default false;
alter table tecnicos add column if not exists supervisor_titular boolean not null default false;
comment on column asistencia.supervisor_reemplazo is '133: ese día cubrió al supervisor (cuenta al 100 % si un supervisor titular está libre).';
comment on column asistencia.reemplazo_autorizado is '133: el maestro autorizó el reemplazo aunque no conste libre un supervisor titular (días cargados por pedido del dueño).';
comment on column tecnicos.supervisor_titular is '133: supervisor de taller titular; cuando está libre, otro técnico lo reemplaza.';

-- Los supervisores titulares se marcan en Maestros → Técnicos (o con el script privado de la entrega).

-- ¿Está libre algún supervisor titular ese día?
create or replace function _titular_libre(p_fecha date) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from tecnicos s
     where s.supervisor_titular and s.activo
       and (exists (select 1 from asistencia a where a.tecnico_id = s.id and a.fecha = p_fecha
                       and a.estado in ('dia_libre','vacaciones','licencia_medica','falta','no_programado'))
            or exists (select 1 from ausencias u where u.tecnico_id = s.id and not u.anulado and u.estado = 'aprobado'
                          and p_fecha between u.desde and u.hasta and u.tipo <> 'permiso')))
$$;

-- ¿Ese día de asistencia cuenta como reemplazo (al 100 %)?
create or replace function _dia_reemplazo(a asistencia) returns boolean
language sql stable security definer set search_path = public as $$
  select a.supervisor_reemplazo and a.estado in ('presente','atraso','permiso') and (a.reemplazo_autorizado or _titular_libre(a.fecha))
$$;

create or replace function guardar_asistencia(p_fecha date, p_filas jsonb) returns integer
language plpgsql security definer set search_path = public as $$
declare f jsonb; n int := 0; v_turno turnos; v_horas numeric; v_estado text; v_ent time; v_sal time; v_desc numeric; v_fer boolean; v_reemp boolean;
begin
  if not tiene_permiso('gestion_personal') then raise exception 'Solo el supervisor registra la asistencia.'; end if;
  if p_fecha is null then raise exception 'Falta la fecha.'; end if;
  if p_fecha > (now() at time zone 'America/Guayaquil')::date then raise exception 'No se registra asistencia de días futuros.'; end if;
  v_fer := exists (select 1 from feriados where fecha = p_fecha and activo);
  for f in select * from jsonb_array_elements(coalesce(p_filas, '[]'::jsonb)) loop
    v_estado := f->>'estado';
    if v_estado not in ('presente','atraso','falta','permiso','dia_libre','vacaciones','licencia_medica','no_programado') then
      raise exception 'Estado no válido: %', v_estado;
    end if;
    select * into v_turno from turnos where id = nullif(f->>'turno_id', '')::uuid;
    v_ent := nullif(f->>'hora_entrada', '')::time; v_sal := nullif(f->>'hora_salida', '')::time;
    v_desc := coalesce(_num(f->>'horas_descuento'), 0);
    v_reemp := coalesce((f->>'supervisor_reemplazo')::boolean, false) and v_estado in ('presente','atraso','permiso');
    if v_estado in ('presente','atraso','permiso') then
      if v_ent is not null and v_sal is not null then v_horas := horas_turno(v_ent, v_sal, coalesce(v_turno.descanso_min, 0));
      elsif v_turno.id is not null then v_horas := horas_turno(v_turno.hora_inicio, v_turno.hora_fin, v_turno.descanso_min);
      else v_horas := coalesce((select jornada_horas from tecnicos where id = (f->>'tecnico_id')::uuid), 8); end if;
      v_horas := greatest(v_horas - v_desc, 0);
    else
      v_horas := 0;
    end if;
    insert into asistencia (fecha, tecnico_id, estado, turno_id, hora_entrada, hora_salida, horas_descuento, horas_presentes, feriado, comentario, supervisor_reemplazo)
    values (p_fecha, (f->>'tecnico_id')::uuid, v_estado, v_turno.id, v_ent, v_sal, v_desc, v_horas, v_fer, nullif(trim(f->>'comentario'), ''), v_reemp)
    on conflict (fecha, tecnico_id) do update set estado = excluded.estado, turno_id = excluded.turno_id, hora_entrada = excluded.hora_entrada,
      hora_salida = excluded.hora_salida, horas_descuento = excluded.horas_descuento, horas_presentes = excluded.horas_presentes,
      feriado = excluded.feriado, comentario = excluded.comentario, supervisor_reemplazo = excluded.supervisor_reemplazo,
      reemplazo_autorizado = asistencia.reemplazo_autorizado and excluded.supervisor_reemplazo;
    n := n + 1;
  end loop;
  return n;
end $$;

-- Productividad: los días de reemplazo valen sus horas presentes (100 %) y no se cuentan sus trabajos ni imprevistos
create or replace function utilizacion_personal(p_desde date, p_hasta date) returns table (
  tecnico_id uuid, codigo text, nombres text, especialidad text, horas_presentes numeric, horas_estandar numeric, utilizacion numeric,
  dias_presente bigint, faltas bigint, atrasos bigint, imprevistos_min numeric)
language sql stable security definer set search_path = public as $$
  select t.id, t.codigo, t.nombres, t.especialidad,
         coalesce(a.hp, 0), coalesce(e.he, 0) + coalesce(a.hr, 0),
         case when coalesce(a.hp, 0) > 0 then round((coalesce(e.he, 0) + coalesce(a.hr, 0) + coalesce(i.mins, 0) / 60.0) / a.hp * 100, 1) end,
         coalesce(a.dp, 0), coalesce(a.fa, 0), coalesce(a.at, 0), coalesce(i.mins, 0)
    from tecnicos t
    left join lateral (select sum(s.horas_presentes) hp, count(*) filter (where s.estado in ('presente','atraso','permiso')) dp,
                              count(*) filter (where s.estado = 'falta') fa, count(*) filter (where s.estado = 'atraso') at,
                              sum(s.horas_presentes) filter (where _dia_reemplazo(s)) hr,
                              array_agg(s.fecha) filter (where _dia_reemplazo(s)) dr
                         from asistencia s where s.tecnico_id = t.id and s.fecha between p_desde and p_hasta) a on true
    left join lateral (select sum(tt.horas) he from ot_trabajo_tecnicos tt join ot_trabajos tr on tr.id = tt.trabajo_id
                        where tt.tecnico_id = t.id and not tt.anulado and not tr.anulado and tr.estado = 'terminado'
                          and (tr.terminado_en at time zone 'America/Guayaquil')::date between p_desde and p_hasta
                          and not ((tr.terminado_en at time zone 'America/Guayaquil')::date = any (coalesce(a.dr, '{}')))) e on true
    left join lateral (select sum(im.minutos) mins from ot_imprevistos im
                        where im.tecnico_id = t.id and not im.anulado and im.estado = 'aprobado'
                          and (im.creado_en at time zone 'America/Guayaquil')::date between p_desde and p_hasta
                          and not ((im.creado_en at time zone 'America/Guayaquil')::date = any (coalesce(a.dr, '{}')))) i on true
   where t.activo and t.tipo_personal = 'tecnico' and (tiene_permiso('gestion_personal') or t.id = tecnico_actual())
   order by t.codigo
$$;

create or replace function produccion_tecnico(p_tecnico uuid, p_desde date, p_hasta date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v uuid := _tecnico_consulta(p_tecnico); r jsonb;
begin
  with dias as (select d::date f from generate_series(p_desde, p_hasta, interval '1 day') d),
  he as (select (tr.terminado_en at time zone 'America/Guayaquil')::date f, sum(tt.horas) h, count(distinct tr.id) n
           from ot_trabajo_tecnicos tt join ot_trabajos tr on tr.id = tt.trabajo_id
          where tt.tecnico_id = v and not tt.anulado and not tr.anulado and tr.estado = 'terminado'
            and (tr.terminado_en at time zone 'America/Guayaquil')::date between p_desde and p_hasta group by 1),
  im as (select (creado_en at time zone 'America/Guayaquil')::date f, sum(minutos) / 60.0 h from ot_imprevistos
          where tecnico_id = v and not anulado and estado = 'aprobado' and (creado_en at time zone 'America/Guayaquil')::date between p_desde and p_hasta group by 1),
  asi as (select s.fecha f, s.horas_presentes h, s.estado, _dia_reemplazo(s) reemp from asistencia s where s.tecnico_id = v and s.fecha between p_desde and p_hasta),
  x as (select d.f, coalesce(asi.reemp, false) reemplazo,
               case when asi.reemp then round(coalesce(asi.h, 0), 2) else round(coalesce(he.h, 0), 2) end horas,
               case when asi.reemp then 0 else coalesce(he.n, 0) end trabajos,
               case when asi.reemp then 0 else round(coalesce(im.h, 0), 2) end imprevistos, asi.h presentes, asi.estado
          from dias d left join he on he.f = d.f left join im on im.f = d.f left join asi on asi.f = d.f)
  select jsonb_build_object(
    'tecnico', (select jsonb_build_object('id', id, 'codigo', codigo, 'nombres', nombres, 'especialidad', especialidad) from tecnicos where id = v),
    'dias', coalesce(jsonb_agg(jsonb_build_object('fecha', f, 'horas', horas, 'trabajos', trabajos, 'imprevistos', imprevistos, 'presentes', presentes,
                                                  'estado', estado, 'reemplazo', reemplazo) order by f), '[]'),
    'horas', coalesce(sum(horas), 0), 'trabajos', coalesce(sum(trabajos), 0), 'imprevistos', coalesce(sum(imprevistos), 0),
    'presentes', coalesce(sum(presentes), 0), 'dias_reemplazo', count(*) filter (where reemplazo),
    'utilizacion', case when coalesce(sum(presentes), 0) > 0 then round((sum(horas) + sum(imprevistos)) / sum(presentes) * 100, 1) end)
    into r from x;
  return r;
end $$;

-- Los días ya pasados del técnico que reemplazó se cargan con el script privado de la entrega (no va en el repositorio).

-- ======================================================================= 3) Unidades de medida
create table if not exists unidades_medida (
  id          uuid primary key default gen_random_uuid(),
  codigo      text not null,
  nombre      text not null,
  activo      boolean not null default true,
  orden       integer not null default 100,
  creado_en timestamptz not null default now(), creado_por uuid, actualizado_en timestamptz, actualizado_por uuid
);
create unique index if not exists unidades_medida_codigo on unidades_medida (upper(codigo));
comment on table unidades_medida is '133: unidades de medida para artículos, solicitudes de compra e insumos (Maestros → Unidades de medida). No se borran: se desactivan.';
alter table unidades_medida enable row level security;
drop policy if exists leer on unidades_medida;
create policy leer on unidades_medida for select to authenticated using ((select rol_actual()) is not null);
drop policy if exists escribir on unidades_medida;
create policy escribir on unidades_medida for all to authenticated using ((select es_maestro()) or (select tiene_permiso('editar_catalogos')))
  with check ((select es_maestro()) or (select tiene_permiso('editar_catalogos')));
grant select, insert, update on unidades_medida to authenticated;
drop trigger if exists t0_sin_borrar on unidades_medida;
create trigger t0_sin_borrar before delete on unidades_medida for each row execute function tg_prohibir_borrado();
drop trigger if exists t1_columnas_comunes on unidades_medida;
create trigger t1_columnas_comunes before insert or update on unidades_medida for each row execute function tg_columnas_comunes();
drop trigger if exists t9_auditoria on unidades_medida;
create trigger t9_auditoria after insert or update on unidades_medida for each row execute function tg_auditoria();

insert into unidades_medida (codigo, nombre, orden) values
  ('UND', 'Unidad', 1), ('LT', 'Litro', 2), ('GL', 'Galón', 3), ('KG', 'Kilogramo', 4), ('M', 'Metro', 5), ('M2', 'Metro cuadrado', 6)
on conflict do nothing;
-- las que ya usan los insumos de la bodega de soldadura también quedan en la lista
insert into unidades_medida (codigo, nombre)
select distinct upper(trim(unidad)), upper(trim(unidad)) from soldadura_articulos where coalesce(trim(unidad), '') <> ''
on conflict do nothing;

-- La solicitud de compra acepta cualquier unidad activa de la lista (antes solo UND, LT o GL)
create or replace function _medida_compra(p text) returns text
language sql immutable as $$
  select case
    when x is null or x ~ '^(U|UN|UND|UNDS|UNID|UNIDAD|UNIDADES)$' then 'UND'
    when x ~ '^(L|LT|LTS|LTR|LITRO|LITROS)$' then 'LT'
    when x ~ '^(GL|GLS|GAL|GALON|GALONES)$' then 'GL'
    when x ~ '^(KG|KGS|KILO|KILOS|KILOGRAMO|KILOGRAMOS)$' then 'KG'
    when x ~ '^(M|MT|MTS|METRO|METROS)$' then 'M'
    when x ~ '^(M2|MT2|METRO CUADRADO|METROS CUADRADOS)$' then 'M2'
    else x end
  from (select nullif(upper(translate(trim(coalesce(p, '')), 'óÓ².', 'oO2')), '') as x) t
$$;
create or replace function tg_medida_compra() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'UPDATE' and new.unidad is not distinct from old.unidad then return new; end if;
  new.unidad := _medida_compra(new.unidad);
  -- Una medida vieja que ya existe (al pasar una línea antigua a otra SC, ej. al adjudicar parcial) se respeta
  if not exists (select 1 from unidades_medida u where upper(u.codigo) = new.unidad and u.activo)
     and not exists (select 1 from compras_lineas c where c.unidad = new.unidad and c.id is distinct from new.id) then
    raise exception 'La medida «%» no está en la lista. Créela en Maestros → Unidades de medida.', new.unidad;
  end if;
  return new;
end $$;
comment on column compras_lineas.unidad is 'Medida de lo que se pide: un código de unidades_medida (UND, LT, GL, KG, M, M2…). Desde el 133; líneas anteriores pueden tener otra.';

-- ======================================================================= 4) Cambiar el trabajo de una línea de la OT
-- Antes había que anular la línea y volver a ponerla. Ahora, al editar, se elige otro trabajo del tempario del mismo
-- taller. Las horas se recalculan solas (tg_ot_trabajo) y se respetan los cierres por área, el líder de taller y el
-- ambiente de montacargas (sus triggers siguen activos). Los técnicos y su reparto no cambian.
create or replace function cambiar_intervencion_trabajo(p_id uuid, p_intervencion uuid, p_elemento uuid default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_t ot_trabajos; v_i intervenciones; v_s sistemas;
begin
  if not tiene_permiso('operar_ot') then raise exception 'Solo el supervisor cambia los trabajos de la OT.'; end if;
  select * into v_t from ot_trabajos where id = p_id;
  if not found or v_t.anulado then raise exception 'Trabajo no encontrado.'; end if;
  if not ot_abierta(v_t.orden_trabajo_id) then raise exception 'La OT está cerrada o anulada: ya no se puede modificar.'; end if;
  if v_t.estado = 'no_realizado' then raise exception 'Este trabajo se marcó como no realizado: no se le cambia el trabajo.'; end if;
  select * into v_i from intervenciones where id = p_intervencion;
  if v_i.id is null then raise exception 'Elija el trabajo nuevo del tempario.'; end if;
  if not v_i.activo then raise exception 'El trabajo «%» está desactivado en el catálogo.', v_i.nombre; end if;
  select * into v_s from sistemas where id = v_i.sistema_id;
  if v_s.taller is distinct from v_t.taller then
    raise exception 'El trabajo nuevo debe ser del mismo taller (%). Para pasarlo a otro taller, anule la línea y agréguela allá.',
      case v_t.taller when 'soldadura' then 'soldadura' else 'mecánica' end;
  end if;
  if p_elemento is not null and not exists (select 1 from elementos where id = p_elemento and sistema_id = v_s.id) then
    raise exception 'El elemento no pertenece a la cápsula %.', v_s.nombre;
  end if;
  if v_t.intervencion_id = p_intervencion and v_t.elemento_id is not distinct from p_elemento then
    return jsonb_build_object('trabajo_id', v_t.id, 'horas_estandar', v_t.horas_estandar, 'cambio', false);
  end if;
  update ot_trabajos set intervencion_id = p_intervencion, elemento_id = p_elemento,
         complejidad_id = case when v_s.id = v_t.sistema_id then complejidad_id end
   where id = p_id returning * into v_t;
  return jsonb_build_object('trabajo_id', v_t.id, 'horas_estandar', v_t.horas_estandar, 'cambio', true);
end $$;
revoke execute on function cambiar_intervencion_trabajo(uuid, uuid, uuid) from public, anon;
grant execute on function cambiar_intervencion_trabajo(uuid, uuid, uuid) to authenticated;
comment on function cambiar_intervencion_trabajo(uuid, uuid, uuid) is '133: cambia el trabajo (intervención) de una línea de la OT sin anularla; mismo taller.';

notify pgrst, 'reload schema';
select 'Listo 133: supervisor de reemplazo, unidades de medida y cambio de trabajo en la OT.' as resultado;
