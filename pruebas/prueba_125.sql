-- Prueba del 125 (km de Hunter automático) con respuestas inventadas de Hunter.
-- Antes: reiniciar_bd.sh (instala hasta el último script).
\set ON_ERROR_STOP 1
-- Ayer: DC001 terminó en 191.000 km
select hunter_recibir(jsonb_build_object('activos', jsonb_build_array(
  jsonb_build_object('Alias', 'DC001--GSA4512', 'Odometro', 191000000, 'FechaHora', to_char((now() - interval '1 day') at time zone 'UTC', 'YYYY-MM-DD HH24:MI:SS.0')))));
-- Hoy, primera pasada: DC001 por nombre en Hunter, DC003 solo por placa, DC007 por chasis, uno que no existe
select hunter_recibir(jsonb_build_object('activos', jsonb_build_array(
  jsonb_build_object('Alias', 'DC001--GSA4512', 'Odometro', 191150000, 'FechaHora', to_char(now() at time zone 'UTC', 'YYYY-MM-DD HH24:MI:SS.0')),
  jsonb_build_object('Alias', 'CAMION X (GSA-4410)', 'Odometro', 80000000, 'FechaHora', to_char(now() at time zone 'UTC', 'YYYY-MM-DD HH24:MI:SS.0')),
  jsonb_build_object('Alias', 'SIN NOMBRE', 'Chasis', '1XKDD49X8JJ456789', 'Odometro', 50000000, 'FechaHora', to_char(now() at time zone 'UTC', 'YYYY-MM-DD HH24:MI:SS.0')),
  jsonb_build_object('Alias', 'ZZZ-NOEXISTE', 'Odometro', 1000000)))) as r1 \gset
\echo :r1
select :'r1'::jsonb = '{"activos": 4, "reconocidas": 3, "no_reconocidas": 1}' as ok1 \gset
\if :ok1 \else \echo 'FALLA: no reconoció los carros por nombre, placa y chasis' \\ select 1/0; \endif
-- Hoy, segunda pasada: DC001 avanzó a 191.230; DC003 a 80.040
select hunter_recibir(jsonb_build_object('activos', jsonb_build_array(
  jsonb_build_object('Alias', 'DC001--GSA4512', 'Odometro', 191230000, 'FechaHora', to_char(now() at time zone 'UTC', 'YYYY-MM-DD HH24:MI:SS.0')),
  jsonb_build_object('Alias', 'CAMION X (GSA-4410)', 'Odometro', 80040000, 'FechaHora', to_char(now() at time zone 'UTC', 'YYYY-MM-DD HH24:MI:SS.0')))));
\echo '--- recorrido de hoy en el Registro de componentes'
select km from recorrido_hunter where fecha = (now() at time zone 'America/Guayaquil')::date \gset
\echo :km
select (:'km'::jsonb ->> clave_movil('DC001'))::numeric = 230 as ok2 \gset
\if :ok2 \else \echo 'FALLA: DC001 debía recorrer hoy 230 km (191.230 − 191.000 de ayer)' \\ select 1/0; \endif
select (:'km'::jsonb ->> clave_movil('DC003'))::numeric = 40 as ok3 \gset
\if :ok3 \else \echo 'FALLA: DC003 (sin lectura de ayer) debía recorrer 40 km desde la primera lectura de hoy' \\ select 1/0; \endif
select not (:'km'::jsonb ? clave_movil('DC007')) as ok4 \gset
\if :ok4 \else \echo 'FALLA: DC007 con 0 km no debía aparecer' \\ select 1/0; \endif
\echo '--- estado y no reconocidos'
select reconocidas = 2 and ultimo_ok is not null as ok5 from hunter_nube \gset
\if :ok5 \else \echo 'FALLA: estado de la conexión' \\ select 1/0; \endif
\echo '--- no cambia el km del sistema de flota ni crea carros'
select (select lectura_actual from vehiculos where codigo = 'DC001') <> 191230 and (select count(*) from vehiculos where codigo ilike 'ZZZ%') = 0 as ok6 \gset
\if :ok6 \else \echo 'FALLA: tocó el km de flota o creó un carro' \\ select 1/0; \endif
\echo '--- nada a la bitácora'
select count(*) = 0 as ok7 from bitacora_auditoria where tabla in ('hunter_odometro', 'recorrido_hunter') and fecha_hora > now() - interval '5 minutes' \gset
\if :ok7 \else \echo 'FALLA: llenó la bitácora' \\ select 1/0; \endif
\echo '--- cuándo toca consultar'
update hunter_nube set ultimo_intento = now() - interval '2 hours', pedido_en = null;
select case when extract(hour from now() at time zone 'America/Guayaquil') between 6 and 22 then hunter_debe() else true end and not hunter_debe() as ok8 \gset
\if :ok8 \else \echo 'FALLA: debía tocar una vez y no repetir enseguida' \\ select 1/0; \endif
update hunter_nube set ultimo_intento = now() - interval '5 minutes', pedido_en = now();
select hunter_debe() as ok9 \gset
\if :ok9 \else \echo 'FALLA: «Actualizar ahora» debía consultar enseguida' \\ select 1/0; \endif
\echo 'PRUEBA 125 OK'
