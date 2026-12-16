-- Prueba del 070: la misma guía del Syscompsa en varias ventas y el asunto/enlace del correo registrado.
-- Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP 1
set client_min_messages = warning;
insert into articulos (id, codigo, nombre, tipo) values ('aaaaaaaa-7070-0000-0000-000000000001', 'FILTRO70', 'FILTRO 70', 'CONTABLE');
insert into articulos_costos (articulo_id, costo) values ('aaaaaaaa-7070-0000-0000-000000000001', 10);
insert into clientes (id, nombre, tipo) values ('cccccccc-7070-0000-0000-000000000001', 'Cliente Setenta', 'empresa');
set role authenticated;
set request.jwt.claim.sub = '99999999-9999-9999-9999-999999999999';
do $$ declare i int; v uuid; begin
  for i in 1..3 loop
    v := (guardar_cotizacion_venta(jsonb_build_object('cliente_id', 'cccccccc-7070-0000-0000-000000000001', 'vehiculo_texto', 'Camión ' || i, 'lineas',
          jsonb_build_array(jsonb_build_object('tipo','articulo','articulo_id','aaaaaaaa-7070-0000-0000-000000000001','cantidad',1))))->>'id')::uuid;
    perform enviar_cotizacion_venta(v); perform responder_cotizacion_venta(v, true);
  end loop;
end $$;
do $$ declare a uuid; b uuid; c uuid; r jsonb; ok boolean := false; begin
  select id into a from ventas_cotizaciones where vehiculo_texto = 'Camión 1';
  select id into b from ventas_cotizaciones where vehiculo_texto = 'Camión 2';
  select id into c from ventas_cotizaciones where vehiculo_texto = 'Camión 3';
  -- 1. Sin asunto ni enlace del correo no se finaliza
  begin perform finalizar_venta(a, 'GR-70', null, null); exception when others then ok := sqlerrm like '%asunto del correo%'; end;
  assert ok, 'pide el asunto o enlace del correo';
  ok := false; begin perform finalizar_venta(a, 'GR-70', null, '  '); exception when others then ok := true; end;
  assert ok, 'en blanco tampoco';
  -- 2. Primera venta con la guía
  r := finalizar_venta(a, 'GR-70', 'conta@empresa.com', 'Venta V-1 · Cliente Setenta · guía GR-70');
  assert r->>'otras_con_la_guia' is null, 'nadie más tiene esa guía todavía';
  -- 3. La MISMA guía en otra venta: ahora se permite y avisa
  r := finalizar_venta(b, ' gr-70 ', null, 'https://mail.google.com/mail/u/0/#sent/abc123');
  assert r->>'otras_con_la_guia' = (select numero from ventas_cotizaciones where id = a), 'avisa en qué otra venta está: ' || coalesce(r->>'otras_con_la_guia', '(nada)');
  r := finalizar_venta(c, 'GR-70', null, 'Otra venta con la misma guía');
  assert r->>'otras_con_la_guia' like '%, %', 'con dos ventas previas, las nombra a las dos';
  assert (select count(*) from v_ventas_cotizaciones where upper(guia_syscompsa) = 'GR-70' and estado = 'finalizada') = 3, 'tres ventas finalizadas con la misma guía';
  assert (select correo_referencia from v_ventas_cotizaciones where id = b) = 'https://mail.google.com/mail/u/0/#sent/abc123', 'el enlace del correo queda guardado';
  assert (select correo_referencia from v_ventas_cotizaciones where id = a) like 'Venta V-1%', 'el asunto queda guardado';
end $$;
\echo Prueba 070: TODO OK
