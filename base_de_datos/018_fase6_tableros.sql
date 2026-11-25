set client_min_messages = warning;
-- =====================================================================
-- 018 · Fase 6 · Tableros y reportes, portal del técnico y contactos
--   - Producción estándar e historial del técnico (diario, semanal, 24 a 23).
--   - Tablero del taller: OT abiertas y atrasadas, vehículo parado, no
--     realizados, % de hallazgos, retrabajo y cumplimiento de fecha.
--   - Mecánica: costo por km (centros de costo marcados) y preventivos.
--   - Soldadura: gasto por causa, zona y edad; unidades problema; fabricar o comprar.
--   - Clientes: insumos y trabajos por unidad rentada (conciliación y cobro).
--   - Directorio de contactos con disponibilidad del día.
--   Nuevo: fecha de compromiso de la OT y costo de la pieza nueva por elemento.
-- Se puede ejecutar más de una vez.
-- =====================================================================

insert into configuracion (clave, valor, tipo_dato, descripcion) values
 ('dias_objetivo_ot', '3', 'numero', 'Si la OT no tiene fecha de compromiso, se espera entregarla en estos días desde la apertura (para OT atrasadas y cumplimiento).'),
 ('meses_fabricar_comprar', '12', 'numero', 'Fabricar o comprar: meses de gasto de reparación que se suman por unidad y elemento.')
on conflict (clave) do nothing;

-- ------------------------------------------------- Campos nuevos
alter table ordenes_trabajo add column if not exists fecha_compromiso date;
alter table elementos add column if not exists costo_pieza_nueva numeric(12,2) check (costo_pieza_nueva is null or costo_pieza_nueva >= 0);
comment on column ordenes_trabajo.fecha_compromiso is 'Fecha prometida de entrega. Si está vacía se usa apertura + dias_objetivo_ot. Sirve para OT atrasadas y cumplimiento de fecha.';
comment on column elementos.costo_pieza_nueva is 'Costo de fabricar o comprar la pieza nueva. Si reparar la unidad cuesta más que umbral_renovado_pct de esto, conviene pieza nueva.';

create or replace function compromiso_ot(o ordenes_trabajo) returns date
language sql stable set search_path = public as $$
  select coalesce(o.fecha_compromiso, ((o.fecha_apertura at time zone 'America/Guayaquil')::date + parametro_num('dias_objetivo_ot', 3)::int))
$$;

create or replace function fijar_fecha_compromiso(p_ot uuid, p_fecha date) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not tiene_permiso('operar_ot') then raise exception 'Solo el supervisor fija la fecha de compromiso.'; end if;
  if exists (select 1 from ordenes_trabajo where id = p_ot and (estado = 'entregado' or anulado)) then raise exception 'La OT ya está cerrada.'; end if;
  if p_fecha is not null and p_fecha < (select (fecha_apertura at time zone 'America/Guayaquil')::date from ordenes_trabajo where id = p_ot) then
    raise exception 'La fecha de compromiso no puede ser anterior a la apertura.';
  end if;
  update ordenes_trabajo set fecha_compromiso = p_fecha where id = p_ot;
end $$;

-- ------------------------------------------------- Lectura del kardex para los tableros
-- El supervisor ve los indicadores de bodega y los preventivos (solo lectura).
create or replace function ve_kardex() returns boolean
language sql stable security definer set search_path = public as $$ select tiene_permiso('bodega') or rol_actual() = 'supervisor' $$;
do $$
declare t text;
begin
  foreach t in array array['inv_tomas','inv_toma_lineas','inv_conteos_mes','inv_cierres','compras','herramientas_prestamos',
                           'perdidas_insumos','cambios_componentes','recorrido_hunter','planes_preventivos','parametros_preventivos'] loop
    execute format('drop policy if exists leer on %I', t);
    execute format('create policy leer on %I for select to authenticated using ((select ve_kardex()))', t);
  end loop;
end $$;

-- ------------------------------------------------- Costo de cada trabajo (solo con ver_costos)
create or replace view v_costos_trabajo as
select tr.id as trabajo_id, tr.orden_trabajo_id, tr.taller,
       coalesce(r.v, 0) as repuestos, coalesce(te.v, 0) as terceros, coalesce(mo.v, 0) as mano_obra,
       round(coalesce(r.v, 0) + coalesce(te.v, 0) + coalesce(mo.v, 0), 2) as total
  from ot_trabajos tr
  left join lateral (
    select round(sum((rp.cantidad - coalesce((select sum(d.cantidad) from ot_repuestos_devoluciones d where d.repuesto_id = rp.id and not d.anulado), 0))
                     * case when a.tipo = 'CONTABLE' then rp.costo_unitario else 0 end), 2) as v
      from ot_repuestos rp join articulos a on a.id = rp.articulo_id where rp.trabajo_id = tr.id and not rp.anulado) r on true
  left join lateral (
    select round(sum(coalesce(t.factura_valor, t.monto_aprobado, 0)), 2) as v
      from ot_terceros t where t.trabajo_id = tr.id and not t.anulado and t.estado <> 'cotizando') te on true
  left join lateral (
    select round(sum(tt.horas * coalesce(tf.tarifa_hora, 0)), 2) as v
      from ot_trabajo_tecnicos tt
      left join lateral (select tarifa_hora from tarifas_tecnico x where x.tecnico_id = tt.tecnico_id and not x.anulado
                          and x.vigente_desde <= coalesce(tr.terminado_en, now())::date order by x.vigente_desde desc limit 1) tf on true
     where tt.trabajo_id = tr.id and not tt.anulado) mo on true
 where not tr.anulado and tr.estado <> 'no_realizado' and (select tiene_permiso('ver_costos'));
grant select on v_costos_trabajo to authenticated;

-- Utilización: los imprevistos aprobados no le restan producción al técnico
-- → (horas estándar + horas de imprevistos aprobados) ÷ horas presentes.
create or replace function utilizacion_personal(p_desde date, p_hasta date) returns table (
  tecnico_id uuid, codigo text, nombres text, especialidad text, horas_presentes numeric, horas_estandar numeric, utilizacion numeric,
  dias_presente bigint, faltas bigint, atrasos bigint, imprevistos_min numeric)
language sql stable security definer set search_path = public as $$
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
   where t.activo and (tiene_permiso('gestion_personal') or t.id = tecnico_actual())
   order by t.codigo
$$;

-- ------------------------------------------------- Portal del técnico
create or replace function _tecnico_consulta(p_tecnico uuid) returns uuid
language plpgsql stable security definer set search_path = public as $$
declare v uuid := coalesce(p_tecnico, tecnico_actual());
begin
  if v is null then raise exception 'Su usuario no está vinculado a una ficha de técnico.'; end if;
  if v is distinct from tecnico_actual() and not (tiene_permiso('gestion_personal') or tiene_permiso('operar_ot')) then
    raise exception 'Solo puede ver su propia producción.';
  end if;
  return v;
end $$;

-- Producción estándar por día: horas estándar de los trabajos terminados (su parte), trabajos, imprevistos aprobados y horas presentes.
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
  asi as (select fecha f, horas_presentes h, estado from asistencia where tecnico_id = v and fecha between p_desde and p_hasta),
  x as (select d.f, round(coalesce(he.h, 0), 2) horas, coalesce(he.n, 0) trabajos, round(coalesce(im.h, 0), 2) imprevistos, asi.h presentes, asi.estado
          from dias d left join he on he.f = d.f left join im on im.f = d.f left join asi on asi.f = d.f)
  select jsonb_build_object(
    'tecnico', (select jsonb_build_object('id', id, 'codigo', codigo, 'nombres', nombres, 'especialidad', especialidad) from tecnicos where id = v),
    'dias', coalesce(jsonb_agg(jsonb_build_object('fecha', f, 'horas', horas, 'trabajos', trabajos, 'imprevistos', imprevistos, 'presentes', presentes, 'estado', estado) order by f), '[]'),
    'horas', coalesce(sum(horas), 0), 'trabajos', coalesce(sum(trabajos), 0), 'imprevistos', coalesce(sum(imprevistos), 0),
    'presentes', coalesce(sum(presentes), 0),
    'utilizacion', case when coalesce(sum(presentes), 0) > 0 then round((sum(horas) + sum(imprevistos)) / sum(presentes) * 100, 1) end)
    into r from x;
  return r;
end $$;

-- Historial de intervenciones del técnico (terminadas o en curso, con su parte de horas).
create or replace function historial_tecnico(p_tecnico uuid, p_desde date, p_hasta date) returns table (
  fecha date, ot_numero text, orden_trabajo_id uuid, vehiculo text, taller text, sistema text, elemento text, intervencion text,
  cantidad numeric, complejidad text, estado text, tecnicos text, horas_trabajo numeric, mis_horas numeric)
language plpgsql stable security definer set search_path = public as $$
declare v uuid := _tecnico_consulta(p_tecnico);
begin
  return query
  select coalesce((tr.terminado_en at time zone 'America/Guayaquil')::date, (o.fecha_apertura at time zone 'America/Guayaquil')::date),
         o.numero, o.id, ve.codigo, tr.taller, tr.sistema_nombre, tr.elemento_nombre, tr.intervencion_nombre, tr.cantidad, tr.complejidad_nombre, tr.estado,
         (select string_agg(t2.codigo, ', ' order by t2.codigo) from ot_trabajo_tecnicos x join tecnicos t2 on t2.id = x.tecnico_id where x.trabajo_id = tr.id and not x.anulado),
         tr.horas_estandar, tt.horas
    from ot_trabajo_tecnicos tt join ot_trabajos tr on tr.id = tt.trabajo_id join ordenes_trabajo o on o.id = tr.orden_trabajo_id
    left join vehiculos ve on ve.id = o.vehiculo_id
   where tt.tecnico_id = v and not tt.anulado and not tr.anulado and not o.anulado and tr.estado <> 'no_realizado'
     and coalesce((tr.terminado_en at time zone 'America/Guayaquil')::date, (o.fecha_apertura at time zone 'America/Guayaquil')::date) between p_desde and p_hasta
   order by 1 desc, o.numero desc;
end $$;

-- Directorio: técnicos activos con teléfono y si hoy está ausente.
create or replace function contactos_taller() returns table (
  codigo text, nombres text, cargo text, especialidad text, telefono text, contacto_emergencia text, turno text, ausente text)
language sql stable security definer set search_path = public as $$
  select t.codigo, t.nombres, t.cargo, t.especialidad, t.telefono,
         case when rol_actual() in ('maestro','supervisor') or t.id = tecnico_actual() then t.contacto_emergencia end,
         tu.nombre,
         coalesce((select case a.tipo when 'vacaciones' then 'De vacaciones' when 'dia_libre' then 'Día libre' when 'permiso' then 'Con permiso' else 'Con licencia' end
                     from ausencias a where a.tecnico_id = t.id and not a.anulado and a.estado = 'aprobado'
                      and (now() at time zone 'America/Guayaquil')::date between a.desde and a.hasta limit 1),
                  (select case s.estado when 'falta' then 'No vino hoy' when 'vacaciones' then 'De vacaciones' when 'dia_libre' then 'Día libre'
                                        when 'permiso' then 'Con permiso' when 'licencia_medica' then 'Con licencia' end
                     from asistencia s where s.tecnico_id = t.id and s.fecha = (now() at time zone 'America/Guayaquil')::date))
    from tecnicos t left join turnos tu on tu.id = t.turno_id
   where t.activo and rol_actual() is not null
   order by t.especialidad, t.codigo
$$;

-- ------------------------------------------------- Tablero del taller
create or replace function tablero_taller(p_desde date, p_hasta date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb; v_hoy date := (now() at time zone 'America/Guayaquil')::date; v_dias int := parametro_num('dias_retrabajo', 90)::int;
begin
  if rol_actual() not in ('maestro','supervisor') then raise exception 'Los tableros son para el supervisor y el maestro.'; end if;
  with ot as (
    select o.*, compromiso_ot(o) as compromiso, ve.codigo as vehiculo,
           (o.fecha_apertura at time zone 'America/Guayaquil')::date as apertura_d,
           (o.fecha_cierre at time zone 'America/Guayaquil')::date as cierre_d,
           round((extract(epoch from (coalesce(o.fecha_cierre, now()) - o.fecha_apertura)) / 3600)::numeric, 1) as horas
      from ordenes_trabajo o left join vehiculos ve on ve.id = o.vehiculo_id where not o.anulado),
  abiertas as (select * from ot where estado <> 'entregado'),
  periodo as (select * from ot where apertura_d between p_desde and p_hasta),
  entregadas as (select * from ot where estado = 'entregado' and cierre_d between p_desde and p_hasta),
  trab as (select tr.*, o.vehiculo_id, o.numero, o.vehiculo from ot_trabajos tr join periodo o on o.id = tr.orden_trabajo_id where not tr.anulado),
  term as (select tr.id, tr.taller, tr.intervencion_id, tr.intervencion_nombre, tr.terminado_en, o.vehiculo_id, o.numero, ve.codigo as vehiculo
             from ot_trabajos tr join ordenes_trabajo o on o.id = tr.orden_trabajo_id left join vehiculos ve on ve.id = o.vehiculo_id
            where not tr.anulado and not o.anulado and tr.estado = 'terminado' and o.vehiculo_id is not null and tr.intervencion_id is not null),
  rt as (select a.taller, a.vehiculo, a.numero, a.intervencion_nombre, (a.terminado_en at time zone 'America/Guayaquil')::date as fecha,
                b.numero as ot_anterior, (b.terminado_en at time zone 'America/Guayaquil')::date as fecha_anterior
           from term a join lateral (select * from term b where b.vehiculo_id = a.vehiculo_id and b.intervencion_id = a.intervencion_id and b.numero <> a.numero
                                       and b.terminado_en < a.terminado_en and b.terminado_en >= a.terminado_en - make_interval(days => v_dias)
                                     order by b.terminado_en desc limit 1) b on true
          where (a.terminado_en at time zone 'America/Guayaquil')::date between p_desde and p_hasta)
  select jsonb_build_object(
    'abiertas', (select count(*) from abiertas),
    'abiertas_estado', (select coalesce(jsonb_object_agg(estado, n), '{}') from (select estado, count(*) n from abiertas group by 1) x),
    'inmovilizadas', (select count(*) from abiertas where inmovilizado),
    'atrasadas', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'numero', numero, 'vehiculo', vehiculo, 'estado', estado, 'apertura', apertura_d,
                                   'compromiso', compromiso, 'dias_atraso', v_hoy - compromiso, 'inmovilizado', inmovilizado) order by compromiso), '[]')
                    from abiertas where compromiso < v_hoy),
    'parado_abiertas_h', (select coalesce(sum(horas), 0) from abiertas where inmovilizado),
    'parado_entregadas_h', (select coalesce(sum(horas), 0) from entregadas),
    'parado_promedio_h', (select round(avg(horas), 1) from entregadas),
    'ot_periodo', (select count(*) from periodo),
    'entregadas', (select count(*) from entregadas),
    'a_tiempo', (select count(*) from entregadas where cierre_d <= compromiso),
    'cumplimiento', (select case when count(*) > 0 then round(count(*) filter (where cierre_d <= compromiso) * 100.0 / count(*), 1) end from entregadas),
    'trabajos', (select count(*) from trab),
    'por_taller', (select coalesce(jsonb_object_agg(taller, x), '{}') from (
        select taller, jsonb_build_object('trabajos', count(*), 'hallazgo', count(*) filter (where origen = 'hallazgo'), 'chofer', count(*) filter (where origen = 'chofer'),
               'preventivo', count(*) filter (where origen = 'preventivo'), 'no_realizado', count(*) filter (where estado = 'no_realizado'),
               'terminados', count(*) filter (where estado = 'terminado'), 'horas', round(coalesce(sum(horas_estandar) filter (where estado = 'terminado'), 0), 2),
               'pct_hallazgos', case when count(*) > 0 then round(count(*) filter (where origen = 'hallazgo') * 100.0 / count(*), 1) end) x
          from trab group by taller) t),
    'pct_hallazgos', (select case when count(*) > 0 then round(count(*) filter (where origen = 'hallazgo') * 100.0 / count(*), 1) end from trab),
    'no_realizados', (select coalesce(jsonb_agg(jsonb_build_object('numero', numero, 'vehiculo', vehiculo, 'taller', taller, 'trabajo', intervencion_nombre,
                                   'motivo', motivo_no_realizado, 'detalle', detalle_no_realizado) order by numero), '[]') from trab where estado = 'no_realizado'),
    'retrabajos', (select coalesce(jsonb_agg(to_jsonb(rt) order by fecha desc), '[]') from rt),
    'terminados_periodo', (select count(*) from term where (terminado_en at time zone 'America/Guayaquil')::date between p_desde and p_hasta),
    'dias_retrabajo', v_dias
  ) into r;
  return r;
end $$;

-- ------------------------------------------------- Gasto por vehículo (costo por km, clientes)
-- Gasto de la OT en el período (fecha de apertura): repuestos, terceros y mano de obra, por taller.
create or replace function tablero_mecanica(p_desde date, p_hasta date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb; v_costos boolean := tiene_permiso('ver_costos');
begin
  if rol_actual() not in ('maestro','supervisor') then raise exception 'Los tableros son para el supervisor y el maestro.'; end if;
  with veh as (
    select v.id, v.codigo, v.placa, tv.nombre as tipo, cc.codigo as centro_costo, coalesce(cc.costo_por_km, false) as por_km
      from vehiculos v left join centros_costo cc on cc.id = v.centro_costo_id left join tipos_vehiculo tv on tv.id = v.tipo_vehiculo_id),
  km as (
    select ve.id, sum(nullif(rh.km ->> clave_movil(ve.codigo), '')::numeric) as km
      from veh ve join recorrido_hunter rh on rh.fecha between p_desde and p_hasta group by ve.id),
  ot as (select o.id, o.vehiculo_id from ordenes_trabajo o where not o.anulado and (o.fecha_apertura at time zone 'America/Guayaquil')::date between p_desde and p_hasta),
  g as (select ot.vehiculo_id, count(distinct ot.id) as ots,
               sum(c.repuestos_mecanica) rep, sum(c.terceros_mecanica) ter, sum(c.mano_obra_mecanica) mo, sum(c.total_mecanica) tot, sum(c.total_soldadura) sol
          from ot left join v_ot_costos c on c.orden_trabajo_id = ot.id group by 1),
  h as (select ot.vehiculo_id, round(sum(tr.horas_estandar) filter (where tr.estado = 'terminado' and tr.taller = 'mecanica'), 2) horas
          from ot join ot_trabajos tr on tr.orden_trabajo_id = ot.id and not tr.anulado group by 1)
  select jsonb_build_object('ver_costos', v_costos,
    'unidades', coalesce(jsonb_agg(jsonb_build_object('vehiculo_id', ve.id, 'codigo', ve.codigo, 'placa', ve.placa, 'tipo', ve.tipo, 'centro_costo', ve.centro_costo,
        'por_km', ve.por_km, 'ots', coalesce(g.ots, 0), 'horas', coalesce(h.horas, 0), 'km', km.km,
        'repuestos', case when v_costos then g.rep end, 'terceros', case when v_costos then g.ter end, 'mano_obra', case when v_costos then g.mo end,
        'total', case when v_costos then g.tot end,
        'costo_km', case when v_costos and coalesce(km.km, 0) > 0 then round(coalesce(g.tot, 0) / km.km, 4) end)
      order by coalesce(g.tot, 0) desc, ve.codigo) filter (where ve.por_km or g.ots > 0), '[]'))
    into r
    from veh ve left join g on g.vehiculo_id = ve.id left join h on h.vehiculo_id = ve.id left join km on km.id = ve.id;
  return r;
end $$;

-- ------------------------------------------------- Soldadura
create or replace function tablero_soldadura(p_desde date, p_hasta date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb; v_costos boolean := tiene_permiso('ver_costos'); v_umbral numeric := parametro_num('umbral_renovado_pct', 55);
        v_meses int := parametro_num('meses_fabricar_comprar', 12)::int; v_hoy date := (now() at time zone 'America/Guayaquil')::date;
begin
  if rol_actual() not in ('maestro','supervisor') then raise exception 'Los tableros son para el supervisor y el maestro.'; end if;
  with base as (
    select tr.id, tr.elemento_id, tr.sistema_nombre as zona, tr.elemento_nombre as elemento, coalesce(nullif(tr.causa, ''), 'Sin causa') as causa,
           tr.horas_estandar, tr.estado, o.id as ot_id, o.vehiculo_id, ve.codigo as vehiculo,
           coalesce(ve.fecha_ingreso_flota, case when ve.anio between 1980 and 2100 then make_date(ve.anio, 1, 1) end) as ingreso,
           (o.fecha_apertura at time zone 'America/Guayaquil')::date as fecha,
           (select total from v_costos_trabajo c where c.trabajo_id = tr.id) as costo
      from ot_trabajos tr join ordenes_trabajo o on o.id = tr.orden_trabajo_id left join vehiculos ve on ve.id = o.vehiculo_id
     where tr.taller = 'soldadura' and not tr.anulado and not o.anulado and tr.estado <> 'no_realizado'),
  per as (select *, case when ingreso is null then 'Sin dato'
                         when extract(year from age(fecha, ingreso)) < 3 then '0 a 2 años'
                         when extract(year from age(fecha, ingreso)) < 6 then '3 a 5 años'
                         when extract(year from age(fecha, ingreso)) < 11 then '6 a 10 años' else 'Más de 10 años' end as edad
            from base where fecha between p_desde and p_hasta),
  fc as (select b.vehiculo, b.elemento, b.zona, count(*) as veces, sum(b.costo) as gasto, e.costo_pieza_nueva
           from base b join elementos e on e.id = b.elemento_id
          where b.fecha > v_hoy - make_interval(months => v_meses) and b.vehiculo is not null and b.causa <> 'Fabricación nueva'
          group by 1, 2, 3, e.costo_pieza_nueva)
  select jsonb_build_object('ver_costos', v_costos, 'umbral_pct', v_umbral, 'meses', v_meses,
    'trabajos', (select count(*) from per), 'horas', (select coalesce(round(sum(horas_estandar), 2), 0) from per),
    'gasto', case when v_costos then (select coalesce(sum(costo), 0) from per) end,
    'por_causa', (select coalesce(jsonb_agg(x order by x->>'gasto' desc nulls last, (x->>'trabajos')::int desc), '[]') from (
        select jsonb_build_object('k', causa, 'trabajos', count(*), 'horas', round(sum(horas_estandar), 2), 'gasto', case when v_costos then round(coalesce(sum(costo), 0), 2) end) x from per group by causa) t),
    'por_zona', (select coalesce(jsonb_agg(x order by (x->>'trabajos')::int desc), '[]') from (
        select jsonb_build_object('k', zona, 'trabajos', count(*), 'horas', round(sum(horas_estandar), 2), 'gasto', case when v_costos then round(coalesce(sum(costo), 0), 2) end) x from per group by zona) t),
    'por_edad', (select coalesce(jsonb_agg(x order by x->>'k'), '[]') from (
        select jsonb_build_object('k', edad, 'trabajos', count(*), 'unidades', count(distinct vehiculo_id), 'horas', round(sum(horas_estandar), 2),
               'gasto', case when v_costos then round(coalesce(sum(costo), 0), 2) end) x from per group by edad) t),
    'problema', (select coalesce(jsonb_agg(x order by (x->>'trabajos')::int desc), '[]') from (
        select jsonb_build_object('k', vehiculo, 'trabajos', count(*), 'ots', count(distinct ot_id), 'horas', round(sum(horas_estandar), 2), 'edad', min(edad),
               'zonas', string_agg(distinct zona, ', '), 'gasto', case when v_costos then round(coalesce(sum(costo), 0), 2) end) x
          from per where vehiculo is not null group by vehiculo order by count(*) desc, sum(horas_estandar) desc limit 15) t),
    'fabricar_comprar', case when v_costos then (select coalesce(jsonb_agg(jsonb_build_object('vehiculo', vehiculo, 'elemento', elemento, 'zona', zona, 'veces', veces,
            'gasto', round(coalesce(gasto, 0), 2), 'pieza_nueva', costo_pieza_nueva,
            'pct', case when costo_pieza_nueva > 0 then round(coalesce(gasto, 0) / costo_pieza_nueva * 100, 1) end,
            'conviene', case when costo_pieza_nueva > 0 and coalesce(gasto, 0) > costo_pieza_nueva * v_umbral / 100 then 'Pieza nueva'
                             when costo_pieza_nueva > 0 then 'Reparar' else 'Falta costo de pieza nueva' end)
          order by coalesce(gasto, 0) / nullif(costo_pieza_nueva, 0) desc nulls last, gasto desc nulls last), '[]') from fc where veces >= 2 or costo_pieza_nueva > 0 and gasto > 0) end
  ) into r;
  return r;
end $$;

-- ------------------------------------------------- Clientes (unidades rentadas)
create or replace function tablero_clientes(p_desde date, p_hasta date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb; v_costos boolean := tiene_permiso('ver_costos');
begin
  if rol_actual() not in ('maestro','supervisor') then raise exception 'Los tableros son para el supervisor y el maestro.'; end if;
  with ot as (
    select o.id, o.numero, o.estado, (o.fecha_apertura at time zone 'America/Guayaquil')::date as fecha, (o.fecha_cierre at time zone 'America/Guayaquil')::date as cierre,
           ve.codigo as vehiculo, ve.placa, coalesce(o.cliente_id, ve.cliente_id) as cliente_id
      from ordenes_trabajo o join vehiculos ve on ve.id = o.vehiculo_id
     where not o.anulado and (o.cliente_id is not null or ve.propiedad = 'rentado')
       and (o.fecha_apertura at time zone 'America/Guayaquil')::date between p_desde and p_hasta),
  ins as (select ot.cliente_id, ot.numero, ot.vehiculo, ot.fecha, a.codigo, a.nombre, a.tipo, rp.taller,
                 rp.cantidad - coalesce((select sum(d.cantidad) from ot_repuestos_devoluciones d where d.repuesto_id = rp.id and not d.anulado), 0) as cantidad,
                 case when v_costos and a.tipo = 'CONTABLE' then rp.costo_unitario end as costo_unitario
            from ot join ot_repuestos rp on rp.orden_trabajo_id = ot.id and not rp.anulado join articulos a on a.id = rp.articulo_id),
  tra as (select ot.cliente_id, ot.numero, ot.vehiculo, ot.fecha, tr.taller, tr.sistema_nombre, tr.elemento_nombre, tr.intervencion_nombre, tr.cantidad, tr.estado, tr.horas_estandar,
                 case when v_costos then (select mano_obra from v_costos_trabajo c where c.trabajo_id = tr.id) end as mano_obra
            from ot join ot_trabajos tr on tr.orden_trabajo_id = ot.id and not tr.anulado and tr.estado <> 'no_realizado'),
  ter as (select ot.cliente_id, ot.numero, ot.vehiculo, ot.fecha, t.descripcion, t.taller, p.nombre as proveedor, t.factura_numero,
                 case when v_costos then coalesce(t.factura_valor, t.monto_aprobado) end as valor
            from ot join ot_terceros t on t.orden_trabajo_id = ot.id and not t.anulado and t.estado <> 'cotizando' left join proveedores p on p.id = t.proveedor_id)
  select jsonb_build_object('ver_costos', v_costos, 'clientes', coalesce(jsonb_agg(jsonb_build_object(
      'cliente_id', c.id, 'cliente', c.nombre, 'ruc', c.ruc, 'correo', c.correo,
      'ots', (select coalesce(jsonb_agg(jsonb_build_object('numero', numero, 'vehiculo', vehiculo, 'placa', placa, 'fecha', fecha, 'estado', estado, 'cierre', cierre) order by fecha), '[]') from ot where ot.cliente_id = c.id),
      'insumos', (select coalesce(jsonb_agg(jsonb_build_object('numero', numero, 'vehiculo', vehiculo, 'fecha', fecha, 'codigo', codigo, 'articulo', nombre, 'tipo', tipo, 'taller', taller,
                   'cantidad', cantidad, 'costo_unitario', costo_unitario, 'total', round(cantidad * costo_unitario, 2)) order by fecha, numero), '[]') from ins where ins.cliente_id = c.id and cantidad > 0),
      'trabajos', (select coalesce(jsonb_agg(jsonb_build_object('numero', numero, 'vehiculo', vehiculo, 'fecha', fecha, 'taller', taller, 'sistema', sistema_nombre, 'elemento', elemento_nombre,
                   'trabajo', intervencion_nombre, 'cantidad', cantidad, 'estado', estado, 'horas', horas_estandar, 'mano_obra', mano_obra) order by fecha, numero), '[]') from tra where tra.cliente_id = c.id),
      'terceros', (select coalesce(jsonb_agg(jsonb_build_object('numero', numero, 'vehiculo', vehiculo, 'fecha', fecha, 'descripcion', descripcion, 'taller', taller,
                   'proveedor', proveedor, 'factura', factura_numero, 'valor', valor) order by fecha), '[]') from ter where ter.cliente_id = c.id)
    ) order by c.nombre), '[]'))
    into r from clientes c where exists (select 1 from ot where ot.cliente_id = c.id);
  return r;
end $$;

-- ------------------------------------------------- Permisos de ejecución
grant execute on function compromiso_ot(ordenes_trabajo), fijar_fecha_compromiso(uuid, date), ve_kardex(), produccion_tecnico(uuid, date, date),
      historial_tecnico(uuid, date, date), contactos_taller(), tablero_taller(date, date), tablero_mecanica(date, date),
      tablero_soldadura(date, date), tablero_clientes(date, date), utilizacion_personal(date, date) to authenticated;
revoke execute on function fijar_fecha_compromiso(uuid, date), produccion_tecnico(uuid, date, date), historial_tecnico(uuid, date, date),
       contactos_taller(), tablero_taller(date, date), tablero_mecanica(date, date), tablero_soldadura(date, date), tablero_clientes(date, date),
       _tecnico_consulta(uuid) from public, anon;

comment on view v_costos_trabajo is 'Costo de cada trabajo de la OT: repuestos asignados al trabajo, terceros y mano de obra (horas × tarifa). Solo con ver_costos.';
