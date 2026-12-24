-- Prueba de la Fase 11: líder de taller, bodega de soldadura, horas extras y nómina. Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP 1
insert into articulos (id, codigo, nombre, tipo) values ('aaaaaaaa-1111-0000-0000-000000000001', 'ELE01', 'ELECTRODO 6011', 'CONTABLE');
insert into articulos_costos (articulo_id, costo) values ('aaaaaaaa-1111-0000-0000-000000000001', 3);
insert into movimientos_inventario (fecha, articulo_id, entrada, salida, origen) values (current_date - 3, 'aaaaaaaa-1111-0000-0000-000000000001', 10, 0, 'manual');
set role authenticated;

-- ===== 1. Líder de taller (soldadura)
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select abrir_ot(jsonb_build_object('id_local','11111111-0000-0000-0000-00000000f011','vehiculo_id',(select id from vehiculos where codigo='DP176'),'lectura',99500,'motivo_ingreso','correctivo'))->>'ot_numero';
\set ot '(select id from ordenes_trabajo where id_local=''11111111-0000-0000-0000-00000000f011'')'
set request.jwt.claim.sub = '77777777-7777-7777-7777-777777777777';
do $$ declare ok boolean := false; begin
  begin perform abrir_ot(jsonb_build_object('id_local',gen_random_uuid(),'vehiculo_id',(select id from vehiculos where codigo='DP1034'),'lectura',1,'motivo_ingreso','correctivo')); exception when others then ok := true; end;
  assert ok, 'el líder no abre OT';
  ok := false;
  begin perform guardar_trabajo(jsonb_build_object('orden_trabajo_id',(select id from ordenes_trabajo where id_local='11111111-0000-0000-0000-00000000f011'),
    'intervencion_id',(select i.id from intervenciones i join sistemas s on s.id=i.sistema_id where s.taller='mecanica' and i.activo order by i.horas_estandar desc limit 1),'origen','preventivo','tecnicos',jsonb_build_array(jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='M01')))));
  exception when others then ok := true; end;
  assert ok, 'el líder de soldadura no registra trabajos de mecánica';
end $$;
select guardar_trabajo(jsonb_build_object('orden_trabajo_id',:ot,
  'intervencion_id',(select i.id from intervenciones i join sistemas s on s.id=i.sistema_id where s.nombre='Tanque de lixiviados' and i.nombre='Reparación de válvula'),
  'origen','preventivo','tecnicos',jsonb_build_array(jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='S01')))))->>'horas_estandar' as trabajo_lider;
insert into ot_imprevistos (orden_trabajo_id, trabajo_id, tecnico_id, motivo, minutos)
values (:ot, (select id from ot_trabajos where orden_trabajo_id = :ot and taller = 'soldadura'), (select id from tecnicos where codigo='S01'), 'Falta de material', 30);
do $$ declare ok boolean := false; begin
  begin update ot_imprevistos set estado = 'aprobado' where motivo = 'Falta de material'; exception when others then ok := true; end;
  assert ok, 'el líder no aprueba imprevistos';
  ok := false;
  begin perform cambiar_estado_ot((select id from ordenes_trabajo where id_local='11111111-0000-0000-0000-00000000f011'), 'en_proceso'); exception when others then ok := true; end;
  assert ok, 'el líder no cambia el estado de la OT';
  assert (select count(*) from tecnicos_nomina) = 0 and (select count(*) from nominas) = 0, 'el líder no ve la nómina';
end $$;

-- ===== 2. Bodega de soldadura
set request.jwt.claim.sub = '77777777-7777-7777-7777-777777777777';
do $$ declare ok boolean := false; begin
  begin perform transferir_a_soldadura('{"articulo_id":"aaaaaaaa-1111-0000-0000-000000000001","cantidad":4}'); exception when others then ok := true; end;
  assert ok, 'la transferencia la hace bodega principal, no el líder';
end $$;
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
do $$ declare ok boolean := false; begin
  begin perform transferir_a_soldadura('{"articulo_id":"aaaaaaaa-1111-0000-0000-000000000001","cantidad":11}'); exception when others then ok := true; end;
  assert ok, 'no se transfiere más de lo que hay';
end $$;
select transferir_a_soldadura('{"articulo_id":"aaaaaaaa-1111-0000-0000-000000000001","cantidad":4}')->>'saldo_principal' as queda_6;
do $$ begin assert (select saldo from v_saldos_articulo where id = 'aaaaaaaa-1111-0000-0000-000000000001') = 6, 'salió del kardex principal'; end $$;
-- Desde el 101 la bodega de soldadura tiene kardex propio: despachar_soldadura y devolver_soldadura_a_matriz
\set sart '(select id from soldadura_articulos where articulo_matriz_id = ''aaaaaaaa-1111-0000-0000-000000000001'')'
set request.jwt.claim.sub = '77777777-7777-7777-7777-777777777777';
select despachar_soldadura(jsonb_build_object('articulo_id',:sart,'cantidad',1,'orden_trabajo_id',:ot,
  'trabajo_id',(select id from ot_trabajos where orden_trabajo_id = :ot and taller = 'soldadura'),'tecnico_id',(select id from tecnicos where codigo='S01')))->>'saldo' as queda_3;
select despachar_soldadura(jsonb_build_object('articulo_id',:sart,'cantidad',1,'observacion','Uso general del taller'))->>'saldo' as queda_2;
do $$ declare ok boolean := false; begin
  begin perform despachar_soldadura(jsonb_build_object('articulo_id',(select id from soldadura_articulos where articulo_matriz_id = 'aaaaaaaa-1111-0000-0000-000000000001'),'cantidad',5)); exception when others then ok := true; end;
  assert ok, 'no se usa más de lo que hay en soldadura';
end $$;
select devolver_soldadura_a_matriz(jsonb_build_object('articulo_id',:sart,'cantidad',1))->>'saldo' as queda_1;
do $$ begin
  assert (select saldo from v_soldadura_saldos where articulo_matriz_id = 'aaaaaaaa-1111-0000-0000-000000000001') = 1, 'saldo de soldadura 4 − 1 − 1 − 1 = 1';
  assert (select count(*) from v_soldadura_movimientos) = 4, 'el líder ve sus movimientos';
end $$;
reset role;
do $$ begin assert (select sum(entrada) - sum(salida) from movimientos_inventario where articulo_id = 'aaaaaaaa-1111-0000-0000-000000000001' and not anulado) = 7, 'la devolución volvió al kardex: 7'; end $$;
set role authenticated;
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
do $$ begin assert (select count(*) from v_soldadura_saldos) = 0 and (select count(*) from v_soldadura_movimientos where orden_trabajo_id is null) = 0, 'el técnico no ve la bodega de soldadura'; end $$;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
do $$ begin
  assert (select repuestos_soldadura from v_ot_costos where orden_trabajo_id = (select id from ordenes_trabajo where id_local='11111111-0000-0000-0000-00000000f011')) = 3,
    'el electrodo usado en la OT (1 × $3) suma al costo de la OT';
end $$;

-- ===== 3. Horas extras
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select guardar_asistencia(current_date - 1, jsonb_build_array(
  jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='M01'),'estado','presente','turno_id',(select id from turnos where nombre='Lunes a viernes'),'hora_entrada','09:00','hora_salida','20:10'))) as filas;
do $$ begin
  assert (select horas from sugerir_horas_extras(current_date - 7, current_date) where codigo = 'M01') = 2, 'sugiere 2 h (salió 20:10, el turno termina 18:00)';
end $$;
do $$ declare ok boolean := false; begin
  begin perform registrar_horas_extras(jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='M01'),'fecha',current_date - 1,'horas',2,'motivo','x','recargo',100)); exception when others then ok := true; end;
  assert ok, 'solo el maestro cambia el recargo';
end $$;
select registrar_horas_extras(jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='M01'),'fecha',current_date - 1,'horas',2,'motivo','Terminar embrague DP176')) is not null;
select registrar_horas_extras(jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='M02'),'fecha',current_date - 1,'horas',1,'motivo','Rescate')) is not null;
do $$ declare ok boolean := false; begin
  assert (select recargo from horas_extras where horas = 2) = 50, 'por defecto al 50 %';
  begin perform validar_horas_extras(array(select id from horas_extras), true); exception when others then ok := true; end;
  assert ok, 'el supervisor no valida horas extras';
end $$;

-- ===== 4. Nómina
-- Trabajo de mecánica terminado para M01: 8 h presentes
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select guardar_trabajo(jsonb_build_object('orden_trabajo_id',:ot,'intervencion_id',(select i.id from intervenciones i join sistemas s on s.id=i.sistema_id where s.taller='mecanica' and i.activo order by i.horas_estandar desc limit 1),'origen','preventivo',
  'tecnicos',jsonb_build_array(jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='M01'))))) is not null;
update ot_trabajos set estado = 'terminado' where orden_trabajo_id = :ot and taller = 'mecanica';
do $$ declare ok boolean := false; begin
  begin perform generar_nomina(current_date - 10, current_date); exception when others then ok := true; end;
  assert ok, 'el supervisor no genera la nómina';
end $$;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select validar_horas_extras(array(select id from horas_extras where horas = 2), true);
select guardar_esquema_nomina(jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='M01'),'sueldo_base',600,'bono_piso0',105,'bono_piso1',100,'bono_piso2',170,'incentivo_noche',0));
select guardar_esquema_nomina(jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='M02'),'sueldo_base',500,'bono_piso0',105,'bono_piso1',100,'bono_piso2',170,'aplica_bono',false));
select generar_nomina(current_date - 10, current_date) is not null;
\set nom '(select id from nominas where not anulado)'
select codigo, horas_presentes, horas_estandar, indicador, piso_calculado, variable, horas_extras_50, valor_horas_extras, total from nomina_lineas where nomina_id = :nom and codigo in ('M01','M02') order by 1;
do $$ declare l nomina_lineas; n nominas; begin
  select * into n from nominas where not anulado;
  select * into l from nomina_lineas where nomina_id = n.id and codigo = 'M01';
  assert l.horas_presentes > 0, 'tiene horas presentes';
  assert l.piso_calculado = _piso(l.indicador, n, true), 'piso según el indicador';
  assert l.valor_hora = 2.5 and l.horas_extras_50 = 2 and l.valor_horas_extras = 7.5, 'HX: 600 / 30 / 8 = 2,50 × 2 h × 1,5 = 7,50';
  assert l.total = 600 + l.variable + 7.5, 'total = base + variable + HX';
  assert (select piso_calculado from nomina_lineas where nomina_id = n.id and codigo = 'M02') = 'NO APLICA', 'M02 no aplica bono';
  assert (select horas_extras_50 from nomina_lineas where nomina_id = n.id and codigo = 'M02') = 0, 'las HX sin validar no entran';
end $$;
-- El maestro marca PISO 1 a mano (con motivo) y agrega incentivo
select editar_linea_nomina((select id from nomina_lineas where codigo='M01' and nomina_id = :nom), '{"piso_manual":"PISO 1","piso_motivo":"Revisión del jefe","incentivo_noche":50}');
do $$ begin
  assert (select variable from nomina_lineas where codigo = 'M01') = 205, 'PISO 1 = 105 + 100';
  assert (select total from nomina_lineas where codigo = 'M01') = 600 + 205 + 7.5 + 50, 'total con incentivo';
  assert (resumen_nomina((select id from nominas where not anulado))->>'costo_hora_hombre') is not null, 'calcula el costo de la hora hombre';
end $$;
do $$ declare ok boolean := false; begin
  begin perform cerrar_nomina((select id from nominas where not anulado)); exception when others then ok := true; end;
  assert ok, 'no se cierra con horas extras sin validar';
end $$;
select validar_horas_extras(array(select id from horas_extras where horas = 1), false, 'No autorizado');
select cerrar_nomina((select id from nominas where not anulado));
do $$ declare ok boolean := false; begin
  begin perform editar_linea_nomina((select id from nomina_lineas where codigo='M01'), '{"ajuste":10,"ajuste_motivo":"x"}'); exception when others then ok := true; end;
  assert ok, 'la nómina cerrada no se edita';
end $$;
reset role;
select 'PRUEBA FASE 11 OK';
