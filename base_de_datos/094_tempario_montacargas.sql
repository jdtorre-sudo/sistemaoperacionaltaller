-- 094: tempario de montacargas 3 toneladas (mecánica, tornería y soldadura), del Excel del asesor de montacargas.
--  · 10 cápsulas y 61 trabajos con su código (PM-01, HID-01, …, TOR-05) en el tempario de MONTACARGAS.
--  · Toyota, Utilev y Heli 4x2 usan el tiempo normal. HANGCHA 4x4 tiene su tiempo propio (doble tracción,
--    cubos reductores, protecciones): se usa solo cuando la marca del montacargas dice Hangcha (o 4x4).
--  · Las notas técnicas del asesor quedan en cada trabajo. Soldadura va al taller de soldadura; tornería, a mecánica.
--  · Se puede correr más de una vez: si el código ya existe, actualiza su tiempo y su nota (no duplica).
-- Ejecutar en Supabase → SQL Editor, después del 093.

do $$ begin
  if not exists (select 1 from pg_proc where proname = 'ligar_cotizacion_ot') then
    raise exception 'Falta correr primero 093_cotizacion_rentados.sql. Córralo y vuelva a correr este 094.';
  end if;
end $$;

alter table intervenciones add column if not exists horas_4x4 numeric(7,3) check (horas_4x4 is null or horas_4x4 >= 0);
comment on column intervenciones.horas_4x4 is 'Montacargas: horas del tempario para equipos 4x4 (Hangcha). Vacío = las mismas horas normales (094).';

begin;
create temp table _mc_sis (orden int, nombre text, taller text, icono text) on commit drop;
create temp table _mc_int (codigo text, sistema text, nombre text, horas numeric, horas_4x4 numeric, nota text, orden int) on commit drop;
insert into _mc_sis (orden, nombre, taller, icono) values
  (1, 'Mantenimiento Preventivo', 'mecanica', 'fa-oil-can'),
  (2, 'Sistema Hidráulico y Mangueras', 'mecanica', 'fa-droplet'),
  (3, 'Mástil y Estructura', 'mecanica', 'fa-arrows-up-down'),
  (4, 'Sistema de Motor', 'mecanica', 'fa-gears'),
  (5, 'Transmisión y Tracción', 'mecanica', 'fa-gear'),
  (6, 'Frenos, Ruedas y Masas', 'mecanica', 'fa-circle-stop'),
  (7, 'Dirección y Eje Trasero', 'mecanica', 'fa-dharmachakra'),
  (8, 'Sistema Eléctrico', 'mecanica', 'fa-bolt'),
  (9, 'Soldadura y Estructuras', 'soldadura', 'fa-fire'),
  (10, 'Tornería y Maquinado', 'mecanica', 'fa-screwdriver-wrench');
insert into _mc_int (codigo, sistema, nombre, horas, horas_4x4, nota, orden) values
  ('PM-01', 'Mantenimiento Preventivo', 'Mantenimiento Preventivo 250 Hrs (Aceite motor, filtro aceite, filtro aire, engrase general e inspección)', 1.5, 2, 'Hangcha 4x4 requiere engrase de crucetas y cardán delantero adicional.', 1),
  ('PM-02', 'Mantenimiento Preventivo', 'Mantenimiento Preventivo 500 Hrs (Incluye PM-01 + filtros combustible/GLP, limpieza radiador y revisión frenos)', 2.5, 3, 'Verificar presión de neumáticos todo terreno en Hangcha 4x4.', 2),
  ('PM-03', 'Mantenimiento Preventivo', 'Mantenimiento Preventivo 1000 Hrs (Incluye PM-02 + aceite hidráulico, aceite transmisión y filtros hidráulicos)', 4.5, 5.5, 'En 4x4 incluye cambio de aceite de diferencial delantero y caja transferencia.', 3),
  ('PM-04', 'Mantenimiento Preventivo', 'Lavado técnico a presión y engrase completo de mástil, cadenas, chasis y ejes', 1.5, 2, 'Mayor acumulación de lodo/tierra en chasis 4x4.', 4),
  ('HID-01', 'Sistema Hidráulico y Mangueras', 'Cambio de manguera hidráulica interna de mástil (polea de elevación libre / etapa secundaria) - por línea', 1.5, 1.5, 'Requiere despresurizar, guiar por poleas y regular tensión.', 5),
  ('HID-02', 'Sistema Hidráulico y Mangueras', 'Cambio de manguera hidráulica de desplazador lateral (Side Shifter) - tramo corto delantero', 1, 1, 'Acceso directo en carro porta-horquillas.', 6),
  ('HID-03', 'Sistema Hidráulico y Mangueras', 'Cambio de manguera hidráulica de cilindro de inclinación (Tilt) - por línea', 1.5, 1.5, 'Retirar piso/tapa central para acceso al banco de válvulas.', 7),
  ('HID-04', 'Sistema Hidráulico y Mangueras', 'Cambio de manguera hidráulica de dirección (Orbitrol a cilindro trasero) - por línea', 1.5, 2, 'En Hangcha 4x4 el ruteo por chasis articulado/reforzado toma más tiempo.', 8),
  ('HID-05', 'Sistema Hidráulico y Mangueras', 'Cambio de manguera hidráulica de alta presión principal (Bomba hidráulica a banco de válvulas)', 2, 2.5, 'Incluye reposición de nivel de aceite hidráulico y purga.', 9),
  ('HID-06', 'Sistema Hidráulico y Mangueras', 'Cambio de manguera de succión o retorno de tanque hidráulico (incluye abrazaderas/racores)', 1.5, 2, 'Requiere drenar parcialmente o bloquear succión del tanque.', 10),
  ('HID-07', 'Sistema Hidráulico y Mangueras', 'Cambio de juego completo de mangueras del mástil (3ra y 4ta función / aditamentos)', 3.5, 3.5, 'Aplica cuando se reemplaza el kit completo por desgaste o rotura múltiple.', 11),
  ('HID-08', 'Sistema Hidráulico y Mangueras', 'Cambio de sellos de cilindro de inclinación (Tilt) - por unidad', 2, 2.5, 'Desmontaje de pines, cambio de kit de sellos y montaje.', 12),
  ('HID-09', 'Sistema Hidráulico y Mangueras', 'Cambio de sellos de cilindro de elevación lateral (Mast cylinder) - por unidad', 2.5, 3, 'Asegurar mástil con tecle/puente grúa antes de intervenir.', 13),
  ('HID-10', 'Sistema Hidráulico y Mangueras', 'Cambio de sellos de cilindro central de elevación libre (Free Lift)', 3.5, 3.5, 'Mástil triple (triplex) estándar de 3T.', 14),
  ('HID-11', 'Sistema Hidráulico y Mangueras', 'Cambio de sellos de cilindro desplazador lateral (Side Shifter)', 2, 2, 'Verificar estado de vástago y bujes de desgaste.', 15),
  ('HID-12', 'Sistema Hidráulico y Mangueras', 'Desmontaje, cambio de sellos (O-rings) y montaje de banco de válvulas (distribuidor)', 4.5, 5, 'Marcar todas las líneas hidráulicas antes de desconectar.', 16),
  ('HID-13', 'Sistema Hidráulico y Mangueras', 'Cambio de bomba hidráulica principal y prueba de presión de alivio', 2.5, 3, 'Verificar acople estriado de toma de fuerza.', 17),
  ('MAS-01', 'Mástil y Estructura', 'Cambio de cadenas de elevación y regulación de altura/tensión (par)', 2.5, 2.5, 'Medir elongación con galga; revisar pasadores y anclajes.', 18),
  ('MAS-02', 'Mástil y Estructura', 'Desmontaje de mástil completo para cambio de rodamientos (rolines) y guías', 6, 6.5, 'Requiere puente grúa o segundo montacargas de apoyo.', 19),
  ('MAS-03', 'Mástil y Estructura', 'Cambio de bocines y pines de pivote inferior de mástil', 4, 4.5, 'Desmontar mástil o calzar y desplazar hacia adelante.', 20),
  ('MOT-01', 'Sistema de Motor', 'Afinamiento motor Gasolina/GLP (bujías, cables, tapa, rotor, limpieza cuerpo aceleración)', 2, 2, 'Aplica a motores Toyota 4Y, Nissan K21/K25, GCT.', 21),
  ('MOT-02', 'Sistema de Motor', 'Desmontaje, reparación (cambio diafragmas) y regulación de vaporizador GLP', 2, 2, 'Prueba de estanqueidad con detector de fugas y ajuste CO.', 22),
  ('MOT-03', 'Sistema de Motor', 'Desmontaje y montaje de radiador (para sondeo/limpieza o reemplazo)', 2.5, 3, 'En Hangcha 4x4 retirar contrapeso/rejilla trasera reforzada.', 23),
  ('MOT-04', 'Sistema de Motor', 'Cambio de bomba de agua y termostato (incluye limpieza y purga refrigerante)', 3, 3, 'Revisar estado de correas de ventilador y poleas.', 24),
  ('MOT-05', 'Sistema de Motor', 'Cambio de kit de distribución (correa o cadena según motorización)', 3.5, 4, 'Motor 4Y usa cadena/piñones; motores diésel/K25 varían según versión.', 25),
  ('MOT-06', 'Sistema de Motor', 'Desmontaje y montaje de culata (cabezote) por recalentamiento / empaque', 6, 6.5, 'No incluye horas de rectificadora externa.', 26),
  ('MOT-07', 'Sistema de Motor', 'Desmontaje y montaje completo de motor del equipo', 6, 7, 'Mayor espacio reducido y protectores inferiores en Hangcha 4x4.', 27),
  ('MOT-08', 'Sistema de Motor', 'Reparación general (Overhaul) de motor fuera del equipo', 16, 16, 'Armado, calibración de válvulas y pruebas en banco.', 28),
  ('TRA-01', 'Transmisión y Tracción', 'Cambio de aceite y filtro de transmisión automática (Powershift) + limpieza cedazo', 1.5, 2, 'Hangcha 4x4 lleva mayor volumen de aceite y protección inferior.', 29),
  ('TRA-02', 'Transmisión y Tracción', 'Desmontaje y montaje de transmisión automática (Powershift)', 6, 8, 'En 4x4 requiere desconectar doble cardán y caja de transferencia.', 30),
  ('TRA-03', 'Transmisión y Tracción', 'Reparación general (Overhaul) de transmisión automática (discos, sellos, convertidor)', 12, 15, 'La caja 4x4 con transfer tiene mayor cantidad de trenes de engranajes.', 31),
  ('TRA-04', 'Transmisión y Tracción', 'Cambio de sellos/retenedores de puntas de eje (palieres) en diferencial', 3, 4, 'Cubos reductores más pesados en eje todo terreno 4x4.', 32),
  ('TRA-05', 'Transmisión y Tracción', 'Desmontaje, cambio de crucetas y balanceo de eje cardán (4x4)', 0, 2.5, 'Exclusivo para Hangcha 4x4 (tracción delantera/trasera por cardán).', 33),
  ('FRE-01', 'Frenos, Ruedas y Masas', 'Mantenimiento, limpieza y regulación de frenos en ruedas delanteras', 2, 2.5, 'Ruedas todo terreno de mayor peso en Hangcha 4x4.', 34),
  ('FRE-02', 'Frenos, Ruedas y Masas', 'Cambio de zapatas de freno, rectificación tambores y cilindros de rueda (ambos lados)', 4.5, 5.5, 'En 4x4 implica desarmar cubos reductores planetarios en rueda.', 35),
  ('FRE-03', 'Frenos, Ruedas y Masas', 'Cambio de bomba principal (cilindro maestro) de freno y purga del sistema', 2, 2, 'Usar líquido de frenos DOT3/DOT4 según especificación.', 36),
  ('FRE-04', 'Frenos, Ruedas y Masas', 'Cambio o reparación de cable y palanca de freno de estacionamiento', 1.5, 1.5, 'Ajustar tensión en palanca de cabina.', 37),
  ('FRE-05', 'Frenos, Ruedas y Masas', 'Cambio de pernos y tuercas de rueda (por rueda / bocamaza, incluye desmontaje de tambor/masa)', 1.5, 2, 'Extracción de espárragos barridos/partidos en prensa y montaje con torque.', 38),
  ('FRE-06', 'Frenos, Ruedas y Masas', 'Cambio de rulimanes (rodamientos) y retenedor de punta de eje / bocamaza delantera (por lado)', 2, 3, 'En Hangcha 4x4 requiere desarmar reductor planetario de cubo de rueda.', 39),
  ('FRE-07', 'Frenos, Ruedas y Masas', 'Cambio de rulimanes (rodamientos) y retenedor de bocamaza trasera (ambos lados)', 2.5, 3.5, 'Incluye limpieza de alojamiento, engrase de rodamientos cónicos y ajuste de precarga.', 40),
  ('DIR-01', 'Dirección y Eje Trasero', 'Cambio de sellos de cilindro hidráulico de dirección (incluye desmontaje)', 3, 3.5, 'Cilindro de doble vástago en puente trasero.', 41),
  ('DIR-02', 'Dirección y Eje Trasero', 'Cambio de rulimanes (rodamientos), pines y bocines de punta de dirección / muñones (por lado)', 2.5, 3, 'Desmontaje de muñón (kingpin), cambio de rodamientos axiales/agujas y engrase.', 42),
  ('DIR-03', 'Dirección y Eje Trasero', 'Cambio de rulimanes (rodamientos), pines y bocines de punta de dirección / muñones (ambos lados)', 5, 6, 'Servicio completo en ambos muñones direccionales; componentes reforzados en 4x4.', 43),
  ('DIR-04', 'Dirección y Eje Trasero', 'Cambio de bocines de pivote central (puente) del eje trasero direccional', 4, 4.5, 'Requiere levantar contrapeso y asegurar chasis.', 44),
  ('DIR-05', 'Dirección y Eje Trasero', 'Cambio (reemplazo directo) de orbitrol de dirección (unidad nueva/remanufacturada)', 2, 2.5, 'Desmontaje de columna/cubierta, marcado de puertos P-T-L-R, montaje y purga.', 45),
  ('DIR-06', 'Dirección y Eje Trasero', 'Desmontaje, reparación completa (cambio kit de sellos/resortes) y montaje de orbitrol', 3.5, 4, 'Incluye desarme interno en banco limpio, cambio de O-rings/retenedor y prueba.', 46),
  ('ELE-01', 'Sistema Eléctrico', 'Desmontaje, mantenimiento/reparación y montaje de motor de arranque', 2, 2, 'Limpieza de colector, cambio de carbones y bendix.', 47),
  ('ELE-02', 'Sistema Eléctrico', 'Desmontaje, mantenimiento/reparación y montaje de alternador', 2, 2, 'Verificar regulación de carga (13.8V - 14.4V).', 48),
  ('ELE-03', 'Sistema Eléctrico', 'Revisión y reparación de ramal eléctrico principal / detección de cortocircuito', 3, 3, 'Revisar caja de fusibles, relés e interruptor de encendido.', 49),
  ('ELE-04', 'Sistema Eléctrico', 'Instalación o reemplazo de luces LED, baliza, alarma retroceso y claxon', 1.5, 1.5, 'Seguridad industrial básica.', 50),
  ('SOL-01', 'Soldadura y Estructuras', 'Cambio de muela / gancho de remolque trasero (corte, preparación, soldadura de penetración y refuerzo)', 2, 2.5, 'Usar electrodo E7018; en Hangcha 4x4 lleva placa base de mayor espesor.', 51),
  ('SOL-02', 'Soldadura y Estructuras', 'Enderezado, resoldadura y refuerzo de parrilla apoya-carga (Load Backrest)', 2.5, 2.5, 'Incluye desmontaje, alineación en prensa/banco, cordones y pintura.', 52),
  ('SOL-03', 'Soldadura y Estructuras', 'Fabricación completa de parrilla apoya-carga (Load Backrest) a medida', 5, 5, 'Corte de pletinas/tubo estructural, armado, soldadura y acabado.', 53),
  ('SOL-04', 'Soldadura y Estructuras', 'Desmontaje, soldadura y reparación de tubo/silenciador de escape (fisuras, bridas o soportes)', 2, 2.5, 'En Hangcha 4x4 el ruteo bajo chasis/contrapeso requiere desmontar protectores.', 54),
  ('SOL-05', 'Soldadura y Estructuras', 'Reparación y soldadura de fisuras en carro porta-horquillas (Carriage) o uñas', 3, 3.5, 'Precalentamiento y soldadura E7018; verificar paralelismo de uñas.', 55),
  ('SOL-06', 'Soldadura y Estructuras', 'Reparación y soldadura de estructura de techo protector (Overhead Guard) / cabina', 2.5, 3, 'Proteger mangueras, vidrios y sistema eléctrico antes de soldar.', 56),
  ('TOR-01', 'Tornería y Maquinado', 'Reparación de frontal / puente eje direccional trasero en torno (relleno de alojamientos, embocinamiento y rectificado de pivote)', 6, 7.5, 'Incluye desmontaje de puente, relleno con soldadura, barrenado/encamisado y montaje.', 57),
  ('TOR-02', 'Tornería y Maquinado', 'Reparación y rectificado en torno de puntas de eje / muñones de dirección (por lado: relleno de asiento de rulimán y rosca)', 2.5, 3, 'Relleno de pista desgastada, cilindrado a medida de rodamiento y repaso de hilo/tuerca.', 58),
  ('TOR-03', 'Tornería y Maquinado', 'Reparación y rectificado en torno de puntas de eje / muñones de dirección (ambos lados)', 4.5, 5.5, 'Trabajo completo en el par de puntas delanteras o muñones traseros.', 59),
  ('TOR-04', 'Tornería y Maquinado', 'Fabricación en torno de pines y bocines especiales en acero bonificado/bronce para mástil o eje trasero (juego)', 3, 3.5, 'Torneado a tolerancia de ajuste, perforación de conductos de lubricación y grasera.', 60),
  ('TOR-05', 'Tornería y Maquinado', 'Rectificado de vástago o fabricación de tapa/émbolo de cilindro hidráulico en torno', 3, 3, 'Aplica cuando hay rayaduras profundas o daño en alojamientos de sellos.', 61);

-- Cápsulas (si ya existen con ese nombre en montacargas, se reutilizan)
-- Si ya hay una cápsula de camiones con el mismo nombre (ej. Sistema Eléctrico), la de montacargas lleva «(montacargas)»
update _mc_sis s set nombre = s.nombre || ' (montacargas)'
 where exists (select 1 from sistemas x where x.taller = s.taller and lower(x.nombre) = lower(s.nombre) and x.equipo <> 'montacargas');
update _mc_int m set sistema = s.nombre from _mc_sis s where s.nombre = m.sistema || ' (montacargas)';
insert into sistemas (nombre, taller, icono, orden, equipo, activo)
select s.nombre, s.taller, s.icono, 100 + s.orden, 'montacargas', true from _mc_sis s
 where not exists (select 1 from sistemas x where x.equipo = 'montacargas' and lower(x.nombre) = lower(s.nombre));

-- Trabajos: actualiza los que ya están por código; agrega los que faltan
update intervenciones i set horas_estandar = m.horas, horas_4x4 = nullif(m.horas_4x4, m.horas), nota = m.nota, nombre = m.nombre
  from _mc_int m join sistemas s on s.equipo = 'montacargas' and lower(s.nombre) = lower(m.sistema)
 where i.sistema_id = s.id and i.codigo = m.codigo;
insert into intervenciones (sistema_id, codigo, nombre, horas_estandar, horas_4x4, nota, orden, activo)
select s.id, m.codigo, m.nombre, m.horas, nullif(m.horas_4x4, m.horas), m.nota, m.orden, true
  from _mc_int m join sistemas s on s.equipo = 'montacargas' and lower(s.nombre) = lower(m.sistema)
 where not exists (select 1 from intervenciones i join sistemas s2 on s2.id = i.sistema_id where s2.equipo = 'montacargas' and i.codigo = m.codigo);

-- Las horas en la OT: Hangcha 4x4 toma su tiempo propio
CREATE OR REPLACE FUNCTION public.tg_ot_trabajo()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_sis sistemas; v_int intervenciones; v_el elementos; v_com complejidades; v_h numeric;  -- 094: horas del tempario según la marca (Hangcha 4x4)
begin
  if tg_op = 'UPDATE' then new.modo_horas := old.modo_horas; end if;   -- el modo no cambia después de creado
  if tg_op = 'INSERT' or new.intervencion_id is distinct from old.intervencion_id or new.elemento_id is distinct from old.elemento_id then
    select * into v_int from intervenciones where id = new.intervencion_id;
    select * into v_sis from sistemas where id = v_int.sistema_id;
    if v_int.id is null then raise exception 'Intervención no encontrada.'; end if;
    if tg_op = 'INSERT' and not v_int.activo then raise exception 'La intervención "%" está desactivada en el catálogo.', v_int.nombre; end if;
    new.sistema_id := v_sis.id; new.taller := v_sis.taller; new.sistema_nombre := v_sis.nombre;
    v_h := v_int.horas_estandar;
    if v_int.horas_4x4 is not null and exists (select 1 from ordenes_trabajo o join vehiculos ve on ve.id = o.vehiculo_id
                                               where o.id = new.orden_trabajo_id and ve.marca ~* 'hangcha|4\s*x\s*4') then
      v_h := v_int.horas_4x4;
    end if;
    new.intervencion_nombre := v_int.nombre; new.horas_tempario := v_h;
    new.horas_unitarias := case when new.modo_horas = 'bloques' then round(parametro_num('minutos_bloque_trabajo', 30) / 60.0, 3) else v_h end;
    if new.elemento_id is not null then
      select * into v_el from elementos where id = new.elemento_id;
      if v_el.sistema_id is distinct from v_sis.id then raise exception 'El elemento no pertenece a la cápsula %.', v_sis.nombre; end if;
      new.elemento_nombre := v_el.nombre;
    else
      new.elemento_nombre := null;
    end if;
  else
    select * into v_sis from sistemas where id = new.sistema_id;
  end if;
  if new.modo_horas = 'bloques' then
    -- Por bloques no hay complejidad: el tiempo real ya se refleja en el número de bloques
    if new.cantidad <> round(new.cantidad) then raise exception 'El tiempo va en número de veces enteras (1, 2, 3…).'; end if;
    if new.estado = 'terminado' and new.cantidad = 0 then
      raise exception 'Registre el tiempo del trabajo #% (cuántas veces de 10 minutos tomó) antes de marcarlo terminado.', new.numero_linea;
    end if;
    new.complejidad_id := null; new.complejidad_nombre := null; new.multiplicador := 1;
    -- Tope: si pasa el tiempo del tempario sin una novedad (imprevisto) aprobada en el trabajo, solo se le reconoce el tempario
    new.horas_registradas := round(new.horas_unitarias * new.cantidad, 2);
    new.excede_sin_novedad := coalesce(new.horas_tempario, 0) > 0 and new.horas_registradas > new.horas_tempario
      and not exists (select 1 from ot_imprevistos im where im.trabajo_id = new.id and not im.anulado and im.estado = 'aprobado');
  elsif v_sis.aplica_complejidad then
    if new.complejidad_id is null then
      select * into v_com from complejidades where codigo = 'moderado';
      new.complejidad_id := v_com.id;
    end if;
    if tg_op = 'INSERT' or new.complejidad_id is distinct from old.complejidad_id then
      select * into v_com from complejidades where id = new.complejidad_id;
      new.complejidad_nombre := v_com.nombre; new.multiplicador := coalesce(v_com.multiplicador, 1);
    end if;
  else
    new.complejidad_id := null; new.complejidad_nombre := null; new.multiplicador := 1;
  end if;
  new.horas_estandar := case when new.modo_horas = 'bloques' and new.excede_sin_novedad then new.horas_tempario
                             else round(new.horas_unitarias * new.cantidad * new.multiplicador, 2) end;
  if new.taller <> 'soldadura' then new.material_base := null; end if;
  if new.estado = 'terminado' and (tg_op = 'INSERT' or old.estado <> 'terminado') then
    new.terminado_en := now(); new.terminado_por := usuario_actual();
  elsif new.estado <> 'terminado' then
    new.terminado_en := null; new.terminado_por := null;
  end if;
  return new;
end $function$;

commit;

notify pgrst, 'reload schema';
select 'Listo 094: tempario de montacargas cargado: ' || (select count(*) from intervenciones i join sistemas s on s.id = i.sistema_id where s.equipo = 'montacargas' and i.activo)
       || ' trabajos en ' || (select count(*) from sistemas where equipo = 'montacargas' and activo) || ' cápsulas.' as resultado;
