-- Datos de VOLUMEN inventados para medir rapidez (no van a Supabase): ~1 año de operación.
set session_replication_role = replica;  -- sin reglas para cargar rápido
insert into conductores (cedula, nombres, apellidos)
  select lpad((900000000+g)::text,10,'0'), 'Chofer'||g, 'Volumen'||g from generate_series(1,250) g;
insert into vehiculos (codigo, tipo_vehiculo_id, placa, propiedad, estado, conductor_asignado_id)
  select 'V'||lpad(g::text,4,'0'), (select id from tipos_vehiculo limit 1), 'VOL-'||g, 'propio', 'activo',
         (select id from conductores where cedula = lpad((900000000+g)::text,10,'0'))
  from generate_series(1,250) g;
insert into ordenes_trabajo (numero, motivo_ingreso, vehiculo_id, formato, estado, fecha_apertura, lectura)
  select 'OTV'||g, 'correctivo', (select id from vehiculos where codigo = 'V'||lpad((1+g%250)::text,4,'0') limit 1), 'segmentos',
         case when g > 9800 then 'en_reparacion' else 'entregado' end, now() - ((10000-g)||' hours')::interval * 0.9, 1000+g
  from generate_series(1,10000) g;
insert into ot_trabajos (orden_trabajo_id, numero_linea, taller, sistema_id, intervencion_id, sistema_nombre, intervencion_nombre, horas_unitarias, origen)
  select o.id, n, 'mecanica', (select id from sistemas limit 1), (select id from intervenciones limit 1), 'Motor', 'Revisión', 0.5, 'preventivo'
  from ordenes_trabajo o, generate_series(1,5) n where o.numero like 'OTV%';
insert into historial_estados_ot (orden_trabajo_id, estado_nuevo, fecha_hora)
  select o.id, e, o.fecha_apertura from ordenes_trabajo o, unnest(array['recepcion','en_reparacion','entregado']) e where o.numero like 'OTV%';
insert into actas_entrega (numero, vehiculo_id, lectura, combustible, conductor_id, entregado_por, motivo, fecha_hora)
  select 'AEV'||g, v.id, 1000+g, '1/2', v.conductor_asignado_id, '00000000-0000-0000-0000-0000000000a1', 'reingreso', now() - (g||' hours')::interval
  from generate_series(1,4000) g join vehiculos v on v.codigo = 'V'||lpad((1+g%250)::text,4,'0');
insert into actas_recepcion (numero, vehiculo_id, conductor_id, recibido_por, lectura, combustible, motivo, fecha_hora)
  select 'ARV'||g, v.id, v.conductor_asignado_id, '00000000-0000-0000-0000-0000000000a1', 1000+g, '1/2', 'ingreso_taller', now() - (g||' hours')::interval
  from generate_series(1,4000) g join vehiculos v on v.codigo = 'V'||lpad((1+g%250)::text,4,'0');
insert into articulos (nombre, tipo, codigo) select 'Artículo volumen '||g, 'CONTABLE', 'AV'||g from generate_series(1,3000) g;
insert into movimientos_inventario (fecha, articulo_id, origen, entrada, salida)
  select current_date - (g%365), a.id, 'manual', case when g%3=0 then 1+g%5 else 0 end, case when g%3=0 then 0 else 1+g%5 end
  from generate_series(1,60000) g join articulos a on a.codigo = 'AV'||(1+g%3000);
set session_replication_role = origin;
analyze;
select 'volumen cargado';
