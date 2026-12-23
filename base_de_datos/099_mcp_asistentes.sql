-- 099: datos para el conector de asistentes (MCP, ej. ChatGPT) — SOLO LECTURA.
--  · Vista v_trabajos_por_tecnico: una fila por técnico y trabajo (horas de ese técnico, OT, unidad, estado, fechas).
--    Sirve para preguntas como «¿qué hizo cada técnico hoy?» o «tiempo promedio por técnico».
--    Respeta los permisos de quien consulta (security_invoker): cada usuario ve solo lo que ya ve en la app.
--  · No cambia ningún dato. El conector no puede crear, editar ni anular nada.
-- Ejecutar en Supabase → SQL Editor, después del 098. Se puede correr más de una vez.

do $$ begin
  if not exists (select 1 from pg_proc where proname = 'foto_kardex') then
    raise exception 'Falta correr primero 098_inventario_rapido.sql. Córralo y vuelva a correr este 099.';
  end if;
end $$;

create or replace view v_trabajos_por_tecnico with (security_invoker = true) as
select tt.id, tt.trabajo_id, t.orden_trabajo_id, o.numero as ot_numero, o.estado as estado_ot, o.motivo_ingreso,
       o.fecha_apertura, o.fecha_cierre, v.codigo as unidad, v.placa,
       te.id as tecnico_id, te.codigo as tecnico_codigo, te.nombres as tecnico_nombre, te.especialidad,
       t.taller, t.sistema_nombre, t.elemento_nombre, t.intervencion_nombre, t.cantidad, t.estado, t.origen,
       tt.porcentaje, tt.horas, t.horas_estandar, t.terminado_en,
       t.creado_en, greatest(coalesce(tt.actualizado_en, tt.creado_en), coalesce(t.actualizado_en, t.creado_en)) as modificado_en
  from ot_trabajo_tecnicos tt
  join ot_trabajos t on t.id = tt.trabajo_id
  join ordenes_trabajo o on o.id = t.orden_trabajo_id
  join tecnicos te on te.id = tt.tecnico_id
  left join vehiculos v on v.id = o.vehiculo_id
 where not tt.anulado and not t.anulado and not o.anulado;
comment on view v_trabajos_por_tecnico is 'Una fila por técnico y trabajo de OT (horas de ese técnico). Para el conector de asistentes (099).';
grant select on v_trabajos_por_tecnico to authenticated;

notify pgrst, 'reload schema';
select 'Listo 099: datos para el conector de asistentes (solo lectura).' as resultado;
