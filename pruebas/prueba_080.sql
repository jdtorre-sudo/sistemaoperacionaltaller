-- Prueba del 080: sacar del tablero de la cuadrilla las unidades que no son de la empresa.
-- Antes: reiniciar_bd.sh. Datos inventados.
\set ON_ERROR_STOP 1
set client_min_messages = warning;
insert into vehiculos (id, codigo, placa, tipo_vehiculo_id, propiedad)
select ('eeeeeeee-8080-0000-0000-00000000000' || n)::uuid, 'T80-' || n, 'TST-080' || n, (select id from tipos_vehiculo where coalesce(diagrama, '') <> 'montacargas' limit 1), 'propio' from generate_series(1, 2) n;
update vehiculos set conductor_cambio_en = now() - interval '60 days' where codigo like 'T80-%';
-- Las dos revisadas hace 6 días: la 1 entra a parados por falta de chofer
insert into cuadrilla_revisiones (vehiculo_id, fecha_hora, resultado)
select ('eeeeeeee-8080-0000-0000-00000000000' || n)::uuid, now() - interval '6 days', 'lista' from generate_series(1, 2) n;
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
-- La 2 se saca antes de que corra la regla: la regla no la toca
select marcar_fuera_cuadrilla('eeeeeeee-8080-0000-0000-000000000002', true, 'Es de un contratista');
do $$ begin assert cuadrilla_aplicar_regla_dias() = 1, 'solo entra la 1'; end $$;
do $$ begin
  assert (select color from v_tablero_cuadrilla where codigo = 'T80-1') = 'rojo', 'la 1 parada';
  assert not exists (select 1 from v_tablero_cuadrilla where codigo = 'T80-2'), 'la 2 no sale en el tablero';
  assert not exists (select 1 from v_cuadrilla_pendientes where codigo = 'T80-2'), 'la 2 no sale en por atacar';
  assert (select motivo from v_fuera_cuadrilla where codigo = 'T80-2') = 'Es de un contratista', 'lista de las sacadas con motivo';
end $$;
-- Sacar la 1 (ya parada por falta de chofer): se anula ese parado con motivo y queda disponible
select marcar_fuera_cuadrilla('eeeeeeee-8080-0000-0000-000000000001', true, 'Unidad de prueba');
reset role;
do $$ begin
  assert (select estado from vehiculos where codigo = 'T80-1') = 'disponible', 'ya no está parada';
  assert (select anulado and anulado_motivo like '%Unidad de prueba' from parados p join vehiculos v on v.id = p.vehiculo_id where v.codigo = 'T80-1'), 'parado anulado con motivo';
end $$;
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
-- Sin motivo no deja
do $$ declare e text; begin
  perform marcar_fuera_cuadrilla('eeeeeeee-8080-0000-0000-000000000001', true, '');
  raise exception 'debía fallar';
exception when others then e := sqlerrm; assert e like 'Escriba por qué%', e;
end $$;
-- Volver a poner la 2: sale otra vez (naranja: la revisión ya pasó de 4 días)
select marcar_fuera_cuadrilla('eeeeeeee-8080-0000-0000-000000000002', false);
do $$ begin assert (select color from v_tablero_cuadrilla where codigo = 'T80-2') = 'naranja', 'vuelve naranja'; end $$;
-- Un controlista no puede sacar unidades
reset role;
select set_config('request.jwt.claim.sub', (select id::text from usuarios where rol = 'controlista' limit 1), false);
set role authenticated;
do $$ declare e text; begin
  perform marcar_fuera_cuadrilla('eeeeeeee-8080-0000-0000-000000000002', true, 'No');
  raise exception 'debía fallar';
exception when others then e := sqlerrm; assert e like 'Lo hace el supervisor%', e;
end $$;
reset role;
select 'OK prueba 080';
