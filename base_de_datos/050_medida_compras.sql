-- =====================================================================
-- 050 · Medida en las líneas de la solicitud de compra: Unidades, Litros o Galones.
-- Se guarda como UND, LT o GL. Lo escrito a mano (UNIDAD, LITROS, GAL…) se lleva a una de las tres.
-- Las líneas viejas con otra medida (ej. SERV, PAR) se quedan como están: no se cambia nada guardado;
-- solo al crear una línea o al cambiarle la medida se exige una de las tres
-- (salvo que sea copia de una línea vieja con esa medida). Se puede correr más de una vez.
-- =====================================================================
create or replace function _medida_compra(p text) returns text
language sql immutable as $$
  select case
    when x is null or x ~ '^(U|UN|UND|UNDS|UNID|UNIDAD|UNIDADES)$' then 'UND'
    when x ~ '^(L|LT|LTS|LTR|LITRO|LITROS)$' then 'LT'
    when x ~ '^(GL|GLS|GAL|GALON|GALONES)$' then 'GL'
    else x end
  from (select nullif(upper(translate(trim(coalesce(p, '')), 'óÓ.', 'oO')), '') as x) t
$$;
comment on function _medida_compra(text) is 'Lleva la medida de una línea de compra a UND, LT o GL (050).';

create or replace function tg_medida_compra() returns trigger
language plpgsql as $$
begin
  if tg_op = 'UPDATE' and new.unidad is not distinct from old.unidad then return new; end if;
  new.unidad := _medida_compra(new.unidad);
  -- Una medida vieja que ya existe (al pasar una línea antigua a otra SC, ej. al adjudicar parcial) se respeta
  if new.unidad not in ('UND', 'LT', 'GL')
     and not exists (select 1 from compras_lineas c where c.unidad = new.unidad and c.id is distinct from new.id) then
    raise exception 'La medida debe ser Unidades, Litros o Galones (llegó “%”).', new.unidad;
  end if;
  return new;
end $$;
drop trigger if exists t1_medida on compras_lineas;
create trigger t1_medida before insert or update of unidad on compras_lineas
  for each row execute function tg_medida_compra();
comment on column compras_lineas.unidad is 'Medida de lo que se pide: UND (unidades), LT (litros) o GL (galones). Desde el 050; líneas anteriores pueden tener otra.';
