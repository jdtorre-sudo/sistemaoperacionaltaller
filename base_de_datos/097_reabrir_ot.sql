-- 097: el maestro puede REABRIR una OT cerrada (entregada), escribiendo una observación (motivo).
--  · La OT vuelve al estado que tenía justo antes de cerrarse (si no se sabe, «Listo para entrega»).
--  · Se borran la fecha de cierre y las horas paradas calculadas; se vuelven a calcular al cerrarla otra vez.
--  · Queda registrado: en el historial de estados (con el motivo), y en la OT cuántas veces se reabrió,
--    quién, cuándo y el último motivo. No se borra nada.
--  · No se reabre si la OT está anulada, ni si el vehículo ya tiene otra OT abierta.
--  · A SID no se le avisa nada (su turno ya quedó cerrado).
-- Ejecutar en Supabase → SQL Editor, después del 096. Se puede correr más de una vez.

do $$ begin
  if not exists (select 1 from pg_proc where proname = '_sid_tipo_acta' and prosrc like '%096%') then
    raise exception 'Falta correr primero 096_sid_actas_pedidas.sql. Córralo y vuelva a correr este 097.';
  end if;
end $$;

alter table ordenes_trabajo add column if not exists reaperturas int not null default 0;
alter table ordenes_trabajo add column if not exists reabierta_en timestamptz;
alter table ordenes_trabajo add column if not exists reabierta_por uuid references usuarios(id);
alter table ordenes_trabajo add column if not exists reabierta_motivo text;
comment on column ordenes_trabajo.reaperturas is 'Cuántas veces el maestro reabrió esta OT después de cerrada (097).';
comment on column ordenes_trabajo.reabierta_motivo is 'Observación de la última reapertura (097).';

create or replace function reabrir_ot(p_ot uuid, p_motivo text) returns text
language plpgsql security definer set search_path = public as $$
declare v_ot ordenes_trabajo; v_estado text; v_otra text;
begin
  if not es_maestro() then raise exception 'Solo el maestro puede reabrir una OT.'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba la observación: por qué se reabre la OT.'; end if;
  select * into v_ot from ordenes_trabajo where id = p_ot for update;
  if not found then raise exception 'OT no encontrada.'; end if;
  if v_ot.anulado then raise exception 'La OT está anulada: no se reabre.'; end if;
  if v_ot.estado <> 'entregado' then raise exception 'La OT no está cerrada.'; end if;
  select numero into v_otra from ordenes_trabajo
   where vehiculo_id = v_ot.vehiculo_id and id <> p_ot and not anulado and estado <> 'entregado' limit 1;
  if v_otra is not null then
    raise exception 'El vehículo ya tiene otra OT abierta (%). Ciérrela o anúlela antes de reabrir esta.', v_otra;
  end if;
  select estado_anterior into v_estado from historial_estados_ot
   where orden_trabajo_id = p_ot and estado_nuevo = 'entregado' order by fecha_hora desc limit 1;
  if v_estado is null or v_estado = 'entregado' then v_estado := 'listo_entrega'; end if;
  update ordenes_trabajo set estado = v_estado, fecha_cierre = null, horas_parado = null,
         reaperturas = reaperturas + 1, reabierta_en = now(), reabierta_por = usuario_actual(), reabierta_motivo = trim(p_motivo)
   where id = p_ot;
  insert into historial_estados_ot (orden_trabajo_id, estado_anterior, estado_nuevo, usuario_id, comentario)
  values (p_ot, 'entregado', v_estado, usuario_actual(), 'Reabierta: ' || trim(p_motivo));
  return v_estado;
end $$;
grant execute on function reabrir_ot(uuid, text) to authenticated;

notify pgrst, 'reload schema';
select 'Listo 097: el maestro puede reabrir OT cerradas con una observación.' as resultado;
