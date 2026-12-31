-- =====================================================================
-- 137 · Quién entra en la nómina del taller
--  · Ficha de personal: marca «En la nómina» (tecnicos.en_nomina). Solo las fichas marcadas entran
--    a la nómina (parte operativa o administrativa según su tipo de personal). Nadie más.
--  · Al instalar: quedan marcados los técnicos activos; el personal administrativo queda SIN marcar
--    (se marca en Nómina → Esquema de pago, o con el script privado de la lista del taller).
--  · Un técnico nuevo entra marcado; una ficha administrativa nueva entra sin marcar.
--  · Al recalcular un borrador, quien no está marcado queda «fuera» (no suma). Nada se borra.
-- Se puede ejecutar dos veces sin daño.
-- =====================================================================
set statement_timeout = 0;

do $$ begin
  if not exists (select 1 from information_schema.columns where table_name = 'tecnicos' and column_name = 'en_nomina') then
    alter table tecnicos add column en_nomina boolean not null default false;
    update tecnicos set en_nomina = true where activo and tipo_personal = 'tecnico';
  end if;
end $$;
comment on column tecnicos.en_nomina is '137: la persona entra en la nómina del taller (operativa si es técnico, administrativa si es administrativo).';

-- Técnico nuevo: entra a la nómina
create or replace function tg_tecnico_en_nomina() returns trigger
language plpgsql as $$
begin
  if new.tipo_personal = 'tecnico' then new.en_nomina := true; end if;
  return new;
end $$;
drop trigger if exists t3_en_nomina on tecnicos;
create trigger t3_en_nomina before insert on tecnicos for each row execute function tg_tecnico_en_nomina();

create or replace function marcar_en_nomina(p_tecnico uuid, p_si boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not es_maestro() then raise exception 'La nómina la maneja el maestro.'; end if;
  update tecnicos set en_nomina = coalesce(p_si, false) where id = p_tecnico;
  if not found then raise exception 'Ficha no encontrada.'; end if;
end $$;
revoke execute on function marcar_en_nomina(uuid, boolean) from public, anon;
grant execute on function marcar_en_nomina(uuid, boolean) to authenticated;

-- La nómina toma solo a quienes están en la nómina
create or replace function _calcular_nomina(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare n nominas;
begin
  select * into n from nominas where id = p_id;
  insert into nomina_lineas (nomina_id, tecnico_id, piso_calculado, grupo)
  select n.id, t.id, case when t.tipo_personal = 'tecnico' then 'BASE' else 'NO APLICA' end,
         case when t.tipo_personal = 'tecnico' then 'operativa' else 'administrativa' end
    from tecnicos t
   where t.activo and t.en_nomina
  on conflict (nomina_id, tecnico_id) do nothing;

  update nomina_lineas l set codigo = t.codigo, nombres = t.nombres, cargo = t.cargo, especialidad = t.especialidad, fecha_ingreso = t.fecha_ingreso,
         grupo = case when t.tipo_personal = 'tecnico' then 'operativa' else 'administrativa' end,
         fuera = not (t.activo and t.en_nomina),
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

  update nomina_lineas l set horas_estandar = coalesce(u.horas_estandar, 0), horas_imprevistos = round(coalesce(u.imprevistos_min, 0) / 60.0, 2),
         indicador = u.utilizacion, piso_calculado = _piso(u.utilizacion, n, coalesce(x.aplica_bono, true))
    from tecnicos t
    left join tecnicos_nomina x on x.tecnico_id = t.id
    left join lateral (select * from utilizacion_personal(n.desde, n.hasta) up where up.tecnico_id = t.id) u on true
   where l.nomina_id = n.id and t.id = l.tecnico_id and l.grupo = 'operativa';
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

notify pgrst, 'reload schema';
select 'Listo 137: solo entra en la nómina el personal marcado «En la nómina».' as resultado,
       (select count(*) from tecnicos where activo and en_nomina) as marcados_ahora;
