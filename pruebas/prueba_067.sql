-- Prueba del 067: permisos por usuario "Líneas libres en la OT" (lineas_ot) y "Montacargas". Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP on
set client_min_messages = warning;
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';  -- supervisor
select abrir_ot(jsonb_build_object('id_local', gen_random_uuid(), 'vehiculo_id', (select id from vehiculos where codigo = 'DP1034'), 'lectura', 48100, 'motivo_ingreso', 'correctivo')) ->> 'ot_id' as ot \gset
select set_config('p.ot', :'ot', false) \gset x
do $$ begin
  assert not tiene_permiso('lineas_ot'), 'el supervisor no tiene líneas libres por su rol';
  assert tiene_permiso('montacargas'), 'el supervisor de pruebas tiene montacargas porque se le dio (como hace el 067 con los supervisores)';
  begin perform guardar_linea_venta_ot(jsonb_build_object('orden_trabajo_id', current_setting('p.ot'), 'descripcion', 'Lavado de la unidad', 'cantidad', 1, 'precio_unitario', 10));
        raise exception 'debió fallar';
  exception when others then assert sqlerrm like 'No tiene el permiso “Líneas libres en la OT”%', sqlerrm; end;
end $$;
-- El maestro le da el permiso al supervisor y le quita montacargas
reset role; reset request.jwt.claim.sub;
update usuarios set permisos_extra = array_append(array_remove(permisos_extra, 'montacargas'), 'lineas_ot') where id = '11111111-1111-1111-1111-111111111111';
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
do $$ declare v uuid; begin
  assert tiene_permiso('lineas_ot') and not tiene_permiso('montacargas'), 'ahora tiene líneas libres y ya no montacargas';
  assert (precio_linea_libre('Llanta 9.5', null, 100) ->> 'linea') is not null, 've el precio sugerido por la línea';
  v := guardar_linea_venta_ot(jsonb_build_object('orden_trabajo_id', current_setting('p.ot'), 'descripcion', 'Lavado de la unidad', 'cantidad', 2, 'precio_unitario', 10));
  assert (select total from ot_lineas_ventas where id = v) = 20, 'el supervisor agrega la línea libre';
  perform anular_linea_venta_ot(v, 'Era de prueba');
  assert (select anulado from ot_lineas_ventas where id = v), 'y la anula con motivo (no se borra)';
  begin perform equipos_montacargas_asignar(); raise exception 'debió fallar';
  exception when others then assert sqlerrm not like 'debió fallar', sqlerrm; end;
end $$;
-- El rol ventas y el gerente siguen pudiendo
set request.jwt.claim.sub = '99999999-9999-9999-9999-999999999999';
do $$ begin assert tiene_permiso('lineas_ot'), 'ventas tiene líneas libres por su rol'; end $$;
set request.jwt.claim.sub = '88888888-8888-8888-8888-888888888888';
do $$ begin assert tiene_permiso('lineas_ot') and tiene_permiso('montacargas'), 'el gerente tiene los dos siempre'; end $$;
reset role; reset request.jwt.claim.sub;
do $$ begin
  begin update usuarios set permisos_extra = array['inventado'] where id = '11111111-1111-1111-1111-111111111111'; raise exception 'debió fallar';
  exception when check_violation then null; end;
end $$;

-- ---------------------------------------------------------------- Ambiente de montacargas separado
-- Tempario: una cápsula de montacargas con un trabajo (el tempario de montacargas empieza vacío)
insert into sistemas (nombre, taller, equipo, orden) values ('Mástil y cadenas', 'mecanica', 'montacargas', 1);
insert into intervenciones (sistema_id, nombre, horas_estandar) select id, 'CAMBIO DE CADENA DEL MÁSTIL', 2 from sistemas where nombre = 'Mástil y cadenas';
select i.id as int_mc from intervenciones i join sistemas s on s.id = i.sistema_id where s.equipo = 'montacargas' limit 1 \gset
select i.id as int_cam from intervenciones i join sistemas s on s.id = i.sistema_id where s.equipo = 'camion' and s.taller = 'mecanica' and i.activo order by i.nombre limit 1 \gset
select id as tec from tecnicos where activo and especialidad in ('mecanica', 'ambas') order by nombres limit 1 \gset
select set_config('p.imc', :'int_mc', false), set_config('p.icam', :'int_cam', false), set_config('p.tec', :'tec', false) \gset x
set role authenticated;
-- El jefe de montacargas abre la OT del montacargas, no la de un camión
set request.jwt.claim.sub = '63636363-6363-6363-6363-636363636363';
select abrir_ot(jsonb_build_object('id_local', gen_random_uuid(), 'vehiculo_id', (select id from vehiculos where codigo = 'MC002'), 'lectura', 8500, 'motivo_ingreso', 'correctivo')) ->> 'ot_id' as otmc \gset
select set_config('p.otmc', :'otmc', false) \gset x
do $$ begin
  assert tiene_permiso('operar_ot') and tiene_permiso('montacargas'), 'el jefe de montacargas opera OT y montacargas';
  begin perform abrir_ot(jsonb_build_object('id_local', gen_random_uuid(), 'vehiculo_id', (select id from vehiculos where codigo = 'DC001'), 'lectura', 999999, 'motivo_ingreso', 'correctivo'));
        raise exception 'debió fallar';
  exception when others then assert sqlerrm like 'Usted solo maneja OT de montacargas%', sqlerrm; end;
  assert (select count(*) from v_ot_lista where not es_montacargas) = 0, 'el jefe de montacargas no ve OT de camiones';
  assert exists (select 1 from v_ot_lista where id = current_setting('p.otmc')::uuid and es_montacargas), 've su OT de montacargas';
  -- Trabajo del tempario de camiones: no
  begin perform guardar_trabajo(jsonb_build_object('orden_trabajo_id', current_setting('p.otmc'), 'intervencion_id', current_setting('p.icam'), 'cantidad', 1, 'origen', 'chofer',
          'tecnicos', jsonb_build_array(jsonb_build_object('tecnico_id', current_setting('p.tec')))));
        raise exception 'debió fallar';
  exception when others then assert sqlerrm like 'Ese trabajo es del tempario de camiones%', sqlerrm; end;
  -- Del tempario de montacargas, con un técnico del taller: sí
  perform guardar_trabajo(jsonb_build_object('orden_trabajo_id', current_setting('p.otmc'), 'intervencion_id', current_setting('p.imc'), 'cantidad', 1, 'origen', 'hallazgo',
          'hallazgo_id', registrar_hallazgo_ot(current_setting('p.otmc')::uuid, 'Cadena del mástil gastada', 'mecanica'),
          'tecnicos', jsonb_build_array(jsonb_build_object('tecnico_id', current_setting('p.tec')))));
  assert (select count(*) from ot_trabajos where orden_trabajo_id = current_setting('p.otmc')::uuid and not anulado) = 1, 'el trabajo de montacargas entra con su técnico';
  begin perform asignar_operador_mc((select id from vehiculos where codigo = 'MC002'), '61616161-6161-6161-6161-616161616161', null);
  exception when others then raise exception 'el jefe debía poder asignar operador: %', sqlerrm; end;
end $$;
-- El supervisor (ya sin permiso montacargas) no ve ni toca la OT de montacargas
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
do $$ begin
  assert not tiene_permiso('montacargas'), 'el supervisor ya no tiene montacargas (se lo quitó el maestro arriba)';
  assert not exists (select 1 from v_ot_lista where es_montacargas), 'el supervisor no ve OT de montacargas';
  begin perform registrar_hallazgo_ot(current_setting('p.otmc')::uuid, 'Fuga en el mástil', 'mecanica'); raise exception 'debió fallar';
  exception when others then assert sqlerrm not like 'debió fallar', sqlerrm; end;
  begin perform abrir_ot(jsonb_build_object('id_local', gen_random_uuid(), 'vehiculo_id', (select id from vehiculos where codigo = 'MC002'), 'lectura', 8600, 'motivo_ingreso', 'correctivo'));
        raise exception 'debió fallar';
  exception when others then assert sqlerrm not like 'debió fallar', sqlerrm; end;
  -- En una OT de camión, un trabajo del tempario de montacargas no entra
  begin perform guardar_trabajo(jsonb_build_object('orden_trabajo_id', current_setting('p.ot'), 'intervencion_id', current_setting('p.imc'), 'cantidad', 1, 'origen', 'chofer',
          'tecnicos', jsonb_build_array(jsonb_build_object('tecnico_id', current_setting('p.tec')))));
        raise exception 'debió fallar';
  exception when others then assert sqlerrm like 'Ese trabajo es del tempario de montacargas%', sqlerrm; end;
end $$;
-- El técnico sí ve la OT de montacargas donde trabaja; el gerente ve todas
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
do $$ begin assert exists (select 1 from v_ot_lista where id = current_setting('p.otmc')::uuid), 'el técnico ve la OT de montacargas'; end $$;
set request.jwt.claim.sub = '88888888-8888-8888-8888-888888888888';
do $$ begin assert exists (select 1 from v_ot_lista where es_montacargas) and exists (select 1 from v_ot_lista where not es_montacargas), 'el gerente ve las dos'; end $$;
reset role; reset request.jwt.claim.sub;
\echo Prueba 067: TODO OK
