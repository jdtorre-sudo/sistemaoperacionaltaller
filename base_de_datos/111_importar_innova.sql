set client_min_messages = warning;
-- =====================================================================
-- 111 · Importar OT cerradas del Innova
-- Pantalla Maestros → Importar del Innova (solo el maestro): se sube el
-- Excel "trabajos" del Innova, se revisa una vista previa y se importan
-- las OT ya cerradas, con sus trabajos y técnicos, para tener los
-- indicadores del mes en el sistema.
--  · OT con número INN-<orden del Innova>: subir el mismo archivo otra vez
--    no duplica nada.
--  · Carros: por el código de la unidad (DISCO). Si no existe, la OT no se
--    importa y sale en la lista para crearla.
--  · Técnicos: el maestro elige a qué técnico del sistema corresponde cada
--    código del Innova; queda guardado para el próximo mes (innova_tecnicos).
--  · Trabajos: primero por código del tempario, luego por nombre igual; si
--    no hay, se guarda tal cual en la cápsula oculta "Histórico Innova"
--    (no aparece al crear OT nuevas, pero cuenta en los indicadores).
--  · Horas: las nominales del Innova. Fecha del trabajo: el cierre de la OT.
--    El precio del Innova queda solo como referencia en la observación.
--  · No avisa a nadie, no manda nada a SID ni marca llamados como llegados.
-- Se puede correr más de una vez.
-- =====================================================================

-- Equivalencia de técnicos Innova → sistema
create table if not exists innova_tecnicos (
  codigo text primary key,
  nombre_innova text,
  tecnico_id uuid references tecnicos(id),
  actualizado_en timestamptz not null default now(),
  actualizado_por uuid
);
alter table innova_tecnicos enable row level security;
drop policy if exists maestro_todo on innova_tecnicos;
create policy maestro_todo on innova_tecnicos for all to authenticated using (es_maestro()) with check (es_maestro());
drop trigger if exists t0_sin_borrar on innova_tecnicos;
create trigger t0_sin_borrar before delete on innova_tecnicos for each row execute function tg_prohibir_borrado();
comment on table innova_tecnicos is 'Qué técnico del sistema es cada código de técnico del Innova (para importar OT del Innova). Sin técnico = esas líneas entran sin técnico.';

-- Texto comparable: mayúsculas, sin tildes ni espacios dobles
create or replace function _innova_norm(t text) returns text language sql immutable as $$
  select translate(upper(regexp_replace(trim(coalesce(t, '')), '\s+', ' ', 'g')), 'ÁÉÍÓÚÜÑ', 'AEIOUUN')
$$;
-- Código de unidad comparable: letras + número sin ceros a la izquierda (DP061 = DP0061 = DP-61)
create or replace function _innova_disco(t text) returns text language sql immutable as $$
  select regexp_replace(upper(regexp_replace(coalesce(t, ''), '[^A-Za-z0-9]', '', 'g')), '([A-Z]*)0*([0-9]+)$', '\1\2')
$$;


-- Busca (o crea, si p_crear) el trabajo del catálogo que corresponde a una línea del Innova.
-- Devuelve el id y cómo se encontró: 'codigo', 'nombre' o 'innova' (histórico).
create or replace function _innova_intervencion(p_taller text, p_equipo text, p_codigo text, p_desc text, p_horas numeric, p_crear boolean,
                                                out id uuid, out como text)
language plpgsql security definer set search_path = public as $$
declare v_sis uuid;
begin
  -- 1) mismo código en el tempario activo del taller
  if coalesce(trim(p_codigo), '') <> '' then
    select i.id into id from intervenciones i join sistemas s on s.id = i.sistema_id
     where s.taller = p_taller and coalesce(s.equipo, 'camion') = p_equipo and s.activo and i.activo
       and upper(trim(i.codigo)) = upper(trim(p_codigo)) order by i.orden limit 1;
    if id is not null then como := 'codigo'; return; end if;
  end if;
  -- 2) mismo nombre
  select i.id into id from intervenciones i join sistemas s on s.id = i.sistema_id
   where s.taller = p_taller and coalesce(s.equipo, 'camion') = p_equipo and s.activo and i.activo
     and _innova_norm(i.nombre) = _innova_norm(p_desc) order by i.orden limit 1;
  if id is not null then como := 'nombre'; return; end if;
  -- 3) histórico Innova (cápsula oculta: no aparece al crear OT nuevas)
  como := 'innova';
  select s.id into v_sis from sistemas s where s.nombre = 'Histórico Innova' and s.taller = p_taller and coalesce(s.equipo, 'camion') = p_equipo;
  if v_sis is not null then
    -- (en el catálogo el nombre no se repite dentro de una cápsula: se busca por nombre)
    select i.id into id from intervenciones i
     where i.sistema_id = v_sis and lower(i.nombre) = lower(left(coalesce(nullif(trim(p_desc), ''), 'Trabajo del Innova'), 300)) limit 1;
  end if;
  if id is not null or not p_crear then return; end if;
  if v_sis is null then
    insert into sistemas (nombre, taller, equipo, activo, orden, aplica_complejidad, descripcion)
    values ('Histórico Innova', p_taller, p_equipo, false, 999, false, 'Trabajos importados del Innova que no tienen uno igual en el tempario. Oculta: no se usa en OT nuevas.')
    returning sistemas.id into v_sis;
  end if;
  insert into intervenciones (sistema_id, nombre, codigo, horas_estandar, activo, grupo, nota)
  values (v_sis, left(coalesce(nullif(trim(p_desc), ''), 'Trabajo del Innova'), 300), 'INN-' || coalesce(trim(p_codigo), ''),
          greatest(coalesce(p_horas, 0), 0), true, 'Innova', 'Importado del Innova')
  returning intervenciones.id into id;
end $$;
revoke execute on function _innova_intervencion(text, text, text, text, numeric, boolean) from public, anon, authenticated;

-- Líneas del Excel (las arma la pantalla)
create or replace function _innova_lineas(p jsonb)
returns table (orden text, tipo text, fecha_ot timestamptz, fecha_cierre timestamptz, disco text, chofer text, asesor text, codigo text,
               descripcion text, cant numeric, precio numeric, total numeric, tec text, tecnico text, horas numeric, estado text, fila int)
language sql immutable as $$
  select x.orden, x.tipo, x.fecha_ot, x.fecha_cierre, x.disco, x.chofer, x.asesor, x.codigo, x.descripcion, x.cant, x.precio, x.total,
         nullif(trim(x.tec), ''), x.tecnico, x.horas, x.estado, (row_number() over ())::int
    from jsonb_to_recordset(p) as x(orden text, tipo text, fecha_ot timestamptz, fecha_cierre timestamptz, disco text, chofer text, asesor text,
         codigo text, descripcion text, cant numeric, precio numeric, total numeric, tec text, tecnico text, horas numeric, estado text)
$$;

-- Técnico sugerido para un código del Innova: lo guardado, el mismo código, o el nombre
create or replace function _innova_sugerir_tecnico(p_tec text, p_nombre text, out tecnico_id uuid, out fuente text)
language plpgsql stable security definer set search_path = public as $$
declare v_pal text[]; v_n int;
begin
  select m.tecnico_id into tecnico_id from innova_tecnicos m where m.codigo = p_tec;
  if found then fuente := 'guardado'; return; end if;
  select t.id into tecnico_id from tecnicos t where t.activo and upper(trim(t.codigo)) = upper(trim(p_tec)) limit 1;
  if tecnico_id is not null then fuente := 'codigo'; return; end if;
  v_pal := array(select w from unnest(string_to_array(_innova_norm(p_nombre), ' ')) w where length(w) > 2);
  if coalesce(array_length(v_pal, 1), 0) = 0 then return; end if;
  select count(*), min(t.id::text)::uuid into v_n, tecnico_id from tecnicos t
   where t.activo and (select bool_and(position(w in _innova_norm(t.nombres)) > 0) from unnest(v_pal) w);
  if v_n = 1 then fuente := 'nombre'; else tecnico_id := null; end if;
end $$;
revoke execute on function _innova_sugerir_tecnico(text, text) from public, anon, authenticated;

-- Vista previa: no guarda nada
create or replace function innova_previa(p_lineas jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb;
begin
  if not es_maestro() then raise exception 'Solo el maestro importa OT del Innova.'; end if;
  with l as (select * from _innova_lineas(p_lineas)),
  o as (select l.orden, min(l.disco) disco, min(l.tipo) tipo, max(l.fecha_cierre) cierre,
               (select v.id from vehiculos v where _innova_disco(v.codigo) = _innova_disco(min(l.disco)) limit 1) vehiculo_id,
               exists (select 1 from ordenes_trabajo ot where ot.numero = 'INN-' || l.orden) ya
          from l group by l.orden),
  lt as (select l.*, o.vehiculo_id, case when l.tipo = 'SOLDADURA' then 'soldadura' else 'mecanica' end taller,
                case when o.vehiculo_id is not null and coalesce(_es_montacargas(o.vehiculo_id), false) then 'montacargas' else 'camion' end equipo
           from l join o using (orden) where not o.ya and o.cierre is not null and o.vehiculo_id is not null),
  tr as (select distinct taller, equipo, codigo, descripcion from lt),
  trm as (select tr.*, (_innova_intervencion(taller, equipo, codigo, descripcion, 0, false)).como from tr),
  tc as (select l.tec, min(l.tecnico) nombre, count(*) lineas, sum(coalesce(l.horas, 0)) horas from l where l.tec is not null group by l.tec)
  select jsonb_build_object(
    'ots', (select count(*) from o),
    'lineas', (select count(*) from l),
    'ya_importadas', (select count(*) from o where ya),
    'abiertas', (select coalesce(jsonb_agg(orden order by orden), '[]') from o where not ya and cierre is null),
    'sin_carro', (select coalesce(jsonb_agg(jsonb_build_object('disco', disco, 'ots', n) order by disco), '[]')
                    from (select disco, count(*) n from o where not ya and cierre is not null and vehiculo_id is null group by disco) z),
    'a_importar', (select count(*) from o where not ya and cierre is not null and vehiculo_id is not null),
    'trabajos', (select jsonb_build_object('codigo', count(*) filter (where lt.como = 'codigo'), 'nombre', count(*) filter (where lt.como = 'nombre'),
                         'innova', count(*) filter (where lt.como = 'innova'))
                   from (select x.* , m.como from lt x join trm m on m.taller = x.taller and m.equipo = x.equipo
                          and m.codigo is not distinct from x.codigo and m.descripcion is not distinct from x.descripcion) lt),
    'trabajos_distintos', (select jsonb_build_object('codigo', count(*) filter (where como = 'codigo'), 'nombre', count(*) filter (where como = 'nombre'),
                         'innova', count(*) filter (where como = 'innova')) from trm),
    'horas', (select coalesce(sum(horas), 0) from lt),
    'tecnicos', (select coalesce(jsonb_agg(jsonb_build_object('codigo', tc.tec, 'nombre', tc.nombre, 'lineas', tc.lineas, 'horas', tc.horas,
                         'tecnico_id', s.tecnico_id, 'fuente', s.fuente) order by tc.lineas desc), '[]')
                   from tc cross join lateral _innova_sugerir_tecnico(tc.tec, tc.nombre) s)
  ) into r;
  return r;
end $$;
revoke execute on function innova_previa(jsonb) from public, anon;
grant execute on function innova_previa(jsonb) to authenticated;

-- Importa un lote de líneas (la pantalla manda de a pocas OT para no pasar el tiempo límite)
create or replace function innova_importar(p_lineas jsonb, p_tecnicos jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_o record; v_l record; v_ot uuid; v_tr uuid; v_int record; v_tec uuid; v_eq text; v_taller text;
        n_ot int := 0; n_tr int := 0; n_ya int := 0; n_sin int := 0; n_ab int := 0; n_cod int := 0; n_nom int := 0; n_inn int := 0; n_sintec int := 0;
begin
  if not es_maestro() then raise exception 'Solo el maestro importa OT del Innova.'; end if;
  perform set_config('taller.importando', 'innova', true);
  -- guarda la equivalencia de técnicos elegida en la pantalla
  insert into innova_tecnicos (codigo, nombre_innova, tecnico_id, actualizado_en, actualizado_por)
  select k, (select min(tecnico) from _innova_lineas(p_lineas) where tec = k), nullif(v, '')::uuid, now(), usuario_actual()
    from jsonb_each_text(coalesce(p_tecnicos, '{}')) as e(k, v)
  on conflict (codigo) do update set tecnico_id = excluded.tecnico_id, nombre_innova = coalesce(excluded.nombre_innova, innova_tecnicos.nombre_innova),
     actualizado_en = now(), actualizado_por = excluded.actualizado_por;

  for v_o in select l.orden, min(l.disco) disco, min(l.tipo) tipo, min(l.fecha_ot) apertura, max(l.fecha_cierre) cierre,
                    min(l.chofer) chofer, min(l.asesor) asesor
               from _innova_lineas(p_lineas) l group by l.orden order by l.orden loop
    if exists (select 1 from ordenes_trabajo where numero = 'INN-' || v_o.orden) then n_ya := n_ya + 1; continue; end if;
    if v_o.cierre is null then n_ab := n_ab + 1; continue; end if;
    select id into v_ot from vehiculos where _innova_disco(codigo) = _innova_disco(v_o.disco) limit 1;
    if v_ot is null then n_sin := n_sin + 1; continue; end if;
    v_eq := case when coalesce(_es_montacargas(v_ot), false) then 'montacargas' else 'camion' end;
    v_taller := case when v_o.tipo = 'SOLDADURA' then 'soldadura' else 'mecanica' end;
    insert into ordenes_trabajo (numero, vehiculo_id, motivo_ingreso, estado, fecha_apertura, observaciones_recepcion)
    values ('INN-' || v_o.orden, v_ot, 'correctivo', 'en_reparacion', coalesce(v_o.apertura, v_o.cierre),
            'Importada del Innova: OT ' || v_o.orden || ' (' || lower(coalesce(v_o.tipo, 'normal')) || ')'
            || coalesce(' · asesor ' || nullif(v_o.asesor, ''), '') || coalesce(' · chofer ' || nullif(v_o.chofer, ''), ''))
    returning id into v_ot;
    for v_l in select * from _innova_lineas(p_lineas) l where l.orden = v_o.orden order by l.fila loop
      select * into v_int from _innova_intervencion(v_taller, v_eq, v_l.codigo, v_l.descripcion, v_l.horas, true);
      if v_int.como = 'codigo' then n_cod := n_cod + 1; elsif v_int.como = 'nombre' then n_nom := n_nom + 1; else n_inn := n_inn + 1; end if;
      insert into ot_trabajos (orden_trabajo_id, intervencion_id, cantidad, modo_horas, origen, estado, motivo_no_realizado,
                               horas_estandar, terminado_en, observacion)
      values (v_ot, v_int.id, greatest(coalesce(v_l.cant, 1), 1), 'tempario', 'preventivo',
              case when v_l.estado = 'A' then 'no_realizado' else 'terminado' end,
              case when v_l.estado = 'A' then 'Quedó abierto en el Innova' end,
              coalesce(v_l.horas, 0), v_o.cierre,
              'Innova: ' || coalesce(nullif(v_l.codigo, ''), 's/c') || ' ' || coalesce(v_l.descripcion, '')
              || case when coalesce(v_l.total, 0) > 0 then ' · precio de referencia $' || to_char(v_l.total, 'FM999990.00') else '' end)
      returning id into v_tr;
      n_tr := n_tr + 1;
      v_tec := null;
      if v_l.tec is not null then select tecnico_id into v_tec from innova_tecnicos where codigo = v_l.tec; end if;
      if v_tec is not null then
        insert into ot_trabajo_tecnicos (trabajo_id, tecnico_id, porcentaje) values (v_tr, v_tec, 100);
      else n_sintec := n_sintec + 1; end if;
    end loop;
    update ordenes_trabajo set estado = 'entregado', fecha_cierre = v_o.cierre where id = v_ot;
    n_ot := n_ot + 1;
  end loop;
  return jsonb_build_object('importadas', n_ot, 'trabajos', n_tr, 'ya_estaban', n_ya, 'sin_carro', n_sin, 'abiertas', n_ab,
                            'por_codigo', n_cod, 'por_nombre', n_nom, 'historico', n_inn, 'sin_tecnico', n_sintec);
end $$;
revoke execute on function innova_importar(jsonb, jsonb) from public, anon;
grant execute on function innova_importar(jsonb, jsonb) to authenticated;

-- Al importar no se marcan como "llegó" los llamados pendientes de hoy
create or replace function public.tg_ot_cierra_llamado() returns trigger
language plpgsql security definer set search_path to 'public' as $f$
begin
  if coalesce(current_setting('taller.importando', true), '') = 'innova' then return null; end if;  -- 111
  update llamados_taller set estado = 'llego', orden_trabajo_id = new.id where vehiculo_id = new.vehiculo_id and estado = 'pendiente';
  return null;
end $f$;

-- Al importar se respetan las horas y la fecha de cierre del Innova (el resto, igual que siempre)
CREATE OR REPLACE FUNCTION public.tg_ot_trabajo()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $f$
declare v_sis sistemas; v_int intervenciones; v_el elementos; v_com complejidades; v_h numeric;  -- 094: horas del tempario según la marca (Hangcha 4x4)
  v_imp boolean := coalesce(current_setting('taller.importando', true), '') = 'innova';  -- 111
  v_h_imp numeric := new.horas_estandar; v_t_imp timestamptz := new.terminado_en;
begin
  if tg_op = 'UPDATE' then new.modo_horas := old.modo_horas; end if;   -- el modo no cambia después de creado
  if tg_op = 'INSERT' or new.intervencion_id is distinct from old.intervencion_id or new.elemento_id is distinct from old.elemento_id then
    select * into v_int from intervenciones where id = new.intervencion_id;
    select * into v_sis from sistemas where id = v_int.sistema_id;
    if v_int.id is null then raise exception 'Intervención no encontrada.'; end if;
    if tg_op = 'INSERT' and not v_int.activo then raise exception 'La intervención "%" está desactivada en el catálogo.', v_int.nombre; end if;
    new.sistema_id := v_sis.id; new.taller := v_sis.taller; new.sistema_nombre := v_sis.nombre;
    v_h := v_int.horas_estandar;
    if v_int.horas_4x4 is not null and exists (select 1 from ordenes_trabajo o join vehiculos ve on ve.id = o.vehiculo_id
                                               where o.id = new.orden_trabajo_id and ve.marca ~* 'hangcha|4\s*x\s*4') then
      v_h := v_int.horas_4x4;
    end if;
    new.intervencion_nombre := v_int.nombre; new.horas_tempario := v_h;
    new.horas_unitarias := case when new.modo_horas = 'bloques' then round(parametro_num('minutos_bloque_trabajo', 30) / 60.0, 3) else v_h end;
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
    if new.cantidad <> round(new.cantidad) then raise exception 'El tiempo va en número de veces enteras (1, 2, 3…).'; end if;
    if new.estado = 'terminado' and new.cantidad = 0 then
      raise exception 'Registre el tiempo del trabajo #% (cuántas veces de 10 minutos tomó) antes de marcarlo terminado.', new.numero_linea;
    end if;
    new.complejidad_id := null; new.complejidad_nombre := null; new.multiplicador := 1;
    -- Tope: si pasa el tiempo del tempario sin una novedad (imprevisto) aprobada en el trabajo, solo se le reconoce el tempario
    new.horas_registradas := round(new.horas_unitarias * new.cantidad, 2);
    new.excede_sin_novedad := coalesce(new.horas_tempario, 0) > 0 and new.horas_registradas > new.horas_tempario
      and not exists (select 1 from ot_imprevistos im where im.trabajo_id = new.id and not im.anulado and im.estado = 'aprobado');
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
  new.horas_estandar := case when new.modo_horas = 'bloques' and new.excede_sin_novedad then new.horas_tempario
                             else round(new.horas_unitarias * new.cantidad * new.multiplicador, 2) end;
  if new.taller <> 'soldadura' then new.material_base := null; end if;
  if new.estado = 'terminado' and (tg_op = 'INSERT' or old.estado <> 'terminado') then
    new.terminado_en := now(); new.terminado_por := usuario_actual();
  elsif new.estado <> 'terminado' then
    new.terminado_en := null; new.terminado_por := null;
  end if;
  -- 111: al importar OT cerradas del Innova se respetan las horas nominales y la fecha de cierre de allá
  if v_imp and tg_op = 'INSERT' then
    if v_h_imp is not null then
      new.horas_estandar := v_h_imp; new.horas_tempario := v_h_imp;
      new.horas_unitarias := round(v_h_imp / greatest(new.cantidad, 1), 3);
    end if;
    if new.estado = 'terminado' and v_t_imp is not null then new.terminado_en := v_t_imp; end if;
  end if;
  return new;
end $f$;

notify pgrst, 'reload schema';
select 'Listo 111: importar OT del Innova' as resultado;
