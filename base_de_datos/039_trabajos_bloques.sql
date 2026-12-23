-- =====================================================================
-- 039 · Registro diario de trabajos por BLOQUES de tiempo.
-- El tempario se queda como está (referencia y precio de ventas). En la cápsula solo se ASIGNA el trabajo y el técnico
-- (sin tiempo). Cuando se sabe cuánto tomó, en la OT se registran los bloques de 0:30 (parámetro minutos_bloque_trabajo):
--   DESMONTAJE DE FRENOS · 0:30 × 5 = 2:30.  No se puede terminar un trabajo sin su tiempo. Sin complejidad.
-- Los trabajos registrados antes siguen con su cálculo anterior (tempario × cantidad × complejidad).
-- (Después de 038.) Se puede correr más de una vez.
-- =====================================================================

insert into configuracion (clave, valor, tipo_dato, descripcion) values
 ('minutos_bloque_trabajo', '30', 'numero', 'Trabajos en la OT: minutos de cada bloque de tiempo (cada trabajo se registra como bloques × estos minutos).')
on conflict (clave) do nothing;

alter table ot_trabajos add column if not exists modo_horas text not null default 'tempario';
alter table ot_trabajos drop constraint if exists ot_trabajos_modo_horas_check;
alter table ot_trabajos add constraint ot_trabajos_modo_horas_check check (modo_horas in ('tempario','bloques'));
alter table ot_trabajos alter column modo_horas set default 'bloques';   -- los nuevos van por bloques
alter table ot_trabajos add column if not exists horas_tempario numeric(6,2);
-- Por bloques, el trabajo nace con 0 bloques (tiempo por registrar)
alter table ot_trabajos drop constraint if exists ot_trabajos_cantidad_check;
alter table ot_trabajos add constraint ot_trabajos_cantidad_check check (cantidad > 0 or (modo_horas = 'bloques' and cantidad = 0));
-- Rellena el tempario de referencia en los trabajos que ya existen (también los de OT cerradas):
-- se apagan un momento las reglas de la tabla, solo para este relleno, y se vuelven a encender.
do $$
begin
  alter table ot_trabajos disable trigger user;
  update ot_trabajos t set horas_tempario = i.horas_estandar from intervenciones i where i.id = t.intervencion_id and t.horas_tempario is null;
  alter table ot_trabajos enable trigger user;
exception when others then
  alter table ot_trabajos enable trigger user;
  raise;
end $$;
comment on column ot_trabajos.modo_horas is 'bloques = horas_unitarias es el bloque (0:30) y cantidad = número de bloques; tempario = cálculo anterior (tempario × cantidad × complejidad).';
comment on column ot_trabajos.horas_tempario is 'Horas del tempario del trabajo (referencia; en modo bloques no se usa para producción).';
comment on column ot_trabajos.cantidad is 'En modo bloques: cuántos bloques de tiempo tomó el trabajo (0 = todavía sin registrar). En modo tempario: unidades.';

-- Trabajo: copia nombres del catálogo y calcula las horas según el modo.
create or replace function tg_ot_trabajo() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_sis sistemas; v_int intervenciones; v_el elementos; v_com complejidades;
begin
  if tg_op = 'UPDATE' then new.modo_horas := old.modo_horas; end if;   -- el modo no cambia después de creado
  if tg_op = 'INSERT' or new.intervencion_id is distinct from old.intervencion_id or new.elemento_id is distinct from old.elemento_id then
    select * into v_int from intervenciones where id = new.intervencion_id;
    select * into v_sis from sistemas where id = v_int.sistema_id;
    if v_int.id is null then raise exception 'Intervención no encontrada.'; end if;
    if tg_op = 'INSERT' and not v_int.activo then raise exception 'La intervención "%" está desactivada en el catálogo.', v_int.nombre; end if;
    new.sistema_id := v_sis.id; new.taller := v_sis.taller; new.sistema_nombre := v_sis.nombre;
    new.intervencion_nombre := v_int.nombre; new.horas_tempario := v_int.horas_estandar;
    new.horas_unitarias := case when new.modo_horas = 'bloques' then round(parametro_num('minutos_bloque_trabajo', 30) / 60.0, 2) else v_int.horas_estandar end;
    if new.elemento_id is not null then
      select * into v_el from elementos where id = new.elemento_id;
      if v_el.sistema_id is distinct from v_sis.id then raise exception 'El elemento no pertenece a la cápsula %.', v_sis.nombre; end if;
      new.elemento_nombre := v_el.nombre;
    else
      new.elemento_nombre := null;
    end if;
  else
    select * into v_sis from sistemas where id = new.sistema_id;
  end if;
  if new.modo_horas = 'bloques' then
    -- Por bloques no hay complejidad: el tiempo real ya se refleja en el número de bloques
    if new.cantidad <> round(new.cantidad) then raise exception 'Los bloques de tiempo van en números enteros (1, 2, 3…).'; end if;
    if new.estado = 'terminado' and new.cantidad = 0 then
      raise exception 'Registre el tiempo del trabajo #% (bloques de 0:30) antes de marcarlo terminado.', new.numero_linea;
    end if;
    new.complejidad_id := null; new.complejidad_nombre := null; new.multiplicador := 1;
  elsif v_sis.aplica_complejidad then
    if new.complejidad_id is null then
      select * into v_com from complejidades where codigo = 'moderado';
      new.complejidad_id := v_com.id;
    end if;
    if tg_op = 'INSERT' or new.complejidad_id is distinct from old.complejidad_id then
      select * into v_com from complejidades where id = new.complejidad_id;
      new.complejidad_nombre := v_com.nombre; new.multiplicador := coalesce(v_com.multiplicador, 1);
    end if;
  else
    new.complejidad_id := null; new.complejidad_nombre := null; new.multiplicador := 1;
  end if;
  new.horas_estandar := round(new.horas_unitarias * new.cantidad * new.multiplicador, 2);
  if new.taller <> 'soldadura' then new.material_base := null; end if;
  if new.estado = 'terminado' and (tg_op = 'INSERT' or old.estado <> 'terminado') then
    new.terminado_en := now(); new.terminado_por := usuario_actual();
  elsif new.estado <> 'terminado' then
    new.terminado_en := null; new.terminado_por := null;
  end if;
  return new;
end $$;

-- La vista de trabajos de la OT trae también el modo y las horas del tempario.
drop view if exists v_ot_trabajos;
create view v_ot_trabajos with (security_invoker = true) as
select t.*,
       coalesce((select jsonb_agg(jsonb_build_object('tecnico_id', tt.tecnico_id, 'codigo', te.codigo, 'nombre', te.nombres,
                                                     'porcentaje', tt.porcentaje, 'horas', tt.horas) order by te.codigo)
                   from ot_trabajo_tecnicos tt join tecnicos te on te.id = tt.tecnico_id
                  where tt.trabajo_id = t.id and not tt.anulado), '[]'::jsonb) as tecnicos,
       s.numero_linea as solicitud_linea, s.descripcion as solicitud_descripcion,
       h.numero_linea as hallazgo_linea, h.descripcion as hallazgo_descripcion
  from ot_trabajos t
  left join ot_solicitudes s on s.id = t.solicitud_id
  left join ot_hallazgos h on h.id = t.hallazgo_id;
grant select on v_ot_trabajos to authenticated;
revoke all on v_ot_trabajos from anon;
notify pgrst, 'reload schema';
