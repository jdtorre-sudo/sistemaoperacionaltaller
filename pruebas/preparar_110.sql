-- Prueba 110 (después de preparar_fase6.sql): novedades de asistencia y un nombre largo. Datos inventados.
update tecnicos set nombres = 'Diego Alejandro Vera Montesdeoca' where nombres = 'Diego Vera';
insert into ausencias (tecnico_id, tipo, desde, hasta, dias, motivo, estado, origen)
select id, 'vacaciones', current_date, current_date + 4, 5, 'Vacaciones de prueba', 'aprobado', 'supervisor' from tecnicos where nombres = 'Pedro Zambrano';
insert into asistencia (fecha, tecnico_id, estado, horas_presentes)
select current_date + g, id, case when g < 2 then 'licencia_medica' else 'falta' end, 0
  from tecnicos, generate_series(0, 2) g where nombres = 'Wilson Cedeño';
