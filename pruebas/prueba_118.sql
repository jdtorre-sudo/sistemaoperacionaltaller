-- Prueba del 118: revisión de las fotos de baterías. Antes: reiniciar_bd.sh (hasta el 118), preparar_fase13.sql y preparar_117.sql. Datos inventados.
\set ON_ERROR_STOP 1
set role authenticated;
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';  -- bodega
select id as ot from ordenes_trabajo where id_local = 'dddddddd-0117-0000-0000-000000000001' \gset
select registrar_baterias('aaaaaaaa-0117-0000-0000-000000000001', array['RV1001']);
select (despachar_bateria(jsonb_build_object('orden_trabajo_id',:'ot','articulo_id','aaaaaaaa-0117-0000-0000-000000000001','cantidad',1,
  'tecnico_id',(select id from tecnicos where codigo='M01'),'trabajo_id',(select id from ot_trabajos where orden_trabajo_id = :'ot' limit 1),
  'serie_nueva','RV1001','serie_casco','CASCO900','estado_casco','casco','foto_casco','ot/casco.jpg')))->>'bateria_movimiento_id' as mov \gset

\echo '--- 1. sin revisar no cierra; bodega no revisa'
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';  -- técnico sube la foto instalada
select foto_bateria_instalada(:'mov', 'ot/inst1.jpg');
select not (c->>'ok')::boolean as ok1 from jsonb_array_elements(condiciones_cierre_ot(:'ot')) c where c->>'k' = 'baterias' \gset
\if :ok1 \else \echo 'FALLA: cierra sin revisar las fotos' \\ select 1/0; \endif
\set ON_ERROR_STOP 0
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
select revisar_foto_bateria(:'mov', 'instalada', 'coincide');
\set ON_ERROR_STOP 1
select rev_instalada is null as ok1b from baterias_movimientos where id = :'mov' \gset
\if :ok1b \else \echo 'FALLA: bodega pudo revisar' \\ select 1/0; \endif

\echo '--- 2. el supervisor marca NO coincide: pide detalle y avisa al maestro'
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
\set ON_ERROR_STOP 0
select revisar_foto_bateria(:'mov', 'instalada', 'no_coincide', '');
\set ON_ERROR_STOP 1
select revisar_foto_bateria(:'mov', 'instalada', 'no_coincide', 'En la foto se lee RV1009');
select revisar_foto_bateria(:'mov', 'casco', 'coincide');
reset role;
select count(*) = 1 as ok2 from notificaciones where usuario_id = '00000000-0000-0000-0000-0000000000a1' and tipo = 'bateria_no_coincide' \gset
\if :ok2 \else \echo 'FALLA: no avisa al maestro' \\ select 1/0; \endif
set role authenticated;
select no_coincide as ok2b from v_baterias where serie = 'RV1001' \gset
\if :ok2b \else \echo 'FALLA: la batería no queda marcada' \\ select 1/0; \endif

\set ON_ERROR_STOP 0
select revisar_foto_bateria(:'mov', 'instalada', 'coincide');
\set ON_ERROR_STOP 1
select rev_instalada = 'no_coincide' as ok2c from baterias_movimientos where id = :'mov' \gset
\if :ok2c \else \echo 'FALLA: cambió a coincide sin foto nueva' \\ select 1/0; \endif
\echo '--- 3. foto nueva vuelve a revisión; quien la sube no la revisa'
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';  -- el supervisor sube la foto nueva
select foto_bateria_instalada(:'mov', 'ot/inst2.jpg');
select rev_instalada is null as ok3 from baterias_movimientos where id = :'mov' \gset
\if :ok3 \else \echo 'FALLA: la foto nueva no vuelve a quedar por revisar' \\ select 1/0; \endif
\set ON_ERROR_STOP 0
select revisar_foto_bateria(:'mov', 'instalada', 'coincide');
\set ON_ERROR_STOP 1
select rev_instalada is null as ok3b from baterias_movimientos where id = :'mov' \gset
\if :ok3b \else \echo 'FALLA: revisó su propia foto' \\ select 1/0; \endif
set request.jwt.claim.sub = '88888888-8888-8888-8888-888888888888';  -- gerente
select revisar_foto_bateria(:'mov', 'instalada', 'coincide');
select (c->>'ok')::boolean as ok3c from jsonb_array_elements(condiciones_cierre_ot(:'ot')) c where c->>'k' = 'baterias' \gset
\if :ok3c \else \echo 'FALLA: con las dos fotos coincidentes sigue sin cerrar' \\ select 1/0; \endif
\set ON_ERROR_STOP 0
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
select foto_bateria_instalada(:'mov', 'ot/inst3.jpg');
\set ON_ERROR_STOP 1
select foto_instalada = 'ot/inst2.jpg' as ok3d from baterias_movimientos where id = :'mov' \gset
\if :ok3d \else \echo 'FALLA: cambió una foto ya revisada' \\ select 1/0; \endif
\echo 'PRUEBA 118 OK'
