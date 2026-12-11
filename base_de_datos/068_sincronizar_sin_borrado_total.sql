-- 068 · Arreglo: "No se pudo sincronizar · DELETE requires a WHERE clause".
-- Supabase no deja borrar ni cambiar TODAS las filas de una tabla sin poner una condición (protección "safeupdate").
-- Desde el 059 la sincronización de flota revisa las alertas de actas, y esa revisión vaciaba una tabla temporal sin
-- condición: por eso fallaban el botón "Sincronizar ahora", la PC de la oficina y la carga manual del .json.
-- Se corrige ahí y en otras 2 funciones con el mismo detalle (cambiar la clave de aprobación y aplicar el kardex importado).
-- No cambia ningún dato. Ejecutar en Supabase → SQL Editor, después del 067. Se puede correr más de una vez.
do $$
declare
  f record; d text; n int := 0;
  arreglos constant text[][] := array[
    array['revisar_alertas_actas()',              'delete from _alertas_ahora;',                                   'delete from _alertas_ahora where true;'],
    array['fijar_clave_aprobacion(text)',         'update clave_aprobacion set clave_cifrada = crypt(p_nueva, gen_salt(''bf''));', 'update clave_aprobacion set clave_cifrada = crypt(p_nueva, gen_salt(''bf'')) where true;'],
    array['aplicar_kardex_importado(uuid)',       'proximo_dias = coalesce(_num(v->>''prox'')::int, proximo_dias);', 'proximo_dias = coalesce(_num(v->>''prox'')::int, proximo_dias) where true;']];
begin
  for i in 1 .. array_length(arreglos, 1) loop
    if to_regprocedure(arreglos[i][1]) is null then continue; end if;
    d := pg_get_functiondef(arreglos[i][1]::regprocedure);
    if position(arreglos[i][2] in d) > 0 then
      execute replace(d, arreglos[i][2], arreglos[i][3]);
      n := n + 1;
    elsif position(arreglos[i][3] in d) = 0 then
      raise exception '068: no encontré el texto a corregir en %', arreglos[i][1];
    end if;
  end loop;
  raise notice '068: % función(es) corregida(s)', n;
end $$;

notify pgrst, 'reload schema';
select 'Listo 068: la sincronización de flota ya no choca con la protección de Supabase. Vuelva a tocar “Sincronizar ahora”.' as resultado;
