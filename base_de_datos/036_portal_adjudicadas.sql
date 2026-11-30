-- =====================================================================
-- 036 · Portal de proveedores: el proveedor ve (y puede facturar) TODO lo que se le adjudicó,
-- aunque compras haya registrado la cotización por su cuenta o no lo haya invitado por el portal.
-- Antes solo veía lo que cotizó desde el portal. (Después de 035.) Se puede correr más de una vez.
-- =====================================================================

-- Adjudicada = la cotización elegida es de ese proveedor (la haya cargado él o compras).
create or replace function _invitacion_adjudicada(i proveedor_invitaciones) returns boolean
language sql stable security definer set search_path = public as $$
  select case when i.solicitud_id is not null then exists (
                select 1 from compras_solicitudes s join compras_cotizaciones c on c.id = s.cotizacion_id
                 where s.id = i.solicitud_id and c.proveedor_id = i.proveedor_id and not c.anulado
                   and s.estado not in ('solicitado','cotizando','por_aprobar') and not s.anulado)
              else exists (
                select 1 from ot_terceros t join ot_cotizaciones c on c.id = t.cotizacion_id
                 where t.id = i.tercero_id and c.proveedor_id = i.proveedor_id and not c.anulado and t.estado <> 'cotizando' and not t.anulado) end
$$;

-- Crea en el portal lo adjudicado a este proveedor que todavía no tiene su ficha, y liga la cotización elegida.
create or replace function _asegurar_adjudicadas(p_prov uuid) returns integer
language plpgsql security definer set search_path = public as $$
declare n int := 0; k int;
begin
  if p_prov is null then return 0; end if;
  insert into proveedor_invitaciones (proveedor_id, solicitud_id, cotizacion_compra_id, mensaje)
  select p_prov, s.id, s.cotizacion_id, 'Adjudicado por compras'
    from compras_solicitudes s join compras_cotizaciones c on c.id = s.cotizacion_id
   where c.proveedor_id = p_prov and not c.anulado and not s.anulado and s.estado not in ('solicitado','cotizando','por_aprobar')
     and not exists (select 1 from proveedor_invitaciones i where i.proveedor_id = p_prov and i.solicitud_id = s.id and not i.anulado);
  get diagnostics k = row_count; n := n + k;
  insert into proveedor_invitaciones (proveedor_id, tercero_id, cotizacion_tercero_id, mensaje)
  select p_prov, t.id, t.cotizacion_id, 'Adjudicado por compras'
    from ot_terceros t join ot_cotizaciones c on c.id = t.cotizacion_id
   where c.proveedor_id = p_prov and not c.anulado and not t.anulado and t.estado <> 'cotizando'
     and not exists (select 1 from proveedor_invitaciones i where i.proveedor_id = p_prov and i.tercero_id = t.id and not i.anulado);
  get diagnostics k = row_count; n := n + k;
  -- Invitado que no cotizó por el portal (compras cargó su precio): se liga la cotización elegida
  update proveedor_invitaciones i set cotizacion_compra_id = s.cotizacion_id
    from compras_solicitudes s join compras_cotizaciones c on c.id = s.cotizacion_id
   where i.proveedor_id = p_prov and i.solicitud_id = s.id and c.proveedor_id = p_prov and i.cotizacion_compra_id is distinct from s.cotizacion_id and not i.anulado;
  update proveedor_invitaciones i set cotizacion_tercero_id = t.cotizacion_id
    from ot_terceros t join ot_cotizaciones c on c.id = t.cotizacion_id
   where i.proveedor_id = p_prov and i.tercero_id = t.id and c.proveedor_id = p_prov and i.cotizacion_tercero_id is distinct from t.cotizacion_id and not i.anulado;
  return n;
end $$;
revoke all on function _asegurar_adjudicadas(uuid) from public, anon, authenticated;

-- La llama el portal al abrir (antes de portal_inicio).
create or replace function portal_actualizar() returns integer
language plpgsql security definer set search_path = public as $$
begin
  if proveedor_actual() is null then raise exception 'Su usuario no está vinculado a un proveedor.'; end if;
  return _asegurar_adjudicadas(proveedor_actual());
end $$;
revoke all on function portal_actualizar() from public, anon;
grant execute on function portal_actualizar() to authenticated;

-- Lo que ya está adjudicado hoy, para todos los proveedores
do $$ declare p uuid; begin
  for p in select id from proveedores loop perform _asegurar_adjudicadas(p); end loop;
end $$;
notify pgrst, 'reload schema';
