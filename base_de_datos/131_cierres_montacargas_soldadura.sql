-- 131: cierres de la OT para montacargas y soldadura.
--  1) Permiso nuevo «Cerrar mecánica en OT de montacargas» (cierre_mecanica_montacargas): hace el cierre de mecánica
--     SOLO en OT de montacargas (ej. quien gestiona los montacargas). El jefe de montacargas ya podía; ahora también
--     el supervisor de montacargas.
--  2) Permiso nuevo «Ver OT de montacargas» (ver_ot_montacargas): el supervisor o el líder de taller que lo tenga ve las
--     OT de montacargas y trabaja su parte (ej. el líder de soldadura registra y cierra soldadura), sin el módulo de
--     montacargas. El líder de soldadura sigue sin poder cerrar mecánica ni bodega.
-- Ejecutar después del 129. Se puede repetir sin daño.
set statement_timeout = 0;

-- Permisos que el maestro da en Usuarios
alter table usuarios drop constraint if exists usuarios_permisos_extra_check;
alter table usuarios add constraint usuarios_permisos_extra_check check (permisos_extra <@ array['bodega_soldadura','bodega','aprobar_ajustes','gestion_personal','ver_costos',
  'editar_catalogos','compras','actas','aprobar_cambios_bodega','ventas','cartera','montacargas','lineas_ot','rrhh','revisiones_360','ot_cuadrilla','cierre_mecanica','cierre_soldadura',
  'cierre_mecanica_montacargas','ver_ot_montacargas']);

-- ¿Quién ve y maneja cada OT? (misma regla al leer y al escribir)
create or replace function ve_ot_de(p_vehiculo uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select case
    when rol_actual() = 'jefe_montacargas' then coalesce(_es_montacargas(p_vehiculo), false)
    when rol_actual() in ('supervisor','lider_taller') then not coalesce(_es_montacargas(p_vehiculo), false) or tiene_permiso('montacargas') or tiene_permiso('ver_ot_montacargas')
    else true end
$$;

drop policy if exists leer on ordenes_trabajo;
create policy leer on ordenes_trabajo for select to authenticated using (
  (select rol_actual()) is not null and
  case
    when (select rol_actual()) = 'jefe_montacargas'
      then coalesce(array[vehiculo_id] <@ (select _ids_montacargas()), false)
    when (select rol_actual()) in ('supervisor', 'lider_taller')
      then vehiculo_id is null or (select tiene_permiso('montacargas')) or (select tiene_permiso('ver_ot_montacargas'))
           or not (array[vehiculo_id] <@ (select _ids_montacargas()))
    else true
  end);

create or replace function _chequear_ambiente_ot(p_ot uuid, p_vehiculo uuid default null) returns void
language plpgsql stable security definer set search_path = public as $$
declare v_r text := rol_actual(); v_mc boolean;
begin
  if v_r is null or v_r not in ('supervisor','lider_taller','jefe_montacargas') then return; end if;
  v_mc := case when p_vehiculo is not null then coalesce(_es_montacargas(p_vehiculo), false) else _ot_es_montacargas(p_ot) end;
  if v_r = 'jefe_montacargas' and not v_mc then raise exception 'Usted solo maneja OT de montacargas.'; end if;
  if v_r in ('supervisor','lider_taller') and v_mc and not (tiene_permiso('montacargas') or tiene_permiso('ver_ot_montacargas')) then
    raise exception 'Las OT de montacargas las maneja el jefe de montacargas.'; end if;
end $$;

-- ¿Quién cierra cada área?
create or replace function _puede_cierre_area(p_ot uuid, p_area text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(case p_area
    when 'mecanica' then rol_actual() in ('maestro','gerente','supervisor') or tiene_permiso('cierre_mecanica')
                         or ((rol_actual() in ('jefe_montacargas','supervisor_montacargas') or tiene_permiso('cierre_mecanica_montacargas'))
                             and coalesce(_ot_es_montacargas(p_ot), false))
    when 'soldadura' then rol_actual() in ('maestro','gerente') or taller_lider() = 'soldadura' or tiene_permiso('cierre_soldadura')
    when 'bodega' then tiene_permiso('bodega')
    else false end, false)
$$;

-- Mensaje más claro cuando no puede cerrar
do $$
declare d text := pg_get_functiondef('cerrar_area_ot(uuid,text,text)'::regprocedure);
        viejo text := $q$'El cierre de mecánica lo hace el jefe de patio (supervisor), el gerente o el maestro.'$q$;
        nuevo text := $q$'El cierre de mecánica lo hace el jefe de patio (supervisor), el gerente o el maestro; en OT de montacargas, también quien gestiona montacargas.'$q$;
begin
  if position(nuevo in d) > 0 then return; end if;
  if position(viejo in d) = 0 then raise notice 'No se cambió el mensaje de cerrar_area_ot (ya era distinto).'; return; end if;
  execute replace(d, viejo, nuevo);
end $$;

comment on function _puede_cierre_area(uuid, text) is '131: mecánica = maestro, gerente, supervisor o permiso cierre_mecanica; en OT de montacargas también jefe/supervisor de montacargas o permiso cierre_mecanica_montacargas. Soldadura = líder de soldadura o permiso cierre_soldadura. Bodega = permiso bodega.';
comment on function ve_ot_de(uuid) is '131: el supervisor y el líder de taller ven OT de montacargas solo con el permiso montacargas o ver_ot_montacargas.';

notify pgrst, 'reload schema';
select 'Listo 131: cierre de mecánica en OT de montacargas y permiso «Ver OT de montacargas».' as resultado;
