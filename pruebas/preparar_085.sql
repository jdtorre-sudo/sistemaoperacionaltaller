-- Prepara prueba_085.cjs: lecturas de km de DP151 que llegan solas (054) y un cambio de aceite registrado sin km.
\i pruebas/preparar_054.sql
insert into cambios_componentes (movil, sistema, fecha, km, nota, origen)
values ('DP151', 'aceite', (now() at time zone 'America/Guayaquil')::date - 2, null, 'cambio de prueba sin km', 'Manual');
