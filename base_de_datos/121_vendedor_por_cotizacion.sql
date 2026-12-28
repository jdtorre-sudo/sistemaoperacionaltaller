-- =====================================================================================================
-- 121 · Vendedor de cada cotización (decisión del dueño, dic-2026): vendedor es quien tiene el rol Ventas o el
--  permiso extra Ventas (hoy Steven Acuña: Supervisor + Ventas). El maestro y el gerente no son vendedores.
--  (121b: antes solo contaba el rol Ventas y Steven no aparecía. Vuelva a ejecutar este script: se puede repetir.)
--  · Antes el vendedor era quien creaba la cotización, por eso el maestro salía en Comisiones.
--  · Ahora: si la crea alguien que no es de Ventas, el vendedor queda el usuario de Ventas (si hay uno solo);
--    se puede cambiar en cada cotización (otro de Ventas o «sin vendedor») por el maestro o el gerente, con motivo.
--  · Comisiones: solo cobran los vendedores con rol o permiso Ventas. Las ventas sin vendedor (o de otra persona) salen
--    aparte como «Sin vendedor (venta de la empresa)», sin bono.
--  · Las cotizaciones viejas NO se cambian solas: el maestro las corrige una por una si hace falta.
--  Ejecutar una vez en Supabase → SQL Editor. Se puede repetir sin daño.
-- =====================================================================================================

-- Es vendedor: usuario activo con rol Ventas o con el permiso extra Ventas (ej. Steven: Supervisor + Ventas).
-- El maestro y el gerente no son vendedores aunque puedan entrar a Ventas.
create or replace function _es_vendedor(p_usuario uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select u.activo and u.rol not in ('maestro','gerente','proveedor')
                          and (u.rol = 'ventas' or 'ventas' = any(coalesce(u.permisos_extra, '{}')))
                     from usuarios u where u.id = p_usuario), false)
$$;

-- Vendedor por defecto: el único vendedor (si hay más de uno, ninguno).
create or replace function _vendedor_defecto() returns uuid
language sql stable security definer set search_path = public as $$
  select case when count(*) = 1 then (array_agg(id))[1] end from usuarios where _es_vendedor(id)
$$;

create or replace function tg_vendedor_cotizacion() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.vendedor_id is not null and not _es_vendedor(new.vendedor_id) then
    new.vendedor_id := _vendedor_defecto();
  end if;
  return new;
end $$;
drop trigger if exists t4_vendedor_cotizacion on ventas_cotizaciones;
create trigger t4_vendedor_cotizacion before insert on ventas_cotizaciones for each row execute function tg_vendedor_cotizacion();

-- Lista de vendedores (rol o permiso Ventas) para elegir
create or replace function vendedores_ventas() returns table (id uuid, nombre text)
language sql stable security definer set search_path = public as $$
  select u.id, u.nombre_completo from usuarios u where _es_vendedor(u.id) and (select rol_actual()) is not null order by 2
$$;
grant execute on function vendedores_ventas() to authenticated;

-- Cambiar el vendedor de una cotización (maestro o gerente), con motivo. p_vendedor null = sin vendedor.
create or replace function cambiar_vendedor_venta(p_id uuid, p_vendedor uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare c ventas_cotizaciones; v_antes text; v_despues text;
begin
  if not coalesce(rol_actual() in ('maestro','gerente'), false) then raise exception 'El vendedor lo cambia el maestro o el gerente.'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 5 then raise exception 'Escriba el motivo del cambio.'; end if;
  select * into c from ventas_cotizaciones where id = p_id;
  if c.id is null or c.anulado then raise exception 'La cotización no existe o está anulada.'; end if;
  if p_vendedor is not null and not _es_vendedor(p_vendedor) then
    raise exception 'El vendedor debe ser un usuario activo con rol Ventas o con el permiso Ventas (no el maestro ni el gerente).';
  end if;
  if c.vendedor_id is not distinct from p_vendedor then return; end if;
  v_antes := coalesce((select nombre_completo from usuarios where id = c.vendedor_id), 'sin vendedor');
  v_despues := coalesce((select nombre_completo from usuarios where id = p_vendedor), 'sin vendedor');
  update ventas_cotizaciones set vendedor_id = p_vendedor,
         observacion = concat_ws(E'\n', nullif(observacion, ''), to_char(now() at time zone 'America/Guayaquil', 'DD/MM/YYYY') || ' · vendedor: ' || v_antes || ' → ' || v_despues || ' (' || trim(p_motivo) || ')')
   where id = p_id;
end $$;
grant execute on function cambiar_vendedor_venta(uuid, uuid, text) to authenticated;

-- La vista lleva el id del vendedor y quién elaboró la cotización
-- (se agregan columnas al final: create or replace conserva los permisos)
create or replace view v_ventas_cotizaciones as
select q.id, q.numero, q.fecha, q.cliente_id, cl.nombre as cliente, cl.ruc as cliente_ruc, cl.tipo as cliente_tipo, cl.telefono as cliente_telefono, cl.correo as cliente_correo, cl.direccion as cliente_direccion,
       q.vehiculo_id, coalesce(ve.codigo || coalesce(' · ' || ve.placa, ''), q.vehiculo_texto) as vehiculo, q.vehiculo_texto, q.contacto, q.validez_hasta,
       case when q.estado = 'enviada' and q.validez_hasta < (now() at time zone 'America/Guayaquil')::date then 'vencida' else q.estado end as estado_vista,
       q.estado, q.condiciones, q.observacion, q.iva_pct, q.subtotal_lista, q.descuento, q.subtotal, q.iva, q.total, q.con_descuento,
       case when (select tiene_permiso('ver_costos')) then q.costo end as costo,
       case when (select tiene_permiso('ver_costos')) and q.subtotal > 0 then round((q.subtotal - q.costo) / q.subtotal * 100, 1) end as margen_pct,
       q.aprobado_en, ua.nombre_completo as aprobado_por, q.comentario_aprobacion, q.enviada_en, q.respuesta_en, q.motivo_rechazo,
       q.orden_trabajo_id, o.numero as ot_numero, q.factura_numero, q.factura_fecha, uv.nombre_completo as vendedor, q.anulado, q.anulado_motivo, q.creado_en,
       q.guia_syscompsa, q.correo_descuento, q.finalizada_en, uf.nombre_completo as finalizada_por,
       q.sin_iva, q.sin_iva_motivo,
       q.correo_referencia,
       q.vendedor_id, uc.nombre_completo as elaborado_por
  from ventas_cotizaciones q join clientes cl on cl.id = q.cliente_id left join vehiculos ve on ve.id = q.vehiculo_id
  left join ordenes_trabajo o on o.id = q.orden_trabajo_id left join usuarios ua on ua.id = q.aprobado_por left join usuarios uv on uv.id = q.vendedor_id left join usuarios uf on uf.id = q.finalizada_por left join usuarios uc on uc.id = q.creado_por
 where (select ve_ventas());
grant select on v_ventas_cotizaciones to authenticated;

-- Comisiones: solo cobran los vendedores con rol o permiso Ventas; lo demás sale como «Sin vendedor (venta de la empresa)» sin bono.
create or replace function comisiones_mes(p_mes date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_ini date := date_trunc('month', p_mes)::date; v_fin date := (date_trunc('month', p_mes) + interval '1 month - 1 day')::date;
  v_vmin numeric := _cfg_num('comision_venta_minima', 2000); v_valta numeric := _cfg_num('comision_venta_alta', 10000);
  v_pvm numeric := _cfg_num('comision_pct_venta_media', 2); v_pva numeric := _cfg_num('comision_pct_venta_alta', 3);
  v_mmin numeric := _cfg_num('comision_margen_minimo', 33); v_malto numeric := _cfg_num('comision_margen_alto', 40);
  v_pmm numeric := _cfg_num('comision_pct_margen_medio', 1); v_pma numeric := _cfg_num('comision_pct_margen_alto', 1.5);
  v_ptec numeric := _cfg_num('comision_tecnico_pct_mo', 3); v_pjefe numeric := _cfg_num('comision_jefe_pct_utilidad', 2);
  v_jefe uuid := nullif((select valor from configuracion where clave = 'comision_jefe_usuario'), '')::uuid;
  r jsonb;
begin
  if rol_actual() is distinct from 'maestro' then raise exception 'Las comisiones solo las ve el maestro.'; end if;
  with q as (
    select c.id, c.numero, c.orden_trabajo_id, case when _es_vendedor(c.vendedor_id) then c.vendedor_id end as vendedor_id,
           coalesce(c.factura_fecha, (c.finalizada_en at time zone 'America/Guayaquil')::date, c.fecha) as fecha_factura, c.factura_numero, c.cliente_id
      from ventas_cotizaciones c
     where not c.anulado and c.estado in ('facturada','finalizada')
       and coalesce(c.factura_fecha, (c.finalizada_en at time zone 'America/Guayaquil')::date, c.fecha) between v_ini and v_fin
  ), l as (
    select q.id as cot_id, li.tipo, li.subtotal, li.costo_unitario * li.cantidad as costo
      from q join ventas_cotizacion_lineas li on li.cotizacion_id = q.id and not li.anulado
  ), cot as (
    select q.*, coalesce((select sum(subtotal) from l where l.cot_id = q.id), 0) as venta, coalesce((select sum(costo) from l where l.cot_id = q.id), 0) as costo,
           coalesce((select sum(subtotal) from l where l.cot_id = q.id and l.tipo = 'trabajo'), 0) as venta_mo
      from q
  ), ven as (
    select vendedor_id, count(*) as ventas, sum(venta) as venta, sum(costo) as costo,
           round((sum(venta) - sum(costo)) / nullif(sum(venta), 0) * 100, 1) as margen
      from cot group by vendedor_id
  ), ven2 as (
    select ven.*,
      case when venta < v_vmin then 0 when venta > v_valta then v_pva else v_pvm end as p_venta,
      case when venta < v_vmin or coalesce(margen, 0) < v_mmin then 0 when margen >= v_malto then v_pma else v_pmm end as p_margen
      from ven
  ), ven3 as (
    select ven2.*, case when vendedor_id is null or venta < v_vmin or coalesce(margen, 0) < v_mmin then 0 else p_venta + p_margen end as p_total from ven2
  ), -- Mano de obra repartida entre los técnicos de la OT de la cotización, según sus horas
  pesos as (
    select t.orden_trabajo_id, tt.tecnico_id, sum(coalesce(nullif(tt.horas, 0), nullif(tt.porcentaje, 0) / 100.0, 1)) as peso
      from ot_trabajo_tecnicos tt join ot_trabajos t on t.id = tt.trabajo_id and not t.anulado
     where not tt.anulado and t.orden_trabajo_id in (select orden_trabajo_id from cot where orden_trabajo_id is not null)
     group by 1, 2
  ), tec as (
    select p.tecnico_id, c.venta_mo * p.peso / sum(p.peso) over (partition by c.id) as venta_mo
      from cot c join pesos p on p.orden_trabajo_id = c.orden_trabajo_id where c.venta_mo > 0
  ), tec2 as (select tecnico_id, sum(venta_mo) as venta_mo from tec group by 1),
  tot as (select coalesce(sum(venta), 0) as venta, coalesce(sum(costo), 0) as costo from cot)
  select jsonb_build_object(
    'mes', to_char(v_ini, 'YYYY-MM'), 'desde', v_ini, 'hasta', v_fin,
    'parametros', jsonb_build_object('comision_venta_minima', v_vmin, 'comision_venta_alta', v_valta, 'comision_pct_venta_media', v_pvm, 'comision_pct_venta_alta', v_pva,
       'comision_margen_minimo', v_mmin, 'comision_margen_alto', v_malto, 'comision_pct_margen_medio', v_pmm, 'comision_pct_margen_alto', v_pma,
       'comision_tecnico_pct_mo', v_ptec, 'comision_jefe_pct_utilidad', v_pjefe, 'comision_jefe_usuario', v_jefe),
    'vendedores', coalesce((select jsonb_agg(jsonb_build_object(
        'vendedor_id', v.vendedor_id, 'nombre', coalesce(u.nombre_completo, 'Sin vendedor (venta de la empresa)'), 'ventas', v.ventas, 'venta', round(v.venta, 2), 'costo', round(v.costo, 2),
        'utilidad', round(v.venta - v.costo, 2), 'margen_pct', v.margen, 'pct_venta', v.p_venta, 'pct_margen', v.p_margen, 'pct_total', v.p_total,
        'comision', round(v.venta * v.p_total / 100, 2),
        'explicacion', case when v.vendedor_id is null then 'Sin vendedor: no paga bono'
                            when v.venta < v_vmin then 'Venta menor a $' || v_vmin || ': no paga bono'
                            when coalesce(v.margen, 0) < v_mmin then 'Margen bajo ' || v_mmin || ' %: anula el bono'
                            when v.venta > v_valta and v.margen >= v_malto then 'Venta alta + margen objetivo'
                            when v.venta > v_valta then 'Venta alta + buen margen'
                            when v.margen >= v_malto then 'Venta media + margen alto'
                            else 'Venta media + buen margen' end) order by v.venta desc)
      from ven3 v left join usuarios u on u.id = v.vendedor_id), '[]'::jsonb),
    'tecnicos', coalesce((select jsonb_agg(jsonb_build_object('tecnico_id', t.tecnico_id, 'nombre', te.nombres, 'venta_mo', round(t.venta_mo, 2),
        'pct', v_ptec, 'comision', round(t.venta_mo * v_ptec / 100, 2)) order by t.venta_mo desc)
      from tec2 t join tecnicos te on te.id = t.tecnico_id), '[]'::jsonb),
    'mo_sin_tecnico', round(coalesce((select sum(venta_mo) from cot) , 0) - coalesce((select sum(venta_mo) from tec2), 0), 2),
    'jefe', (select jsonb_build_object('usuario_id', v_jefe, 'nombre', (select nombre_completo from usuarios where id = v_jefe),
        'venta', round(venta, 2), 'utilidad', round(venta - costo, 2), 'margen_pct', round((venta - costo) / nullif(venta, 0) * 100, 1), 'pct', v_pjefe,
        'comision', case when v_jefe is not null and coalesce(round((venta - costo) / nullif(venta, 0) * 100, 1), 0) >= v_mmin then round((venta - costo) * v_pjefe / 100, 2) else 0 end,
        'explicacion', case when v_jefe is null then 'Elija quién es el jefe administrativo en Parámetros'
                            when coalesce(round((venta - costo) / nullif(venta, 0) * 100, 1), 0) < v_mmin then 'Margen del mes bajo ' || v_mmin || ' %: sin comisión'
                            else v_pjefe || ' % de la utilidad bruta del mes' end) from tot),
    'facturas', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'numero', c.numero, 'factura', c.factura_numero, 'fecha', c.fecha_factura,
        'vendedor', coalesce((select nombre_completo from usuarios where id = c.vendedor_id), 'Sin vendedor'), 'cliente', (select nombre from clientes where id = c.cliente_id),
        'venta', round(c.venta, 2), 'costo', round(c.costo, 2), 'venta_mo', round(c.venta_mo, 2),
        'ot', (select numero from ordenes_trabajo where id = c.orden_trabajo_id)) order by c.fecha_factura, c.numero) from cot c), '[]'::jsonb)
  ) into r;
  r := jsonb_set(r, '{total}', to_jsonb(round(
         coalesce((select sum((e->>'comision')::numeric) from jsonb_array_elements(r->'vendedores') e), 0)
       + coalesce((select sum((e->>'comision')::numeric) from jsonb_array_elements(r->'tecnicos') e), 0)
       + coalesce((r->'jefe'->>'comision')::numeric, 0), 2)));
  return r;
end $$;


notify pgrst, 'reload schema';
select 'Listo 121: vendedor por cotización. Vendedores: ' || coalesce((select string_agg(nombre_completo, ', ') from usuarios where _es_vendedor(id)), 'NINGUNO (dé a Steven el rol o el permiso Ventas)') as resultado;
