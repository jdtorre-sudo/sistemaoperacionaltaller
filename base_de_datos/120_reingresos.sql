-- =====================================================================================================
-- 120 · Indicador de REINGRESOS (decisión del dueño, dic-2026): un carro que vuelve por lo mismo en 15 días
--  es un retorno.
--  · "Lo mismo" = el MISMO SISTEMA (ej. frenos) en el mismo carro, en otra OT abierta hasta 15 días después de
--    terminado el trabajo anterior (parámetro reingreso_dias).
--  · No cuentan: trabajos preventivos (cambio de aceite, mantenimiento por km o tiempo) ni OT de siniestro (choque).
--    El supervisor, el maestro o el gerente puede DESCARTAR un reingreso escribiendo el motivo (ej. mal uso del
--    chofer, no tiene relación). Se puede volver atrás anulando el descarte.
--  · Se carga a los TÉCNICOS del trabajo anterior (el que falló) y a su taller.
--  · Indicador por técnico: reingresos ÷ trabajos que terminó en el período.
--  Ejecutar una vez en Supabase → SQL Editor. Se puede repetir sin daño.
-- =====================================================================================================

insert into configuracion (clave, valor, tipo_dato, descripcion) values
 ('reingreso_dias', '15', 'numero', 'Reingresos (120): si un carro vuelve con un trabajo del mismo sistema dentro de estos días de terminado el anterior, cuenta como reingreso.')
on conflict (clave) do nothing;

create table if not exists ot_reingresos_descartes (
  id               uuid primary key default gen_random_uuid(),
  orden_trabajo_id uuid not null references ordenes_trabajo(id),
  sistema_id       uuid not null,
  motivo           text not null check (length(trim(motivo)) >= 5),
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  check (not anulado or coalesce(length(trim(anulado_motivo)), 0) > 0)
);
create unique index if not exists ot_reingresos_descartes_un on ot_reingresos_descartes (orden_trabajo_id, sistema_id) where not anulado;
comment on table ot_reingresos_descartes is '120: reingresos que el supervisor, maestro o gerente descartó (no cuentan), con el motivo.';
alter table ot_reingresos_descartes enable row level security;
drop policy if exists reingresos_descartes_leer on ot_reingresos_descartes;
create policy reingresos_descartes_leer on ot_reingresos_descartes for select using ((select rol_actual()) is not null);
grant select on ot_reingresos_descartes to authenticated;
drop trigger if exists t0_sin_borrar on ot_reingresos_descartes;
create trigger t0_sin_borrar before delete on ot_reingresos_descartes for each row execute function tg_prohibir_borrado();
drop trigger if exists t1_columnas_comunes on ot_reingresos_descartes;
create trigger t1_columnas_comunes before insert or update on ot_reingresos_descartes for each row execute function tg_columnas_comunes();
drop trigger if exists t2_anulacion on ot_reingresos_descartes;
create trigger t2_anulacion before update on ot_reingresos_descartes for each row execute function tg_anulacion();
drop trigger if exists t9_auditoria on ot_reingresos_descartes;
create trigger t9_auditoria after insert or update on ot_reingresos_descartes for each row execute function tg_auditoria();

create index if not exists ot_trabajos_reingreso_ix on ot_trabajos (sistema_id, terminado_en) where not anulado and estado = 'terminado';

-- Pares (OT nueva + sistema) ↔ trabajo anterior terminado del mismo sistema en el mismo carro, dentro de los días.
-- p_ot: solo esa OT nueva; si no, las OT nuevas abiertas entre p_desde y p_hasta.
create or replace function _reingresos(p_desde date, p_hasta date, p_ot uuid default null) returns table (
  orden_trabajo_id uuid, ot_numero text, fecha_apertura timestamptz, vehiculo_id uuid, vehiculo text, sistema_id uuid, sistema text, taller text,
  trabajo_nuevo text, ot_anterior_id uuid, ot_anterior text, trabajo_anterior_id uuid, trabajo_anterior text, terminado_en timestamptz, dias numeric,
  tecnicos_ids uuid[], tecnicos text, descarte_id uuid, descarte_motivo text, descartado_por text)
language sql stable security definer set search_path = public as $$
  with nuevos as (
    select o.id ot, o.numero, o.fecha_apertura, o.vehiculo_id, tr.sistema_id, min(tr.sistema_nombre) sistema,
           string_agg(distinct coalesce(tr.intervencion_nombre, '') || coalesce(' · ' || tr.elemento_nombre, ''), '; ') trabajo
      from ordenes_trabajo o join ot_trabajos tr on tr.orden_trabajo_id = o.id
     where not o.anulado and not tr.anulado and o.vehiculo_id is not null and tr.sistema_id is not null
       and tr.estado <> 'no_realizado' and tr.origen <> 'preventivo'
       and o.motivo_ingreso not in ('preventivo','siniestro','fabricacion','reparacion_stock')
       and (case when p_ot is not null then o.id = p_ot
                 else (o.fecha_apertura at time zone 'America/Guayaquil')::date between p_desde and p_hasta end)
     group by o.id, o.numero, o.fecha_apertura, o.vehiculo_id, tr.sistema_id
  )
  select n.ot, n.numero, n.fecha_apertura, n.vehiculo_id, v.codigo, n.sistema_id, n.sistema, a.taller, n.trabajo,
         a.orden_trabajo_id, oa.numero, a.id, coalesce(a.intervencion_nombre, '') || coalesce(' · ' || a.elemento_nombre, ''), a.terminado_en,
         round(extract(epoch from (n.fecha_apertura - a.terminado_en)) / 86400.0, 1),
         (select array_agg(tt.tecnico_id) from ot_trabajo_tecnicos tt where tt.trabajo_id = a.id and not tt.anulado),
         (select string_agg(t.codigo, ', ' order by t.codigo) from ot_trabajo_tecnicos tt join tecnicos t on t.id = tt.tecnico_id where tt.trabajo_id = a.id and not tt.anulado),
         d.id, d.motivo, u.nombre_completo
    from nuevos n
    join vehiculos v on v.id = n.vehiculo_id
    join lateral (
      select tr.* from ot_trabajos tr join ordenes_trabajo o2 on o2.id = tr.orden_trabajo_id
       where not tr.anulado and not o2.anulado and tr.estado = 'terminado' and tr.terminado_en is not null
         and o2.vehiculo_id = n.vehiculo_id and tr.sistema_id = n.sistema_id and o2.id <> n.ot
         and tr.terminado_en < n.fecha_apertura
         and tr.terminado_en >= n.fecha_apertura - make_interval(days => parametro_num('reingreso_dias', 15)::int)
       order by tr.terminado_en desc limit 1) a on true
    join ordenes_trabajo oa on oa.id = a.orden_trabajo_id
    left join ot_reingresos_descartes d on d.orden_trabajo_id = n.ot and d.sistema_id = n.sistema_id and not d.anulado
    left join usuarios u on u.id = d.creado_por
$$;
revoke all on function _reingresos(date, date, uuid) from public, anon, authenticated;

create or replace function _ve_reingresos() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(rol_actual() in ('maestro','supervisor','gerente'), false) or tiene_permiso('gestion_personal')
$$;

-- Tablero: lista del período, por técnico y por taller
create or replace function reingresos(p_desde date, p_hasta date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb;
begin
  if not _ve_reingresos() then raise exception 'Los reingresos los ven el supervisor, el maestro y el gerente.'; end if;
  with p as (select * from _reingresos(p_desde, p_hasta)),
  validos as (select * from p where descarte_id is null),
  term as (  -- trabajos terminados en el período por técnico (base del %)
    select tt.tecnico_id, count(distinct tr.id) n from ot_trabajo_tecnicos tt join ot_trabajos tr on tr.id = tt.trabajo_id
     where not tt.anulado and not tr.anulado and tr.estado = 'terminado'
       and (tr.terminado_en at time zone 'America/Guayaquil')::date between p_desde and p_hasta group by 1),
  por_tec as (select x.tid, count(*) n from validos, unnest(tecnicos_ids) x(tid) group by 1),
  term_taller as (select tr.taller, count(*) n from ot_trabajos tr where not tr.anulado and tr.estado = 'terminado'
                    and (tr.terminado_en at time zone 'America/Guayaquil')::date between p_desde and p_hasta group by 1)
  select jsonb_build_object(
    'dias', parametro_num('reingreso_dias', 15),
    'total', (select count(*) from validos),
    'descartados', (select count(*) from p where descarte_id is not null),
    'trabajos_terminados', (select coalesce(sum(n), 0) from term_taller),
    'lista', coalesce((select jsonb_agg(to_jsonb(p) - 'tecnicos_ids' order by p.fecha_apertura desc) from p), '[]'),
    'por_tecnico', coalesce((select jsonb_agg(jsonb_build_object('tecnico_id', t.id, 'codigo', t.codigo, 'nombres', t.nombres, 'taller', t.especialidad,
                                'reingresos', coalesce(pt.n, 0), 'terminados', coalesce(te.n, 0),
                                'porcentaje', case when coalesce(te.n, 0) > 0 then round(coalesce(pt.n, 0) * 100.0 / te.n, 1) end)
                              order by coalesce(pt.n, 0) desc, t.codigo)
                         from tecnicos t left join por_tec pt on pt.tid = t.id left join term te on te.tecnico_id = t.id
                        where t.activo and t.tipo_personal = 'tecnico' and (pt.n is not null or te.n is not null)), '[]'),
    'por_taller', coalesce((select jsonb_agg(jsonb_build_object('taller', tt.taller, 'terminados', tt.n,
                                'reingresos', (select count(*) from validos v where v.taller = tt.taller),
                                'porcentaje', case when tt.n > 0 then round((select count(*) from validos v where v.taller = tt.taller) * 100.0 / tt.n, 1) end))
                         from term_taller tt), '[]')
  ) into r;
  return r;
end $$;
grant execute on function reingresos(date, date) to authenticated;

-- Para la OT: posibles reingresos de esta orden (aviso arriba de la OT)
create or replace function reingresos_ot(p_ot uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select case when (select rol_actual()) is null then '[]'::jsonb else
    coalesce((select jsonb_agg(to_jsonb(x) - 'tecnicos_ids' order by x.sistema) from _reingresos(null, null, p_ot) x), '[]'::jsonb) end
$$;
grant execute on function reingresos_ot(uuid) to authenticated;

create or replace function descartar_reingreso(p_ot uuid, p_sistema uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not coalesce(rol_actual() in ('maestro','supervisor','gerente'), false) then raise exception 'Solo el supervisor, el maestro o el gerente descartan un reingreso.'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 5 then raise exception 'Escriba el motivo (ej. mal uso del chofer, no tiene relación con el trabajo anterior).'; end if;
  if not exists (select 1 from _reingresos(null, null, p_ot) where sistema_id = p_sistema) then raise exception 'Ese reingreso no existe.'; end if;
  if exists (select 1 from ot_reingresos_descartes where orden_trabajo_id = p_ot and sistema_id = p_sistema and not anulado) then raise exception 'Ya está descartado.'; end if;
  insert into ot_reingresos_descartes (orden_trabajo_id, sistema_id, motivo) values (p_ot, p_sistema, trim(p_motivo));
end $$;
grant execute on function descartar_reingreso(uuid, uuid, text) to authenticated;

create or replace function anular_descarte_reingreso(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not coalesce(rol_actual() in ('maestro','supervisor','gerente'), false) then raise exception 'Sin permiso.'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 5 then raise exception 'Escriba el motivo.'; end if;
  update ot_reingresos_descartes set anulado = true, anulado_motivo = trim(p_motivo), anulado_por = usuario_actual(), anulado_en = now() where id = p_id and not anulado;
  if not found then raise exception 'Descarte no encontrado.'; end if;
end $$;
grant execute on function anular_descarte_reingreso(uuid, text) to authenticated;

select 'Listo 120: reingresos (mismo sistema en ' || parametro_num('reingreso_dias', 15) || ' días). Últimos 30 días: ' ||
  (select count(*) from _reingresos(current_date - 30, current_date) where descarte_id is null) as resultado;
