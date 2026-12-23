-- 096: los turnos de SID cuyo motivo es «acta» (ej. «acta», «ACTA», «ACTA DE ENTREGA») van SOLO al módulo de Actas,
--      igual que los de «chofer liberado»: ya no salen en el tablero de solicitudes del taller.
--  · _sid_tipo_acta(motivo) devuelve 'acta' para esos; 'liberado' y 'mantenimiento' siguen igual.
--  · Se dan por atendidos solos al hacer un acta de esa unidad, o el controlista los marca con una nota.
--  · Las que ya tienen OT siguen viéndose en el taller (como siempre). No se borra nada ni se avisa a SID.
-- Ejecutar en Supabase → SQL Editor, después del 095. Se puede correr más de una vez.

do $$ begin
  if not exists (select 1 from information_schema.columns where table_name = 'sid_config' and column_name = 'origenes') then
    raise exception 'Falta correr primero 095_sid_solo_turnos.sql. Córralo y vuelva a correr este 096.';
  end if;
end $$;

create or replace function _sid_tipo_acta(p_motivo text) returns text
language sql immutable as $$
  select case
    when coalesce(p_motivo, '') ~* 'liberad' then 'liberado'
    when coalesce(p_motivo, '') ~* 'asignada\s+a\s+(mantenimiento|taller\s+parado)' then 'mantenimiento'
    when coalesce(p_motivo, '') ~* '\macta\M' then 'acta'   -- 096: el coordinador pide un acta
  end
$$;

notify pgrst, 'reload schema';
select 'Listo 096: los pedidos de «acta» de SID van solo al módulo de Actas. Hay '
       || (select count(*) from sid_turnos where _sid_tipo_acta(motivo) = 'acta') || ' de ese tipo.' as resultado;
