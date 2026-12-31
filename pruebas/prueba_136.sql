-- Prueba 136 (datos inventados): nómina operativa y administrativa, líneas «fuera» y detalle para RRHH.
-- Antes: sh pruebas/reiniciar_bd.sh (base limpia con el 136 instalado).
\set ON_ERROR_STOP 1
-- Asistencia de 3 días: un técnico (M01), un administrativo (A01) con una falta, y M02 (luego se desactiva)
insert into asistencia (fecha, tecnico_id, estado, horas_presentes)
select current_date - d, t.id, case when t.codigo = 'A01' and d = 1 then 'falta' else 'presente' end, case when t.codigo = 'A01' and d = 1 then 0 else 8 end
  from tecnicos t, generate_series(1, 3) d where t.codigo in ('M01', 'M02', 'A01')
on conflict (fecha, tecnico_id) do nothing;
insert into horas_extras (fecha, tecnico_id, horas, recargo, motivo, estado)
select current_date - 2, id, 3, 50, 'Cierre de mes', 'validada' from tecnicos where codigo = 'A01';
update tecnicos set en_nomina = true where codigo = 'A01';   -- 137: el administrativo tiene que estar marcado «En la nómina»
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select guardar_esquema_nomina(jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='M01'),'sueldo_base',600,'bono_piso0',105,'bono_piso1',100,'bono_piso2',170));
select guardar_esquema_nomina(jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='A01'),'sueldo_base',480,'bono_piso0',999,'incentivo_noche',20));
select generar_nomina(current_date - 5, current_date) is not null;
do $$ declare n nominas; a nomina_lineas; m nomina_lineas; r jsonb; d jsonb; begin
  select * into n from nominas where not anulado and hasta = current_date;
  select * into a from nomina_lineas where nomina_id = n.id and codigo = 'A01';
  select * into m from nomina_lineas where nomina_id = n.id and codigo = 'M01';
  assert a.grupo = 'administrativa' and m.grupo = 'operativa', 'cada uno en su parte';
  assert a.piso_calculado = 'NO APLICA' and a.variable = 0 and a.indicador is null, 'el administrativo no tiene pisos ni bonos';
  assert a.dias_presente = 2 and a.faltas = 1 and a.horas_presentes = 16, 'días y horas del administrativo';
  assert a.valor_horas_extras = 9 and a.total = 480 + 9 + 20, 'HX 480/30/8 = 2 × 3 h × 1,5 = 9; total = base + HX + incentivo';
  assert m.dias_presente = 3 and m.horas_presentes = 24, 'días del técnico';
  r := resumen_nomina(n.id);
  assert (r->'administrativa'->>'personas')::int >= 1 and (r->'administrativa'->>'total')::numeric >= 509, 'resumen administrativo';
  assert (r->>'total_general')::numeric = (r->>'total')::numeric + (r->'administrativa'->>'total')::numeric, 'total general = operativa + administrativa';
  assert (r->>'personas')::int = (select count(*) from nomina_lineas where nomina_id = n.id and grupo = 'operativa' and not fuera), 'personas operativas';
  d := detalle_nomina_rrhh(n.id);
  assert jsonb_array_length(d->'horas_extras') = 1 and d->'horas_extras'->0->>'codigo' = 'A01', 'detalle de horas extras';
  assert jsonb_array_length(d->'asistencia') >= 9, 'asistencia día por día';
  assert d ? 'produccion' and d ? 'imprevistos' and d ? 'correo_rrhh', 'trae producción, imprevistos y correo';
end $$;
-- M02 se desactiva: al recalcular su línea queda fuera (no se borra)
reset role;
update tecnicos set activo = false where codigo = 'M02';
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select generar_nomina(current_date - 5, current_date) is not null;
do $$ declare n nominas; begin
  select * into n from nominas where not anulado and hasta = current_date;
  assert (select fuera from nomina_lineas where nomina_id = n.id and codigo = 'M02'), 'M02 queda fuera';
  assert (resumen_nomina(n.id)->>'fuera')::int = 1, 'el resumen cuenta 1 fuera';
  assert not exists (select 1 from jsonb_array_elements(detalle_nomina_rrhh(n.id)->'asistencia') x where x->>'codigo' = 'M02'), 'M02 no sale en el detalle';
end $$;
-- Solo el maestro
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
do $$ declare ok boolean := false; begin
  begin perform detalle_nomina_rrhh((select id from nominas limit 1)); exception when others then ok := true; end;
  assert ok, 'el supervisor no ve el detalle de la nómina';
end $$;
reset role;
update tecnicos set activo = true where codigo = 'M02';
select 'PRUEBA 136 OK' as resultado;
