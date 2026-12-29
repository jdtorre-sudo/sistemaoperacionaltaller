-- 124 · El conector de asistentes (MCP) y las consultas de unidades ven el estado del sistema de flota.
-- La vista v_vehiculos se creó en el 007, antes de los datos de flota (041/074/106): no los traía.
-- Ahora agrega al final: estado de flota, turno de hoy, chofer por nombre y la fecha en que cambió el estado de flota.
-- Solo lectura; no cambia datos. Se puede ejecutar varias veces.

create or replace view v_vehiculos with (security_invoker = true) as
select v.id, v.codigo, v.placa, v.tipo_vehiculo_id, v.configuracion_ejes_id, v.marca, v.modelo, v.anio, v.numero_chasis, v.numero_motor, v.color,
       v.conductor_asignado_id, v.lectura_actual, v.lectura_actual_fecha, v.estado, v.observaciones, v.creado_en, v.creado_por, v.actualizado_en,
       v.actualizado_por, v.nombre_hunter, v.estado_desde, v.propiedad, v.cliente_id, v.centro_costo_id, v.fecha_ingreso_flota,
       t.prefijo_codigo, t.nombre as tipo_vehiculo, t.unidad_medida, c.nombre as cliente, cc.codigo as centro_costo, cc.costo_por_km,
       case when v.fecha_ingreso_flota is not null then
         (extract(year from age(current_date, v.fecha_ingreso_flota)) * 12
          + extract(month from age(current_date, v.fecha_ingreso_flota)))::int end as edad_meses,
       -- (124) del sistema de flota
       v.estado as estado_taller,
       v.estado_flota, v.estado_flota_label, v.observaciones_flota, v.turno_hoy,
       v.turno_hoy ->> 'cliente' as turno_cliente, v.turno_hoy ->> 'camaronera' as turno_camaronera, v.turno_hoy ->> 'destino' as turno_destino,
       v.sincronizado_en as flota_actualizado_en,
       nullif(trim(coalesce(k.nombres, '') || ' ' || coalesce(k.apellidos, '')), '') as chofer,
       v.conductor_cambio_en as chofer_desde,
       v.es_fga, v.tiene_rastreo, v.asignado_logistica, v.tipo_combustible, v.tonelaje, v.capacidad_bines, v.num_baterias,
       v.fuera_cuadrilla, v.fuera_cuadrilla_motivo
  from vehiculos v
  join tipos_vehiculo t on t.id = v.tipo_vehiculo_id
  left join clientes c on c.id = v.cliente_id
  left join centros_costo cc on cc.id = v.centro_costo_id
  left join conductores k on k.id = v.conductor_asignado_id;

comment on column v_vehiculos.estado is 'Estado en el TALLER (activo, parado, venta, tramite, inhabilitado, baja, vendido). Lo decide el taller.';
comment on column v_vehiculos.estado_taller is 'Igual que estado: estado de la unidad en el TALLER.';
comment on column v_vehiculos.estado_flota is 'Estado en el sistema de flota (SID), código.';
comment on column v_vehiculos.estado_flota_label is 'Estado en el sistema de flota (SID), como se ve en pantalla (ej. LOGISTICA IPSP, EN CAMARONERA).';
comment on column v_vehiculos.turno_hoy is 'Asignación del día según el sistema de flota (cliente, camaronera, destino, bines y lo que mande SID).';
comment on column v_vehiculos.flota_actualizado_en is 'Última vez que cambió algún dato de flota de la unidad (estado, turno, observación). Se revisa cada 5 minutos de 06:00 a 23:00.';
comment on column v_vehiculos.chofer is 'Nombre del chofer asignado (viene del sistema de flota).';

select 'Listo 124: el conector y la vista de unidades ya traen el estado de flota, el turno de hoy, el chofer y la fecha del cambio.' as resultado;
