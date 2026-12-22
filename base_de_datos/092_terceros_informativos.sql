-- 092: los trabajos de terceros ya no impiden cerrar la OT.
-- Pedido del dueño: si el trabajo ya se hizo, la OC, las fechas de salida y retorno y la factura son un detalle,
-- no una obligación para cerrar. Se pueden llenar después, aunque la OT ya esté cerrada (no si está anulada).
-- No borra nada.

-- Necesita el 091. Si falta, se avisa claro y no se cambia nada.
do $$ begin
  if not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'sid_turnos' and column_name = 'acta_nota') then
    raise exception 'Falta correr primero 091_actas_sid_bitacora_ot.sql. Córralo y vuelva a correr este 092.';
  end if;
end $$;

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
    jsonb_build_object('k', 'acta', 'n', 'Acta de entrega (opcional)', 'aplica', false, 'ok', true)
  )
$$;

create or replace function seguimiento_tercero(p_id uuid, p jsonb)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_ter ot_terceros; v_estado text;
begin
  select * into v_ter from ot_terceros where id = p_id;
  if v_ter.id is null or v_ter.anulado then raise exception 'La línea no existe o está anulada.'; end if;
  -- 092: el seguimiento (OC, fechas, factura) se puede llenar también con la OT ya cerrada; no si está anulada
  if not tiene_permiso('operar_ot') then raise exception 'Solo el supervisor gestiona esta parte de la OT.'; end if;
  if exists (select 1 from ordenes_trabajo where id = v_ter.orden_trabajo_id and anulado) then raise exception 'La OT está anulada: ya no se modifica.'; end if;
  if v_ter.estado = 'cotizando' then raise exception 'Primero apruebe una cotización.'; end if;
  if _fecha(p->>'fecha_retorno') is not null and _fecha(p->>'fecha_salida') is null then raise exception 'Falta la fecha de salida.'; end if;
  if _fecha(p->>'fecha_retorno') < _fecha(p->>'fecha_salida') then raise exception 'La fecha de retorno no puede ser antes de la salida.'; end if;
  v_estado := case when nullif(trim(p->>'factura_numero'), '') is not null and _num(p->>'factura_valor') is not null then 'facturado'
                   when _fecha(p->>'fecha_retorno') is not null then 'retornado'
                   when _fecha(p->>'fecha_salida') is not null then 'en_taller' else 'aprobado' end;
  update ot_terceros set oc_numero = nullif(trim(p->>'oc_numero'), ''), fecha_salida = _fecha(p->>'fecha_salida'),
         fecha_retorno = _fecha(p->>'fecha_retorno'), factura_numero = nullif(trim(p->>'factura_numero'), ''),
         factura_valor = _num(p->>'factura_valor'), garantia_dias = _num(p->>'garantia_dias')::int, garantia_km = _num(p->>'garantia_km')::int,
         observacion = coalesce(nullif(trim(p->>'observacion'), ''), observacion), estado = v_estado
   where id = p_id;
  return v_estado;
end $function$;

notify pgrst, 'reload schema';
select 'Listo 092: los terceros ya no impiden cerrar la OT y su seguimiento se llena cuando se pueda.' as resultado;
