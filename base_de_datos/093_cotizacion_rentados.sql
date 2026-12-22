-- 093: la OT de un carro RENTADO no se cierra sin una cotización de Ventas ligada.
-- Pedido del dueño: que no se quede sin cobrar el trabajo hecho a un carro de cliente.
--  · Desde la OT (Cierre y costos) se liga la cotización de Ventas de esa unidad o de su cliente.
--  · Si de verdad no se cobra (garantía, cortesía), el maestro o el gerente lo marcan con motivo.
-- Usa la columna que ya existía ventas_cotizaciones.orden_trabajo_id. No borra nada.

do $$ begin
  if not exists (select 1 from pg_proc where proname = 'seguimiento_tercero' and prosrc like '%092%') then
    raise exception 'Falta correr primero 092_terceros_informativos.sql. Córralo y vuelva a correr este 093.';
  end if;
end $$;

alter table ordenes_trabajo add column if not exists sin_cotizacion_motivo text;
alter table ordenes_trabajo add column if not exists sin_cotizacion_por uuid references usuarios(id);
alter table ordenes_trabajo add column if not exists sin_cotizacion_en timestamptz;
comment on column ordenes_trabajo.sin_cotizacion_motivo is 'Carro rentado que se cierra sin cotización de Ventas: motivo (garantía, cortesía…). Lo pone el maestro o el gerente (093).';

-- ¿La OT es de un carro rentado?
create or replace function _ot_rentado(p_ot uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select v.propiedad = 'rentado' from ordenes_trabajo o join vehiculos v on v.id = o.vehiculo_id where o.id = p_ot), false)
$$;

-- Cotizaciones de Ventas que se pueden ligar a la OT (de la misma unidad, o de su cliente sin unidad) y las ya ligadas
create or replace function cotizaciones_para_ot(p_ot uuid)
returns table (id uuid, numero text, fecha date, estado text, total numeric, cliente text, vehiculo text, ligada boolean, otra_ot text)
language sql stable security definer set search_path = public as $$
  select q.id, q.numero, q.fecha, q.estado, q.total, cl.nombre,
         coalesce(ve.codigo || coalesce(' · ' || ve.placa, ''), q.vehiculo_texto),
         q.orden_trabajo_id = p_ot, o2.numero
    from ventas_cotizaciones q
    join ordenes_trabajo o on o.id = p_ot
    left join vehiculos vo on vo.id = o.vehiculo_id
    left join clientes cl on cl.id = q.cliente_id
    left join vehiculos ve on ve.id = q.vehiculo_id
    left join ordenes_trabajo o2 on o2.id = q.orden_trabajo_id and q.orden_trabajo_id <> p_ot
   where not q.anulado and q.estado <> 'rechazada'
     and (tiene_permiso('operar_ot') or tiene_permiso('ventas') or es_jefe())
     and (q.orden_trabajo_id = p_ot
          or q.vehiculo_id = o.vehiculo_id
          or (q.vehiculo_id is null and vo.cliente_id is not null and q.cliente_id = vo.cliente_id))
   order by (q.orden_trabajo_id = p_ot) desc nulls last, q.fecha desc
$$;
grant execute on function cotizaciones_para_ot(uuid) to authenticated;

create or replace function ligar_cotizacion_ot(p_ot uuid, p_cotizacion uuid) returns void
language plpgsql security definer set search_path = public as $$
declare q ventas_cotizaciones; o ordenes_trabajo;
begin
  if not (tiene_permiso('operar_ot') or tiene_permiso('ventas')) then raise exception 'Solo el asesor de servicios, Ventas o el maestro ligan cotizaciones.'; end if;
  select * into o from ordenes_trabajo where id = p_ot;
  if not found or o.anulado then raise exception 'La OT no existe o está anulada.'; end if;
  select * into q from ventas_cotizaciones where id = p_cotizacion for update;
  if not found or q.anulado then raise exception 'La cotización no existe o está anulada.'; end if;
  if q.estado = 'rechazada' then raise exception 'La cotización % fue rechazada por el cliente: no se liga.', q.numero; end if;
  if q.orden_trabajo_id is not null and q.orden_trabajo_id <> p_ot then
    raise exception 'La cotización % ya está ligada a la %.', q.numero, (select numero from ordenes_trabajo where id = q.orden_trabajo_id);
  end if;
  update ventas_cotizaciones set orden_trabajo_id = p_ot where id = p_cotizacion;
end $$;
grant execute on function ligar_cotizacion_ot(uuid, uuid) to authenticated;

-- Quitar la liga (por error), con motivo que queda escrito en la observación de la cotización
create or replace function desligar_cotizacion_ot(p_cotizacion uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare q ventas_cotizaciones;
begin
  if not (tiene_permiso('operar_ot') or tiene_permiso('ventas')) then raise exception 'Solo el asesor de servicios, Ventas o el maestro ligan cotizaciones.'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo.'; end if;
  select * into q from ventas_cotizaciones where id = p_cotizacion for update;
  if q.orden_trabajo_id is null then return; end if;
  if not ot_abierta(q.orden_trabajo_id) then raise exception 'La OT ya está cerrada: no se quita la cotización.'; end if;
  update ventas_cotizaciones set orden_trabajo_id = null,
         observacion = concat_ws(E'\n', nullif(observacion, ''), to_char(now() at time zone 'America/Guayaquil', 'DD/MM/YYYY HH24:MI') || ' · se quitó de la '
           || (select numero from ordenes_trabajo where id = q.orden_trabajo_id) || ' (' || coalesce((select nombre_completo from usuarios where id = usuario_actual()), '') || '): ' || trim(p_motivo))
   where id = p_cotizacion;
end $$;
grant execute on function desligar_cotizacion_ot(uuid, text) to authenticated;

-- Excepción: carro rentado que no se cobra (garantía, cortesía). Solo maestro o gerente. Motivo vacío = quitar la excepción.
create or replace function ot_sin_cotizacion(p_ot uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not coalesce(rol_actual() in ('maestro', 'gerente'), false) then raise exception 'Solo el maestro o el gerente autorizan cerrar sin cotización.'; end if;
  if not ot_abierta(p_ot) then raise exception 'La OT está cerrada o anulada.'; end if;
  if p_motivo is not null and length(trim(p_motivo)) < 3 then raise exception 'Escriba el motivo (garantía, cortesía…).'; end if;
  update ordenes_trabajo set sin_cotizacion_motivo = nullif(trim(p_motivo), ''),
         sin_cotizacion_por = case when nullif(trim(p_motivo), '') is null then null else usuario_actual() end,
         sin_cotizacion_en = case when nullif(trim(p_motivo), '') is null then null else now() end
   where id = p_ot;
end $$;
grant execute on function ot_sin_cotizacion(uuid, text) to authenticated;

create or replace function condiciones_cierre_ot(p_ot uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  with o as (select * from ordenes_trabajo where id = p_ot),
  t as (select taller, count(*) filter (where estado in ('pendiente','en_proceso')) as abiertos, count(*) filter (where estado <> 'no_realizado') as hechos
          from ot_trabajos where orden_trabajo_id = p_ot and not anulado group by taller)
  select jsonb_build_array(
    jsonb_build_object('k', 'trabajos', 'n', 'Trabajos terminados o no realizados', 'ok', coalesce((select sum(abiertos) from t), 0) = 0),
    -- 091: lo que reporta el chofer es informativo: no obliga a tener un trabajo para cerrar
    jsonb_build_object('k', 'chofer', 'n', 'Solicitudes del chofer (informativas)', 'aplica', false, 'ok', true),
    jsonb_build_object('k', 'algo', 'n', 'Al menos un trabajo o una inspección', 'ok', exists (select 1 from ot_trabajos where orden_trabajo_id = p_ot and not anulado) or exists (select 1 from ot_inspecciones where orden_trabajo_id = p_ot and not anulado)),
    -- 092: los terceros son informativos: la factura, la OC y las fechas se llenan cuando se pueda
    jsonb_build_object('k', 'terceros', 'n', 'Trabajos de terceros (informativo)', 'aplica', false, 'ok', true),
    -- 089: el control de calidad solo se exige con trabajos de suspensión, frenos o embrague
    jsonb_build_object('k', 'qc_mecanica', 'n', 'Control de calidad de mecánica aprobado (hay trabajos de suspensión, frenos o embrague)', 'aplica', _ot_exige_calidad(p_ot, 'mecanica'),
      'ok', not _ot_exige_calidad(p_ot, 'mecanica') or exists (select 1 from ot_control_calidad where orden_trabajo_id = p_ot and taller = 'mecanica' and resultado = 'aprobado' and not anulado)),
    jsonb_build_object('k', 'qc_soldadura', 'n', 'Control de calidad de soldadura aprobado (hay trabajos de suspensión, frenos o embrague)', 'aplica', _ot_exige_calidad(p_ot, 'soldadura'),
      'ok', not _ot_exige_calidad(p_ot, 'soldadura') or exists (select 1 from ot_control_calidad where orden_trabajo_id = p_ot and taller = 'soldadura' and resultado = 'aprobado' and not anulado)),
    -- 089: el acta de entrega ya no es obligatoria (se puede hacer igual)
    jsonb_build_object('k', 'acta', 'n', 'Acta de entrega (opcional)', 'aplica', false, 'ok', true),
    -- 093: carro rentado = debe tener una cotización de Ventas ligada (o la excepción del maestro o gerente)
    jsonb_build_object('k', 'cotizacion', 'n', 'Cotización de Ventas ligada (carro rentado)', 'aplica', _ot_rentado(p_ot),
      'ok', not _ot_rentado(p_ot) or exists (select 1 from ventas_cotizaciones q where q.orden_trabajo_id = p_ot and not q.anulado and q.estado <> 'rechazada')
            or (select sin_cotizacion_motivo is not null from ordenes_trabajo where id = p_ot))
  )
$$;

notify pgrst, 'reload schema';
select 'Listo 093: la OT de carro rentado pide una cotización de Ventas ligada para cerrarse.' as resultado;
