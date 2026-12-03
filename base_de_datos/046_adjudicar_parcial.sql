-- =====================================================================
-- 046 · Avanzar la compra aunque no todas las líneas tengan precio.
-- Al elegir proveedor (una cotización o por línea), las líneas que nadie cotizó (o que compras no quiere adjudicar todavía) pueden:
--   · quedar PENDIENTES POR COTIZAR: pasan a una SC nueva (enlazada a la original) que sigue en cotización, con las
--     cotizaciones e invitaciones del portal que ya tenían precio o acceso a esas líneas; o
--   · ser RECHAZADAS: la línea queda anulada con el motivo (no se compra).
-- Lo demás se adjudica como siempre (con la misma regla de aprobación por monto).
-- (Después de 045.) Se puede correr más de una vez.
-- =====================================================================

create or replace function adjudicar_parcial(p_solicitud uuid, p_asignacion jsonb, p_comentario text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v compras_solicitudes; v_nueva compras_solicitudes; a jsonb; l compras_lineas; c compras_cotizaciones; i proveedor_invitaciones;
        v_map jsonb := '{}'; v_nl uuid; v_nc uuid; v_ve uuid[]; v_cots uuid[]; v_res jsonb; n_rech int := 0; n_pend int := 0; v_cotmap jsonb := '{}';
begin
  if not (tiene_permiso('compras') or es_maestro()) then raise exception 'Solo compras o el maestro eligen los proveedores.'; end if;
  v := _compra(p_solicitud);
  if v.estado not in ('solicitado','cotizando','por_aprobar') then raise exception 'La solicitud ya no está en cotización.'; end if;
  -- cada línea viva debe tener un destino: un proveedor, pendiente o rechazada
  if exists (select 1 from compras_lineas l2 where l2.solicitud_id = v.id and not l2.anulado
              and not exists (select 1 from jsonb_array_elements(p_asignacion) x where (x->>'linea_id')::uuid = l2.id
                                 and (nullif(x->>'cotizacion_id', '') is not null or x->>'accion' in ('pendiente','rechazar')))) then
    raise exception 'Indique qué pasa con cada línea: un proveedor, pendiente por cotizar o rechazada.';
  end if;
  if not exists (select 1 from jsonb_array_elements(p_asignacion) x where nullif(x->>'cotizacion_id', '') is not null) then
    raise exception 'Elija proveedor para al menos una línea.';
  end if;
  if exists (select 1 from jsonb_array_elements(p_asignacion) x where nullif(x->>'cotizacion_id', '') is not null
              and not exists (select 1 from compras_cotizacion_items it join compras_cotizaciones cc on cc.id = it.cotizacion_id and not cc.anulado and cc.solicitud_id = v.id
                               where it.cotizacion_id = (x->>'cotizacion_id')::uuid and it.linea_id = (x->>'linea_id')::uuid and it.precio_unitario is not null)) then
    raise exception 'Hay una línea asignada a un proveedor que no le puso precio.';
  end if;
  if exists (select 1 from jsonb_array_elements(p_asignacion) x where x->>'accion' = 'rechazar' and coalesce(length(trim(x->>'motivo')), 0) < 3) then
    raise exception 'Escriba por qué se rechaza la línea.';
  end if;
  perform set_config('taller.dividir', 'si', true);

  -- 1. Rechazadas: se anulan con el motivo (no se borran)
  for a in select x from jsonb_array_elements(p_asignacion) x where x->>'accion' = 'rechazar' loop
    update compras_lineas set anulado = true, anulado_motivo = 'Rechazada: ' || trim(a->>'motivo')
     where id = (a->>'linea_id')::uuid and solicitud_id = v.id and not anulado;
    n_rech := n_rech + 1;
  end loop;

  -- 2. Pendientes: pasan a una SC nueva que sigue en cotización
  if exists (select 1 from jsonb_array_elements(p_asignacion) x where x->>'accion' = 'pendiente') then
    insert into compras_solicitudes (numero, origen, orden_trabajo_id, vehiculo_id, taller, tipo, prioridad, justificacion, solicitud_origen_id, estado)
    values (siguiente_numero('SC'), v.origen, v.orden_trabajo_id, v.vehiculo_id, v.taller, v.tipo, v.prioridad,
            coalesce(v.justificacion, '') || ' (pendiente por cotizar de ' || v.numero || ')', v.id, 'cotizando')
    returning * into v_nueva;
    for l in select cl.* from compras_lineas cl join jsonb_array_elements(p_asignacion) x on (x->>'linea_id')::uuid = cl.id
              where x->>'accion' = 'pendiente' and cl.solicitud_id = v.id and not cl.anulado order by cl.numero_linea loop
      insert into compras_lineas (solicitud_id, numero_linea, articulo_id, descripcion, cantidad, unidad, observacion, tipo, vehiculo_id)
      values (v_nueva.id, coalesce((select max(numero_linea) from compras_lineas where solicitud_id = v_nueva.id), 0) + 1,
              l.articulo_id, l.descripcion, l.cantidad, l.unidad, l.observacion, l.tipo, l.vehiculo_id)
      returning id into v_nl;
      v_map := v_map || jsonb_build_object(l.id::text, v_nl::text);
      update compras_lineas set anulado = true, anulado_motivo = 'Pasó a ' || v_nueva.numero || ' (pendiente por cotizar)' where id = l.id;
      n_pend := n_pend + 1;
    end loop;
    -- las cotizaciones que ya tenían precio para esas líneas pasan también (para seguir comparando)
    for c in select cc.* from compras_cotizaciones cc where cc.solicitud_id = v.id and not cc.anulado
              and exists (select 1 from compras_cotizacion_items it where it.cotizacion_id = cc.id and it.precio_unitario is not null and v_map ? it.linea_id::text) loop
      insert into compras_cotizaciones (solicitud_id, proveedor_id, fecha, referencia, plazo_entrega_dias, validez_dias, iva_pct, observacion, origen)
      values (v_nueva.id, c.proveedor_id, c.fecha, c.referencia, c.plazo_entrega_dias, c.validez_dias, c.iva_pct, c.observacion, c.origen) returning id into v_nc;
      insert into compras_cotizacion_items (cotizacion_id, linea_id, precio_unitario)
      select v_nc, (v_map->>it.linea_id::text)::uuid, it.precio_unitario from compras_cotizacion_items it
       where it.cotizacion_id = c.id and it.precio_unitario is not null and v_map ? it.linea_id::text;
      update compras_cotizaciones set subtotal = (select coalesce(sum(round(it.precio_unitario * cl.cantidad, 2)), 0) from compras_cotizacion_items it
                                                    join compras_lineas cl on cl.id = it.linea_id and not cl.anulado where it.cotizacion_id = v_nc) where id = v_nc;
      v_cotmap := v_cotmap || jsonb_build_object(c.proveedor_id::text, v_nc::text);
    end loop;
    -- los proveedores invitados por el portal que veían esas líneas siguen invitados en la SC nueva
    for i in select pi.* from proveedor_invitaciones pi where pi.solicitud_id = v.id and not pi.anulado loop
      -- líneas que veía (aunque ya estén anuladas por haber pasado a la SC nueva)
      v_ve := case when i.tipos is null and i.lineas is null then null
                   else coalesce((select array_agg(l2.id) from compras_lineas l2 where l2.solicitud_id = v.id
                                   and (i.tipos is null or l2.tipo = any(i.tipos)) and (i.lineas is null or l2.id = any(i.lineas))), '{}') end;
      if v_ve is null or exists (select 1 from unnest(v_ve) x where v_map ? x::text) then
        insert into proveedor_invitaciones (proveedor_id, solicitud_id, mensaje, fecha_limite, lineas, cotizacion_compra_id)
        values (i.proveedor_id, v_nueva.id, i.mensaje, i.fecha_limite,
                case when v_ve is null then null else (select array_agg((v_map->>x::text)::uuid) from unnest(v_ve) x where v_map ? x::text) end,
                (v_cotmap->>i.proveedor_id::text)::uuid);
      end if;
    end loop;
  end if;

  -- 3. Las cotizaciones de esta SC quedan solo con lo que sigue en ella
  update compras_cotizaciones cc set subtotal = (select coalesce(sum(round(it.precio_unitario * cl.cantidad, 2)), 0) from compras_cotizacion_items it
                                                   join compras_lineas cl on cl.id = it.linea_id and not cl.anulado where it.cotizacion_id = cc.id)
   where cc.solicitud_id = v.id and not cc.anulado;

  -- 4. Lo que tiene proveedor se adjudica como siempre
  select array_agg(distinct (x->>'cotizacion_id')::uuid) into v_cots from jsonb_array_elements(p_asignacion) x where nullif(x->>'cotizacion_id', '') is not null;
  if array_length(v_cots, 1) = 1 then
    v_res := elegir_cotizacion_compra(v_cots[1], p_comentario);
  else
    v_res := adjudicar_por_linea(v.id, (select jsonb_agg(x) from jsonb_array_elements(p_asignacion) x where nullif(x->>'cotizacion_id', '') is not null), p_comentario);
  end if;
  return v_res || jsonb_build_object('pendiente', v_nueva.numero, 'pendiente_id', v_nueva.id, 'lineas_pendientes', n_pend, 'lineas_rechazadas', n_rech);
end $$;
revoke all on function adjudicar_parcial(uuid, jsonb, text) from public, anon;
grant execute on function adjudicar_parcial(uuid, jsonb, text) to authenticated;
notify pgrst, 'reload schema';
