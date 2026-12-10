-- 060: cambiar el tipo de la OT y líneas libres de ventas dentro de la OT.
-- Se puede correr las veces que haga falta. No borra nada.

-- ============================================================ 1. Cambiar el tipo de la OT
-- Supervisor, gerente o maestro, solo con la OT abierta y con motivo. Queda en el historial de la OT.
create or replace function cambiar_tipo_ot(p_ot uuid, p_tipo text, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare v_ot ordenes_trabajo; v_nombres constant jsonb := '{"preventivo":"Preventivo","correctivo":"Correctivo","siniestro":"Golpe / siniestro","llantas":"Llantas","fabricacion":"Fabricación","renovado":"Renovado","inspeccion":"Inspección"}';
begin
  if rol_actual() not in ('supervisor', 'gerente', 'maestro') then raise exception 'Solo el supervisor o el maestro cambian el tipo de la OT.'; end if;
  select * into v_ot from ordenes_trabajo where id = p_ot;
  if v_ot.id is null then raise exception 'OT no encontrada.'; end if;
  if not ot_abierta(p_ot) then raise exception 'La OT está cerrada o anulada: ya no se puede modificar.'; end if;
  if coalesce(trim(p_motivo), '') = '' then raise exception 'Escriba el motivo del cambio.'; end if;
  if v_nombres->>p_tipo is null then raise exception 'Tipo de OT no válido.'; end if;
  if p_tipo = v_ot.motivo_ingreso then raise exception 'La OT ya es de ese tipo.'; end if;
  if p_tipo = 'fabricacion' or v_ot.motivo_ingreso = 'fabricacion' then
    raise exception 'Una OT de fabricación (sin unidad) no se cambia a otro tipo ni al revés: anule y abra una nueva.';
  end if;
  update ordenes_trabajo set motivo_ingreso = p_tipo where id = p_ot;
  insert into historial_estados_ot (orden_trabajo_id, estado_anterior, estado_nuevo, usuario_id, comentario)
  values (p_ot, v_ot.estado, v_ot.estado, usuario_actual(),
          'Tipo cambiado: ' || (v_nombres->>v_ot.motivo_ingreso) || ' → ' || (v_nombres->>p_tipo) || '. Motivo: ' || trim(p_motivo));
end $$;
revoke all on function cambiar_tipo_ot(uuid, text, text) from public, anon;
grant execute on function cambiar_tipo_ot(uuid, text, text) to authenticated;

-- ============================================================ 2. Líneas libres de ventas en la OT
-- Solo el usuario con rol "ventas" las agrega y las anula (con motivo). No se borran.
create table if not exists ot_lineas_ventas (
  id               uuid primary key default gen_random_uuid(),
  orden_trabajo_id uuid not null references ordenes_trabajo(id),
  descripcion      text not null check (length(trim(descripcion)) >= 3),
  cantidad         numeric(10,2) not null default 1 check (cantidad > 0),
  precio_unitario  numeric(12,2) not null check (precio_unitario >= 0),
  total            numeric(12,2) generated always as (round(cantidad * precio_unitario, 2)) stored,
  observacion      text,
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en timestamptz not null default now(), creado_por uuid references usuarios(id) default usuario_actual(),
  actualizado_en timestamptz, actualizado_por uuid references usuarios(id)
);
comment on table ot_lineas_ventas is 'Líneas libres que el usuario de ventas agrega a la OT (descripción, cantidad y precio sin IVA), para cobrar al cliente lo que no está en el tempario.';
create index if not exists ot_lineas_ventas_ot on ot_lineas_ventas (orden_trabajo_id);
alter table ot_lineas_ventas enable row level security;
drop policy if exists leer on ot_lineas_ventas;
create policy leer on ot_lineas_ventas for select to authenticated
  using (tiene_permiso('ventas') or tiene_permiso('operar_ot') or tiene_permiso('ver_costos'));
revoke insert, update, delete on ot_lineas_ventas from anon, authenticated;
grant select on ot_lineas_ventas to authenticated;
do $$ begin perform aplicar_reglas_comunes(); end $$;

create or replace function guardar_linea_venta_ot(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid; v_ot uuid := (p->>'orden_trabajo_id')::uuid;
begin
  if rol_actual() is distinct from 'ventas' then raise exception 'Solo el usuario de ventas agrega líneas libres en la OT.'; end if;
  if not exists (select 1 from ordenes_trabajo where id = v_ot and not anulado) then raise exception 'La OT no existe o está anulada.'; end if;
  if coalesce(length(trim(p->>'descripcion')), 0) < 3 then raise exception 'Escriba la descripción de la línea.'; end if;
  if coalesce(_num(p->>'cantidad'), 0) <= 0 then raise exception 'Escriba la cantidad.'; end if;
  if _num(p->>'precio_unitario') is null or _num(p->>'precio_unitario') < 0 then raise exception 'Escriba el precio.'; end if;
  insert into ot_lineas_ventas (orden_trabajo_id, descripcion, cantidad, precio_unitario, observacion)
  values (v_ot, trim(p->>'descripcion'), _num(p->>'cantidad'), _num(p->>'precio_unitario'), nullif(trim(p->>'observacion'), ''))
  returning id into v_id;
  return v_id;
end $$;

create or replace function anular_linea_venta_ot(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if rol_actual() is distinct from 'ventas' then raise exception 'Solo el usuario de ventas anula sus líneas en la OT.'; end if;
  if coalesce(trim(p_motivo), '') = '' then raise exception 'Escriba el motivo.'; end if;
  update ot_lineas_ventas set anulado = true, anulado_motivo = trim(p_motivo) where id = p_id and not anulado;
  if not found then raise exception 'Línea no encontrada o ya anulada.'; end if;
end $$;
revoke all on function guardar_linea_venta_ot(jsonb), anular_linea_venta_ot(uuid, text) from public, anon;
grant execute on function guardar_linea_venta_ot(jsonb), anular_linea_venta_ot(uuid, text) to authenticated;

notify pgrst, 'reload schema';
select 'Listo 060: cambiar tipo de OT y líneas libres de ventas' as resultado;
