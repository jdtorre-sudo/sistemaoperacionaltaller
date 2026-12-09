-- Prueba del 058: botón "Sincronizar ahora" (pedido que la PC atiende). Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP 1
\set flota `cat pruebas/flota_api_prueba.json`
\i base_de_datos/058_flota_sincronizar_ahora.sql
select generar_clave_flota_pc() as clave \gset
-- Sin pedido: la PC pregunta y no tiene que sincronizar; queda la hora de su consulta
set role service_role;
select consulta_flota_pc(:'clave') ->> 'sincronizar' as s0 \gset
reset role;
do $$ begin assert (select ultima_consulta is not null from flota_claves_pc where activa), 'se anota que la PC preguntó'; end $$;
\if :s0
  \echo 'FALLA: no debía haber pedido'
  select 1/0;
\endif
-- Clave mala: rechazada
set role service_role;
do $$ begin
  begin perform consulta_flota_pc('mala'); raise exception 'debió fallar';
  exception when others then assert sqlerrm like 'Clave de la PC no válida%', sqlerrm; end;
end $$;
reset role;
-- Un supervisor pide sincronizar (dos veces: queda un solo pedido)
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select pedir_sincronizacion_flota() ->> 'pedido_pendiente' as p1;
select pedir_sincronizacion_flota();
do $$ begin assert (estado_sincronizacion_pc()->>'pedido_pendiente')::boolean, 'la pantalla ve el pedido'; end $$;
-- La app no puede leer los pedidos ni hacerse pasar por la PC
do $$ begin
  begin perform count(*) from flota_pedidos_sincronizar; raise exception 'debió fallar';
  exception when insufficient_privilege then null; end;
  begin perform consulta_flota_pc('x'); raise exception 'debió fallar';
  exception when insufficient_privilege then null; end;
  begin perform sincronizar_flota_pc('{}'::jsonb, 'x'); raise exception 'debió fallar';
  exception when insufficient_privilege then null; end;
end $$;
reset role; reset request.jwt.claim.sub;
do $$ begin assert (select count(*) from flota_pedidos_sincronizar) = 1, 'un solo pedido aunque se toque dos veces'; end $$;
set role service_role;
select consulta_flota_pc(:'clave') ->> 'sincronizar' as s1 \gset
\if :s1
\else
  \echo 'FALLA: la PC debía ver el pedido'
  select 1/0;
\endif
select sincronizar_flota_pc(:'flota'::jsonb, :'clave') ->> 'total' as total;
select consulta_flota_pc(:'clave') ->> 'sincronizar' as s2 \gset
reset role;
\if :s2
  \echo 'FALLA: el pedido debía quedar atendido'
  select 1/0;
\endif
do $$ begin
  assert (select count(*) from flota_pedidos_sincronizar where atendido_en is not null) = 1, 'el pedido queda atendido (no se borra)';
  -- Un pedido viejo (más de 15 min) ya no hace sincronizar
  insert into flota_pedidos_sincronizar (pedido_en) values (now() - interval '20 minutes');
end $$;
set role service_role;
select consulta_flota_pc(:'clave') ->> 'sincronizar' as s3 \gset
reset role;
\if :s3
  \echo 'FALLA: un pedido de hace 20 minutos no cuenta'
  select 1/0;
\endif
\echo 'Prueba 058 (Sincronizar ahora): TODO OK'
