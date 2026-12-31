-- Prueba 137 (datos inventados): solo entra en la nómina el personal marcado «En la nómina».
-- Antes: sh pruebas/reiniciar_bd.sh (base limpia con el 137 instalado).
\set ON_ERROR_STOP 1
do $$ begin
  assert (select bool_and(en_nomina) from tecnicos where activo and tipo_personal = 'tecnico'), 'los técnicos entran marcados';
  assert not (select bool_or(en_nomina) from tecnicos where tipo_personal = 'administrativo'), 'el personal administrativo entra sin marcar';
end $$;
insert into asistencia (fecha, tecnico_id, estado, horas_presentes)
select current_date - 1, id, 'presente', 8 from tecnicos where codigo in ('M01', 'A01', 'A02') on conflict (fecha, tecnico_id) do nothing;
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select generar_nomina(current_date - 5, current_date) is not null;
do $$ declare n uuid := (select id from nominas where not anulado and hasta = current_date); begin
  assert exists (select 1 from nomina_lineas where nomina_id = n and codigo = 'M01'), 'el técnico entra';
  assert not exists (select 1 from nomina_lineas where nomina_id = n and codigo in ('A01', 'A02')), 'sin marca no entra, aunque tenga asistencia';
end $$;
select marcar_en_nomina((select id from tecnicos where codigo = 'A01'), true);
select generar_nomina(current_date - 5, current_date) is not null;
do $$ declare n uuid := (select id from nominas where not anulado and hasta = current_date); begin
  assert (select grupo from nomina_lineas where nomina_id = n and codigo = 'A01') = 'administrativa', 'marcado entra en la administrativa';
end $$;
select marcar_en_nomina((select id from tecnicos where codigo = 'M01'), false);
select generar_nomina(current_date - 5, current_date) is not null;
do $$ declare n uuid := (select id from nominas where not anulado and hasta = current_date); begin
  assert (select fuera from nomina_lineas where nomina_id = n and codigo = 'M01'), 'al quitarle la marca queda fuera (no se borra)';
end $$;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
do $$ declare ok boolean := false; begin
  begin perform marcar_en_nomina((select id from tecnicos where codigo = 'A02'), true); exception when others then ok := true; end;
  assert ok, 'solo el maestro marca quién está en la nómina';
end $$;
reset role;
insert into tecnicos (codigo, nombres, tipo_personal, activo) values ('M99', 'Técnico Nuevo Prueba', 'tecnico', true);
do $$ begin assert (select en_nomina from tecnicos where codigo = 'M99'), 'un técnico nuevo entra marcado'; end $$;
select 'PRUEBA 137 OK' as resultado;
