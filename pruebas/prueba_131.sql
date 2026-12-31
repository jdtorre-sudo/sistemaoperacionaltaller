-- Prueba del 131: cierre de mecánica en OT de montacargas y permiso «Ver OT de montacargas» (líder de soldadura).
-- Antes: reiniciar_bd.sh, preparar_fase9.sql y el 131. Datos inventados.
\set ON_ERROR_STOP 1
-- OT de montacargas (MC002) con un trabajo de mecánica terminado y uno de soldadura pendiente; y una OT de camión
insert into ordenes_trabajo (numero, vehiculo_id, motivo_ingreso, lectura, estado, fecha_apertura)
 select 'OT-P131-MC', id, 'correctivo', 100, 'recepcion', now() from vehiculos where codigo = 'MC002';
insert into ordenes_trabajo (numero, vehiculo_id, motivo_ingreso, lectura, estado, fecha_apertura)
 select 'OT-P131-CA', id, 'correctivo', 100, 'recepcion', now() from vehiculos where codigo = 'DP176';
select id as mc from ordenes_trabajo where numero = 'OT-P131-MC' \gset
select id as ca from ordenes_trabajo where numero = 'OT-P131-CA' \gset
insert into ot_trabajos (orden_trabajo_id, numero_linea, taller, intervencion_id, sistema_nombre, intervencion_nombre, cantidad, horas_unitarias, horas_estandar, estado, origen)
 select :'mc', row_number() over (order by x.taller), x.taller, x.id, 'S', x.nombre, 1, 1, 1, case x.taller when 'mecanica' then 'terminado' else 'pendiente' end, 'preventivo'
   from (select distinct on (s.taller) s.taller, i.id, i.nombre from intervenciones i join sistemas s on s.id = i.sistema_id where i.activo and s.equipo = 'montacargas' order by s.taller, i.nombre) x;
insert into ot_trabajos (orden_trabajo_id, numero_linea, taller, intervencion_id, sistema_nombre, intervencion_nombre, cantidad, horas_unitarias, horas_estandar, estado, origen)
 select :'ca', 1, 'mecanica', i.id, 'S', i.nombre, 1, 1, 1, 'terminado', 'preventivo' from intervenciones i join sistemas s on s.id = i.sistema_id where i.activo and s.equipo = 'camion' and s.taller = 'mecanica' limit 1;
-- revisión de 20 puntos y control de soldadura aprobados (lo hacen técnico y líder; aquí se ponen directo)
insert into ot_control_calidad (orden_trabajo_id, taller, resultado) values (:'mc', 'mecanica', 'aprobado'), (:'mc', 'soldadura', 'aprobado'), (:'ca', 'mecanica', 'aprobado');

\echo '--- 1. Supervisor de montacargas: cierra mecánica solo en OT de montacargas'
set request.jwt.claim.sub = '62626262-6262-6262-6262-626262626262';
do $$ declare ok boolean := false; begin
  begin perform cerrar_area_ot((select id from ordenes_trabajo where numero = 'OT-P131-CA'), 'mecanica'); exception when others then ok := sqlerrm like '%jefe de patio%'; end;
  assert ok, 'en OT de camión no puede cerrar mecánica';
end $$;
select cerrar_area_ot(:'mc', 'mecanica') is not null as ok \gset

\echo '--- 2. Usuario con el permiso «Cerrar mecánica en OT de montacargas» (un bodeguero de prueba): igual, solo montacargas'
update usuarios set permisos_extra = array['cierre_mecanica_montacargas'] where id = '33333333-3333-3333-3333-333333333333';
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
do $$ begin
  assert (select (x->>'puede')::boolean from jsonb_array_elements(cierres_ot((select id from ordenes_trabajo where numero = 'OT-P131-MC'))) x where x->>'area' = 'mecanica'), 'con el permiso puede en montacargas';
  assert not (select (x->>'puede')::boolean from jsonb_array_elements(cierres_ot((select id from ordenes_trabajo where numero = 'OT-P131-CA'))) x where x->>'area' = 'mecanica'), 'con el permiso no puede en camiones';
end $$;
update usuarios set permisos_extra = '{}' where id = '33333333-3333-3333-3333-333333333333';

\echo '--- 3. Líder de soldadura sin el permiso: no ve la OT de montacargas'
set request.jwt.claim.sub = '77777777-7777-7777-7777-777777777777';
set role authenticated;
select count(*) = 0 as ok from ordenes_trabajo where numero = 'OT-P131-MC' \gset
\if :ok \else \echo 'FALLÓ: sin permiso no debe ver la OT de montacargas' \q \endif
do $$ declare ok boolean := false; begin
  begin update ot_trabajos set observacion = 'x' where orden_trabajo_id = (select id from ordenes_trabajo where numero = 'OT-P131-MC'); exception when others then ok := true; end;
end $$;
reset role;

\echo '--- 4. Con «Ver OT de montacargas»: ve la OT, trabaja soldadura y cierra SOLO soldadura'
update usuarios set permisos_extra = array['ver_ot_montacargas'] where id = '77777777-7777-7777-7777-777777777777';
set role authenticated;
select count(*) = 1 as ok from ordenes_trabajo where numero = 'OT-P131-MC' \gset
\if :ok \else \echo 'FALLÓ: con el permiso debe ver la OT de montacargas' \q \endif
reset role;
update ot_trabajos set estado = 'terminado', terminado_en = now(), observacion = 'soldado por el líder' where orden_trabajo_id = :'mc' and taller = 'soldadura';
do $$ declare ok boolean := false; begin
  begin update ot_trabajos set observacion = 'no' where orden_trabajo_id = (select id from ordenes_trabajo where numero = 'OT-P131-MC') and taller = 'mecanica'; exception when others then ok := true; end;
  assert ok, 'el líder de soldadura no toca mecánica';
  assert not (select (x->>'puede')::boolean from jsonb_array_elements(cierres_ot((select id from ordenes_trabajo where numero = 'OT-P131-MC'))) x where x->>'area' = 'mecanica'), 'no cierra mecánica';
  assert not (select (x->>'puede')::boolean from jsonb_array_elements(cierres_ot((select id from ordenes_trabajo where numero = 'OT-P131-MC'))) x where x->>'area' = 'bodega'), 'no cierra bodega';
end $$;
select cerrar_area_ot(:'mc', 'soldadura') is not null as ok \gset
do $$ begin
  assert (select string_agg(area, ',' order by area) from ot_cierres_area where orden_trabajo_id = (select id from ordenes_trabajo where numero = 'OT-P131-MC') and not anulado) = 'mecanica,soldadura', 'quedan los dos cierres';
end $$;
\echo 'PRUEBA 131 OK'
