set client_min_messages = warning;
-- =====================================================================
-- 112 · Inventario visual y plan de compra del mes
-- (A) Inventarios → Saldo actual → vista «Visual»: los fluidos como tanques
--     que se llenan y vacían con los ingresos y salidas; filtros, baterías y
--     motores de arranque como dibujos con su stock debajo.
--     El sistema clasifica por el nombre del artículo; aquí se guarda lo que
--     bodega corrige y la capacidad real de cada tanque.
-- (B) Compras → Plan de compra del mes: compra solo lo que piden los cambios
--     pronosticados del mes (aceites y filtros) + un stock de seguridad.
-- Se puede correr más de una vez.
-- =====================================================================

-- (A) Clasificación visual de artículos
create table if not exists inventario_visual (
  articulo_id      uuid primary key references articulos(id),
  categoria        text not null check (categoria in ('fluido','filtro','bateria','arranque','ninguno')),
  subtipo          text,
  capacidad        numeric(14,3) check (capacidad is null or capacidad > 0),
  unidad           text,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);
comment on table inventario_visual is 'Vista visual del inventario (112): categoría corregida por bodega (fluido, filtro, batería, motor de arranque o ninguno = no mostrar), tipo dentro de la categoría y capacidad real del tanque (en la unidad del kardex). Sin fila = el sistema clasifica por el nombre.';
alter table inventario_visual enable row level security;
drop policy if exists leer on inventario_visual;
drop policy if exists crear on inventario_visual;
drop policy if exists modificar on inventario_visual;
create policy leer on inventario_visual for select to authenticated using (rol_actual() is not null);
create policy crear on inventario_visual for insert to authenticated with check (tiene_permiso('bodega') or es_maestro());
create policy modificar on inventario_visual for update to authenticated using (tiene_permiso('bodega') or es_maestro());
grant select, insert, update on inventario_visual to authenticated;
drop trigger if exists t0_sin_borrar on inventario_visual;
create trigger t0_sin_borrar before delete on inventario_visual for each row execute function tg_prohibir_borrado();
drop trigger if exists t1_columnas_comunes on inventario_visual;
create trigger t1_columnas_comunes before insert or update on inventario_visual for each row execute function tg_columnas_comunes();
drop trigger if exists t9_auditoria on inventario_visual;
create trigger t9_auditoria after insert or update on inventario_visual for each row execute function tg_auditoria();

-- (B) Plan de compra del mes: lo que piden los cambios pronosticados (aceites y filtros) + seguridad
create table if not exists planes_compra (
  id               uuid primary key default gen_random_uuid(),
  mes              date not null check (extract(day from mes) = 1),
  estado           text not null default 'borrador' check (estado in ('borrador','aprobado')),
  seguridad_pct    numeric(5,2) not null default 10 check (seguridad_pct between 0 and 100),
  lineas           jsonb not null default '[]',
  total            numeric(14,2) not null default 0,
  cambios          int not null default 0,
  observacion      text,
  aprobado_por     uuid references usuarios(id),
  aprobado_en      timestamptz,
  solicitud_id     uuid references compras_solicitudes(id),
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);
comment on table planes_compra is 'Plan de compra del mes (112): cuánto comprar de aceites y filtros según los cambios pronosticados del mes + stock de seguridad. Un plan vigente por mes; lo aprueba el maestro o el gerente. lineas = [{articulo_id, codigo, nombre, cambios, antes, mes, seguridad, saldo, en_camino, comprar, precio, valor, consumo_mes}].';
create unique index if not exists planes_compra_mes on planes_compra (mes) where not anulado;
alter table planes_compra enable row level security;
drop policy if exists leer on planes_compra;
create policy leer on planes_compra for select to authenticated using (ve_analisis_compras());
grant select on planes_compra to authenticated;
drop trigger if exists t0_sin_borrar on planes_compra;
create trigger t0_sin_borrar before delete on planes_compra for each row execute function tg_prohibir_borrado();
drop trigger if exists t1_columnas_comunes on planes_compra;
create trigger t1_columnas_comunes before insert or update on planes_compra for each row execute function tg_columnas_comunes();
drop trigger if exists t2_anulacion on planes_compra;
create trigger t2_anulacion before update on planes_compra for each row execute function tg_anulacion();
drop trigger if exists t9_auditoria on planes_compra;
create trigger t9_auditoria after insert or update on planes_compra for each row execute function tg_auditoria();

-- Guarda (o reemplaza) el plan del mes. Un plan aprobado ya no se cambia: se anula y se arma otro.
create or replace function guardar_plan_compra(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_mes date := date_trunc('month', (p->>'mes')::date)::date; v_id uuid; v_est text; v_l jsonb := coalesce(p->'lineas', '[]');
begin
  if not ve_analisis_compras() then raise exception 'El plan de compra es para compras, bodega y los jefes.'; end if;
  if jsonb_typeof(v_l) <> 'array' then raise exception 'Las líneas del plan no son válidas.'; end if;
  select id, estado into v_id, v_est from planes_compra where mes = v_mes and not anulado;
  if v_est = 'aprobado' then raise exception 'El plan de % ya está aprobado. Para cambiarlo, anúlelo con el motivo y arme uno nuevo.', to_char(v_mes, 'MM/YYYY'); end if;
  if v_id is null then
    insert into planes_compra (mes, seguridad_pct, lineas, total, cambios, observacion)
    values (v_mes, coalesce((p->>'seguridad_pct')::numeric, 10), v_l,
            coalesce((select sum(coalesce((x->>'valor')::numeric, 0)) from jsonb_array_elements(v_l) x), 0),
            coalesce((p->>'cambios')::int, 0), nullif(trim(p->>'observacion'), ''))
    returning id into v_id;
  else
    update planes_compra set seguridad_pct = coalesce((p->>'seguridad_pct')::numeric, seguridad_pct), lineas = v_l,
           total = coalesce((select sum(coalesce((x->>'valor')::numeric, 0)) from jsonb_array_elements(v_l) x), 0),
           cambios = coalesce((p->>'cambios')::int, cambios), observacion = nullif(trim(p->>'observacion'), '')
     where id = v_id;
  end if;
  return v_id;
end $$;

create or replace function aprobar_plan_compra(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if rol_actual() not in ('maestro', 'gerente') then raise exception 'El plan de compra lo aprueba el maestro o el gerente.'; end if;
  update planes_compra set estado = 'aprobado', aprobado_por = usuario_actual(), aprobado_en = now()
   where id = p_id and not anulado and estado = 'borrador';
  if not found then raise exception 'El plan no existe, está anulado o ya estaba aprobado.'; end if;
end $$;

create or replace function anular_plan_compra(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not ve_analisis_compras() then raise exception 'El plan de compra es para compras, bodega y los jefes.'; end if;
  if length(trim(coalesce(p_motivo, ''))) < 5 then raise exception 'Escriba el motivo de la anulación.'; end if;
  if exists (select 1 from planes_compra where id = p_id and estado = 'aprobado') and rol_actual() not in ('maestro', 'gerente') then
    raise exception 'Un plan aprobado solo lo anula el maestro o el gerente.'; end if;
  update planes_compra set anulado = true, anulado_motivo = trim(p_motivo), anulado_por = usuario_actual(), anulado_en = now() where id = p_id and not anulado;
end $$;

create or replace function ligar_plan_solicitud(p_id uuid, p_solicitud uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not ve_analisis_compras() then raise exception 'El plan de compra es para compras, bodega y los jefes.'; end if;
  update planes_compra set solicitud_id = p_solicitud where id = p_id and not anulado;
end $$;

-- Lo que de verdad pasó en un mes con esos artículos: salidas (sin ajustes) y entradas; y lo que se compraba antes por mes.
create or replace function plan_compra_real(p_mes date, p_ids uuid[]) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_ini date := date_trunc('month', p_mes)::date; v_fin date := (date_trunc('month', p_mes) + interval '1 month')::date; r jsonb;
begin
  if not ve_analisis_compras() then raise exception 'El plan de compra es para compras, bodega y los jefes.'; end if;
  select coalesce(jsonb_object_agg(a, jsonb_build_object('salidas', s, 'entradas', e, 'entradas_6m', e6)), '{}') into r from (
    select x.a,
           coalesce(sum(m.salida) filter (where m.fecha >= v_ini and m.fecha < v_fin and m.ajuste is null and m.ajuste_mes is null), 0) s,
           coalesce(sum(m.entrada) filter (where m.fecha >= v_ini and m.fecha < v_fin and m.ajuste is null and m.ajuste_mes is null), 0) e,
           coalesce(sum(m.entrada) filter (where m.fecha >= v_ini - interval '6 months' and m.fecha < v_ini and m.ajuste is null and m.ajuste_mes is null), 0) e6
      from unnest(p_ids) x(a) left join movimientos_inventario m on m.articulo_id = x.a and not m.anulado
     group by x.a) z;
  return r;
end $$;
revoke execute on function guardar_plan_compra(jsonb), aprobar_plan_compra(uuid), anular_plan_compra(uuid, text), ligar_plan_solicitud(uuid, uuid), plan_compra_real(date, uuid[]) from public, anon;
grant execute on function guardar_plan_compra(jsonb), aprobar_plan_compra(uuid), anular_plan_compra(uuid, text), ligar_plan_solicitud(uuid, uuid), plan_compra_real(date, uuid[]) to authenticated;

notify pgrst, 'reload schema';
select 'Listo 112: inventario visual y plan de compra del mes' as resultado;
