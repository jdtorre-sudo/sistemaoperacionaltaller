-- Prepara prueba_054.cjs: un artículo (para que abra el kardex) y 4 días de km de DP151 sin Hunter.
insert into articulos (codigo, nombre, tipo) values ('PRU-054', 'ACEITE DE PRUEBA', 'CONTABLE');
update vehiculos set lectura_actual = 400000, lectura_actual_fecha = now() - interval '3 days' where codigo = 'DP151';
update vehiculos set lectura_actual = 400300, lectura_actual_fecha = now() - interval '2 days' where codigo = 'DP151';
update vehiculos set lectura_actual = 400900, lectura_actual_fecha = now() where codigo = 'DP151';
