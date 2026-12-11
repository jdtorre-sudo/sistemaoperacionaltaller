-- Prueba del 068: ninguna función de la base hace UPDATE o DELETE sin WHERE (Supabase lo bloquea con "safeupdate").
-- Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP on
set client_min_messages = warning;
do $$
declare f record; st text; malas text := '';
begin
  for f in select p.oid::regprocedure::text as nombre, pg_get_functiondef(p.oid) as d
             from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind in ('f','p') and p.prolang <> 13 loop
    -- quita comentarios de una línea y separa por sentencias
    foreach st in array regexp_split_to_array(regexp_replace(f.d, '--[^\n]*', '', 'g'), ';') loop
      st := regexp_replace(st, '\s+', ' ', 'g');
      if st ~* '(^|[^a-z_])(update|delete from) [a-z_]+( |$)' and st !~* '\mwhere\M' and st !~* '\mcurrent of\M'
         and st !~* 'do update' and st !~* '(update|delete from) (set|of|on|to) ' and st !~* 'for (update|delete)'
         and st !~* 'on (update|delete)' and st !~* '''[^'']*(update|delete from)' then
        malas := malas || f.nombre || ': ' || left(substring(st from '(?i)((update|delete from) .*)'), 90) || E'\n';
      end if;
    end loop;
  end loop;
  assert malas = '', E'funciones con UPDATE/DELETE sin WHERE:\n' || malas;
end $$;
-- La sincronización de flota (que revisa las alertas de actas) corre de punta a punta
select revisar_alertas_actas() is not null as alertas_ok;
\echo Prueba 068: TODO OK
