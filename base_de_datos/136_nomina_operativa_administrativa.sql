-- =====================================================================
-- 136 · Nómina operativa y administrativa + reporte para RRHH
--  1. La nómina del período tiene dos partes: OPERATIVA (técnicos, con pisos por el indicador)
--     y ADMINISTRATIVA (controlistas, bodega, oficina: sueldo base + horas extras + incentivo + ajuste).
--  2. Cada línea guarda los días del período: presentes, atrasos, faltas, libres, vacaciones y licencias.
--  3. Si una ficha se desactiva o cambia de tipo, al recalcular el borrador su línea queda «fuera»
--     (no suma ni sale en el reporte). Nada se borra.
--  4. detalle_nomina_rrhh: detalle para el Excel de RRHH (horas extras, producción, imprevistos y asistencia día por día).
--  5. Parámetro correo_rrhh: a quién se escribe el correo con el reporte.
-- Se puede ejecutar dos veces sin daño.
-- =====================================================================
set statement_timeout = 0;

alter table nomina_lineas add column if not exists grupo text not null default 'operativa';
alter table nomina_lineas add column if not exists fuera boolean not null default false;
alter table nomina_lineas add column if not exists dias_presente integer not null default 0;
alter table nomina_lineas add column if not exists atrasos integer not null default 0;
alter table nomina_lineas add column if not exists faltas integer not null default 0;
alter table nomina_lineas add column if not exists dias_libres integer not null default 0;
alter table nomina_lineas add column if not exists dias_vacaciones integer not null default 0;
alter table nomina_lineas add column if not exists dias_licencia integer not null default 0;
do $$ begin
  alter table nomina_lineas add constraint nomina_lineas_grupo check (grupo in ('operativa', 'administrativa'));
exception when duplicate_object then null; end $$;
comment on column nomina_lineas.grupo is '136: operativa = técnicos (pisos por indicador); administrativa = controlistas, bodega, oficina (sin pisos).';
comment on column nomina_lineas.fuera is '136: true = la ficha se desactivó o ya no es de este tipo; no suma ni sale en el reporte.';
comment on column nomina_lineas.dias_presente is '136: días presente, con atraso o con permiso en el período.';

insert into configuracion (clave, valor, tipo_dato, descripcion) values
 ('correo_rrhh', '', 'texto', 'Nómina: correo de RRHH al que se escribe el reporte de la nómina (puede llevar varios separados por coma).')
on conflict (clave) do nothing;

create or replace function _calcular_nomina(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare n nominas;
begin
  select * into n from nominas where id = p_id;
  insert into nomina_lineas (nomina_id, tecnico_id, piso_calculado, grupo)
  select n.id, t.id, case when t.tipo_personal = 'tecnico' then 'BASE' else 'NO APLICA' end,
         case when t.tipo_personal = 'tecnico' then 'operativa' else 'administrativa' end
    from tecnicos t
   where t.activo and (exists (select 1 from tecnicos_nomina x where x.tecnico_id = t.id)
                    or exists (select 1 from asistencia a where a.tecnico_id = t.id and a.fecha between n.desde and n.hasta))
  on conflict (nomina_id, tecnico_id) do nothing;

  -- Datos de la ficha, días y horas presentes (todos)
  update nomina_lineas l set codigo = t.codigo, nombres = t.nombres, cargo = t.cargo, especialidad = t.especialidad, fecha_ingreso = t.fecha_ingreso,
         grupo = case when t.tipo_personal = 'tecnico' then 'operativa' else 'administrativa' end,
         fuera = not t.activo,
         acta_herramientas = x.acta_herramientas,
         dias_presente = coalesce(a.dp, 0), atrasos = coalesce(a.at, 0), faltas = coalesce(a.fa, 0),
         dias_libres = coalesce(a.dl, 0), dias_vacaciones = coalesce(a.va, 0), dias_licencia = coalesce(a.li, 0),
         horas_presentes = coalesce(a.hp, 0),
         sueldo_base = coalesce(x.sueldo_base, 0), valor_hora = round(coalesce(x.sueldo_base, 0) / 30 / 8, 4),
         incentivo_noche = case when l.actualizado_en is null or l.incentivo_noche = 0 then coalesce(x.incentivo_noche, 0) else l.incentivo_noche end,
         horas_extras_50 = coalesce(h.h50, 0), horas_extras_100 = coalesce(h.h100, 0)
    from tecnicos t
    left join tecnicos_nomina x on x.tecnico_id = t.id
    left join lateral (select sum(horas_presentes) hp,
                              count(*) filter (where estado in ('presente','atraso','permiso')) dp, count(*) filter (where estado = 'atraso') at,
                              count(*) filter (where estado = 'falta') fa, count(*) filter (where estado = 'dia_libre') dl,
                              count(*) filter (where estado = 'vacaciones') va, count(*) filter (where estado = 'licencia_medica') li
                         from asistencia where tecnico_id = t.id and fecha between n.desde and n.hasta) a on true
    left join lateral (select sum(horas) filter (where recargo = 50) h50, sum(horas) filter (where recargo = 100) h100 from horas_extras
                        where tecnico_id = t.id and estado = 'validada' and not anulado and fecha between n.desde and n.hasta) h on true
   where l.nomina_id = n.id and t.id = l.tecnico_id;

  -- Operativa: producción, indicador y piso (la misma utilización de los tableros, con el supervisor de reemplazo del 133)
  update nomina_lineas l set horas_estandar = coalesce(u.horas_estandar, 0), horas_imprevistos = round(coalesce(u.imprevistos_min, 0) / 60.0, 2),
         indicador = u.utilizacion, piso_calculado = _piso(u.utilizacion, n, coalesce(x.aplica_bono, true))
    from tecnicos t
    left join tecnicos_nomina x on x.tecnico_id = t.id
    left join lateral (select * from utilizacion_personal(n.desde, n.hasta) up where up.tecnico_id = t.id) u on true
   where l.nomina_id = n.id and t.id = l.tecnico_id and l.grupo = 'operativa';
  -- Administrativa: sin indicador ni pisos
  update nomina_lineas set horas_estandar = 0, horas_imprevistos = 0, indicador = null, piso_calculado = 'NO APLICA', piso_manual = null, piso_motivo = null
   where nomina_id = n.id and grupo = 'administrativa';

  update nomina_lineas l set
         variable = case when l.grupo = 'administrativa' then 0 else
                      case coalesce(l.piso_manual, l.piso_calculado) when 'PISO 0' then x.bono_piso0 when 'PISO 1' then x.bono_piso0 + x.bono_piso1
                           when 'PISO 2' then x.bono_piso0 + x.bono_piso1 + x.bono_piso2 else 0 end end,
         valor_horas_extras = round(l.valor_hora * (l.horas_extras_50 * 1.5 + l.horas_extras_100 * 2), 2)
    from tecnicos_nomina x where x.tecnico_id = l.tecnico_id and l.nomina_id = n.id;
  update nomina_lineas set variable = 0, valor_horas_extras = 0 where nomina_id = n.id and not exists (select 1 from tecnicos_nomina x where x.tecnico_id = nomina_lineas.tecnico_id);
  update nomina_lineas set total = sueldo_base + variable + valor_horas_extras + incentivo_noche + ajuste where nomina_id = n.id;
end $$;

-- Resumen: lo de siempre (solo la parte operativa: costo hora hombre, pisos, por taller) + la parte administrativa y el total general.
create or replace function resumen_nomina(p_id uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  with l as (select * from nomina_lineas where nomina_id = p_id and not fuera),
  o as (select * from l where grupo = 'operativa'),
  a as (select * from l where grupo = 'administrativa')
  select case when es_maestro() then (
    select jsonb_build_object(
      'total', coalesce(sum(total), 0), 'base', coalesce(sum(sueldo_base), 0), 'variable', coalesce(sum(variable), 0),
      'horas_extras', coalesce(sum(valor_horas_extras), 0), 'incentivos', coalesce(sum(incentivo_noche), 0), 'ajustes', coalesce(sum(ajuste), 0),
      'personas', count(*),
      'horas_presentes', coalesce(sum(horas_presentes), 0), 'horas_estandar', coalesce(sum(horas_estandar), 0),
      'costo_hora_hombre', case when sum(horas_presentes) > 0 then round(sum(total) / sum(horas_presentes), 2) end,
      'valor_inhouse', case when sum(horas_presentes) > 0 then round(sum(horas_estandar) * sum(total) / sum(horas_presentes), 2) end,
      'por_taller', (select coalesce(jsonb_agg(jsonb_build_object('taller', especialidad, 'tecnicos', n, 'total', tot, 'horas_presentes', hp, 'horas_estandar', he,
                       'costo_hora_hombre', case when hp > 0 then round(tot / hp, 2) end, 'valor_inhouse', case when hp > 0 then round(he * tot / hp, 2) end)), '[]')
                       from (select especialidad, count(*) n, sum(total) tot, sum(horas_presentes) hp, sum(horas_estandar) he from o group by 1) x),
      'pisos', (select coalesce(jsonb_object_agg(p, c), '{}') from (select coalesce(piso_manual, piso_calculado) p, count(*) c from o group by 1) y),
      'administrativa', (select jsonb_build_object('personas', count(*), 'total', coalesce(sum(total), 0), 'base', coalesce(sum(sueldo_base), 0),
                           'horas_extras', coalesce(sum(valor_horas_extras), 0), 'incentivos', coalesce(sum(incentivo_noche), 0), 'ajustes', coalesce(sum(ajuste), 0),
                           'horas_presentes', coalesce(sum(horas_presentes), 0), 'faltas', coalesce(sum(faltas), 0)) from a),
      'total_general', (select coalesce(sum(total), 0) from l),
      'horas_extras_general', (select coalesce(sum(valor_horas_extras), 0) from l),
      'horas_extras_h', (select coalesce(sum(horas_extras_50 + horas_extras_100), 0) from l),
      'personas_general', (select count(*) from l),
      'fuera', (select count(*) from nomina_lineas where nomina_id = p_id and fuera))
    from o) end
$$;

-- Detalle para el Excel de RRHH: horas extras validadas, producción de los técnicos, imprevistos aprobados y asistencia día por día.
create or replace function detalle_nomina_rrhh(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare n nominas;
begin
  if not es_maestro() then raise exception 'La nómina la maneja el maestro.'; end if;
  select * into n from nominas where id = p_id;
  if n.id is null then raise exception 'Nómina no encontrada.'; end if;
  return jsonb_build_object(
    'horas_extras', (select coalesce(jsonb_agg(jsonb_build_object('fecha', h.fecha, 'codigo', t.codigo, 'nombres', t.nombres, 'grupo', l.grupo,
                        'horas', h.horas, 'recargo', h.recargo, 'motivo', h.motivo, 'ot', o.numero, 'validado_por', u.nombre_completo, 'comentario', h.comentario)
                        order by l.grupo desc, t.codigo, h.fecha), '[]')
                       from horas_extras h join tecnicos t on t.id = h.tecnico_id
                       join nomina_lineas l on l.nomina_id = n.id and l.tecnico_id = h.tecnico_id and not l.fuera
                       left join ordenes_trabajo o on o.id = h.orden_trabajo_id left join usuarios u on u.id = h.validado_por
                      where h.estado = 'validada' and not h.anulado and h.fecha between n.desde and n.hasta),
    'produccion', (select coalesce(jsonb_agg(jsonb_build_object('fecha', (tr.terminado_en at time zone 'America/Guayaquil')::date, 'codigo', t.codigo, 'nombres', t.nombres,
                        'ot', o.numero, 'unidad', coalesce(v.codigo, v.placa, o.fabricacion_descripcion), 'taller', tr.taller,
                        'trabajo', concat_ws(' · ', tr.sistema_nombre, tr.intervencion_nombre, tr.elemento_nombre), 'porcentaje', tt.porcentaje, 'horas', tt.horas)
                        order by t.codigo, tr.terminado_en), '[]')
                     from ot_trabajo_tecnicos tt join ot_trabajos tr on tr.id = tt.trabajo_id join ordenes_trabajo o on o.id = tr.orden_trabajo_id
                     left join vehiculos v on v.id = o.vehiculo_id join tecnicos t on t.id = tt.tecnico_id
                     join nomina_lineas l on l.nomina_id = n.id and l.tecnico_id = tt.tecnico_id and not l.fuera and l.grupo = 'operativa'
                    where not tt.anulado and not tr.anulado and tr.estado = 'terminado'
                      and (tr.terminado_en at time zone 'America/Guayaquil')::date between n.desde and n.hasta),
    'imprevistos', (select coalesce(jsonb_agg(jsonb_build_object('fecha', (im.creado_en at time zone 'America/Guayaquil')::date, 'codigo', t.codigo, 'nombres', t.nombres,
                        'ot', o.numero, 'motivo', im.motivo, 'detalle', im.detalle, 'minutos', im.minutos) order by t.codigo, im.creado_en), '[]')
                      from ot_imprevistos im join tecnicos t on t.id = im.tecnico_id left join ordenes_trabajo o on o.id = im.orden_trabajo_id
                      join nomina_lineas l on l.nomina_id = n.id and l.tecnico_id = im.tecnico_id and not l.fuera and l.grupo = 'operativa'
                     where not im.anulado and im.estado = 'aprobado' and (im.creado_en at time zone 'America/Guayaquil')::date between n.desde and n.hasta),
    'asistencia', (select coalesce(jsonb_agg(jsonb_build_object('fecha', a.fecha, 'codigo', t.codigo, 'nombres', t.nombres, 'grupo', l.grupo, 'estado', a.estado,
                        'entrada', a.hora_entrada, 'salida', a.hora_salida, 'horas', a.horas_presentes, 'descuento', a.horas_descuento,
                        'reemplazo', a.supervisor_reemplazo, 'comentario', a.comentario) order by l.grupo desc, t.codigo, a.fecha), '[]')
                     from asistencia a join tecnicos t on t.id = a.tecnico_id
                     join nomina_lineas l on l.nomina_id = n.id and l.tecnico_id = a.tecnico_id and not l.fuera
                    where a.fecha between n.desde and n.hasta),
    'correo_rrhh', parametro_texto('correo_rrhh', ''));
end $$;
revoke execute on function detalle_nomina_rrhh(uuid) from public, anon;
grant execute on function detalle_nomina_rrhh(uuid) to authenticated;
comment on function detalle_nomina_rrhh(uuid) is '136: detalle de la nómina para el Excel de RRHH (solo maestro).';

-- Las nóminas en borrador toman las dos partes al pulsar «Recalcular» en la pantalla
-- (no se recalculan aquí: desde el editor de SQL no hay usuario y el indicador saldría vacío).

notify pgrst, 'reload schema';
select 'Listo 136: nómina operativa y administrativa, y detalle para RRHH.' as resultado;
