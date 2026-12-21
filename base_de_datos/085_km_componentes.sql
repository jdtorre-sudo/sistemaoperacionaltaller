-- =====================================================================================================
-- 085 · Registro de componentes: el km de cada cambio sale solo del sistema de flota
-- -----------------------------------------------------------------------------------------------------
-- Las lecturas de km de cada día (054) llegan solas del sistema de flota (cada 5 minutos), de actas y
-- de OT. Este script asegura que la pantalla pueda leerlas (permiso de lectura de odometro_diario).
-- Con eso, Inventarios → Registro de componentes usa la lectura del día del cambio cuando el cambio
-- no trae km, sugiere el km al registrar uno a mano y muestra el km actual de cada unidad.
-- Se puede correr varias veces.
-- =====================================================================================================

grant select on odometro_diario to authenticated;
grant select on v_odometro_diario to authenticated;
notify pgrst, 'reload schema';

select 'Listo 085: ' || (select count(distinct vehiculo_id) from odometro_diario) || ' unidades con lecturas de km; la última del '
       || coalesce(to_char((select max(fecha) from odometro_diario), 'DD/MM/YYYY'), '—') || '.' as resultado;
