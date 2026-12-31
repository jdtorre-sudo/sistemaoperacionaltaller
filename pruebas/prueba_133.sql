-- Prueba 133 (datos inventados): supervisor de reemplazo al 100 %, unidades de medida y cambiar el trabajo de una línea.
-- Antes: sh pruebas/reiniciar_bd.sh (base limpia con el 133 instalado).
\set ON_ERROR_STOP 1
-- M03 es el supervisor titular; M02 lo reemplaza. Días: hace 3 (M03 libre) y hace 2 (M03 presente).
update tecnicos set supervisor_titular = true where codigo = 'M03';
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select guardar_asistencia(current_date - 3, jsonb_build_array(
  jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='M03'),'estado','dia_libre'),
  jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='M02'),'estado','presente','turno_id',(select id from turnos where nombre='Lunes a viernes'),'supervisor_reemplazo',true)));
select guardar_asistencia(current_date - 2, jsonb_build_array(
  jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='M03'),'estado','presente','turno_id',(select id from turnos where nombre='Lunes a viernes')),
  jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='M02'),'estado','presente','turno_id',(select id from turnos where nombre='Lunes a viernes'),'supervisor_reemplazo',true)));

-- Un trabajo terminado de M02 el día del reemplazo: no debe sumarse (ese día ya vale 100 %)
select abrir_ot(jsonb_build_object('id_local','13313313-0000-0000-0000-000000000001','vehiculo_id',(select id from vehiculos where codigo='DP176'),
  'lectura',99500,'motivo_ingreso','correctivo','conductor_id',(select id from conductores order by apellidos limit 1),
  'solicitudes','[{"descripcion":"Fuga de aceite","taller_sugerido":"mecanica"}]'::jsonb))->>'ot_numero' as ot;
select guardar_trabajo(jsonb_build_object('orden_trabajo_id',(select id from ordenes_trabajo where id_local='13313313-0000-0000-0000-000000000001'),
  'intervencion_id',(select id from intervenciones where nombre = 'MONTAJE DE ENFRIADOR DE ACEITE' limit 1),'cantidad',1,'origen','chofer',
  'solicitud_id',(select s.id from ot_solicitudes s join ordenes_trabajo o on o.id=s.orden_trabajo_id where o.id_local='13313313-0000-0000-0000-000000000001'),
  'tecnicos',jsonb_build_array(jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='M02')))))->>'trabajo_id' as trabajo \gset
reset role;
update ot_trabajos set estado = 'terminado' where id = :'trabajo';
update ot_trabajos set terminado_en = ((current_date - 3) + time '10:00') at time zone 'America/Guayaquil' where id = :'trabajo';
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';

do $$
declare r record; p jsonb; v_hp numeric;
begin
  select * into r from utilizacion_personal(current_date - 3, current_date - 3) where codigo = 'M02';
  if r.utilizacion <> 100 or r.horas_estandar <> r.horas_presentes then
    raise exception 'FALLA: día de reemplazo con titular libre debe dar 100 %% (dio %, he % hp %)', r.utilizacion, r.horas_estandar, r.horas_presentes;
  end if;
  select * into r from utilizacion_personal(current_date - 2, current_date - 2) where codigo = 'M02';
  if r.horas_estandar <> 0 then raise exception 'FALLA: con el titular presente el reemplazo no cuenta (he %)', r.horas_estandar; end if;
  p := produccion_tecnico((select id from tecnicos where codigo='M02'), current_date - 3, current_date - 2);
  if (p->>'dias_reemplazo')::int <> 1 then raise exception 'FALLA: días de reemplazo = % (esperado 1)', p->>'dias_reemplazo'; end if;
  if (select (d->>'reemplazo')::boolean from jsonb_array_elements(p->'dias') d where (d->>'fecha')::date = current_date - 3) is not true then
    raise exception 'FALLA: el día de reemplazo no viene marcado';
  end if;
  if (select (d->>'trabajos')::int from jsonb_array_elements(p->'dias') d where (d->>'fecha')::date = current_date - 3) <> 0 then
    raise exception 'FALLA: el trabajo del día de reemplazo no debe contarse';
  end if;
  select horas_presentes into v_hp from asistencia where tecnico_id = (select id from tecnicos where codigo='M02') and fecha = current_date - 3;
  if (p->>'horas')::numeric <> v_hp then raise exception 'FALLA: horas del período % (esperado %)', p->>'horas', v_hp; end if;
  raise notice 'OK reemplazo: 100 %% con titular libre, normal con titular presente, trabajo del día no se duplica';
end $$;

-- Al volver a guardar sin la marca, se quita
select guardar_asistencia(current_date - 3, jsonb_build_array(
  jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='M02'),'estado','presente','turno_id',(select id from turnos where nombre='Lunes a viernes'))));
do $$ begin
  if (select supervisor_reemplazo from asistencia where tecnico_id = (select id from tecnicos where codigo='M02') and fecha = current_date - 3) then
    raise exception 'FALLA: la marca no se quitó';
  end if;
  raise notice 'OK quitar la marca';
end $$;

-- ===== Unidades de medida en la solicitud de compra
reset role;
do $$
declare v_sc uuid;
begin
  select id into v_sc from compras_solicitudes limit 1;
  if v_sc is null then raise notice 'sin solicitudes de compra en la base: se prueba solo la función'; end if;
  if _medida_compra('kilos') <> 'KG' or _medida_compra('metros') <> 'M' or _medida_compra('m²') <> 'M2' or _medida_compra('litros') <> 'LT' then
    raise exception 'FALLA: _medida_compra';
  end if;
  raise notice 'OK unidades: kilos→KG, metros→M, m²→M2';
end $$;
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
insert into unidades_medida (codigo, nombre) values ('ROLLO', 'Rollo');
\set ON_ERROR_STOP 0
\echo '--- ESPERADO: no se borra una unidad'
delete from unidades_medida where codigo = 'ROLLO';
\echo '--- ESPERADO: el técnico no crea unidades'
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
insert into unidades_medida (codigo, nombre) values ('CAJA', 'Caja');
\set ON_ERROR_STOP 1

-- ===== Cambiar el trabajo de la línea
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
reset role;
update ot_trabajos set estado = 'pendiente' where id = :'trabajo';
set role authenticated;
select cambiar_intervencion_trabajo(:'trabajo', (select i.id from intervenciones i join sistemas s on s.id = i.sistema_id
   where s.taller = 'mecanica' and coalesce(s.equipo,'camion') = 'camion' and i.activo and i.horas_estandar > 0 and i.nombre <> 'MONTAJE DE ENFRIADOR DE ACEITE' order by i.nombre limit 1), null) as cambio;
do $$
declare t ot_trabajos; i intervenciones;
begin
  select * into t from ot_trabajos where orden_trabajo_id = (select id from ordenes_trabajo where id_local='13313313-0000-0000-0000-000000000001');
  select * into i from intervenciones where id = t.intervencion_id;
  if t.intervencion_nombre <> i.nombre or t.horas_tempario <> i.horas_estandar then raise exception 'FALLA: no se recalculó el trabajo'; end if;
  if not exists (select 1 from ot_trabajo_tecnicos where trabajo_id = t.id and not anulado) then raise exception 'FALLA: se perdieron los técnicos'; end if;
  raise notice 'OK cambio de trabajo: ahora «%» (% h)', t.intervencion_nombre, t.horas_estandar;
end $$;
\set ON_ERROR_STOP 0
\echo '--- ESPERADO: el trabajo nuevo debe ser del mismo taller'
select cambiar_intervencion_trabajo(:'trabajo', (select i.id from intervenciones i join sistemas s on s.id = i.sistema_id where s.taller = 'soldadura' and i.activo limit 1), null);
\echo '--- ESPERADO: el técnico no cambia trabajos'
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
select cambiar_intervencion_trabajo(:'trabajo', (select intervencion_id from ot_trabajos where id = :'trabajo'), null);
\set ON_ERROR_STOP 1
reset role;
\echo 'FIN prueba 133'
