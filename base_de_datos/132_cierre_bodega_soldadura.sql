-- 132: cuarto cierre de la OT: «Bodega de soldadura».
-- La bodega de soldadura se maneja aparte de la bodega general. Si la OT tiene insumos despachados de la bodega de
-- soldadura, antes de cerrar la OT el líder de soldadura (o quien tenga el permiso «Cerrar soldadura en la OT»,
-- el gerente o el maestro) revisa esos insumos y hace el cierre de bodega de soldadura. Después ya no se despachan,
-- devuelven ni anulan insumos de soldadura en esa OT (salvo reabrir el cierre con motivo).
-- Ejecutar después del 131. Se puede repetir sin daño.
set statement_timeout = 0;

alter table ot_cierres_area drop constraint if exists ot_cierres_area_area_check;
alter table ot_cierres_area add constraint ot_cierres_area_area_check check (area in ('mecanica','soldadura','bodega','bodega_soldadura'));

-- ¿Aplica? Bodega de soldadura: si la OT tiene despachos de la bodega de soldadura
create or replace function _ot_cierre_aplica(p_ot uuid, p_area text) returns boolean
language sql stable security definer set search_path = public as $$
  select case p_area
    when 'mecanica' then true
    when 'soldadura' then exists (select 1 from ot_trabajos where orden_trabajo_id = p_ot and taller = 'soldadura' and not anulado)
    when 'bodega' then exists (select 1 from ot_repuestos where orden_trabajo_id = p_ot and not anulado)
    when 'bodega_soldadura' then exists (select 1 from soldadura_movimientos where orden_trabajo_id = p_ot and origen = 'despacho_ot' and not anulado)
    else false end
$$;

-- ¿Quién cierra cada área? (131 + bodega de soldadura)
create or replace function _puede_cierre_area(p_ot uuid, p_area text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(case p_area
    when 'mecanica' then rol_actual() in ('maestro','gerente','supervisor') or tiene_permiso('cierre_mecanica')
                         or ((rol_actual() in ('jefe_montacargas','supervisor_montacargas') or tiene_permiso('cierre_mecanica_montacargas'))
                             and coalesce(_ot_es_montacargas(p_ot), false))
    when 'soldadura' then rol_actual() in ('maestro','gerente') or taller_lider() = 'soldadura' or tiene_permiso('cierre_soldadura')
    when 'bodega' then tiene_permiso('bodega')
    when 'bodega_soldadura' then rol_actual() in ('maestro','gerente') or taller_lider() = 'soldadura' or tiene_permiso('cierre_soldadura')
    else false end, false)
$$;

create or replace function condiciones_area_ot(p_ot uuid, p_area text) returns jsonb
language sql stable security definer set search_path = public as $$
  select case p_area
    when 'mecanica' then jsonb_build_array(
      jsonb_build_object('n', 'Trabajos de mecánica terminados o no realizados', 'ok', not exists (select 1 from ot_trabajos where orden_trabajo_id = p_ot and taller = 'mecanica' and not anulado and estado in ('pendiente','en_proceso'))),
      jsonb_build_object('n', 'Revisión de 20 puntos del mecánico', 'ok', not _ot_exige_revision(p_ot) or exists (select 1 from ot_control_calidad where orden_trabajo_id = p_ot and taller = 'mecanica' and resultado = 'aprobado' and not anulado)))
    when 'soldadura' then jsonb_build_array(
      jsonb_build_object('n', 'Trabajos de soldadura terminados o no realizados', 'ok', not exists (select 1 from ot_trabajos where orden_trabajo_id = p_ot and taller = 'soldadura' and not anulado and estado in ('pendiente','en_proceso'))),
      jsonb_build_object('n', 'Control de calidad de soldadura aprobado', 'ok', not _ot_exige_calidad(p_ot, 'soldadura') or exists (select 1 from ot_control_calidad where orden_trabajo_id = p_ot and taller = 'soldadura' and resultado = 'aprobado' and not anulado)))
    when 'bodega' then jsonb_build_array(
      jsonb_build_object('n', 'Sin cambios de repuestos esperando aprobación', 'ok', not exists (select 1 from ot_repuestos_cambios where orden_trabajo_id = p_ot and estado = 'pendiente')))
    when 'bodega_soldadura' then jsonb_build_array(
      jsonb_build_object('n', 'Trabajos de soldadura terminados o no realizados', 'ok', not exists (select 1 from ot_trabajos where orden_trabajo_id = p_ot and taller = 'soldadura' and not anulado and estado in ('pendiente','en_proceso'))))
    else '[]'::jsonb end
$$;

create or replace function cierres_ot(p_ot uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object(
      'area', a.area, 'aplica', _ot_cierre_aplica(p_ot, a.area), 'cerrado', c.id is not null,
      'por', u.nombre_completo, 'en', c.creado_en, 'observacion', c.observacion,
      'puede', _puede_cierre_area(p_ot, a.area), 'condiciones', condiciones_area_ot(p_ot, a.area)) order by a.n), '[]'::jsonb)
  from (values (1, 'mecanica'), (2, 'soldadura'), (3, 'bodega'), (4, 'bodega_soldadura')) a(n, area)
  left join ot_cierres_area c on c.orden_trabajo_id = p_ot and c.area = a.area and not c.anulado
  left join usuarios u on u.id = c.creado_por
  where rol_actual() is not null
$$;

create or replace function cerrar_area_ot(p_ot uuid, p_area text, p_observacion text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_falta text; v_nombre text := case p_area when 'mecanica' then 'mecánica' when 'soldadura' then 'soldadura' when 'bodega' then 'bodega'
                                                   when 'bodega_soldadura' then 'bodega de soldadura' end;
begin
  if v_nombre is null then raise exception 'Área no válida.'; end if;
  if not ot_abierta(p_ot) then raise exception 'La OT está cerrada o anulada.'; end if;
  if not _puede_cierre_area(p_ot, p_area) then
    raise exception '%', case p_area when 'mecanica' then 'El cierre de mecánica lo hace el jefe de patio (supervisor), el gerente o el maestro; en OT de montacargas, también quien gestiona montacargas.'
      when 'soldadura' then 'El cierre de soldadura lo hace el líder de soldadura (o quien tenga el permiso «Cerrar soldadura en la OT»), el gerente o el maestro.'
      when 'bodega_soldadura' then 'El cierre de bodega de soldadura lo hace el líder de soldadura (o quien tenga el permiso «Cerrar soldadura en la OT»), el gerente o el maestro.'
      else 'El cierre de bodega lo hace el bodeguero, el gerente o el maestro.' end;
  end if;
  if not _ot_cierre_aplica(p_ot, p_area) then raise exception 'Esta OT no tiene nada de % para cerrar.', v_nombre; end if;
  if _ot_area_cerrada(p_ot, p_area) then raise exception 'El cierre de % ya está hecho.', v_nombre; end if;
  select string_agg(x->>'n', '; ') into v_falta from jsonb_array_elements(condiciones_area_ot(p_ot, p_area)) x where not (x->>'ok')::boolean;
  if v_falta is not null then raise exception 'Para el cierre de % falta: %.', v_nombre, v_falta; end if;
  insert into ot_cierres_area (orden_trabajo_id, area, observacion) values (p_ot, p_area, nullif(trim(p_observacion), ''));
  return cierres_ot(p_ot);
end $$;

-- Bloqueo: con el cierre de soldadura o el de bodega de soldadura no se despachan, devuelven ni anulan insumos de soldadura
create or replace function tg_cierre_area_soldadura() returns trigger
language plpgsql as $$
begin
  if usuario_actual() is null or importando() or new.orden_trabajo_id is null or new.origen not in ('despacho_ot','devolucion_ot') then return new; end if;
  if tg_op = 'UPDATE' and new.anulado is not distinct from old.anulado and new.salida is not distinct from old.salida and new.entrada is not distinct from old.entrada then return new; end if;
  if _ot_area_cerrada(new.orden_trabajo_id, 'bodega_soldadura') then
    raise exception 'El cierre de bodega de soldadura de esta OT ya se hizo: no se despachan, devuelven ni anulan insumos de soldadura. Si hace falta, reabra ese cierre en la pestaña Cierre (con el motivo).';
  end if;
  if tg_op = 'INSERT' and new.origen = 'despacho_ot' and _ot_area_cerrada(new.orden_trabajo_id, 'soldadura') then
    raise exception 'El cierre de soldadura de esta OT ya se hizo: no se despachan más insumos de soldadura. Si hace falta, reabra ese cierre en la pestaña Cierre (con el motivo).';
  end if;
  return new;
end $$;
drop trigger if exists t4_cierre_area on soldadura_movimientos;
create trigger t4_cierre_area before insert or update on soldadura_movimientos for each row execute function tg_cierre_area_soldadura();

-- Para cerrar la OT también hace falta el cierre de bodega de soldadura (si tiene insumos de soldadura)
do $$
declare d text := pg_get_functiondef('condiciones_cierre_ot(uuid)'::regprocedure);
        ancla text := $q$'ok', not _ot_cierre_aplica(p_ot, 'bodega') or _ot_area_cerrada(p_ot, 'bodega'))$q$;
        nuevo text := $q$,
    jsonb_build_object('k', 'cierre_bodega_soldadura', 'n', 'Cierre de bodega de soldadura (insumos revisados)', 'aplica', _ot_cierre_aplica(p_ot, 'bodega_soldadura'), 'ok', not _ot_cierre_aplica(p_ot, 'bodega_soldadura') or _ot_area_cerrada(p_ot, 'bodega_soldadura'))$q$;
begin
  if position('cierre_bodega_soldadura' in d) > 0 then return; end if;
  if position(ancla in d) = 0 then raise exception 'No se encontró el cierre de bodega en condiciones_cierre_ot: avise al programador.'; end if;
  execute replace(d, ancla, ancla || nuevo);
end $$;

comment on column ot_cierres_area.area is 'mecanica | soldadura | bodega | bodega_soldadura (132: insumos de la bodega de soldadura, lo cierra el líder de soldadura).';

notify pgrst, 'reload schema';
select 'Listo 132: cierre de bodega de soldadura en la OT.' as resultado;
