set client_min_messages = warning;
-- =====================================================================
-- 053 · Próximo cambio de aceite en el acta
-- En el acta de entrega o recepción, el controlista puede escribir (opcional)
-- el kilometraje (u horómetro) del próximo cambio de:
--   - aceite de motor
--   - aceite de caja y corona
-- Queda en el acta y en la unidad (el último registrado), y se ve en la ficha
-- del vehículo (Flota). Debe ser mayor al kilometraje del acta.
-- =====================================================================

alter table actas_entrega   add column if not exists proximo_aceite_motor numeric(12,1),
                            add column if not exists proximo_aceite_caja  numeric(12,1);
alter table actas_recepcion add column if not exists proximo_aceite_motor numeric(12,1),
                            add column if not exists proximo_aceite_caja  numeric(12,1);
alter table vehiculos add column if not exists proximo_aceite_motor numeric(12,1),
                      add column if not exists proximo_aceite_motor_acta text,
                      add column if not exists proximo_aceite_motor_en timestamptz,
                      add column if not exists proximo_aceite_caja numeric(12,1),
                      add column if not exists proximo_aceite_caja_acta text,
                      add column if not exists proximo_aceite_caja_en timestamptz;
comment on column actas_entrega.proximo_aceite_motor is 'Km (u horas) del próximo cambio de aceite de motor, anotado en el acta (opcional).';
comment on column actas_entrega.proximo_aceite_caja is 'Km (u horas) del próximo cambio de aceite de caja y corona, anotado en el acta (opcional).';
comment on column actas_recepcion.proximo_aceite_motor is 'Km (u horas) del próximo cambio de aceite de motor, anotado en el acta (opcional).';
comment on column actas_recepcion.proximo_aceite_caja is 'Km (u horas) del próximo cambio de aceite de caja y corona, anotado en el acta (opcional).';
comment on column vehiculos.proximo_aceite_motor is 'Último próximo cambio de aceite de motor anotado en un acta (km u horas).';
comment on column vehiculos.proximo_aceite_motor_acta is 'Número del acta donde se anotó el próximo cambio de aceite de motor.';
comment on column vehiculos.proximo_aceite_motor_en is 'Fecha del acta donde se anotó el próximo cambio de aceite de motor.';
comment on column vehiculos.proximo_aceite_caja is 'Último próximo cambio de aceite de caja y corona anotado en un acta (km u horas).';
comment on column vehiculos.proximo_aceite_caja_acta is 'Número del acta donde se anotó el próximo cambio de aceite de caja y corona.';
comment on column vehiculos.proximo_aceite_caja_en is 'Fecha del acta donde se anotó el próximo cambio de aceite de caja y corona.';

-- Guarda los datos del acta en el acta y en la unidad (solo si el acta es la más reciente)
create or replace function _acta_proximo_aceite(p_tipo text, p_acta uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare v_m numeric := _num(p->>'proximo_aceite_motor'); v_c numeric := _num(p->>'proximo_aceite_caja');
        v_veh uuid; v_num text; v_lect numeric; v_fecha timestamptz;
begin
  if v_m is null and v_c is null then return; end if;
  if p_tipo = 'entrega' then
    select vehiculo_id, numero, lectura, fecha_hora into v_veh, v_num, v_lect, v_fecha from actas_entrega where id = p_acta;
  else
    select vehiculo_id, numero, lectura, fecha_hora into v_veh, v_num, v_lect, v_fecha from actas_recepcion where id = p_acta;
  end if;
  if v_m is not null and v_m <= v_lect then
    raise exception 'El próximo cambio de aceite de motor (%) debe ser mayor al kilometraje del acta (%).', v_m, v_lect; end if;
  if v_c is not null and v_c <= v_lect then
    raise exception 'El próximo cambio de aceite de caja y corona (%) debe ser mayor al kilometraje del acta (%).', v_c, v_lect; end if;
  if p_tipo = 'entrega' then
    update actas_entrega set proximo_aceite_motor = v_m, proximo_aceite_caja = v_c where id = p_acta;
  else
    update actas_recepcion set proximo_aceite_motor = v_m, proximo_aceite_caja = v_c where id = p_acta;
  end if;
  if v_m is not null then
    update vehiculos set proximo_aceite_motor = v_m, proximo_aceite_motor_acta = v_num, proximo_aceite_motor_en = v_fecha
     where id = v_veh and (proximo_aceite_motor_en is null or proximo_aceite_motor_en <= v_fecha);
  end if;
  if v_c is not null then
    update vehiculos set proximo_aceite_caja = v_c, proximo_aceite_caja_acta = v_num, proximo_aceite_caja_en = v_fecha
     where id = v_veh and (proximo_aceite_caja_en is null or proximo_aceite_caja_en <= v_fecha);
  end if;
end $$;
revoke execute on function _acta_proximo_aceite(text, uuid, jsonb) from public, anon, authenticated;

-- registrar_acta_completa llama a la función de arriba (se añade sin tocar lo demás)
do $do$
declare v_def text := pg_get_functiondef('registrar_acta_completa(text, jsonb)'::regprocedure);
        v_ancla text := '  -- Asignación del chofer y lectura de la unidad';
begin
  if position('_acta_proximo_aceite' in v_def) > 0 then return; end if;
  if position(v_ancla in v_def) = 0 then raise exception 'No se encontró dónde añadir el próximo cambio de aceite en registrar_acta_completa.'; end if;
  execute replace(v_def, v_ancla, '  perform _acta_proximo_aceite(p_tipo, v_id, p);' || chr(10) || v_ancla);
end $do$;

notify pgrst, 'reload schema';
