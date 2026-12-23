-- 090: tablero gráfico de turnos de SID.
-- Los turnos se ven como camioncitos que se arrastran a la hora del día en que deben llegar.
-- Aquí solo se agrega lo que el tablero necesita:
--  · contar cuántas veces se pasó un turno a OTRO día (reagendado), cuándo y la hora que tenía antes;
--  · exponer en la vista la fecha del último cambio (para mostrar los rechazados recientes).
-- Programar, rechazar y avisar a SID siguen igual (sid_programar, sid_rechazar).

-- Necesita el 076 (columna turno, cupos por día y noche). Si falta, se avisa claro y no se cambia nada.
do $$ begin
  if not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'sid_turnos' and column_name = 'turno') then
    raise exception 'Falta correr primero 075_flota_cada_5_minutos.sql y 076_sid_cupos_whatsapp.sql (cupos y turno de noche). Córralos y vuelva a correr este 090.';
  end if;
end $$;

alter table sid_turnos add column if not exists reagendado_veces integer not null default 0;
alter table sid_turnos add column if not exists reagendado_en timestamptz;
alter table sid_turnos add column if not exists hora_anterior timestamptz;
comment on column sid_turnos.reagendado_veces is 'Cuántas veces el turno programado se pasó a otro día (090).';
comment on column sid_turnos.reagendado_en is 'Cuándo se pasó a otro día por última vez (090).';
comment on column sid_turnos.hora_anterior is 'Hora que tenía antes del último cambio de día (090).';

-- Si un turno ya programado se cambia a otro DÍA, cuenta como reagendado.
-- Mover la hora dentro del mismo día es solo un ajuste y no cuenta.
create or replace function tg_sid_reagendar() returns trigger
language plpgsql as $$
begin
  if old.estado = 'programado' and new.estado = 'programado'
     and old.hora_programada is not null and new.hora_programada is not null
     and (old.hora_programada at time zone 'America/Guayaquil')::date <> (new.hora_programada at time zone 'America/Guayaquil')::date then
    new.reagendado_veces := coalesce(old.reagendado_veces, 0) + 1;
    new.reagendado_en := now();
    new.hora_anterior := old.hora_programada;
  end if;
  return new;
end $$;
drop trigger if exists t3_sid_reagendar on sid_turnos;
create trigger t3_sid_reagendar before update of hora_programada on sid_turnos
  for each row execute function tg_sid_reagendar();

-- Misma vista del 076 con cuatro columnas más al final
create or replace view v_sid_turnos with (security_invoker = true) as
select t.id, t.sid_id, t.origen, t.origen_texto, t.prioridad, t.motivo, t.fecha_solicitud, t.movil_codigo, t.movil_placa,
       t.vehiculo_id, v.codigo as vehiculo_codigo, v.propiedad, t.chofer_nombre, t.chofer_telefono, t.conductor_id, t.solicitante,
       t.puntaje, t.km_inspeccion, t.fallas, t.fallas_conductor, t.accesorios, t.fotos, t.estado_sid, t.fase_sid, t.estado,
       t.hora_programada, t.programado_en, t.observacion, t.rechazo_motivo, t.orden_trabajo_id, o.numero as ot_numero, o.estado as ot_estado,
       (select o2.id from ordenes_trabajo o2 where o2.vehiculo_id = t.vehiculo_id and o2.estado <> 'entregado' and not o2.anulado limit 1) as ot_abierta_id,
       (select o2.numero from ordenes_trabajo o2 where o2.vehiculo_id = t.vehiculo_id and o2.estado <> 'entregado' and not o2.anulado limit 1) as ot_abierta_numero,
       (select count(*) from sid_eventos e where e.turno_id = t.id and e.estado in ('pendiente','enviando','error')) as avisos_pendientes,
       (select e.respuesta from sid_eventos e where e.turno_id = t.id and e.estado in ('error','fallido') order by e.id desc limit 1) as ultimo_error,
       t.recibido_en, t.turno,
       t.reagendado_veces, t.reagendado_en, t.hora_anterior, t.actualizado_en as cambiado_en
from sid_turnos t
left join vehiculos v on v.id = t.vehiculo_id
left join ordenes_trabajo o on o.id = t.orden_trabajo_id;
grant select on v_sid_turnos to authenticated;

-- Hora desde la que empieza el turno de noche en el tablero (antes de las 6:00 también es noche)
insert into configuracion (clave, valor, tipo_dato, descripcion)
values ('hora_inicio_turno_noche', '19', 'numero', 'Tablero de turnos (090): desde esta hora (0 a 23) los turnos que se arrastran van al turno de noche. Antes de las 6:00 también es noche.')
on conflict (clave) do nothing;

notify pgrst, 'reload schema';
select 'Listo 090: tablero de turnos (reagendados y rechazados).' as resultado;
