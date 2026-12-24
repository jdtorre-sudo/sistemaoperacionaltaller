-- 104: sistema más rápido (OT, actas, conteos y demás pantallas).
-- No cambia lo que cada usuario puede ver: solo hace que la base lo calcule más rápido.
-- 1) La regla de seguridad de las OT ya no pregunta «¿quién es el usuario?» por cada OT (antes, con 10 000 OT,
--    lo preguntaba 10 000 veces para mostrar una lista).
-- 2) Las reglas creadas después del 098 también se calculan una sola vez por consulta.
-- 3) Índices (como el índice de un libro) en las columnas con que se buscan OT, actas, conteos, compras y rescates.
-- Se puede correr más de una vez sin problema.

-- 1) OT: lista de montacargas calculada una sola vez por consulta
create or replace function _ids_montacargas() returns uuid[] language sql stable security definer set search_path = public as $$
  select coalesce(array_agg(v.id), '{}') from vehiculos v join tipos_vehiculo t on t.id = v.tipo_vehiculo_id where t.diagrama = 'montacargas'
$$;
grant execute on function _ids_montacargas() to authenticated;

-- Misma regla que ve_ot_de(): el jefe de montacargas ve solo montacargas; supervisor y líder de taller no ven
-- montacargas salvo con el permiso «montacargas»; los demás roles activos ven todas.
drop policy if exists leer on ordenes_trabajo;
create policy leer on ordenes_trabajo for select to authenticated using (
  (select rol_actual()) is not null and
  case
    when (select rol_actual()) = 'jefe_montacargas'
      then coalesce(array[vehiculo_id] <@ (select _ids_montacargas()), false)
    when (select rol_actual()) in ('supervisor', 'lider_taller')
      then vehiculo_id is null or (select tiene_permiso('montacargas')) or not (array[vehiculo_id] <@ (select _ids_montacargas()))
    else true
  end);

-- 2) Reglas nuevas (100 a 103): «¿quién es el usuario?» una vez por consulta, no por fila (mismo método del 098)
do $$
declare r record; v_q text; v_c text; n int := 0;
  pat constant text := '(?<!SELECT )\m(rol_actual|usuario_actual|tecnico_actual|es_jefe|es_maestro|es_gerencia|puede_parados|tiene_permiso|ve_[a-z_]+)\(((''[^'']*''::text)?)\)';
begin
  for r in select pol.polname, c.relname, pg_get_expr(pol.polqual, pol.polrelid) as q, pg_get_expr(pol.polwithcheck, pol.polrelid) as c
             from pg_policy pol join pg_class c on c.oid = pol.polrelid join pg_namespace s on s.oid = c.relnamespace
            where s.nspname = 'public' loop
    v_q := regexp_replace(r.q, pat, '(SELECT \1(\2))', 'g');
    v_c := regexp_replace(r.c, pat, '(SELECT \1(\2))', 'g');
    if v_q is distinct from r.q or v_c is distinct from r.c then
      execute format('alter policy %I on public.%I', r.polname, r.relname)
           || case when r.q is not null then ' using (' || v_q || ')' else '' end
           || case when r.c is not null then ' with check (' || v_c || ')' else '' end;
      n := n + 1;
    end if;
  end loop;
  raise notice '104: % reglas de seguridad optimizadas.', n;
end $$;

-- 3) Índices para buscar rápido
create index if not exists ot_fecha_apertura_idx      on ordenes_trabajo (fecha_apertura);
create index if not exists ot_conductor_idx           on ordenes_trabajo (conductor_id);
create index if not exists comentarios_ot_ot_idx      on comentarios_ot (orden_trabajo_id);
create index if not exists danos_vehiculo_ot_idx      on danos_vehiculo (orden_trabajo_id);
create index if not exists danos_vehiculo_ae_idx      on danos_vehiculo (acta_entrega_id);
create index if not exists danos_vehiculo_ar_idx      on danos_vehiculo (acta_recepcion_id);
create index if not exists ot_imprevistos_ot_idx      on ot_imprevistos (orden_trabajo_id);
create index if not exists ot_calidad_ot_idx          on ot_control_calidad (orden_trabajo_id);
create index if not exists ot_trabajos_solicitud_idx  on ot_trabajos (solicitud_id);
create index if not exists ot_trabajos_hallazgo_idx   on ot_trabajos (hallazgo_id);
create index if not exists ot_repuestos_trabajo_idx   on ot_repuestos (trabajo_id);
create index if not exists ot_repuestos_articulo_idx  on ot_repuestos (articulo_id);
create index if not exists ot_repcambios_ot_idx       on ot_repuestos_cambios (orden_trabajo_id);
create index if not exists ot_recetas_ot_idx          on ot_recetas_cargadas (orden_trabajo_id);
create index if not exists ot_terceros_trabajo_idx    on ot_terceros (trabajo_id);
create index if not exists actas_entrega_veh_idx      on actas_entrega (vehiculo_id, fecha_hora);
create index if not exists actas_entrega_fecha_idx    on actas_entrega (fecha_hora);
create index if not exists actas_entrega_cond_idx     on actas_entrega (conductor_id);
create index if not exists actas_recepcion_fecha_idx  on actas_recepcion (fecha_hora);
create index if not exists actas_recepcion_cond_idx   on actas_recepcion (conductor_id);
create index if not exists actas_recepcion_ot_idx     on actas_recepcion (orden_trabajo_id);
create index if not exists actas_nov_veh_idx          on actas_novedades (vehiculo_id);
create index if not exists actas_nov_ae_idx           on actas_novedades (acta_entrega_id);
create index if not exists actas_nov_ar_idx           on actas_novedades (acta_recepcion_id);
create index if not exists actas_nov_ot_idx           on actas_novedades (orden_trabajo_id);
create index if not exists actas_alertas_veh_idx      on actas_alertas (vehiculo_id);
create index if not exists mov_inv_ot_idx             on movimientos_inventario (orden_trabajo_id);
create index if not exists mov_inv_veh_idx            on movimientos_inventario (vehiculo_id);
create index if not exists inv_toma_lineas_art_idx    on inv_toma_lineas (articulo_id);
create index if not exists inv_conteos_mes_art_idx    on inv_conteos_mes (articulo_id);
create index if not exists compras_lineas_art_idx     on compras_lineas (articulo_id);
create index if not exists compras_recep_sol_idx      on compras_recepciones (solicitud_id);
create index if not exists compras_recitems_rec_idx   on compras_recepcion_items (recepcion_id);
create index if not exists compras_recitems_lin_idx   on compras_recepcion_items (linea_id);
create index if not exists compras_cotitems_lin_idx   on compras_cotizacion_items (linea_id);
create index if not exists compras_dev_lin_idx        on compras_devoluciones (linea_id);
create index if not exists rescates_ot_idx            on rescates (orden_trabajo_id);
create index if not exists rescates_veh_idx           on rescates (vehiculo_id);
create index if not exists sid_turnos_cond_idx        on sid_turnos (conductor_id);
create index if not exists sid_eventos_turno_idx      on sid_eventos (turno_id);
create index if not exists vehiculos_conductor_idx    on vehiculos (conductor_asignado_id);
create index if not exists vehiculos_tipo_idx         on vehiculos (tipo_vehiculo_id);

analyze;
notify pgrst, 'reload schema';
select 'Listo 104: sistema más rápido (regla de OT, reglas nuevas e índices).' as resultado;
