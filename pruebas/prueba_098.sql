-- Prueba del 098: los datos rápidos son iguales a los de siempre, y la carga incremental trae lo cambiado.
-- Antes: reiniciar_bd.sh (y todos los scripts hasta el 098). Usa artículos y movimientos inventados.
\set ON_ERROR_STOP 1
insert into articulos (id, nombre, codigo, tipo) values
  ('09809809-0000-0000-0000-000000000001', 'ARTICULO PRUEBA 098 A', 'T098A', 'CONTABLE'),
  ('09809809-0000-0000-0000-000000000002', 'ARTICULO PRUEBA 098 B', 'T098B', 'EXTRACONTABLE');
insert into saldo_inicial (articulo_id, conteo_fisico) values ('09809809-0000-0000-0000-000000000001', 10), ('09809809-0000-0000-0000-000000000002', 4);
alter table movimientos_inventario disable trigger user;
insert into movimientos_inventario (id, fecha, articulo_id, entrada, salida, movil, origen, observacion, creado_en)
select ('09809809-1111-0000-0000-' || lpad(g::text, 12, '0'))::uuid, date '2026-01-01' + (g % 40), case when g % 2 = 0 then '09809809-0000-0000-0000-000000000001'::uuid else '09809809-0000-0000-0000-000000000002'::uuid end,
       case when g % 5 = 0 then 3 else 0 end, case when g % 5 = 0 then 0 else 1 end, 'DP' || (g % 7), 'kardex', 'prueba 098', now() - interval '1 day'
  from generate_series(1, 200) g;
update movimientos_inventario set actualizado_en = null where observacion = 'prueba 098';
alter table movimientos_inventario enable trigger user;

set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
\echo '--- 1. foto_kardex trae lo mismo que la vista de siempre'
with nueva as (
  select x->>0 as id, x->>1 as fecha, (x->>3)::numeric as entrada, (x->>4)::numeric as salida, x->>8 as movil, x->>23 as registro, x->>6 as ot_numero
    from jsonb_array_elements(foto_kardex()->'movs') x),
vieja as (
  select id::text, fecha::text, entrada, salida, movil, registro, ot_numero from v_movimientos_inventario where not anulado)
select ((select count(*) from (select * from nueva except select * from vieja) a) = 0
    and (select count(*) from (select * from vieja except select * from nueva) b) = 0) as iguales \gset
\if :iguales
\else
  \echo 'FALLA: foto_kardex no coincide con v_movimientos_inventario'
  select 1/0;
\endif

\echo '--- 2. la búsqueda da los mismos saldos que la vista de siempre'
with nueva as (select x->>'id' as id, (x->>'saldo_articulo')::numeric as sa, (x->>'saldo_despues')::numeric as sd
                 from jsonb_array_elements(buscar_movimientos(jsonb_build_object('q', 'T098'), 1000)->'filas') x),
vieja as (select id::text, saldo_articulo as sa, saldo_despues as sd from v_movimientos_inventario where codigo like 'T098%')
select (select count(*) from nueva) = 200 and not exists (select * from nueva except select * from vieja) as saldos_iguales \gset
\if :saldos_iguales
\else
  \echo 'FALLA: los saldos de la búsqueda no coinciden'
  select 1/0;
\endif
select (buscar_movimientos(jsonb_build_object('q', 'T098'), 5)->>'total')::int = 200 as total_ok;

\echo '--- 3. carga incremental: nuevo, editado y anulado'
select now() as marca \gset
reset role;
select pg_sleep(0.05);
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
insert into movimientos_inventario (fecha, articulo_id, entrada, salida, origen, observacion)
values (date '2026-02-20', '09809809-0000-0000-0000-000000000001', 7, 0, 'manual', 'nuevo 098');
update movimientos_inventario set observacion = 'editado 098' where id = '09809809-1111-0000-0000-000000000010';
update movimientos_inventario set anulado = true, anulado_motivo = 'prueba 098' where id = '09809809-1111-0000-0000-000000000011';
select count(*) filter (where x->>22 = 'nuevo 098') = 1 and count(*) filter (where x->>22 = 'editado 098') = 1
   and count(*) filter (where x->>0 = '09809809-1111-0000-0000-000000000011' and (x->>26)::boolean) = 1
   and count(*) filter (where x->>22 = 'prueba 098' and not (x->>26)::boolean) = 0 as incremental_ok
  from jsonb_array_elements(foto_kardex(:'marca'::timestamptz)->'movs') x \gset
\if :incremental_ok
\else
  \echo 'FALLA: la carga incremental no trajo lo cambiado'
  select 1/0;
\endif
\echo '--- 4. las listas de Movimientos siguen saliendo'
select jsonb_array_length(opciones_inventario()->'moviles') > 0 as listas_ok;
reset role;
\echo '--- 5. las reglas de seguridad quedaron optimizadas'
select count(*) = 0 as reglas_ok from pg_policy pol join pg_class c on c.oid = pol.polrelid join pg_namespace s on s.oid = c.relnamespace
 where s.nspname = 'public' and coalesce(pg_get_expr(polqual, polrelid), '') || coalesce(pg_get_expr(polwithcheck, polrelid), '') ~ '(?<!SELECT )\m(rol_actual|tiene_permiso|usuario_actual|es_jefe)\(\)';
select 'PRUEBA 098 OK' as resultado;
