-- Prueba del 119: carros de 2 baterías (posición, cambio del par, control por carro).
-- Antes: reiniciar_bd.sh (hasta el 119), preparar_fase13.sql y preparar_117.sql. Datos inventados.
\set ON_ERROR_STOP 1
set role authenticated;
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';  -- bodega
select id as ot, vehiculo_id as veh from ordenes_trabajo where id_local = 'dddddddd-0117-0000-0000-000000000001' \gset
select registrar_baterias('aaaaaaaa-0117-0000-0000-000000000001', array['PAR001','PAR002']);

\echo '--- 1. inventario inicial con posición; no más de las que lleva el carro'
select registrar_bateria_instalada('VIEJA01', :'veh', null, null, 1);
\set ON_ERROR_STOP 0
select registrar_bateria_instalada('VIEJA03', :'veh', null, null, 1);
\set ON_ERROR_STOP 1
select registrar_bateria_instalada('VIEJA02', :'veh', null, null, 2);
\set ON_ERROR_STOP 0
select registrar_bateria_instalada('VIEJA09', :'veh', null, null, null);
\set ON_ERROR_STOP 1
select count(*) = 2 as ok1 from baterias where vehiculo_id = :'veh' and estado = 'instalada' \gset
\if :ok1 \else \echo 'FALLA: dejó registrar más baterías de las que lleva el carro o dos en la misma posición' \\ select 1/0; \endif

\echo '--- 2. cambio del par en una sola vez; si una falla no se guarda ninguna'
\set ON_ERROR_STOP 0
select despachar_baterias(jsonb_build_object('orden_trabajo_id',:'ot','articulo_id','aaaaaaaa-0117-0000-0000-000000000001',
  'tecnico_id',(select id from tecnicos where codigo='M01'),'trabajo_id',(select id from ot_trabajos where orden_trabajo_id = :'ot' limit 1),
  'pares', jsonb_build_array(
    jsonb_build_object('serie_nueva','PAR001','serie_casco','VIEJA01','estado_casco','recargar','foto_casco','a.jpg'),
    jsonb_build_object('serie_nueva','NOEXISTE','serie_casco','VIEJA02','estado_casco','chatarra','foto_casco','b.jpg'))));
\set ON_ERROR_STOP 1
select estado = 'bodega' as ok2 from baterias where serie = 'PAR001' \gset
\if :ok2 \else \echo 'FALLA: quedó a medias' \\ select 1/0; \endif
select jsonb_array_length(despachar_baterias(jsonb_build_object('orden_trabajo_id',:'ot','articulo_id','aaaaaaaa-0117-0000-0000-000000000001',
  'tecnico_id',(select id from tecnicos where codigo='M01'),'trabajo_id',(select id from ot_trabajos where orden_trabajo_id = :'ot' limit 1),
  'pares', jsonb_build_array(
    jsonb_build_object('serie_nueva','PAR001','serie_casco','VIEJA01','estado_casco','recargar','foto_casco','a.jpg'),
    jsonb_build_object('serie_nueva','PAR002','serie_casco','VIEJA02','estado_casco','chatarra','foto_casco','b.jpg'))))->'lineas') = 2 as ok2b \gset
\if :ok2b \else \echo 'FALLA: no despacha el par' \\ select 1/0; \endif
select string_agg(serie || ':' || posicion, ',' order by serie) = 'PAR001:1,PAR002:2' as ok2c from baterias where vehiculo_id = :'veh' and estado = 'instalada' \gset
\if :ok2c \else \echo 'FALLA: las nuevas no toman la posición de los cascos' \\ select 1/0; \endif
select saldo = 1 as ok2d from v_saldos_articulo where id = 'aaaaaaaa-0117-0000-0000-000000000001' \gset
\if :ok2d \else \echo 'FALLA: el kardex no bajó 2' \\ select 1/0; \endif

\echo '--- 3. control por carro'
select (e->>'registradas')::int = 2 and (e->>'lleva')::int = 2 as ok3 from jsonb_array_elements(control_baterias_vehiculos()) e where e->>'vehiculo_id' = :'veh' \gset
\if :ok3 \else \echo 'FALLA: el control por carro no cuenta bien' \\ select 1/0; \endif
\set ON_ERROR_STOP 0
select fijar_num_baterias(:'veh', 1);
\set ON_ERROR_STOP 1
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select fijar_num_baterias(:'veh', 1);
select (e->>'lleva')::int = 1 as ok3b from jsonb_array_elements(control_baterias_vehiculos()) e where e->>'vehiculo_id' = :'veh' \gset
\if :ok3b \else \echo 'FALLA: el maestro no cambia cuántas lleva' \\ select 1/0; \endif

\echo '--- 4. anular una línea: el casco vuelve a su posición'
select anular_repuesto((select id from v_ot_repuestos where orden_trabajo_id = :'ot' and codigo = 'BAT-T117' order by numero_linea limit 1), 'Prueba 119');
reset role;
select estado = 'instalada' and posicion = 1 as ok4 from baterias where serie = 'VIEJA01' \gset
\if :ok4 \else \echo 'FALLA: el casco no vuelve a su posición' \\ select 1/0; \endif
select estado = 'bodega' and posicion is null as ok4b from baterias where serie = 'PAR001' \gset
\if :ok4b \else \echo 'FALLA: la nueva no vuelve a bodega' \\ select 1/0; \endif
\echo 'PRUEBA 119 OK'
