set client_min_messages = warning;
-- =====================================================================
-- 055 · Arreglo: "record new has no field creado_por"
-- La función aplicar_reglas_comunes() (la llaman 007 a 042 al final) ponía a
-- TODAS las tablas las reglas "quién lo creó" (t1_columnas_comunes) y la
-- bitácora (t9_auditoria). Si se vuelve a correr uno de esos scripts después
-- del 047, también se las pone a tablas que no tienen esas columnas
-- (notificaciones, notif_suscripciones, tablero_costo_km, odometro_diario) y
-- falla todo lo que escribe en ellas: aprobar compras (avisos), el km diario...
-- Ahora solo se ponen en tablas que tienen la columna creado_por, y esta
-- ejecución quita las que estaban mal puestas. No borra ningún dato.
-- =====================================================================

create or replace function aplicar_reglas_comunes() returns void
language plpgsql as $$
declare t record; v_comunes boolean;
begin
  for t in select table_name from information_schema.tables
           where table_schema = 'public' and table_type = 'BASE TABLE' loop
    execute format('drop trigger if exists t0_sin_borrar on %I', t.table_name);
    execute format('create trigger t0_sin_borrar before delete on %I for each row execute function tg_prohibir_borrado()', t.table_name);
    continue when t.table_name = 'bitacora_auditoria';
    v_comunes := exists (select 1 from information_schema.columns
                         where table_schema = 'public' and table_name = t.table_name and column_name = 'creado_por');
    execute format('drop trigger if exists t1_columnas_comunes on %I', t.table_name);
    execute format('drop trigger if exists t9_auditoria on %I', t.table_name);
    -- Tablas sin creado_por (avisos, km diario, tablero): no llevan estas reglas
    if v_comunes then
      execute format('create trigger t1_columnas_comunes before insert or update on %I for each row execute function tg_columnas_comunes()', t.table_name);
      if t.table_name <> 'contadores_documento' then
        execute format('create trigger t9_auditoria after insert or update on %I for each row execute function tg_auditoria()', t.table_name);
      end if;
    end if;
    if exists (select 1 from information_schema.columns
               where table_schema = 'public' and table_name = t.table_name and column_name = 'anulado') then
      execute format('drop trigger if exists t2_anulacion on %I', t.table_name);
      execute format('create trigger t2_anulacion before update on %I for each row execute function tg_anulacion()', t.table_name);
    end if;
  end loop;
end $$;
do $$ begin perform aplicar_reglas_comunes(); end $$;

notify pgrst, 'reload schema';
