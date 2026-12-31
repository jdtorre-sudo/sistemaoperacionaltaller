# Manual maestro del Sistema de Gestión del Taller · Distrilógico

Este es el documento de referencia del maestro. Reúne **qué hace cada parte del sistema, con qué reglas, por qué se decidió así y dónde se configura**, para no perder la línea al hacer cambios.

- Lo técnico de instalación está en `LEEME.md`, la guía para un desarrollador en `docs/ENTREGA_TECNICA.md` y cada tabla en `docs/DICCIONARIO_DATOS.md`.
- Este manual también se ve dentro del sistema: **Manual → Manual maestro** (solo el maestro).

---

## 1. La idea del sistema en una página

El sistema reemplaza las hojas de Excel y los papeles del taller con **una sola fuente de verdad**: todo lo que pasa con una unidad queda en su **orden de trabajo (OT)**, y de ahí salen solos los costos, la producción de los técnicos, los indicadores, la nómina y los reportes.

```
Unidad llega ──► OT (segmentos 1 a 8) ──► Trabajos con horas estándar ──► Producción del técnico ──► Nómina (pisos)
                    │                         │
                    ├─► Repuestos (kardex) ───┼─► Costo de la OT / costo por km
                    ├─► Compras y terceros ───┼─► Cartera por pagar (facturas XML)
                    └─► Control de calidad ───┴─► Acta de entrega ──► Cierre
```

Principios que se respetan en todo el sistema:

1. **Nada se borra.** Todo se **anula con un motivo** y queda en la bitácora (quién, cuándo, qué cambió).
2. **Una sola vez se escribe el dato.** Lo que bodega despacha a una OT es la salida del kardex; lo que compras recibe es la entrada al kardex; la factura de compras es la cuenta por pagar.
3. **Las reglas están en la base de datos**, no solo en la pantalla: aunque alguien intente saltarse la app, la base no lo deja.
4. **Cada rol ve solo lo suyo.** Los costos, la nómina y la cartera los ven solo quienes deben.
5. **Funciona en celular y tablet**, y las actas y OT del celular se guardan sin señal y se envían solas.

---

## 2. Arquitectura (cómo está armado)

| Pieza | Qué es | Dónde está |
|---|---|---|
| Aplicación | React + TypeScript, se instala como app (PWA) en celular y PC | Cloudflare Pages (se publica sola desde GitHub) |
| Base de datos | PostgreSQL con reglas de seguridad por rol (RLS) y funciones | Supabase |
| Usuarios | Inicio de sesión de Supabase; usuario sin “@” = `usuario@taller.local` | Supabase Auth |
| Funciones del servidor | Crear usuarios, cambiar contraseñas, respaldo, fotos | `functions/api` en Cloudflare |
| Firmas | Imágenes PNG guardadas dentro de la base (actas) | Base de datos |
| Fotos | Google Drive del Gmail del taller (gratis) a través de un programa de Google Apps Script; R2 queda como alternativa | `functions/api/fotos` + `docs/fotos_google_drive` |
| Respaldos | Semanal, a Google Drive | GitHub Actions |

**Claves:** la clave pública (*publishable*) va en Cloudflare como variable normal; la **clave secreta** (*secret / service_role*) va **solo** en Cloudflare como **Secret**. Nunca se manda por chat ni por correo.

**Cómo se actualiza el sistema (siempre igual):**
1. En Supabase → SQL Editor se ejecuta el archivo SQL nuevo (`0NN_….sql`). Todos se pueden ejecutar más de una vez sin dañar nada.
2. En GitHub se suben las carpetas que cambiaron (`src`, `base_de_datos`, `pruebas`, `docs`, `public`, `LEEME.md`…). Cloudflare publica solo.
3. Si cambió algo en `functions/api`, se sube entrando primero a esa carpeta (GitHub web no acepta el archivo `[[ruta]].js` desde la raíz).

---

## 3. Roles y permisos

| Rol | Para quién | Lo principal que hace | No puede |
|---|---|---|---|
| **Maestro** | Jefe del sistema | Todo: usuarios, Maestros, parámetros, nómina, aprobaciones mayores | — |
| **Gerente de mantenimiento** | Gerencia | Opera todo como el maestro, ve costos, aprueba descuentos de ventas y planes de pago | Cambiar Maestros, usuarios y parámetros; ver la nómina |
| **Supervisor** | Asesor de servicio / jefe de patio | Abre y cierra OT, trabajos, imprevistos, terceros, asistencia, actas, parados, tablero del día. Montacargas y líneas libres solo si el maestro le da el permiso (067) | Costos (salvo permiso), nómina, cartera |
| **Líder de taller** | Ojos del supervisor en mecánica o soldadura | Trabajos, técnicos, novedades (no las aprueba), inspección, calidad **solo de su taller**; bodega de soldadura | Abrir/cerrar OT, terceros, rescates, compras, costos |
| **Técnico** | Mecánicos, soldadores y técnico de fricción | Ve sus trabajos, escribe observaciones, su producción, historial, calendario, rescates y el **tempario** (solo consulta). El de fricción entra directo a su taller e inicia/termina sus piezas | Cambiar estados, ver costos; sacar insumos del kardex |
| **Bodega** | Bodeguero | Despacha repuestos a OT y rescates, devoluciones, inventario, transfiere a la bodega de soldadura (entra como ingreso a su kardex), llena fichas técnicas, ve el análisis de compras y aplica el mín/máx sugerido | Aprobar ajustes y cambios (salvo permiso); ver el gasto de compras |
| **Bodeguero de soldadura** (101) | Bodeguero de la bodega de soldadura | Kardex de soldadura: crea sus artículos con códigos propios, ingresos y ajustes, despachos a OT y uso general, devoluciones; pide compras para su bodega y las recibe; ve las OT (pestaña Repuestos → Bodega de soldadura). Al entrar va a su bodega | Bodega matriz, Inventarios, Bodega · OT abiertas, operar la OT, costos de otras áreas |
| **Compras** | Persona de compras | Solicitudes, cotizaciones, aprueba hasta $500, factura, caja chica, proveedores, análisis de compras (cuánto comprar, precios y gasto); **lee** el kardex | Aprobar más de $500; modificar el kardex o el mín/máx |
| **Controlista** | Cuadrilla de control | Actas de entrega y recepción, revisión de cuadrilla, parados | OT, bodega, costos |
| **Coordinador de flota** (059) | Coordinación de la flota | **Solo consulta:** actas realizadas (historial, por unidad, por chofer, fichas, fotos y PDF), alertas de actas, órdenes de trabajo, atención del día y flota | Crear o cambiar actas, OT, catálogos; enviar actas al chofer; cargar recetas |
| **Analista de información** (086) | Analista de datos | **Solo consulta** el tablero *Costo de mantenimiento vs km* (al ingresar se abre ahí) y descarga **Reporte OC y S3** del período que elija (Excel: Resumen, OC, S3) | No carga archivos ni guarda el tablero (la base lo impide: `costo_km_guardar` es solo del maestro); no ve OT, flota, bodega, compras ni costos fuera del tablero. Si escribe otra dirección vuelve al tablero |
| **Supervisor de montacarguistas** (061, limitado en 064) | Jefe de los operadores de montacargas | **Solo** asigna el operador de cada montacargas y ve el historial de asignaciones. Al entrar va directo a Montacargas → Operadores por equipo; cualquier otra pantalla lo regresa ahí | OT (ni verlas), tablero, revisiones, novedades, checklist, flota, costos, todo lo demás |
| **Jefe de montacargas** (067) | Maneja el ambiente de montacargas (ej. Damián) | Abre, opera y cierra **solo OT de montacargas** (con el tempario de montacargas y los técnicos del taller); tablero, revisiones 360 (anular), novedades, operadores por equipo; recibe los avisos de las revisiones | OT de camiones (ni verlas), flota, atención del día, rescates, costos, personal |
| **Administrativo Solumar** (089) | Personal administrativo de Solumar | **Solo** Montacargas → *Revisiones 360* (todas): ve puntos, fallas y fotos, y las marca como **revisadas** con un comentario. Al entrar va directo ahí | Todo lo demás (no ve OT, bodega, compras ni flota); anular revisiones |
| **Recursos humanos** (103) | Encargada de contratar choferes | Módulo **Choferes nuevos**: registra cada postulante y su proceso (entrevista, prueba de manejo, documentos, inducción), agenda, registro en Excel, separa la unidad para su ingreso y crea su ficha de chofer; **consulta** las actas de los controlistas (al ingresar se abre Choferes nuevos) | Crear, corregir o anular actas; OT, bodega, flota, costos |
| **Operador de montacargas** (061) | Operador | Revisión 360 del equipo que tiene asignado (celular) y sus revisiones | Todo lo demás (no ve OT) |
| **Ventas** | Vendedor de servicios | Cotizaciones a clientes externos, descuentos hasta el mínimo, formato de facturación; **ve las OT** y es el único que agrega **líneas libres de ventas** en la OT (060) | Ver costos; aprobar sus descuentos |
| **Proveedor** | Talleres y proveedores externos | Su portal: cotiza lo que se le pide, proformas, avance, factura XML, estado de pagos | Ver cualquier otra cosa del sistema |

**Permisos extra** (se suman a cualquier rol en Maestros → Usuarios): Bodega, Aprobar ajustes, Gestión de personal, Ver costos, Editar catálogos, Compras, Actas de unidades, Aprobar cambios de bodega, Ventas, Cartera, Montacargas, **Líneas libres en la OT** (067), **Recursos humanos** y **Ver revisiones 360 de montacargas** (103: solo consulta, para técnicos de montacargas como Estuardo Ponce y Damián Jácome). Con **Dar un permiso a varios** (067, solo el maestro) se elige un permiso y se marcan los usuarios que lo tienen; los que lo tienen por su rol salen marcados y fijos.

**Reglas fijas de aprobación:**

| Qué | Quién aprueba | Dónde se cambia |
|---|---|---|
| Compra hasta $500 | Compras | `limite_aprobacion_compras` |
| Compra de más de $500 | Solo el maestro | — |
| Tercero hasta $300 y hasta 2 por semana | Supervisor | `limite_aprobacion_jefe`, `limite_terceros_semana` |
| Tercero que pasa esos límites | Maestro | — |
| Imprevisto de una OT | Supervisor (no el líder) | — |
| Cambio o anulación de un repuesto despachado | Maestro o quien tenga “Aprobar cambios de bodega” | — |
| Ajuste del kardex, cierre y reapertura de mes | Quien tenga “Aprobar ajustes” + clave de aprobación | Maestros → Parámetros y clave |
| Gasto de caja chica de más de $40 | Maestro | `tope_gasto` de la caja (Fondo y tope) |
| Reposición de caja chica | Maestro | — |
| Horas extras | Maestro (valida; puede pasarlas a 100 %) | `recargo_horas_extras` |
| Descuento de ventas | Maestro o gerente | Márgenes en Ventas → Líneas y márgenes |
| Plan de pagos de la cartera | Maestro o gerente | — |
| Descuento a choferes por accesorios | Supervisor o maestro | Valor de reposición en Maestros → Checklist |
| Aplicar mínimo y máximo sugeridos al kardex | Bodega, gerente o maestro | Compras → Análisis (`compras_cobertura_dias`, `compras_seguridad_dias`) |
| Ficha técnica de un modelo o de un carro | Bodega, supervisor, gerente o maestro | Flota → Fichas técnicas |
| Entregar una pieza de fricción (a la OT o a bodega) | Bodega o jefes | Taller de fricción |
| Cierre de mecánica de la OT (128, 131) | Jefe de patio, gerente o maestro (o permiso *Cerrar mecánica en la OT*). Solo en OT de montacargas: jefe o supervisor de montacargas, o permiso *Cerrar mecánica en OT de montacargas* | — |
| Ver OT de montacargas y trabajar su parte (131) | Supervisor o líder de taller con el permiso *Ver OT de montacargas* (o *Montacargas*) | Usuarios → permisos |
| Cierre de soldadura de la OT (128) | Líder de soldadura, gerente o maestro (o permiso *Cerrar soldadura en la OT*) | — |
| Cierre de bodega de la OT (128) | Bodeguero, gerente o maestro | — |
| Cierre de bodega de soldadura de la OT (132) | Líder de soldadura, gerente o maestro (o permiso *Cerrar soldadura en la OT*) | — |
| Abrir OT de cuadrilla (128) | Quien tenga *Abrir OT de cuadrilla* (controlista) o los que abren OT | — |
| Ver ingresos y actividad de usuarios (128) | Solo maestro | — |

---

### Navegación

- **Inicio = pantalla de cápsulas:** todos los usuarios (menos el proveedor, que va a su portal) entran a un Inicio con un **botón grande por cápsula**, agrupados (operación, flota, bodega y compras, personal, gestión, sistema) y con buscador. Cada usuario ve solo las cápsulas de su rol y permisos (la misma regla que el menú lateral, `menuDe()` en `src/lib/menu.ts`).
- Arriba, el botón **⠿ Inicio** vuelve a esa pantalla desde cualquier lugar.
- El **menú lateral** sigue disponible: tiene su propio desplazamiento y en computadora se puede **ocultar** («) para trabajar a pantalla completa (☰ lo muestra de nuevo; se recuerda en ese equipo).
- Los jefes ven además, debajo de las cápsulas, los indicadores generales (técnicos, vehículos, cápsulas y trabajos del catálogo).

## 4. Numeración de documentos

| Prefijo | Documento |
|---|---|
| OT- | Orden de trabajo |
| AE- / AR- | Acta de entrega / de recepción de unidad |
| SC- | Solicitud de compra |
| RC- | Rescate en ruta |
| GC- / VC- / RP- | Gasto, vale y reposición de caja chica |
| CV- | Cotización de venta |
| PP- | Plan de pagos de la cartera |
| FR- | Orden del taller de fricción (pieza a reconstruir) |

Formato: `PREFIJO-AÑO-00001`. El número lo pone la base (no se puede repetir ni saltar).

---

## 5. La orden de trabajo (corazón del sistema)

**Elegir el chofer (058):** en Nueva OT, actas (entrega/recepción y reporte por chofer), cierre (“chofer que se lo lleva”), rescates y caja chica se usa el componente `BuscadorChofer`: se escribe parte del apellido, nombre o cédula; compara sin tildes y con todas las palabras en cualquier orden; lista APELLIDOS NOMBRES · cédula ordenado por apellido (solo choferes activos, salvo en el reporte por chofer y caja chica, que incluyen inactivos).

### 5.1 Segmentos (desde el 077, pestañas de la ventana de la OT)

**Ventana estilo Innova (077):** a pedido del equipo operativo la OT ya no es una lista de bloques uno debajo de otro. Es una ventana: barra de título (número, unidad, insignias INMOVILIZADO / RENTADO / SID, status), **cabecera** con los datos en recuadros (número, fecha de ingreso, status editable, tipo de orden con lápiz para cambiarlo, compromiso, placa, marca/modelo, chofer, teléfono del chofer —de su ficha o de SID—, kilometraje, centro de costo, prioridad, tiempo parado o cierre, horas estándar y medidor de combustible E–F) y un **recuadro de totales** (repuestos + fricción, mano de obra, terceros y total, de `v_ot_costos`, solo con `ver_costos`; sin ese permiso muestra trabajos, terminados y lo pendiente del chofer y de hallazgos). Debajo, **pestañas**: Datos (1), Solicitudes y hallazgos (S), Mano de obra (MO), Repuestos (6), Terceros (7), Fricción (FR), Llantas (LL), Novedades (!), Obs. técnicos (8), Ventas ($), Acta de entrega (AE), Calidad (QC) y Cierre y costos (✓). La pestaña abierta queda en la dirección (`?pestana=`); ventas abre en $, bodega (sin operar OT) en 6, y *Ver OT y observar* del técnico en 8.

**Mano de obra en la OT (077):** una sola grilla con mecánica y soldadura (columna Taller). *Agregar trabajo* (o la fila *Nueva línea…*) abre la ventana `ModalAgregarTrabajo`: taller → buscar en el tempario o sistema → elemento → trabajo → técnicos, origen (chofer/hallazgo/preventivo) y causa → guarda con `guardar_trabajo` (igual que la cápsula: nace sin tiempo). En *Solicitudes y hallazgos* el botón **Asignar trabajo** abre la misma ventana con el taller sugerido y la línea ya elegida. Los ambientes de Mecánica y Soldadura **quedan para el seguimiento** (decisión del dueño): carga por taller, novedades, *Inspeccionado OK* y el trabajo del líder de taller; la OT ya no manda a ellos para asignar.

| N.º | Segmento | Quién | Regla clave |
|---|---|---|---|
| 1 | Recepción: unidad, chofer y hallazgos | Asesor de servicio (supervisor); la **revisión** (checklist y daños) también el técnico o el líder | Km no puede ser menor al último; checklist y daños; una unidad no puede tener dos OT abiertas. Botón *Hacer la revisión*: se completa o corrige mientras la OT esté abierta y guarda quién y cuándo (`guardar_revision_ot`) |
| 1 (cont.) | Lo que dice el chofer (antes segmento 2) | Asesor de servicio (supervisor) | Va en la recepción. Cada línea termina *Atendida* (por un trabajo), *No realizada* o *Descartada* con motivo |
| 1 (cont.) | Hallazgos (antes segmento 3) | Asesor al recibir; técnico asignado o líder al revisar | Van en la recepción. **Sin aprobación (040):** quedan *Por atender* hasta que se registra su trabajo (*Atendido*) o se descartan; % de hallazgos es indicador |
| MO | Mano de obra (antes 4 mecánica y 5 soldadura) | Supervisor; líder desde su ambiente | Desde el 077 se asigna en la misma OT (*Agregar trabajo*); también desde las cápsulas del ambiente |
| 6 | Repuestos | Bodega | Cada línea es la salida del kardex con OT, móvil y km |
| 7 | Terceros | Supervisor | Cotizaciones, aprobación, seguimiento, factura |
| 1 (cont.) | Receta preventiva (059) | Supervisor (operar OT) | Botón *Cargar receta preventiva* en la recepción (el bloque se abre solo si la OT es preventiva). Ver 5.6 |
| 8 | Observaciones de técnicos | Técnicos asignados | No se editan ni borran; quedan con código, fecha y hora |
| ✓ | Calidad, acta de entrega y cierre | Supervisor | Calidad por un usuario distinto de los técnicos de la OT |

**Estados de la OT:** recepción → diagnóstico → cotizando → esperando repuestos → en reparación → control de calidad → listo para entrega → entregado. Para cerrar: trabajos terminados o no realizados y terceros resueltos; control de calidad solo si hay suspensión, frenos o embrague (089); el acta de entrega es opcional (089). **Lo que reporta el chofer y los hallazgos son informativos (091):** no hace falta ponerle un trabajo a cada línea para cerrar (ej. presión baja de llanta, que el taller no hace); las líneas sin trabajo se muestran como *Informativa* y `cambiar_estado_ot` ya no las exige; la condición `chofer` de `condiciones_cierre_ot` queda con `aplica: false`. **Los terceros también son informativos (092):** la condición `terceros` queda con `aplica: false`; si el trabajo ya se hizo se cierra la OT y la OC, las fechas y la factura se completan después en *Seguimiento* (`seguimiento_tercero` ya no exige la OT abierta, solo que no esté anulada; con la OT cerrada no se agregan terceros nuevos).

**Lista de OT: día o noche y fecha (091).** Cada tarjeta de *Órdenes de trabajo* dice ☀ DÍA o 🌙 NOCHE según la **hora de apertura** en Ecuador (`turnoOT`: noche desde `hora_inicio_turno_noche` —19— hasta antes de las 6:00) y muestra la hora de ingreso. Filtros en la dirección de la página: *Ingreso* = Todas / Hoy / Ayer / Últimos 7 días / Este mes / Elegir fechas (por `fecha_apertura`, en el servidor; en cerradas sube el tope de 200 a 1000 cuando hay fecha) y *Día / Noche* con su conteo.

### 5.2 Horas estándar (producción)

```
Horas del trabajo = bloques × 0:30          (039: ej. DESMONTAJE DE FRENOS que tomó 2:30 = 0:30 × 5)
Reparto entre técnicos = partes iguales, o el % que se ponga (debe sumar 100)
Tope (042): si bloques × 0:30 > tempario y el trabajo NO tiene un imprevisto aprobado → se reconoce solo el tempario
           (ej. bajar caja, tempario 4:00: hecho en 3:00 → 3:00; registra 5:00 sin novedad → 4:00; con imprevisto aprobado → 5:00)
```

- **Desde el 089** el tiempo se escribe como **número de veces de 0:10** (`minutos_bloque_trabajo` = 10; ya no hay botones − y +: se escribe el número y Enter). Los trabajos guardados antes conservan su 0:30 (`horas_unitarias` solo se recalcula al crear el trabajo o cambiar la intervención). Las fórmulas de abajo valen igual con 0:10 en lugar de 0:30.
- **Desde el 039** cada trabajo de la OT se registra por **bloques de tiempo** (parámetro `minutos_bloque_trabajo`, 30 min). En la **cápsula solo se asigna** el trabajo y el técnico (nace con 0 bloques, *Sin tiempo*); cuando se sabe cuánto tomó, en la **tabla de trabajos de la OT** (o del ambiente) se ponen los bloques con − y +, en números enteros. **No se puede marcar Terminado un trabajo sin tiempo.** **Ya no se usa la complejidad** en los trabajos nuevos.
- El **tempario** (Maestros → Catálogo de mecánica / soldadura; cápsula *Tempario* para consultar) **se mantiene** como referencia: se guarda en cada trabajo (`horas_tempario`) y es lo que usa **Ventas** para cotizar la mano de obra.
- Los trabajos registrados **antes** del 039 conservan su cálculo anterior (tempario × cantidad × complejidad); cada trabajo guarda su modo (`modo_horas`).
- **Tope por el tempario (042):** cada trabajo guarda `horas_registradas` (bloques × 0:30). Si pasan el tempario y **no** hay un imprevisto **aprobado ligado a ese trabajo**, `horas_estandar` = tempario y `excede_sin_novedad` = sí: la OT lo muestra en rojo (*Registró 5:00: pasó el estándar sin novedad, se reconoce 4:00*). Al aprobar (o anular) el imprevisto el trabajo se recalcula solo. Si lo hace en menos tiempo, se le reconoce lo que registró. Los trabajos sin tempario (0) no tienen tope.
- La producción cuenta cuando el trabajo queda **Terminado**.
- Un **imprevisto aprobado** suma sus minutos a la producción del **técnico afectado** (no al trabajo), para que la demora no le baje el indicador.

### 5.3 Ambientes de Mecánica y Soldadura

Desde el 077 la asignación normal se hace en la OT (pestaña Mano de obra); los ambientes quedan para seguir el trabajo por taller y para el líder de taller.

Dos pestañas: **Trabajos** (cápsulas: elemento → intervención → datos → agregar) y **Novedades e indicadores** (imprevistos, no realizados, producción y resumen). “Inspeccionado OK” marca una cápsula revisada sin novedades. El ambiente recuerda la última OT usada.

### 5.4 Costo de la OT

```
Repuestos = cantidad neta (despachado − devuelto) × costo del kardex (solo artículos CONTABLES)
          + insumos de la bodega de soldadura usados en la OT
          + insumos que el taller de fricción gastó en piezas de esa OT (van a mecánica)
Terceros  = valor de la factura (o lo aprobado si aún no hay factura)
Mano de obra interna = horas de cada técnico × su tarifa vigente (Maestros → Tarifas)
Total = repuestos + terceros + mano de obra, separado por mecánica y soldadura
```

### 5.5 Impresión

La OT se imprime con cada segmento en su recuadro numerado, costos (si el usuario los ve) y espacio para firmas. Las horas se muestran en formato reloj **1:20** (en Excel se exportan como número para poder sumarlas).

---

### 5.6 Recetas de mantenimiento preventivo (059)

- **Plan (receta):** `planes_mantenimiento` (nombre, cada cuántos km = `intervalo_km`, `ciclo_km`) y `planes_mantenimiento_tareas` (categoría, descripción, `acciones` por km: `{"6000":"C","12000":"I",…}` y el trabajo del tempario enlazado `intervencion_id`). Se cargó el Excel *Plan Preventivo de plataformas Distrilógico*: **48 tareas, cada 6.000 km, ciclo 120.000 km**. Códigos: **C** cambio, **RCS** cambiar solo si la inspección lo indica, **A** ajuste, **I** inspección.
- **Maestros → Planes preventivos:** matriz de tareas × intervalos; en cada tarea se elige su **trabajo del tempario** (`enlazar_tarea_plan`, permiso Editar catálogos). *Importar Excel* (mismo formato: fila con Categoría y Descripción y columnas 6K, 12K…) → `guardar_plan_mantenimiento`: crea o actualiza por nombre; las tareas que ya no vienen se desactivan (no se borran) y los enlaces se mantienen.
- **En la cápsula Lubricación / preventivo (ambiente Mecánica):** al abrirla salen los botones de intervalo de cada plan (6K … 120K; en azul el sugerido por el km de la OT). Tocar uno abre la misma ventana de la receta con ese plan e intervalo. La cápsula se reconoce por el nombre del sistema (contiene “lubric” o “preventiv”, taller mecánica). Los botones solo funcionan con permiso operar OT (supervisor, líder de taller, maestro).
- **En la OT:** *Cargar receta preventiva* → plan e intervalo (sugerido por el km de la OT: `round((km mod ciclo) / intervalo)`, 0 = fin de ciclo) → tareas del intervalo (C, A, I marcadas; RCS sin marcar) → técnicos (los **generales** valen para todas las tareas; desde 063 cada tarea enlazada puede llevar **su propio técnico** en una lista al lado, que manda sobre el general; la ventana no deja cargar si algún trabajo queda sin técnico) → `cargar_receta_preventiva` (recibe `tecnicos` y `tecnicos_por_tarea` = `{id de la tarea: [{tecnico_id}]}`; desde 065 también `intervencion_por_tarea` = `{id de la tarea: id del trabajo}` para las tareas **sin enlace**, que en la ventana muestran una lista del tempario de mecánica con ★ sugeridos por palabras en común, y `recordar_enlaces`: si quien carga edita catálogos, el enlace queda guardado en el plan; el supervisor solo lo usa en esa OT; **desde 066 esa lista ya no sale**: cada tarea del plan tiene su **propio trabajo** en el tempario con el mismo nombre, creado solo por `_trabajo_de_tarea_plan` en el sistema “Lubricación / preventivo” de mecánica, grupo PREVENTIVO, 0,5 h estándar que el maestro revisa en Tempario; el 066 enlazó todas las tareas activas y las que lleguen después sin trabajo se enlazan al cargarlas; en la ventana cada tarea marcada muestra directo su lista de técnico, y el nombre del trabajo solo se muestra si es distinto al de la tarea; el maestro puede cambiar el enlace en Maestros → Planes preventivos): las tareas **enlazadas** entran como trabajos `origen = 'preventivo'` en modo bloques con cantidad 0 (sin tiempo todavía, el técnico registra sus bloques) y observación “Preventivo 48K · Cambio: …”; las **no enlazadas** entran como **hallazgos por atender** (taller mecánica) con el mismo texto. No se repite un trabajo preventivo ni un hallazgo igual en la misma OT. Queda registro en `ot_recetas_cargadas`.

### 5.6b Cambiar el tipo de la OT (060)

Botón **Cambiar tipo** en la cabecera de la OT: `cambiar_tipo_ot(ot, tipo, motivo)`. Solo **supervisor, gerente o maestro**, con la OT abierta y motivo obligatorio. No se puede pasar a *fabricación* ni sacar de ella (la de fabricación no tiene unidad: se anula y se abre otra). Queda una fila en `historial_estados_ot` (mismo estado) con el comentario “Tipo cambiado: Correctivo → Preventivo. Motivo: …”; la bitácora guarda el cambio de `motivo_ingreso`.

### 5.6c Líneas libres de ventas en la OT (060)

Bloque **$ · Líneas libres de ventas**: tabla `ot_lineas_ventas` (descripción, cantidad, precio unitario sin IVA, total calculado, observación; se anulan con motivo, no se borran). Agrega (`guardar_linea_venta_ot`) y anula (`anular_linea_venta_ot`) quien tiene el permiso **`lineas_ot`** (desde 067: el rol ventas, el gerente y el maestro siempre; los demás si el maestro se lo da en Maestros → Usuarios; antes de 067 era solo el rol ventas; también ven el precio sugerido `precio_linea_libre`), en cualquier OT no anulada (también cerrada, para cobrar después). Las ven quien tiene ventas, operar OT o ver costos (los técnicos no ven precios). El usuario de ventas ahora ve **Órdenes de trabajo** en el menú, solo para consultar. Estas líneas **no** suman al costo de la OT: son lo que se cobra al cliente.

**Margen automático (061):** al escribir la descripción, `linea_venta_por_texto()` busca la **línea de venta** por las palabras de cada línea (ej. “llanta 9.5” → *Llantas*, 18 %; sin coincidencia → *Otros*). Ventas puede cambiarla. Con el **costo unitario**, `precio_linea_libre()` propone el precio con el margen objetivo (`costo ÷ (1 − margen)`, redondeado como las cotizaciones) y el mínimo con el margen mínimo; `guardar_linea_venta_ot` no acepta un precio bajo el mínimo. Sin costo, el precio es libre. Se guardan `linea_venta_id`, `costo_unitario` y `margen_pct`. El **costo no se puede leer** desde la pantalla (permiso por columnas): ni el supervisor ni ventas lo consultan después; solo queda en la base.

### 5.6d Montacargas (061)

- **OT de montacargas:** son OT normales de un vehículo tipo *Montacargas*; se diferencian en **ámbar** con la etiqueta MONTACARGAS y el filtro *Todos / Camiones / Montacargas* en la lista de OT, y en la pestaña *Órdenes de trabajo* del módulo.
- **Asignación** (`mc_asignaciones`): un operador vigente por equipo (`hasta` vacío). `asignar_operador_mc(equipo, operador, motivo)` solo para supervisor de montacarguistas, maestro o gerente; el operador debe tener rol *Operador de montacargas*. Cambiar o quitar cierra la anterior con fecha. Aviso al operador.
- **Checklist 360** (`mc_checklist_items`): 30 puntos estándar en 4 grupos (recorrido exterior, niveles, cabina y seguridad, prueba de funcionamiento); 17 críticos. Editable solo por el maestro (desde 064); se desactiva, no se borra.
- **Revisión** (`registrar_inspeccion_mc`): el operador solo revisa su equipo asignado (los que tienen permiso *montacargas* pueden revisar cualquiera). Todos los puntos activos deben contestarse; la falla exige explicación; el horómetro no baja respecto de la revisión anterior y actualiza la lectura del equipo si es mayor.
- **Calificación:** puntos = Σ peso × valor, peso 2 si es crítico y 1 si no; valor Bien 1, Observación 0,5, Falla 0; *No aplica* no cuenta. Calificación = puntos ÷ máximo × 100 (1 decimal). **Resultado:** falla en un crítico → **NO APTO** (aviso al supervisor del taller y al maestro); otra falla u observación → **CON NOVEDADES** (aviso al supervisor del taller). Desde 064 el supervisor de montacarguistas ya no recibe estos avisos; si no → **APTO**.
- **Fotos de la revisión (078):** en cada punto marcado Falla u Observación el operador puede tomar fotos (botón *Foto*), y abajo *Fotos del equipo* (generales). Se guardan en el celular mientras llena y se suben al guardar: las generales en `archivos` con `tabla_origen = mc_inspecciones` (categoría `revision360`) y las de cada punto con `tabla_origen = mc_inspeccion_items` (registro = la fila del punto, categoría `punto`), módulo `montacargas` (Drive: Fotos Taller Distrilogico / montacargas / año / mes / código del equipo). Si una foto no sube, la revisión igual queda guardada y se puede agregar en la pantalla del resultado. Se ven en *Revisiones 360* (📷 con el número, filtro *Solo las revisiones con fotos*, detalle con las fallas primero y su foto) y al *Atender* una novedad. Sin SQL: cualquier usuario interno ya podía subir y leer fotos.
- **Novedades y responsables:** cada observación o falla queda abierta en `mc_inspeccion_items` con quién la reportó y el **operador asignado** al equipo (`asignado_id`). `atender_novedad_mc(id, qué se hizo, OT)` la cierra (con la OT abierta del equipo si la hay).
- **Tablero** (`tablero_montacargas(días)`): revisados hoy, NO APTO (según la última revisión), novedades abiertas y críticas, equipos sin operador, promedio, y por operador: revisiones, días con revisión, promedio, NO APTO y si le falta la revisión de hoy. Excel y PDF.
- **Permiso `montacargas`:** desde 067 lo tienen por su rol el **jefe de montacargas**, el gerente y el maestro; a los demás (incluidos los supervisores, que ya no lo tienen) lo da el maestro por usuario en Maestros → Usuarios. Con el permiso, un supervisor también ve y opera las OT de montacargas. Los avisos de la revisión 360 (observado y NO APTO) van a quienes tengan el permiso (`_notificar_permiso`) y el NO APTO también al maestro. Da el tablero, las revisiones, atender novedades y anular revisiones.
- **Ambiente separado (067):** la lista de OT (`ordenes_trabajo`, política `leer` con `ve_ot_de(vehiculo)`) y toda escritura en la OT y sus tablas (trigger `t6_ambiente_ot` → `_chequear_ambiente_ot`) siguen esta regla: el **jefe de montacargas** solo ve y maneja OT de montacargas (“Usted solo maneja OT de montacargas.”); el **supervisor** y el **líder de taller** no ven ni tocan las de montacargas (“Las OT de montacargas las maneja el jefe de montacargas.”) salvo que tengan el permiso *montacargas*; los demás (técnicos, bodega, ventas, gerente, maestro) ven todas. Al abrir OT, la pantalla solo ofrece los vehículos del ambiente del usuario. `v_ot_lista.es_montacargas` dice si la OT es de montacargas.
- **Tempario de montacargas (067):** `sistemas.equipo` = `camion` o `montacargas`. Se edita en **Maestros → Catálogo montacargas** (mecánica y soldadura; uno por uno o con Excel; empieza vacío). En el ambiente, una OT de montacargas solo muestra cápsulas de montacargas y una de camión solo de camiones; la base rechaza un trabajo del tempario equivocado (“Ese trabajo es del tempario de …”). La receta preventiva no se ofrece en OT de montacargas. En Tempario hay una pestaña *Montacargas*.
- **Tempario de montacargas cargado (094):** del Excel del asesor de montacargas (*Tempario estándar de mecánica, tornería y soldadura de montacargas 3,0 t*): 10 cápsulas (Mantenimiento preventivo, Hidráulico y mangueras, Mástil, Motor, Transmisión y tracción, Frenos/ruedas/masas, Dirección y eje trasero, Eléctrico, Soldadura y estructuras —taller de soldadura—, Tornería y maquinado —mecánica—) y 61 trabajos con su código y la nota técnica. El eléctrico se llama *Sistema Eléctrico (montacargas)* porque ya había una cápsula de camiones con ese nombre. **Tiempo por marca:** Toyota, Utilev y Heli 4x2 tienen el mismo tiempo (`horas_estandar`); **Hangcha 4x4** el suyo (`intervenciones.horas_4x4`, vacío = igual al normal). `tg_ot_trabajo` pone en la línea (`horas_tempario`) el de 4x4 si la marca del equipo dice *Hangcha* o *4x4*. Totales del catálogo: 196 h normal, 227,5 h Hangcha. TRA-05 (cardán) es solo de 4x4 (0 h en las demás). La tarifa de $18/h del Excel no se usa aquí (las tarifas de venta están en Ventas). El script se puede correr de nuevo: actualiza por código, no duplica. En la pantalla del catálogo y al elegir el trabajo se ve la etiqueta amarilla **4x4**; el Excel del catálogo tiene la columna `HORAS 4X4`.
- **Revisado por Solumar (089):** rol `solumar` lee todas las revisiones (`mc_inspecciones`, política `leer`) y con `revisar_inspeccion_mc(id, comentario)` las marca revisadas (`revisada_en`, `revisada_por`, `revision_comentario`); también puede quien tenga el permiso *montacargas*. No se marca una anulada ni dos veces. En la lista sale *REVISADA* o *Por revisar* y el filtro *Solo las que faltan revisar*.
- **Supervisor de montacarguistas (064):** ya **no** tiene el permiso `montacargas`. Solo `asignar_operador_mc` y `equipos_montacargas_asignar()` (equipos con su operador actual) y lee `mc_asignaciones`. La base ya no le deja abrir ni cambiar OT (no tiene *operar OT*); la pantalla además le oculta todo el menú salvo Montacargas, Mensajes y Manual, y lo redirige a Montacargas.

### 5.6e Comisiones (061, solo maestro)

Pantalla **Comisiones** (`comisiones_mes(mes)`), sobre **lo facturado**: cotizaciones *facturadas* o *finalizadas*, por fecha de factura (o de finalización). Valores sin IVA; costo y venta de las líneas.

| Quién | Regla (parámetros editables en la pantalla) |
|---|---|
| Vendedor | Venta del mes < $2.000 → 0. Margen < 33 % → 0. Si no: bono por venta 2 % (hasta $10.000) o 3 % (más de $10.000) + bono por margen 1 % (33 a < 40 %) o 1,5 % (≥ 40 %), sobre **toda** la venta del mes. Igual al Excel *Comisiones_taller.xlsx*. |
| ¿Quién es vendedor? (121) | Usuario activo con **rol Ventas o permiso extra Ventas** (`_es_vendedor`; hoy Steven Acuña, que es Supervisor + permiso Ventas). El maestro y el gerente **no** son vendedores aunque entren a Ventas. Al crear una cotización, si quien la crea no es de Ventas, el vendedor queda el único usuario de Ventas (si hay más de uno, queda sin vendedor). El maestro o el gerente lo cambia en cada cotización (otro de Ventas o «sin vendedor») con motivo, que queda en la observación (`cambiar_vendedor_venta`). Las ventas sin vendedor salen como «Sin vendedor (venta de la empresa)», sin bono, pero sí suman para técnicos y jefe administrativo. Las cotizaciones viejas no se cambiaron solas. |
| Técnico | 3 % de la **mano de obra facturada** (líneas tipo trabajo) de las cotizaciones con OT, repartida entre los técnicos de esa OT según sus horas. La mano de obra sin OT o sin técnicos se muestra aparte y no paga. |
| Jefe administrativo | 2 % de la **utilidad bruta** del mes (todas las ventas) si el margen del mes llega al mínimo (33 %). Se elige el usuario en Parámetros. |

Revisión del Excel (dic-2026): la tabla es razonable (con 40 % de margen la comisión total es ≈ 11 % de la utilidad bruta). Ojo con los **saltos**: $1.999 paga 0 y $2.000 paga hasta $70; 32,9 % de margen paga 0 y 33 % paga 3 %; pasar de $10.000 sube 1 punto sobre toda la venta. Eso puede llevar a mover facturas de un mes a otro o a forzar márgenes. Si molesta, se puede cambiar a tramos escalonados (cada % solo sobre lo que pasa del tramo).

### 5.7c Unidades paradas, revisión de 20 puntos, tiempos y reparación para stock (100)

- **Unidad parada en rojo.** `_ot_unidad_parada()` decide si una OT es de unidad parada: tipo de programa `unidad_parada`, o un parado (no anulado) ligado a la OT, o la OT abierta de una unidad que está en *Parados* con estado `parado`. `v_ot_lista.unidad_parada` lo trae. En la lista de OT la tarjeta sale con fondo rojo y la etiqueta UNIDAD PARADA (tiene prioridad sobre el color de rentado o rescate); el recuadro *Unidades paradas* y el botón *Parados* filtran solo esas (`?parados=1` en la dirección). En la OT la etiqueta sale arriba.
- **Revisión de 20 puntos del mecánico** (reemplaza del todo el control de calidad de mecánica, decisión del dueño): grupos Encendido, Niveles de líquidos, Luces, Suspensión, Frenos, Accesorios, Testigos de tablero, Asientos y Cabina. Los puntos están en *Listas → checklist_calidad* (taller mecánica; el grupo va en la descripción). La hace el técnico, el líder o el supervisor (`registrar_revision_mecanico`): exige los trabajos de mecánica terminados, todos los puntos marcados (bien / mal / no aplica) y observación en los «mal». Cada «mal» crea un hallazgo pendiente «Revisión final: punto — observación». Se guarda en `ot_control_calidad` (taller mecánica, resultado aprobado; la anterior queda anulada). Para cerrar se exige si la OT tiene unidad y trabajos de mecánica (`_ot_exige_revision`). Soldadura sigue con su control de calidad (parámetro `ot_calidad_obligatoria`).
- **Marca de la llanta al despachar.** Si el despacho es de llantas (sistema llantas o con descripción o motivo de llanta), bodega escribe la marca (obligatoria) y la serie: `datos_llanta_repuesto` las guarda en mayúsculas en `ot_repuestos`. La novedad de llanta toma la marca y la serie del despacho vinculado.
- **Tiempo sumado.** Debajo de la tabla de trabajos: total registrado, estándar del tempario y reconocido (horas estándar). No cuenta los no realizados ni los anulados.
- **Día por trabajo.** Columna *Día* (`ot_trabajos.fecha_programada`): fecha en que se hace o se programa cada trabajo; sirve en unidades paradas que avanzan día a día.
- **Novedad al pasar el estándar** (antes solo salía el mensaje de que no se reconoce el exceso): al registrar veces de 0:10 que pasan el tempario, si el trabajo no tiene una novedad pendiente o aprobada, se abre *Pasó el tiempo estándar* con técnico, motivo y qué pasó; se guarda un imprevisto **pendiente** con los minutos de más. El exceso cuenta **solo cuando el supervisor la aprueba** (decisión del dueño). *Guardar sin novedad* deja el tiempo y se reconoce solo el estándar; la fila dice «novedad por aprobar» o trae el botón *Poner la novedad*.
- **OT de reparación para stock** (`motivo_ingreso = 'reparacion_stock'`): como la de fabricación, sin vehículo (qué se repara y cantidad). El bodeguero registra lo reparado desde la OT (*Registrar ingreso a bodega*: `ingresar_reparado_ot`, entrada al kardex con origen manual y la OT como referencia; se anula con motivo). No lleva acta ni revisión de 20 puntos; su tipo no se cambia.

### 5.7b OT de rescate (089)

Tipo de OT **Rescate** (`motivo_ingreso = 'rescate'`): para carros dañados en ruta. El km de apertura es opcional (toma el último). La OT abre en la pestaña **Rescate**: *Iniciar rescate* usa la misma ventana del módulo Rescates con la unidad, el chofer y la falla ya puestos, y `ligar_rescate_ot` deja `rescates.orden_trabajo_id` = la OT. Desde ahí todo es igual al módulo Rescates (técnicos, bodega, bitácora, devolución, cierre); al cerrar el rescate **no** se abre otra OT porque ya está ligada. En listas, ambiente y tablero del día se ven en **naranja** con la etiqueta RESCATE.

### 5.7 OT de carros rentados (059)

Las OT de unidades con `propiedad = 'rentado'` se ven en **violeta** con la etiqueta **RENTADO · cliente** (lista de OT con leyenda, elegir OT del ambiente, barra del ambiente, bodega y tablero de atención del día); las de carros propios quedan como siempre. La ficha de la OT ya tenía la etiqueta. En la lista de OT, el ambiente y bodega, la leyenda es también un **filtro** (Todas · Flota propia · Rentados a clientes, con su cantidad), para ver solo unas u otras.

## 6. Bodega e inventario (kardex)

- El kardex se importó del archivo `inventario_datos.json` con verificación de saldos (debe decir “Todos los saldos coinciden”). El **saldo inicial** es el conteo oficial del 1 de agosto.
- **Tipos de artículo:** CONTABLE (tiene costo, suma a costos) y EXTRACONTABLE (sin costo).
- **Saldo:** saldo inicial + entradas − salidas. **No se despacha** un artículo con saldo 0 o insuficiente (ni a OT ni a rescates).
- **Despacho a OT:** artículo, cantidad, técnico que retira, trabajo (o taller). **Despachar varios:** técnico y trabajo (o taller) una vez y un repuesto por fila (cada fila puede ir a otro trabajo); valida el saldo sumando las filas del mismo artículo; cada fila es un movimiento del kardex; si una falla, las otras quedan y la que falló se marca. Si el trabajo es de un sistema preventivo (embrague, frenos, aceite, inyección, llantas), se registra solo el componente.
- **Corregir o anular un despacho** queda **por aprobar** (maestro o permiso “Aprobar cambios de bodega”). Las **devoluciones** no necesitan aprobación.
- **Foto del repuesto retirado:** el espacio está listo; se exige con el parámetro `exigir_foto_repuesto_retirado = si` cuando se activen las fotos.
- **Conteos a ciegas** (no se ve el saldo), **ajustes** con clave, **comparación mensual** con el sistema contable y **cierre de mes** (con el mes cerrado no se registra nada con esa fecha).
- **Inhabilitar códigos (051):** en vez de borrar, *Saldo actual → artículo → Inhabilitar código* con motivo (bodega o maestro; `inhabilitar_articulo` / `habilitar_articulo`). Queda en rojo con *INHABILITADO*, el motivo, quién y cuándo (`articulos.inhabilitado…`), y filtro *Inhabilitados*. No recibe movimientos nuevos ni se puede pedir en compras (triggers `t2_inhabilitado`); los ajustes de conteo/cierre sí pasan. No aparece en las listas para despachar o pedir. Se puede volver a habilitar.
- **Conteo formal con fecha de corte (051):** `inv_tomas.corte`. El saldo del kardex con que se compara es el **de esa fecha** (no el de hoy) y el ajuste queda **con esa fecha**, antes de los movimientos de los días siguientes. Al aprobar se vuelve a calcular el saldo a la fecha de corte (por si entró algo con fecha anterior). Se carga desde el editor SQL con `_cargar_conteo_formal(p)` y queda *POR APROBAR*; se revisa y aprueba con clave en Conteos (se pueden desmarcar líneas). Solo artículos CONTABLES; los marcados para inhabilitar se inhabilitan y se cuentan en 0. Devuelve los códigos que no encontró.
- **Conteo formal del 04/12/2026:** 514 contados. Los 244 marcados “Inhabilitar en Alpwin” **no se tocan** por decisión del dueño (solo se quería la opción de inhabilitar); se inhabilitan a mano cuando se decida. Archivo `051b_conteo_04-12-2026_PRIVADO.sql` (no va a GitHub). 8 líneas anotadas en litros o libras (ATF, AC. CAJA (GL), AC CAJA GL4, AC.CORONA (GL), SAE 15W40 (GL), ACEITE CI4, RFG, GRASA) se cargan **sin cantidad** hasta confirmar la unidad; 36 cifras poco legibles van con *REVISAR CIFRA*. Los 6 artículos anotados a mano sin código (gato hidráulico, pernos de rueda…) no se cargan hasta identificar su código.
- **Toma física 04/12/2026 · cruce validado (072b, dic-2026):** con el archivo *Cruce Toma Física vs Conteo 2026-12-04 COSTOS VALIDADOS* (ya cuadrado con contabilidad: asientos de sobrantes, faltantes y baja por deterioro, Acta DBI-0001-2026-12-07) se carga otro conteo formal con corte 04/12 (`_cargar_conteo_formal`, nombre *Toma física 04/12/2026 · cruce validado*). **Corte al 04/12:** el conteo refleja todo lo que pasó ese día, así que el ajuste entra con fecha 04/12 después de los movimientos de ese día, y lo del 05/12 en adelante suma y resta encima. No debe quedar ningún artículo en negativo: el script trae una revisión (paso 3) que, antes de aprobar, lista los artículos que quedarían negativos hoy con sus movimientos desde el 05/12; debe salir vacía. El paso 4 lista los artículos CONTABLES del sistema que no están en el archivo y tienen saldo al 04/12 distinto de 0: esos no se tocan con esta toma y hay que decidir qué hacer con ellos. Después de aprobar no se registran movimientos con fecha 04/12 o anterior. **El saldo que queda es siempre el Conteo Físico (columna I); vacío = 0.** Los 517 “Inventario” quedan con su conteo (la plataforma PLTNUEVA8B no tiene conteo: queda en 0); los 241 “Inhabilitar” quedan **en 0** (169 con baja por deterioro, Acta DBI-0001-2026-12-07). De ellos, los **232 sin conteo** pasan de CONTABLE a **EXTRACONTABLE** porque se inhabilitan en Syscompsa: lo hace el script privado `072c_…_PRIVADO.sql`, que se corre **después** de aprobar el conteo (si se corre antes, se detiene con un aviso). No se borran ni se inhabilitan en este sistema y su historia de movimientos queda igual. Los 9 “Inhabilitar” con conteo 0 siguen CONTABLES. **Ojo (aprendido al cargarla):** el conteo formal solo ajusta artículos CONTABLES; los del archivo que ya eran EXTRACONTABLES quedaron sin ajustar (66 no cuadraban). El script privado `072e_…_PRIVADO.sql` les pone un ajuste con fecha 04/12 (ajuste CONTEO ligado a la misma toma) para que queden con la columna I, y lista los códigos que no existen y los movimientos desde el 05/12 de los artículos que quedan en negativo. `072d_…_PRIVADO.sql` solo revisa: compara el saldo al 04/12 con la columna I. Queda POR APROBAR; el maestro lo aprueba con su clave. Si el conteo anterior del 04/12 (o uno del 03/12) seguía por aprobar, se anula antes. El SQL `072b_…_PRIVADO.sql` no se sube a GitHub.
- **Componentes y preventivos:** registro por unidad y sistema, pronóstico con los km (vencidos, próximos, bajo uso). **Km automático (054):** cada vez que sube `vehiculos.lectura_actual` (sincronización de flota cada 10 minutos, actas, OT) el trigger `t9_odometro_diario` guarda la lectura más alta del día en `odometro_diario` (fecha Ecuador). El motor (`combinarRecorrido` en `motor.ts`) arma el recorrido diario = lectura del día − lectura anterior (si faltan días, se reparte en partes iguales; se ignoran bajas y saltos de más de 1.500 km/día). Si Hunter tiene dato para ese día y móvil, manda Hunter. Hunter queda como respaldo (días pasados o correcciones). **Km de cada cambio (085):** si un cambio no trae km, `kmDelDia` (`motor.ts`) toma la lectura de `odometro_diario` de ese día; si no hay, interpola entre la anterior y la siguiente (hasta 15 días de distancia) o usa una lectura a 3 días o menos. Se muestra «(flota)»; solo si no hay lecturas se estima con km del cambio anterior + recorrido («est.»). El formulario del cambio sugiere ese km (botón *Usar*; vacío = automático). *Flota y km* muestra el km actual de cada unidad. El 085 da permiso de lectura de `odometro_diario` a los usuarios (sin él la pantalla no veía las lecturas). La sincronización de flota es cada 5 minutos de 06:00 a 23:00 (074/075).
- **Km actual en la Matriz (dic-2026, sin SQL):** antes era siempre *km del último cambio + recorrido desde ese día* (Hunter manda sobre el odómetro de flota). Como Hunter mide por GPS y cuenta el día completo del cambio, se alejaba del tablero (ej. DP154: 198.884 calculado vs 198.403 real). Ahora `prevData` (`motor.ts`) usa la **última lectura de odómetro** (`odometro_diario`: flota, actas, OT) si es de los últimos 3 días, posterior al cambio y no menor a su km: km actual = esa lectura y recorrido = lectura − km del cambio. Si no hay lectura así, se estima como antes y la tabla muestra «est.». El promedio km/día (fecha proyectada) sigue con Hunter + flota.
- **Unidades paradas en el Registro de componentes (113):** en la Matriz y en *Flota y km*, la unidad con una **parada abierta** (Flota y parados, `v_parados.estado = 'parado'`) o con estado **parado** del sistema de flota sale con la fila **en rojo**, la etiqueta **PARADO n d** (días parada; al pasar el mouse, desde cuándo y el daño) y cuenta en la tarjeta *Parados*. Así se distinguen de las que tienen poco recorrido: una unidad parada no suma km y su pronóstico no avanza. Botón rojo **Parados** = ver solo esas. Al liberar la parada deja de salir en rojo. No cambia ningún cálculo.
- **Orígenes de los movimientos** (no se editan desde el kardex, solo desde su módulo): `ot`, `compra`, `rescate`, `caja`, `transferencia`, `friccion`.
- **Saldo corrido en Movimientos (071):** cada fila trae `saldo_despues` = saldo inicial (conteo 1-ago) + entradas − salidas del artículo hasta esa fila, en orden de fecha y de registro (`creado_en`); las anuladas no cuentan y no muestran saldo. La columna *Saldo de hoy del artículo* (`saldo_articulo`, antes *Saldo actual de artículo*) es el saldo actual y es igual en todas las filas: por eso parecía que no bajaba con los despachos. Los despachos de bodega sí descuentan en el momento.
- **Inventarios más rápido (098, sin cambiar datos ni cálculos):** (1) la «foto» del kardex que usan Resumen, Conteos, Cierre, Componentes, Tableros y Análisis de compras ya no se lee en bloques de 1.000 filas (decenas de viajes): la función `foto_kardex(p_desde)` devuelve todos los movimientos y el km diario de la flota en un viaje, en formato compacto; la app la guarda en memoria y en las siguientes recargas pide solo lo creado o cambiado desde la última (con 10 minutos de margen; los anulados llegan para quitarlos). Cada 15 minutos o al cambiar de usuario se baja completa. Si la base no tiene el 098, la app lee como antes. (2) `buscar_movimientos` y `opciones_inventario` usan la vista liviana `v_movimientos_base` (sin saldos) y calculan el saldo de hoy y el saldo después solo para las filas mostradas (`_kardex_saldo_hoy`, `_kardex_saldo_despues`, índice `movimientos_kardex_orden`). El Excel de movimientos también lee la vista liviana. (3) Todas las reglas de seguridad (RLS) de las tablas envuelven `rol_actual()`, `tiene_permiso('…')`, `usuario_actual()`, `es_jefe()` y similares en `(select …)`: se evalúan una vez por consulta y no una vez por fila (163 reglas; mismo resultado). Esto acelera todo el sistema, no solo Inventarios. Medido con 60.000 movimientos: listas de Movimientos de 0,76 s a 0,03 s, búsqueda por artículo de 0,10 s a 0,004 s, búsqueda general de 0,33 s a 0,14 s, y la foto pasa de ~60 viajes a 1.
- **Buscador de artículos en el celular:** los teléfonos no muestran bien las listas de sugerencias del navegador; el sistema pone su propia lista al tocar el campo y al escribir (sirve en todos los formularios con lista).

**Cotización obligatoria para cerrar (093).** La OT de una unidad con `propiedad = 'rentado'` no se cierra sin una **cotización de Ventas ligada** (`ventas_cotizaciones.orden_trabajo_id`, columna que ya existía), para que el trabajo no se quede sin cobrar.
- `condiciones_cierre_ot` agrega la condición `cotizacion` (*Cotización de Ventas ligada (carro rentado)*), que solo aplica si la unidad es rentada (`_ot_rentado`). Se cumple con una cotización no anulada ni rechazada ligada, o con la excepción del maestro/gerente.
- En la OT, pestaña de cierre, cuadro violeta: `cotizaciones_para_ot(ot)` lista las de esa unidad y las del mismo cliente sin unidad (no rechazadas ni anuladas; las que ya están en otra OT se mencionan aparte). `ligar_cotizacion_ot(ot, cotización)` (operar_ot o ventas; no liga una rechazada ni una que ya está en otra OT). `desligar_cotizacion_ot(cotización, motivo)` solo con la OT abierta; el motivo queda escrito en la observación de la cotización.
- **Excepción** (garantía, cortesía): `ot_sin_cotizacion(ot, motivo)` solo maestro o gerente; guarda `ordenes_trabajo.sin_cotizacion_motivo/_por/_en`. Motivo vacío la quita.
- Las OT de flota propia no cambian.

### Inventario visual (112)
**Excel del kardex de un artículo:** en la ficha del artículo (Saldo actual → artículo), botón *Descargar Excel* con Desde / Hasta opcionales (`exportarKardexArticuloExcel` en `inventarioExcel.ts`). Hoja KARDEX: saldo al inicio del período (saldo inicial 1-ago + movimientos anteriores a *Desde*), entradas, salidas, saldo al final (y valor de salidas si es contable y el usuario ve costos), luego cada movimiento con su saldo corrido. Archivo `KARDEX_<código>_<fecha>.xlsx`. Usa los mismos movimientos que la ficha (hasta 5000).

Inventarios → Saldo actual tiene dos vistas: **Tabla** (la de siempre) y **Visual**. El navegador recuerda la última que se eligió (`sot_vista_saldo`).
- **Qué entra**: fluidos, filtros, baterías y motores de arranque (lo que más plata representa). El sistema clasifica por **cómo empieza el nombre**: FILTRO… (tipo por palabras: separador/trampa/agua, combustible, secador, cabina/A-C, aire, hidráulico, transmisión, refrigerante, aceite), BATERIA…, MOTOR DE ARRANQUE / ARRANCADOR…, y fluidos que empiezan con ACEITE, LUBRICANTE, REFRIGERANTE, ANTICONGELANTE, LIQUIDO DE FRENOS/EMBRAGUE/DIRECCION, VALVULINA, ATF, o que dicen ACEITE con viscosidad (15W40, 85W140, SAE, ISO 68…) sin ser repuesto (retén, sello, bomba, tapa, sensor, filtro…). La grasa no entra sola.
- **Corrección**: tabla `inventario_visual` (artículo, categoría fluido/filtro/bateria/arranque/**ninguno** = no mostrar, tipo, **capacidad** real del tanque y unidad). Sin fila = la clasificación por nombre. La editan bodega y el maestro (botón *Clasificar artículos* o *Poner capacidad*). No se borra.
- **Tanque**: nivel = saldo ÷ capacidad (sin capacidad: el máximo del kardex). Línea roja punteada = mínimo. Rojo = sin stock, amarillo = bajo el mínimo.
- **Al día**: cada 30 s, solo con la pantalla a la vista, se leen los saldos de esos artículos (`v_saldos_articulo` filtrada por id); el tanque se mueve con animación y marca ▲/▼ lo que cambió durante 15 s.
- Arriba: cuántos artículos hay de cada grupo, cuántos sin stock y su valor (quien ve costos).

### Salidas masivas para el S3 del Syscompsa

Inventarios → Movimientos → **Salidas masivas Syscompsa (S3)** (`salidas_syscompsa`, `marcar_s3_masivo`).
- Toma las **salidas** del kardex de artículos **CONTABLES** con código, **sin S3**, no anuladas y que no son ajustes, entre dos fechas.
- Las **suma** por código + centro de consumo + subcentro y arma el Excel con las columnas del Syscompsa: `NO_PARTE · CENTRO DE CONSUMO · Sub-Centro · Cantidad` (hoja *Hoja1*).
- **Centro de consumo** = el móvil o el código de la unidad. **Subcentro** = el subcentro del artículo; si no tiene, PREVENTIVO si la OT es preventiva y CORRECTIVO en los demás casos.
- Las salidas sin unidad salen con el centro vacío (se avisa) para completarlo.
- Después de cargarlo, se escribe el **número de S3** y se pone a todas: ya no vuelven a salir.

### Bodega de controlistas

```
Bodega principal ──entrega──► Bodega controlistas ──uso en una unidad (y su OT abierta)──► costo de la unidad / OT
                 ◄──devolución──
```
- Para lo que los controlistas se llevan para atender unidades fuera del taller. Entrega: bodega. Uso y devolución: el controlista, bodega o los jefes. Ven la bodega también actas/controlistas.
- El **uso exige la unidad**; si tiene una **OT abierta**, se carga sola a esa OT y suma a *repuestos de mecánica* en el costo de la OT. Se guarda también el lugar.
- No deja usar ni devolver más de lo que hay; lo anulado se anula con motivo.
- *Decisión tomada sin respuesta del dueño (se puede cambiar):* el consumo va a la unidad y, si la tiene, a su OT abierta.

### Piezas entre unidades

Flota → **Piezas entre unidades** (y en la ficha de cada unidad). Cuando se saca una pieza de una unidad (normalmente parada) para que otra salga.
- Se registra: de qué unidad sale, a cuál va, la pieza (**artículo del kardex o línea libre**, 040), la cantidad, el porqué, el técnico y la fecha. Si la unidad que se repara tiene OT abierta, se liga.
- Queda **por reponer** hasta que se marca **Repuesta** (con cómo se repuso) o **No se repone** (con motivo). Se puede reabrir o anular con motivo.
- No mueve el kardex (la pieza ya estaba montada en la otra unidad); es un control para que ninguna unidad se quede sin su pieza.

### Bodega de soldadura (kardex propio desde el 101)

```
Bodega matriz ──transferencia──► (ingreso) KARDEX DE SOLDADURA ──despacho──► OT (costo de repuestos de soldadura)
Compras (bodega destino = soldadura) ──recepción──►        │        ──uso general──► (gasto del taller)
Ingreso / ajuste (con motivo) ─────────────────►        │        ──devolución──► bodega matriz (solo artículos ligados)
                                      ◄── devolución desde la OT (lo que no se usó)
```
- **Tablas:** `soldadura_articulos` (código propio único, nombre, tipo INSUMO/REPUESTO/HERRAMIENTA, unidad, mínimo, costo promedio, `articulo_matriz_id` si también existe en bodega matriz, inhabilitado con motivo) y `soldadura_movimientos` (entrada o salida, `origen`: saldo_inicial, transferencia, compra, ingreso, ajuste, despacho_ot, consumo, devolucion_ot, devolucion_matriz, devolucion_proveedor; OT, trabajo, técnico, despacho de origen, movimiento de bodega matriz ligado, documento, proveedor). Nada se borra: se anula con motivo.
- **Costo:** promedio ponderado; cada entrada con costo recalcula el costo del artículo (trigger `tg_soldadura_costo`). Las salidas salen al costo promedio; la devolución desde la OT vuelve al mismo costo del despacho.
- **Transferencia** (`transferir_a_soldadura`, la hace bodega matriz): salida en `movimientos_inventario` (origen transferencia) + entrada en soldadura al costo del kardex matriz. Si el artículo no existe en soldadura se crea con el mismo código y queda ligado; también se puede elegir un artículo de soldadura sin ligar.
- **Despacho** (`despachar_soldadura`): con OT abierta (trabajo y técnico opcionales) = `despacho_ot`; sin OT = `consumo` (uso general). Lo registran el bodeguero de soldadura, el líder de soldadura y los jefes. **Devolución desde la OT** (`devolver_soldadura_ot`) hasta lo que queda neto de ese despacho. **A bodega matriz** (`devolver_soldadura_a_matriz`): solo artículos ligados; también el líder de soldadura y bodega matriz.
- **Anular** (`anular_movimiento_soldadura`): no deja anular lo que vino de compras (se anula la recepción en Compras), ni un despacho con devoluciones, ni una entrada que ya salió (saldo negativo). Anular una transferencia anula también su movimiento en bodega matriz. El saldo inicial solo lo anula el maestro.
- **Costo de la OT:** `v_ot_costos` y `v_costos_trabajo` leen `_v_soldadura_ot` = consumos de la bodega anterior + despachos del kardex nuevo menos devoluciones.
- **Migración:** el saldo que tenía la bodega anterior (`bodega_soldadura`, del 023) pasó como `saldo_inicial` con su costo promedio, a artículos de soldadura ligados con el mismo código. La tabla anterior queda solo de consulta (filtro «Bodega anterior»); sus funciones (`consumir_soldadura`, `devolver_de_soldadura`, `anular_mov_soldadura`) ya no mueven nada y avisan que se use el kardex nuevo.
- **Compras para soldadura:** `compras_solicitudes.bodega_destino` = `matriz` (por defecto) o `soldadura`. El bodeguero de soldadura solo pide para su bodega (taller soldadura); compras y jefes eligen. Las líneas usan `soldadura_articulo_id` (o texto libre). Al recibir, entra a `soldadura_movimientos` (origen compra, al precio de la cotización); la devolución al proveedor y la anulación de la recepción mueven el kardex de soldadura. El bodeguero de soldadura ve en Compras solo las solicitudes de su bodega (`ve_compra`).
- **En la OT:** pestaña Repuestos con dos espacios: «Bodega de repuestos (matriz)» y «Bodega de soldadura». El PDF de la OT lista lo despachado de soldadura neto de devoluciones.

### Taller de fricción

Reconstruye piezas de frenos y embragues (zapatas: remachado o pegado de banda; tambores, discos y volantes: rectificado; discos y platos de embrague: reconstrucción). No trabaja en cápsulas de la OT: cada pieza (o lote igual) es una **orden FR**.

```
Recibida ──► En proceso ──► Terminada ──► Entregada a la OT
   (desde la OT o para stock)        └──► Entregada a bodega (ENTRA al kardex)
          └──────────────► No reparable (con motivo)
```

| Quién | Qué hace |
|---|---|
| Supervisor / jefes | Mandan piezas desde la OT (segmento **FR**), reabren órdenes |
| Bodega | Recibe piezas para stock, **despacha los insumos** (salen del kardex con origen *fricción*), **entrega** lo terminado, anula insumos u órdenes (los insumos vuelven al kardex) |
| Técnico de fricción | Ve directo su taller; inicia, termina (con horas reales) o marca *no reparable* |
| Compras | Solo ve |

- **Técnico de fricción:** en Maestros → Técnicos, especialidad **Fricción (sueldo fijo)**. Al ponerla, su esquema de nómina queda en *sin bono* (solo base). No aparece para asignar trabajos de mecánica o soldadura.
- **Catálogo** (Taller de fricción → Trabajos y precios): pieza, trabajo, horas estándar por pieza, **precio de la pieza nueva** y **artículo del kardex** donde entra la pieza reconstruida.
- **Costo:** si la pieza viene de una OT, los insumos suman al costo de mecánica de esa OT (columna *fricción*).
- **Indicadores:** piezas recibidas, reconstruidas y no reparables (con motivos), días promedio, horas estándar producidas, costo de insumos y **ahorro = precio de nueva × piezas − insumos**.
- Un movimiento del kardex con origen *fricción* solo se corrige desde el taller de fricción.

---

### Baterías por número de serie (117)

Pedido del dueño: «controlar al 100 % cada batería con el soporte respectivo». Decisiones: se identifica por el **número de serie de fábrica**; el soporte es la **foto instalada con la serie** y **devolver la batería vieja** (sin casco no sale la nueva); el casco **queda en bodega con estado**.

**Estados:** `bodega` (nueva, para usar) → `instalada` (en un carro) → al cambiarla, la vieja pasa a `casco` (por decidir), `reclamo` (garantía), `recargar` o `chatarra` → `salida` (vendida o entregada al proveedor: se anota a quién y por qué). Una `recargar` puede volver a `bodega`.

**Flujo:**
1. **Ingreso:** bodega registra las series (Inventarios → Baterías → Registrar baterías nuevas). La serie se guarda en mayúsculas, sin espacios ni guiones, y no se repite.
2. **Despacho en la OT** (`despachar_bateria`): solo con «Un repuesto», cantidad 1, la OT debe tener carro. Pide la serie de la nueva (si está registrada debe estar en bodega y ser del mismo artículo; **desde el 122, si no está registrada se registra en ese momento** con la historia «Serie escrita al despachar en la OT …»), la serie del casco (**opcional desde el 122**, por la transición: si viene vacía se toma la batería registrada en esa posición del carro; si no hay ninguna, el casco se crea como `SINSERIE<OT>P<posición>` para seguirlo en bodega), su estado y su **foto** (también opcional desde el 122; si se sube, el supervisor la revisa; si no, la OT cierra sin esa revisión). Si el casco no estaba registrado se crea como *ya estaba en un carro*; si figura instalado en **otro** carro, no deja. Sale del kardex igual que cualquier repuesto.
3. **Foto instalada:** el técnico, bodega o el supervisor la sube en la OT (Repuestos → «Subir foto instalada»). **La OT no se cierra** sin ella (condición `baterias` de `condiciones_cierre_ot`).
4. **Casco:** en Inventarios → Baterías se toca la serie y se cambia el estado. *Salida*, *chatarra* y *volver a bodega* piden detalle.
5. **Inventario inicial:** «Registrar batería ya puesta en un carro» para las que ya están en la flota.

**Carros de 2 baterías (119):**
- Cada carro tiene `num_baterias` (cuántas lleva; 2 por defecto, lo cambia el maestro en «Por carro»; `fijar_num_baterias`).
- **Posición:** cada batería instalada tiene posición 1 o 2 (índice único: no puede haber dos en la misma posición del mismo carro). Al cambiar, la nueva toma la posición elegida o la del casco. Si en esa posición figura otra batería, el casco debe ser esa.
- **Cambiar el par:** `despachar_baterias` recibe la lista de pares (nueva, casco, estado, foto, posición) y llama `despachar_bateria` por cada una **en una sola transacción**: si una falla no se guarda ninguna. Cada batería sigue siendo una línea de repuesto con cantidad 1.
- **Control por carro** (`control_baterias_vehiculos`): lleva vs. registradas instaladas, sin dados de baja ni vendidos. *Faltan* = completar el inventario inicial; *Sobran* = error a revisar (aviso rojo).
- **Inventario inicial:** no deja registrar más baterías de las que lleva el carro ni dos en la misma posición.
- **Días en uso:** desde la instalación hasta hoy o hasta su retiro (`retirada_en`). Las registradas como *ya estaban en el carro* no tienen fecha de instalación.

**Revisión de las fotos (118):** el dueño pidió que se marque que el número cuadre. El sistema no lee la foto: una persona la compara.
- Quién revisa: **supervisor, maestro o gerente** (`revisar_foto_bateria`). **Nadie revisa una foto que subió** (salvo el maestro).
- Cada cambio tiene dos revisiones: la **foto instalada** contra la serie de la nueva y la **foto del casco** contra la serie del casco. Resultado: *Coincide* o *No coincide* (pide escribir qué serie se ve).
- *No coincide* → aviso al maestro (campanita), la batería sale en rojo «NO COINCIDE». Solo se corrige subiendo una **foto nueva** (vuelve a «por revisar»); el maestro puede cambiar el resultado. Si la serie escrita estaba mal, se anula la línea y se despacha otra vez.
- Una foto revisada como *Coincide* ya no se cambia.
- Al subir la foto instalada, los supervisores reciben el aviso «Batería por revisar».
- La condición de cierre `baterias` exige: foto instalada + las dos revisiones en *Coincide*.

**Candados:**
- El kardex **rechaza** cualquier salida de una batería **a un carro** que no venga de `despachar_bateria` (Movimientos, Despachar varios, rescates). Las salidas sin carro (consumo, ajustes) y la importación del kardex no se tocan. Un rescate que cambia batería se liga a su OT.
- La línea de una batería no se corrige (artículo o cantidad): se **anula** o se **devuelve**. Al anular (aprobado) o devolver, la nueva vuelve a bodega, se anulan la instalación y el retiro, y el casco vuelve a figurar en el carro (si no se movió después).
- Una batería con instalaciones o retiros no se anula: se cambia su estado.

**Qué es batería:** artículo clasificado como batería en la vista visual (`inventario_visual.categoria = 'bateria'`) o, si no está clasificado, nombre que empieza con BATERÍA (`es_bateria`).

**Control:** la pantalla compara el **saldo del kardex** de cada artículo batería con las **baterías con serie en bodega** (`control_baterias`); si no cuadran, aviso amarillo.

---

## 7. Compras, proveedores y caja chica

### 7.1 Flujo de compra

```
Solicitud (OT, bodega o compras) → Cotizaciones (cuadro comparativo) → Elegir → Aprobación (≤$500 compras / >$500 maestro)
   → OC de Alpwin (se escribe en la factura) → Recepción (entra sola al kardex) → Factura con XML → Cartera por pagar
```

- **Tipos:** repuesto, servicio, herramienta, EPP, insumo, **reparación** (se envía una pieza a reparar: el envío no sale del kardex; al volver reparada **entra** al kardex). En la reparación se puede elegir desde la solicitud **el proveedor que la hará**; sale ya puesto al registrar la cotización.
- **Tipo por línea (044):** cada línea de la SC tiene su propio tipo (`compras_lineas.tipo`, mismos valores que la SC). Si no se indica, toma el de la solicitud (lo pone la base). Así una SC puede tener repuestos e insumos juntos. Al dividir por proveedor (037) la línea conserva su tipo. Las líneas viejas quedaron con el tipo de su SC.
- **Qué vende cada proveedor (044):** en Maestros → Proveedores, campo *Qué vende* (`proveedores.vende`, varios tipos). Vacío = **sin clasificar**: aparece para cualquier tipo hasta que se marque. Se puede llenar también con la plantilla de Excel (varios separados por coma).
- **Invitaciones por tipo (044):** al *Invitar proveedores* se elige para qué tipos de líneas es la invitación (`proveedor_invitaciones.tipos`; vacío = todas las líneas). La lista muestra solo los proveedores que venden alguno de esos tipos y los sin clasificar (*Ver todos* muestra al resto). El proveedor **ve y cotiza solo esas líneas**: la base rechaza precios de otras (*Solo puede cotizar las líneas a las que se le invitó*). Si se invita otra vez al mismo proveedor para otro tipo, se suma a su misma invitación (no se duplica). No se puede invitar a un tipo que la SC no tiene. Los terceros de OT (un solo trabajo) no usan tipos.
- **Unidades de medida (133):** la lista de medidas ya no es fija: sale de Maestros → **Unidades de medida** (tabla `unidades_medida`: código, nombre, orden, activo; la edita el maestro o quien tenga *Editar catálogos*; no se borran, se desactivan). Vienen UND, LT, GL, KG, M y M2 (y las que ya usaban los insumos de soldadura). La base (`tg_medida_compra`) acepta en la solicitud cualquier código activo de esa lista (kilos → KG, metros → M, m² → M2 se convierten solos). Los insumos de la bodega de soldadura eligen su unidad de la misma lista.
- **Medida por línea (050):** cada línea dice en qué se pide: **Unidades, Litros o Galones** (lista, ya no texto libre; desde el 133 la lista sale de Maestros). Se guarda en `compras_lineas.unidad` como `UND`, `LT` o `GL`; lo escrito a mano (UNIDAD, LITROS, GAL…) se convierte solo. La base rechaza otra medida nueva. Las líneas anteriores con otra medida (ej. SERV) se quedan como estaban (nada se borra) y en pantalla aparecen como “(antes)”.
- **Unidad por línea y sin tipo general (045):** cada línea dice **para qué unidad** es (`compras_lineas.vehiculo_id`; en una compra de OT es la unidad de la OT). La SC ya **no tiene un tipo que se elija**: lo toma de sus líneas (función `_compra_tipo_de_lineas`, disparador `t9_tipo_de_lineas`): *reparación* si alguna línea lo es (así se activa el envío al proveedor), si no el tipo que más se repite (empate: el de la primera línea). La unidad de la SC (`vehiculo_id`, que usan los reportes) queda con la unidad si todas las líneas son de la misma; si son de varias, queda vacía. Las líneas viejas tomaron la unidad de su SC. Al dividir por proveedor la línea conserva su unidad. El detalle de la SC muestra la unidad en cada línea.
- **Invitar por línea (045):** en la ventana de invitar, compras **marca con visto las líneas exactas** que cotizará el proveedor (los botones *Todos los de repuesto / insumo…* marcan o quitan un grupo). Se guarda en `proveedor_invitaciones.lineas` (null = todas, o según `tipos` en invitaciones del 044). El proveedor ve y cotiza solo esas líneas. Si se invita otra vez al mismo proveedor a otras líneas, se suman a la misma invitación (queda como lista de líneas). La lista de proveedores se filtra por los tipos de las líneas marcadas. Si la SC se divide por proveedor (037), la invitación que pasa a la SC nueva ve todas sus líneas. En la SC, la invitación muestra *(N líneas)*.
- **Nombre comercial del proveedor:** en Maestros → Proveedores se escribe cómo se le conoce (ej. *VERGARA OTTO LUGO* = **TRUCKING**). Todos los buscadores de proveedor encuentran por razón social, nombre comercial o RUC.
- **Proveedor por línea (037):** con dos o más cotizaciones, compras (o el maestro) toca *Elegir proveedor por línea*; viene marcado lo más barato de cada línea. Al adjudicar, **la solicitud se divide**: el proveedor con más líneas se queda en la original (si empatan, el de mayor valor; 044) y cada otro proveedor pasa a una **SC nueva** (enlazada con `solicitud_origen_id`) con sus líneas y su cotización; en la original esas líneas quedan anuladas con el motivo. La aprobación usa el **total de todo** (no se parte para esquivar el límite de $500). Si el proveedor estaba invitado por el portal, su invitación pasa a la SC nueva.
- **Adjudicar aunque falten precios (046):** al tocar *Elegir* en una cotización que no trae precio de todas las líneas, se abre la elección por línea con esas líneas marcadas **Pendiente**. Cada línea sin proveedor puede ser: **Pendiente por cotizar** → pasa a una **SC nueva** en *cotizando* (enlazada con `solicitud_origen_id`, justificación “pendiente por cotizar de SC-…”), con copia de las cotizaciones que ya traían precio de esas líneas y de las invitaciones del portal que las veían (el proveedor la sigue viendo y cotizando); en la original la línea queda anulada “Pasó a SC-… (pendiente por cotizar)”. **Rechazar** → la línea queda anulada con “Rechazada: motivo” (motivo obligatorio). Lo que tiene proveedor se adjudica igual que antes (una cotización = elección normal; varias = se divide por proveedor, 037); la aprobación se calcula solo con lo adjudicado. Función `adjudicar_parcial(solicitud, asignación, comentario)`; también la usa *Elegir proveedor por línea*, que ahora tiene la columna *Sin proveedor* (Pendiente / Rechazar).
- **Líneas bloqueadas (037):** desde que compras tiene cotizaciones, solo compras o el maestro cambian las líneas; desde que está por aprobar o aprobada, nadie (si falta algo, se pide otra compra).
- **Recepción ítem por ítem (046):** en *Registrar recepción* cada ítem tiene un visto **Llegó** (vienen todos marcados; botones *Todo / Nada*). Lo que no se marca no se recibe ahora y sigue pendiente; de lo marcado se puede poner una cantidad menor. No deja recibir sin al menos un ítem marcado. Solo pantalla: usa la misma `recibir_compra`.
- **Entrega incompleta (037):** lo que no llega queda **pendiente** (estado *Recibida parcial*). Si el proveedor ya no lo entregará, compras toca **Cerrar lo pendiente** con motivo: la línea guarda lo cancelado, la compra queda *Recibida* y el **monto aprobado baja** a lo que llegó (precio × cantidad + IVA).
- **Ingresada a mano en bodega (069):** si bodega ingresó la mercadería por *Inventarios → Movimientos* en lugar de *Registrar recepción* en la SC, la SC se queda *Por recibir*. Compras (o el maestro) toca **Ya ingresó a mano en bodega** y escribe el motivo: se registra una recepción de todo lo pendiente marcada `ingreso_manual` que **no crea entradas en el kardex** (ya estaban). La SC pasa a *Recibida* (o *Facturada* si ya tenía factura) y el monto aprobado no cambia. Solo en *Aprobado*, *Ordenado* o *Recibida parcial*. Se anula como cualquier recepción (vuelve a por recibir y el kardex no se toca). Función `cerrar_compra_ingreso_manual(sc, motivo)`; bodega no la usa.
- **Devoluciones a proveedores (037):** *Devolver al proveedor* (bodega o compras), solo de lo recibido: cantidad, motivo, guía y si el proveedor **lo repone** (la compra vuelve a quedar pendiente por recibir) o da **nota de crédito** (baja el monto aprobado; luego se registra el número de la NC). Lo devuelto **sale del kardex** con origen *compra*. Tabla `compras_devoluciones`.
- **Factura:** se carga el XML del SRI (lee número, fecha, valor, RUC y clave de acceso) y se escribe la OC de Alpwin. Avisa si supera lo aprobado más la tolerancia (10 %).
- **Pendiente por facturar** (maestro y compras): lo aprobado sin factura al cierre, por proveedor, terminado o en proceso.

### 7.2 Portal de proveedores

El proveedor tiene usuario propio (rol Proveedor, ligado a su ficha). Solo puede: cotizar lo que se le invita (entra al cuadro comparativo), enviar proformas por su cuenta (compras las vincula a una solicitud o a un tercero de OT), informar el avance, subir su factura XML (compras la acepta) y ver el estado de pago de sus facturas. La base bloquea cualquier otra consulta del proveedor.
- **Lo adjudicado siempre se ve (036):** al abrir el portal, el proveedor ve en *Adjudicadas* todo trabajo o compra cuya cotización elegida es suya, aunque compras la haya cargado por su cuenta o no lo haya invitado por el portal; arriba le sale un aviso con lo que tiene por facturar. Antes solo veía lo que cotizó desde el portal y no podía subir la factura de lo demás.
- **Imprimir lo que emite:** cada proforma (*Mis proformas → Imprimir*) y cada cotización enviada por el portal (*Imprimir cotización*) se abre como documento A4 con el **nombre y RUC del proveedor** arriba (no el logo de Distrilógico), los ítems, subtotal, IVA y total; se imprime o se guarda en PDF desde el navegador. No cambia la base de datos.
- **Factura con archivos:** al subir su factura, el proveedor adjunta el **PDF** y/o el **XML** (al menos uno; hasta 3 MB cada uno). Se guardan en la base, en `facturas_adjuntos` (no en Google Drive). Compras los abre con **Ver PDF / Descargar XML** en la solicitud o en los terceros de la OT, antes y después de aceptar. Si la factura se rechaza y el proveedor la vuelve a subir, los archivos anteriores quedan anulados (no se borran). La bitácora registra el adjunto sin copiar el archivo.

### 7.3 Caja chica

- Fondo **$300**, tope **$40** por gasto (más que eso lo aprueba el maestro). Se cambian en *Fondo y tope*.
- **Efectivo = fondo − gastos sin reponer − vales pendientes.**
- Repuestos e insumos comprados con caja chica **entran al kardex** y luego bodega los despacha.
- **Vales:** efectivo a un técnico o chofer; se rinde con comprobantes + vuelto (debe cuadrar).
- **Reposición:** compras la pide → el maestro la aprueba → se registra el comprobante → la caja vuelve a $300.
- Categorías (incluye **Rescates**) en Maestros → Listas.

### 7.4 Análisis de compras: cuánto y cuándo comprar

Compras → **Análisis: cuánto comprar** (compras, bodega y jefes). Para cada artículo que se consume, tiene mínimo o está pedido. **Desde el 084 solo se muestran los de uso frecuente**: salieron de bodega en `compras_meses_frecuente` (2) meses distintos o más del último año, o tienen mínimo, o ya están pedidos, o están en una ficha técnica. Los demás (contables o extracontables que salieron una sola vez: reparados, de segunda, cosas sueltas) son **ocasionales** y se ven con «Ver también los ocasionales». En el kardex real eran ~1.900 artículos con salidas y quedan ~500 frecuentes:

| Dato | Cómo sale |
|---|---|
| **Consumo** 3, 6 y 12 meses y **consumo/mes** | Salidas reales del kardex (no cuenta ajustes de conteo ni de cierre). El promedio usa 3, 6 o 12 meses (parámetro `compras_meses_analisis`, se cambia en la pantalla). |
| **Tendencia** | Últimos 3 meses contra los 3 anteriores (▲ sube ≥ 30 %, ▼ baja). |
| **Alcanza** | Saldo ÷ consumo diario = días que dura lo que hay. En rojo si es menos que el tiempo de entrega. |
| **Entrega** | Días reales desde la solicitud hasta la recepción de ese artículo (último año). Sin historial: el promedio de todas las compras; sin compras: `compras_dias_entrega` (7). |
| **Ya pedido** | Lo de solicitudes abiertas (solicitado → recibido parcial) que todavía no llega. Se descuenta para no pedir dos veces. |
| **Mant. próximos** | Unidades con el preventivo **vencido** o proyectado dentro de `compras_horizonte_preventivo` (30 días; en la pantalla se puede elegir 15, 30, 60 o 90) × su **ficha técnica** (en la unidad del kardex). Si a una unidad le toca más de una vez en esos días, cuenta cada vez: el primero vencido (hoy) o en su fecha proyectada y los siguientes cada *intervalo ÷ km por día* (o cada tantos días si va por tiempo), hasta 12. No suman las unidades fuera del tablero de la cuadrilla (080). |
| **Punto de pedido** | Consumo diario × (entrega + `compras_seguridad_dias` 7). |
| **Pedir** | Cuando saldo + ya pedido ≤ punto de pedido, o no alcanza para los mantenimientos próximos: el mayor entre consumo × (entrega + `compras_cobertura_dias` 30) y los mantenimientos, + la seguridad − saldo − ya pedido. Se redondea hacia arriba. |
| **ABC** | Valor consumido en 12 meses (costo o último precio): A = el 80 % de la plata, B = el 15 % siguiente, C = el resto. |
| **Mín/máx sugerido** | Mínimo = punto de pedido; máximo = punto de pedido + 30 días de consumo. Bodega, gerente o maestro lo aplican al kardex con un botón. |

- **Cuánto comprar para los cambios programados (083)**: tarjeta arriba de la tabla con cada artículo de las fichas: cambios, *se necesita*, *hay* (saldo; si es negativo cuenta 0), *ya pedido* y **falta comprar** = se necesita − hay − ya pedido (hacia arriba). Solo mantenimientos: la tabla general suma además el consumo de reparaciones. **Pedir lo que falta** arma la solicitud con esas cantidades y la nota «Cambios programados próximos N días». El análisis incluye también los artículos que están en una ficha aunque no tengan consumo ni mínimo.
- **Pedir lo sugerido** arma la solicitud de compra con las líneas marcadas y su cantidad (se puede corregir antes de enviar).
- **Historial de precios** (🕑): todas las cotizaciones del artículo, la elegida y cuánto subió contra la más barata.
- **Gasto** (compras y quien ve costos): compras aprobadas por mes, proveedor (con su tiempo de entrega) y línea, sin IVA.
- Compras puede **leer** el kardex (no modificarlo) para este análisis.
- Lo que se compra por caja chica no entra en el tiempo de entrega ni en el gasto (sí en el consumo, porque sale del kardex).

### 7.5 Plan de compra del mes (112)
Cambia la forma de comprar: en vez de comprar cada mes la misma plata de aceites y filtros, **se compra lo planificado**. Compras → **Plan de compra del mes** (compras, bodega y jefes; abre en el mes siguiente; se puede elegir este mes, el siguiente, el subsiguiente o un mes con plan guardado).
- **Cambios del mes**: los mismos pronósticos de la cuadrilla preventiva (por km con el promedio de km/día de cada unidad, o por tiempo) × la **ficha técnica** de cada unidad. Solo cuentan componentes de tipo líquido o filtro (o artículos clasificados como fluido o filtro). **Baterías y motores de arranque no entran** (decisión del dueño: por ahora no se pronostican).
- **Por artículo**: *antes del mes* = lo que piden los cambios entre hoy y el inicio del mes (incluye los **vencidos**, que se hacen con lo que hay); *para el mes* = los cambios dentro del mes; *seguridad* = % de lo del mes hacia arriba (10 % por defecto; 0–30 %); **comprar = antes + mes + seguridad − saldo (negativo cuenta 0) − ya pedido**, hacia arriba, nunca negativo. Se puede corregir a mano (queda visible el sugerido).
- **Comparación**: *Antes se compraba por mes* = promedio de ingresos de los últimos 6 meses de esos artículos (sin ajustes) × precio. *Consumo real/mes* en amarillo = el artículo se usa más de lo que piden los cambios (reparaciones, rellenos): revisar si se sube la cantidad.
- **Avisos**: unidades con cambio en el mes **sin ficha técnica** (no se cuentan) y componentes de ficha sin artículo del kardex.
- **Flujo**: Guardar plan (borrador; se puede volver a guardar) → **Aprobar** (maestro o gerente; ya no se cambia) → *Pedir lo del plan* (arma la solicitud con las cantidades y queda ligada al plan) → al pasar el mes, *Salió en el mes* = salidas reales sin ajustes. Anular: con motivo (un plan aprobado solo lo anula el maestro o el gerente). Un plan vigente por mes.
- Tabla `planes_compra` (mes, estado, seguridad_pct, lineas jsonb, total, cambios, aprobado, solicitud_id); RPC `guardar_plan_compra`, `aprobar_plan_compra`, `anular_plan_compra`, `ligar_plan_solicitud`, `plan_compra_real(mes, ids)`.

---

## 8. Terceros, calidad, acta de entrega y rescates

- **Terceros (segmento 7):** cotizando → aprobado → en taller externo → retornado → facturado. Se puede **invitar a proveedores** a cotizar desde su portal (la ventana de invitar tiene **buscador** por nombre, nombre comercial, RUC o tipo; los elegidos quedan arriba como etiquetas).
- **Control de calidad (desde 089 solo obligatorio en suspensión, frenos y embrague):** `condiciones_cierre_ot` lo pide solo si algún trabajo del taller tiene en su sistema, elemento o intervención una palabra del parámetro `ot_calidad_obligatoria` (por defecto `SUSPENSION,FRENO,EMBRAGUE`, sin importar tildes). Si se hace igual, cuenta. Checklist por taller (Maestros → Listas); rechazar devuelve el trabajo a *En proceso*. Al reabrir un trabajo se anula la calidad aprobada.
- **Reabrir una OT cerrada (097):** solo el **maestro**, con una **observación obligatoria** (función `reabrir_ot(ot, motivo)`). La OT vuelve al estado que tenía justo antes de cerrarse (del historial; si no se sabe, *Listo para entrega*), se borran `fecha_cierre` y `horas_parado` (se recalculan al cerrar de nuevo) y queda en el historial de estados como «Reabierta: …». En la OT se guardan `reaperturas` (contador), `reabierta_en`, `reabierta_por` y `reabierta_motivo`, y se muestran en un aviso azul. No se reabre si está anulada ni si la unidad ya tiene otra OT abierta. A SID no se le avisa (su turno ya quedó cerrado).
- **Bodega de soldadura (132):** cuarta área `bodega_soldadura` en `ot_cierres_area`. Aplica si la OT tiene despachos de la bodega de soldadura (`soldadura_movimientos` origen `despacho_ot`, no anulados). Condición: trabajos de soldadura terminados o no realizados. La cierran el líder de soldadura, el gerente, el maestro o el permiso `cierre_soldadura` (no el bodeguero general). Bloquea en `soldadura_movimientos` despachos, devoluciones y anulaciones de esa OT (`tg_cierre_area_soldadura`, ahora también al anular). `condiciones_cierre_ot` pide el cierre `cierre_bodega_soldadura` si aplica. Pantalla: cuarta tarjeta en *Cierre y costos* y la misma tarjeta dentro de la sección *Bodega de soldadura* de la OT.
- **Montacargas y soldadura (131):** `_puede_cierre_area`: mecánica en OT de montacargas también la cierran el jefe y el supervisor de montacargas y quien tenga el permiso `cierre_mecanica_montacargas` (en camiones no). El permiso `ver_ot_montacargas` deja al supervisor o líder de taller ver y trabajar las OT de montacargas (`ve_ot_de`, regla de lectura de `ordenes_trabajo` y `_chequear_ambiente_ot`) sin el módulo de montacargas; el líder de soldadura sigue limitado a soldadura (`tg_lider_taller`) y solo cierra soldadura. Para que alguien cierre SOLO soldadura, su rol debe ser *Líder de taller · Soldadura* (un supervisor cierra mecánica siempre).
- **Tres cierres por área (128):** tabla `ot_cierres_area` (una fila activa por OT y área; reabrir = anular con motivo). `cierres_ot(ot)` dice para cada área si aplica, si está cerrada, quién puede y qué falta (`condiciones_area_ot`).
  - **Mecánica** siempre aplica. La hace el **jefe de patio** (supervisor), gerente o maestro, quien tenga el permiso *Cerrar mecánica en la OT*, y en OT de montacargas el jefe de montacargas. Pide: trabajos de mecánica terminados o no realizados y la revisión de 20 puntos.
  - **Soldadura** aplica si la OT tiene trabajos de soldadura. La hace el **líder de soldadura**, gerente o maestro, o quien tenga *Cerrar soldadura en la OT*. Pide: trabajos de soldadura terminados y su control de calidad (si aplica).
  - **Bodega** aplica si la OT tiene repuestos. La hace quien tiene el permiso de **bodega** (bodeguero, gerente, maestro). Pide: ningún cambio de repuesto pendiente de aprobar.
  - **Qué bloquea** (triggers `t4_cierre_area`): mecánica/soldadura → crear o cambiar trabajos, técnicos y hallazgos de ese taller (soldadura también los insumos de la bodega de soldadura despachados a la OT); bodega → despachar, cambiar, devolver o cambiar repuestos. El mensaje dice que se reabra el cierre con el motivo.
  - `condiciones_cierre_ot` suma *Cierre de mecánica (jefe de patio)*, *Cierre de soldadura* y *Cierre de bodega* (los que apliquen): sin ellos no se cierra la OT. Si el maestro reabre una OT entregada, sus cierres se anulan solos (motivo «OT reabierta: …»).
  - Importaciones (`importando()`) y procesos sin usuario no se bloquean.
- **Acta de entrega opcional (089):** ya no se exige para cerrar la OT; sale en las condiciones como *Acta de entrega (opcional)*.
- **WhatsApp al cerrar (089):** con la OT cerrada, en la pestaña de cierre sale el botón verde *Enviar la OT al chofer por WhatsApp* (el mismo mensaje del 076 con el enlace al PDF). Si el chofer no tiene celular, lo avisa.
- **Acta de entrega de la OT (042):** obligatorio solo el **checklist** (comparado con el ingreso) y **una firma** (la de quien entrega, o la de quien recibe). Chofer, nombre de quien recibe, km de salida y combustible son **opcionales**, porque no siempre se lleva el carro el mismo chofer que lo trajo. Al guardarla, si la OT está en recepción, en proceso o esperando repuestos, **pasa sola a Control de calidad** (queda en el historial). Orden en la OT: Acta de entrega → Control de calidad → Cierre.
- **Rescates en ruta:** el supervisor crea el rescate y asigna técnicos → el técnico escribe la bitácora → bodega despacha y luego **Usado / devolver lo que no se usó**: por artículo se escribe lo usado o lo que vuelve (el otro se calcula); lo usado se da de baja y lo que vuelve entra al kardex → al cerrar se ponen las **horas reales** del técnico; si requiere taller, se abre la OT con la bitácora. Lo usado es costo de la unidad (sale en el costo por km).

---

## 9. Actas de unidades, llantas y descuentos

- **Acta de entrega:** la unidad queda asignada al chofer (accesorios, llantas por posición, daños, firmas). Si el chofer es un **chofer nuevo** de Recursos humanos (por su ficha o su cédula), su proceso pasa solo a *Asignado* con la unidad, el acta y la fecha de ingreso (103).
- **Acta de recepción y chofer de la unidad (103):** al registrar o firmar la recepción la unidad queda **sin chofer**, sea quien sea el chofer del acta (antes solo se quitaba si era el mismo chofer). Así la unidad queda libre para un nuevo ingreso.
- **Acta de recepción:** se compara con la última entrega: accesorios que estaban OK y faltan → **descuento al chofer** con el valor de reposición; llantas que empeoraron o cambiaron de serie y daños nuevos → **hallazgos en la OT** (se abre una si no hay).
- **Llantas:** posiciones `E1-I`, `E1-D`, `E2-IE`… y repuestos `R1`; después de un cambio, reparación o calibración la llanta cuenta como OK.
- **Enviar el acta al chofer:** en la ficha del acta, botón **Enviar al chofer** (y *Descargar PDF*). Genera un PDF (datos, accesorios, daños con dibujo, llantas, novedades frente a la entrega en la recepción, firmas), lo guarda en el almacenamiento privado (`archivos/actas_pdf/<acta>/<fecha>-<azar>.pdf`, script 052) y abre WhatsApp **directo en el chat del chofer** (`wa.me/<número>`) con el mensaje y un **enlace firmado que vence a los 30 días** (el PDF lleva cédula y firmas: sin el enlace nadie lo ve). Solo falta tocar *Enviar*: WhatsApp no deja que una página envíe sola (eso solo con WhatsApp Business API de Meta, pagada, opción descartada por ahora). Número: `conductores.telefono_wa` (sincronización de flota) o `telefono`; sin número, WhatsApp pide elegir el contacto. Cada envío guarda su propio archivo (nada se borra). Si no se pudo guardar (sin internet), cae al método anterior: compartir el archivo en el celular o descargarlo y abrir WhatsApp. *Imprimir* sigue igual.
- **Próximo cambio de aceite (053):** en el paso 1 del acta (entrega o recepción) hay dos casillas opcionales: *Próximo cambio de aceite de motor* y *Próximo cambio de aceite de caja y corona* (km u horas según la unidad). Deben ser mayores al km del acta (si no, el acta no se guarda). Quedan en el acta (`proximo_aceite_motor`, `proximo_aceite_caja`), salen en la ficha, en Imprimir y en el PDF que se manda al chofer, y la unidad guarda el último anotado de cada uno con el número del acta (`vehiculos.proximo_aceite_motor/_caja` + `_acta` + `_en`; solo si el acta es la más reciente). Se ve en Flota → ficha del vehículo y como ayuda (“Último anotado”) en la siguiente acta. Es un dato informativo: no cambia los planes de mantenimiento del kardex.
- **Corregir un acta (089):** controlista (permiso *Actas*), supervisor, gerente o maestro tocan **Editar** en la ficha del acta y cambian km, combustible, observaciones o accesorios, con **observación obligatoria**. `editar_acta` guarda antes y después en `actas_ediciones` (se ve en *Correcciones del acta*). En una recepción, un accesorio corregido a OK anula su novedad pendiente (el descuento ya no corre). Firmas, daños y llantas no se editan; un acta anulada tampoco.
- **Tablero de camiones de actas (091):** primera pestaña del módulo (*Camiones*; la lista de antes es *Actas* en `/actas/historial`). Cada unidad propia de `v_actas_por_unidad` es un camioncito (mismo dibujo que la cuadrilla) con el color de su situación, en este orden de prioridad: 🟥 **falta acta** (alerta abierta que no sea solo de días) · 🟦 **en taller** (OT abierta) · 🟧 **muchos días sin acta** (alerta `sin_acta_dias` o chofer con más días que `parametros_actas.dias_sin_acta`, o sin ninguna acta) · 🟩 **al día con chofer** · ⬜ **sin chofer**. Debajo, los días desde la última acta. Contadores por color que filtran; al tocar un camión, ficha con la última acta, las alertas y botones *Acta de recepción / entrega* (abren el acta con la unidad y el chofer ya elegidos).
- **Solo turnos del coordinador (095):** según el programador de SID, el campo `origen_solicitud` separa los tipos: `COORDINADOR` (*Revisión Solicitada por Coordinador (Base Turnos)*) y `INSPECCION_REPROBADA` (*Mantenimiento por Inspección Visual Reprobada*, la que llena el chofer en viaje: en base, camaronera o planta). Decisión del dueño: al taller entran **solo los del coordinador**. Ajuste `sid_config.origenes` (por defecto `{COORDINADOR}`): `sid_recibir_turnos` ignora los demás tipos nuevos (no los guarda, no avisa a SID; devuelve `omitidos_por_tipo`). Las inspecciones que ya estaban sin OT se ocultan de `v_sid_turnos` y no cuentan en el cupo (`_sid_origen_visible(origen, ot)`); no se borran ni se cancelan; las que ya tienen OT siguen. Los pedidos de actas (liberado, asignada a mantenimiento) son del coordinador, así que siguen llegando. El «N.º de inspección del día» (091) ya no aparece mientras las inspecciones estén fuera. Para volver a recibirlas: `update sid_config set origenes = array['COORDINADOR','INSPECCION_REPROBADA'] where id = 1;`
- **Pedidos de SID para actas (091):** decisión del dueño: son actas los turnos de SID con motivo **«Conductor … liberado …»** (`para_acta = 'liberado'`: solo actas, **no** salen en el tablero del taller, que avisa cuántas hay) y **«Unidad asignada a MANTENIMIENTO / TALLER PARADO desde Control de Flota»** (`para_acta = 'mantenimiento'`: salen en Actas **y** en el taller con la marca ACTA). Lo decide `_sid_tipo_acta(motivo)`. Se ven arriba de *Camiones* con «!» rojo que parpadea hasta atenderlas. Se dan por **atendidas solas** cuando hay un acta (recepción primero, o entrega) de esa unidad desde 2 horas antes del pedido (`v_sid_turnos.acta_resuelta`, `acta_numero`); o el controlista las marca con nota (`sid_acta_resolver(id, nota)`, guarda `acta_resuelta_en/por` y `acta_nota`). No se avisa nada a SID por esto. Se muestran las pendientes de los últimos 30 días y las atendidas de los últimos 7.
- **Pedidos de «acta» (096):** los turnos del coordinador cuyo motivo dice **«acta»** (ej. «acta», «ACTA», «ACTA DE ENTREGA»; palabra completa, no dentro de otra como «compactación») dan `para_acta = 'acta'` y se tratan como los de chofer liberado: **solo en Actas** (camioncito naranja, «Pedido de acta»), no en el tablero del taller. Se atienden igual: solos al hacer un acta de la unidad, o con nota.
- **Descuentos a choferes:** los resuelve el supervisor o el maestro (descontado o justificado); Excel y PDF para nómina.
- **Fotos dentro del acta (059):** en el paso 3 (llantas) y el paso 4 (daños y unidad) el controlista toma fotos (hasta 15 por acta, comprimidas). Se guardan con el borrador en el equipo (sirve sin señal) y viajan en la cola sin conexión con el acta; apenas `registrar_acta_completa` devuelve el número, se suben una por una (`archivos`, tabla `actas_entrega` / `actas_recepcion`, categoría `llantas` o `unidad`, carpeta = número del acta). Las que no suben quedan en la cola y se reintentan; la pantalla avisa “Faltan N foto(s) por subir”. Después de guardar se pueden agregar más desde la ficha del acta, como antes.
- **Alertas de actas faltantes (059):** `alertas_actas_actuales()` calcula, **solo para flota propia** (los rentados no llevan actas de chofer), cinco casos: (1) **cambio de chofer sin acta de entrega**: el chofer asignado cambió (`vehiculos.conductor_cambio_en`, lo pone el trigger `t2_vehiculo_cambio_chofer`; las unidades que ya existían quedan sin fecha y solo avisan de cambios desde 059) y la última acta no es una entrega a ese chofer; (2) **sin chofer y sin recepción**: se quitó el chofer y la última acta sigue siendo una entrega; (3) **ingreso al taller sin recepción**: OT de los últimos `dias_historia_ot` días sin acta de recepción entre 2 días antes de la apertura y el cierre; (4) **salida sin entrega**: OT cerrada sin acta de entrega después; (5) **muchos días sin acta**: unidad con chofer cuya última acta tiene más de `dias_sin_acta` días (o ninguna). En los casos 1–4 se espera `horas_gracia` (24 h) antes de avisar. Plazos en `parametros_actas` (solo el maestro, `guardar_parametros_actas`, botón *Plazos*). `revisar_alertas_actas()` corre al final de cada sincronización de flota (cada 10 min, enganchada dentro de `sincronizar_flota`) y con el botón *Revisar ahora*: abre las nuevas en `actas_alertas` (una abierta por tipo + unidad + referencia), cierra solas las que ya no aplican (`resuelta_en`; no se borran) y manda **un aviso por tipo** a controlistas, supervisores y maestro (campanita, enlace `/actas/alertas`; a quien tocó *Revisar ahora* no se le avisa). Pantalla **Actas → Alertas**: contadores por tipo, lista con botón *Hacer acta* (abre el acta con la unidad y el chofer elegidos: `?unidad=…&chofer=…`) y la tabla de la **última acta de cada unidad** (`v_actas_por_unidad`) con días.

---

## 10. Flota, parados, cuadrilla y tablero del día

**Arreglo 116 (el aceite salía en $299.000):**
- **Causa:** la ficha técnica pide los líquidos en **litros**; la vista `v_ficha_tecnica` rellenaba *cantidad en unidad del kardex* con esos litros cuando no se había llenado. Si el kardex lleva el aceite en galones o tanques, cada litro se contaba como un galón o un tanque.
- **Ahora:** la vista dice si la cantidad del kardex se llenó (`cantidad_articulo_llena`). Si no, el plan convierte por el **nombre del artículo**: TANQUE/CANECA/55 GAL → ÷ 208,2; BALDE/CUBETA/5 GAL → ÷ 18,93; GALÓN/GL → ÷ 3,785; CUARTO/QT → ÷ 0,946; LITRO/LT → igual. Si el nombre no lo dice, se toma 1 a 1 y la línea avisa «No sé en qué unidad…».
- **Precio:** primero el **costo del kardex** (misma unidad que las cantidades); la última cotización solo si no hay costo (la cotización puede ser por otra presentación).
- **Control:** una línea que pide más de **3 veces** lo que sale por mes se marca en rojo («Revise»).
- **Muy vencidos:** un cambio atrasado más de un intervalo completo (km: faltan < −intervalo; tiempo: más de un periodo) no se cuenta en el plan y sale en un aviso: casi siempre falta registrar el último cambio.
- **Sistemas que entran:** los componentes de la ficha ligados a un sistema de la cuadrilla: *aceite de motor* (aceite, filtros de aceite, combustible, aire y separador) y *caja y corona* (aceite de caja y de diferencial). Hidráulico, refrigerante y filtro secante no tienen sistema todavía; baterías y arranques quedan fuera (decisión del dueño, 112).

### 10.1 Estados de la unidad

| Estado | Significa | Cómo llega |
|---|---|---|
| Activo | Con chofer, operando | Al asignar chofer (acta de entrega) |
| **Disponible para asignación** | Revisada por la cuadrilla, sin chofer | Revisión de cuadrilla “Lista” o “Con observaciones”, o al salir de parados sin chofer |
| Parado | En la tabla de parados | Al registrarla parada, revisión “No apta”, o **revisada y sin chofer pasados 4 días** (079) |
| En venta / En trámite | Fuera de operación | Maestros → Vehículos |
| **Inhabilitado** (114) | No se usa por ahora, pero sigue en la flota | Maestros → Vehículos |
| **Dado de baja** (114) | Salió de la flota para siempre (chatarra, siniestro…) | Maestros → Vehículos |
| **Vendido** (114) | Ya se vendió (distinto de *En venta*, que todavía es nuestro) | Maestros → Vehículos |

**Regla de los tres estados nuevos (114):** solo una persona los pone o los quita (Maestros → Vehículos → Estado). Las funciones automáticas (abrir o liberar parados, cuadrilla, asignar chofer) ya no cambian el estado de una unidad inhabilitada, dada de baja o vendida (trigger `t1_vehiculo_estado_fijo`). Ninguna de las tres entra al pronóstico de cambios ni al plan de compra (solo cuentan las activas). Dadas de baja y vendidas no salen en el buscador de unidades para OT nuevas ni en *Todos* de la matriz del Registro de componentes (tienen su filtro propio); la inhabilitada sí sale, para poder repararla. El historial de estados queda guardado.

### 10.2 Tabla de parados

```
Días parado  = hoy (o fecha de salida) − fecha de parada
Atraso       = días parado − días estándar del tipo de daño   (rojo si > 0, amarillo si está por cumplirse)
Lucro cesante = días parado × lucro por día (de la unidad o el parámetro lucro_cesante_dia = 13,87)
```
- Tipos de daño con días estándar (Maestros → Tipos de parada): MISCELÁNEA 5, CATASTRÓFICO 15, SINIESTRO 50, TALLER EXTERNO 15.
- Cada cambio de pronóstico y cada novedad quedan en el **seguimiento**. Los repuestos pendientes de compras de la OT aparecen solos.
- Secciones: paradas, **proyecto de lucro cesante**, entran hoy y salen hoy. Excel con el formato anterior.
- Al liberar: la unidad queda **activa** (si tiene chofer) o **disponible**.
- **Origen** del parado: `manual`, `cuadrilla` (revisión no apta), `ot` o `sin_chofer` (079: la regla de los días sin chofer, tipo MISCELÁNEA, categoría «SIN CHOFER»). Las `sin_chofer` salen solas: cuando la cuadrilla las revisa otra vez con resultado lista u observaciones (quedan *disponibles*) o cuando les asignan chofer (quedan *activas*).
- **Pantalla (063):** barras de *paradas por tipo de daño* (en rojo las que tienen atraso; tocar una filtra la tabla), tabla ordenada por **más atraso primero** (también por días, lucro o fecha), barra de días contra el estándar y atraso resaltado.
- **Reporte para gerencia (imagen PNG, 063):** botón *Reporte para gerencia*. Se dibuja en el navegador (no guarda nada en la base) con las unidades paradas en ese momento: indicadores (paradas y cuántas sin pronóstico, con atraso y %, días promedio y máximo, lucro cesante acumulado, entran/salen hoy), barras por tipo de daño y por responsable, y la tabla ordenada por atraso (semáforo, unidad, tipo y categoría, desde, días de estándar, atraso, salida prevista o POR DEFINIR, responsable, situación y repuestos, lucro). Botones *Descargar imagen*, *Copiar imagen* y, en el celular, *Compartir* (WhatsApp). Archivo `parados_AAAA-MM-DD.png`, 3000 px de ancho.

### 10.3 Cuadrilla

```
Por atacar (sin chofer y no paradas) → el supervisor arma el recorrido → el controlista revisa en sitio
   (accesorios, llantas, daños, resultado) → Lista = Disponible │ No apta = entra a parados
   → listado de listas para asignación (PDF / WhatsApp) → acta de entrega → Activa
```

**Tablero de camiones (079).** Es la primera pestaña de Cuadrilla (*Camiones*). Cada unidad propia (sin montacargas, sin las que están en venta o trámite) es un camioncito con su número, pintado así (vista `v_tablero_cuadrilla`, columna `color`, se evalúa en este orden):

| Color | Significa | Regla |
|---|---|---|
| 🟥 Rojo | Parada | estado `parado` o con parado abierto. Con «!» naranja si es `sin_chofer` (hay que revisarla otra vez); con «OT» si además tiene OT abierta |
| 🟦 Azul | En taller | tiene OT abierta (no entregada) |
| 🟩 Verde | Trabajando | tiene chofer asignado |
| ⬜ Blanco | Lista, espera chofer | sin chofer y **revisión vigente**: la última revisión es *lista* u *observaciones*, tiene como máximo `cuadrilla_dias_sin_chofer` días (4) y no hubo cambio de chofer después (`vehiculos.conductor_cambio_en`). Debajo dice cuántos días le quedan |
| 🟧 Naranja | Por revisar | sin chofer y sin revisión vigente (nunca revisada, revisión vieja, no apta anulada o cambió de chofer después) |

Arriba, contadores por color que filtran al tocarlos; búsqueda por número o placa; el supervisor tiene *Armar recorrido con las N por revisar* (naranjas + rojas `sin_chofer`). Al tocar un camión sale su ficha con **qué hacer** en una frase, chofer y teléfono, última revisión, parada, OT y *Revisar ahora* / *Ver ficha* / *Ver OT*.

**Unidades que no son de la empresa (080).** Algunas llegan del sistema de flota como propias sin serlo (o son de prueba). Se marcan `vehiculos.fuera_cuadrilla` con motivo, fecha y usuario (función `marcar_fuera_cuadrilla`, solo supervisor/gerente; desde la ficha del camión). No salen en el tablero, ni en *Por atacar*, ni les aplica la regla de los días; si estaban paradas por falta de chofer, ese parado se **anula con motivo** y quedan disponibles. Lista abajo del tablero (*Unidades que no son de la empresa*, vista `v_fuera_cuadrilla`) con *Volver a poner*. El script 080 marcó las 30 que indicó el dueño: DP214, DP223, DP236, DP239, DP245, DP248, DP267, DP463, DP480, DP497, DP501, DP565, DP570, DP810, DP875, DP965, DP1503 a DP1512, DP1514, DP1515, DP1516 y DPPRUEBA. La sincronización con el sistema de flota no cambia esta marca.

**Regla de los días sin chofer (079).** Función `cuadrilla_aplicar_regla_dias()`: toda unidad propia (no montacargas), sin chofer, activa o disponible, cuya última revisión fue *lista* u *observaciones* hace **más de** `cuadrilla_dias_sin_chofer` días calendario (hora de Ecuador; revisada el lunes con 4 días → entra el sábado), sin cambio de chofer, sin OT abierta ni entregada después de la revisión y sin otro parado desde la revisión, entra a parados: tipo **MISCELÁNEA**, categoría **SIN CHOFER**, origen `sin_chofer`, con seguimiento automático. La corre el reloj de 5 minutos (`/api/sid`) y también cada vez que alguien abre el tablero. Vuelve a ser objetivo de la cuadrilla (aparece en *Por atacar* como *PARADA SIN CHOFER*). Si se libera a mano sin revisarla, queda naranja y no vuelve a entrar sola hasta una nueva revisión. Parámetro en 0 = regla apagada.

**Bitácora del día (091).** Pestaña *Bitácora del día* de Cuadrilla: `cuadrilla_bitacora(fecha)` (solo quien ve parados: jefes y controlistas) junta, para un día de Ecuador, (1) cada **revisión** de la cuadrilla no anulada: hora, unidad, resultado (lista / con observaciones / no apta), estado de la unidad justo después, detalle (observación, lugar, daños) y **usuario** que la hizo; y (2) cada **cambio de estado** de la unidad (`historial_estados_vehiculo`): estado anterior → nuevo y usuario (*Sistema* si fue automático, por ejemplo la sincronización con flota o la regla de días). Arriba, un recuadro por usuario con sus revisiones, cambios y unidades (filtra al tocarlo); filtros Todo / Revisiones / Cambios de estado; Excel.

### 10.4 Tablero de atención del día

Se arma solo con las OT abiertas y las entregadas ese día:
- **Programa:** preventivo = PROGRAMADO; unidad en parados = UNIDAD PARADA; lo demás = FUERA DE PROGRAMA (el supervisor lo puede cambiar).
- **Turno:** ingreso de 06:00 a 19:59 = día ☀; el resto = noche 🌙.
- **Locación**, **prioridad de flota propia** y **observación**: los cambia el supervisor en el mismo tablero (listas en Maestros → Listas).
- **Llamados a taller:** 1er, 2do llamado…; al abrir la OT de esa unidad el llamado se cierra solo.
- Se actualiza cada minuto y tiene pantalla completa para el televisor.
- **Vista con camioncitos (130):** por defecto cada unidad se ve como el camioncito de la cuadrilla (color por estado en taller: azul en atención, verde operativo, rojo parado, blanco en viaje) y a su lado la tarjeta con OT, descripción de trabajos, técnicos, estado en taller, barra de avance (trabajos terminados / total), estado de la OT, locación, salida o compromiso, prioridad de flota y observación; borde naranja = rescate, violeta = rentado. Botón *Camioncitos / Tabla* (se recuerda en el equipo, `localStorage tablero_dia_vista`). Las ediciones del supervisor siguen en la vista Tabla. Sin cambios en la base.

### 10.5 Ficha del vehículo

Datos (marca, modelo, año, tonelaje, bines, chofer, centro de costo), OT con su costo, paradas, revisiones, actas, historial de estados y costo de 12 meses.

### 10.6 Ficha técnica de mantenimiento (aceite y filtros)

- Se llena **por marca + modelo** (Flota → Fichas técnicas) y la **heredan** todos los carros con esa marca y modelo escritos igual. Si un carro es distinto, en su ficha → **Distinto en este carro** (solo lo marcado; lo demás sigue al modelo). Cantidad **0** = no lleva.
- Componentes (Maestros → Componentes de ficha técnica): aceite de motor, de caja, de diferencial, hidráulico, refrigerante; filtros de aceite, combustible primario/secundario, aire primario/secundario, separador de agua y secante. Cada uno dice **con qué mantenimiento se cambia** (cambio de aceite, caja y corona…), y así el análisis de compras sabe qué piden los mantenimientos próximos.
- Cada línea: cantidad (litros o unidades), especificación (15W40, referencia), **artículo del kardex** y **cantidad en la unidad del kardex** (si el aceite se maneja en galones o canecas: 18 L = 4,75 gal).
- **Vista «Por carro» (081):** Fichas técnicas tiene dos vistas: *Por carro* y *Por marca y modelo*. Abre en *Por carro* cuando la flota no tiene marca ni modelo (SID no los manda), si no en *Por marca y modelo*. *Por carro* lee `v_ficha_tecnica` (lo del modelo + lo propio del carro) y muestra una fila por carro: aceite de motor (L), filtro de aceite, combustible 1 y 2, separador, aire exterior e interior, caja y corona; búsqueda por carro, placa o filtro; contador de carros llenados *desde el kardex* (especificación con «Del kardex»). El código abre la ficha del carro para corregir.
- **Marcas y modelos (082):** salen del Excel *Placas y vehículos actualizados* (256 unidades), con una sola forma de escribir: CHEVROLET FRR, FRR1121 y FRR 1121 → **FRR 1121**; JAC HFC1060KN AC/STD → **HFC1060KN**; KIA K3000 4X2 → **K3000**; MITSUBISHI FK6 → **FK61F**; CANTER FE84/FE85 según el modelo completo; y FOTON AUMARK se separa en sus 5 camiones porque llevan aceite y filtros distintos: **AUMARK BJ4259** (cabezal 11,8), **AUMARK C BJ1129**, **AUMARK S BJ1128**, **AUMARK S BJ1088** y **AUMARK TX BJ1049**. Quedan 19 modelos. SID no manda marca ni modelo y la sincronización no borra lo que ya tiene la unidad.
- **Ficha por modelo desde el kardex (082):** por cada modelo y componente, el artículo que usan más carros de ese modelo (de las líneas del 081) y la cantidad más común; la línea dice «Del kardex: lo usan N de M carro(s) del modelo». No pisa fichas de modelo llenadas a mano. En cada carro, las líneas del kardex iguales a su modelo se **anulan con motivo** «Igual a la ficha del modelo (082): la hereda»; las distintas quedan como excepción del carro.
- **Plantilla de Excel:** trae una fila por cada modelo de la flota y componente, con lo guardado. Las filas con error se reportan con su número y no detienen las demás.

---

### 10.7 Sincronización con el sistema de flota de la empresa (041)

- **De dónde:** la API del sistema de flota (`…/taller/api/v1/flota/unidades/`). Las "plataformas" son todas las unidades.
- **Cómo:** una tarea automática de GitHub (*Sincronizar flota*) la lee **cada hora de 06:00 a 22:00** y llama a `sincronizar_flota()` en la base. Se puede correr a mano (Actions → Sincronizar flota → Run workflow) y el maestro puede cargar el archivo de la API desde Flota.
- **Quién manda:** el sistema de flota manda en **código, placa, datos del vehículo, kilometraje y chofer asignado** (con su celular y WhatsApp). El taller manda en el **estado** (en taller, parada). El **estado de flota** de ellos (CHOFER LIBRE, EN CAMARONERA, TALLER PARADO…), sus observaciones y el **turno de hoy** se guardan como información y se ven en la lista y en la ficha.
- **Reglas:** la unidad se busca por id externo, código o placa; si no existe se crea. Los datos vacíos de la API no borran los del taller. **El km solo sube.** El chofer se busca por cédula; si no existe se crea (apellidos = dos primeras palabras). Si la API dice que no tiene chofer, se quita la asignación. **Nada se borra:** las unidades que dejan de venir se listan como "ya no vienen".
- **El acta manda sobre el chofer (103):** la unidad guarda en `conductor_flota_id` el último chofer que trajo el sistema de flota. La sincronización cambia el chofer de la unidad **solo si flota trae un chofer distinto** al de la vez anterior; si trae el mismo, respeta lo que hizo el acta de entrega o de recepción en el taller.
- **Bitácora de auditoría de carros y choferes (123):** guarda solo los datos que cambiaron; la primera fila de cada día de cada carro/chofer de antes del 123 quedó como foto completa.
- **Ver la bitácora (123b):** Maestros → Exportación y bitácora. Columna «Qué cambió» (antes tachado → después; para la foto del día usa solo las claves del «antes»; ignora id, creado/actualizado y sincronizado_en; los id de chofer y usuario salen con su nombre). Buscador por código, placa, cédula o nombre (hasta 500 cambios) y filtro de fechas. Resultado del 123 en producción: la base bajó de 656 MB a 265 MB.
- **Bitácora:** `flota_sincronizaciones` (unidades, nuevas, km actualizados, choferes nuevos, cambios de chofer, las que ya no vienen).
- **Desde la PC de la oficina (056):** el servidor de flota no deja entrar a GitHub (conexión *timed out* desde EE.UU.; desde Ecuador sí abre). Por eso la sincronización la hace una **PC de la oficina** con el programa de la carpeta `pc_sincronizar_flota/` (INSTALAR.bat): una tarea programada de Windows corre **cada 10 minutos de 06:00 a 23:00** (057; antes cada hora) y al prender la PC si estuvo apagada, lee la API y la manda por POST a **`/api/flota`** (Cloudflare) con su clave en el encabezado `X-Clave-Flota`. Cloudflare llama `sincronizar_flota_pc(p, clave)` con la clave de servicio; la clave se valida cifrada (bcrypt) en `flota_claves_pc` y la bitácora queda con origen **pc** (“PC de la oficina”). La clave la genera el maestro en Flota → Sistema de flota → *Generar clave para la PC* (se muestra una vez; generar otra desactiva la anterior, no se borra). En la PC los datos se guardan cifrados para el usuario de Windows (DPAPI) y cada envío queda en `registro.txt` (VER_REGISTRO.bat; guarda las últimas 2000 líneas). Una PC con una versión anterior se pone al día con **ACTUALIZAR.bat** (no pide datos ni clave). **Sincronizar ahora (058):** el botón en Flota → Sistema de flota (cualquier usuario con sesión) llama `pedir_sincronizacion_flota()`, que deja un pedido en `flota_pedidos_sincronizar` (uno solo aunque se toque varias veces; vence a los 15 min). La tarea de Windows se abre **cada minuto**: si pasaron 10 minutos desde el último intento (`ultimo_intento.txt`) sincroniza; si no, hace un GET liviano a `/api/flota` con su clave → `consulta_flota_pc(clave)` (anota `flota_claves_pc.ultima_consulta`) y, si hay pedido, sincroniza en ese momento (en el registro: “pedido desde el sistema”). Al sincronizar, `sincronizar_flota_pc` marca los pedidos como atendidos (no se borran). La pantalla espera hasta 2,5 min y avisa “Flota sincronizada” o “La PC no respondió”; también muestra si la PC está conectada (señal en los últimos 3 min). Las consultas de cada minuto no tocan el servidor de flota. **Bitácora sin relleno (057):** `tg_auditoria` ya no registra modificaciones en las que solo cambian `sincronizado_en`, `actualizado_en` o `actualizado_por`; así repetir el envío cada 10 minutos no guarda copias de las unidades sin cambios (cada envío sí queda en `flota_sincronizaciones`). La tarea de GitHub queda como alternativa si sistemas abre el acceso.
- **Por internet, sin la PC (074):** la API de unidades pasó a la dirección https de SID (`SID_URL` + `/taller/api/v1/flota/unidades/`) y responde desde internet. La misma función de Cloudflare **`/api/sid`** la trae: `flota_nube_debe(forzar)` dice si toca (cada 5 min de 06:00 a 22:59 hora de Ecuador desde 075 —espera mínima de 4 min—; antes cada 10, o si hay un pedido de *Sincronizar ahora*, nunca dos veces en 30 s) y `sincronizar_flota_nube(p)` llama `sincronizar_flota(p, 'automatica')` y marca los pedidos atendidos. Los errores quedan en `flota_nube` y se ven en el recuadro (*Error al traer por internet*). `estado_sincronizacion_pc()` agrega `nube_ultimo_ok` y `nube_ultimo_error`: si trajo en los últimos 30 min, la pantalla dice **Por internet (sin PC)** y ya no muestra la alerta de la PC. La llaman la tarea de GitHub *Conexion con SID* (cada 5 min desde 075), la pestaña Solicitudes de SID (cada minuto) y el botón *Sincronizar ahora*. Funciona aunque SID (turnos) esté desconectado. La PC de la oficina puede retirarse; si sigue prendida, no estorba (las dos usan el mismo proceso y nada se duplica).
- **Seguridad:** la API hoy no pide clave y entrega cédulas y celulares. Se recomendó a sistemas ponerle un token; cuando exista, se guarda como secreto `FLOTA_API_TOKEN` en GitHub y la tarea lo usa sola.

### 10.8 Solicitudes de flota desde SID (073)

- **Qué es:** SID (sistema de flota de la empresa) crea **turnos de mantenimiento** cuando un chofer **reprueba la inspección visual** (con sus fallas, puntaje, km, niveles y fotos) o cuando el **coordinador** manda una unidad a mantenimiento. El taller los recibe y le contesta a SID por la API de integración (`/taller/api/v1/integracion/…`, manual del programador de flota).
- **Decisiones del dueño:** la OT se abre **al llegar el carro** (primero se programa la fecha y hora y SID avisa al chofer; después *Llegó: abrir OT*). Entran solo los turnos **creados desde el día en que se conectó** (no los pendientes viejos).
- **Estados en el taller** (`sid_turnos.estado`): **nuevo** → **programado** (con fecha y hora) o **rechazado** (con motivo obligatorio) → **en_ot** (ligado a una OT) → **cerrado** (OT entregada). **cancelado** si SID lo cancela o rechaza antes de abrir la OT. Nada se borra.
- **Qué se le avisa a SID** (cola `sid_eventos`, en orden por turno; los errores se reintentan con espera creciente hasta 8 veces y luego se avisa al maestro):
  - al recibir el turno: *vincular* (id del taller);
  - Programar: *aprobar* con `hora_llegada_programada`, observación y responsable;
  - Rechazar: *rechazar* con motivo;
  - al abrir la OT o agregar a una OT abierta: *aprobar* (si no estaba programado, con la hora de ese momento), *vincular* con el número de OT e *iniciar* con la fase según el estado de la OT;
  - cada cambio de estado de la OT: *fase* (recepción → EN_RECEPCION, diagnóstico → EN_DIAGNOSTICO, cotizando → OTRA “Cotizando”, esperando repuestos → ESPERANDO_REPUESTOS, en reparación → EN_REPARACION, control de calidad → CONTROL_CALIDAD, listo → LISTO_ENTREGA);
  - OT entregada: *finalizar* con tipo (PREVENTIVO si la OT es preventiva, si no CORRECTIVO) y la lista de lo que pidió el chofer con su resultado → turno **cerrado**;
  - OT anulada: *fase* OTRA “OT anulada, por reprogramar” y el turno vuelve a **programado**.
- **Tablero de turnos (090):** la pestaña abre en **Tablero**: cada unidad (agrupando sus solicitudes) es un camioncito con código, chofer, primera falla y prioridad. Se arrastra (eventos de puntero: mouse y dedo) a la **columna de la hora** del día elegido → `sid_programar(ids, día + hora:00 Ecuador, turno)`; el turno es *noche* si la hora es ≥ `hora_inicio_turno_noche` (19) o < 6, si no *día* (cupos del 076). No se puede soltar en una hora que ya pasó. Zona **Reagendar a otro día**: abre la ventana de programar con fecha; zona **Rechazar**: pide motivo (`sid_rechazar`). Un turno programado que cambia de **día** suma `reagendado_veces`, guarda `reagendado_en` y `hora_anterior` (trigger `t3_sid_reagendar`); cambiar la hora el mismo día no cuenta. Las zonas muestran los reagendados y rechazados de los últimos 7 días (`v_sid_turnos.cambiado_en`). Línea roja = hora real (se actualiza cada 30 s). Colores: rojo/amarillo/blanco = nueva por prioridad, azul = programada, violeta = programada que pasó 30 min sin llegar, verde = en OT, gris = rechazada. La lista anterior sigue en *Por atender*.
- **Sin gestión y orden de inspección (091):** en el tablero y en la lista, los turnos en estado **nuevo** (el taller no los programó ni rechazó) llevan un **«!» rojo que parpadea** (clase `parpadeo`; sin animación si el equipo pide menos movimiento). Cada solicitud por **inspección visual reprobada** lleva su **orden del día** (`v_sid_turnos.orden_inspeccion`: 1.º, 2.º… por `fecha_solicitud` dentro del día de Ecuador), para saber qué chofer o carro llenó primero; en el camión se muestra el menor del grupo.
- **WhatsApp al chofer (090):** después de programar se abre el mensaje de siempre; si el turno ya tenía hora y se cambió (reagendar o mover la hora), el mensaje dice *«su turno … se cambió del [antes] al [nuevo]»* (`mensajeTurno(ts, antes)`, con la hora que tenía antes de `sid_programar`). Al **rechazar** también se abre WhatsApp con *«el taller no aceptó la solicitud de turno de la unidad … Motivo: …»* (`mensajeRechazo`). WhatsApp no deja enviar solo: el asesor toca *Abrir WhatsApp y enviar*.
- **Fallas → OT:** las `fallas_vehiculo` de la inspección van a *Lo que dice el chofer* (una línea por falla, taller sugerido soldadura si habla de carrocería, compuerta, baranda, plataforma, piso, furgón o chapa; si no, mecánica). Si el turno es del coordinador y no trae fallas, va el motivo. Las fallas del conductor, los accesorios faltantes, el puntaje y las fotos se muestran como información. La unidad se busca por **código** y luego por **placa**; el chofer por **id de SID** (`conductores.externo_id`) y luego por **cédula**. Si la unidad no existe en el taller, la solicitud sale marcada y no se puede abrir OT hasta sincronizar la flota.
- **Quién:** ven la pestaña todos los que ven Flota; programan, rechazan y abren OT quienes tienen `operar_ot` (supervisor/asesor y maestro); el maestro conecta o desconecta (`sid_activar`) y reintenta o descarta avisos fallidos.
- **Cómo se conecta:** no usa la PC de la oficina. La función de Cloudflare **`/api/sid`** (a) manda la cola de avisos y (b) consulta `GET /turnos/?updated_since=…` (paginado de 200) como máximo cada 40 s (`sid_debe_sincronizar`), y guarda con `sid_recibir_turnos`. La llaman: la pantalla al abrir y cada minuto, la OT después de cada cambio de estado, y la tarea de GitHub **Conexion con SID** cada 5 minutos (075; GitHub puede atrasarse unos minutos en horas de mucho uso) (encabezado `X-Clave-Cron`). Variables: `SID_URL`, `SID_API_KEY` (opcional, va como `Authorization: Bearer`) y `SID_CRON_CLAVE`.
- **Horas:** SID manda las fechas sin zona; se leen como hora de Ecuador (`_sid_fecha`).
- **Cupo por día y turno nocturno (076):** capacidad del taller = parámetro `cupo_turnos_dia` (25) por fecha; turno nocturno = `cupo_turnos_noche` (0 = no hay). Cuenta **unidades** (no solicitudes) programadas, en OT o cerradas con `hora_programada` en esa fecha y turno (`_sid_cupo_usado`). `sid_programar(ids, hora, obs, turno)` no deja pasar del cupo y dice el siguiente día con cupo (hasta 30 días) o que use el turno nocturno; reprogramar la misma unidad el mismo día no ocupa otro cupo. `sid_cupos(desde, días)` da los cupos para la pantalla (14 días). A SID se le manda “Turno nocturno” en la observación.
- **WhatsApp al chofer (076):** decisión del dueño: botón que abre el WhatsApp del asesor con el mensaje escrito (gratis; sin API de Meta). Al programar: fecha, hora, turno y lo que se revisará. Al terminar (OT *lista para entregar* o *entregada*): lo que reportó con su resultado y los trabajos terminados. El celular sale del chofer de la OT (`telefono_wa` o `telefono`) o del que mandó SID.

## 11. Personal, horas extras y nómina

### 11.1 Asistencia y saldos

- **Turnos** con marca ☀ DÍA (diurno y sábados) o 🌙 NOCHE (nocturno y domingos): noche = cruza la medianoche o es solo de domingo.
- **Asistencia del día:** todos empiezan presentes; se marca lo distinto (falta, atraso con horas de descuento, permiso…). Feriado trabajado = +1 día libre.
- **Vacaciones:** saldo de arranque + 15 días por año − tomadas. **Días libres:** feriados trabajados − tomados.
- **Calendario:** alerta si faltan más de 2 técnicos del mismo taller.
- **Personal de apoyo (042):** en asistencia, vacaciones, libres, novedades y horas extras aparece **todo el personal**, no solo los técnicos: compras, bodega, controlistas, ventas, supervisión, gerencia (todos los usuarios activos menos proveedores; los técnicos y líderes siguen saliendo de Maestros → Técnicos). Al crear o activar un usuario se le crea solo su ficha de personal (`tecnicos.tipo_personal = 'administrativo'`, código A01, A02…, cargo según el rol). **No cuentan** para producción, indicador de tiempo estándar ni nómina del taller.
- **Filtro por grupo:** arriba de la asistencia y al elegir la persona en ausencias, novedades y horas extras: Técnicos de mecánica / soldadura / fricción, Líderes de taller, Compras, Bodega, Controlistas, Ventas, Supervisión, Gerencia (ej. *Bodega* muestra solo a los de bodega).

### 11.1b Personitas y estado de los técnicos (102)

- **Personitas:** en vez de listados largos, cada persona es una figura con su **foto** (o una silueta con sus iniciales) y un **anillo de color**. Se usa en: Estado de técnicos, Producción por técnico (Tableros), Asistencia del día, Saldos y Horas y utilización. En cada pantalla hay **Ver como tabla** para la lista de siempre.
- **Estado de técnicos** (`/tecnicos`, vista `v_estado_tecnicos`): solo técnicos activos (no administrativos). Lo ven los jefes, quien opera la OT (supervisor, líderes, jefe de montacargas), gestión de personal y bodega. El técnico no.
  - **Ausente (gris):** asistencia de hoy distinta de presente/atraso, o una ausencia aprobada que cubre hoy.
  - **Trabajando (naranja):** tiene algún trabajo *en proceso* en una OT abierta (no anulada, no entregada).
  - **Asignado (azul):** solo tiene trabajos *pendientes*.
  - **Disponible (verde):** vino y no tiene trabajos abiertos.
  - Los trabajos con **día programado** (100) posterior a hoy no cuentan hasta ese día.
  - Al tocar la personita: la OT, la unidad (código y placa), el estado de la OT y cada trabajo con sus horas; botón *Abrir OT*. Se actualiza cada minuto.
- **Semáforo de producción:** utilización del período ≥ `semaforo_utilizacion_verde` (85) → verde; ≥ `semaforo_utilizacion_amarillo` (70) → amarillo; menos → rojo; sin horas presentes → gris. Mismo cálculo de 11.2.
- **Foto de perfil:** se guarda como las demás fotos (tabla `archivos`, `tabla_origen = tecnicos`, `categoria = perfil`); vale la más reciente. La suben el supervisor, maestro, gerente o gestión de personal desde Estado de técnicos, y el técnico desde su Perfil.
- **Autocompletar (punto 15):** al elegir técnico (despacho de bodega y de soldadura, devolución, caja chica, piezas entre unidades, rescates, fricción, detalle de producción), persona (ausencias, novedades, horas extras), OT (caja chica, soldadura) y proveedor sugerido (terceros en la OT) se escribe y se elige la sugerencia. Busca sin tildes y por varias palabras. Vehículos, choferes, proveedores y artículos ya tenían su buscador. La receta preventiva conserva su lista corta por tarea.

### 11.1c Recursos humanos: choferes nuevos (103)

- **Para qué:** reemplazar el Excel de la encargada de contratación con un proceso ordenado, con agenda y unidades separadas para los nuevos ingresos.
- **Quién:** rol `rrhh` (y el permiso extra *Recursos humanos*; gerente y maestro también). Al ingresar se abre `/rrhh`; solo ve Choferes nuevos, Actas (consulta), Mensajes y Manual.
- **Tabla `choferes_nuevos`** (número `CN-AAAA-00001`): datos del postulante, cómo llegó (referido, redes, bolsa de empleo, hoja de vida, reingreso, otro), licencia, años de experiencia, fechas y resultados de entrevista y prueba de manejo, documentos (casillas según la lista `documento_chofer_nuevo` de Maestros → Listas), fecha de inducción y si la recibió, fecha de ingreso, unidad separada, ficha de chofer (`conductores`), unidad asignada y acta de entrega. Solo se escribe por funciones; nada se borra (se anula con motivo).
- **Etapas:** Postulante → Entrevista → Prueba de manejo → Documentos → Inducción → **Listo para ingresar** → **Asignado** (lo pone solo el acta de entrega) / **Descartado** (con motivo; se puede volver a postulante).
  - Pasar a *Listo* exige: entrevista aprobada, prueba de manejo aprobada, inducción recibida, todos los documentos activos marcados y licencia no vencida. Si falta algo, el sistema dice qué (`_chofer_nuevo_faltantes`).
  - «Pasar a…» guarda primero lo escrito en la ficha.
- **Unidad separada:** solo camiones **propios**, activos, **sin chofer** y que no sean montacargas (`v_unidades_para_nuevos`); una unidad se separa para un solo chofer nuevo. Al descartar o anular se libera. Si el controlista entrega esa unidad a otra persona, la separación se libera sola y queda una nota en el chofer nuevo.
- **Ficha de chofer:** «Crear ficha de chofer» crea (o enlaza por cédula) el registro en `conductores`, para que el controlista lo encuentre en el acta de entrega.
- **Acta de entrega → Asignado:** trigger `t6_chofer_nuevo` en `actas_entrega` (busca por ficha de chofer o cédula): etapa *Asignado*, unidad y acta, y fecha de ingreso (si no la tenía, la del acta).
- **Agenda:** entrevistas, pruebas e inducciones sin resultado, ingresos previstos, seguimiento a los 30 días del ingreso, fin del período de prueba (`dias_periodo_prueba_chofer`, 90 días por defecto) y licencias que vencen en menos de 30 días. Se agrupa en Atrasado (pasó la fecha sin resultado), Hoy, Próximos 7 días y Más adelante.
- **Pantalla:** pestañas *Proceso* (personitas por etapa; el número son los días en la etapa), *Agenda*, *Registro* (tabla y Excel) y *Unidades para nuevos* (camioncitos: blanco libre, azul separado).
- **Proceso recomendado para RRHH:** (1) registrar a todo postulante el mismo día que llega; (2) agendar la entrevista y la prueba con fecha y hora; (3) revisar la Agenda cada mañana y no dejar nada en *Atrasado*; (4) pedir los documentos de la lista y marcarlos al recibirlos; (5) inducción; (6) separar la unidad y crear la ficha de chofer; (7) avisar al controlista para el acta de entrega; (8) seguimiento a los 30 días y decisión al fin de la prueba.

### 11.2 Indicador de tiempo estándar (utilización)

```
Indicador = (horas estándar de trabajos terminados + imprevistos aprobados) ÷ horas presentes × 100
Período = del 24 al 23 (parámetro periodo_produccion_dia_corte)
```
Ya **no** se llenan hora de inicio y fin de cada trabajo: el indicador sale del tempario.

**Días libres, vacaciones, permisos médicos y faltas no bajan el indicador:** las horas presentes salen de la asistencia y en esos estados (`dia_libre`, `vacaciones`, `licencia_medica`, `falta`, `no_programado`) valen 0. El técnico no tiene horas exigidas ese día, así que el % se calcula solo sobre los días que estuvo. Un **permiso** de unas horas descuenta solo esas horas (`horas_descuento`). (Confirmado con el dueño, dic-2026.)

**Supervisor de reemplazo (133):** cuando un supervisor de taller titular está libre, un técnico lo reemplaza y no hace trabajos de mecánica. En la asistencia se le marca *Supervisor de reemplazo* (botón **SR**; `asistencia.supervisor_reemplazo`). Ese día **cuenta al 100 %**: sus horas estándar del día = sus horas presentes del día, y no se le suman trabajos ni imprevistos de ese día (para no contar dos veces). Solo vale si **un supervisor titular está libre ese día** (`_titular_libre(fecha)`: en la asistencia está `dia_libre`, `vacaciones`, `licencia_medica`, `falta` o `no_programado`, o tiene una ausencia aprobada que no sea permiso por horas). Los titulares se marcan en Maestros → Técnicos → *Supervisor de taller titular* (`tecnicos.supervisor_titular`). Excepción: los días cargados por pedido del dueño con el script privado 133b tienen `reemplazo_autorizado` y cuentan aunque no conste libre el titular. En pantalla: personita **violeta** en la asistencia (solo si el titular está libre; si no, aviso) y barra violeta en Producción por técnico. Lo calculan `utilizacion_personal` y `produccion_tecnico` (función `_dia_reemplazo`). Decisión del dueño (diciembre 2026).

### 11.2b Reingresos (120)

Un carro **reingresa** cuando vuelve con un trabajo del **mismo sistema** (ej. frenos; aunque la pieza sea otra) en una OT abierta hasta **15 días** (`reingreso_dias`) después de terminado el trabajo anterior del mismo carro.

- **No cuentan:** trabajos con origen preventivo y OT de tipo preventivo, siniestro, fabricación o reparación de stock.
- **A quién se carga:** a los técnicos del trabajo anterior (el que falló) y a su taller; no al que lo arregla ahora.
- **Descartar:** supervisor, maestro o gerente, con motivo de 5 letras o más (tabla `ot_reingresos_descartes`, se anula con motivo para volver a contarlo; nada se borra).
- **Indicador:** reingresos del período ÷ trabajos terminados en el período × 100, por técnico y por taller (`reingresos(desde, hasta)`). En la OT nueva sale la franja REINGRESO (`reingresos_ot`).
- El tablero Taller mantiene los **retrabajos** (mismo trabajo exacto en 90 días, `dias_retrabajo`); son indicadores distintos.

### 11.3 Horas extras

- Las sugiere la asistencia (salió 15 min o más después del fin del turno; se cuentan en cuartos de hora).
- Las registra Gestión de personal **al 50 %**; solo el maestro puede ponerlas al 100 %.
- Solo las **validadas** por el maestro entran a la nómina.

### 11.4 Nómina (solo el maestro)

```
Piso: indicador < 100 % → BASE │ ≥ 100 % → PISO 0 │ ≥ 120 % → PISO 1 │ ≥ 150 % → PISO 2   (Maestros → Parámetros)
Variable: PISO 0 = bono 0 │ PISO 1 = bono 0 + bono 1 │ PISO 2 = bono 0 + bono 1 + bono 2 │ BASE = 0
Valor hora = sueldo ÷ 30 ÷ 8      Horas extras = valor hora × (horas 50 % × 1,5 + horas 100 % × 2)
Total = base + variable + horas extras + incentivo nocturno + ajuste
Costo hora hombre = total de la nómina ÷ horas presentes
Valor referencial in-house = horas estándar × costo hora hombre
```
- Esquema por técnico (base, bonos, incentivo, acta de herramientas) en *Esquema de pago*. El **técnico de fricción** tiene sueldo fijo (esquema *sin bono*, se pone solo al darle esa especialidad).
- Se puede marcar un piso a mano o un ajuste, **siempre con motivo**.
- **Cerrar nómina** la deja fija (no se puede con horas extras sin validar). Excel para RRHH con hojas *Variables* y *HE*.
- **Dos partes (136):** la nómina del período tiene la parte **operativa** (técnicos: fichas con tipo de personal «técnico», con indicador y pisos) y la parte **administrativa** (controlistas, bodega, oficina: tipo «administrativo»). La administrativa no tiene indicador ni pisos: *total = sueldo base + horas extras validadas + incentivo fijo + ajuste*. El sueldo de cada administrativo se pone en *Esquema de pago* → tabla Administrativa. El costo de la hora hombre y el valor in-house se calculan **solo con la operativa**.
- **Quién entra (137):** solo las fichas marcadas **En la nómina** (`tecnicos.en_nomina`): el personal del taller, operativo y administrativo. Nadie más, aunque tenga usuario o asistencia. Al instalar el 137 quedan marcados los técnicos activos y el personal administrativo sin marcar. Un técnico nuevo entra marcado y una ficha administrativa nueva (las que el sistema crea sola para cada usuario) entra sin marcar. Se agrega o se quita en *Esquema de pago* (botones *Agregar* / *Quitar*, función `marcar_en_nomina`, solo maestro). Al recalcular, quien ya no está marcado queda *fuera*.
- **Días del período (136):** cada línea guarda días presente (presente, atraso o permiso), atrasos, faltas, días libres, vacaciones y licencias, sacados de la asistencia.
- **Líneas fuera (136):** si una ficha se desactiva, al recalcular el borrador su línea queda *fuera*: no suma, no sale en la pantalla ni en el reporte, pero no se borra. Si la ficha cambia de tipo, su línea pasa a la otra parte.
- **Reporte para RRHH (136):** botón *Reporte para RRHH* → imagen PNG (resumen, parte operativa y parte administrativa) para copiar y pegar en el correo, *Descargar Excel* y *Escribir el correo* (abre el correo con asunto y texto listos; la imagen se pega y el Excel se adjunta a mano). El correo de RRHH sale del parámetro `correo_rrhh`. El Excel trae: Resumen, Variables (operativa), Administrativa, Asistencia resumen, HE, Costo hora hombre, **HE detalle** (cada hora extra validada: fecha, horas, recargo, motivo, OT, quién la validó), **Producción detalle** (cada trabajo terminado: fecha, OT, unidad, taller, trabajo, % y horas del técnico), **Imprevistos** aprobados y **Asistencia diaria** (cada día de cada persona). Función `detalle_nomina_rrhh` (solo maestro).

---

## 12. Ventas de servicios de mantenimiento

### 12.1 Cómo se calcula el precio

```
Precio de lista = costo ÷ (1 − margen objetivo de la línea)          (redondeado hacia arriba a $0,05)
Precio mínimo   = costo ÷ (1 − margen mínimo de la línea)
Descuento máximo = 1 − precio mínimo ÷ precio de lista
```
**Por qué así:** con margen sobre el precio, 30 % de margen deja 30 % de cada venta. Si solo se suma 30 % al costo, la ganancia real es 23 %.

- **Repuestos:** costo del kardex con el margen de su línea. **Líneas libres:** precio escrito; con costo se puede dar descuento.
- **Mano de obra:** **horas estándar × precio de la hora de la tarifa del cliente** (por ahora $15 mecánica y soldadura). Ese precio **ya trae la ganancia**: no se le suma margen. Para el descuento, el mínimo es el costo interno de esas horas (`venta_costo_hora_mecanica/soldadura`; 0 = promedio de las tarifas de los técnicos) con el margen mínimo de la línea de mano de obra.
- **Tarifas por tipo de cliente** (Ventas → Tarifas por tipo de cliente; las cambia el maestro): cada tarifa (EMPRESAS por defecto, PARTICULARES, y las que cree: empleados, flotas, etc.) tiene su precio de la hora de mecánica y de soldadura y, si quiere, **márgenes propios por línea**; donde no los pone, se usan los generales. Cada cliente tiene su tarifa (los nuevos toman la de su tipo); la cotización guarda con qué tarifa se calculó.
- **Líneas** (Ventas → Líneas y márgenes, las cambia el maestro): Repuestos 30/15, Llantas 18/8, Lubricantes 30/15, Filtros 35/18, Insumos 35/15, Mano de obra mecánica y soldadura (solo cuenta el mínimo, 25 %), Servicios externos 20/10, Otros 30/15 (objetivo/mínimo %). Los artículos se asignan por palabras del nombre.

### 12.2 Editar una cotización ya enviada (038)

- Ventas edita solo en **borrador**. Desde que se envía, **solo el maestro** puede editarla (botón *Editar (maestro)*), en cualquier estado salvo **finalizada**.
- Pide **motivo**; la cotización **conserva su estado** (enviada, aceptada, rechazada o facturada) y su aprobación. Las líneas anteriores se anulan (no se borran) y queda en `ventas_cotizacion_ediciones` quién, cuándo, por qué y el total antes y después (se ve en la ficha).
- Si ya está facturada en Alpwin y cambia el valor, hay que corregir también la factura.

### 12.2b Proforma sin IVA (063)

- Casilla **Proforma sin IVA** en el editor, o botón **Quitar IVA / Poner IVA** en la ficha. Siempre con **motivo** (cliente exento, exportación…). Función `iva_cotizacion_venta(id, sin_iva, motivo)`; columnas `ventas_cotizaciones.sin_iva` y `sin_iva_motivo`.
- Sin IVA: `iva_pct = 0`, `iva = 0`, **total = subtotal**. Un disparador (`t5_sin_iva`) lo mantiene así aunque se vuelva a editar la cotización. Al poner el IVA otra vez se usa el parámetro `venta_iva_pct`.
- Quién: ventas (o maestro / gerente) en **borrador** o **por aprobar**; ya enviada o aceptada, **solo el maestro**; facturada o finalizada, nadie.
- Queda en el historial (`ventas_cotizacion_ediciones`): “Sin IVA: motivo” o “Con IVA otra vez: motivo”, con el total antes y después. El PDF y el correo de descuento dicen “Sin IVA”.

### 12.3 Reporte de ventas

Ventas → **Reporte de ventas** (diario, semanal, período 24–23, mes o rango; Excel y PDF). Una **venta** es una cotización aceptada (aceptada, facturada o finalizada), contada en la fecha en que el cliente aceptó; valores sin IVA.

| Indicador | Cómo sale |
|---|---|
| Ventas, número de ventas, ticket promedio | Suma y promedio de lo aceptado |
| **Costo de venta** | Repuestos al costo del kardex guardado en la cotización + mano de obra al costo interno de la hora |
| **Utilidad bruta / margen bruto / recargo sobre costo** | Venta − costo; utilidad ÷ venta; utilidad ÷ costo |
| Descuentos dados | Precio de lista − venta (y % de la lista) |
| Mano de obra vendida | Horas, valor y precio promedio por hora |
| Tasa de cierre | Aceptadas ÷ (aceptadas + rechazadas) de las cotizaciones del período |
| Días para aceptar / para finalizar | Promedios de cotización → aceptada y aceptada → guía Syscompsa |
| Por finalizar / en negociación | Aceptadas sin guía; enviadas vigentes |

Y por **mes, línea, tipo de cliente (tarifa), cliente, vendedor, lo más vendido**, el **detalle** de cada venta y los **motivos de rechazo**. El costo y la utilidad los ven el maestro y el gerente; Ventas ve lo vendido sin costos.

### 12.4 Flujo

```
Borrador → Enviar → (con descuento) Por aprobar → maestro/gerente aprueba → Enviada → Aceptada / Rechazada (motivo)
   → Formato para facturación → (si aplica) factura de Alpwin → Facturada
   → Finalizar con el número de GUÍA DEL SYSCOMPSA + asunto (o enlace) del correo con que se reportó → FINALIZADA
```
- **Finalizar** (desde Aceptada o Facturada) exige la **guía del Syscompsa** y el **asunto del correo** con que se reportó (o el enlace a ese correo; 070). **La misma guía puede ir en varias ventas** (070: antes no se dejaba; en la práctica una guía cubre varias): al finalizar sale un aviso con las otras ventas que ya tienen esa guía. La venta queda cerrada: ya no se edita ni se anula.
- **Correo de descuento (hasta el 070):** se anotaba a qué correo se reportó la venta (el parámetro `venta_correo_descuento` lo propone) y, si se marca, se abre el correo de la persona con el asunto y el detalle de la venta ya escritos (cotización, cliente, unidad, guía, factura y totales). En la ficha queda el botón *Reenviar correo de descuento*. **Desde el 070 la ventana de Finalizar ya no pide el correo ni abre el correo:** solo pide la guía y el **asunto del correo** con que la persona reportó la venta (lo escribe ella; o pega el enlace del correo enviado). Las ventas finalizadas antes conservan su correo de descuento y su botón de reenviar. El asunto queda en `ventas_cotizaciones.correo_referencia`, en la ficha (*Correo:*, con enlace si es una dirección web) y en el PDF de la venta.
Ventas **no ve costos ni márgenes**; ve precio de lista, precio final y descuento máximo. Validez: 15 días.

---

## 13. Cartera por pagar

```
Factura (compra o tercero con XML, o manual) → entra sola a la cartera con:
   base e IVA (del XML), retención de renta (sobre la base) e IVA (sobre el IVA),
   a pagar = total − retenciones, vence = emisión + días de crédito, criticidad del proveedor
→ Programar pago (plan de la semana) → maestro/gerente aprueba el plan → otro departamento paga → se registra la referencia
```
- **Pendiente de gestión y por pagar (035):** una factura solo pasa a **por pagar** cuando tiene **OC de Alpwin** y, si la subió el proveedor en su portal, cuando **compras ya la aceptó**. Las demás quedan en **pendiente de gestión** (*Falta OC* o *En revisión de compras*): se ven con sus valores y su PDF/XML, pero **no se programan ni se pagan** y no suman a *por pagar* (tienen su propia tarjeta). La OC se pone desde la cartera (**Poner OC**) y queda también en la compra o en el tercero de la OT; o la pone compras al aceptar la factura. Las facturas que suben los proveedores entran a la cartera apenas las suben; si compras la rechaza, sale de la cartera (anulada con el motivo). Factura manual: con OC entra a por pagar; sin OC, a gestión.
- **Retenciones** por tipo de contribuyente y concepto (bienes/servicios) en Cartera → Retenciones. **Valores de referencia: validar con contabilidad.** Parámetro `agente_retencion_iva`.
- **Criticidad:** A = pagar primero, B = normal, C = puede esperar (se toma del proveedor y se puede cambiar por factura).
- Indicadores: por pagar, vencido, vence en 7 días, programado, pagado del mes, **por facturar** (compromisos sin factura), antigüedad 1–30/31–60/61–90/+90, por proveedor, días promedio de pago.
- **Calendario** con colores por criticidad; el proveedor ve en su portal si su factura está pendiente, programada o pagada.

---

## 14. Tableros y reportes

| Tablero | Qué mide |
|---|---|
| Taller | OT abiertas y atrasadas (compromiso o 3 días), horas de vehículo parado, cumplimiento, % hallazgos, no realizados, retrabajos (misma unidad y trabajo antes de 90 días) |
| Producción | Horas estándar, imprevistos, presentes y utilización de cada técnico (días libres, vacaciones y permisos no bajan el %) |
| Reingresos (120) | Carros que vuelven por el mismo sistema en 15 días; % por taller y por técnico (se carga al trabajo anterior); descartes con motivo |
| Mecánica | Costo por km (gasto mecánica ÷ km Hunter, centros marcados), preventivos, rescates |
| Soldadura | Gasto por causa, zona y edad; **fabricar o comprar** (reparar > 55 % de la pieza nueva en 12 meses) |
| Bodega | Indicadores del kardex |
| Clientes | OT, insumos, trabajos y terceros de unidades rentadas, para cobrar |
| Compras, ventas, cartera, caja chica | En cada módulo |

Todo exporta a **Excel y PDF**.

---

## 15. Maestros y configuración

- **Catálogos:** vehículos (con tonelaje y bines), choferes, técnicos, tarifas, clientes, proveedores (con datos de retención), centros de costo, tipos de vehículo, configuraciones de ejes, checklist de accesorios (valor de reposición), catálogo de soldadura y mecánica, complejidad, intervalos preventivos, turnos, feriados, tipos de parada, **componentes de la ficha técnica** (aceites y filtros, con qué mantenimiento se cambian), listas.
- **Plantillas de Excel:** técnicos, choferes, proveedores, clientes, **vehículos**, **usuarios** y **fichas técnicas** (en Flota → Fichas técnicas) se pueden cargar en bloque (*Descargar plantilla* → llenar → *Cargar plantilla* → revisar → guardar). Lo que ya existe se actualiza, no se duplica (los vehículos se reconocen por el **código**); las celdas vacías no borran lo guardado.
- **Contraseñas:** el maestro las pone al crear el usuario y las cambia con 🔑. Cada usuario puede cambiar la suya desde **Mi cuenta** (su círculo con iniciales, arriba a la derecha), escribiendo la actual, mientras el parámetro `permitir_cambio_clave` esté en *si*; en *no* solo el maestro las cambia. En la lista de usuarios se ve **quién la cambió y cuándo** (*La cambió la persona* en ámbar: la del Excel del maestro ya no sirve). **Nadie puede ver una contraseña** (ni el maestro ni un programador): Supabase las guarda codificadas; si alguien la olvida, el maestro le pone una nueva.
- **Tarifas por hora:** cada cambio es un registro nuevo con fecha (las OT anteriores conservan su tarifa). **Misma tarifa para todos** la pone a todos los técnicos activos, o solo a mecánica, soldadura o fricción, desde la fecha elegida; si alguno ya tenía tarifa con esa misma fecha, se corrige en vez de duplicarse.
- **Usuarios actuales (042, solo el maestro):** *Descargar usuarios actuales* baja un Excel con usuario, nombre, rol, celular, taller, proveedor, activo, permisos extra y cuándo se cambió la contraseña. **Las contraseñas no se pueden descargar**: Supabase las guarda cifradas y nadie puede leerlas. El Excel trae la columna *Contraseña nueva* vacía: lo que se escriba ahí (mínimo 8) se pone como nueva contraseña al cargar ese mismo archivo con *Cargar plantilla*; las filas sin contraseña nueva no se tocan. En la plantilla en blanco, un usuario que ya existe sigue siendo un error (para no cambiar claves por accidente).
- **Lista de usuarios:** buscador (nombre, usuario, RUC, teléfono o proveedor) y filtros por rol y por estado; la explicación de cada rol queda plegada en “¿Qué hace cada rol?”.
- **Usuarios de proveedores por plantilla:** el proveedor tiene que existir antes en Maestros → Proveedores. Se liga por la columna *Proveedor* (nombre o RUC); si está vacía, por el usuario cuando es el RUC, o por el nombre completo (sin importar tildes, mayúsculas ni puntos). La revisión muestra a qué proveedor quedó ligado cada usuario.
- **Plantilla con los datos actuales:** la misma plantilla ya llena con lo guardado, para corregir muchos registros a la vez (por ejemplo, escribir igual la marca y el modelo de todos los carros para que hereden su ficha técnica). Tipo, propiedad, estado, cliente, centro de costo y chofer se escriben como en la lista (o el prefijo del tipo, ej. *DC*); el ingreso a la flota como mm/aaaa. Una unidad rentada exige cliente.
- **Parámetros** (Maestros → Parámetros y clave):

| Parámetro | Valor | Para qué |
|---|---|---|
| `limite_aprobacion_compras` | 500 | Compras aprueba hasta este valor |
| `limite_aprobacion_jefe` / `limite_terceros_semana` | 300 / 2 | Terceros que aprueba el supervisor |
| `tolerancia_factura_pct` | 10 | Aviso de factura mayor a lo aprobado |
| `iva_pct` / `venta_iva_pct` | 15 | IVA de terceros / ventas |
| `dias_objetivo_ot` | 3 | Días esperados si la OT no tiene compromiso |
| `dias_retrabajo` | 90 | Ventana de retrabajo |
| `periodo_produccion_dia_corte` | 24 | Período 24–23 |
| `dias_vacaciones_anuales` / `max_ausentes_por_taller` | 15 / 2 | Personal |
| `recargo_horas_extras` | 50 | Recargo por defecto |
| `nomina_piso0_pct` / `piso1` / `piso2` | 100 / 120 / 150 | Pisos de nómina |
| `umbral_renovado_pct` / `meses_fabricar_comprar` | 55 / 12 | Fabricar o comprar |
| `preventivo_*` | 30 / 365 / 60 | Pronóstico de preventivos |
| `exigir_foto_repuesto_retirado` | no | Exigir foto al despachar |
| `lucro_cesante_dia` | 13,87 | Lucro cesante por día parado |
| `venta_costo_hora_mecanica` / `soldadura` | 0 | Costo hora para ventas (0 = promedio de tarifas) |
| `venta_validez_dias` / `venta_redondeo` | 15 / 0,05 | Ventas |
| `agente_retencion_iva` | si | Si la empresa retiene IVA |
| `venta_correo_descuento` | (vacío) | Correo que se propone al finalizar una venta para reportarla para descuento |
| `centro_costo_clientes` | MNTOPL3RAS | Centro de las unidades rentadas |
| `permitir_cambio_clave` | si | Cada usuario puede cambiar su propia contraseña (no = solo el maestro) |
| `compras_meses_analisis` | 6 | Meses de consumo que promedia el análisis de compras (3, 6 o 12) |
| `compras_cobertura_dias` | 30 | Días de consumo que cubre cada compra (y el máximo sugerido) |
| `compras_seguridad_dias` | 7 | Stock de seguridad en días |
| `compras_dias_entrega` | 7 | Días de entrega cuando no hay historial de compras |
| `compras_horizonte_preventivo` | 30 | Días hacia adelante de mantenimientos que se suman a la compra |
| `compras_meses_frecuente` | 2 | Meses distintos del último año con salidas para que un artículo sea de uso frecuente en el análisis de compras (084) |

### 15.1 Importar OT cerradas del Innova (111, solo el maestro)
Para tener los indicadores de un mes que se trabajó en el Innova, **Maestros → Importar OT del Innova** recibe el Excel de *trabajos* del Innova (columnas ORDEN, FECHA OT, FECHA CIERRE, DISCO, CODIGO, DESCRIPCION, TEC, TECNICO, THORA NOMINAL, ESTADO…; las filas «TIPO ORDEN : 1 SOLDADURA / N NORMAL» dicen el taller de las líneas que siguen).
- **Vista previa** (no guarda nada): OT del archivo, listas para importar, ya importadas, horas nominales, cómo se asocian los trabajos, unidades que no existen y OT sin cierre.
- **OT**: número **INN-<orden del Innova>**, motivo *correctivo*, estado **entregado**, apertura = FECHA OT, cierre = FECHA CIERRE; en la observación de recepción queda la OT, el tipo, el asesor y el chofer del Innova. Si la OT ya existe no se toca: **subir el mismo archivo otra vez no duplica**. No se importan las OT sin fecha de cierre ni las de unidades que no existen (se crean en Maestros → Vehículos y se vuelve a subir). El DISCO se compara sin guiones ni ceros a la izquierda (DC-0003 = DC003).
- **Trabajos**: taller según el tipo (SOLDADURA → soldadura; NORMAL → mecánica) y equipo según la unidad (montacargas o camión). Se busca en el tempario activo: 1) mismo **código**, 2) mismo **nombre** (sin tildes ni mayúsculas). Si no hay, se guarda **tal cual** en la cápsula **Histórico Innova** de ese taller, que está **desactivada**: no aparece al crear OT nuevas, pero sus trabajos cuentan en los indicadores. Horas = **THORA NOMINAL** del Innova (no las del tempario). Cada trabajo queda **terminado en la fecha de cierre** de la OT; las líneas con ESTADO **A** quedan *no realizado* (no suman). El **precio** del Innova queda solo como referencia en la observación del trabajo (no crea ventas).
- **Técnicos**: tabla `innova_tecnicos` (código Innova → técnico del sistema). El sistema sugiere por lo elegido antes, el mismo código o el nombre; el maestro confirma en la pantalla y queda guardado para el próximo mes. «Sin técnico» = la línea entra sin técnico (no suma a nadie). Cada línea va 100 % al técnico de esa línea.
- **Sin efectos secundarios**: al importar (marca de sesión `taller.importando = innova`) no se marcan como «llegó» los llamados pendientes de la unidad, no se envían avisos ni nada a SID.
- **Ojo**: el % de **utilización** necesita la asistencia del mes (horas presentes); el Innova no la trae. Las horas, trabajos y carros por técnico sí salen en Tableros y en la imagen de producción.
- Se importa en partes de 40 OT; si se corta, se vuelve a presionar Importar y sigue con lo que falta.

---

## 16. Fotos

```
Celular toma la foto → se achica (1280 px, ~150 KB) → /api/fotos (Cloudflare verifica la sesión)
   → programa de Google (clave secreta) → Google Drive: Fotos Taller Distrilogico / módulo / año / mes / documento / categoría
   → la base guarda solo el índice (tabla archivos: ruta, registro, quién la subió)
```
- **Cómo verlas (078):** cada foto se ve donde se tomó, tocándola se abre en grande: OT → pestaña *Datos* (recepción) y *Mano de obra* → *Fotos de antes y después*; actas → la ficha del acta; compras → la solicitud; montacargas → *Revisiones 360*. Todas quedan además en Google Drive, carpeta **Fotos Taller Distrilogico**, ordenadas por módulo / año / mes / documento.
- **Dónde hay fotos:** recepción de la OT, antes y después de cada trabajo (mecánica y soldadura), repuesto retirado (al despachar), llantas de la OT y de las actas, daños y unidad en actas, compras (y envío/retorno de reparaciones), comprobantes de caja chica, parados, rescates, ficha de la unidad y revisión de cuadrilla.
- **Foto del técnico (042):** en *Trabajos asignados* cada trabajo tiene *Agregar foto*; queda en la OT como foto *Después* de ese trabajo (registro fotográfico).
- Las suben todos los usuarios internos; los proveedores no. Se configura con `FOTOS_DRIVE_URL` y `FOTOS_DRIVE_CLAVE` en Cloudflare (guía en `docs/fotos_google_drive/GUIA.md`).
- `exigir_foto_repuesto_retirado = si` obliga a bodega a tomar la foto de la pieza vieja antes de entregar la nueva.

## 17. Funcionamiento sin señal

- Los catálogos y borradores se guardan en el equipo.
- Las **actas** y la apertura de **OT** desde el celular entran a una cola: arriba se ve “N por enviar” y se envían solas con señal. Cada registro tiene un identificador propio: reenviar no duplica.
- La revisión de cuadrilla guarda el borrador en el equipo hasta enviarla.

**Si una pantalla falla (087):** en vez de quedar la página en blanco, sale un recuadro rojo «Esta pantalla tuvo un error» con el detalle técnico y la pantalla donde pasó, y los botones *Recargar la página* e *Ir al inicio*. El menú sigue visible. Si el error se repite, la captura del recuadro sirve para saber qué arreglar.

**Si el sistema no termina de cargar (103):** después de una actualización el navegador puede quedarse con una versión vieja guardada y la página salía en blanco. Ahora, si una pieza del sistema no se descarga o a los 12 segundos no apareció nada, sale el aviso «El sistema no terminó de cargar» con el botón *Recargar el sistema*, que borra lo guardado en el navegador y trae la versión nueva. El inicio de sesión también quedó dentro del recuadro rojo de error.

**Bitácora de cambios (103c):** cápsula *Sistema → Bitácora de cambios*, solo para el maestro. Muestra cada entrega con su fecha, su número de SQL y tres listas: *Se añadió* (verde), *Se quitó* (rojo, incluye lo que dejó de ser obligatorio) y *Se arregló* (ámbar). Tiene buscador sin tildes, filtros y Excel. Regla: toda entrega nueva agrega su línea arriba en `src/lib/bitacora.ts` en el mismo commit.

**Rapidez (104):** (1) Base: la regla que decide qué OT ve cada rol se calcula una vez por consulta (antes una vez por OT) y hay índices en las columnas con que se buscan OT, actas, conteos, compras y rescates. (2) Programa: cada pantalla se descarga recién al abrirla; al entrar se bajan por detrás OT, Actas e Inventarios. (3) En el equipo de cada usuario quedan guardados los catálogos (vehículos, choferes, técnicos…; se usan al instante y se refrescan por detrás; tras editar un catálogo se bajan de nuevo; vigencia 4 horas) y la foto del kardex (al volver a abrir solo baja lo que cambió; completa cada 4 horas; se borra al salir). (4) Las listas largas (saldos, movimientos) piden todas sus páginas a la vez. La primera vez del día puede tardar como antes; después abre mucho más rápido.

**Conteos e Inventarios (105):** (1) Conteos trabaja con la lista de artículos y sus saldos (la de *Saldo actual*), la lista de conteos con sus totales (artículos, contados, con diferencia y valor; respetan el conteo a ciegas) y, al abrir un conteo, solo sus líneas. El conteo nuevo "con movimiento en los últimos 7/30 días" pide solo los movimientos de esos días. (2) Al contar, cada número se guarda y se vuelve a leer solo esa línea. (3) En Resumen, Cierre, Componentes, Compras, Herramientas y Pérdidas, después de guardar algo se vuelve a leer solo esa parte (antes todo el kardex). (4) La última foto del inventario queda guardada en el equipo del usuario: al volver se muestra de inmediato y se actualiza por detrás; la foto completa del kardex se vuelve a bajar una vez al día (lo que cambió llega siempre aparte); al salir del sistema se borra del equipo.

**Sincronizaciones sin reescribir (106):** Supabase da un presupuesto diario de lectura y escritura de disco; si se agota, la base queda lenta para todos hasta que se recupera. Para no gastarlo: (1) `sincronizar_flota` compara cada unidad y cada chofer con lo que llegó y solo escribe si algo cambió (km, chofer, placa, estado de flota, turno de hoy…); (2) `revisar_alertas_actas` corre dentro de la sincronización como máximo cada 15 minutos (`_toca_tarea`); el botón **Revisar ahora** de Actas sigue al instante; (3) `cuadrilla_aplicar_regla_dias`, cuando la llama el servidor de SID (cada minuto por cada pantalla abierta), corre como máximo cada 10 minutos; cuando la pide una persona, al instante. El reloj está en la tabla interna `tareas_reloj`.

**Consultas solo a la vista y vigilante (107):** todas las actualizaciones automáticas usan `cadaVisible()` (`src/lib/visible.ts`): solo consultan con la pantalla a la vista; al volver, si ya pasó el intervalo, consultan enseguida. El vigilante es el primer paso de `.github/workflows/sid-turnos.yml`: llama a `usuario_actual` (no lee tablas, no gasta disco) hasta 3 veces con 30 s entre intentos. Para recibir el correo hay que tener activadas las notificaciones de Actions en la cuenta de GitHub (ver LEEME). El respaldo semanal (domingos 03:23, Google Drive + copia en GitHub por 30 días) se revisó y queda igual.

---

## 17b. Ambiente de pruebas

- **Qué es:** una copia de la página (`https://pruebas.taller-distrilogico.pages.dev`, rama `pruebas` de GitHub) con un **segundo proyecto de Supabase**. Muestra una **franja amarilla** "AMBIENTE DE PRUEBAS" y el título de la pestaña empieza con *PRUEBAS*.
- **Cómo funciona:** Cloudflare publica la rama `pruebas` como *Preview* con sus propias variables (las de la base de pruebas, `VITE_AMBIENTE=pruebas` y `AMBIENTE=pruebas`). Con `AMBIENTE=pruebas`, las fotos se guardan en subcarpetas `pruebas_…` de la misma carpeta de Drive, sin mezclarse con las reales.
- **Regla de trabajo:** cada entrega se sube primero a `pruebas` y su script se corre en la base de pruebas; si está bien, se pasa a `main` con un *pull request* y se corre el mismo script en la base original.
- **Datos:** empieza vacía (o con los datos de ejemplo); los catálogos se copian con *Plantilla con los datos actuales* → *Cargar plantilla*. Los usuarios de pruebas se crean aparte, con otras contraseñas.
- La tarea diaria *Mantener activa la base* también consulta la base de pruebas si existen los secretos `PRUEBAS_SUPABASE_URL` y `PRUEBAS_SUPABASE_ANON_KEY`.
- Guía paso a paso: `docs/AMBIENTE_PRUEBAS.md`.

## 17c. Mensajes: chat interno (042)

- Menú **Mensajes** (y el globito arriba a la derecha con los no leídos) para todos.
- **Proveedores (043):** cada usuario proveedor conversa en privado solo con quienes atienden compras: usuarios de **compras** (o con el permiso extra de compras), el **gerente** y el **maestro**. No ve el canal General ni a nadie más; en su portal tiene el botón *Escribir a compras*. Compras los ve en su lista con el nombre de la **empresa**; el resto del personal no los ve. La regla de seguridad que deja al proveedor solo en su portal (`antes_de_cada_consulta`) permite además las funciones del chat.
- **General:** lo leen todos. **Privado:** una conversación por cada compañero, solo la ven esas dos personas (canal `dm:<id>:<id>`).
- Se refresca solo cada 10 segundos con la pantalla abierta; el globito del menú se revisa cada minuto.
- Nada se borra: *quitar* (el autor o el maestro) deja el mensaje como *(mensaje quitado)*. Máximo 2000 caracteres por mensaje.
- Tablas `chat_mensajes` y `chat_lecturas` (hasta cuándo leyó cada uno); funciones `chat_enviar`, `chat_marcar_leido`, `chat_anular`, `chat_conversaciones`.

## 17d. Avisos: campanita y celular (047)

- **Campanita** arriba a la derecha para todos (también proveedores): número rojo = avisos sin leer. Tocar un aviso abre la pantalla y lo marca leído; entrar a esa pantalla por otro camino también los marca leídos. *Marcar todo como leído*. Se revisa cada minuto y al volver a la ventana.
- **Quién recibe qué** (los crea la base sola, con disparadores):

| Evento | Recibe |
|---|---|
| SC queda *por aprobar* | maestro |
| El maestro aprueba / devuelve | quien la propuso (compras) |
| SC *aprobada* | el proveedor ganador (si tiene usuario en el portal) |
| Llegó lo pedido (recepción parcial o total) | quien creó la SC |
| Proveedor cotiza, sube factura o marca avance (portal) | usuarios de compras (gerente y maestro solo si no hay nadie de compras) y quien lo invitó |
| Invitación nueva / adjudicación / factura aceptada o rechazada | los usuarios de ese proveedor |
| Mensaje privado en el chat (General no avisa) | la otra persona; se marca leído al abrir la conversación |
| OT pasa a *control de calidad* | supervisores y líderes de taller |

- **Reglas:** nadie recibe aviso de lo que hizo él mismo; si ya tiene el mismo aviso sin leer (misma *clave*: la SC, la invitación, la conversación, la OT) se actualiza en vez de repetirse (y no vuelve a sonar). Los avisos no se borran: quedan leídos.
- **Celular (Web Push):** en la campanita, *Recibir avisos en este equipo* (cada celular o computadora por separado). iPhone: solo con la app instalada en la pantalla de inicio (iOS 16.4+). Flujo: se crea el aviso → Supabase (Database → Webhooks, al insertar en `notificaciones`) llama a `/api/avisos` en Cloudflare con la clave `x-clave-avisos` → la función cifra el aviso y lo envía a cada equipo activo; los equipos que ya no existen (404/410) quedan inactivos.
- **Configuración (una vez):** claves `VAPID_PUBLICA` y `VAPID_PRIVADA` (se generan en Maestros → Parámetros y clave → *Avisos al celular*), `AVISOS_CLAVE` inventada; todo en Cloudflare, y el webhook en Supabase. Guía: `docs/AVISOS_CELULAR.md`. Sin esto la campanita funciona igual; solo no suena el celular.
- Tablas `notificaciones`, `notif_suscripciones`; funciones `mis_avisos`, `marcar_avisos_leidos`, `guardar_equipo_avisos`, `quitar_equipo_avisos`; internas `_notificar`, `_notificar_permiso`, `_notificar_rol`, `_notificar_proveedor`, `_permiso_de` (copia de `tiene_permiso` para otra persona: **si se cambia `tiene_permiso`, volver a correr el 047**).

## 17e. Tablero de costo de mantenimiento vs km (048)

- **Maestro y analista de información (086):** cápsula *Costo mnto. vs km* (grupo Gestión) y ruta `/costo-km`; cualquier otro rol no la ve y si escribe la dirección vuelve al inicio. El analista lo ve en **solo lectura** (`ve_costo_km()` deja leer datos y códigos de inventario; `costo_km_guardar` sigue con `es_maestro()`): en el tablero se esconden *Cargar archivos* y *Guardar HTML con datos*, no se aceptan archivos arrastrados y lo que mueva no se guarda (`RO` en `costo-km.html`, por `window.parent.costoKm.soloLectura`).
- **Reporte OC y S3 (086):** botón arriba del tablero (maestro y analista). Pide *Desde* y *Hasta* (por defecto el mes en curso) y descarga `OC_y_S3_<desde>_a_<hasta>.xlsx` con hojas *Resumen* (líneas y total de OC y S3), *OC* (fecha, N° OC, centro de costo, código, descripción, proveedor, partida, monto, comentario, cantidad, código proveedor, descripción del ítem, precio unitario, usuario) y *S3* (fecha, N° S3, consumo, código, descripción, costo total, concepto, cantidad). Sale de las OC y S3 cargados en el tablero (lo último guardado).
- Antes (048): La base solo entrega los datos al maestro (`costo_km_leer` / `costo_km_guardar` revisan `es_maestro()`; la tabla no se puede leer directo).
- **Mismas condiciones:** es el mismo tablero HTML que el dueño usaba suelto (`public/costo-km.html`), con los mismos cálculos, ambientes (1 · Costo por km por edad, 2 · Análisis del gasto diario), pestañas, premisas y parámetros. Se probó con el archivo real: mismos resultados (gasto real, desvío, semáforo).
- **Qué cambió:** los datos ya no van dentro del archivo ni en el navegador; se guardan en la tabla `tablero_costo_km` (una fila, JSON comprimido con gzip). Cada cambio en el tablero se guarda solo (1,5 s después). *Guardar HTML con datos* sigue disponible para sacar una copia.
- **Pantalla completa (062):** se abre ocupando toda la ventana (sin menú lateral ni cabecera), con una barra arriba: casita (volver al menú), *Cargar datos desde un HTML*, *Todo el monitor* (pantalla completa del navegador) y *Salir de pantalla completa* (o Esc). La preferencia se recuerda en ese navegador. El tablero ya no se limita a 1500 px de ancho: usa todo el ancho.
- **Primera carga:** botón *Cargar datos desde un HTML* (acepta el HTML guardado con datos o un respaldo `.json` del tablero).
- **Actualizar el tablero:** si el dueño trae una versión nueva del HTML, se vuelve a convertir con el mismo procedimiento (se quita el bloque de datos, se agregan las llamadas a `window.parent.costoKm` y se vuelve a poner la regla de inventario del 049: `INV`, `esInventario` en `ocClass`); ver `docs/ENTREGA_TECNICA.md`.
- **Qué es inventario (049):** inventario = artículos **CONTABLES** del kardex del sistema (no anulados). En los meses con regla por partida, una OC de *Mantenimiento camiones* (o *Mantenimiento montacarga*) a un centro de costo genérico (DP, DR, DC sin número) cuenta como **inventario recibido** solo si su código de producto es un artículo contable del kardex; si no tiene código de inventario (ej. materiales de GERONETO, código MC011) es **gasto**: correctivo, preventivo o lavado según su código (llantas aparte), y entra al indicador del mes. El tablero pide la lista con `costo_km_codigos_inventario()` (solo maestro). Los meses anteriores a la regla por partida siguen por código, como los Excel. Si el kardex no tiene artículos contables (o el HTML se abre suelto), se usa la regla anterior. Parámetros muestra cuántos códigos contables leyó.
- Necesita internet: el tablero carga `xlsx` y `chart.js` desde cdn.jsdelivr.net, igual que el original.

- **Recorrido automático de Hunter (129):** al abrir el tablero (maestro o analista), la pantalla pide `recorrido_para_tablero()` —recorrido de cada día terminado (hasta ayer) = última lectura de `hunter_odometro` del día − la del día anterior, solo carros con lectura el día anterior, entre 0 y 2000 km— y agrega a `km` los días que el tablero no tiene (los días con km de un Excel no se tocan). Las claves se ponen con el mismo nombre que el tablero ya usa para ese carro (`clave_movil`: DC001 = DC1). Si es el maestro y agregó días, el tablero se guarda solo. Ya no hace falta arrastrar el Excel de odómetro; OC, S3 y E2 siguen por Excel.
- **Km de Hunter al Registro de componentes (115):** cada vez que el tablero se guarda (y una vez por sesión al abrirlo el maestro), sus km diarios de Hunter (`km`: día → código → km) pasan a `recorrido_hunter` con `cargar_recorrido_tablero`: se mandan los días que el registro no tiene y los últimos 60 días del tablero. Por día, los km de cada unidad reemplazan a los de esa unidad (igual que adjuntarlo en Inventarios); lo demás del día queda. Solo entran unidades que existen en Maestros → Vehículos (por `clave_movil`), no se crean carros y nada se borra. Si falla, el tablero se guarda igual.

## 17f. Conector para asistentes de IA (MCP, 099)

- **Qué es:** un servidor MCP en `https://sistemaoperacionaltaller.pages.dev/mcp` para que asistentes como ChatGPT consulten el SOT. Pedido por gerencia de mantenimiento (asistente «ARI / DOTS»).
- **Quién:** cualquier usuario activo del SOT se conecta con **su** correo y contraseña (OAuth 2.1 con PKCE). El asistente hereda **exactamente sus permisos** (las mismas reglas RLS de la app).
- **Solo lectura, desde el servidor:** el conector solo hace lecturas `GET` a la base (que la base ejecuta en modo solo lectura), sobre una **lista cerrada** de 35 fuentes, con campos validados. No hay SQL libre ni herramientas para crear, editar o anular.
- **Datos que nunca salen:** teléfonos, celulares, cédulas, correos, contacto de emergencia, claves, tokens (se quitan de toda respuesta y no se pueden pedir ni filtrar).
- **Fuera de la lista:** usuarios, conductores, nómina, chat, claves, configuración y eventos de SID, respaldos y bitácora.
- **Sesión:** el asistente recibe tokens propios del conector, cifrados con `MCP_CLAVE` (Cloudflare). Dentro va la sesión de Supabase del usuario; el asistente no puede leerla. Se renueva sola (refresh token) para consultas programadas, mientras el usuario siga activo. Cambiar `MCP_CLAVE` corta todas las conexiones.
- **Herramientas:** `estado_taller`, `ver_ot`, `ver_unidad`, `fuentes_de_datos`, `describir_fuente`, `consultar` (filtros, búsqueda, fechas, paginación, consulta incremental `modificado_desde`) y `resumir` (contar, suma, promedio, mínimo, máximo por grupos y por día/semana/mes).
- **Base (099):** vista `v_trabajos_por_tecnico` (una fila por técnico y trabajo, con sus horas y la fecha de cambio), con los permisos del usuario (`security_invoker`).
- **Km de Hunter automático (125):** recorrido del día = última lectura de Hunter del día − última lectura del día anterior (si ayer no hubo, se cuenta desde la primera de hoy); se descarta si sale negativo o mayor a 2.000 km. Si un día ya tenía km de ese carro (por reporte pegado), se reemplaza el de ese carro con el automático, como en el 115. El reporte pegado sigue sirviendo para días pasados. Las lecturas no van a la bitácora (llenarían el espacio). Ubicación: el dueño eligió el link en vivo de Hunter (126). Cruce del 30-dic-2026 (consulta privada REVISAR_carros_hunter): ~146 carros OK por chasis, ~72 en Hunter con chasis distinto al del SOT (el link usa el de Hunter), 36 no están en la cuenta (DP002, DP009, montacargas, etc.). En Hunter 8 carros (DP087, 088, 089, 092, 094, 096, 097, 098) tienen el mismo chasis: para esos el link no se pide hasta que Hunter lo corrija.
- **Estado de flota en el conector (124):** `v_vehiculos` venía del 007 y no tenía las columnas de flota (041/074/106). El 124 la rehace agregando al final `estado_taller` (= `estado`), `estado_flota`, `estado_flota_label`, `observaciones_flota`, `turno_hoy` (+ `turno_cliente`, `turno_camaronera`, `turno_destino`), `flota_actualizado_en` (= `vehiculos.sincronizado_en`: desde el 106 solo cambia cuando cambia algún dato de flota), `chofer` (nombre), `chofer_desde` y otros datos de flota. `ver_unidad` devuelve además el bloque `flota` con `ultima_sincronizacion`. Pedido por el bot de flota (X. Morales), que ya se conecta por MCP con un usuario de solo lectura. El historial de viajes no está en el SOT: sigue en SID.
- **Código:** `lib_servidor/mcp.js` (lógica) y rutas `functions/mcp.js`, `functions/oauth/*`, `functions/_middleware.js` (direcciones `/.well-known/*`; GitHub web no sube carpetas que empiezan con punto) y `public/_routes.json`. Documentación para el usuario técnico del asistente: `docs/MCP_ASISTENTES.md`.

## 18. Seguridad y respaldos

- Reglas por rol en cada tabla (RLS) y funciones con validación propia.
- Bitácora de auditoría de cada cambio.
- Respaldo semanal a Google Drive (GitHub Actions) y exportación manual en Maestros → Exportación y bitácora.
- Al entregar el sistema a un desarrollador: invitarlo con su propio usuario en GitHub/Supabase/Cloudflare y **rotar las claves** después. Nunca enviar claves por chat o correo.

---

## 19. Historia de decisiones (para no perder la línea)

| Fase | Qué se construyó | Decisiones del dueño |
|---|---|---|
| 1 | Maestros, usuarios, catálogos, PWA | El estilo replica las maquetas de referencia |
| 2 | OT por segmentos, ambientes de cápsulas, producción | Horas = tempario × cantidad × complejidad (hasta el 039; desde ahí, bloques de 0:30) |
| 3a–3c | Kardex completo, bodega en la OT, conteos, cierre de mes | Lo despachado a la OT es la salida del kardex |
| 4 | Terceros, calidad, acta de entrega, cierre, costos | Supervisor aprueba hasta $300 y 2 por semana |
| 5 | Gestión de personal | Período 24 a 23 |
| 6 | Tableros, portal del técnico, contactos | Fabricar o comprar al 55 % |
| 7 | Compras | Hasta $500 compras; más, **solo el maestro**; OC desde Alpwin |
| 8 | Actas de unidades, llantas, descuentos | Accesorios perdidos → descuento al chofer; daños y llantas → hallazgos |
| 9 | Reparaciones, XML, aprobación de bodega, saldo, rescates, portal de proveedores | La pieza a reparar no sale del kardex; entra al volver |
| 10 | Caja chica | $300 de fondo, $40 de tope, insumos entran al kardex, vales con rendición |
| 11 | Líder de taller, bodega de soldadura, horas extras, nómina, formato 1:20 | Indicador por tiempo estándar (sin hora inicio/fin); horas extras al 50 % |
| 12 | Gerente, ventas, flota, parados, cuadrilla, tablero del día, cartera | Precio por margen sobre la venta; descuento hasta el mínimo con aprobación; cartera solo del taller con criticidad y calendario |
| — | Contraseñas: el maestro las pone; cada usuario puede cambiar la suya | Nadie ve las contraseñas; se registra quién la cambió; el maestro puede apagar el cambio propio |
| — | Inicio con botones de cápsulas | Todos entran al Inicio de cápsulas; el menú lateral se puede ocultar |
| — | Plantilla de vehículos y “Plantilla con los datos actuales” en todos los catálogos | Carga y corrección de la flota en bloque |
| — | Logo, turnos día/noche, plantillas de Excel, manuales | Identidad de Distrilógico en toda la app |
| — | Fotos en todos los módulos | Google Drive del Gmail del taller (gratis, sin tarjeta) |
| — | Ventas: mano de obra a precio por hora ($15), tarifas por tipo de cliente y reporte de ventas | El precio de la hora ya trae la ganancia; cada tipo de cliente puede tener su tarifa |
| 13 | Análisis de compras y ficha técnica de mantenimiento | Comprar por consumo real + tiempo de entrega + mantenimientos próximos; ficha por modelo con excepción por carro |
| 14 | Taller de fricción | Reconstruye piezas (no trabaja en cápsulas); insumos salen de bodega principal; técnico con sueldo fijo; ahorro contra la pieza nueva |
| 15 | Despacho de varios, bodega de controlistas, nombre comercial y proveedor en reparación, devolución en rescates, revisión del técnico, piezas entre unidades, S3 masivo, listas en el celular | Controlistas: el uso se carga a la unidad y a su OT abierta. Revisión del técnico = checklist de recepción + daños. S3: centro = unidad, subcentro = del artículo o tipo de OT |
| — | Factura del proveedor con PDF y XML adjuntos (034) | El proveedor adjunta al menos uno; compras los ve antes de aceptar |
| — | Cartera: pendiente de gestión y por pagar (035) | Solo se paga lo que tiene OC (y, si la subió el proveedor, ya aceptada por compras) |
| — | El proveedor ve y factura todo lo adjudicado (036) | Aunque compras cargue la cotización por su cuenta |
| — | Compras: proveedor por línea, devoluciones, cerrar lo pendiente, líneas bloqueadas con cotizaciones; tempario para técnicos (037) | Cada proveedor con su propia SC; la aprobación usa el total |
| — | Ambiente de pruebas (rama `pruebas` + segundo Supabase + franja amarilla) | Probar cada entrega antes de pasarla a la original |
| — | El maestro edita cotizaciones de venta ya enviadas o aceptadas (038) | Con motivo e historial; no se duplica; la finalizada no se edita |
| — | Trabajos por bloques de 0:30 (039) | El tempario queda de referencia y para ventas; en la OT se registra bloques × 0:30 según lo que tomó; sin complejidad |
| — | Recepción unificada: chofer y hallazgos en la parte 1; hallazgos sin aprobación; técnico anota hallazgos; pieza entre unidades del kardex o libre (040) | El primer contacto lo hace el asesor con el chofer |
| — | Sincronización con el sistema de flota de la empresa (041) | El sistema de flota manda en código, placa, km y chofer; el taller en el estado de taller; WhatsApp del chofer visible |
| — | Chat con proveedores (043) | El proveedor solo habla con compras, gerente y maestro; no ve General ni al resto del personal |
| — | Compras por tipo (044) | Cada línea con su tipo; el proveedor marca qué vende; se le invita y cotiza solo las líneas de su tipo. Proveedores existentes quedan “sin clasificar” (aparecen para todo) |
| — | Invitar por línea (045) | Compras marca con visto las líneas exactas y elige el proveedor para esas; reemplaza en pantalla a la invitación por tipo |
| — | Unidad por línea, sin tipo general (045) | La SC toma el tipo de sus líneas (reparación manda) y cada línea dice para qué unidad es |
| — | Adjudicar parcial (046) | Se elige proveedor para lo que tiene precio; lo demás queda pendiente en otra SC o se rechaza con motivo |
| — | Recepción ítem por ítem (046) | Visto “Llegó” por ítem; lo no marcado sigue pendiente |
| — | Proveedor imprime sus proformas y cotizaciones | Con su nombre y RUC como emisor; documento del navegador (imprimir o guardar PDF) |
| — | Corregir el técnico de un trabajo | Al editar un trabajo y cambiar al técnico salía «El reparto de horas debe sumar 100 % (ahora suma 0 %)»: el nuevo entraba con 0 % y con un solo técnico no se veía dónde corregirlo. Ahora al agregar un técnico, o si al quitar uno el reparto ya no suma 100 %, se reparte en partes iguales; con un solo técnico siempre es 100 %. Solo pantalla (`Trabajos.tsx`), sin SQL. |
| — | Inventarios más rápido (098) | El dueño reportó que Inventarios tardaba en cargar y en guardar; se cambió solo la forma de leer (un viaje, carga incremental, reglas de seguridad evaluadas una vez), sin tocar datos ni cálculos. |
| — | Reabrir OT cerradas (097) | El dueño pidió poder reabrir órdenes cerradas dejando una observación; solo el maestro, para que quede control. |
| — | Pedidos de «acta» de SID solo en Actas (096) | En el tablero del taller salían camiones cuyo motivo era solo «acta»; el dueño pidió que vayan al módulo de Actas. |
| — | De SID solo los turnos del coordinador (095) | El dueño solo quiere los turnos (Base Turnos), no las inspecciones visuales reprobadas que el chofer llena en viaje; el programador de SID indicó el campo `origen_solicitud`. |
| — | Tempario de montacargas del asesor (094) | El asesor de montacargas mandó su tempario 3 t con tiempos por marca; solo Hangcha 4x4 difiere, así que se guarda un tiempo normal y uno 4x4. |
| — | Cotización obligatoria en OT de carro rentado (093) | Pedido del dueño: en vez de exigir la factura del tercero, asegurar el cobro al cliente: la OT de un carro rentado no se cierra sin su cotización de Ventas ligada; excepción con motivo solo maestro o gerente. |
| — | Terceros informativos (092) | Pedido del dueño: el trabajo externo ya se hizo y llenar OC, fechas y factura no debe frenar el cierre; queda como detalle que se completa después, aun con la OT cerrada. |
| — | SID para actas, bitácora y OT día/noche (091) | Pedido del dueño (7 puntos): los pedidos de SID «chofer liberado» y «asignada a mantenimiento / taller parado» van al módulo de Actas (el dueño eligió esos dos; los accesorios faltantes no); Actas y sus pedidos con camioncitos; orden en que se llenó la inspección visual en cada camión; lo del chofer y los hallazgos pasan a ser informativos (no obligan a poner trabajo para cerrar, ej. presión de llanta); bitácora diaria de la cuadrilla con el usuario; OT de día o noche **por la hora de apertura** (desde `hora_inicio_turno_noche` hasta antes de las 6:00, como eligió el dueño) y filtro de fecha en la lista de OT; «!» rojo que parpadea en los turnos sin gestión. |
| — | Tablero gráfico de turnos (090) | Pedido del dueño: «algo gráfico» como la cuadrilla para eliminar listas. Camioncitos con la info de SID que se arrastran a las horas del día con una línea que sigue la hora real, y zonas para reagendados y rechazados. Supuestos: reagendar = pasar a otro día (mover la hora el mismo día es ajuste); turno de noche por la hora de la columna (desde las 19:00, parámetro); la lista queda como segunda vista |
| — | Actas, OT, rescate y Solumar (089) | Pedido del dueño: controlistas corrigen actas dejando observación (se guarda antes/después; firmas, daños y llantas no se tocan); en la OT el tiempo se escribe como número de veces de **10 minutos** (antes − y + de 0:30); el acta de entrega deja de ser obligatoria; el control de calidad solo es obligatorio en suspensión, frenos y embrague (palabras en un parámetro); botón de WhatsApp al chofer al cerrar; OT de tipo Rescate que usa el módulo de rescates, en naranja; rol Administrativo Solumar que ve **todas** las revisiones 360 y las marca como revisadas con comentario. El tablero gráfico de turnos SID va aparte (090). |
| — | Crear usuarios Analista y Jefe de montacargas (088) | Al crear el usuario del analista salía «Complete usuario, nombre y rol» aunque todo estaba lleno: la función de Cloudflare que crea usuarios tenía su propia lista de roles y no incluía `analista` (086) ni `jefe_montacargas` (066). Se agregaron, el mensaje ahora dice cuál rol falta habilitar, y la prueba `prueba_roles.cjs` avisa si un rol nuevo no se puede crear. Si el usuario se crea pero no se activa porque falta el SQL del rol (086 para el analista), ahora el mensaje lo dice. |
| — | Recuadro de error en vez de página en blanco (087) | Una OT se abrió en blanco en el sistema real. Con los datos de prueba no se repitió, así que se agregó un protector: si una pantalla falla, muestra el error y deja recargar, sin perder el menú. Con la captura del recuadro se corrige la causa. |
| — | Rol Analista de información (086) | Pedido del dueño: un usuario para un analista que vea el tablero de costo por km y descargue con un clic las OC y S3 del período que elija. Rol nuevo de solo consulta (no cambia el tablero) y botón Reporte OC y S3 (también para el maestro) |
| — | Tablero costo de mantenimiento vs km (048) | Solo el maestro; el mismo HTML con los mismos cálculos; los datos en la base y no dentro del archivo |
| — | Conteo formal 04/12/2026 e inhabilitar códigos (051) | Los saldos contados entran con fecha del conteo, antes de los movimientos del 05/12; los códigos no se borran: se inhabilitan y quedan en rojo |
| — | Enviar el acta de entrega o recepción al chofer | PDF por WhatsApp desde la ficha del acta, al número del chofer que trae la sincronización de flota |
| — | Enviar el acta al chofer directo, con enlace al PDF (052) | Opción gratis: WhatsApp se abre en el chat del chofer con un enlace privado (30 días); solo se toca Enviar. El envío 100 % automático (WhatsApp Business API, pagado por mensaje) queda para después |
| — | Próximo cambio de aceite de motor y de caja y corona en el acta (053) | Lo anota el controlista (opcional); la unidad guarda el último; informativo, no toca los planes del kardex |
| — | El km de cada cambio de componente sale solo del sistema de flota (085) | Pregunta del dueño: «¿cómo hago que los km se actualicen solos en el registro de componentes?». Ya llegaban (054 + SID cada 5 min), pero el cambio sin km se estimaba desde el cambio anterior y la tabla de lecturas no tenía permiso de lectura. Ahora usa la lectura real del día, la sugiere al registrar y muestra el km actual por unidad |
| — | Km diario automático para el registro de componentes (054) | El km de la API de flota reemplaza la carga semanal de Hunter; Hunter queda de respaldo y manda si tiene dato del día |
| — | Arreglo “record new has no field creado_por” (055) | `aplicar_reglas_comunes()` (la llaman 007–042) ponía las reglas de creado_por y bitácora a todas las tablas; al volver a correr uno de esos scripts después del 047 quedaron en notificaciones, notif_suscripciones, tablero_costo_km y odometro_diario y fallaban aprobar compras (avisos) y el km de las unidades (actas, OT, sincronización). Ahora solo se ponen en tablas con `creado_por`; 003 y 007 corregidos igual |
| — | Sincronizar ahora (058) | El maestro quiere traer la flota sin esperar los 10 minutos. Como solo la PC entra al servidor de flota, el botón deja un pedido que la PC revisa cada minuto |
| — | Buscar chofer por apellido (058) | En OT, actas, reporte por chofer, cierre, rescates y caja chica la lista desplegable se cambió por un buscador (apellido, nombre o cédula, sin importar tildes ni orden) |
| — | Flota cada 10 minutos (057) | El maestro pidió más frecuencia que cada hora. Para no llenar la bitácora, la auditoría ignora los cambios que solo tocan horas de control |
| — | Sincronizar la flota desde una PC de la oficina (056) | GitHub no puede conectarse al servidor de flota (bloquea fuera de Ecuador). Programa para Windows en la PC del maestro → `/api/flota` con clave propia; si sistemas abre el acceso, se vuelve a la tarea de GitHub |
| — | Medida en la solicitud de compra (050) | Solo tres medidas: Unidades, Litros y Galones |
| — | Inventario en el tablero = contables del kardex (049) | Compra para stock sin código de inventario (ej. GERONETO) es gasto; solo los artículos contables del kardex son inventario recibido |
| — | Avisos: campanita + celular (047) | Campanita dentro del sistema y Web Push gratis (sin WhatsApp ni correo); eventos sugeridos: por aprobar, aprobada/devuelta, llegó, proveedor cotizó/facturó, invitación, chat privado, OT a calidad |
| — | Personal de apoyo en asistencia y ausencias con filtro por grupo; tope de bloques sin novedad; foto del técnico; acta con solo checklist y una firma → control de calidad; chat interno; Excel de usuarios actuales (042) | Penalización = solo se reconoce el tempario si se pasa sin imprevisto aprobado en ese trabajo; personal de apoyo fuera de producción y nómina; las contraseñas no se pueden exportar (están cifradas) |
| — | Fotos dentro del acta, alertas de actas faltantes, coordinador de flota, color de OT rentadas y recetas preventivas (059) | Fotos guardadas con el borrador para que sirvan sin señal; alertas solo de flota propia, con 24 h de gracia y revisadas en cada sincronización de flota; tareas del Excel sin trabajo del tempario entran como hallazgo (no se inventan horas); trabajos preventivos sin tiempo hasta que el técnico registre sus bloques |
| — | Costo mnto. vs km en pantalla completa (062) | El dueño lo veía muy reducido dentro del marco del sistema: ahora ocupa toda la ventana y todo el ancho |
| — | Montacargas, checklist 360, margen en línea libre y comisiones (061) | Pedido del dueño: diferenciar OT de montacargas, revisión 360 con calificación y responsables; la línea libre toma el margen de su línea de venta por la descripción; comisiones del Excel + técnico (3 % MO) + jefe adm. (2 % utilidad si margen ≥ 33 %), sobre lo facturado |
| — | Permiso de lectura de las tablas nuevas de 059/060 (060b) | En Supabase real salía "permission denied for table planes_mantenimiento" al cargar la receta: las tablas creadas por SQL no quedan abiertas solas. Regla: toda tabla nueva lleva su `grant select … to authenticated` (RLS sigue mandando), y la base de pruebas ahora se comporta igual |
| — | Cambiar el tipo de la OT; líneas libres de ventas en la OT (060) | El tipo lo cambian quienes abren la OT, con motivo en el historial; la línea libre es solo del rol ventas (pedido del dueño) y no toca el costo |
| — | Técnico por cada tarea en la receta preventiva (063) | Al cargar el cambio de aceite (u otro intervalo) no siempre lo hace un solo técnico: cada tarea puede llevar su propio técnico en la misma ventana, y el general queda para las demás. Así no hay que editar los trabajos uno por uno después |
| — | Reporte de parados en imagen para gerencia, proformas sin IVA y roles visibles en Usuarios (063) | Gerencia pidió la información de parados en una imagen para WhatsApp (sin abrir el sistema). El IVA se quita solo con motivo y queda registrado. El filtro de roles de Usuarios escondía los roles sin nadie asignado (por eso no se veían los de montacargas): ahora muestra todos con su cantidad |
| — | El supervisor de montacarguistas solo asigna operadores (064) | Pedido del dueño: ese usuario no hace OT ni nada más. El tablero, las revisiones y las novedades quedan para el supervisor del taller, el gerente y el maestro; el checklist, solo el maestro |
| — | Elegir el trabajo del tempario y el técnico de las tareas sin enlace en la receta (065) | En el plan real ninguna tarea estaba enlazada al tempario: todas entraban como hallazgo y no salía dónde poner técnico. Ahora se elige en la misma ventana; el maestro puede dejarlo guardado en el plan |
| — | Arreglo de la sincronización de flota (068) | Supabase trae la protección *safeupdate*: no deja hacer `UPDATE` o `DELETE` sin `WHERE` desde la app. La revisión de alertas de actas (059, que corre en cada sincronización) vaciaba una tabla temporal sin condición y la sincronización fallaba con “DELETE requires a WHERE clause”. Se corrigió ahí, en `fijar_clave_aprobacion` y en `aplicar_kardex_importado`. Regla para todo SQL nuevo: siempre con `WHERE` (aunque sea `where true`); `prueba_068.sql` revisa todas las funciones |
| — | Regresar a la misma pestaña y cerrar SC ingresadas a mano (069) | Al volver de una SC caía siempre en *Por aprobar* (la pestaña de inicio del maestro). Ahora las pestañas y búsquedas de las listas (Compras, OT, Bodega, Rescates, Flota, Actas) se guardan en la dirección y el botón de regresar de las fichas vuelve a la pantalla anterior; si se entró directo por un enlace, va a la lista. Además, compras cierra las SC que bodega ingresó a mano sin duplicar el kardex. |
| — | Ventas: la misma guía en varias ventas y asunto del correo (070) | En la práctica una guía del Syscompsa cubre varias ventas: se quitó la regla de guía única (ahora solo se avisa). Al finalizar se pide el asunto o el enlace del correo con que se reportó, para que quede registrado. A pedido del usuario, la ventana de Finalizar quedó solo con la guía y el asunto (se quitó el correo de descuento y abrir el correo). |
| — | Saldo después de cada movimiento (071) | El usuario veía en Movimientos el mismo saldo en todas las filas y parecía que no bajaba al despachar. Era el saldo de hoy; se agregó el saldo corrido fila por fila (como en un kardex) para ver cómo baja con cada despacho y encontrar dónde empieza una diferencia. |
| — | Permisos por usuario (líneas libres y montacargas) y ambiente de montacargas separado (067) | El dueño quiere elegir quién agrega líneas libres (antes solo ventas) y quién usa montacargas (antes todos los supervisores). Damián gestiona montacargas y abre sus OT: se pidió separar los ambientes (el supervisor del taller ya no ve esas OT) con tempario propio que empieza vacío; los técnicos son los mismos. Se agregó “Dar un permiso a varios” en Usuarios |
| — | Cada tarea del plan preventivo es su propio trabajo; en la receta solo se elige el técnico (066) | En la lista del tempario salían actividades que no tenían nada que ver con la tarea (ej. cañerías del turbo para el cambio de aceite). El dueño pidió solo poner el técnico. Se crea un trabajo con el mismo nombre de la tarea, 0,5 h estándar (revisables en Tempario) |
| — | Análisis de compras solo con artículos de uso frecuente (084) | El dueño: «hay demasiados productos, algunos no deberían considerarse; quizás solo los de movimientos del kardex». Casi todos ya tenían movimientos; lo que sobraba eran los que salieron una sola vez (1.196 de 1.591 extracontables). Se muestran solo los que salen en 2 meses o más (o tienen mínimo, están pedidos o en una ficha); los ocasionales quedan a un botón. Contables y extracontables siguen juntos. De paso: después de «Pedir lo sugerido» el análisis se vuelve a calcular (antes, al regresar, podía mostrar lo ya pedido como pendiente hasta recargar) |
| — | Cuánto comprar para los cambios de aceite programados (083) | Pregunta del dueño: «en base a los cambios de aceite programados, cuánto comprar de cada filtro, aceite…». Ya se sumaba en la columna Mant. próx., pero escondido y contando un solo cambio por carro. Ahora hay una tarjeta propia con lo que falta comprar, días a elegir (15–90), cambios repetidos de los carros que andan mucho, sin las unidades que no son de la empresa, y botón Pedir lo que falta |
| — | Marcas y modelos unificados desde el Excel y ficha por modelo desde el kardex (082) | Pedido del dueño: «hay diferentes formas de escribir los modelos, agrúpalos». Se unificó la escritura y se separó FOTON AUMARK en 5 camiones (cabezal y camiones de 2,8 a 3,8 L no comparten filtros). Las fichas del kardex pasan del carro al modelo; en el carro solo quedan las diferencias |
| — | Fichas técnicas de cada carro desde el kardex (081, PRIVADO) + vista «Por carro» | Pedido del dueño: llenar las fichas con lo que ya dice el kardex. Como SID no trae marca ni modelo, se llenan por carro (excepción del vehículo): para cada componente, el artículo que más se le despachó entre agosto y diciembre de 2026 y la cantidad típica de un cambio (aceite de motor: mediana de los despachos junto con filtro de aceite). Aceites en litros (el kardex los cobra a precio de litro aunque el código diga GL). Sin refrigerante (casi todo son rellenos). No pisa lo llenado a mano; cada línea dice «Del kardex: N despacho(s), último …». Script de datos reales: no va a GitHub |
| — | Sacar del tablero de la cuadrilla las unidades que no son de la empresa (080) | Pedido del dueño al ver el tablero: 30 unidades DP que llegan como propias no son de la empresa. Marca con motivo (no se borra), la pueden sacar o volver a poner el supervisor o el gerente. Script 080 |
| — | Tablero de camiones de la cuadrilla y regla de 4 días sin chofer (079) | Pedido del dueño: «esta gente no es tan fiable con los listados», proceso «for dummies» y visual. Camioncitos con el número y 5 colores (verde con chofer, blanco revisada sin chofer, naranja por revisar, rojo parado, azul en taller). Revisada y sin chofer en 4 días → parados MISCELÁNEA y vuelve a revisión; sale sola al revisarla otra vez o al recibir chofer. Script 079 |
| — | Fotos en la revisión 360 de montacargas (078) | Pedido del dueño: el operador debe poder mostrar con foto lo que falla. Foto por punto con falla u observación y fotos generales; se suben al guardar; se ven en Revisiones 360 y al atender la novedad. Sin SQL |
| — | OT como ventana del Innova con pestañas y asignación en la OT (077) | El equipo operativo no se acomodó a la OT en bloques: pidió la pantalla del Innova (cabecera con datos y totales, pestañas, líneas de trabajo). Decisiones: pestañas en una sola ventana; los trabajos y técnicos se asignan desde la OT (ventana *Agregar trabajo*); Mecánica y Soldadura quedan solo para seguir; la OT sigue naciendo cuando llega el carro. Solo pantalla: no hay SQL 077 |
| — | Cupo de 25 unidades por día, turno nocturno y WhatsApp al chofer (076) | El taller tiene capacidad para 25 turnos por día: lo demás se planifica en la semana o va al turno nocturno. El aviso al chofer se hace con un botón que abre WhatsApp con el mensaje listo (gratis e inmediato), en vez de un envío automático que exige la API de Meta, con costo y trámite. |
| — | Flota y SID cada 5 minutos (075) | Pedido del dueño: actualizar más seguido. Se baja la espera de la flota a 4 min y la tarea de GitHub corre cada 5 min (el mínimo que permite GitHub). |
| — | Flota por internet sin la PC (074) | La API de unidades cambió a la dirección https de SID y ya responde desde fuera de Ecuador. Se aprovecha la función de Cloudflare de SID para traerla cada 10 minutos: no hay que reinstalar la PC con la dirección nueva y se quita la dependencia de que esté prendida. |
| — | Solicitudes de flota desde SID (073) | El programador de flota entregó la API de turnos: las inspecciones reprobadas y los pedidos del coordinador llegan al taller y las OT se abren con las fallas del chofer escritas. El dueño eligió abrir la OT al llegar el carro (antes se programa la hora) y recibir solo desde el día de conexión. La conexión la hace Cloudflare (la nueva dirección https de SID sí responde desde fuera de Ecuador), sin la PC de la oficina. |
| 138 | **Nómina: Recalcular sobre la nómina abierta** (sin SQL): al elegir una nómina en *Nóminas anteriores* las fechas *Desde/Hasta* toman las de esa nómina. | Una nómina en borrador del 1 al 25 de diciembre no tomaba a los administrativos: Recalcular usaba las fechas por defecto (24 a 23) y calculaba otro período. |
| 137 | **Solo el personal del taller en la nómina** (SQL 137): marca `tecnicos.en_nomina`; `_calcular_nomina` toma solo a los marcados; `marcar_en_nomina`; en *Esquema de pago* se ven solo los marcados y abajo *Fuera de la nómina* para agregar. El listado real del taller se marcó con un script privado (no va al repositorio). | El dueño aclaró que en la nómina va solo el personal del taller (su lista operativa y administrativa), nadie más. |
| 136 | **Nómina operativa y administrativa + reporte para RRHH** (SQL 136): `nomina_lineas.grupo` (operativa / administrativa), `fuera` y días del período; `_calcular_nomina` incluye al personal administrativo (sueldo + horas extras + incentivo + ajuste, sin pisos); `resumen_nomina` suma la parte administrativa y el total general; `detalle_nomina_rrhh` para el Excel; parámetro `correo_rrhh`. Pantalla con las dos partes, esquema de pago administrativo y reporte para RRHH (imagen, Excel y correo). | El dueño pidió ver en el mismo módulo toda la nómina, separada en operativa y administrativa, y un reporte para enviar por correo a RRHH con imagen y Excel de detalle (horas extras, producción, etc.). |
| 135 | **Nómina: esquemas solo de técnicos** (sin SQL): la pestaña de esquemas de pago lista solo fichas con `tipo_personal = tecnico`, igual que el cálculo de la nómina (042). El personal administrativo no tiene nómina en el sistema. | Un controlista con ficha repetida (una como técnico y otra como administrativo) salía en la nómina de técnicos. |
| 134 | **Fotos: reintento y aviso claro** (sin SQL): la función `/api/fotos` reintenta 3 veces cuando Google Drive responde con una página de error y luego muestra el código y el texto de Google. Qué hacer según el texto: `docs/fotos_google_drive/GUIA.md` → *Si algo falla*. | Al dueño le salió «No se guardó la foto · Google Drive no respondió bien» y el mensaje no decía la causa. |
| 133 | **Supervisor de reemplazo, h:mm, unidades y cambiar trabajo**: (1) marca *Supervisor de reemplazo* en la asistencia: ese día cuenta al 100 % si un supervisor titular está libre (ver 11.2); violeta en asistencia y producción; script privado 133b marca a los titulares y los días de diciembre del técnico que reemplaza. (2) Catálogos de mecánica, soldadura y montacargas: el tiempo se escribe en horas:minutos (1:30). (3) Maestros → Unidades de medida (UND, LT, GL, KG, M, M2 y nuevas) para compras e insumos de soldadura. (4) OT → Editar trabajo → *Cambiar el trabajo* (`cambiar_intervencion_trabajo`): otro trabajo del mismo taller sin anular la línea; técnicos se quedan y las horas se recalculan. | Pedido del dueño: el técnico que cubre al supervisor no debe bajar su indicador esos días; los decimales confundían; faltaban KG, M2 y M; anular y volver a poner un trabajo solo por un error era lento. Se respetan los cierres por área, el líder de taller y el ambiente de montacargas. |
| 132 | **Cierre de bodega de soldadura**: cuarto cierre de la OT para los insumos de la bodega de soldadura, lo hace el líder de soldadura (ver «Bodega de soldadura (132)» en los cierres). | Pedido del dueño: la bodega de soldadura se maneja aparte y la gestiona el líder de soldadura. |
| 131 | **Cierres en OT de montacargas y líder de soldadura**: permisos nuevos *Cerrar mecánica en OT de montacargas* y *Ver OT de montacargas*; el supervisor de montacargas también cierra mecánica en montacargas (ver «Montacargas y soldadura» en los cierres de la OT). | Pedido del dueño: quien gestiona montacargas cierra mecánica solo en esas OT; el líder de soldadura ve las OT de montacargas, trabaja y cierra solo soldadura. Revisado el reclamo de bodega: en pruebas el bodeguero despacha bien con mecánica o soldadura cerradas; queda pendiente el mensaje exacto de producción. |
| 130 | **Atención del día con camioncitos**: vista visual con el camioncito de cada unidad y su información al lado (ver 10.4); la tabla queda como segunda vista. Sin SQL. | Pedido del dueño: verlo más visual en el televisor. |
| 129 | **Recorrido automático en el tablero de costo por km**: función `recorrido_para_tablero(desde)` (maestro o analista, solo lectura) y la pantalla completa el tablero al abrirlo con los días de Hunter que le faltan (ver 17e). | El dueño no quiere bajar más el reporte de Hunter cada día. Se decidió: solo días terminados y con lectura del día anterior (para que el km sea del día completo); no pisar lo cargado del Excel. |
| 128c | **Imagen de producción: cada técnico en una sola imagen** (sin SQL). Antes un técnico salía en la imagen de un taller si era de esa especialidad, «ambas», o si hizo al menos un trabajo de ese taller, y los soldadores que ayudaron en mecánica salían en Mecánica. Ahora `tallerDelTecnico`: especialidad mecánica → Mecánica, soldadura → Soldadura; «ambas» o vacía → el taller con más trabajos en el período (empate: Mecánica). | El dueño vio soldadores en la imagen de Mecánica. |
| 128 | **Tres cierres de la OT, OT de cuadrilla, documento por artículo e ingresos**: pedido del dueño (7 puntos). (1) La recepción de compras guarda tipo y número de documento por artículo (`compras_recepcion_items.documento_tipo/documento`; `_doc_compra` arma «NE …», «Guía …», «Fact. …» para el kardex y la bodega de soldadura; `documento_item_recepcion` corrige). (2) Tres cierres por área (`ot_cierres_area`, `cerrar_area_ot`, `reabrir_area_ot`, triggers `t4_cierre_area`), ver sección 8. (3) Bodega · OT abiertas con filtros de fecha, turno, equipo y cierre de bodega. (4) Tipo de OT `cuadrilla` y permiso `ot_cuadrilla` (abre solo ese tipo; `ot_cuadrilla_lista`), menú «OT de cuadrilla». (5) `ingresos_sistema` + `registrar_ingreso` (clave al entrar; «reanudo» al abrir con sesión guardada, cuenta nuevo ingreso si pasaron más de 2 h) y `actividad_usuarios` / `actividad_usuario` (solo maestro; acciones desde la bitácora de auditoría, máx. 1000). (6) Clic en el técnico de Producción abre su historial de OT. (7) Casillas para elegir técnicos de la imagen de WhatsApp (guardadas en el navegador). | El dueño pidió que cada área cierre lo suyo (jefe de patio, soldadura y bodeguero) y no se toque después; que Eddy Rodríguez (controlista) abra OT de cuadrilla; y poder revisar los ingresos. Se decidió: mecánica siempre aplica; soldadura y bodega solo si hay trabajos o repuestos; el botón final «Cerrar OT» sigue con el jefe de patio; reabrir un cierre con motivo; los ingresos solo los ve el maestro. |
| 127 | **REVISAR RASTREO**: pedido del dueño: los carros que no están vendidos (activo, sin chofer o parado) y no aparecen en Hunter, o no reportan hace más de 24 h, dicen REVISAR RASTREO (puede estar dañado el GPS). No se marcan venta, trámite, inhabilitado, baja, vendido ni montacargas; si la lectura de Hunter falla hace más de 3 h no se marca nada. Etiqueta y filtro en Flota y parados, aviso en la ficha, total en el recuadro de Hunter. Además, pedido del dueño: botón de ubicación en cada fila del listado de unidades (link en vivo sin entrar a la ficha; no sale si el carro no está en Hunter ni en vendidos o dados de baja). |
| 126 | **Ver un carro en vivo (Hunter)**: el dueño eligió el link en vivo de Hunter (antes que un botón con la última posición). Botón en la ficha del carro (Flota y parados); crea con `CrearLinkSeguimiento` un link de 4 horas, se reusa si hay uno vigente, se puede copiar. Solo maestro, gerente, supervisor, líder de taller y coordinador de flota; queda guardado quién lo pidió (`hunter_links`). Es lo único que crea algo dentro de Hunter. |
| 125 | **Km de Hunter automático**: Hunter entregó XService (guía v4.7.0). La tarea de SID (cada 5 min) llama una vez por hora, de 6:00 a 23:00, a `ConsultarActivo` (odómetro en metros de todos los carros); la base guarda la primera y última lectura de cada carro por día (`hunter_odometro`) y pasa el recorrido diario a `recorrido_hunter` (el mismo que llenaba el reporte pegado). Solo carros de Maestros → Vehículos (por nombre en Hunter, placa, chasis o código). No reemplaza el km de SID ni el odómetro real. Solo lectura: nunca se usa `ActualizarOdometro`. Usuario y clave en Cloudflare (`HUNTER_USUARIO`, `HUNTER_CLAVE`). |
| 124 | **Estado de flota en el conector de asistentes**: la vista de unidades (`v_vehiculos`) agrega estado del taller vs estado de SID, turno de hoy, chofer y hora del último cambio de flota; `ver_unidad` trae el bloque `flota`. Solo lectura. |
| 123 | **Bitácora compacta (espacio de Supabase)**: la base pasó el límite gratis (656 de 500 MB; la bitácora 574 MB, de ella 354 MB de carros y 46 MB de choferes por la sincronización de flota antes del 057/106). Decisión del dueño: no pagar Pro y no borrar. En carros y choferes la bitácora guarda solo los datos que cambiaron (más id, código, placa, cédula y nombres); las filas viejas se compactan con `compactar_bitacora()` por tandas: la primera de cada carro/chofer por día queda como foto completa (`compacta = false`), las demás solo con el cambio (`compacta = true`). Se reconstruye cualquier momento con foto del día + cambios (probado en `prueba_123.sql`). Ninguna fila se borra. Después `vacuum full bitacora_auditoria` devuelve el espacio. |
| 122 | **Baterías en transición**: la serie de la nueva se escribe al despacharla en la OT (si no estaba registrada se registra sola); la serie del casco es opcional (se toma la de esa posición o queda «sin serie»); la foto del casco también es opcional (sin foto no se pide su revisión para cerrar). Pedido del dueño: «hoy por hoy estamos en esa transición». |
| 121 | **Vendedor por cotización**: solo cobra comisión quien tiene rol o permiso Ventas (no maestro ni gerente); el maestro deja de salir como vendedor; el maestro o el gerente cambia el vendedor de cada cotización (o «sin vendedor») con motivo. | El dueño: «yo no soy vendedor, el único vendedor es Steven Acuña». Antes el vendedor era quien creaba la cotización. Se eligió poder elegirlo en cada cotización. |
| 120 | **Reingresos**: carro que vuelve con un trabajo del mismo sistema en 15 días; se carga a los técnicos del trabajo anterior; no cuentan preventivos ni siniestros; el jefe descarta con motivo. Se confirmó que días libres, vacaciones y permisos no bajan la utilización. | Pedido del dueño: medir la calidad del trabajo, no solo la cantidad. Se eligió «mismo sistema» para atrapar más casos y el descarte con motivo para no castigar fallas ajenas al taller. |
| 119 | **Baterías: carros de 2 baterías**: posición 1/2 de cada batería, cambio del par en una sola ventana (todo o nada), control por carro (lleva vs. registradas) y días en uso. |
| 118 | **Baterías: revisión de fotos**: el supervisor, maestro o gerente marca si la serie de cada foto (instalada y casco) coincide con la escrita; nadie revisa su propia foto; si no coincide se avisa al maestro y se pide foto nueva; la OT no cierra sin las dos revisiones en *Coincide*. |
| 117 | **Control de baterías por número de serie**: tablas `baterias` y `baterias_movimientos`; despacho en la OT con serie de la nueva y casco obligatorio (serie, estado y foto); foto instalada obligatoria para cerrar la OT; cascos con estado (reclamo, recargar, chatarra, salida); el kardex no deja sacar baterías a un carro por otro camino. |
| 116 | **Plan de compra: arreglo del precio del aceite** (salía $299.000): la ficha pide litros y el kardex lleva galones o tanques; ahora se convierte por el nombre del artículo, se usa el costo del kardex, se marcan líneas fuera de lo normal y no se cuentan los muy vencidos. SQL `116_plan_compra_unidades.sql`. |
| 115 | **El Hunter del tablero de costo por km alimenta el Registro de componentes**: pregunta del dueño «yo adjunto el Hunter en el costo por km, ¿no puedes usar ese mismo dato?». Al guardar el tablero, sus km pasan solos a los km diarios del kardex, solo de unidades existentes. SQL `115_km_hunter_desde_costo_km.sql`. |
| 114 | **Estados Inhabilitado, Dado de baja y Vendido** para las unidades: los pone una persona en Maestros → Vehículos y lo automático no los cambia; no entran al pronóstico ni al plan de compra; baja y vendido no salen para OT nuevas. SQL `114_estados_inhabilitado_baja_vendido.sql`. |
| 113 | **Parados en rojo en el Registro de componentes**: las unidades con parada abierta o estado parado del sistema de flota salen en rojo con la etiqueta PARADO y sus días, en la Matriz y en Flota y km, con tarjeta y botón *Parados*: no tienen recorrido y así se diferencian. Sin SQL. |
| 112 | **Inventario visual y plan de compra del mes**: Saldo actual con vista *Visual* (fluidos como tanques con capacidad real que suben y bajan solos cada 30 s; filtros por tipo, baterías y motores de arranque como dibujos con el stock debajo; clasificación por nombre corregible en `inventario_visual`). Compras → *Plan de compra del mes*: comprar lo que piden los cambios pronosticados de aceites y filtros del mes + seguridad (10 %) − saldo − ya pedido, con borrador, aprobación del maestro o gerente, solicitud ligada y comparación con lo que antes se compraba por mes y lo que de verdad salió. Baterías y arranques fuera del pronóstico por decisión del dueño. Ver 6 (Inventario visual) y 7.5. SQL `112_inventario_visual_plan_compra.sql`. |
| 111 | **Importar OT cerradas del Innova** (Maestros → Importar OT del Innova, solo maestro): Excel de trabajos del Innova → vista previa → OT *INN-n* entregadas con su fecha de cierre, trabajos asociados por código o nombre del tempario (o guardados tal cual en la cápsula oculta *Histórico Innova*), horas nominales del Innova y técnico según la equivalencia que el maestro elige una vez (`innova_tecnicos`). Precio solo como referencia. No duplica, no cierra llamados ni avisa. Ver 15.1. SQL `111_importar_innova.sql`. |
| 110 | **Producción en 2 imágenes (Mecánica y Soldadura)**: cada una con su promedio de utilización, carros atendidos y trabajos terminados de ese taller; técnicos de mejor a peor con *N trabajos · N carros* de ese taller junto al nombre (que ahora sale completo: imagen más ancha, 1400 px; si el nombre es muy largo se achica la letra y la etiqueta pasa a la segunda línea). La sección *No trabajaron en el período* dice el motivo: vacaciones, días enfermo (licencia médica), día libre, permiso, falta o sin turno; si no hay nada, *Sin registro de asistencia*. Los técnicos de *ambas* salen en las dos. SQL `110_produccion_imagen.sql` (solo lectura). | Pedido del dueño: una imagen por taller, nombres completos y saber por qué no vino cada uno. El motivo sale de `asistencia.estado` y, para los días sin asistencia registrada, de las `ausencias` aprobadas sin anular. La utilización es la general del técnico (no se parte por taller). La función 109 queda pero ya no se usa. |
| 109 | **Imagen de producción: carros y trabajos**: se quitaron los cuadros *Bien / Debe mejorar / Bajo*. En su lugar, arriba: **carros atendidos** (distintos) y **trabajos terminados** del taller en el período; junto a cada técnico, una etiqueta con *N trabajos · N carros*. SQL `109_produccion_trabajos_carros.sql` (solo lectura). | Pedido del dueño: lo que interesa ver es cuánto trabajo y cuántos carros sacó cada uno. Mismo criterio que las horas: trabajos terminados en el período, sin anular. Un trabajo compartido cuenta para cada técnico y una sola vez en el total; una OT sin carro no suma carros. Si el SQL 109 no está, la imagen sale sin esos números. |
| 108 | **Imagen de producción de técnicos para WhatsApp**: en Tableros → Producción por técnico, botón *Imagen para WhatsApp*. Arriba el promedio del taller y cuántos técnicos están en verde, amarillo y rojo; luego una fila por técnico, agrupados por taller (mecánica, soldadura, ambas) y de mejor a peor, con barra de color, raya de la meta y horas producidas de horas presentes (más faltas y atrasos). Los que no tuvieron asistencia van en una sola línea al final. Se descarga, se copia o se comparte. Sin SQL. | El reporte en PDF/Excel no se leía cómodo en el celular. Usa los mismos datos y límites del semáforo (`utilizacion_personal`, `semaforo_utilizacion_verde/amarillo`). |
| 107 | **Pantallas que no consultan si nadie las mira y vigilante**: Mensajes (cada 10 s), Solicitudes de flota (cada 60 s, que además dispara la sincronización con SID), Tablero del día, avisos y chat (cada 60 s) dejan de consultar cuando la pestaña está escondida o el celular con la pantalla apagada; al volver se actualizan al instante. La tarea de GitHub *Conexion con SID* revisa primero que la base responda (3 intentos) y, si no, queda en rojo y GitHub manda correo. Sin SQL. | Después de la saturación del 24-dic (estado *Unhealthy*, 220 de 332 pedidos con error). Una pestaña olvidada consultaba la base todo el día. El vigilante va dentro de la tarea de SID para no gastar minutos extra de GitHub. |
| 106 | **Menos trabajo para la base**: la sincronización automática de la flota solo escribe la unidad o el chofer que cambió (antes reescribía todas las unidades dos veces y todos los choferes en cada pasada: unas 750 filas cada 4-5 minutos); las alertas de actas se recalculan como máximo cada 15 minutos; la regla de días sin chofer de la cuadrilla, cuando la llama el servidor, cada 10 minutos (cuando la pide una persona, al instante). En Flota, la hora junto a la unidad ahora es el *último cambio desde flota*. | Supabase avisó que se agotaba el presupuesto de disco y hasta una consulta mínima daba *connection timeout*. Medido: una pasada sin cambios reescribía 750 filas y tardaba 254 ms; ahora 0 filas y 40 ms. Las 10 pruebas de flota, cuadrilla, actas y SID dan el mismo resultado que antes. |
| 105 | **Conteos de bodega rápidos**: la pantalla Conteos ya no baja todo el kardex (usa la lista de saldos, la lista de conteos con totales sumados en la base y solo las líneas del conteo abierto); al escribir un número se guarda y se relee solo esa línea (antes se recargaba todo el inventario en cada número); en el resto de Inventarios, después de guardar solo se vuelve a leer lo que cambió y la última foto queda en el equipo para verse al instante; la foto completa del kardex se baja una vez al día. | El dueño reportó que todo Inventarios y sobre todo los conteos seguían muy lentos después del 104. Con 60 000 movimientos y un conteo de 800 artículos: abrir Conteos 9 s → 1,8 s; guardar cada número 7,7 s → 0,4 s; volver a abrir 9,4 s → 1,8 s. Los totales de cada conteo salen iguales que antes (comprobado). |
| 104 | **Sistema más rápido**: la regla de seguridad de las OT ya no pregunta el rol del usuario por cada OT; reglas nuevas calculadas una vez por consulta; índices; cada pantalla se descarga al abrirla (programa inicial de 3,2 MB a 0,48 MB) y las más usadas se bajan por detrás; catálogos y kardex guardados en el equipo (se actualizan solos); listas largas pedidas todas a la vez. | El dueño reportó lentitud al abrir OT, actas y conteos. Con 10 000 OT de prueba la lista de OT cerradas tardaba 0,8–1,2 s solo en la base y ahora 1,5 ms; se comprobó que los 18 roles ven exactamente las mismas OT que antes. |
| 103c | Pantalla **Bitácora de cambios** (solo maestro): todas las entregas por fecha con lo que se añadió, se quitó y se arregló; buscador, filtros y Excel. No necesita SQL. | El dueño quiere ver en el sistema, en un solo lugar, la historia de los cambios. Los datos están en `src/lib/bitacora.ts` y cada entrega nueva agrega su línea arriba (regla en CLAUDE.md). |
| 103b | Aviso «El sistema no terminó de cargar» con botón para borrar lo guardado y recargar; el inicio de sesión también protegido contra errores; el 103 acepta funciones guardadas con saltos de línea de Windows. | Tras subir el 102 la página quedó en blanco en el sistema real (no se repitió con los datos de prueba: todas las pantallas de todos los roles abren bien). Lo más probable es una versión vieja guardada en el navegador; ahora el usuario tiene un botón en vez de una página en blanco. El 103 se detenía en producción porque la función de flota tenía saltos de línea \r\n. |
| 103 | Rol **Recursos humanos** con el módulo Choferes nuevos (proceso, agenda, registro con Excel, unidades separadas como camioncitos) y consulta de actas; el acta de entrega asigna al chofer nuevo y la de recepción deja la unidad sin chofer; la sincronización de flota ya no deshace lo que hizo el acta; permiso *Ver revisiones 360 de montacargas* para técnicos. | Pedido del dueño (16 puntos, puntos 12 y 13). Decisiones: proceso propuesto en 6 etapas con agenda (la encargada llevaba un Excel); «Asignado» solo por acta para que RRHH y control no se contradigan; la recepción siempre libera la unidad; en flota se guarda el último chofer reportado para cambiarlo solo cuando flota informa un cambio real; las revisiones 360 se dan por permiso (no por rol) para que los técnicos sigan con su rol. |
| 102 | Personitas: estado de los técnicos en vivo (trabajando, asignado, disponible, ausente) con foto y detalle de la OT y la unidad; producción por técnico con semáforo; asistencia, saldos y utilización con personitas; autocompletar al elegir técnicos, personas, OT y proveedor. | Pedido del dueño (16 puntos, puntos 8, 9, 11 y 15). Decisiones: la foto se guarda con las demás fotos (sin tabla nueva); los límites del semáforo son parámetros (85 % y 70 %); cada pantalla conserva *Ver como tabla*; el autocompletar deja oculta la lista de siempre para no cambiar el resto. |
| 101 | Bodega de soldadura con kardex propio (artículos con códigos propios, transferencias de bodega matriz como ingreso, despachos a OT y devoluciones), rol **bodeguero de soldadura** sin acceso a bodega matriz, compras con bodega de destino, y la pestaña Repuestos de la OT con dos espacios. | Pedido del dueño (16 puntos, puntos 1-3). Decisiones: es una copia del kardex solo para soldadura; lo comprado para soldadura entra a su kardex; el saldo de la bodega anterior pasa como saldo inicial y su historial queda de consulta. |
| 100 | OT de unidades paradas en rojo con filtro, revisión de 20 puntos del mecánico, marca de llanta al despachar, tiempo sumado, día por trabajo, novedad al pasar el estándar y OT de reparación para stock. | Pedido del dueño (16 puntos, tanda «OT primero»). Decisiones: la revisión de 20 puntos reemplaza del todo el control de calidad de mecánica; el exceso de tiempo se registra en el momento como novedad y cuenta cuando el jefe la aprueba; el ingreso a bodega de lo reparado lo hace el bodeguero desde la OT. |
| 099 | Conector MCP para asistentes de IA (ChatGPT): `/mcp` con OAuth por usuario del SOT, solo lectura, 7 herramientas, vista `v_trabajos_por_tecnico`. | Pedido de gerencia (ARI/DOTS): el asistente entra como el usuario y hereda sus permisos; estrictamente solo lectura desde el servidor; sin SQL libre ni datos personales; consultas incrementales por fecha de cambio. |

---

## 20. Pendientes conocidos

- **128:** el maestro debe dar a Eddy Rodríguez el permiso *Abrir OT de cuadrilla* (Maestros → Usuarios). Las OT abiertas al subir el 128 ya piden los cierres de área para cerrarse. Los ingresos se registran desde que se sube el 128.

- **Pedido de 16 puntos (100 a 103):** completo. Falta que el maestro cree el usuario de Recursos humanos (rol *Recursos humanos*) y dé el permiso *Ver revisiones 360 de montacargas* a Estuardo Ponce y Damián Jácome (Maestros → Usuarios).
- **Choferes nuevos (103):** pasar al sistema los choferes que hoy están en el Excel de RRHH (se puede hacer una carga si se comparte el formato del Excel) y revisar con RRHH la lista de documentos y los 90 días del período de prueba.
- **Personitas (102):** subir la foto de cada técnico (Estado de técnicos → tocar la persona → Poner o cambiar foto) y revisar con el jefe si los límites del semáforo (85 % y 70 %) son los correctos.
- **Bodega de soldadura (101):** crear el usuario del bodeguero de soldadura (Maestros → Usuarios, rol Bodeguero de soldadura) y revisar con él los códigos de los artículos que pasaron de la bodega anterior (salen con el código de bodega matriz; se pueden cambiar con el lápiz). Poner el mínimo de cada artículo.
- **Revisión de 20 puntos (100):** revisar con el jefe de taller el texto de los 20 puntos en Maestros → Listas (checklist de control de calidad, mecánica) y ajustarlos si hace falta.

- **Comisiones (061):** decidir si las líneas libres de ventas en la OT (que no tienen factura en el sistema) deben sumar a la venta del vendedor; hoy no cuentan. Decidir si se quitan los saltos de la tabla (tramos escalonados).
- **Montacargas (061):** crear los usuarios *Operador de montacargas* y *Supervisor de montacarguistas* y asignar cada equipo.
- **Montacargas (067):** poner a Damián el rol *Jefe de montacargas* y cargar el tempario en Maestros → Catálogo montacargas (con las horas estándar reales).
- Conectar el programa de **Google Drive** para las fotos (guía en `docs/fotos_google_drive/GUIA.md`) y luego poner `exigir_foto_repuesto_retirado = si`.
- Poner la especialidad **Fricción** al técnico de fricción, y en el catálogo de fricción el **precio de la pieza nueva** y el **artículo de la pieza reconstruida**.
- Llenar las **fichas técnicas** de todos los modelos (plantilla en Flota → Fichas técnicas) y revisar que la marca y el modelo estén escritos igual en todos los vehículos.
- Pedir a sistemas un **token** para la API de flota (hoy es abierta) y guardarlo como `FLOTA_API_TOKEN` en GitHub.
- **SID (073):** la API de integración respondió sin pedir clave (turnos con cédulas, celulares y fotos de los choferes). Pedir al programador que active `TALLER_INTEGRACION_API_KEY` y guardar esa clave como `SID_API_KEY` en Cloudflare.
- **Flota (074):** cuando el recuadro diga *Por internet (sin PC)*, apagar o retirar la PC de la oficina (ya no se necesita).
- **Validar con contabilidad** los porcentajes de retención.
- Enlazar las 48 tareas del plan preventivo con su trabajo del tempario (Maestros → Planes preventivos); mientras no estén enlazadas entran a la OT como hallazgos.
- Corte definitivo del kardex anterior (importación final).
- Rotar las claves después de entregar el sistema a un desarrollador.
- **Avisos al celular:** poner `VAPID_PUBLICA`, `VAPID_PRIVADA` y `AVISOS_CLAVE` en Cloudflare y crear el webhook en Supabase (`docs/AVISOS_CELULAR.md`), primero en pruebas.
- **Conector de asistentes (099):** crear `MCP_CLAVE` en Cloudflare antes de conectar ChatGPT. Más adelante, si se pide, herramientas de escritura con aprobación (hoy es solo lectura).
- **Subir por GitHub web:** los archivos y carpetas cuyo nombre empieza con punto (`.github/`, `.gitignore`, `.env.ejemplo`) **no se suben** al arrastrar. Se crean a mano con *Add file → Create new file* escribiendo la ruta completa. Por eso el conector usa `functions/_middleware.js` en vez de una carpeta `.well-known`.
