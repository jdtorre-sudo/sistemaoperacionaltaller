-- Prueba del 063: en la receta preventiva cada tarea puede llevar su propio técnico; proformas de ventas sin IVA. Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP on
set client_min_messages = warning;
-- El maestro enlaza tres tareas del 24K a tres trabajos distintos del tempario
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select enlazar_tarea_plan(pt.id, i.id)
  from (select id, row_number() over (order by descripcion) n from planes_mantenimiento_tareas
         where descripcion in ('Cambio de aceite de motor', 'Cambio de aceite de corona', 'Cambio de aceite de transmisión')) pt
  join (select i.id, row_number() over (order by i.nombre) n from intervenciones i join sistemas s on s.id = i.sistema_id where s.taller = 'mecanica' and i.activo) i on i.n = pt.n;
-- El supervisor abre una OT y carga la receta: corona con el técnico A, transmisión con el técnico B, motor con el general (C)
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select abrir_ot(jsonb_build_object('id_local', gen_random_uuid(), 'vehiculo_id', (select id from vehiculos where codigo = 'DP1034'), 'lectura', 48100, 'motivo_ingreso', 'preventivo')) ->> 'ot_id' as ot \gset
select string_agg(id::text, ',' order by nombres) as tecs from (select id, nombres from tecnicos where activo and especialidad in ('mecanica', 'ambas') order by nombres limit 3) x \gset
select split_part(:'tecs', ',', 1) as ta, split_part(:'tecs', ',', 2) as tb, split_part(:'tecs', ',', 3) as tc \gset
select cargar_receta_preventiva(jsonb_build_object('orden_trabajo_id', :'ot', 'plan_id', (select id from planes_mantenimiento where nombre = 'Plan preventivo de plataformas'), 'km_intervalo', 24000,
  'tareas', (select jsonb_agg(id) from planes_mantenimiento_tareas where descripcion in ('Cambio de aceite de motor', 'Cambio de aceite de corona', 'Cambio de aceite de transmisión')),
  'tecnicos', jsonb_build_array(jsonb_build_object('tecnico_id', :'tc')),
  'tecnicos_por_tarea', jsonb_build_object(
     (select id from planes_mantenimiento_tareas where descripcion = 'Cambio de aceite de corona')::text, jsonb_build_array(jsonb_build_object('tecnico_id', :'ta')),
     (select id from planes_mantenimiento_tareas where descripcion = 'Cambio de aceite de transmisión')::text, jsonb_build_array(jsonb_build_object('tecnico_id', :'tb'))))) ->> 'trabajos' as trabajos \gset
reset role; reset request.jwt.claim.sub;
create temp table r as
select w.observacion, string_agg(tt.tecnico_id::text, ',') tecs from ot_trabajos w left join ot_trabajo_tecnicos tt on tt.trabajo_id = w.id and not tt.anulado
 where w.orden_trabajo_id = :'ot' and w.origen = 'preventivo' and not w.anulado group by w.observacion;
select set_config('p.ta', :'ta', false), set_config('p.tb', :'tb', false), set_config('p.tc', :'tc', false) \gset x
do $$ begin
  assert (select count(*) from r) = 3, 'se cargan los tres trabajos preventivos';
  assert (select tecs from r where observacion like '%aceite de corona') = current_setting('p.ta'), 'la corona queda con su técnico propio';
  assert (select tecs from r where observacion like '%aceite de transmisión') = current_setting('p.tb'), 'la transmisión queda con su técnico propio';
  assert (select tecs from r where observacion like '%aceite de motor') = current_setting('p.tc'), 'el aceite de motor queda con el técnico general';
end $$;

-- ======================================================= Proforma sin IVA
insert into articulos (id, codigo, nombre, tipo) values ('aaaaaaaa-6363-0000-0000-000000000001', 'BOOST63', 'BOOSTER FRENO', 'CONTABLE');
insert into articulos_costos (articulo_id, costo) values ('aaaaaaaa-6363-0000-0000-000000000001', 180);
insert into clientes (id, nombre, tipo) values ('cccccccc-6363-0000-0000-000000000001', 'Cliente Exento', 'empresa');
set role authenticated;
set request.jwt.claim.sub = '99999999-9999-9999-9999-999999999999';
select (guardar_cotizacion_venta(jsonb_build_object('cliente_id', 'cccccccc-6363-0000-0000-000000000001', 'vehiculo_texto', 'Camión', 'lineas',
  jsonb_build_array(jsonb_build_object('tipo','articulo','articulo_id','aaaaaaaa-6363-0000-0000-000000000001','cantidad',1)))) ->> 'id') as cv \gset
select set_config('p.cv', :'cv', false) \gset x
do $$ declare v_id uuid := current_setting('p.cv')::uuid; q record; begin
  select * into q from ventas_cotizaciones where id = v_id;
  assert q.iva > 0 and q.total > q.subtotal, 'la proforma nace con IVA';
  begin perform iva_cotizacion_venta(v_id, true, ''); raise exception 'debió fallar';
  exception when others then assert sqlerrm like 'Escriba el motivo%', sqlerrm; end;
  perform iva_cotizacion_venta(v_id, true, 'Cliente exento de IVA');
  select * into q from ventas_cotizaciones where id = v_id;
  assert q.sin_iva and q.iva = 0 and q.iva_pct = 0 and q.total = q.subtotal, 'sin IVA: IVA en 0 y total = subtotal';
  assert (select sin_iva_motivo from v_ventas_cotizaciones where id = v_id) = 'Cliente exento de IVA', 'la vista muestra el motivo';
  assert exists (select 1 from ventas_cotizacion_ediciones where cotizacion_id = v_id and motivo = 'Sin IVA: Cliente exento de IVA' and total_despues = q.subtotal), 'queda en el historial';
  -- Editarla (cambiar la cantidad) no le vuelve a poner IVA
  perform guardar_cotizacion_venta(jsonb_build_object('id', v_id, 'cliente_id', 'cccccccc-6363-0000-0000-000000000001', 'vehiculo_texto', 'Camión', 'lineas',
    jsonb_build_array(jsonb_build_object('tipo','articulo','articulo_id','aaaaaaaa-6363-0000-0000-000000000001','cantidad',2))));
  select * into q from ventas_cotizaciones where id = v_id;
  assert q.iva = 0 and q.total = q.subtotal and q.subtotal > 0, 'al editarla sigue sin IVA';
  -- Volver a poner el IVA
  perform iva_cotizacion_venta(v_id, false, 'El cliente sí paga IVA');
  select * into q from ventas_cotizaciones where id = v_id;
  assert not q.sin_iva and q.iva_pct = 15 and q.iva = round(q.subtotal * 0.15, 2) and q.total = q.subtotal + q.iva, 'con IVA otra vez';
  -- Enviada: ventas ya no la cambia (solo el maestro)
  perform enviar_cotizacion_venta(v_id);
  begin perform iva_cotizacion_venta(v_id, true, 'Exento'); raise exception 'debió fallar';
  exception when others then assert sqlerrm like '%solo el maestro%', sqlerrm; end;
end $$;
-- El maestro sí la cambia; el técnico no
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select iva_cotizacion_venta(:'cv', true, 'Exportación') ->> 'total' as total_maestro;
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
do $$ begin
  begin perform iva_cotizacion_venta(current_setting('p.cv')::uuid, false, 'Prueba'); raise exception 'debió fallar';
  exception when others then assert sqlerrm like 'Solo Ventas%', sqlerrm; end;
end $$;
reset role; reset request.jwt.claim.sub;
\echo Prueba 063: TODO OK
