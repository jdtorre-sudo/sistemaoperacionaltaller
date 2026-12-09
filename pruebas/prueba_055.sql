-- Prueba del arreglo 055. Antes: reiniciar_bd.sh.
-- Simula lo que pasó en producción: reglas de "creado_por" puestas en tablas que no tienen esa columna.
\set ON_ERROR_STOP 1
create trigger t1_columnas_comunes before insert or update on notificaciones for each row execute function tg_columnas_comunes();
create trigger t1_columnas_comunes before insert or update on odometro_diario for each row execute function tg_columnas_comunes();
do $$ begin
  begin
    update vehiculos set lectura_actual = lectura_actual + 10 where codigo = 'DP151';
    raise exception 'debió fallar';
  exception when others then assert sqlerrm like '%has no field%', sqlerrm; end;
end $$;
\i base_de_datos/055_reglas_comunes_seguras.sql
do $$ begin
  update vehiculos set lectura_actual = lectura_actual + 10 where codigo = 'DP151';
  insert into notificaciones (usuario_id, tipo, titulo) select id, 'prueba', 'Prueba 055' from usuarios limit 1;
  assert not exists (select 1 from pg_trigger t where t.tgname in ('t1_columnas_comunes', 't9_auditoria')
                       and not exists (select 1 from information_schema.columns c where c.table_schema = 'public'
                                         and c.table_name = t.tgrelid::regclass::text and c.column_name = 'creado_por')), 'ninguna tabla sin creado_por tiene las reglas';
  assert (select count(*) from pg_trigger where tgname = 't1_columnas_comunes' and tgrelid = 'compras_solicitudes'::regclass) = 1, 'las tablas normales las conservan';
  -- volver a correr la función (como hacen 007 a 042) ya no las pone mal
  perform aplicar_reglas_comunes();
  update vehiculos set lectura_actual = lectura_actual + 10 where codigo = 'DP151';
end $$;
\echo 'Prueba 055 (reglas comunes seguras): TODO OK'
