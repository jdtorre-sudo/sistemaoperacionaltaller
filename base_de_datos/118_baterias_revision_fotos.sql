-- =====================================================================================================
-- 118 · Baterías: revisión de las fotos (decisión del dueño, dic-2026: «debe marcar que el número de la batería cuadre»).
--  · El supervisor, el maestro o el gerente mira cada foto (la de la batería instalada y la del casco) y marca si la
--    serie que se ve en la foto COINCIDE con la serie escrita.
--  · Nadie revisa su propia foto (salvo el maestro).
--  · Si NO coincide: se escribe qué se ve, sale un aviso al maestro y la batería queda marcada en rojo.
--    Se arregla subiendo una foto nueva (vuelve a quedar por revisar) o, si la serie estaba mal, anulando la línea
--    y despachando otra vez.
--  · La OT no se cierra hasta que las dos fotos de cada batería estén revisadas y coincidan.
--  Requiere el 117. Ejecutar una vez en Supabase → SQL Editor. Se puede repetir sin daño.
-- =====================================================================================================

alter table baterias_movimientos add column if not exists foto_instalada_por uuid references usuarios(id);
alter table baterias_movimientos add column if not exists foto_casco_por uuid references usuarios(id);
alter table baterias_movimientos add column if not exists rev_instalada text check (rev_instalada in ('coincide','no_coincide'));
alter table baterias_movimientos add column if not exists rev_instalada_por uuid references usuarios(id);
alter table baterias_movimientos add column if not exists rev_instalada_en timestamptz;
alter table baterias_movimientos add column if not exists rev_casco text check (rev_casco in ('coincide','no_coincide'));
alter table baterias_movimientos add column if not exists rev_casco_por uuid references usuarios(id);
alter table baterias_movimientos add column if not exists rev_casco_en timestamptz;
alter table baterias_movimientos add column if not exists rev_obs text;
comment on column baterias_movimientos.rev_instalada is '118: revisión de la foto instalada: coincide / no_coincide con la serie de la batería nueva (vacío = por revisar).';
comment on column baterias_movimientos.rev_casco is '118: revisión de la foto del casco: coincide / no_coincide con la serie del casco (vacío = por revisar).';

-- Quién puede revisar
create or replace function _revisa_baterias() returns boolean
language sql stable security definer set search_path = public as $$ select coalesce(rol_actual() in ('maestro','supervisor','gerente'), false) $$;

-- Foto instalada: guarda quién la subió y, si se cambia, vuelve a quedar por revisar
create or replace function foto_bateria_instalada(p_movimiento uuid, p_ruta text) returns void
language plpgsql security definer set search_path = public as $$
declare m baterias_movimientos; v_ot text;
begin
  if not (tiene_permiso('bodega') or tiene_permiso('operar_ot') or rol_actual() in ('tecnico','lider_taller') or es_maestro()) then raise exception 'Sin permiso.'; end if;
  if coalesce(p_ruta, '') = '' then raise exception 'Falta la foto.'; end if;
  select * into m from baterias_movimientos where id = p_movimiento and tipo = 'instalacion' and not anulado;
  if m.id is null then raise exception 'Instalación no encontrada.'; end if;
  if m.rev_instalada = 'coincide' then raise exception 'Esa foto ya fue revisada y coincide: no se cambia.'; end if;
  update baterias_movimientos set foto_instalada = p_ruta, foto_instalada_por = usuario_actual(),
         rev_instalada = null, rev_instalada_por = null, rev_instalada_en = null where id = m.id;
  select numero into v_ot from ordenes_trabajo where id = m.orden_trabajo_id;
  perform _notificar_rol(array['supervisor'], 'bateria_por_revisar', 'Batería por revisar en ' || coalesce(v_ot, 'la OT'),
    'Revise que la serie de la foto coincida con la escrita.', '/ot/' || m.orden_trabajo_id, 'batrev_' || m.orden_trabajo_id);
end $$;
grant execute on function foto_bateria_instalada(uuid, text) to authenticated;

-- Foto del casco: bodega puede cambiarla mientras no esté revisada como «coincide»
create or replace function foto_casco_bateria(p_movimiento uuid, p_ruta text) returns void
language plpgsql security definer set search_path = public as $$
declare m baterias_movimientos;
begin
  if not (tiene_permiso('bodega') or es_maestro()) then raise exception 'Solo bodega cambia la foto del casco.'; end if;
  if coalesce(p_ruta, '') = '' then raise exception 'Falta la foto.'; end if;
  select * into m from baterias_movimientos where id = p_movimiento and tipo = 'instalacion' and not anulado;
  if m.id is null then raise exception 'Instalación no encontrada.'; end if;
  if m.rev_casco = 'coincide' then raise exception 'Esa foto ya fue revisada y coincide: no se cambia.'; end if;
  update baterias_movimientos set foto_casco = p_ruta, foto_casco_por = usuario_actual(), rev_casco = null, rev_casco_por = null, rev_casco_en = null where id = m.id;
  update baterias_movimientos set foto_casco = p_ruta where ot_repuesto_id = m.ot_repuesto_id and tipo = 'retiro' and not anulado;
end $$;
grant execute on function foto_casco_bateria(uuid, text) to authenticated;

-- Revisar una foto: p_foto = 'instalada' o 'casco'; p_resultado = 'coincide' o 'no_coincide'
create or replace function revisar_foto_bateria(p_movimiento uuid, p_foto text, p_resultado text, p_obs text default null) returns void
language plpgsql security definer set search_path = public as $$
declare m baterias_movimientos; v_serie text; v_ot text; v_subio uuid;
begin
  if not _revisa_baterias() then raise exception 'Solo el supervisor, el maestro o el gerente revisan las fotos de baterías.'; end if;
  if p_foto not in ('instalada','casco') then raise exception 'Foto no válida.'; end if;
  if p_resultado not in ('coincide','no_coincide') then raise exception 'Resultado no válido.'; end if;
  if p_resultado = 'no_coincide' and coalesce(length(trim(p_obs)), 0) < 5 then raise exception 'Escriba qué se ve en la foto (la serie que aparece o por qué no se lee).'; end if;
  select * into m from baterias_movimientos where id = p_movimiento and tipo = 'instalacion' and not anulado for update;
  if m.id is null then raise exception 'Instalación no encontrada.'; end if;
  if p_foto = 'instalada' then
    if coalesce(m.foto_instalada, '') = '' then raise exception 'Todavía no hay foto de la batería instalada.'; end if;
    v_subio := m.foto_instalada_por;
  else
    if coalesce(m.foto_casco, '') = '' then raise exception 'No hay foto del casco.'; end if;
    v_subio := coalesce(m.foto_casco_por, m.creado_por);
  end if;
  if (case when p_foto = 'instalada' then m.rev_instalada else m.rev_casco end) = 'no_coincide' and not es_maestro() then
    raise exception 'Ya se marcó que no coincide: suba una foto nueva (o que el maestro lo revise).';
  end if;
  if (case when p_foto = 'instalada' then m.rev_instalada else m.rev_casco end) = 'coincide' then raise exception 'Esa foto ya fue revisada y coincide.'; end if;
  if v_subio is not distinct from usuario_actual() and not es_maestro() then raise exception 'No puede revisar una foto que usted mismo subió: que la revise otra persona.'; end if;

  if p_foto = 'instalada' then
    update baterias_movimientos set rev_instalada = p_resultado, rev_instalada_por = usuario_actual(), rev_instalada_en = now(),
           rev_obs = case when p_resultado = 'no_coincide' then trim(p_obs) else rev_obs end where id = m.id;
    select serie into v_serie from baterias where id = m.bateria_id;
  else
    update baterias_movimientos set rev_casco = p_resultado, rev_casco_por = usuario_actual(), rev_casco_en = now(),
           rev_obs = case when p_resultado = 'no_coincide' then trim(p_obs) else rev_obs end where id = m.id;
    select serie into v_serie from baterias where id = m.casco_id;
  end if;
  if p_resultado = 'no_coincide' then
    select numero into v_ot from ordenes_trabajo where id = m.orden_trabajo_id;
    perform _notificar_rol(array['maestro'], 'bateria_no_coincide',
      'Batería ' || v_serie || ': la foto ' || case when p_foto = 'casco' then 'del casco' else 'instalada' end || ' NO coincide (' || coalesce(v_ot, '') || ')',
      trim(p_obs), '/ot/' || m.orden_trabajo_id, 'batnc_' || m.id || p_foto);
  end if;
end $$;
grant execute on function revisar_foto_bateria(uuid, text, text, text) to authenticated;

-- La OT cierra solo con las fotos subidas, revisadas y que coinciden
create or replace function _ot_baterias_pendientes(p_ot uuid) returns int
language sql stable security definer set search_path = public as $$
  select count(*)::int from baterias_movimientos where orden_trabajo_id = p_ot and tipo = 'instalacion' and not anulado
     and (coalesce(foto_instalada, '') = '' or rev_instalada is distinct from 'coincide' or rev_casco is distinct from 'coincide')
$$;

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
    -- 100: la revisión de 20 puntos del mecánico reemplaza el control de calidad de mecánica
    jsonb_build_object('k', 'qc_mecanica', 'n', 'Revisión de 20 puntos del mecánico (hay trabajos de mecánica)', 'aplica', _ot_exige_revision(p_ot),
      'ok', not _ot_exige_revision(p_ot) or exists (select 1 from ot_control_calidad where orden_trabajo_id = p_ot and taller = 'mecanica' and resultado = 'aprobado' and not anulado)),
    jsonb_build_object('k', 'qc_soldadura', 'n', 'Control de calidad de soldadura aprobado (hay trabajos de suspensión, frenos o embrague)', 'aplica', _ot_exige_calidad(p_ot, 'soldadura'),
      'ok', not _ot_exige_calidad(p_ot, 'soldadura') or exists (select 1 from ot_control_calidad where orden_trabajo_id = p_ot and taller = 'soldadura' and resultado = 'aprobado' and not anulado)),
    -- 089: el acta de entrega ya no es obligatoria (se puede hacer igual)
    jsonb_build_object('k', 'acta', 'n', 'Acta de entrega (opcional)', 'aplica', false, 'ok', true),
    -- 093: carro rentado = debe tener una cotización de Ventas ligada (o la excepción del maestro o gerente)
    jsonb_build_object('k', 'cotizacion', 'n', 'Cotización de Ventas ligada (carro rentado)', 'aplica', _ot_rentado(p_ot),
      'ok', not _ot_rentado(p_ot) or exists (select 1 from ventas_cotizaciones q where q.orden_trabajo_id = p_ot and not q.anulado and q.estado <> 'rechazada')
            or (select sin_cotizacion_motivo is not null from ordenes_trabajo where id = p_ot)),
    -- 117/118: cada batería con foto instalada, y las dos fotos (instalada y casco) revisadas: la serie coincide
    jsonb_build_object('k', 'baterias', 'n', 'Baterías: foto instalada y series revisadas (coinciden)', 'aplica', exists (select 1 from baterias_movimientos where orden_trabajo_id = p_ot and tipo = 'instalacion' and not anulado),
      'ok', _ot_baterias_pendientes(p_ot) = 0)
  )
$$;

-- Vistas con la revisión (columnas nuevas al final)
drop view if exists v_baterias;
create view v_baterias as
select b.id, b.serie, b.estado, b.origen, b.fecha_ingreso, b.instalada_en, b.observacion, b.creado_en,
       b.articulo_id, a.codigo as articulo_codigo, a.nombre as articulo_nombre,
       b.vehiculo_id, v.codigo as vehiculo_codigo, v.placa as vehiculo_placa,
       (select count(*) from baterias_movimientos m where m.bateria_id = b.id and m.tipo = 'instalacion' and not m.anulado) as instalaciones,
       (select m.orden_trabajo_id from baterias_movimientos m where m.bateria_id = b.id and not m.anulado and m.orden_trabajo_id is not null order by m.creado_en desc limit 1) as ultima_ot_id,
       (select o.numero from baterias_movimientos m join ordenes_trabajo o on o.id = m.orden_trabajo_id where m.bateria_id = b.id and not m.anulado order by m.creado_en desc limit 1) as ultima_ot,
       exists (select 1 from baterias_movimientos m where m.bateria_id = b.id and m.tipo = 'instalacion' and not m.anulado and coalesce(m.foto_instalada, '') = '') as falta_foto,
       exists (select 1 from baterias_movimientos m where m.tipo = 'instalacion' and not m.anulado and (
                 (m.bateria_id = b.id and coalesce(m.foto_instalada, '') <> '' and m.rev_instalada is null)
              or (m.casco_id = b.id and coalesce(m.foto_casco, '') <> '' and m.rev_casco is null))) as por_revisar,
       exists (select 1 from baterias_movimientos m where m.tipo = 'instalacion' and not m.anulado and (
                 (m.bateria_id = b.id and m.rev_instalada = 'no_coincide') or (m.casco_id = b.id and m.rev_casco = 'no_coincide'))) as no_coincide
  from baterias b
  left join articulos a on a.id = b.articulo_id
  left join vehiculos v on v.id = b.vehiculo_id
 where not b.anulado and (select rol_actual()) is not null;
grant select on v_baterias to authenticated;

drop view if exists v_baterias_movimientos;
create view v_baterias_movimientos as
select m.id, m.bateria_id, b.serie, m.tipo, m.estado_antes, m.estado_despues, m.foto_instalada, m.foto_casco, m.observacion, m.creado_en, m.anulado, m.anulado_motivo,
       m.vehiculo_id, v.codigo as vehiculo_codigo, m.orden_trabajo_id, o.numero as ot_numero, m.ot_repuesto_id,
       m.casco_id, c.serie as casco_serie, u.nombre_completo as usuario,
       m.rev_instalada, ri.nombre_completo as rev_instalada_por, m.rev_instalada_en,
       m.rev_casco, rc.nombre_completo as rev_casco_por, m.rev_casco_en, m.rev_obs,
       coalesce(m.foto_instalada_por, '00000000-0000-0000-0000-000000000000') = coalesce(usuario_actual(), '00000000-0000-0000-0000-000000000001') as instalada_es_mia,
       coalesce(m.foto_casco_por, m.creado_por, '00000000-0000-0000-0000-000000000000') = coalesce(usuario_actual(), '00000000-0000-0000-0000-000000000001') as casco_es_mia
  from baterias_movimientos m
  join baterias b on b.id = m.bateria_id
  left join vehiculos v on v.id = m.vehiculo_id
  left join ordenes_trabajo o on o.id = m.orden_trabajo_id
  left join baterias c on c.id = m.casco_id
  left join usuarios u on u.id = m.creado_por
  left join usuarios ri on ri.id = m.rev_instalada_por
  left join usuarios rc on rc.id = m.rev_casco_por
 where (select rol_actual()) is not null;
grant select on v_baterias_movimientos to authenticated;

select 'Listo 118: revisión de las fotos de baterías. Instalaciones por revisar: ' ||
  (select count(*) from baterias_movimientos where tipo = 'instalacion' and not anulado and (rev_instalada is null or rev_casco is null)) as resultado;
