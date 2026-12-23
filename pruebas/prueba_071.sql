-- Prueba del 071: en Movimientos cada fila trae el saldo que quedó después de ese movimiento.
-- Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP 1
set client_min_messages = warning;
insert into articulos (id, codigo, nombre, tipo) values ('aaaaaaaa-7171-0000-0000-000000000001', 'ECT-71', 'CIGARRILLERA 24V', 'CONTABLE');
insert into saldo_inicial (articulo_id, conteo_fisico) values ('aaaaaaaa-7171-0000-0000-000000000001', 5);
insert into movimientos_inventario (fecha, articulo_id, entrada, salida, origen, observacion) values
  ('2026-10-22', 'aaaaaaaa-7171-0000-0000-000000000001', 4, 0, 'manual', 'compra'),
  ('2026-10-30', 'aaaaaaaa-7171-0000-0000-000000000001', 0, 1, 'manual', 'DP2024'),
  ('2026-10-31', 'aaaaaaaa-7171-0000-0000-000000000001', 0, 1, 'manual', 'DP035'),
  ('2026-11-04', 'aaaaaaaa-7171-0000-0000-000000000001', 0, 1, 'manual', 'DP043'),
  ('2026-11-05', 'aaaaaaaa-7171-0000-0000-000000000001', 0, 3, 'manual', 'anulada');
update movimientos_inventario set anulado = true, anulado_motivo = 'prueba' where observacion = 'anulada';
insert into movimientos_inventario (fecha, articulo_id, entrada, salida, origen, observacion) values
  ('2026-12-16', 'aaaaaaaa-7171-0000-0000-000000000001', 0, 1, 'manual', 'DP061');
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
do $$ begin
  assert (select string_agg(observacion || '=' || coalesce(saldo_despues::text, 'x'), ' ' order by fecha)
            from v_movimientos_inventario where codigo = 'ECT-71')
         = 'compra=9.000 DP2024=8.000 DP035=7.000 DP043=6.000 anulada=x DP061=5.000',
         'saldo corrido: ' || (select string_agg(observacion || '=' || coalesce(saldo_despues::text, 'x'), ' ' order by fecha) from v_movimientos_inventario where codigo = 'ECT-71');
  assert (select bool_and(saldo_articulo = 5) from v_movimientos_inventario where codigo = 'ECT-71'), 'el saldo de hoy sigue siendo 5 en todas';
  assert (select saldo from v_saldos_articulo where codigo = 'ECT-71') = 5, 'igual que Saldo actual';
end $$;
\echo Prueba 071: TODO OK
