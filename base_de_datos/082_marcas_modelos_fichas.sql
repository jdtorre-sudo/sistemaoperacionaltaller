-- =====================================================================================================
-- 082 · Marca y modelo de cada unidad (Excel «Placas y vehículos actualizados») con una sola forma de escribirlos,
--       y fichas técnicas por modelo armadas con lo que dice el kardex
-- -----------------------------------------------------------------------------------------------------
-- 1) Pone marca y modelo a cada unidad según el Excel, unificando cómo se escriben:
--      CHEVROLET FRR / FRR1121 / FRR 1121 → FRR 1121 · JAC HFC1060KN AC / STD → HFC1060KN · KIA K3000 4X2 → K3000
--      MITSUBISHI FK6 → FK61F · CANTER según el modelo completo (FE84 o FE85)
--      FOTON AUMARK se separa en sus 5 camiones (filtros y aceite distintos): AUMARK BJ4259 (cabezal),
--      AUMARK C BJ1129, AUMARK S BJ1128, AUMARK S BJ1088 y AUMARK TX BJ1049.
--    El sistema de flota (SID) no manda marca ni modelo, así que la sincronización no los borra.
-- 2) Ficha técnica por modelo: para cada modelo y componente toma el artículo del kardex que usan más carros de ese
--    modelo (script privado 081) y la cantidad más común. No pisa fichas de modelo llenadas a mano.
-- 3) En cada carro, las líneas del kardex iguales a la ficha de su modelo se anulan (con motivo): las hereda del
--    modelo. Las que son distintas quedan como «distinto en este carro».
-- Se puede correr varias veces. Si no se corrió el 081, solo hace el punto 1.
-- =====================================================================================================

create temp table _mm (codigo text, marca text, modelo text);
insert into _mm values
('DC001','FOTON','AUMARK BJ4259'),
('DC002','FOTON','AUMARK BJ4259'),
('DF001','MITSUBISHI','CANTER FE85'),
('DP001','MITSUBISHI','CANTER FE85'),
('DP002','MITSUBISHI','CANTER FE85'),
('DP003','MITSUBISHI','CANTER FE85'),
('DP009','MITSUBISHI','CANTER FE85'),
('DP011','MITSUBISHI','CANTER FE85'),
('DP012','MITSUBISHI','CANTER FE85'),
('DP013','MITSUBISHI','FK61F'),
('DP015','MITSUBISHI','FK61F'),
('DP016','CHEVROLET','FRR 90L'),
('DP017','CHEVROLET','FRR 90L'),
('DP018','CHEVROLET','FRR 90L'),
('DP019','CHEVROLET','FRR 90L'),
('DP020','CHEVROLET','FRR 90L'),
('DP021','MITSUBISHI','FK61F'),
('DP022','MITSUBISHI','FK61F'),
('DP023','MITSUBISHI','FK61F'),
('DP024','MITSUBISHI','FK61F'),
('DP025','MITSUBISHI','FK61F'),
('DP026','MITSUBISHI','CANTER FE85'),
('DP027','MITSUBISHI','CANTER FE85'),
('DP028','MITSUBISHI','CANTER FE85'),
('DP029','MITSUBISHI','CANTER FE85'),
('DP030','MITSUBISHI','CANTER FE85'),
('DP031','MITSUBISHI','CANTER FE85'),
('DP032','MITSUBISHI','CANTER FE85'),
('DP033','MITSUBISHI','CANTER FE85'),
('DP034','MITSUBISHI','CANTER FE84'),
('DP035','MITSUBISHI','CANTER FE85'),
('DP036','MITSUBISHI','CANTER FE84'),
('DP037','CHEVROLET','NQR 75L'),
('DP038','CHEVROLET','NQR 75L'),
('DP039','CHEVROLET','NQR 75L'),
('DP040','CHEVROLET','NQR 75L'),
('DP041','CHEVROLET','NQR 75L'),
('DP042','CHEVROLET','NQR 75L'),
('DP043','CHEVROLET','NQR 75L'),
('DP044','CHEVROLET','NQR 75L'),
('DP045','CHEVROLET','FRR 90L'),
('DP046','CHEVROLET','FRR 90L'),
('DP047','CHEVROLET','FRR 90L'),
('DP048','MITSUBISHI','CANTER FE85'),
('DP049','MITSUBISHI','CANTER FE85'),
('DP050','MITSUBISHI','CANTER FE85'),
('DP051','CHEVROLET','NQR 75L'),
('DP052','CHEVROLET','NQR 75L'),
('DP053','CHEVROLET','NQR 75L'),
('DP054','CHEVROLET','NQR 75L'),
('DP055','CHEVROLET','NQR 75L'),
('DP056','CHEVROLET','FRR 90L'),
('DP057','CHEVROLET','FRR 90L'),
('DP058','CHEVROLET','FRR 90L'),
('DP059','CHEVROLET','FRR 90L'),
('DP060','CHEVROLET','FRR 90L'),
('DP061','CHEVROLET','FRR 90L'),
('DP062','CHEVROLET','FRR 90L'),
('DP063','CHEVROLET','FRR 90L'),
('DP064','CHEVROLET','FRR 90L'),
('DP065','CHEVROLET','FRR 90L'),
('DP066','CHEVROLET','FRR 90L'),
('DP067','CHEVROLET','NQR 75L'),
('DP068','CHEVROLET','NQR 75L'),
('DP069','CHEVROLET','NQR 75L'),
('DP070','CHEVROLET','NQR 75L'),
('DP071','CHEVROLET','NQR 75L'),
('DP072','CHEVROLET','NQR 75L'),
('DP073','CHEVROLET','NQR 75L'),
('DP074','CHEVROLET','NQR 75L'),
('DP075','CHEVROLET','NQR 75L'),
('DP076','CHEVROLET','NQR 75L'),
('DP077','CHEVROLET','FRR 1121'),
('DP078','CHEVROLET','FRR 1121'),
('DP079','CHEVROLET','FRR 1121'),
('DP080','CHEVROLET','FRR 1121'),
('DP081','CHEVROLET','FRR 1121'),
('DP082','CHEVROLET','FRR 1121'),
('DP083','CHEVROLET','FRR 1121'),
('DP084','CHEVROLET','FRR 1121'),
('DP085','HINO','XZU720L'),
('DP086','HINO','XZU720L'),
('DP087','HINO','XZU720L'),
('DP088','HINO','XZU720L'),
('DP089','HINO','XZU720L'),
('DP090','CHEVROLET','NQR 1015'),
('DP091','CHEVROLET','NQR 1015'),
('DP092','CHEVROLET','NQR 1015'),
('DP093','CHEVROLET','NQR 1015'),
('DP094','CHEVROLET','NQR 1015'),
('DP095','CHEVROLET','NQR 1015'),
('DP096','CHEVROLET','FRR 1121'),
('DP097','CHEVROLET','FRR 1121'),
('DP098','CHEVROLET','FRR 1121'),
('DP099','CHEVROLET','FRR 1121'),
('DP100','FOTON','AUMARK C BJ1129'),
('DP101','FOTON','AUMARK C BJ1129'),
('DP102','FOTON','AUMARK C BJ1129'),
('DP103','FOTON','AUMARK C BJ1129'),
('DP104','FOTON','AUMARK C BJ1129'),
('DP105','FOTON','AUMARK C BJ1129'),
('DP106','FOTON','AUMARK C BJ1129'),
('DP107','FOTON','AUMARK C BJ1129'),
('DP108','FOTON','AUMARK C BJ1129'),
('DP109','FOTON','AUMARK C BJ1129'),
('DP110','FOTON','AUMARK C BJ1129'),
('DP111','FOTON','AUMARK C BJ1129'),
('DP112','FOTON','AUMARK C BJ1129'),
('DP113','FOTON','AUMARK C BJ1129'),
('DP114','FOTON','AUMARK C BJ1129'),
('DP115','CHEVROLET','FRR 1121'),
('DP116','CHEVROLET','FRR 1121'),
('DP117','CHEVROLET','FRR 1121'),
('DP118','CHEVROLET','FRR 1121'),
('DP119','CHEVROLET','FRR 1121'),
('DP120','CHEVROLET','FRR 1121'),
('DP121','CHEVROLET','FRR 1121'),
('DP122','CHEVROLET','FRR 1121'),
('DP123','CHEVROLET','FRR 1121'),
('DP124','CHEVROLET','FRR 1121'),
('DP125','CHEVROLET','NQR 1015'),
('DP126','CHEVROLET','NQR 1015'),
('DP127','CHEVROLET','NQR 1015'),
('DP128','CHEVROLET','NQR 1015'),
('DP129','CHEVROLET','NQR 1015'),
('DP130','CHEVROLET','NQR 1015'),
('DP131','CHEVROLET','NQR 1015'),
('DP132','CHEVROLET','NQR 1015'),
('DP133','CHEVROLET','NQR 1015'),
('DP134','CHEVROLET','NQR 1015'),
('DP135','CHEVROLET','NQR 1015'),
('DP136','CHEVROLET','NQR 1015'),
('DP137','CHEVROLET','NQR 1015'),
('DP138','CHEVROLET','NQR 1015'),
('DP139','CHEVROLET','NQR 1015'),
('DP140','FOTON','AUMARK S BJ1088'),
('DP141','FOTON','AUMARK S BJ1088'),
('DP142','CHEVROLET','FRR 1121'),
('DP143','CHEVROLET','FRR 1121'),
('DP144','CHEVROLET','FRR 1121'),
('DP145','CHEVROLET','FRR 1121'),
('DP146','CHEVROLET','FRR 1121'),
('DP147','CHEVROLET','FRR 1121'),
('DP148','CHEVROLET','FRR 1121'),
('DP149','CHEVROLET','FRR 1121'),
('DP150','CHEVROLET','FRR 1121'),
('DP151','CHEVROLET','FRR 1121'),
('DP152','HINO','XZU720L'),
('DP153','HINO','XZU720L'),
('DP154','HINO','FC9JJ7A'),
('DP155','HINO','FC9JJ7A'),
('DP156','HINO','FC9JJ7A'),
('DP157','HINO','FC9JJ7A'),
('DP158','HINO','FC9JJ7A'),
('DP159','HINO','FC9JJ7A'),
('DP160','HINO','FC9JJ7A'),
('DP161','HINO','FC9JJ7A'),
('DP162','FOTON','AUMARK S BJ1128'),
('DP163','FOTON','AUMARK S BJ1128'),
('DP164','FOTON','AUMARK S BJ1128'),
('DP165','FOTON','AUMARK S BJ1128'),
('DP167','FOTON','AUMARK S BJ1088'),
('DP168','FOTON','AUMARK S BJ1088'),
('DP169','FOTON','AUMARK S BJ1088'),
('DP170','FOTON','AUMARK S BJ1128'),
('DP171','FOTON','AUMARK S BJ1128'),
('DP172','FOTON','AUMARK S BJ1128'),
('DP173','JAC','HFC1120KNR'),
('DP174','JAC','HFC1120KNR'),
('DP175','JAC','HFC1120KNR'),
('DP176','JAC','HFC1120KNR'),
('DP177','JAC','HFC1120KNR'),
('DP178','JAC','HFC1120KNR'),
('DP179','JAC','HFC1120KNR'),
('DP180','JAC','HFC1120KNR'),
('DP181','JAC','HFC1120KNR'),
('DP182','JAC','HFC1120KNR'),
('DR001','CHEVROLET','NMR 85H'),
('DR002','FOTON','AUMARK TX BJ1049'),
('DR003','FOTON','AUMARK TX BJ1049'),
('DR004','FOTON','AUMARK TX BJ1049'),
('DR005','FOTON','AUMARK TX BJ1049'),
('DR007','JAC','HFC1040KN'),
('KIA','KIA','K3000'),
('DP2001','CHEVROLET','FRR 1121'),
('DP2002','CHEVROLET','FRR 1121'),
('DP2003','CHEVROLET','FRR 1121'),
('DP2004','CHEVROLET','FRR 1121'),
('DP2005','CHEVROLET','FRR 1121'),
('DP2006','CHEVROLET','FRR 1121'),
('DP2007','CHEVROLET','FRR 1121'),
('DP2008','JAC','HFC1120KNR'),
('DP2009','JAC','HFC1120KNR'),
('DP2010','JAC','HFC1120KNR'),
('DP2011','JAC','HFC1120KNR'),
('DP2012','JAC','HFC1120KNR'),
('DP2013','JAC','HFC1120KNR'),
('DP2014','JAC','HFC1120KNR'),
('DP2015','JAC','HFC1120KNR'),
('DP2016','JAC','HFC1120KNR'),
('DP2017','JAC','HFC1120KNR'),
('DP2018','JAC','HFC1120KNR'),
('DP2019','JAC','HFC1120KNR'),
('DP2020','JAC','HFC1120KNR'),
('DP2021','JAC','HFC1120KNR'),
('DP2022','JAC','HFC1120KNR'),
('DP2023','JAC','HFC1120KNR'),
('DP2024','JAC','HFC1120KNR'),
('DP2025','JAC','HFC1120KNR'),
('DP2026','JAC','HFC1120KNR'),
('DP2027','JAC','HFC1120KNR'),
('DP2028','JAC','HFC1120KNR'),
('DP2029','JAC','HFC1120KNR'),
('DP2030','JAC','HFC1120KNR'),
('DP2031','JAC','HFC1120KNR'),
('DP2032','JAC','HFC1120KNR'),
('DP2033','JAC','HFC1120KNR'),
('DP2034','JAC','HFC1120KNR'),
('DP2035','JAC','HFC1120KNR'),
('DP2036','JAC','HFC1120KNR'),
('DP2037','JAC','HFC1120KNR'),
('DP2038','JAC','HFC1120KNR'),
('DP2039','JAC','HFC1120KNR'),
('DP2040','JAC','HFC1120KNR'),
('DP2041','JAC','HFC1120KNR'),
('DP2042','JAC','HFC1120KNR'),
('DP2043','JAC','HFC1120KNR'),
('DP2044','JAC','HFC1120KNR'),
('DP2045','JAC','HFC1120KNR'),
('DP2046','JAC','HFC1120KNR'),
('DP2047','JAC','HFC1120KNR'),
('DP2048','JAC','HFC1120KNR'),
('DP2049','JAC','HFC1120KNR'),
('DP2050','JAC','HFC1120KNR'),
('DP2051','JAC','HFC1060KN'),
('DP2052','JAC','HFC1060KN'),
('DP2053','JAC','HFC1060KN'),
('DP2054','JAC','HFC1060KN'),
('DP2055','JAC','HFC1060KN'),
('DP2056','JAC','HFC1060KN'),
('DP2057','JAC','HFC1060KN'),
('DP2058','JAC','HFC1060KN'),
('DP2059','JAC','HFC1060KN'),
('DP2060','JAC','HFC1060KN'),
('DP2061','JAC','HFC1120KNR'),
('DP2062','JAC','HFC1120KNR'),
('DP2063','JAC','HFC1120KNR'),
('DP2064','JAC','HFC1120KNR'),
('DP2065','JAC','HFC1120KNR'),
('DP2066','JAC','HFC1120KNR'),
('DP2067','JAC','HFC1120KNR'),
('DP2068','JAC','HFC1120KNR'),
('DP2069','JAC','HFC1120KNR'),
('DP2070','JAC','HFC1120KNR'),
('DP2071','JAC','HFC1120KNR'),
('DP2072','JAC','HFC1120KNR');

create or replace function pg_temp._cod(t text) returns text language sql immutable as $$
  select regexp_replace(regexp_replace(upper(coalesce(t, '')), '[^A-Z0-9]', '', 'g'), '^([A-Z]+)0*([0-9])', '\1\2') $$;

-- 1) Marca y modelo
update vehiculos v set marca = m.marca, modelo = m.modelo
  from _mm m
 where pg_temp._cod(v.codigo) = pg_temp._cod(m.codigo)
   and (v.marca is distinct from m.marca or v.modelo is distinct from m.modelo);
-- Las unidades que no están en el Excel: misma forma de escribir
update vehiculos set marca = upper(trim(marca)), modelo = upper(regexp_replace(trim(modelo), '\s+', ' ', 'g'))
 where (marca is distinct from upper(trim(marca)) or modelo is distinct from upper(regexp_replace(trim(modelo), '\s+', ' ', 'g')));
update vehiculos set modelo = 'FRR 1121' where marca = 'CHEVROLET' and replace(modelo, ' ', '') in ('FRR', 'FRR1121');
update vehiculos set modelo = 'HFC1060KN' where marca = 'JAC' and modelo like 'HFC1060KN%' and modelo <> 'HFC1060KN';
update vehiculos set modelo = 'K3000' where marca = 'KIA' and modelo like 'K3000%' and modelo <> 'K3000';
update vehiculos set modelo = 'FK61F' where marca = 'MITSUBISHI' and modelo = 'FK6';

-- 2) Ficha por modelo desde las líneas del kardex de sus carros
create temp table _votos as
with it as (
  select upper(trim(v.marca)) as marca, upper(trim(v.modelo)) as modelo, i.componente_id, i.vehiculo_id, i.articulo_id, i.cantidad,
         coalesce(i.articulo_id::text, split_part(i.especificacion, ' · ', 1)) as clave,
         case when i.articulo_id is null then split_part(i.especificacion, ' · ', 1) end as nombre
    from fichas_mantenimiento_items i join vehiculos v on v.id = i.vehiculo_id
   where not i.anulado and i.especificacion like '%Del kardex:%' and coalesce(trim(v.marca), '') <> '' and coalesce(trim(v.modelo), '') <> ''
), v as (
  select marca, modelo, componente_id, clave, count(distinct vehiculo_id) as n, mode() within group (order by cantidad) as cant,
         (array_agg(articulo_id))[1] as articulo_id, max(nombre) as nombre
    from it group by 1, 2, 3, 4
)
select distinct on (marca, modelo, componente_id) v.*, sum(n) over (partition by marca, modelo, componente_id) as total
  from v order by marca, modelo, componente_id, n desc, cant desc;

insert into fichas_mantenimiento (marca, modelo, observacion)
select distinct x.marca, x.modelo, 'Armada con lo que bodega despachó en el kardex (082). Revísela.'
  from _votos x where not exists (select 1 from fichas_mantenimiento f where not f.anulado and f.marca = x.marca and f.modelo = x.modelo);

insert into fichas_mantenimiento_items (ficha_id, componente_id, cantidad, especificacion, articulo_id, cantidad_articulo)
select f.id, x.componente_id, x.cant,
       coalesce(x.nombre || ' · ', '') || 'Del kardex: lo usan ' || x.n || ' de ' || x.total || ' carro(s) del modelo',
       x.articulo_id, case when x.articulo_id is not null then x.cant end
  from _votos x join fichas_mantenimiento f on not f.anulado and f.marca = x.marca and f.modelo = x.modelo
 where not exists (select 1 from fichas_mantenimiento_items i where i.ficha_id = f.id and i.componente_id = x.componente_id and not i.anulado);

-- 3) En el carro quedan solo las diferencias con su modelo
update fichas_mantenimiento_items iv set anulado = true, anulado_motivo = 'Igual a la ficha del modelo (082): la hereda', anulado_en = now()
  from vehiculos v, fichas_mantenimiento f, fichas_mantenimiento_items im
 where iv.vehiculo_id = v.id and not iv.anulado and iv.especificacion like '%Del kardex:%'
   and not f.anulado and f.marca = upper(trim(v.marca)) and f.modelo = upper(trim(v.modelo))
   and im.ficha_id = f.id and im.componente_id = iv.componente_id and not im.anulado
   and im.cantidad is not distinct from iv.cantidad
   and coalesce(im.articulo_id::text, split_part(im.especificacion, ' · ', 1)) = coalesce(iv.articulo_id::text, split_part(iv.especificacion, ' · ', 1));

select 'Listo 082: ' || (select count(*) from vehiculos v where exists (select 1 from _mm m where pg_temp._cod(m.codigo) = pg_temp._cod(v.codigo)))
       || ' unidades con marca y modelo del Excel; ' || (select count(*) from fichas_mantenimiento f where not f.anulado and exists (select 1 from fichas_mantenimiento_items i where i.ficha_id = f.id and not i.anulado)) || ' modelos con ficha técnica; '
       || (select count(distinct vehiculo_id) from fichas_mantenimiento_items where vehiculo_id is not null and not anulado) || ' carros con algo distinto a su modelo.' as resultado;
