-- Prueba del 042: personal de apoyo en la lista del personal, tope de bloques sin novedad, acta de entrega flexible y chat.
-- Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP 1
-- Desde el 089 el bloque por defecto es de 10 minutos; esta prueba revisa la lógica con bloques de 30.
update configuracion set valor = '30' where clave = 'minutos_bloque_trabajo';
do $$ begin
  assert (select tipo_personal from tecnicos t join usuarios u on u.id = t.usuario_id where u.correo = 'compras@taller.local') = 'administrativo', 'compras queda como personal de apoyo';
  assert (select count(*) from tecnicos t join usuarios u on u.id = t.usuario_id where u.rol = 'proveedor') = 0, 'el proveedor no';
  assert (select count(*) from usuarios u where u.activo and u.rol not in ('proveedor','tecnico','lider_taller') and not exists (select 1 from tecnicos t where t.usuario_id = u.id)) = 0, 'todo el personal de apoyo tiene su ficha';
  assert (select count(*) from tecnicos t join usuarios u on u.id = t.usuario_id where u.correo = 'tecnico@taller.local') = 1, 'el técnico no se duplica (se maneja en Maestros → Técnicos)';
end $$;
-- Un usuario nuevo de bodega aparece solo en el personal
insert into auth.users (id, email, raw_user_meta_data) values ('42424242-0000-0000-0000-000000000001', 'bodega2@taller.local', '{"nombre_completo":"Bodeguero Dos"}');
update usuarios set rol = 'bodega', activo = true where id = '42424242-0000-0000-0000-000000000001';
do $$ begin assert (select tipo_personal || '|' || cargo from tecnicos where usuario_id = '42424242-0000-0000-0000-000000000001') = 'administrativo|Bodega', 'el nuevo de bodega entra al personal'; end $$;
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
do $$ begin
  assert not exists (select 1 from utilizacion_personal(current_date - 7, current_date) u join tecnicos t on t.id = u.tecnico_id where t.tipo_personal = 'administrativo'), 'el indicador de tiempo estándar es solo de técnicos';
end $$;

-- 3. Tope: tempario 2:00, registra 6 bloques (3:00) sin novedad → se reconoce 2:00; con imprevisto aprobado → 3:00
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select abrir_ot(jsonb_build_object('id_local','42420000-0000-0000-0000-000000000001','vehiculo_id',(select id from vehiculos where codigo='DP176'),'lectura',99999,'motivo_ingreso','correctivo',
  'solicitudes','[{"descripcion":"Caja","taller_sugerido":"mecanica"}]'::jsonb))->>'ot_numero';
\set ot '(select id from ordenes_trabajo where id_local=''42420000-0000-0000-0000-000000000001'')'
select guardar_trabajo(jsonb_build_object('orden_trabajo_id', :ot, 'intervencion_id', (select i.id from intervenciones i join sistemas s on s.id = i.sistema_id where s.taller = 'mecanica' and i.horas_estandar = 2 limit 1),
  'cantidad', 0, 'origen', 'chofer', 'solicitud_id', (select id from ot_solicitudes limit 1),
  'tecnicos', jsonb_build_array(jsonb_build_object('tecnico_id', (select id from tecnicos where codigo = 'M01')))))->>'id';
update ot_trabajos set cantidad = 3 where orden_trabajo_id = :ot;
do $$ begin assert (select horas_estandar || '|' || excede_sin_novedad from ot_trabajos) = '1.50|false', 'en 1:30 (menos que el estándar): se reconoce 1:30'; end $$;
update ot_trabajos set cantidad = 6 where orden_trabajo_id = :ot;
do $$ begin
  assert (select horas_registradas || '|' || horas_estandar || '|' || excede_sin_novedad from ot_trabajos) = '3.00|2.00|true', 'pasa del estándar sin novedad: se reconoce solo 2:00';
  assert (select horas from ot_trabajo_tecnicos) = 2, 'el técnico produce 2:00';
end $$;
insert into ot_imprevistos (orden_trabajo_id, trabajo_id, tecnico_id, motivo, minutos, estado) values (:ot, (select id from ot_trabajos), (select id from tecnicos where codigo = 'M01'), 'Pernos trabados', 60, 'aprobado');
do $$ begin assert (select horas_estandar || '|' || excede_sin_novedad from ot_trabajos) = '3.00|false', 'con la novedad aprobada se reconoce el tiempo real (3:00)'; end $$;

-- 6. Acta de entrega con solo checklist y firma; pasa a control de calidad
do $$ declare ok boolean := false; begin
  begin perform registrar_acta_entrega(jsonb_build_object('orden_trabajo_id', (select id from ordenes_trabajo where id_local='42420000-0000-0000-0000-000000000001'), 'checklist', '[{"item":"Llantas","ok":true}]'::jsonb)); exception when others then ok := true; end;
  assert ok, 'sin firma no se guarda';
  perform registrar_acta_entrega(jsonb_build_object('orden_trabajo_id', (select id from ordenes_trabajo where id_local='42420000-0000-0000-0000-000000000001'),
            'checklist', '[{"item":"Llantas","ok":true}]'::jsonb, 'firma_entrega', 'data:image/png;base64,AAAA'));
  assert (select estado from ordenes_trabajo where id_local='42420000-0000-0000-0000-000000000001') = 'control_calidad', 'con el acta pasa a control de calidad';
  assert (select recibe_nombre is null and km_salida is null from ot_actas_entrega where not anulado), 'sin chofer ni km';
end $$;

-- 4. Chat
set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';
select chat_enviar('general', 'Buenos días a todos') is not null;
select chat_enviar(_canal_dm('44444444-4444-4444-4444-444444444444', '33333333-3333-3333-3333-333333333333'), 'Luis, ¿llegaron los filtros?') is not null;
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
do $$ declare c jsonb := chat_conversaciones(); begin
  assert (select (x->>'sin_leer')::int from jsonb_array_elements(c) x where x->>'canal' = 'general') = 1, 'bodega tiene 1 sin leer en General';
  assert (select (x->>'sin_leer')::int from jsonb_array_elements(c) x where x->>'nombre' = 'Ana Compras') = 1, 'y 1 de Ana';
  assert (select count(*) from v_chat_mensajes) = 2, 'bodega ve los dos mensajes';
  perform chat_marcar_leido('general');
  assert (select (x->>'sin_leer')::int from jsonb_array_elements(chat_conversaciones()) x where x->>'canal' = 'general') = 0, 'marcado como leído';
end $$;
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
do $$ declare ok boolean := false; begin
  assert (select count(*) from v_chat_mensajes) = 1, 'el técnico ve General pero no la conversación privada de otros';
  begin perform chat_enviar(_canal_dm('44444444-4444-4444-4444-444444444444', '33333333-3333-3333-3333-333333333333'), 'hola'); exception when others then ok := true; end;
  assert ok, 'no escribe en conversaciones ajenas';
end $$;
set request.jwt.claim.sub = '66666666-6666-6666-6666-666666666666';
do $$ declare ok boolean := false; begin
  -- (Desde el 043 el proveedor conversa solo con compras, gerente y maestro: ver prueba_043.sql)
  assert not exists (select 1 from jsonb_array_elements(chat_conversaciones()) x where x->>'canal' = 'general') and (select count(*) from v_chat_mensajes) = 0, 'el proveedor no tiene General ni ve conversaciones del personal';
  begin perform chat_enviar('general', 'hola'); exception when others then ok := true; end;
  assert ok, 'ni escribe en General';
end $$;
reset role;
select 'PRUEBA 042 OK';
