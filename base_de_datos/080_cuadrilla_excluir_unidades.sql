-- =====================================================================================================
-- 080 · Cuadrilla: sacar del tablero de camiones las unidades que no son de la empresa
-- -----------------------------------------------------------------------------------------------------
-- Algunas unidades llegan del sistema de flota como «propias» pero no son nuestras (o son de prueba).
-- Se marcan «fuera del tablero» con su motivo: no salen en el tablero de camiones, ni en Por atacar,
-- ni les aplica la regla de los días sin chofer. No se borra nada: se pueden volver a poner.
-- Se puede correr varias veces.
-- =====================================================================================================

alter table vehiculos add column if not exists fuera_cuadrilla boolean not null default false;
alter table vehiculos add column if not exists fuera_cuadrilla_motivo text;
alter table vehiculos add column if not exists fuera_cuadrilla_en timestamptz;
alter table vehiculos add column if not exists fuera_cuadrilla_por uuid references usuarios(id);
comment on column vehiculos.fuera_cuadrilla is 'true = no es de la empresa (o es de prueba): no sale en el tablero de camiones de la cuadrilla ni le aplica la regla de los días sin chofer.';
comment on column vehiculos.fuera_cuadrilla_motivo is 'Por qué se sacó del tablero de la cuadrilla.';
comment on column vehiculos.fuera_cuadrilla_en is 'Cuándo se sacó (o se volvió a poner) en el tablero de la cuadrilla.';
comment on column vehiculos.fuera_cuadrilla_por is 'Quién la sacó (o la volvió a poner) en el tablero de la cuadrilla.';

-- Las que pidió el dueño (no son de la empresa)
update vehiculos set fuera_cuadrilla = true, fuera_cuadrilla_motivo = 'No es de la empresa (pedido del dueño)', fuera_cuadrilla_en = now()
 where not fuera_cuadrilla and upper(codigo) in ('DP214','DP223','DP236','DP239','DP245','DP248','DP267','DP463','DP480','DP497',
   'DP501','DP565','DP570','DP810','DP875','DP965','DP1503','DP1504','DP1505','DP1506',
   'DP1507','DP1508','DP1509','DP1510','DP1511','DP1512','DP1514','DP1515','DP1516','DPPRUEBA');

-- Sacar o volver a poner (supervisor o gerente)
create or replace function marcar_fuera_cuadrilla(p_vehiculo uuid, p_fuera boolean, p_motivo text default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not es_jefe() then raise exception 'Lo hace el supervisor o el gerente.'; end if;
  if p_fuera and coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba por qué la saca del tablero.'; end if;
  update vehiculos set fuera_cuadrilla = p_fuera, fuera_cuadrilla_motivo = case when p_fuera then trim(p_motivo) else fuera_cuadrilla_motivo end,
         fuera_cuadrilla_en = now(), fuera_cuadrilla_por = usuario_actual()
   where id = p_vehiculo;
  if not found then raise exception 'Unidad no encontrada.'; end if;
  -- Si había entrado sola a parados por falta de chofer, ese parado se anula con el motivo
  if p_fuera then
    update parados set anulado = true, anulado_motivo = 'Se sacó del tablero de la cuadrilla: ' || trim(p_motivo), anulado_por = usuario_actual(), anulado_en = now()
     where vehiculo_id = p_vehiculo and origen = 'sin_chofer' and estado = 'parado' and not anulado;
    if found then
      update vehiculos set estado = case when conductor_asignado_id is not null then 'activo' else 'disponible' end where id = p_vehiculo and estado = 'parado';
    end if;
  end if;
end $$;
grant execute on function marcar_fuera_cuadrilla(uuid, boolean, text) to authenticated;
revoke execute on function marcar_fuera_cuadrilla(uuid, boolean, text) from public, anon;

-- La regla de los días no toca a las de fuera del tablero
do $$
declare v_def text;
begin
  v_def := pg_get_functiondef('cuadrilla_aplicar_regla_dias()'::regprocedure);
  if position('not ve.fuera_cuadrilla' in v_def) = 0 then
    v_def := replace(v_def, 'and not _es_montacargas(ve.id)', 'and not _es_montacargas(ve.id) and not ve.fuera_cuadrilla');
    if position('not ve.fuera_cuadrilla' in v_def) = 0 then raise exception 'No se pudo ajustar la regla de los días (¿falta el script 079?).'; end if;
    execute v_def;
  end if;
end $$;

-- Por atacar sin las de fuera del tablero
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
 where ve.conductor_asignado_id is null and ve.propiedad = 'propio' and not ve.fuera_cuadrilla and (select puede_parados())
   and (ve.estado in ('activo','disponible')
        or (ve.estado = 'parado' and exists (select 1 from parados p where p.vehiculo_id = ve.id and p.estado = 'parado' and not p.anulado and p.origen = 'sin_chofer')));
grant select on v_cuadrilla_pendientes to authenticated;

-- Tablero sin las de fuera del tablero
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
 where ve.propiedad = 'propio' and not ve.fuera_cuadrilla and ve.estado in ('activo','disponible','parado') and not coalesce(tv.diagrama = 'montacargas', false)
   and (select puede_parados());
grant select on v_tablero_cuadrilla to authenticated;

-- Lista de las que están fuera del tablero (para volver a ponerlas)
create or replace view v_fuera_cuadrilla as
select ve.id, ve.codigo, ve.placa, trim(coalesce(ve.marca, '') || ' ' || coalesce(ve.modelo, '')) as marca, ve.fuera_cuadrilla_motivo as motivo, ve.fuera_cuadrilla_en as desde,
       u.nombre_completo as por
  from vehiculos ve left join usuarios u on u.id = ve.fuera_cuadrilla_por
 where ve.fuera_cuadrilla and (select puede_parados());
grant select on v_fuera_cuadrilla to authenticated;

-- Si alguna de estas ya había entrado sola a parados por falta de chofer, se anula ese parado (con motivo)
update parados p set anulado = true, anulado_motivo = 'La unidad no es de la empresa: se sacó del tablero de la cuadrilla (080)', anulado_en = now()
  from vehiculos ve
 where ve.id = p.vehiculo_id and ve.fuera_cuadrilla and p.origen = 'sin_chofer' and p.estado = 'parado' and not p.anulado;
update vehiculos ve set estado = case when conductor_asignado_id is not null then 'activo' else 'disponible' end
 where ve.fuera_cuadrilla and ve.estado = 'parado'
   and not exists (select 1 from parados p where p.vehiculo_id = ve.id and p.estado = 'parado' and not p.anulado);

select 'Listo 080: ' || count(*) || ' unidades fuera del tablero de la cuadrilla.' as resultado from vehiculos where fuera_cuadrilla;
