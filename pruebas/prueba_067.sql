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
\echo Prueba 067: TODO OK
