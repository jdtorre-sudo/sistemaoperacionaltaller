-- Prueba del 064: el supervisor de montacarguistas SOLO asigna operadores. Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP on
set client_min_messages = warning;
set role authenticated;
set request.jwt.claim.sub = '62626262-6262-6262-6262-626262626262';  -- supervisora de montacarguistas
do $$ declare e jsonb; begin
  assert not tiene_permiso('montacargas'), 'ya no tiene el permiso montacargas';
  assert not tiene_permiso('operar_ot'), 'no opera OT';
  -- Ve los equipos para asignar y asigna
  select x into e from jsonb_array_elements(equipos_montacargas_asignar()) x where x->>'codigo' = 'MC002';
  assert e is not null, 've los montacargas para asignar';
  perform asignar_operador_mc((e->>'id')::uuid, '61616161-6161-6161-6161-616161616161', null);
  select x into e from jsonb_array_elements(equipos_montacargas_asignar()) x where x->>'codigo' = 'MC002';
  assert e->>'operador' = 'Omar Operador', 'queda asignado';
  assert (select count(*) from mc_asignaciones) = 1, 've el historial de asignaciones';
  -- Nada más
  begin perform tablero_montacargas(); raise exception 'debió fallar';
  exception when others then assert sqlerrm like 'El tablero de montacargas%', sqlerrm; end;
  begin perform guardar_item_checklist_mc('{"grupo":"X","descripcion":"Nuevo punto"}'); raise exception 'debió fallar';
  exception when others then assert sqlerrm like 'El checklist lo cambia el maestro%', sqlerrm; end;
  begin perform abrir_ot(jsonb_build_object('id_local', gen_random_uuid(), 'vehiculo_id', (select id from vehiculos where codigo = 'MC002'), 'lectura', 9000, 'motivo_ingreso', 'correctivo')); raise exception 'debió fallar';
  exception when others then assert sqlerrm not like 'debió fallar', 'no abre OT'; end;
end $$;
-- El operador revisa con una falla crítica: el aviso va al supervisor del taller y al maestro, no a la supervisora de montacarguistas
set request.jwt.claim.sub = '61616161-6161-6161-6161-616161616161';
select registrar_inspeccion_mc(jsonb_build_object('vehiculo_id', (select id from vehiculos where codigo = 'MC002'), 'horometro', 8500, 'turno', 'manana',
  'items', (select jsonb_agg(jsonb_build_object('item_id', id, 'estado', case when descripcion = 'Freno de servicio' then 'falla' else 'bien' end,
                                                'comentario', case when descripcion = 'Freno de servicio' then 'No frena' end)) from mc_checklist_items where activo))) ->> 'resultado' as resultado;
set request.jwt.claim.sub = '62626262-6262-6262-6262-626262626262';
do $$ begin
  assert (select count(*) from mc_inspecciones) = 0, 'la supervisora de montacarguistas no ve las revisiones';
  begin perform anular_inspeccion_mc(gen_random_uuid(), 'x'); raise exception 'debió fallar';
  exception when others then assert sqlerrm like 'Las revisiones las anula%', sqlerrm; end;
end $$;
reset role; reset request.jwt.claim.sub;
do $$ begin
  assert not exists (select 1 from notificaciones n join usuarios u on u.id = n.usuario_id where u.correo = 'supmc@taller.local' and n.tipo = 'mc_no_apto'), 'sin aviso de NO APTO a la supervisora de montacarguistas';
  assert exists (select 1 from notificaciones n join usuarios u on u.id = n.usuario_id where u.correo = 'jefe@taller.local' and n.tipo = 'mc_no_apto'), 'aviso al supervisor del taller';
  assert exists (select 1 from notificaciones n join usuarios u on u.id = n.usuario_id where u.correo = 'admin@taller.local' and n.tipo = 'mc_no_apto'), 'aviso al maestro';
end $$;
-- El supervisor del taller sí ve el tablero
set role authenticated; set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
do $$ begin assert jsonb_array_length(tablero_montacargas()->'novedades') = 1, 'el supervisor del taller ve la novedad'; end $$;
reset role; reset request.jwt.claim.sub;
\echo Prueba 064: TODO OK
