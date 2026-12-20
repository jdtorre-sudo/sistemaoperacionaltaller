-- Prueba del 079: tablero de camiones de la cuadrilla y regla de los 4 días sin chofer.
-- Antes: reiniciar_bd.sh. Datos inventados.
\set ON_ERROR_STOP 1
set client_min_messages = warning;
-- 8 unidades propias sin chofer, "viejas" (sin cambio de chofer reciente)
insert into vehiculos (id, codigo, placa, tipo_vehiculo_id, propiedad)
select ('eeeeeeee-7979-0000-0000-00000000000' || n)::uuid, 'T79-' || n, 'TST-079' || n, (select id from tipos_vehiculo where coalesce(diagrama, '') <> 'montacargas' limit 1), 'propio' from generate_series(1, 8) n;
update vehiculos set conductor_cambio_en = now() - interval '60 days' where codigo like 'T79-%';
create temp table h (n int, dias int, resultado text);
-- 1: lista hace 5 días → entra a parados. 2: lista hace 2 días → blanco. 3: nunca revisada → naranja. 4: con chofer → verde.
-- 5: lista hace 6 días pero con OT abierta → azul, no entra. 6: lista hace 6 días y cambió el chofer después → naranja, no entra.
-- 7: lista hace 6 días → entra y luego le asignan chofer. 8: observaciones hace 4 días → todavía blanco (el día 4 cuenta).
insert into h values (1, 5, 'lista'), (2, 2, 'lista'), (5, 6, 'lista'), (6, 6, 'lista'), (7, 6, 'lista'), (8, 4, 'observaciones');
insert into cuadrilla_revisiones (vehiculo_id, fecha_hora, resultado, observacion)
select ('eeeeeeee-7979-0000-0000-00000000000' || n)::uuid, now() - make_interval(days => dias), resultado, case when resultado <> 'lista' then 'Falta extintor' end from h;
update vehiculos set conductor_asignado_id = (select id from conductores order by id limit 1) where codigo = 'T79-4';
update vehiculos set conductor_asignado_id = (select id from conductores order by id offset 1 limit 1) where codigo = 'T79-6';
update vehiculos set conductor_asignado_id = null where codigo = 'T79-6';
insert into ordenes_trabajo (numero, motivo_ingreso, vehiculo_id) values ('OT-T79', 'correctivo', 'eeeeeeee-7979-0000-0000-000000000005');

set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
do $$ begin assert cuadrilla_aplicar_regla_dias() = 2, 'entran la 1 y la 7'; end $$;
do $$ begin assert cuadrilla_aplicar_regla_dias() = 0, 'no repite'; end $$;
do $$ declare c text; begin
  select string_agg(codigo || '=' || color, ',' order by codigo) into c from v_tablero_cuadrilla where codigo like 'T79-%';
  assert c = 'T79-1=rojo,T79-2=blanco,T79-3=naranja,T79-4=verde,T79-5=azul,T79-6=naranja,T79-7=rojo,T79-8=blanco', c;
end $$;
do $$ begin
  assert (select origen = 'sin_chofer' and tipo_dano = 'MISCELÁNEA' and categoria = 'SIN CHOFER' and estado = 'parado' from v_parados where codigo = 'T79-1'), 'parado MISCELÁNEA sin_chofer';
  assert (select estado from vehiculos where codigo = 'T79-1') = 'parado', 'unidad parada';
  assert (select parado_sin_chofer from v_cuadrilla_pendientes where codigo = 'T79-1'), 'vuelve a por atacar';
  assert (select vence_revision from v_tablero_cuadrilla where codigo = 'T79-2') = (now() at time zone 'America/Guayaquil')::date + 2, 'vence en 2 días';
end $$;
-- La cuadrilla la revisa otra vez y queda lista → sale sola de parados y queda blanca
select registrar_revision_cuadrilla(jsonb_build_object('id_local', gen_random_uuid(), 'vehiculo_id', 'eeeeeeee-7979-0000-0000-000000000001', 'resultado', 'lista'));
do $$ begin
  assert (select estado from vehiculos where codigo = 'T79-1') = 'disponible', 'disponible';
  assert (select estado from v_parados where codigo = 'T79-1') = 'liberado', 'liberado';
  assert (select color from v_tablero_cuadrilla where codigo = 'T79-1') = 'blanco', 'blanco';
end $$;
-- Se corre otra vez: la 1 ya no entra (tiene revisión nueva)
select cuadrilla_aplicar_regla_dias();
reset role;
-- La 7 recibe chofer (SID o acta de entrega) → sale sola de parados y queda verde
update vehiculos set conductor_asignado_id = (select id from conductores order by id offset 2 limit 1) where codigo = 'T79-7';
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
do $$ begin
  assert (select estado from vehiculos where codigo = 'T79-7') = 'activo', 'activa';
  assert (select color from v_tablero_cuadrilla where codigo = 'T79-7') = 'verde', 'verde';
  assert (select comentario_salida from v_parados where codigo = 'T79-7') = 'Se le asignó chofer', 'motivo de salida';
end $$;
-- Parámetro en 0: la regla se apaga
reset role;
update configuracion set valor = '0' where clave = 'cuadrilla_dias_sin_chofer';
update cuadrilla_revisiones set fecha_hora = now() - interval '10 days' where vehiculo_id = 'eeeeeeee-7979-0000-0000-000000000002';
do $$ begin assert cuadrilla_aplicar_regla_dias() = 0, 'apagada'; end $$;
update configuracion set valor = '4' where clave = 'cuadrilla_dias_sin_chofer';
do $$ begin assert cuadrilla_aplicar_regla_dias() = 1, 'la 2 entra al prender'; end $$;
-- Un técnico no ve el tablero
select set_config('request.jwt.claim.sub', (select id::text from usuarios where rol = 'tecnico' limit 1), false);
set role authenticated;
do $$ begin assert (select count(*) from v_tablero_cuadrilla) = 0, 'técnico no ve'; end $$;
reset role;
select 'OK prueba 079';
