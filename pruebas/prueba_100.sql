-- Prueba del 100: unidad parada en la OT, revisión de 20 puntos del mecánico, marca de llanta en el despacho,
-- día por trabajo y OT de reparación para stock (ingreso a bodega). Antes: reiniciar_bd.sh (hasta el 100). Datos inventados.
\set ON_ERROR_STOP 1
insert into articulos (id, codigo, nombre, tipo) values
  ('aaaaaaaa-0100-0000-0000-000000000001', 'LL-T100', 'LLANTA 11R22.5 PRUEBA', 'CONTABLE'),
  ('aaaaaaaa-0100-0000-0000-000000000002', 'BAT-T100', 'BATERIA 12V PRUEBA', 'CONTABLE');
insert into articulos_costos (articulo_id, costo) values ('aaaaaaaa-0100-0000-0000-000000000001', 300), ('aaaaaaaa-0100-0000-0000-000000000002', 90);
insert into saldo_inicial (articulo_id, conteo_fisico) values ('aaaaaaaa-0100-0000-0000-000000000001', 4), ('aaaaaaaa-0100-0000-0000-000000000002', 0);

set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';  -- supervisor
select (abrir_ot(jsonb_build_object('id_local','dddddddd-0100-0000-0000-000000000001',
  'vehiculo_id',(select id from vehiculos where codigo='DP176'),'lectura',999999,'motivo_ingreso','correctivo'))->>'ot_id') as ot \gset
select guardar_trabajo(jsonb_build_object('orden_trabajo_id',:'ot',
  'intervencion_id',(select i.id from intervenciones i join sistemas s on s.id = i.sistema_id where s.taller = 'mecanica' limit 1),
  'cantidad',1,'origen','preventivo','tecnicos',jsonb_build_array(jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='M01')))))->>'trabajo_id' as trabajo \gset

\echo '--- 1. la OT no sale como parada hasta que la unidad está en Parados'
select not unidad_parada as ok1 from v_ot_lista where id = :'ot' \gset
\if :ok1 \else \echo 'FALLA: sale parada sin estar en Parados' \\ select 1/0; \endif
reset role;
insert into parados (vehiculo_id, tipo_id, fecha_parada, dias_estandar)
select (select id from vehiculos where codigo='DP176'), (select id from parados_tipos order by orden limit 1), current_date, 5;
set role authenticated;
select unidad_parada as ok1b from v_ot_lista where id = :'ot' \gset
\if :ok1b \else \echo 'FALLA: la OT de una unidad parada no sale en rojo' \\ select 1/0; \endif

\echo '--- 2. día por trabajo'
update ot_trabajos set fecha_programada = current_date + 1 where id = :'trabajo';
select fecha_programada = current_date + 1 as ok2 from v_ot_trabajos where id = :'trabajo' \gset
\if :ok2 \else \echo 'FALLA: no guarda el día del trabajo' \\ select 1/0; \endif

\echo '--- 3. revisión de 20 puntos: 20 puntos activos y exigida para cerrar'
select count(*) = 20 as ok3 from listas_valores where lista = 'checklist_calidad' and taller = 'mecanica' and activo \gset
\if :ok3 \else \echo 'FALLA: no hay 20 puntos' \\ select 1/0; \endif
\set ON_ERROR_STOP 0
\echo '--- ESPERADO: no deja revisar con el trabajo sin terminar'
select registrar_revision_mecanico(jsonb_build_object('orden_trabajo_id', :'ot', 'items',
  (select jsonb_agg(jsonb_build_object('item', valor, 'estado', 'bien')) from listas_valores where lista='checklist_calidad' and taller='mecanica' and activo)));
\set ON_ERROR_STOP 1
update ot_trabajos set estado = 'terminado' where id = :'trabajo';
select (select not (c->>'ok')::boolean from jsonb_array_elements(condiciones_cierre_ot(:'ot')) c where c->>'k' = 'qc_mecanica') as ok3a \gset
\if :ok3a \else \echo 'FALLA: no exige la revisión de 20 puntos para cerrar' \\ select 1/0; \endif
\set ON_ERROR_STOP 0
\echo '--- ESPERADO: faltan puntos'
select registrar_revision_mecanico(jsonb_build_object('orden_trabajo_id', :'ot', 'items', '[{"item":"Refrigerante","estado":"bien"}]'::jsonb));
\echo '--- ESPERADO: un punto mal sin observación'
select registrar_revision_mecanico(jsonb_build_object('orden_trabajo_id', :'ot', 'items',
  (select jsonb_agg(jsonb_build_object('item', valor, 'estado', case when valor = 'Refrigerante' then 'mal' else 'bien' end)) from listas_valores where lista='checklist_calidad' and taller='mecanica' and activo)));
\set ON_ERROR_STOP 1
select (registrar_revision_mecanico(jsonb_build_object('orden_trabajo_id', :'ot', 'items',
  (select jsonb_agg(jsonb_build_object('item', valor, 'grupo', descripcion, 'estado', case when valor = 'Refrigerante' then 'mal' else 'bien' end,
     'obs', case when valor = 'Refrigerante' then 'Nivel bajo' end)) from listas_valores where lista='checklist_calidad' and taller='mecanica' and activo)))->>'con_novedad')::int = 1 as ok3b \gset
\if :ok3b \else \echo 'FALLA: la revisión no cuenta la novedad' \\ select 1/0; \endif
select count(*) = 1 as ok3c from ot_hallazgos where orden_trabajo_id = :'ot' and descripcion like 'Revisión final: Refrigerante%' \gset
\if :ok3c \else \echo 'FALLA: lo que está mal no quedó como hallazgo' \\ select 1/0; \endif
select (select (c->>'ok')::boolean from jsonb_array_elements(condiciones_cierre_ot(:'ot')) c where c->>'k' = 'qc_mecanica') as ok3d \gset
\if :ok3d \else \echo 'FALLA: con la revisión hecha sigue pidiéndola' \\ select 1/0; \endif

\echo '--- 4. llanta despachada con marca'
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';  -- bodega
select despachar_repuesto(jsonb_build_object('orden_trabajo_id',:'ot','articulo_id','aaaaaaaa-0100-0000-0000-000000000001','cantidad',1,
  'tecnico_id',(select id from tecnicos where codigo='M01'),'trabajo_id',:'trabajo','llanta','LLANTA 11R22.5'))->>'id' as rep \gset
select datos_llanta_repuesto(:'rep', 'michelin', 'dot123');
select (llanta_marca = 'MICHELIN' and llanta_serie = 'DOT123') as ok4 from v_ot_repuestos where id = :'rep' \gset
\if :ok4 \else \echo 'FALLA: no guarda la marca de la llanta' \\ select 1/0; \endif

\echo '--- 5. OT de reparación para stock sin unidad e ingreso a bodega'
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
\set ON_ERROR_STOP 0
\echo '--- ESPERADO: sin decir qué se repara'
select abrir_ot(jsonb_build_object('id_local','dddddddd-0100-0000-0000-000000000002','motivo_ingreso','reparacion_stock'));
\set ON_ERROR_STOP 1
select (abrir_ot(jsonb_build_object('id_local','dddddddd-0100-0000-0000-000000000003','motivo_ingreso','reparacion_stock',
  'fabricacion_descripcion','Baterías 12V','fabricacion_cantidad',4))->>'ot_id') as ot2 \gset
\set ON_ERROR_STOP 0
\echo '--- ESPERADO: el supervisor no registra el ingreso a bodega'
select ingresar_reparado_ot(jsonb_build_object('orden_trabajo_id', :'ot2', 'articulo_id', 'aaaaaaaa-0100-0000-0000-000000000002', 'cantidad', 4));
\set ON_ERROR_STOP 1
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
\set ON_ERROR_STOP 0
\echo '--- ESPERADO: una OT con unidad no ingresa a bodega'
select ingresar_reparado_ot(jsonb_build_object('orden_trabajo_id', :'ot', 'articulo_id', 'aaaaaaaa-0100-0000-0000-000000000002', 'cantidad', 4));
\set ON_ERROR_STOP 1
select ingresar_reparado_ot(jsonb_build_object('orden_trabajo_id', :'ot2', 'articulo_id', 'aaaaaaaa-0100-0000-0000-000000000002', 'cantidad', 4));
select saldo = 4 as ok5 from v_saldos_articulo where id = 'aaaaaaaa-0100-0000-0000-000000000002' \gset
\if :ok5 \else \echo 'FALLA: lo reparado no suma al saldo' \\ select 1/0; \endif
select not _ot_exige_revision(:'ot2') as ok5b \gset
\if :ok5b \else \echo 'FALLA: una OT sin unidad pide la revisión de 20 puntos' \\ select 1/0; \endif
\echo 'OK prueba 100'
