set client_min_messages = warning;
-- =====================================================================================================
-- 123 · Bitácora compacta para carros y choferes (decisión del dueño, dic-2026: no pagar Supabase Pro).
-- Problema: la base pasó el límite del plan gratis (656 MB de 500 MB). La bitácora ocupaba 574 MB, casi
--   todo de «vehiculos» (354 MB) y «conductores» (46 MB): cada cambio guardaba DOS copias completas del
--   carro o del chofer (unos 40 datos) aunque cambiara uno solo (sobre todo por la sincronización de flota
--   antes del 057/106).
-- Ahora:
--   1. De aquí en adelante, en carros y choferes la bitácora guarda solo los datos que cambiaron (antes y
--      después), más los que identifican (id, código, placa, cédula, nombres, apellidos).
--   2. compactar_bitacora(): pasa las filas viejas de carros y choferes al mismo formato. NO BORRA NINGUNA
--      FILA. La PRIMERA fila de cada carro o chofer en cada día guarda el carro COMPLETO como quedó (foto del día), así se puede
--      reconstruir cómo estaba en cualquier momento (foto del día + cambios). Trabaja por tandas: presione
--      Run hasta que diga «quedan 0».
--   3. Después se devuelve el espacio con: vacuum full bitacora_auditoria;  (ver LEEME, paso aparte).
--   Las demás tablas no cambian. Se puede ejecutar más de una vez.
-- =====================================================================================================

alter table bitacora_auditoria add column if not exists compacta boolean;
comment on column bitacora_auditoria.compacta is '123: true = guarda solo los datos que cambiaron (carros y choferes); false = fila completa que se dejó como foto del día; vacío = formato completo de siempre.';
create index if not exists bitacora_compactar_ix on bitacora_auditoria (fecha_hora) where compacta is null and tabla in ('vehiculos', 'conductores') and accion = 'modificar';

-- Los datos de «a» que son distintos en «b», más los que identifican al registro
create or replace function _bitacora_solo_cambios(a jsonb, b jsonb) returns jsonb
language sql immutable as $$
  select coalesce(jsonb_object_agg(k, a -> k), '{}'::jsonb)
  from jsonb_object_keys(coalesce(a, '{}'::jsonb)) k
  where (a -> k) is distinct from (coalesce(b, '{}'::jsonb) -> k)
     or k in ('id', 'codigo', 'placa', 'cedula', 'nombres', 'apellidos')
$$;

-- Auditoría: igual que el 057, pero en carros y choferes guarda solo lo que cambió
create or replace function tg_auditoria() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_accion text; v_antes jsonb; v_despues jsonb; v_compacta boolean;
begin
  if importando() then return null; end if;
  -- Sin cambios reales: no se registra (solo cambió la hora de sincronización o de última modificación)
  if tg_op = 'UPDATE' and (to_jsonb(new) - array['sincronizado_en', 'actualizado_en', 'actualizado_por'])
                          = (to_jsonb(old) - array['sincronizado_en', 'actualizado_en', 'actualizado_por']) then
    return null;
  end if;
  if tg_op = 'INSERT' then
    v_accion := 'crear';
  elsif to_jsonb(new) ? 'anulado' and (to_jsonb(new)->>'anulado')::boolean
        and not (to_jsonb(old)->>'anulado')::boolean then
    v_accion := 'anular';
  else
    v_accion := 'modificar';
  end if;
  v_antes := case when tg_op = 'UPDATE' then to_jsonb(old) - 'contenido' end;
  v_despues := to_jsonb(new) - 'contenido';
  if tg_op = 'UPDATE' and tg_table_name in ('vehiculos', 'conductores') then
    v_antes := _bitacora_solo_cambios(to_jsonb(old), to_jsonb(new));
    v_despues := _bitacora_solo_cambios(to_jsonb(new), to_jsonb(old));
    v_compacta := true;
  end if;
  insert into bitacora_auditoria (tabla, registro_id, accion, datos_antes, datos_despues, usuario_id, compacta)
  values (tg_table_name, (to_jsonb(new)->>'id')::uuid, v_accion, v_antes, v_despues, usuario_actual(), v_compacta);
  return null;
end $$;

-- Compactar las filas viejas de carros y choferes, por tandas (no borra nada)
create or replace function compactar_bitacora(p_limite int default 15000) returns text
language plpgsql security definer set search_path = public as $$
declare n_comp int := 0; n_foto int := 0; n_quedan int;
begin
  if usuario_actual() is not null and not es_maestro() then raise exception 'Solo el maestro (o el editor SQL de Supabase) compacta la bitácora.'; end if;
  create temp table if not exists _tanda (id uuid primary key, foto boolean) on commit drop;
  truncate _tanda;
  insert into _tanda (id, foto)
  select x.id,
         -- foto del día: la primera de ese carro/chofer en el día, si ese día todavía no tiene una de una tanda anterior
         x.rn = 1 and not exists (select 1 from bitacora_auditoria f where f.compacta = false and f.tabla = x.tabla and f.registro_id = x.registro_id
                                     and (f.fecha_hora at time zone 'America/Guayaquil')::date = x.dia)
  from (
    select b.id, b.tabla, b.registro_id, b.fecha_hora, (b.fecha_hora at time zone 'America/Guayaquil')::date as dia,
           row_number() over (partition by b.tabla, b.registro_id, (b.fecha_hora at time zone 'America/Guayaquil')::date order by b.fecha_hora, b.id) as rn
      from bitacora_auditoria b
     where b.compacta is null and b.tabla in ('vehiculos', 'conductores') and b.accion = 'modificar'
  ) x order by x.fecha_hora, x.id limit p_limite;

  -- foto del día: el «después» queda completo; el «antes» solo con lo que cambió (lo demás es igual al «después»)
  update bitacora_auditoria b set datos_antes = _bitacora_solo_cambios(b.datos_antes, b.datos_despues), compacta = false from _tanda t where t.id = b.id and t.foto;
  get diagnostics n_foto = row_count;
  update bitacora_auditoria b
     set datos_antes = _bitacora_solo_cambios(b.datos_antes, b.datos_despues),
         datos_despues = _bitacora_solo_cambios(b.datos_despues, b.datos_antes),
         compacta = true
    from _tanda t where t.id = b.id and not t.foto;
  get diagnostics n_comp = row_count;
  select count(*) into n_quedan from bitacora_auditoria where compacta is null and tabla in ('vehiculos', 'conductores') and accion = 'modificar';
  return format('Compactadas %s filas y %s quedaron como foto del día. Quedan %s. %s', n_comp, n_foto, n_quedan,
                case when n_quedan > 0 then 'Presione Run otra vez.' else 'TERMINADO: ahora ejecute aparte  vacuum full bitacora_auditoria;' end);
end $$;
revoke all on function compactar_bitacora(int) from public, anon, authenticated;

select 'Listo 123: la bitácora de carros y choferes guardará solo lo que cambia. Ahora ejecute:  select compactar_bitacora();' as resultado;
