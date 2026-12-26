-- Prueba del 117: control de baterías por serie. Antes: reiniciar_bd.sh (hasta el 117) y preparar_fase13.sql. Datos inventados.
\set ON_ERROR_STOP 1
insert into articulos (id, codigo, nombre, tipo) values
  ('aaaaaaaa-0117-0000-0000-000000000001', 'BAT-T117', 'BATERIA 12V 27 PLACAS PRUEBA', 'CONTABLE'),
  ('aaaaaaaa-0117-0000-0000-000000000002', 'FIL-T117', 'FILTRO DE ACEITE PRUEBA 117', 'CONTABLE');
insert into articulos_costos (articulo_id, costo) values ('aaaaaaaa-0117-0000-0000-000000000001', 120), ('aaaaaaaa-0117-0000-0000-000000000002', 10);
insert into saldo_inicial (articulo_id, conteo_fisico) values ('aaaaaaaa-0117-0000-0000-000000000001', 3), ('aaaaaaaa-0117-0000-0000-000000000002', 5);

set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';  -- supervisor
select (abrir_ot(jsonb_build_object('id_local','dddddddd-0117-0000-0000-000000000001',
  'vehiculo_id',(select id from vehiculos where codigo='DP176'),'lectura',999999,'motivo_ingreso','correctivo'))->>'ot_id') as ot \gset
select guardar_trabajo(jsonb_build_object('orden_trabajo_id',:'ot',
  'intervencion_id',(select i.id from intervenciones i join sistemas s on s.id = i.sistema_id where s.taller = 'mecanica' limit 1),
  'cantidad',1,'origen','preventivo','tecnicos',jsonb_build_array(jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='M01')))))->>'trabajo_id' as trabajo \gset

set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';  -- bodega
\echo '--- 1. se reconoce la batería y se registran series'
select es_bateria('aaaaaaaa-0117-0000-0000-000000000001') and not es_bateria('aaaaaaaa-0117-0000-0000-000000000002') as ok1 \gset
\if :ok1 \else \echo 'FALLA: no reconoce la batería' \\ select 1/0; \endif
select registrar_baterias('aaaaaaaa-0117-0000-0000-000000000001', array['ab-1001 x', 'AB1002', ' '], 'Factura 123') = 2 as ok1b \gset
\if :ok1b \else \echo 'FALLA: no registra las dos series' \\ select 1/0; \endif
select serie = 'AB1001X' as ok1c from baterias where serie like 'AB1001%' \gset
\if :ok1c \else \echo 'FALLA: la serie no queda limpia' \\ select 1/0; \endif
\set ON_ERROR_STOP 0
select registrar_baterias('aaaaaaaa-0117-0000-0000-000000000001', array['AB1002']);
\set ON_ERROR_STOP 1
select count(*) = 2 as ok1d from baterias where serie like 'AB100%' \gset
\if :ok1d \else \echo 'FALLA: dejó repetir una serie' \\ select 1/0; \endif

\echo '--- 2. candados: no sale por despacho normal ni sin casco'
\set ON_ERROR_STOP 0
select despachar_repuesto(jsonb_build_object('orden_trabajo_id',:'ot','articulo_id','aaaaaaaa-0117-0000-0000-000000000001','cantidad',1,
  'tecnico_id',(select id from tecnicos where codigo='M01'),'trabajo_id',:'trabajo'));
select despachar_bateria(jsonb_build_object('orden_trabajo_id',:'ot','articulo_id','aaaaaaaa-0117-0000-0000-000000000001','cantidad',1,
  'tecnico_id',(select id from tecnicos where codigo='M01'),'trabajo_id',:'trabajo','serie_nueva','AB1001X'));
select despachar_bateria(jsonb_build_object('orden_trabajo_id',:'ot','articulo_id','aaaaaaaa-0117-0000-0000-000000000001','cantidad',1,
  'tecnico_id',(select id from tecnicos where codigo='M01'),'trabajo_id',:'trabajo','serie_nueva','ZZ9999','serie_casco','VIEJA1','foto_casco','x.jpg'));
\set ON_ERROR_STOP 1
select count(*) = 0 as ok2 from v_ot_repuestos where orden_trabajo_id = :'ot' \gset
\if :ok2 \else \echo 'FALLA: salió una batería sin serie o sin casco' \\ select 1/0; \endif
select despachar_repuesto(jsonb_build_object('orden_trabajo_id',:'ot','articulo_id','aaaaaaaa-0117-0000-0000-000000000002','cantidad',1,
  'tecnico_id',(select id from tecnicos where codigo='M01'),'trabajo_id',:'trabajo')) is not null as ok2b \gset
\if :ok2b \else \echo 'FALLA: un filtro ya no se despacha' \\ select 1/0; \endif

\echo '--- 3. cambio con casco'
select (despachar_bateria(jsonb_build_object('orden_trabajo_id',:'ot','articulo_id','aaaaaaaa-0117-0000-0000-000000000001','cantidad',1,
  'tecnico_id',(select id from tecnicos where codigo='M01'),'trabajo_id',:'trabajo','serie_nueva','ab1001x','serie_casco','VIEJA-777','estado_casco','reclamo','foto_casco','ot/casco.jpg')))->>'bateria_movimiento_id' as mov \gset
select estado = 'instalada' and vehiculo_id = (select id from vehiculos where codigo='DP176') as ok3 from baterias where serie = 'AB1001X' \gset
\if :ok3 \else \echo 'FALLA: la nueva no quedó instalada' \\ select 1/0; \endif
select estado = 'reclamo' and vehiculo_id is null and origen = 'existente' as ok3b from baterias where serie = 'VIEJA777' \gset
\if :ok3b \else \echo 'FALLA: el casco no quedó en bodega para reclamo' \\ select 1/0; \endif
select saldo = 2 as ok3c from v_saldos_articulo where id = 'aaaaaaaa-0117-0000-0000-000000000001' \gset
\if :ok3c \else \echo 'FALLA: el kardex no descontó la batería' \\ select 1/0; \endif

\echo '--- 4. la OT no cierra sin la foto instalada'
select not (c->>'ok')::boolean as ok4 from jsonb_array_elements(condiciones_cierre_ot(:'ot')) c where c->>'k' = 'baterias' \gset
\if :ok4 \else \echo 'FALLA: deja cerrar sin la foto de la batería' \\ select 1/0; \endif
select foto_bateria_instalada(:'mov', 'ot/instalada.jpg');
select foto_instalada = 'ot/instalada.jpg' as ok4b from baterias_movimientos where id = :'mov' \gset
\if :ok4b \else \echo 'FALLA: no guarda la foto instalada' \\ select 1/0; \endif

\echo '--- 5. el casco cambia de estado; la salida pide detalle'
\set ON_ERROR_STOP 0
select cambiar_estado_bateria((select id from baterias where serie='VIEJA777'), 'salida', '');
\set ON_ERROR_STOP 1
select cambiar_estado_bateria((select id from baterias where serie='VIEJA777'), 'salida', 'Entregada al proveedor por garantía, acta 55');
select estado = 'salida' as ok5 from baterias where serie = 'VIEJA777' \gset
\if :ok5 \else \echo 'FALLA: no cambia el estado del casco' \\ select 1/0; \endif

\echo '--- 6. anular la línea devuelve la batería a bodega'
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';  -- maestro (aprueba)
select anular_repuesto((select id from v_ot_repuestos where orden_trabajo_id = :'ot' and articulo_id = 'aaaaaaaa-0117-0000-0000-000000000001'), 'Prueba 117: se despachó mal');
select estado = 'bodega' and vehiculo_id is null as ok6 from baterias where serie = 'AB1001X' \gset
\if :ok6 \else \echo 'FALLA: al anular la línea la batería no vuelve a bodega' \\ select 1/0; \endif
select count(*) as n from control_baterias() x, jsonb_array_elements(x) e where e->>'codigo' = 'BAT-T117' \gset
\if :n \else \echo 'FALLA: el control no muestra el artículo' \\ select 1/0; \endif
\echo 'PRUEBA 117 OK'
