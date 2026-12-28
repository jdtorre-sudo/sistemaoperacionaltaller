-- Prueba del 122: serie de la nueva al despachar y casco sin serie. Antes: reiniciar_bd.sh (hasta el 117) y preparar_fase13.sql. Datos inventados.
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
\echo '--- 1. serie nueva NO registrada: se registra y se despacha'
select (despachar_bateria(jsonb_build_object('orden_trabajo_id',:'ot','articulo_id','aaaaaaaa-0117-0000-0000-000000000001','cantidad',1,
  'tecnico_id',(select id from tecnicos where codigo='M01'),'trabajo_id',:'trabajo','serie_nueva','nueva-9001','serie_casco','VIEJA9001',
  'estado_casco','casco','foto_casco','x.jpg','posicion',1))) is not null as ok1 \gset
reset role;
select (select estado || ' ' || origen from baterias where serie = 'NUEVA9001') = 'instalada compra' as ok1b \gset
\if :ok1b \else \echo 'FALLA: la nueva no quedó instalada' \\ select 1/0; \endif
select count(*) = 1 as ok1c from baterias_movimientos m join baterias b on b.id = m.bateria_id where b.serie = 'NUEVA9001' and m.tipo = 'ingreso' and m.observacion like 'Serie escrita al despachar%' \gset
\if :ok1c \else \echo 'FALLA: no quedó la historia del ingreso' \\ select 1/0; \endif
\echo '--- 2. la misma serie (ya instalada) y una serie muy corta: no dejan'
set role authenticated; set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
\set ON_ERROR_STOP 0
select despachar_bateria(jsonb_build_object('orden_trabajo_id',:'ot','articulo_id','aaaaaaaa-0117-0000-0000-000000000001','cantidad',1,
  'tecnico_id',(select id from tecnicos where codigo='M01'),'trabajo_id',:'trabajo','serie_nueva','NUEVA9001','serie_casco','VIEJA9002','foto_casco','x.jpg','posicion',2));
select despachar_bateria(jsonb_build_object('orden_trabajo_id',:'ot','articulo_id','aaaaaaaa-0117-0000-0000-000000000001','cantidad',1,
  'tecnico_id',(select id from tecnicos where codigo='M01'),'trabajo_id',:'trabajo','serie_nueva','A1','serie_casco','VIEJA9002','foto_casco','x.jpg','posicion',2));
\set ON_ERROR_STOP 1
reset role;
select count(*) = 1 as ok2 from baterias where serie in ('NUEVA9001','A1') \gset
\if :ok2 \else \echo 'FALLA: se registró o despachó algo que no debía' \\ select 1/0; \endif
\echo '--- 3. casco sin serie: se toma la batería registrada en esa posición'
set role authenticated; set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
select despachar_bateria(jsonb_build_object('orden_trabajo_id',:'ot','articulo_id','aaaaaaaa-0117-0000-0000-000000000001','cantidad',1,
  'tecnico_id',(select id from tecnicos where codigo='M01'),'trabajo_id',:'trabajo','serie_nueva','NUEVA9003','serie_casco','',
  'estado_casco','recargar','foto_casco','y.jpg','posicion',1)) is not null as ok3 \gset
reset role;
select (select estado from baterias where serie = 'NUEVA9001') = 'recargar' and (select posicion from baterias where serie = 'NUEVA9003') = 1 as ok3b \gset
\if :ok3b \else \echo 'FALLA: no tomó como casco la batería de la posición 1' \\ select 1/0; \endif
\echo '--- 4. casco sin serie y sin batería registrada en la posición: queda «sin serie»'
set role authenticated; set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
\set ON_ERROR_STOP 0
select despachar_bateria(jsonb_build_object('orden_trabajo_id',:'ot','articulo_id','aaaaaaaa-0117-0000-0000-000000000001','cantidad',1,
  'tecnico_id',(select id from tecnicos where codigo='M01'),'trabajo_id',:'trabajo','serie_nueva','NUEVA9004','posicion',2));
\set ON_ERROR_STOP 1
reset role;
select not exists (select 1 from baterias where serie = 'NUEVA9004') as ok4a \gset
\if :ok4a \else \echo 'FALLA: salió sin la foto del casco' \\ select 1/0; \endif
set role authenticated; set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
select despachar_bateria(jsonb_build_object('orden_trabajo_id',:'ot','articulo_id','aaaaaaaa-0117-0000-0000-000000000001','cantidad',1,
  'tecnico_id',(select id from tecnicos where codigo='M01'),'trabajo_id',:'trabajo','serie_nueva','NUEVA9004',
  'estado_casco','casco','foto_casco','z.jpg','posicion',2)) is not null as ok4 \gset
reset role;
select count(*) = 1 as ok4b from baterias where serie like 'SINSERIE%P2' and estado = 'casco' and vehiculo_id is null \gset
\if :ok4b \else \echo 'FALLA: el casco sin serie no quedó registrado' \\ select 1/0; \endif
select count(*) = 1 as ok4c from baterias_movimientos m join baterias c on c.id = m.casco_id where m.tipo = 'instalacion' and c.serie like 'SINSERIE%' and m.foto_casco = 'z.jpg' \gset
\if :ok4c \else \echo 'FALLA: la instalación no quedó ligada al casco sin serie' \\ select 1/0; \endif
\echo 'PRUEBA 122 OK'
