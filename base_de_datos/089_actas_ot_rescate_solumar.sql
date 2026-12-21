set client_min_messages = warning;
-- =====================================================================================================
-- 089: tanda de mejoras
--   A) Los controlistas (y quien hace actas) pueden EDITAR un acta de entrega o recepción: kilometraje,
--      combustible, observaciones y accesorios. Siempre con una observación que explica el cambio; cada
--      edición queda guardada (antes y después) en actas_ediciones.
--   B) OT: los trabajos se registran en veces de 10 minutos (antes bloques de 0:30). El acta de entrega
--      ya no es obligatoria para cerrar. El control de calidad solo es obligatorio si la OT tiene trabajos
--      de suspensión, frenos o embrague (parámetro ot_calidad_obligatoria).
--   C) Tipo de OT «Rescate»: al abrirla se crea el rescate ligado (ubicación, falla, técnicos, bitácora,
--      repuestos y cierre) y la OT se ve en color naranja, como los rentados en violeta.
--   D) Rol «Administrativo Solumar»: ve y revisa las revisiones 360 de los montacargas.
-- Nada se borra. Se puede correr varias veces.
-- =====================================================================================================

-- ------------------------------------------------------------------ A) Edición de actas
create table if not exists actas_ediciones (
  id               uuid primary key default gen_random_uuid(),
  tipo             text not null check (tipo in ('entrega','recepcion')),
  acta_id          uuid not null,
  observacion      text not null check (length(trim(observacion)) >= 5),
  antes            jsonb not null,
  despues          jsonb not null,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id) default usuario_actual(),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);
comment on table actas_ediciones is 'Cada corrección de un acta de entrega o recepción: quién, cuándo, por qué (observación) y los datos antes y después.';
create index if not exists actas_ediciones_acta on actas_ediciones (acta_id, creado_en desc);
alter table actas_ediciones enable row level security;
revoke insert, update, delete on actas_ediciones from anon, authenticated;
grant select on actas_ediciones to authenticated;
drop policy if exists leer on actas_ediciones;
create policy leer on actas_ediciones for select to authenticated
  using (tiene_permiso('actas') or tiene_permiso('operar_ot') or rol_actual() in ('coordinador_flota','gerente'));

-- p = { lectura, combustible, observaciones, checklist: [{item_checklist_id, resultado, observacion}] }
create or replace function editar_acta(p_tipo text, p_id uuid, p jsonb, p_observacion text) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_tabla text := case p_tipo when 'entrega' then 'actas_entrega' when 'recepcion' then 'actas_recepcion' end;
  v_chk text := case p_tipo when 'entrega' then 'checklist_entrega' else 'checklist_recepcion' end;
  v_fk text := case p_tipo when 'entrega' then 'acta_entrega_id' else 'acta_recepcion_id' end;
  v_acta jsonb; v_antes jsonb; v_despues jsonb; v_lec numeric; v_comb text; x jsonb; v_res text; v_ant text;
begin
  if v_tabla is null then raise exception 'Tipo de acta no válido.'; end if;
  if not (tiene_permiso('actas') or tiene_permiso('operar_ot')) then raise exception 'Solo quien hace actas puede editarlas.'; end if;
  if length(trim(coalesce(p_observacion, ''))) < 5 then raise exception 'Escriba una observación que explique la corrección (mínimo 5 letras).'; end if;
  execute format('select to_jsonb(a) from %I a where id = $1 for update', v_tabla) into v_acta using p_id;
  if v_acta is null then raise exception 'Acta no encontrada.'; end if;
  if (v_acta->>'anulado')::boolean then raise exception 'El acta está anulada: no se puede editar.'; end if;

  execute format('select jsonb_agg(jsonb_build_object(''item_checklist_id'', item_checklist_id, ''resultado'', resultado, ''observacion'', observacion) order by item_checklist_id) from %I where %I = $1', v_chk, v_fk)
    into x using p_id;
  v_antes := jsonb_build_object('lectura', v_acta->'lectura', 'combustible', v_acta->'combustible', 'observaciones', v_acta->'observaciones', 'checklist', coalesce(x, '[]'));

  v_lec := coalesce(_num(p->>'lectura'), (v_acta->>'lectura')::numeric);
  if v_lec < 0 then raise exception 'El kilometraje no puede ser negativo.'; end if;
  v_comb := coalesce(nullif(p->>'combustible', ''), v_acta->>'combustible');
  if v_comb not in ('E','1/4','1/2','3/4','F') then raise exception 'Combustible no válido.'; end if;
  execute format('update %I set lectura = $2, combustible = $3, observaciones = $4 where id = $1', v_tabla)
    using p_id, v_lec, v_comb, case when p ? 'observaciones' then nullif(trim(p->>'observaciones'), '') else v_acta->>'observaciones' end;

  for x in select * from jsonb_array_elements(coalesce(p->'checklist', '[]')) loop
    v_res := x->>'resultado';
    if v_res not in ('ok','falta','danado') then raise exception 'Estado de accesorio no válido.'; end if;
    execute format('select resultado from %I where %I = $1 and item_checklist_id = $2', v_chk, v_fk) into v_ant using p_id, (x->>'item_checklist_id')::uuid;
    if v_ant is null then
      execute format('insert into %I (%I, item_checklist_id, resultado, observacion) values ($1, $2, $3, $4)', v_chk, v_fk)
        using p_id, (x->>'item_checklist_id')::uuid, v_res, nullif(trim(x->>'observacion'), '');
    else
      execute format('update %I set resultado = $3, observacion = $4 where %I = $1 and item_checklist_id = $2 and (resultado, coalesce(observacion, '''')) is distinct from ($3, coalesce($4, ''''))', v_chk, v_fk)
        using p_id, (x->>'item_checklist_id')::uuid, v_res, nullif(trim(x->>'observacion'), '');
    end if;
    -- En la recepción: si el accesorio ya está bien, la novedad (descuento) pendiente de ese accesorio se anula
    if p_tipo = 'recepcion' and v_res = 'ok' and coalesce(v_ant, '') <> 'ok' then
      update actas_novedades set anulado = true, anulado_motivo = 'Acta corregida: ' || trim(p_observacion)
       where acta_recepcion_id = p_id and tipo = 'accesorio' and item_checklist_id = (x->>'item_checklist_id')::uuid
         and not anulado and descuento = 'pendiente';
    end if;
  end loop;

  execute format('select jsonb_agg(jsonb_build_object(''item_checklist_id'', item_checklist_id, ''resultado'', resultado, ''observacion'', observacion) order by item_checklist_id) from %I where %I = $1', v_chk, v_fk)
    into x using p_id;
  execute format('select jsonb_build_object(''lectura'', lectura, ''combustible'', combustible, ''observaciones'', observaciones) from %I where id = $1', v_tabla) into v_despues using p_id;
  v_despues := v_despues || jsonb_build_object('checklist', coalesce(x, '[]'));
  if v_despues = v_antes then raise exception 'No cambió ningún dato del acta.'; end if;
  insert into actas_ediciones (tipo, acta_id, observacion, antes, despues) values (p_tipo, p_id, trim(p_observacion), v_antes, v_despues);
end $$;
revoke all on function editar_acta(text, uuid, jsonb, text) from public, anon;
grant execute on function editar_acta(text, uuid, jsonb, text) to authenticated;

-- ------------------------------------------------------------------ B) OT: veces de 10 minutos, acta y calidad
insert into configuracion (clave, valor, tipo_dato, descripcion) values
 ('ot_calidad_obligatoria', 'SUSPENSION,FRENO,EMBRAGUE', 'texto',
  'OT: el control de calidad solo es obligatorio para cerrar si hay trabajos cuyo sistema, elemento o intervención contenga alguna de estas palabras (separadas por coma).')
on conflict (clave) do nothing;
update configuracion set valor = '10', descripcion = 'Trabajos en la OT: minutos de cada vez que se registra (cada trabajo = número de veces × estos minutos).'
 where clave = 'minutos_bloque_trabajo' and valor = '30';

-- Las horas de cada vez se guardan con 3 decimales (10 min = 0,167 h; 6 veces = 1:00 exacta)
do $$
declare v text;
begin
  select pg_get_functiondef('tg_ot_trabajo'::regproc) into v;
  v := replace(v, 'round(parametro_num(''minutos_bloque_trabajo'', 30) / 60.0, 2)', 'round(parametro_num(''minutos_bloque_trabajo'', 30) / 60.0, 3)');
  v := replace(v, 'Registre el tiempo del trabajo #% (bloques de 0:30) antes de marcarlo terminado.', 'Registre el tiempo del trabajo #% (cuántas veces de 10 minutos tomó) antes de marcarlo terminado.');
  v := replace(v, 'Los bloques de tiempo van en números enteros (1, 2, 3…).', 'El tiempo va en número de veces enteras (1, 2, 3…).');
  execute v;
end $$;

-- ¿La OT tiene trabajos que exigen control de calidad (suspensión, frenos, embrague)?
create or replace function _ot_exige_calidad(p_ot uuid, p_taller text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from ot_trabajos t,
           unnest(string_to_array(upper(coalesce((select valor from configuracion where clave = 'ot_calidad_obligatoria'), 'SUSPENSION,FRENO,EMBRAGUE')), ',')) w
     where t.orden_trabajo_id = p_ot and not t.anulado and t.estado <> 'no_realizado' and t.taller = p_taller
       and length(trim(w)) > 0
       and translate(upper(coalesce(t.sistema_nombre, '') || ' ' || coalesce(t.elemento_nombre, '') || ' ' || coalesce(t.intervencion_nombre, '')), 'ÁÉÍÓÚÜ', 'AEIOUU')
           like '%' || translate(trim(w), 'ÁÉÍÓÚÜ', 'AEIOUU') || '%')
$$;
grant execute on function _ot_exige_calidad(uuid, text) to authenticated;

create or replace function condiciones_cierre_ot(p_ot uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  with o as (select * from ordenes_trabajo where id = p_ot),
  t as (select taller, count(*) filter (where estado in ('pendiente','en_proceso')) as abiertos, count(*) filter (where estado <> 'no_realizado') as hechos
          from ot_trabajos where orden_trabajo_id = p_ot and not anulado group by taller)
  select jsonb_build_array(
    jsonb_build_object('k', 'trabajos', 'n', 'Trabajos terminados o no realizados', 'ok', coalesce((select sum(abiertos) from t), 0) = 0),
    jsonb_build_object('k', 'chofer', 'n', 'Solicitud del chofer resuelta', 'ok', not exists (select 1 from ot_solicitudes where orden_trabajo_id = p_ot and not anulado and estado = 'pendiente')),
    jsonb_build_object('k', 'algo', 'n', 'Al menos un trabajo o una inspección', 'ok', exists (select 1 from ot_trabajos where orden_trabajo_id = p_ot and not anulado) or exists (select 1 from ot_inspecciones where orden_trabajo_id = p_ot and not anulado)),
    jsonb_build_object('k', 'terceros', 'n', 'Terceros retornados, facturados o anulados', 'ok', not exists (select 1 from ot_terceros where orden_trabajo_id = p_ot and not anulado and estado in ('cotizando','aprobado','en_taller'))),
    -- 089: el control de calidad solo se exige con trabajos de suspensión, frenos o embrague
    jsonb_build_object('k', 'qc_mecanica', 'n', 'Control de calidad de mecánica aprobado (hay trabajos de suspensión, frenos o embrague)', 'aplica', _ot_exige_calidad(p_ot, 'mecanica'),
      'ok', not _ot_exige_calidad(p_ot, 'mecanica') or exists (select 1 from ot_control_calidad where orden_trabajo_id = p_ot and taller = 'mecanica' and resultado = 'aprobado' and not anulado)),
    jsonb_build_object('k', 'qc_soldadura', 'n', 'Control de calidad de soldadura aprobado (hay trabajos de suspensión, frenos o embrague)', 'aplica', _ot_exige_calidad(p_ot, 'soldadura'),
      'ok', not _ot_exige_calidad(p_ot, 'soldadura') or exists (select 1 from ot_control_calidad where orden_trabajo_id = p_ot and taller = 'soldadura' and resultado = 'aprobado' and not anulado)),
    -- 089: el acta de entrega ya no es obligatoria (se puede hacer igual)
    jsonb_build_object('k', 'acta', 'n', 'Acta de entrega (opcional)', 'aplica', false, 'ok', true)
  )
$$;

-- ------------------------------------------------------------------ C) Tipo de OT «Rescate»
alter table ordenes_trabajo drop constraint if exists ordenes_trabajo_motivo_ingreso_check;
alter table ordenes_trabajo add constraint ordenes_trabajo_motivo_ingreso_check
  check (motivo_ingreso in ('preventivo','correctivo','siniestro','llantas','fabricacion','renovado','inspeccion','rescate'));

-- Liga a la OT de rescate el rescate creado desde ella (ubicación, falla, técnicos, bitácora, repuestos y cierre).
create or replace function ligar_rescate_ot(p_ot uuid, p_rescate uuid) returns void
language plpgsql security definer set search_path = public as $$
declare v_ot ordenes_trabajo; v_r rescates;
begin
  if not tiene_permiso('operar_ot') then raise exception 'El rescate lo asigna el supervisor.'; end if;
  select * into v_ot from ordenes_trabajo where id = p_ot;
  select * into v_r from rescates where id = p_rescate;
  if v_ot.id is null or v_r.id is null then raise exception 'OT o rescate no encontrado.'; end if;
  if v_ot.motivo_ingreso <> 'rescate' then raise exception 'La % no es una OT de rescate.', v_ot.numero; end if;
  if v_r.vehiculo_id is distinct from v_ot.vehiculo_id then raise exception 'El rescate es de otra unidad.'; end if;
  if v_r.orden_trabajo_id is not null and v_r.orden_trabajo_id <> p_ot then raise exception 'Ese rescate ya está ligado a otra OT.'; end if;
  if exists (select 1 from rescates where orden_trabajo_id = p_ot and id <> p_rescate and not anulado) then raise exception 'La OT ya tiene su rescate.'; end if;
  update rescates set orden_trabajo_id = p_ot where id = p_rescate;
end $$;
revoke all on function ligar_rescate_ot(uuid, uuid) from public, anon;
grant execute on function ligar_rescate_ot(uuid, uuid) to authenticated;

-- ------------------------------------------------------------------ D) Rol «Administrativo Solumar»
alter table usuarios drop constraint if exists usuarios_rol_check;
alter table usuarios add constraint usuarios_rol_check check (rol in ('maestro','gerente','supervisor','bodega','tecnico','compras','controlista','proveedor',
  'lider_taller','ventas','coordinador_flota','operador_montacargas','supervisor_montacargas','jefe_montacargas','analista','solumar'));
comment on column usuarios.rol is 'maestro | gerente (todo menos Maestros, usuarios y parámetros) | supervisor | bodega | tecnico | compras | controlista | proveedor | lider_taller | ventas | coordinador_flota (solo consulta) | operador_montacargas | supervisor_montacargas | jefe_montacargas | analista (analista de información: solo el tablero de costo por km y su reporte de OC y S3) | solumar (administrativo Solumar: ve y revisa las revisiones 360 de montacargas).';

alter table mc_inspecciones add column if not exists revisada_en timestamptz;
alter table mc_inspecciones add column if not exists revisada_por uuid references usuarios(id);
alter table mc_inspecciones add column if not exists revision_comentario text;
comment on column mc_inspecciones.revisada_en is 'Cuándo la revisó el administrativo de Solumar (o la supervisión de montacargas).';
comment on column mc_inspecciones.revision_comentario is 'Comentario de quien revisó la revisión 360.';

drop policy if exists leer on mc_inspecciones;
create policy leer on mc_inspecciones for select to authenticated
  using (tiene_permiso('montacargas') or tiene_permiso('operar_ot') or rol_actual() = 'solumar' or operador_id = usuario_actual() or asignado_id = usuario_actual());

create or replace function revisar_inspeccion_mc(p_id uuid, p_comentario text) returns void
language plpgsql security definer set search_path = public as $$
declare v mc_inspecciones;
begin
  if coalesce(rol_actual() <> 'solumar', true) and not tiene_permiso('montacargas') then
    raise exception 'Las revisiones 360 las revisa el administrativo de Solumar o la supervisión de montacargas.'; end if;
  select * into v from mc_inspecciones where id = p_id for update;
  if v.id is null then raise exception 'Revisión no encontrada.'; end if;
  if v.anulado then raise exception 'La revisión está anulada.'; end if;
  if v.revisada_en is not null then raise exception 'Esta revisión ya fue revisada.'; end if;
  update mc_inspecciones set revisada_en = now(), revisada_por = usuario_actual(), revision_comentario = nullif(trim(p_comentario), '') where id = p_id;
end $$;
revoke all on function revisar_inspeccion_mc(uuid, text) from public, anon;
grant execute on function revisar_inspeccion_mc(uuid, text) to authenticated;

-- Reglas comunes SOLO en la tabla nueva (no se vuelve a pasar por todas las tablas:
-- las de la SID usan otro tipo de id y su auditoría las rompería).
drop trigger if exists t0_sin_borrar on actas_ediciones;
create trigger t0_sin_borrar before delete on actas_ediciones for each row execute function tg_prohibir_borrado();
drop trigger if exists t1_columnas_comunes on actas_ediciones;
create trigger t1_columnas_comunes before insert or update on actas_ediciones for each row execute function tg_columnas_comunes();
drop trigger if exists t9_auditoria on actas_ediciones;
create trigger t9_auditoria after insert or update on actas_ediciones for each row execute function tg_auditoria();
notify pgrst, 'reload schema';

select 'Listo 089: edición de actas, OT (10 min, acta y calidad opcionales), OT de rescate y rol Solumar.' as resultado;
