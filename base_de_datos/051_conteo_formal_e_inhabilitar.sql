set client_min_messages = warning;
-- =====================================================================
-- 051 · Inhabilitar códigos del kardex y conteo formal con fecha de corte.
--  1) Inhabilitar un código (en vez de borrarlo): queda en rojo, con motivo, quién y cuándo.
--     Un código inhabilitado no recibe entradas ni salidas nuevas ni se puede pedir en compras
--     (los ajustes de conteo y de cierre sí pasan). Se puede volver a habilitar.
--  2) Conteo con fecha de corte: el saldo del kardex con que se compara es el de ESA fecha
--     (no el de hoy). El ajuste queda con esa fecha, antes de los movimientos de los días siguientes.
--     Al aprobar se vuelve a calcular el saldo a la fecha de corte por si entró algo con fecha anterior.
--  3) _cargar_conteo_formal(p): carga un conteo hecho en papel/Excel (lo usa el SQL de carga
--     del conteo; se corre desde el editor SQL de Supabase). Queda POR APROBAR en Inventarios → Conteos.
-- Se puede correr más de una vez.
-- =====================================================================

-- ------------------------------------------------- 1) Inhabilitar códigos
alter table articulos add column if not exists inhabilitado        boolean not null default false;
alter table articulos add column if not exists inhabilitado_motivo text;
alter table articulos add column if not exists inhabilitado_por    uuid references usuarios(id);
alter table articulos add column if not exists inhabilitado_en     timestamptz;
comment on column articulos.inhabilitado is 'Código inhabilitado (051): se ve en rojo; no recibe movimientos nuevos ni se pide en compras (los ajustes sí). No se borra.';

create or replace function inhabilitar_articulo(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not (tiene_permiso('bodega') or es_maestro()) then raise exception 'Solo bodega o el maestro inhabilitan códigos.'; end if;
  if coalesce(trim(p_motivo), '') = '' then raise exception 'Escriba el motivo para inhabilitar el código.'; end if;
  update articulos set inhabilitado = true, inhabilitado_motivo = trim(p_motivo), inhabilitado_por = usuario_actual(), inhabilitado_en = now()
   where id = p_id and not anulado;
  if not found then raise exception 'No se encontró el artículo.'; end if;
end $$;

create or replace function habilitar_articulo(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not (tiene_permiso('bodega') or es_maestro()) then raise exception 'Solo bodega o el maestro habilitan códigos.'; end if;
  update articulos set inhabilitado = false, inhabilitado_motivo = null, inhabilitado_por = null, inhabilitado_en = null where id = p_id;
end $$;
revoke all on function inhabilitar_articulo(uuid, text), habilitar_articulo(uuid) from public, anon;
grant execute on function inhabilitar_articulo(uuid, text), habilitar_articulo(uuid) to authenticated;

-- Movimientos nuevos de un código inhabilitado: no (salvo ajustes de conteo o cierre)
create or replace function tg_articulo_inhabilitado() returns trigger
language plpgsql as $$
declare a record;
begin
  if coalesce(current_setting('taller.ajuste', true), '') = 'si' or new.ajuste is not null or new.anulado then return new; end if;
  select codigo, nombre, inhabilitado, inhabilitado_motivo into a from articulos where id = new.articulo_id;
  if a.inhabilitado then
    raise exception 'El código % (%) está inhabilitado: %. Si se necesita, vuelva a habilitarlo en Inventarios → Saldo actual.',
      coalesce(a.codigo, 's/c'), a.nombre, coalesce(a.inhabilitado_motivo, 'sin motivo');
  end if;
  return new;
end $$;
drop trigger if exists t2_inhabilitado on movimientos_inventario;
create trigger t2_inhabilitado before insert on movimientos_inventario for each row execute function tg_articulo_inhabilitado();

create or replace function tg_compra_inhabilitado() returns trigger
language plpgsql as $$
declare a record;
begin
  if new.articulo_id is null or (tg_op = 'UPDATE' and new.articulo_id is not distinct from old.articulo_id) then return new; end if;
  select codigo, nombre, inhabilitado into a from articulos where id = new.articulo_id;
  if a.inhabilitado then raise exception 'El código % (%) está inhabilitado: no se puede pedir.', coalesce(a.codigo, 's/c'), a.nombre; end if;
  return new;
end $$;
drop trigger if exists t2_inhabilitado on compras_lineas;
create trigger t2_inhabilitado before insert or update of articulo_id on compras_lineas for each row execute function tg_compra_inhabilitado();

-- La vista de saldos muestra si está inhabilitado (se agregan columnas al final)
do $$
declare d text := pg_get_viewdef('v_saldos_articulo'::regclass);
begin
  if d !~ 'inhabilitado' then
    d := regexp_replace(d, 'AS costo_revisar\s+FROM', 'AS costo_revisar, a.inhabilitado, a.inhabilitado_motivo, a.inhabilitado_en
   FROM');
    execute 'create or replace view v_saldos_articulo as ' || d;
  end if;
end $$;

-- ------------------------------------------------- 2) Conteo con fecha de corte
alter table inv_tomas add column if not exists corte date;
comment on column inv_tomas.corte is 'Fecha de corte (051): el saldo del kardex se compara a esa fecha y el ajuste queda con esa fecha.';

create or replace function registrar_conteo_toma(p_linea uuid, p_fisico numeric, p_obs text) returns void
language plpgsql security definer set search_path = public as $$
declare l inv_toma_lineas; t inv_tomas;
begin
  if not tiene_permiso('bodega') then raise exception 'Solo bodega cuenta.'; end if;
  select * into l from inv_toma_lineas where id = p_linea;
  select * into t from inv_tomas where id = l.toma_id;
  if t.estado <> 'EN CONTEO' then raise exception 'El conteo ya no está abierto.'; end if;
  update inv_toma_lineas set fisico = p_fisico,
         calculado = case when p_fisico is null then null else _saldo_articulo(articulo_id, t.corte) end,
         fecha_conteo = case when p_fisico is null then null else coalesce(t.corte, (now() at time zone 'America/Guayaquil')::date) end,
         contado_por = case when p_fisico is null then null else coalesce(contado_por, _nombre_usuario()) end,
         observacion = nullif(trim(p_obs), '')
   where id = p_linea;
end $$;

-- Al aprobar un conteo con corte, el saldo del kardex se vuelve a tomar a la fecha de corte
do $$
declare d text := pg_get_functiondef('aprobar_toma(uuid, text, uuid[])'::regprocedure);
begin
  if d !~ 'corte' then
    d := replace(d, $x$  perform set_config('taller.ajuste', 'si', true);$x$,
      $x$  if t.corte is not null then
    update inv_toma_lineas set calculado = _saldo_articulo(articulo_id, t.corte), fecha_conteo = t.corte
     where toma_id = p_toma and fisico is not null;
  end if;
  perform set_config('taller.ajuste', 'si', true);$x$);
    execute d;
  end if;
end $$;

-- ------------------------------------------------- 3) Cargar un conteo formal (desde el editor SQL)
-- p: { nombre, fecha (corte), responsable,
--      contados:   [{cod, fisico, obs}],          ← solo artículos CONTABLES
--      inhabilitar:[{cod, obs}] }                  ← se inhabilitan y se cuentan en 0 (el ajuste se aprueba o rechaza)
-- Devuelve: toma_id, líneas, inhabilitados y los códigos que no se encontraron o no son contables.
create or replace function _cargar_conteo_formal(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_fecha date := (p->>'fecha')::date;
  v_toma uuid; x jsonb; a articulos; n int := 0; ninh int := 0;
  no_hay text[] := '{}'; no_cont text[] := '{}'; dup text[] := '{}';
begin
  if v_fecha is null then raise exception 'Falta la fecha de corte.'; end if;
  if exists (select 1 from inv_tomas where nombre = p->>'nombre' and estado <> 'ANULADO') then
    raise exception 'Ya existe el conteo “%”. Anúlelo primero si quiere volver a cargarlo.', p->>'nombre';
  end if;
  if mes_cerrado(v_fecha) then raise exception 'El mes de % está cerrado. Reábralo primero.', v_fecha; end if;
  insert into inv_tomas (fecha, corte, nombre, responsable, ciego, estado, creado_por_texto, enviado_por, enviado_fecha)
  values (v_fecha, v_fecha, p->>'nombre', coalesce(p->>'responsable', 'Bodega'), false, 'POR APROBAR', 'Carga del conteo formal', coalesce(p->>'responsable', 'Bodega'), current_date)
  returning id into v_toma;

  for x in select * from jsonb_array_elements(coalesce(p->'contados', '[]')) loop
    select * into a from articulos where upper(trim(codigo)) = upper(trim(x->>'cod')) and not anulado limit 1;
    if a.id is null then no_hay := no_hay || (x->>'cod'); continue; end if;
    if a.tipo <> 'CONTABLE' then no_cont := no_cont || (x->>'cod'); continue; end if;
    insert into inv_toma_lineas (toma_id, articulo_id, fisico, calculado, fecha_conteo, contado_por, observacion)
    values (v_toma, a.id, (x->>'fisico')::numeric, _saldo_articulo(a.id, v_fecha), v_fecha, coalesce(p->>'responsable', 'Bodega'), nullif(x->>'obs', ''))
    on conflict (toma_id, articulo_id) do nothing;
    if found then n := n + 1; else dup := dup || (x->>'cod'); end if;
  end loop;

  for x in select * from jsonb_array_elements(coalesce(p->'inhabilitar', '[]')) loop
    select * into a from articulos where upper(trim(codigo)) = upper(trim(x->>'cod')) and not anulado limit 1;
    if a.id is null then no_hay := no_hay || (x->>'cod'); continue; end if;
    update articulos set inhabilitado = true, inhabilitado_en = now(),
           inhabilitado_motivo = coalesce(inhabilitado_motivo, p->>'nombre' || ': inhabilitar (anotado NO en la hoja)')
     where id = a.id and not inhabilitado;
    ninh := ninh + 1;
    if a.tipo = 'CONTABLE' then
      insert into inv_toma_lineas (toma_id, articulo_id, fisico, calculado, fecha_conteo, contado_por, observacion)
      values (v_toma, a.id, 0, _saldo_articulo(a.id, v_fecha), v_fecha, coalesce(p->>'responsable', 'Bodega'),
              'INHABILITAR: queda en 0' || coalesce(' — ' || nullif(x->>'obs', ''), ''))
      on conflict (toma_id, articulo_id) do nothing;
      if found then n := n + 1; end if;
    end if;
  end loop;

  return jsonb_build_object('toma_id', v_toma, 'lineas', n, 'inhabilitados', ninh,
    'no_encontrados', to_jsonb(no_hay), 'no_contables', to_jsonb(no_cont), 'repetidos', to_jsonb(dup),
    'con_diferencia', (select count(*) from inv_toma_lineas where toma_id = v_toma and round(fisico - coalesce(calculado, 0), 3) <> 0));
end $$;
comment on function _cargar_conteo_formal(jsonb) is 'Carga un conteo formal con fecha de corte (051). Solo desde el editor SQL; queda POR APROBAR.';
revoke all on function _cargar_conteo_formal(jsonb) from public, anon, authenticated;
