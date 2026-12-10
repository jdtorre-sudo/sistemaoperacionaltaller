-- Prueba 060: cambiar el tipo de la OT y líneas libres de ventas. Antes: reiniciar_bd.sh (con 060).
\set ON_ERROR_STOP 1
set role authenticated; set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select abrir_ot(jsonb_build_object('id_local', gen_random_uuid(), 'vehiculo_id', (select id from vehiculos where codigo = 'DC001'), 'lectura', 999999, 'motivo_ingreso', 'correctivo')) ->> 'ot_id' as ot \gset
reset role; reset request.jwt.claim.sub;
select motivo_ingreso as tipo0 from ordenes_trabajo where id = :'ot' \gset

-- ---------- Tipo de OT
set role authenticated; set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';  -- técnico
do $$ begin perform cambiar_tipo_ot((select id from ordenes_trabajo order by numero limit 1), 'siniestro', 'prueba'); raise exception 'debió fallar';
  exception when others then assert sqlerrm like 'Solo el supervisor%', sqlerrm; end $$;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';  -- supervisor
do $$ begin perform cambiar_tipo_ot((select id from ordenes_trabajo order by numero limit 1), 'siniestro', '  '); raise exception 'debió fallar';
  exception when others then assert sqlerrm like 'Escriba el motivo%', sqlerrm; end $$;
do $$ begin perform cambiar_tipo_ot((select id from ordenes_trabajo order by numero limit 1), 'fabricacion', 'x'); raise exception 'debió fallar';
  exception when others then assert sqlerrm like '%fabricación%', sqlerrm; end $$;
select cambiar_tipo_ot(:'ot', 'siniestro', 'Era un golpe, no un correctivo');
reset role; reset request.jwt.claim.sub;
do $$ begin
  assert (select motivo_ingreso from ordenes_trabajo order by numero limit 1) = 'siniestro', 'el supervisor cambió el tipo';
  assert exists (select 1 from historial_estados_ot h where h.orden_trabajo_id = (select id from ordenes_trabajo order by numero limit 1)
                 and h.comentario like 'Tipo cambiado: % → Golpe / siniestro. Motivo: Era un golpe%'), 'queda en el historial con el motivo';
end $$;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';  -- maestro
do $$ begin perform cambiar_tipo_ot((select id from ordenes_trabajo order by numero limit 1), 'siniestro', 'x'); raise exception 'debió fallar';
  exception when others then assert sqlerrm like 'La OT ya es%', sqlerrm; end $$;
select cambiar_tipo_ot(:'ot', :'tipo0', 'Regresa al tipo original');
reset role; reset request.jwt.claim.sub;
-- OT cerrada: no se cambia
update ordenes_trabajo set estado = 'entregado' where id = :'ot';
set role authenticated; set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
do $$ begin perform cambiar_tipo_ot((select id from ordenes_trabajo order by numero limit 1), 'llantas', 'x'); raise exception 'debió fallar';
  exception when others then assert sqlerrm like '%cerrada o anulada%', sqlerrm; end $$;

-- ---------- Líneas libres de ventas
do $$ begin perform guardar_linea_venta_ot(jsonb_build_object('orden_trabajo_id', (select id from ordenes_trabajo order by numero limit 1), 'descripcion', 'Lavado', 'cantidad', 1, 'precio_unitario', 10));
  raise exception 'debió fallar'; exception when others then assert sqlerrm like 'Solo el usuario de ventas%', sqlerrm; end $$;
set request.jwt.claim.sub = '99999999-9999-9999-9999-999999999999';  -- ventas
select guardar_linea_venta_ot(jsonb_build_object('orden_trabajo_id', :'ot', 'descripcion', 'Lavado y engrase de la unidad', 'cantidad', 2, 'precio_unitario', 12.5)) as linea \gset
do $$ begin perform guardar_linea_venta_ot(jsonb_build_object('orden_trabajo_id', (select id from ordenes_trabajo order by numero limit 1), 'descripcion', 'Otra', 'cantidad', 0, 'precio_unitario', 5));
  raise exception 'debió fallar'; exception when others then assert sqlerrm like 'Escriba la cantidad%', sqlerrm; end $$;
do $$ begin assert (select total from ot_lineas_ventas) = 25, 'total = cantidad × precio'; end $$;
do $$ begin insert into ot_lineas_ventas (orden_trabajo_id, descripcion, precio_unitario) values ((select id from ordenes_trabajo limit 1), 'directo', 1); raise exception 'debió fallar';
  exception when insufficient_privilege then null; end $$;
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';  -- el técnico no ve precios
do $$ begin assert (select count(*) from ot_lineas_ventas) = 0, 'el técnico no ve las líneas de ventas'; end $$;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
do $$ begin assert (select count(*) from ot_lineas_ventas) = 1, 'el supervisor sí las ve';
  begin perform anular_linea_venta_ot((select id from ot_lineas_ventas limit 1), 'x'); raise exception 'debió fallar';
  exception when others then assert sqlerrm like 'Solo el usuario de ventas%', sqlerrm; end; end $$;
set request.jwt.claim.sub = '99999999-9999-9999-9999-999999999999';
select anular_linea_venta_ot(:'linea', 'Se cobró en la cotización');
reset role; reset request.jwt.claim.sub;
do $$ begin
  assert (select anulado and anulado_motivo = 'Se cobró en la cotización' and anulado_por is not null from ot_lineas_ventas), 'anulada con motivo, sin borrar';
  begin delete from ot_lineas_ventas; raise exception 'debió fallar'; exception when others then assert sqlerrm not like 'debió fallar', sqlerrm; end;
end $$;
select 'Prueba 060: TODO OK' as resultado;
