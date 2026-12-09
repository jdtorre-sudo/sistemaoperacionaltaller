-- Prueba del próximo cambio de aceite en el acta (053). Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP 1
\set veh '(select id from vehiculos where codigo=''DP151'')'
\set cond '(select id from conductores where cedula is not null order by apellidos limit 1)'
\set firma '''data:image/png;base64,iVBORw0KGgo='''
set role authenticated;
set request.jwt.claim.sub = '55555555-5555-5555-5555-555555555555';
-- 1) Menor o igual al km del acta: no se acepta (y no queda nada guardado)
do $$ begin
  begin
    perform registrar_acta_completa('entrega', jsonb_build_object('id_local', '88888888-0000-0000-0000-0000000000a1', 'vehiculo_id', (select id from vehiculos where codigo='DP151'),
      'conductor_id', (select id from conductores where cedula is not null order by apellidos limit 1), 'lectura', 360000, 'combustible', '3/4', 'motivo', 'reingreso',
      'proximo_aceite_motor', 360000, 'firma_conductor', 'data:image/png;base64,x', 'firma_responsable', 'data:image/png;base64,x'));
    raise exception 'debió fallar';
  exception when others then
    assert sqlerrm like 'El próximo cambio de aceite de motor%', sqlerrm;
  end;
  assert (select count(*) from actas_entrega) = 0, 'el acta rechazada no queda';
end $$;
-- 2) Entrega con los dos datos
select registrar_acta_completa('entrega', jsonb_build_object('id_local', '88888888-0000-0000-0000-0000000000a2', 'vehiculo_id', :veh, 'conductor_id', :cond,
  'fecha_hora', (now() - interval '5 days')::text, 'lectura', 360000, 'combustible', '3/4', 'motivo', 'reingreso',
  'proximo_aceite_motor', 365000, 'proximo_aceite_caja', '400000', 'firma_conductor', :firma, 'firma_responsable', :firma)) ->> 'numero' as entrega;
-- 3) Recepción solo con el de motor: el de caja de la unidad se mantiene
select registrar_acta_completa('recepcion', jsonb_build_object('id_local', '88888888-0000-0000-0000-0000000000a3', 'vehiculo_id', :veh, 'conductor_id', :cond,
  'lectura', 361000, 'combustible', '1/2', 'motivo', 'salida_libre', 'proximo_aceite_motor', 366000,
  'firma_conductor', :firma, 'firma_responsable', :firma)) ->> 'numero' as recepcion;
reset role;
do $$ begin
  assert (select proximo_aceite_motor = 365000 and proximo_aceite_caja = 400000 from actas_entrega), 'la entrega guarda los dos';
  assert (select proximo_aceite_motor = 366000 and proximo_aceite_caja is null from actas_recepcion), 'la recepción guarda solo el de motor';
  assert (select proximo_aceite_motor = 366000 and proximo_aceite_motor_acta like 'AR-%' and proximo_aceite_caja = 400000 and proximo_aceite_caja_acta like 'AE-%'
            from vehiculos where codigo = 'DP151'), 'la unidad queda con el último de cada uno';
end $$;
\echo 'Prueba 053 (próximo cambio de aceite): TODO OK'
