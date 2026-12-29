-- Prueba del 123: compactar la bitácora de carros y choferes sin perder información. Datos inventados.
-- Antes: reiniciar_bd.sh. Este archivo vuelve a ejecutar el 123 en el medio (se puede repetir).
\set ON_ERROR_STOP 1
-- 1. Bitácora «vieja» (formato completo): 5 carros × 3 días × 6 cambios de km, y 2 choferes
insert into bitacora_auditoria (tabla, registro_id, accion, datos_antes, datos_despues, fecha_hora)
select 'vehiculos', v.id, 'modificar',
       to_jsonb(v) || jsonb_build_object('lectura_actual', 100000 + d * 1000 + k * 10, 'sincronizado_en', now()),
       to_jsonb(v) || jsonb_build_object('lectura_actual', 100000 + d * 1000 + k * 10 + 10, 'sincronizado_en', now() + interval '1 minute'),
       now() - make_interval(days => d) + make_interval(mins => k * 7)
from (select * from vehiculos order by codigo limit 5) v, generate_series(0, 2) d, generate_series(1, 6) k;
insert into bitacora_auditoria (tabla, registro_id, accion, datos_antes, datos_despues, fecha_hora)
select 'conductores', c.id, 'modificar', to_jsonb(c) || '{"telefono":"0990000001"}', to_jsonb(c) || '{"telefono":"0990000002"}', now() - make_interval(days => d)
from (select * from conductores order by cedula limit 2) c, generate_series(0, 1) d;
-- y una de otra tabla, que no se toca
insert into bitacora_auditoria (tabla, registro_id, accion, datos_antes, datos_despues) values ('ordenes_trabajo', gen_random_uuid(), 'modificar', '{"a":1,"b":2}', '{"a":1,"b":3}');
-- copia de las filas en formato completo (las que el auditor nuevo ya guarda compactas no entran)
create table _orig as select id, tabla, datos_antes, datos_despues from bitacora_auditoria b where to_jsonb(b) ->> 'compacta' is null;
select pg_size_pretty(sum(pg_column_size(datos_antes) + pg_column_size(datos_despues))) as peso_antes from bitacora_auditoria where tabla in ('vehiculos','conductores') and accion = 'modificar' \gset

\i base_de_datos/123_bitacora_compacta.sql
\echo '--- 2. compactar en tandas pequeñas (como el botón Run varias veces)'
select compactar_bitacora(7);
select compactar_bitacora(7);
select compactar_bitacora(1000);
select compactar_bitacora(1000) like '%Quedan 0.%' as ok2 \gset
\if :ok2 \else \echo 'FALLA: no terminó' \\ select 1/0; \endif
select count(*) = (select count(*) from _orig) as ok3 from bitacora_auditoria b where exists (select 1 from _orig o where o.id = b.id) \gset
\if :ok3 \else \echo 'FALLA: cambió el número de filas' \\ select 1/0; \endif
\echo '--- 3. una foto completa por carro/chofer y día'
select bool_and(n = 1) as ok4 from (select tabla, registro_id, (fecha_hora at time zone 'America/Guayaquil')::date, count(*) filter (where compacta = false) n
  from bitacora_auditoria b where tabla in ('vehiculos','conductores') and accion = 'modificar' and exists (select 1 from _orig o where o.id = b.id) group by 1, 2, 3) x \gset
\if :ok4 \else \echo 'FALLA: no hay exactamente una foto por día' \\ select 1/0; \endif
\echo '--- 4. se reconstruye exacto: foto del día + cambios = la copia completa original'
do $$ declare r record; estado jsonb; dia date; reg uuid; malos int := 0; begin
  for r in select b.*, o.datos_despues as orig from bitacora_auditoria b join _orig o using (id)
           where b.tabla in ('vehiculos','conductores') and b.accion = 'modificar' order by b.tabla, b.registro_id, b.fecha_hora, b.id loop
    if r.compacta = false then estado := r.datos_despues; else estado := estado || r.datos_despues; end if;
    if estado is distinct from r.orig then malos := malos + 1; end if;
    -- el antes de cada fila compactada también cuadra con la copia original
    if (select datos_antes from _orig where id = r.id) @> r.datos_antes is not true then malos := malos + 1; end if;
  end loop;
  if malos > 0 then raise exception 'FALLA: % filas no se reconstruyen igual', malos; end if;
end $$;
\echo '--- 5. otras tablas sin tocar'
select (select datos_despues from bitacora_auditoria where tabla = 'ordenes_trabajo') = '{"a":1,"b":3}' and
       (select compacta from bitacora_auditoria where tabla = 'ordenes_trabajo') is null as ok5 \gset
\if :ok5 \else \echo 'FALLA: tocó otra tabla' \\ select 1/0; \endif
\echo '--- 6. desde ahora un cambio de km guarda solo lo que cambió'
update vehiculos set lectura_actual = lectura_actual + 123 where codigo = (select codigo from vehiculos order by codigo limit 1);
select compacta and datos_despues ? 'lectura_actual' and datos_despues ? 'codigo' and not datos_despues ? 'marca' as ok6
  from bitacora_auditoria where tabla = 'vehiculos' order by creado_en desc limit 1 \gset
\if :ok6 \else \echo 'FALLA: el auditor nuevo no guarda solo lo que cambió' \\ select 1/0; \endif
select pg_size_pretty(sum(pg_column_size(datos_antes) + pg_column_size(datos_despues))) as peso_despues from bitacora_auditoria where tabla in ('vehiculos','conductores') and accion = 'modificar' \gset
\echo 'Peso de la bitácora de carros y choferes: antes' :peso_antes ', después' :peso_despues
drop table _orig;
\echo 'PRUEBA 123 OK'
