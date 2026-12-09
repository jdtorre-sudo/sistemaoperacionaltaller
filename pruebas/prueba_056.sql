-- Prueba del 056: sincronizar la flota desde la PC de la oficina con su clave. Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP 1
\set flota `cat pruebas/flota_api_prueba.json`
-- El supervisor no genera claves; el maestro sí
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
do $$ begin
  begin perform generar_clave_flota_pc(); raise exception 'debió fallar';
  exception when others then assert sqlerrm like 'Solo el maestro%', sqlerrm; end;
end $$;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select generar_clave_flota_pc() as clave1 \gset
select generar_clave_flota_pc() as clave2 \gset
do $$ begin assert (estado_clave_flota_pc()->>'usos')::int = 0, 'el maestro ve el estado de la clave'; end $$;
-- Desde la app nadie puede llamar la sincronización de la PC ni leer las claves
\set ON_ERROR_STOP 0
select sincronizar_flota_pc(:'flota'::jsonb, :'clave2');
select count(*) from flota_claves_pc;
\set ON_ERROR_STOP 1
reset role; reset request.jwt.claim.sub;
-- Lo que hace /api/flota (clave de servicio)
set role service_role;
do $$ begin
  begin perform sincronizar_flota_pc('{"status":"ok","unidades":[]}'::jsonb, 'mala'); raise exception 'debió fallar';
  exception when others then assert sqlerrm like 'Clave de la PC no válida%', sqlerrm; end;
end $$;
\set ON_ERROR_STOP 0
select sincronizar_flota_pc(:'flota'::jsonb, :'clave1');
\set ON_ERROR_STOP 1
select sincronizar_flota_pc(:'flota'::jsonb, :'clave2') ->> 'total' as total;
reset role;
do $$ begin
  assert (select count(*) from flota_sincronizaciones) = 1, 'solo sincroniza con la clave vigente (la anterior ya no sirve)';
  assert (select origen from flota_sincronizaciones) = 'pc', 'la bitácora dice que vino de la PC';
  assert (select lectura_actual from vehiculos where codigo = 'DP176') = 999999, 'el km llega';
  assert (select usos from flota_claves_pc where activa) = 1 and (select count(*) from flota_claves_pc) = 2, 'cuenta el uso; la clave anterior queda desactivada, no borrada';
end $$;
\echo 'Prueba 056 (flota desde la PC): TODO OK'
