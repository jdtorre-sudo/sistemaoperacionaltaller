-- =====================================================================================================
-- 079 · Cuadrilla: tablero de camiones de colores y regla de los 4 días sin chofer
-- -----------------------------------------------------------------------------------------------------
-- 1) Regla: una unidad que la cuadrilla dejó LISTA (o con observaciones) y que en 4 días no recibe chofer
--    entra sola a la tabla de parados, tipo MISCELÁNEA, origen «sin_chofer», y vuelve a ser objetivo de la
--    cuadrilla. Cuando la cuadrilla la revisa otra vez y queda lista, sale sola de parados (Disponible).
--    Si en cambio le asignan chofer, también sale sola de parados (Activa).
--    Los días se cambian en Parámetros: cuadrilla_dias_sin_chofer (0 = apagar la regla).
-- 2) Vista v_tablero_cuadrilla: una fila por unidad propia (sin montacargas, sin venta ni trámite) con su
--    color: verde (con chofer), blanco (sin chofer y revisión vigente), naranja (sin chofer y sin revisión
--    vigente), rojo (parada) y azul (en taller con OT abierta).
-- Se puede correr varias veces.
-- =====================================================================================================

insert into configuracion (clave, valor, tipo_dato, descripcion) values
 ('cuadrilla_dias_sin_chofer', '4', 'numero', 'Cuadrilla: días que una unidad revisada puede esperar chofer. Pasados, entra sola a parados (MISCELÁNEA) y vuelve a revisión. 0 = apagar la regla.')
on conflict (clave) do nothing;

-- Nuevo origen del parado: «sin_chofer» (lo puso la regla de los días)
alter table parados drop constraint if exists parados_origen_check;
alter table parados add constraint parados_origen_check check (origen in ('manual','cuadrilla','ot','sin_chofer'));
comment on column parados.origen is 'Quién la puso en parados: manual | cuadrilla (revisión no apta) | ot | sin_chofer (revisada y sin chofer pasados los días del parámetro cuadrilla_dias_sin_chofer).';

-- Última revisión vigente de la cuadrilla: lista u observaciones, dentro de los días del parámetro y sin cambio de chofer después.
create or replace function _cuadrilla_vigente(p_resultado text, p_fecha timestamptz, p_cambio_chofer timestamptz) returns boolean
language sql stable set search_path = public as $$
  select p_resultado in ('lista','observaciones')
     and ((now() at time zone 'America/Guayaquil')::date - (p_fecha at time zone 'America/Guayaquil')::date) <= parametro_num('cuadrilla_dias_sin_chofer', 4)
     and coalesce(p_cambio_chofer, '-infinity'::timestamptz) <= p_fecha
$$;

-- --------------------------------------------------------------------------- 1) La regla de los días
-- La corre el reloj de cada 5 minutos (/api/sid) y también cada vez que alguien abre el tablero.
create or replace function cuadrilla_aplicar_regla_dias() returns int
language plpgsql security definer set search_path = public as $$
declare d numeric := parametro_num('cuadrilla_dias_sin_chofer', 4); n int := 0; x record; v_tipo parados_tipos; v_hoy date := (now() at time zone 'America/Guayaquil')::date; v_par uuid;
begin
  if coalesce(d, 0) <= 0 then return 0; end if;
  select * into v_tipo from parados_tipos where nombre = 'MISCELÁNEA';
  if v_tipo.id is null then select * into v_tipo from parados_tipos where nombre ilike 'MISCEL%' limit 1; end if;
  if v_tipo.id is null then return 0; end if;
  for x in
    select ve.id, ve.codigo, r.fecha_hora
      from vehiculos ve
      join lateral (select * from cuadrilla_revisiones c where c.vehiculo_id = ve.id and not c.anulado order by c.fecha_hora desc limit 1) r on true
     where ve.propiedad = 'propio' and ve.conductor_asignado_id is null and ve.estado in ('activo','disponible') and not _es_montacargas(ve.id)
       and r.resultado in ('lista','observaciones')
       and v_hoy - (r.fecha_hora at time zone 'America/Guayaquil')::date > d
       and coalesce(ve.conductor_cambio_en, '-infinity'::timestamptz) <= r.fecha_hora
       and not exists (select 1 from ordenes_trabajo o where o.vehiculo_id = ve.id and not o.anulado and (o.estado <> 'entregado' or o.fecha_cierre > r.fecha_hora))
       and not exists (select 1 from parados p where p.vehiculo_id = ve.id and not p.anulado and (p.estado = 'parado' or p.creado_en > r.fecha_hora))
     for update of ve skip locked
  loop
    insert into parados (vehiculo_id, tipo_id, categoria, turno, fecha_parada, dias_estandar, observacion, origen)
    values (x.id, v_tipo.id, 'SIN CHOFER', 'dia', v_hoy, v_tipo.dias_estandar,
            'Revisada por la cuadrilla el ' || to_char(x.fecha_hora at time zone 'America/Guayaquil', 'DD/MM/YYYY') || ' y sin chofer en ' || d::int || ' días: vuelve a revisión de la cuadrilla.', 'sin_chofer')
    returning id into v_par;
    update vehiculos set estado = 'parado', estado_desde = v_hoy where id = x.id;
    insert into parados_seguimiento (parado_id, texto, automatico) values (v_par, 'Entra sola a parados: pasaron ' || d::int || ' días desde la revisión de la cuadrilla y no tiene chofer.', true);
    n := n + 1;
  end loop;
  return n;
end $$;

-- Sale sola de parados («sin_chofer») cuando la cuadrilla la vuelve a dejar lista o con observaciones.
create or replace function tg_cuadrilla_libera_sin_chofer() returns trigger
language plpgsql security definer set search_path = public as $$
declare v parados; v_hoy date := (now() at time zone 'America/Guayaquil')::date;
begin
  if new.anulado or new.resultado not in ('lista','observaciones') then return new; end if;
  update parados set estado = 'liberado', fecha_salida = greatest(fecha_parada, v_hoy), comentario_salida = 'Revisada otra vez por la cuadrilla: ' || case when new.resultado = 'lista' then 'lista para asignación' else 'con observaciones' end
   where vehiculo_id = new.vehiculo_id and estado = 'parado' and not anulado and origen = 'sin_chofer' returning * into v;
  if v.id is not null then
    insert into parados_seguimiento (parado_id, texto, automatico) values (v.id, 'Sale sola de parados: la cuadrilla la revisó otra vez' || coalesce(' (' || new.observacion || ')', '') || '.', true);
    update vehiculos set estado = case when conductor_asignado_id is not null then 'activo' else 'disponible' end, estado_desde = v.fecha_salida where id = new.vehiculo_id and estado = 'parado';
  end if;
  return new;
end $$;
drop trigger if exists t5_cuadrilla_libera_sin_chofer on cuadrilla_revisiones;
create trigger t5_cuadrilla_libera_sin_chofer after insert on cuadrilla_revisiones for each row execute function tg_cuadrilla_libera_sin_chofer();

-- Sale sola de parados («sin_chofer») cuando le asignan chofer (SID o acta de entrega).
create or replace function tg_vehiculo_chofer_libera_sin_chofer() returns trigger
language plpgsql security definer set search_path = public as $$
declare v parados; v_hoy date := (now() at time zone 'America/Guayaquil')::date;
begin
  if new.conductor_asignado_id is null or new.conductor_asignado_id is not distinct from old.conductor_asignado_id then return new; end if;
  update parados set estado = 'liberado', fecha_salida = greatest(fecha_parada, v_hoy), comentario_salida = 'Se le asignó chofer'
   where vehiculo_id = new.id and estado = 'parado' and not anulado and origen = 'sin_chofer' returning * into v;
  if v.id is not null then
    insert into parados_seguimiento (parado_id, texto, automatico) values (v.id, 'Sale sola de parados: se le asignó chofer.', true);
    if new.estado = 'parado' then new.estado := 'activo'; new.estado_desde := v.fecha_salida; end if;
  end if;
  return new;
end $$;
drop trigger if exists t3_vehiculo_chofer_libera_sin_chofer on vehiculos;
create trigger t3_vehiculo_chofer_libera_sin_chofer before update of conductor_asignado_id on vehiculos for each row execute function tg_vehiculo_chofer_libera_sin_chofer();

-- --------------------------------------------------------------------------- 2) Por atacar incluye las paradas por no tener chofer
create or replace view v_cuadrilla_pendientes as
select ve.id, ve.codigo, ve.placa, trim(coalesce(ve.marca, '') || ' ' || coalesce(ve.modelo, '')) as marca, tv.nombre as tipo, ve.estado, ve.estado_desde,
       ve.tonelaje, ve.capacidad_bines, r.fecha_hora as ultima_revision, r.resultado as ultimo_resultado, r.observacion as ultima_observacion,
       exists (select 1 from ordenes_trabajo o where o.vehiculo_id = ve.id and o.estado <> 'entregado' and not o.anulado) as en_taller,
       (select rc.fecha from cuadrilla_recorrido_unidades ru join cuadrilla_recorridos rc on rc.id = ru.recorrido_id
         where ru.vehiculo_id = ve.id and rc.estado = 'abierto' and not rc.anulado order by rc.fecha desc limit 1) as en_recorrido,
       ve.estado = 'parado' as parado_sin_chofer,
       coalesce(_cuadrilla_vigente(r.resultado, r.fecha_hora, ve.conductor_cambio_en), false) as revision_vigente
  from vehiculos ve left join tipos_vehiculo tv on tv.id = ve.tipo_vehiculo_id
  left join lateral (select * from cuadrilla_revisiones x where x.vehiculo_id = ve.id and not x.anulado order by x.fecha_hora desc limit 1) r on true
 where ve.conductor_asignado_id is null and ve.propiedad = 'propio' and (select puede_parados())
   and (ve.estado in ('activo','disponible')
        or (ve.estado = 'parado' and exists (select 1 from parados p where p.vehiculo_id = ve.id and p.estado = 'parado' and not p.anulado and p.origen = 'sin_chofer')));
grant select on v_cuadrilla_pendientes to authenticated;

-- --------------------------------------------------------------------------- 3) Tablero de camiones
create or replace view v_tablero_cuadrilla as
select ve.id, ve.codigo, ve.placa, trim(coalesce(ve.marca, '') || ' ' || coalesce(ve.modelo, '')) as marca, tv.nombre as tipo, ve.estado,
       ve.conductor_asignado_id, c.nombres as chofer, coalesce(c.telefono_wa, c.telefono) as chofer_telefono,
       r.fecha_hora as ultima_revision, r.resultado as ultimo_resultado, r.observacion as ultima_observacion,
       coalesce(_cuadrilla_vigente(r.resultado, r.fecha_hora, ve.conductor_cambio_en), false) as revision_vigente,
       case when _cuadrilla_vigente(r.resultado, r.fecha_hora, ve.conductor_cambio_en)
            then (r.fecha_hora at time zone 'America/Guayaquil')::date + parametro_num('cuadrilla_dias_sin_chofer', 4)::int end as vence_revision,
       p.id as parado_id, p.origen as parado_origen, pt.nombre as parado_tipo, p.fecha_parada, p.observacion as parado_observacion,
       ((now() at time zone 'America/Guayaquil')::date - p.fecha_parada) as dias_parado,
       o.id as ot_id, o.numero as ot_numero, o.estado as ot_estado,
       (select rc.fecha from cuadrilla_recorrido_unidades ru join cuadrilla_recorridos rc on rc.id = ru.recorrido_id
         where ru.vehiculo_id = ve.id and rc.estado = 'abierto' and not rc.anulado order by rc.fecha desc limit 1) as en_recorrido,
       case when ve.estado = 'parado' or p.id is not null then 'rojo'
            when o.id is not null then 'azul'
            when ve.conductor_asignado_id is not null then 'verde'
            when _cuadrilla_vigente(r.resultado, r.fecha_hora, ve.conductor_cambio_en) then 'blanco'
            else 'naranja' end as color
  from vehiculos ve
  left join tipos_vehiculo tv on tv.id = ve.tipo_vehiculo_id
  left join conductores c on c.id = ve.conductor_asignado_id
  left join lateral (select * from cuadrilla_revisiones x where x.vehiculo_id = ve.id and not x.anulado order by x.fecha_hora desc limit 1) r on true
  left join lateral (select * from parados x where x.vehiculo_id = ve.id and x.estado = 'parado' and not x.anulado limit 1) p on true
  left join parados_tipos pt on pt.id = p.tipo_id
  left join lateral (select * from ordenes_trabajo x where x.vehiculo_id = ve.id and x.estado <> 'entregado' and not x.anulado order by x.fecha_apertura desc limit 1) o on true
 where ve.propiedad = 'propio' and ve.estado in ('activo','disponible','parado') and not coalesce(tv.diagrama = 'montacargas', false)
   and (select puede_parados());
grant select on v_tablero_cuadrilla to authenticated;
comment on view v_tablero_cuadrilla is 'Tablero de camiones de la cuadrilla: color por unidad. verde = con chofer; blanco = sin chofer con revisión vigente; naranja = sin chofer y sin revisión vigente (hay que revisarla); rojo = parada; azul = en taller (OT abierta).';

grant execute on function cuadrilla_aplicar_regla_dias() to authenticated, service_role;
revoke execute on function cuadrilla_aplicar_regla_dias() from public, anon;
grant execute on function _cuadrilla_vigente(text, timestamptz, timestamptz) to authenticated;
