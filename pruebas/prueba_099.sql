-- Prueba del 099: la vista v_trabajos_por_tecnico trae una fila por técnico y trabajo, con sus horas,
-- y respeta los permisos de quien consulta. Antes: reiniciar_bd.sh (y todos los scripts hasta el 099). Datos inventados.
\set ON_ERROR_STOP 1
do $$ declare v uuid; o uuid; t uuid; begin
  select id into v from vehiculos where codigo = 'DP180';
  insert into ordenes_trabajo (numero, vehiculo_id, estado, motivo_ingreso, lectura, fecha_apertura, falla_reportada)
  values ('OT-T099-00002', v, 'en_reparacion', 'correctivo', 999999, now() - interval '2 days', 'prueba 099') returning id into o;
  insert into ot_trabajos (orden_trabajo_id, numero_linea, taller, intervencion_id, sistema_nombre, intervencion_nombre, cantidad, horas_unitarias, horas_estandar, estado, origen, terminado_en)
  select o, 1, 'mecanica', i.id, 'Caja', i.nombre, 1, 2, 2, 'terminado', 'preventivo', now() from intervenciones i limit 1 returning id into t;
  insert into ot_trabajo_tecnicos (trabajo_id, tecnico_id, porcentaje) select t, id, 50 from tecnicos where codigo in ('M01', 'M02');
end $$;

set role authenticated;
set request.jwt.claim.sub = '88888888-8888-8888-8888-888888888888';
\echo '--- 1. el gerente ve una fila por técnico, con sus horas y fecha de cambio'
select (count(*) = 2 and count(distinct tecnico_codigo) = 2 and bool_and(horas > 0) and bool_and(modificado_en is not null)
        and bool_and(unidad = 'DP180') and bool_and(estado = 'terminado')) as ok1
  from v_trabajos_por_tecnico where ot_numero = 'OT-T099-00002' \gset
\if :ok1
\else
  \echo 'FALLA: la vista no trae los dos técnicos con sus horas'
  select 1/0;
\endif
\echo '--- 2. lo anulado no aparece'
reset role;
update ot_trabajo_tecnicos set anulado = true, anulado_motivo = 'prueba 099' where trabajo_id in (select t.id from ot_trabajos t join ordenes_trabajo o on o.id = t.orden_trabajo_id where o.numero = 'OT-T099-00002')
   and tecnico_id = (select id from tecnicos where codigo = 'M02');
set role authenticated;
select count(*) = 1 as ok2 from v_trabajos_por_tecnico where ot_numero = 'OT-T099-00002' \gset
\if :ok2
\else
  \echo 'FALLA: aparece un técnico anulado'
  select 1/0;
\endif
\echo '--- 3. sin usuario del SOT no se ve nada'
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000dead';
select count(*) = 0 as ok3 from v_trabajos_por_tecnico \gset
\if :ok3
\else
  \echo 'FALLA: un usuario desconocido ve trabajos'
  select 1/0;
\endif
\echo '--- 4. solo lectura: el usuario conectado no puede escribir en la vista'
set request.jwt.claim.sub = '88888888-8888-8888-8888-888888888888';
do $$ begin
  begin update v_trabajos_por_tecnico set horas = 99; raise exception 'FALLA: se pudo editar la vista';
  exception when others then if sqlerrm like 'FALLA%' then raise; end if; end;
end $$;
\echo 'OK prueba 099'
