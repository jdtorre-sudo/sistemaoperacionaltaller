-- =====================================================================================================
-- 086 · Rol nuevo: Analista de información
-- -----------------------------------------------------------------------------------------------------
-- Solo consulta el tablero «Costo de mantenimiento vs km» (no lo cambia ni carga archivos) y descarga
-- en Excel las OC y S3 del período que elija. No ve OT, bodega, compras ni nada más del taller.
-- Guardar el tablero sigue siendo solo del maestro. Se puede correr varias veces.
-- =====================================================================================================

alter table usuarios drop constraint if exists usuarios_rol_check;
alter table usuarios add constraint usuarios_rol_check check (rol in ('maestro','gerente','supervisor','bodega','tecnico','compras','controlista','proveedor',
  'lider_taller','ventas','coordinador_flota','operador_montacargas','supervisor_montacargas','jefe_montacargas','analista'));

comment on column usuarios.rol is 'maestro | gerente (todo menos Maestros, usuarios y parámetros) | supervisor | bodega | tecnico | compras | controlista | proveedor | lider_taller | ventas | coordinador_flota (solo consulta) | operador_montacargas | supervisor_montacargas | jefe_montacargas | analista (analista de información: solo el tablero de costo por km y su reporte de OC y S3).';

-- Quién ve el tablero: el maestro y el analista de información
create or replace function ve_costo_km() returns boolean
language sql stable security definer set search_path = public as $$ select es_maestro() or coalesce(rol_actual() = 'analista', false) $$;
revoke all on function ve_costo_km() from public, anon;
grant execute on function ve_costo_km() to authenticated;

create or replace function costo_km_leer() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not ve_costo_km() then raise exception 'Este tablero es solo para el maestro y el analista de información.'; end if;
  return (select jsonb_build_object('datos_gz', t.datos_gz, 'bytes', t.bytes, 'actualizado_en', t.actualizado_en,
                                    'actualizado_por', (select nombre_completo from usuarios where id = t.actualizado_por))
            from tablero_costo_km t where id = 1);
end $$;

create or replace function costo_km_codigos_inventario() returns text[]
language plpgsql stable security definer set search_path = public as $$
begin
  if not ve_costo_km() then raise exception 'Este tablero es solo para el maestro y el analista de información.'; end if;
  return coalesce((select array_agg(distinct upper(trim(codigo)) order by upper(trim(codigo)))
                     from articulos
                    where tipo = 'CONTABLE' and not anulado and coalesce(trim(codigo), '') <> ''), '{}');
end $$;
revoke all on function costo_km_leer(), costo_km_codigos_inventario() from public, anon;
grant execute on function costo_km_leer(), costo_km_codigos_inventario() to authenticated;
-- costo_km_guardar no cambia: solo el maestro.

comment on function ve_costo_km() is 'true = puede ver el tablero de costo por km (maestro o analista de información). Guardarlo es solo del maestro.';

select 'Listo 086: rol Analista de información creado. Créele el usuario en Maestros → Usuarios.' as resultado;
