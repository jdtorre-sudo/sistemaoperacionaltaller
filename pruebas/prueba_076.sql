-- Prueba del 076: cupo de turnos por día y turno nocturno al programar solicitudes de SID.
-- Antes: reiniciar_bd.sh. Datos inventados.
-- 095: por defecto solo entran los turnos del coordinador; esta prueba usa también inspecciones reprobadas.
update sid_config set origenes = array['COORDINADOR','INSPECCION_REPROBADA'] where id = 1;
\set ON_ERROR_STOP 1
set client_min_messages = warning;
update configuracion set valor = '2' where clave = 'cupo_turnos_dia';
insert into vehiculos (id, codigo, placa, tipo_vehiculo_id, propiedad)
select ('eeeeeeee-7676-0000-0000-00000000000' || n)::uuid, 'DP-T76' || n, 'TST-076' || n, (select id from tipos_vehiculo limit 1), 'propio' from generate_series(1, 4) n;
-- 5 solicitudes: dos del vehículo 1, una de cada uno de los otros
insert into sid_turnos (id, sid_id, origen, movil_codigo, vehiculo_id, fallas, estado)
select ('eeeeeeee-7676-0000-0000-0000000001' || lpad(n::text, 2, '0'))::uuid, 7600 + n, 'INSPECCION_REPROBADA', 'DP-T76' || least(n, 4),
       ('eeeeeeee-7676-0000-0000-00000000000' || case when n <= 2 then 1 else n - 1 end)::uuid, array['Falla ' || n], 'nuevo'
  from generate_series(1, 5) n;
create temp table m (d timestamptz);
insert into m values ((((now() at time zone 'America/Guayaquil')::date + 2) + time '08:00') at time zone 'America/Guayaquil');
grant select on m to authenticated;

set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
-- Las dos solicitudes del mismo carro ocupan un solo cupo
select sid_programar(array['eeeeeeee-7676-0000-0000-000000000101', 'eeeeeeee-7676-0000-0000-000000000102']::uuid[], (select d from m), null, 'dia');
do $$ begin assert (select (x->>'dia_usados')::int from jsonb_array_elements(sid_cupos((now() at time zone 'America/Guayaquil')::date + 2, 1)) x) = 1, 'un carro = un cupo'; end $$;
select sid_programar(array['eeeeeeee-7676-0000-0000-000000000103']::uuid[], (select d from m), 'Llegar temprano', 'dia');
-- Día lleno: no deja y dice el siguiente día con cupo
do $$ declare e text; begin
  perform sid_programar(array['eeeeeeee-7676-0000-0000-000000000104']::uuid[], (select d from m), null, 'dia');
  raise exception 'debía fallar';
exception when others then e := sqlerrm;
  assert e like '%ya tiene 2 de 2 cupos del turno de día%siguiente día con cupo es el ' || to_char((now() at time zone 'America/Guayaquil')::date + 3, 'DD/MM/YYYY') || '%', e;
end $$;
-- Reprogramar el mismo carro el mismo día no pide cupo extra
select sid_programar(array['eeeeeeee-7676-0000-0000-000000000103']::uuid[], (select d from m) + interval '2 hours', null, 'dia');
-- Sin turno nocturno (cupo 0) no deja
do $$ declare e text; begin
  perform sid_programar(array['eeeeeeee-7676-0000-0000-000000000104']::uuid[], (select d from m) + interval '12 hours', null, 'noche');
  raise exception 'debía fallar';
exception when others then e := sqlerrm; assert e like '%No hay turno nocturno%', e;
end $$;
reset role;
update configuracion set valor = '1' where clave = 'cupo_turnos_noche';
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select sid_programar(array['eeeeeeee-7676-0000-0000-000000000104']::uuid[], (select d from m) + interval '12 hours', null, 'noche');
do $$ declare x jsonb; begin
  select c into x from jsonb_array_elements(sid_cupos((now() at time zone 'America/Guayaquil')::date + 2, 1)) c;
  assert (x->>'dia_usados')::int = 2 and (x->>'dia_cupo')::int = 2 and (x->>'noche_usados')::int = 1 and (x->>'noche_cupo')::int = 1, x::text;
  assert jsonb_array_length(sid_cupos(null, 7)) = 7, 'siete días';
end $$;
-- El técnico no programa
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
do $$ begin perform sid_programar(array['eeeeeeee-7676-0000-0000-000000000105']::uuid[], now() + interval '1 day', null, 'dia'); raise exception 'debía fallar';
exception when others then assert sqlerrm like 'Solo el asesor%', sqlerrm; end $$;
reset role;
do $$ begin
  assert (select turno from sid_turnos where sid_id = 7604) = 'noche', 'turno guardado';
  assert (select cuerpo->>'observaciones' from sid_eventos where sid_id = 7604 and accion = 'aprobar') = 'Turno nocturno', 'SID recibe que es nocturno';
  assert (select cuerpo->>'observaciones' from sid_eventos where sid_id = 7603 and accion = 'aprobar' order by id limit 1) = 'Llegar temprano', 'observación';
  assert (select turno from v_sid_turnos where sid_id = 7604) = 'noche', 'vista';
end $$;
\echo 'Prueba 076: TODO OK'
