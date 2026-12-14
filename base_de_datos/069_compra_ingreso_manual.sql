-- =====================================================================
-- 069 · Cerrar una compra que bodega ingresó a mano al kardex
-- ---------------------------------------------------------------------
-- Caso: el bodeguero hizo el ingreso manual (Inventarios → Movimientos)
-- en lugar de tocar “Registrar recepción” dentro de la SC. La mercadería
-- ya está en el kardex, pero la SC sigue “Por recibir”.
--
-- Compras (o el maestro) toca “Ya ingresó a mano en bodega”: se registra
-- una recepción de todo lo pendiente MARCADA como ingreso manual, que
-- NO crea entradas en el kardex (para no duplicar), con el motivo.
-- La SC pasa a Recibida (o Facturada si ya tiene factura) y sigue su
-- camino normal (factura, pago). Se puede anular como cualquier recepción.
-- Nada se borra.
-- Ejecutar después del 068.
-- =====================================================================

alter table compras_recepciones add column if not exists ingreso_manual boolean not null default false;
comment on column compras_recepciones.ingreso_manual is
  'true = la mercadería ya se había ingresado a mano al kardex (Movimientos); esta recepción solo cierra la SC y no crea entradas.';

create or replace function cerrar_compra_ingreso_manual(p_id uuid, p_motivo text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v compras_solicitudes; l compras_lineas; v_rec uuid; v_p numeric; n int := 0;
begin
  if not (tiene_permiso('compras') or es_maestro()) then raise exception 'Esto lo hace compras o el maestro.'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo (ej. bodega lo ingresó a mano el 10/12, movimiento de Juan).'; end if;
  v := _compra(p_id);
  if v.estado not in ('aprobado','ordenado','recibido_parcial') then
    raise exception 'La solicitud % no está por recibir (está %).', v.numero, v.estado;
  end if;
  insert into compras_recepciones (solicitud_id, fecha, observacion, ingreso_manual)
  values (v.id, (now() at time zone 'America/Guayaquil')::date,
          'Ingresada a mano en bodega (no por la SC): ' || trim(p_motivo), true)
  returning id into v_rec;
  for l in select * from compras_lineas where solicitud_id = v.id and not anulado order by numero_linea loop
    v_p := _pendiente_linea(l.id);
    continue when v_p <= 0;
    -- sin movimiento_id: no toca el kardex (ya se ingresó a mano)
    insert into compras_recepcion_items (recepcion_id, linea_id, cantidad) values (v_rec, l.id, v_p);
    n := n + 1;
  end loop;
  if n = 0 then raise exception 'No hay nada pendiente por recibir.'; end if;
  perform _estado_recepcion(v.id);
  return jsonb_build_object('id', v_rec, 'lineas', n, 'estado', (select estado from compras_solicitudes where id = v.id));
end $$;
revoke execute on function cerrar_compra_ingreso_manual(uuid, text) from public, anon;
grant execute on function cerrar_compra_ingreso_manual(uuid, text) to authenticated;

select '069 listo: en la SC, compras toca “Ya ingresó a mano en bodega” para cerrarla sin duplicar el kardex.' as resultado;
