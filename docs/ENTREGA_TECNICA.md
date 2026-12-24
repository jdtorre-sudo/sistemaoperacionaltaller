# Entrega técnica · Sistema de Gestión del Taller Distrilógico

Documento para el desarrollador que va a mantener el sistema o integrarlo al sistema de la empresa. Explica cómo está armado, dónde está cada cosa, cómo levantar una copia, cómo probar y por dónde conviene integrarlo.

Documentos que acompañan a este:

| Documento | Qué tiene |
|---|---|
| `referencias/especificacion_v1.md` | La especificación funcional acordada con el usuario: módulos, roles y decisiones de negocio. |
| `LEEME.md` | Manual de instalación y de uso, paso a paso, escrito para el usuario no técnico. |
| `docs/DICCIONARIO_DATOS.md` | Las 118 tablas con cada columna y su significado. Se genera desde la vista `v_diccionario_datos`. |
| `referencias/*.html` | Maquetas originales del usuario: soldadura, portal del técnico y kardex de bodega. Son la referencia visual obligatoria. `kardex_bodega.html` es además la fuente de los cálculos del kardex. |

---

## 1. Qué es

Es una aplicación web (PWA) para el taller de mecánica y soldadura de la flota. Funciona en PC, tablet y celular y se instala como app. Tiene estos módulos:

| Módulo | Qué hace |
|---|---|
| **Órdenes de trabajo (OT)** | La OT se llena por segmentos: 1 recepción, 2 solicitud del chofer, 3 hallazgos, 4 mecánica, 5 soldadura, 6 repuestos, 7 terceros, 8 observaciones de técnicos. Después vienen el control de calidad, el acta de entrega con firmas y el cierre con costos. |
| **Ambientes Mecánica / Soldadura** | Cápsulas por componente, con la secuencia elemento → intervención (tiempo estándar) → datos. Los datos son cantidad, complejidad, técnicos (con reparto de horas) y observación. Desde aquí también se registran imprevistos y trabajos no realizados. |
| **Bodega / Inventarios** | Es el kardex completo. El despacho a la OT genera la salida sola. Incluye conteos, cierre mensual, componentes con pronóstico de preventivos (km de Hunter), compras históricas, herramientas y pérdidas. |
| **Compras** | Flujo: solicitud → cotizaciones → aprobación → número de OC de Alpwin → recepción (entra sola al kardex) → factura. La persona de compras aprueba hasta $500; por encima aprueba solo el maestro. |
| **Actas de unidades** | El controlista registra la entrega y la recepción de cada unidad al chofer: accesorios, llantas por posición, daños y firmas. La recepción se compara con la última entrega: los accesorios perdidos generan descuentos y los daños y llantas pasan como hallazgos a la OT. |
| **Rescates en ruta** | Orden de rescate (RC): técnicos asignados, bitácora que escribe el técnico, repuestos despachados y liquidados (lo no usado vuelve al kardex), cierre con horas reales y OT si va al taller. |
| **Portal de proveedores** | El proveedor (rol `proveedor`) cotiza lo que se le invita, envía proformas propias, informa el avance y sube su factura (XML). Tablero de pendiente por facturar para maestro y compras. |
| **Gestión de personal** | Turnos, feriados, asistencia diaria y novedades. Vacaciones, días libres y permisos, con sus saldos. Calendario del taller y utilización. |
| **Tableros y reportes** | Indicadores de taller, producción por técnico, mecánica (costo por km y preventivos), soldadura (gasto por causa, zona y edad; fabricar o comprar), bodega y clientes (conciliación de unidades rentadas). |
| **Portal del técnico** | Perfil, trabajos asignados, historial, producción estándar, calendario y licencias, y contactos. |
| **Maestros** | Catálogos, técnicos, vehículos, choferes, clientes, proveedores, tarifas, turnos, feriados, listas, parámetros, usuarios y permisos, y exportación. |

**Roles:**
- `maestro`: puede todo.
- `supervisor`: opera las OT y gestiona el personal.
- `bodega`: kardex y despachos.
- `compras`: el módulo de compras.
- `controlista`: actas de entrega y recepción de unidades; no ve OT, bodega ni costos.
- `proveedor`: solo el portal de proveedores. `rol_actual()` devuelve null para él (no pasa ninguna regla de lectura) y la función `antes_de_cada_consulta()` (pre-request de PostgREST, `pgrst.db_pre_request`) le bloquea toda la API salvo `/rpc/portal_*` y su propia ficha en `/usuarios`.
- `tecnico`: solo lo suyo y no ve costos.

**Permisos extra**, que se suman a una persona: `bodega`, `aprobar_ajustes`, `gestion_personal`, `ver_costos`, `editar_catalogos`, `compras`, `actas`, `aprobar_cambios_bodega`.

---

## 2. Arquitectura

```
Navegador (React SPA, PWA)
   │  supabase-js: login, tablas, vistas y funciones (RPC)
   ▼
Supabase ── Auth (usuarios) ── PostgREST (API REST automática) ── PostgreSQL 17
   ▲                                                      │
   │ Cloudflare Pages Functions (/api/*)                  │ GitHub Actions
   │   usuarios.js  crear usuario / cambiar contraseña    │   respaldo-semanal.yml → pg_dump + CSV → Google Drive
   │   respaldo.js  pide un respaldo manual a GitHub      │   mantener-activo.yml  → evita la pausa del plan gratis
   │   fotos/[[ruta]].js  fotos en R2 (no activado)
   │   avisos.js  avisos al celular (Web Push; lo llama el webhook de Supabase)
Cloudflare Pages (hosting del build estático `dist/`)
```

- **Frontend:** React 18, Vite 6, TypeScript 5, Tailwind 3 con la paleta “industrial” de las maquetas y vite-plugin-pwa.
  - Excel: `xlsx`. PDF: `jspdf` y la ventana de impresión del navegador. Firmas: `signature_pad`. Caché sin conexión: `idb-keyval`.
- **Backend:** no hay servidor propio. Toda la lógica de negocio vive en PostgreSQL:
  - las validaciones, los estados y la numeración;
  - el kardex y las aprobaciones;
  - los permisos, con Row Level Security.

  La app escribe casi siempre llamando funciones `security definer` (RPC), no tablas directas.
- **Cloudflare Pages Functions:** solo para lo que necesita la clave secreta de Supabase, que es crear usuarios y cambiar contraseñas. La autorización se verifica con la sesión del propio usuario, llamando `rpc/es_maestro` con su JWT.

### Cuentas y servicios

Las cuentas están todas a nombre del usuario.

| Servicio | Uso | Notas |
|---|---|---|
| GitHub `jdtorre-sudo/sistemaoperacionaltaller` (rama `main`) | Código en producción | Cloudflare publica automáticamente cada cambio en `main`. |
| Supabase | Base de datos, Auth y API | Plan gratis. Claves nuevas: `sb_publishable_…` y `sb_secret_…`. |
| Cloudflare Pages | Hosting y Functions | Build `npm run build`, salida `dist`. |
| Google Drive + Apps Script (`herramientas/google_drive_respaldo.gs`) | Destino de los respaldos | Opcional. |

> **Historial de desarrollo:** el sistema se construyó en otro repositorio (`juandiegotorresotomayor-dot/taller-distrilogico`, rama `claude/sweet-ride-e4l15n`), con un commit por fase. El usuario sube a producción los archivos cambiados a mano, desde el navegador. Al tomar el proyecto, conviene unificar todo en un solo repositorio con flujo normal de git (ramas y pull requests).

### Variables de entorno

| Dónde | Variable | Valor |
|---|---|---|
| Cloudflare (build) | `VITE_SUPABASE_URL` | Project URL |
| Cloudflare (build) | `VITE_SUPABASE_ANON_KEY` | clave **publishable** (pública) |
| Cloudflare (build) | `NODE_VERSION` | `22` |
| Cloudflare (Functions) | `SUPABASE_URL` | Project URL |
| Cloudflare (Functions) | `SUPABASE_SERVICE_ROLE_KEY` | clave **secret**, tipo *Secret* |
| Cloudflare (Functions, opcional) | `GITHUB_TOKEN`, `GITHUB_REPO` | para el botón “Hacer respaldo ahora” |
| GitHub Actions secrets | `SUPABASE_DB_URL`, `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `DRIVE_SCRIPT_URL`, `DRIVE_SCRIPT_TOKEN` | respaldos y keep-alive |

---

## 3. Estructura del repositorio

```
base_de_datos/   Scripts SQL numerados (001…019) + INSTALAR_TODO.sql (generado) + 900_datos_ejemplo.sql
functions/api/   Cloudflare Pages Functions
functions/mcp.js, functions/oauth/, functions/_middleware.js, public/_routes.json   Conector MCP (asistentes de IA); lógica en lib_servidor/mcp.js
src/
  lib/           Lógica sin pantalla: cliente Supabase, sesión, catálogos, OT, kardex (motor.ts), personal, tableros, compras
  components/    Piezas reutilizables (ui.tsx, TablaKardex, Tableros, FirmaPad, Diagrama, ot/*)
  paginas/       Una por pantalla o módulo; inventario/ con las pestañas del kardex
pruebas/         Pruebas SQL y de navegador (Playwright) + entorno local que imita Supabase
referencias/     Especificación y maquetas originales
docs/            Diccionario de datos y este documento
herramientas/    Apps Script de Google Drive (respaldos)
.github/         Workflows de respaldo y keep-alive
```

**Archivos clave del frontend:**
- `src/lib/sesion.tsx`: sesión y permisos (`tiene()`, `puede()`). Replica la regla de `tiene_permiso()` de la base.
- `src/lib/menu.ts`: el menú por rol.
- `src/App.tsx`: las rutas, con HashRouter.
- `src/lib/catalogos.ts`: catálogos en caché (IndexedDB) con versión.
- `src/lib/cola.ts`: cola sin conexión para la apertura de OT y las actas. Se reenvía al volver la red, sin duplicar, porque usa `id_local`.
- `src/lib/motor.ts`: el **motor del kardex**, portado de `referencias/kardex_bodega.html`. Calcula sobre una “foto” de la base: saldos, cierres, despachos, componentes, pronóstico de preventivos y reportes. Se verificó contra el kardex original con datos reales (476 filas de pronóstico, 307 sugerencias y saldos idénticos). **No cambie sus cálculos sin volver a compararlo.**

---

## 4. Base de datos

### Orden de los scripts

| Script | Contenido |
|---|---|
| 001–006 | Sistema anterior (actas de entrega y recepción, OT simple). Se conservan sus datos. |
| 007 | Unificación de la Fase 1: roles, permisos, `tiene_permiso()`, maestros y RLS de todas las tablas. |
| 008 | Lo propio de Supabase: trigger `tg_nuevo_usuario_auth` (crea la ficha en `usuarios` al registrarse en Auth; nace inactiva). |
| 009–011 | OT por segmentos, ambientes y tempario de mecánica. |
| 012 | GRANTs a `authenticated`. **Los proyectos nuevos de Supabase no los traen por defecto.** |
| 013–015 | Inventarios y kardex: importación, bodega y despacho a la OT, conteos, cierre, componentes y Hunter. |
| 016 | Terceros, control de calidad, acta de entrega, cierre y costos. |
| 017 | Gestión de personal. |
| 018 | Tableros, portal del técnico, contactos y fecha de compromiso de la OT. |
| 019 | Compras y rol `compras`. |
| 021 | Fase 9: servicio de reparación, factura con XML y OC de Alpwin, aprobación de cambios de bodega, control de saldo, rescates, portal de proveedores y pendiente por facturar. Configura el pre-request de PostgREST para el rol proveedor. |
| 022 | Fase 10: caja chica (fondo, tope por gasto, gastos con XML, vales con rendición, reposición aprobada por el maestro). Los repuestos e insumos entran al kardex con `origen = 'caja'`. |
| 023 | Fase 11: rol `lider_taller` con `usuarios.taller` (reglas por trigger `t6_lider_taller` en las tablas de la OT), bodega de soldadura (`bodega_soldadura`, kardex `origen = 'transferencia'`, consumos al costo de la OT), horas extras (`horas_extras`, validación del maestro) y nómina (`tecnicos_nomina`, `nominas`, `nomina_lineas`; solo el maestro). |
| 024 | Fase 12: roles `gerente` y `ventas`; ventas (`lineas_venta`, `ventas_cotizaciones`, precio = costo ÷ (1 − margen)); flota (`parados`, `parados_seguimiento`, estado `disponible`, `ficha_vehiculo`); cuadrilla (`cuadrilla_recorridos`, `cuadrilla_revisiones`); tablero del día (`tablero_dia`, `llamados_taller`); cartera (`cartera_documentos`, `cartera_planes`, `retenciones_config`, `sincronizar_cartera`). |
| 025 | Fotos: cualquier usuario interno registra y corrige sus fotos en `archivos`. |
| 026 | Fase 13: ficha técnica (`componentes_ficha`, `fichas_mantenimiento`, `fichas_mantenimiento_items` con excepción por vehículo, vistas `v_ficha_tecnica` y `v_fichas_modelos`, `cargar_fichas_mantenimiento`); análisis de compras (`analisis_compras`, `historial_precios_articulo`, `gasto_compras`, `aplicar_minmax`); `ve_kardex()` incluye a compras (solo lectura). El cálculo de cuánto pedir está en `src/lib/analisisCompras.ts`. |
| 027 | Taller de fricción: `friccion_trabajos`, `friccion_ordenes` (FR), `friccion_insumos`; especialidad `friccion` (trigger deja la nómina sin bono); kardex `origen = 'friccion'`; `v_ot_costos` suma la columna `friccion`; `tablero_friccion`. |
| 028 | Contraseñas: `usuarios.clave_cambiada_en/por`, parámetro `permitir_cambio_clave`, `puede_cambiar_mi_clave()`, `registrar_cambio_clave()`. La función `/api/usuarios` tiene la acción `mi_clave` (verifica la actual con el login de Supabase y cambia con la clave secreta). |
| 029 | `antes_de_cada_consulta()` deja al proveedor usar `puede_cambiar_mi_clave` y `registrar_cambio_clave`. |
| 030 | `ventas_cotizacion_lineas` con anulación: al editar una cotización las líneas anteriores se anulan (antes se intentaba borrar y la regla de no borrar lo impedía); `v_ventas_lineas`, totales y `tablero_ventas` usan solo las vigentes. |
| 031 | Ventas: estado `finalizada` con `guia_syscompsa` (única), `correo_descuento`, `finalizada_en/por`; `finalizar_venta()`; parámetro `venta_correo_descuento`; tablero cuenta las finalizadas. |
| 032 | Ventas: `ventas_tarifas` (precio de la hora por taller, por defecto) y `ventas_tarifa_margenes` (márgenes propios por línea); `clientes.tarifa_id`, `ventas_cotizaciones.tarifa_id`; mano de obra = horas × precio de la hora (sin margen); `precios_venta(cliente, items)`; `reporte_ventas()` con costo de venta, utilidad y desgloses. |
| 033 | `proveedores.nombre_comercial`; `compras_solicitudes.proveedor_id` + `asignar_proveedor_solicitud()`; `bodega_controlistas` (transferencia/consumo/devolución; el consumo exige `vehiculo_id` y liga la OT abierta) con `transferir_a_controlistas`, `consumir_controlistas`, `devolver_de_controlistas`, `anular_mov_controlistas`, `v_bodega_controlistas`, `v_saldos_controlistas`; `ordenes_trabajo.revision_por/revision_en` + `guardar_revision_ot()` (técnico y líder); `piezas_entre_unidades` (por_reponer/repuesta/no_se_repone) con sus funciones y `v_piezas_entre_unidades`; `salidas_syscompsa(desde, hasta)` y `marcar_s3_masivo(ids, s3)`; `v_ot_costos` suma el consumo de controlistas. |
| 034 | `facturas_adjuntos` (PDF en base64 y XML en texto por invitación; reemplazo = anular); `portal_factura` acepta `pdf` y `xml_archivo` y exige al menos uno; `adjuntos_factura(uuid[])`, `ver_factura_adjunto(uuid)`, `portal_mis_adjuntos()`, `portal_ver_adjunto(uuid)`; `tg_auditoria` ya no copia la columna `contenido` a la bitácora. |
| 035 | `cartera_documentos.oc_numero`, `invitacion_id` y estado `por_gestionar`; `_falta_cartera()` ('revision' u 'oc'); `sincronizar_cartera()` trae también las facturas del portal por revisar, anula las rechazadas, copia la OC del origen y mueve entre `por_gestionar` y `pendiente`; `poner_oc_cartera()`; `programar_pagos` y `registrar_pago_cartera` rechazan lo que está en gestión; `v_cartera` con `oc_numero`, `invitacion_id`, `falta`; `tablero_cartera` con `por_gestionar` y `documentos_gestion`. Al instalar, lo pendiente sin OC pasa a gestión. |
| 036 | `_invitacion_adjudicada()` ahora compara el proveedor de la cotización elegida (no el id de la cotización del portal); `_asegurar_adjudicadas(proveedor)` crea la invitación de lo adjudicado sin invitación y liga la cotización elegida; `portal_actualizar()` la corre al abrir el portal; al instalar se corre para todos los proveedores. |
| 037 | `compras_solicitudes.solicitud_origen_id`; `compras_lineas.cantidad_cancelada/cancelado_motivo`; tabla `compras_devoluciones`; `_recibido_linea`, `_pendiente_linea`; `_estado_recepcion` y `recibir_compra` con lo devuelto y lo cancelado; `v_compras_lineas` con `cancelado`, `devuelto`; `cerrar_pendiente_compra`, `devolver_a_proveedor`, `nota_credito_devolucion`, `adjudicar_por_linea` (divide la SC; aprobación por el total); trigger `t5_lineas_con_cotizacion` (solo para usuarios del sistema). Pantalla `/tempario` (solo lectura de `intervenciones` y `complejidades`). |
| 038 | Tabla `ventas_cotizacion_ediciones` y vista `v_ventas_ediciones`; `guardar_cotizacion_venta` deja al maestro editar cotizaciones enviadas, aceptadas, rechazadas o facturadas (no finalizadas) con `motivo_edicion`, sin cambiar su estado ni su aprobación, y registra la edición. |
| 039 | Parámetro `minutos_bloque_trabajo` (30); `ot_trabajos.modo_horas` (`bloques` por defecto para los nuevos; los existentes quedan `tempario`) y `horas_tempario`; `tg_ot_trabajo` en modo bloques usa `horas_unitarias` = bloque, cantidad entera (0 = sin tiempo; no se termina sin tiempo) y sin complejidad; `ot_trabajos_cantidad_check` permite 0 solo en bloques; `v_ot_trabajos` recreada. Pantalla: la cápsula solo asigna (`FormTrabajo` con `bloque` y `sinTiempo`, hook `useBloqueTrabajo`); el tiempo se pone en `TablaTrabajos` (`onTiempo`, −/+). |
| 040 | `abrir_ot` acepta `hallazgos` [{descripcion, taller}]; `registrar_hallazgo_ot(ot, descripción, taller)` (operar_ot, técnico asignado o líder); los hallazgos ya no se aprueban (`pendiente` = por atender, `aprobado` = atendido). Pantalla: segmentos 2 y 3 dentro del 1 (`data-chofer`, `data-hallazgos`); pieza entre unidades con buscador del kardex (`articulo_id`) o línea libre. |
| 041 | `vehiculos`: `externo_id` (único), `estado_flota`, `estado_flota_label`, `observaciones_flota`, `es_fga`, `tiene_rastreo`, `asignado_logistica`, `tipo_combustible`, `turno_hoy`, `sincronizado_en`; `conductores`: `externo_id`, `telefono_wa`, `sincronizado_en`; tabla `flota_sincronizaciones`; `sincronizar_flota(p jsonb, origen)` (tarea automática por conexión directa, o el maestro). Workflow `.github/workflows/sincronizar-flota.yml` (cada hora 06–22 Ecuador; secretos `SUPABASE_DB_URL`, `FLOTA_API_URL`, `FLOTA_API_TOKEN` opcional; hasta 3 intentos de 4 min, quita espacios de la dirección y muestra el código HTTP y el tiempo de respuesta). Pantalla: `SincronizacionFlota` en Flota y botón de WhatsApp. |
| 042 | `tecnicos.tipo_personal` ('tecnico' \| 'administrativo', especialidad opcional); `_personal_de_usuarios()` + trigger `t7_usuario_personal` (ficha A01… para usuarios activos que no son proveedor, técnico ni líder); `_calcular_nomina` y `utilizacion_personal` filtran `tipo_personal = 'tecnico'`. `ot_trabajos.horas_registradas`, `excede_sin_novedad` (tope: tempario si se pasa sin imprevisto aprobado del trabajo; trigger `t8_recalcula_trabajo` en `ot_imprevistos`); `v_ot_trabajos` recreada. `registrar_acta_entrega`: checklist + una firma, km/combustible/recibe opcionales, pasa a `control_calidad`. Chat: `chat_mensajes`, `chat_lecturas`, `chat_permitido`, `_canal_dm`, `chat_enviar`, `chat_marcar_leido`, `chat_anular`, `chat_conversaciones()`, vista `v_chat_mensajes`. Pantallas: `SelectorPersona`, `/mensajes` (`src/paginas/Mensajes.tsx`, `src/lib/chat.ts`), foto en `MisTrabajos`, acta en `Cierre.tsx`, *Descargar usuarios actuales* en `Usuarios.tsx`. |
| 043 | Chat con proveedores: `_chat_mi_rol()` (rol incluido proveedor; `rol_actual()` lo excluye), `_chat_atiende_proveedores(u)` (maestro, gerente, compras o permiso extra compras), `_chat_par_valido(a,b)`, `_chat_otro(canal, yo)`; nuevas `chat_permitido`, `chat_enviar`, `chat_conversaciones` (campo `empresa`; sin General para proveedores); `antes_de_cada_consulta` permite al proveedor `/rpc/chat_*` y `/v_chat_mensajes`. Pantalla: Mensajes para todos los roles, botón *Escribir a compras* en el portal. |
| 044 | Compras por tipo: `compras_lineas.tipo` (+ trigger `t0_tipo_linea` que pone el de la SC; relleno de las líneas viejas), `guardar_solicitud_compra` y `adjudicar_por_linea` ajustadas para el tipo; `proveedores.vende text[]` (vacío = sin clasificar); `proveedor_invitaciones.tipos text[]` (null = todas); `invitar_proveedores(..., p_tipos)` (suma tipos si ya estaba invitado; valida que la SC tenga esos tipos); `portal_inicio` filtra líneas por tipo y devuelve `tipo`/`tipos`; `portal_cotizar` rechaza precios fuera de los tipos; `v_compras_lineas` con `tipo`. Pantallas: tipo por línea en la SC, *Qué vende* (campo de varias opciones en Maestros), invitar por tipo, tipo en el portal. |
| 045 | Invitar por línea: `proveedor_invitaciones.lineas uuid[]`; `_lineas_de_invitacion(inv)` (líneas que ve hoy; null = todas); `invitar_proveedores(..., p_tipos, p_lineas)` (valida que las líneas sean de la SC; al reinvitar suma y deja lista de líneas); `portal_inicio` y `portal_cotizar` filtran también por `lineas`; `adjudicar_por_linea` limpia tipos/lineas de la invitación que pasa a la SC nueva. Unidad por línea: `compras_lineas.vehiculo_id` (relleno con la de la SC), `guardar_solicitud_compra` y `adjudicar_por_linea` la guardan; `_compra_tipo_de_lineas(sol)` + disparador `t9_tipo_de_lineas` ponen el tipo de la SC (reparación si alguna; si no, el más repetido) y su unidad (si es una sola); `v_compras_lineas` con `vehiculo_id`, `vehiculo_codigo`. Pantalla: lista de líneas con visto en *Invitar proveedores*; en la SC se quita el tipo general y cada línea tiene *Para qué unidad*. |
| 046 | Adjudicar parcial: `adjudicar_parcial(p_solicitud, p_asignacion, p_comentario)`; cada línea con `cotizacion_id` o `accion` = `pendiente` (pasa a SC nueva *cotizando* con `solicitud_origen_id`, copia de cotizaciones con precio e invitaciones que veían esas líneas) o `rechazar` (anulada con motivo); luego `elegir_cotizacion_compra` (una cotización) o `adjudicar_por_linea` (varias). Pantalla: *Elegir* con precios faltantes abre la elección por línea; columna *Sin proveedor* (Pendiente / Rechazar) y motivo. Recepción: visto *Llegó* por ítem (solo pantalla). |
| 047 | Avisos: tablas `notificaciones` (dedupe por `clave` sin leer, índice único parcial) y `notif_suscripciones`; `_permiso_de(usuario, permiso)` generado desde `tiene_permiso`; disparadores `t9_avisos` en `compras_solicitudes`, `proveedor_invitaciones`, `compras_cotizaciones`, `ot_cotizaciones` (solo si actúa el proveedor), `chat_mensajes`, `chat_lecturas` y `ordenes_trabajo`; RPC `mis_avisos`, `marcar_avisos_leidos`, `guardar_equipo_avisos`, `quitar_equipo_avisos` (abiertas al proveedor en `antes_de_cada_consulta`). Web Push: `functions/api/avisos.js` (GET clave pública; POST del webhook con `x-clave-avisos`, cifrado aes128gcm RFC 8291 y VAPID ES256 con WebCrypto, sin dependencias), `public/avisos-sw.js` importado por el service worker (`workbox.importScripts`). Variables Cloudflare: `VAPID_PUBLICA`, `VAPID_PRIVADA` (Secret), `AVISOS_CLAVE` (Secret). |
| 048 | Tablero costo por km (solo maestro): tabla `tablero_costo_km` (fila única, `datos_gz` = JSON gzip en base64, sin auditoría por tamaño), `costo_km_leer()` y `costo_km_guardar(p_datos_gz, p_bytes)` con `es_maestro()`. Pantalla `src/paginas/CostoKm.tsx` muestra `public/costo-km.html` en un iframe y le expone `window.costoKm = { leer, guardar }` (CompressionStream). El HTML es el del dueño con el bloque `<script id="db">` vacío y cambios mínimos en `loadState`, `persist` y `saveNow` (si hay `window.parent.costoKm` usa la base; abierto suelto funciona como antes). Para convertir una versión nueva del HTML: vaciar `#db` y repetir esos cambios. `costo-km.html` va en `navigateFallbackDenylist`. |
| 049 | Tablero costo por km: `costo_km_codigos_inventario()` (solo maestro) devuelve los códigos de artículos CONTABLES no anulados del kardex. `public/costo-km.html` los carga en `INV` (vía `window.parent.costoKm.codigosInventario`); en `ocClass`, con regla por partida, CC genérico = `INV. RECIBIDO` solo si el código está en `INV`; si no, gasto según `t10` (correctivo/preventivo/lavado; llantas aparte). Sin códigos (o HTML suelto) = regla anterior. |
| 050 | Medida de las líneas de compra: `_medida_compra(text)` lleva a `UND`/`LT`/`GL`; trigger `t1_medida` (insert o cambio de `unidad` en `compras_lineas`) normaliza y rechaza otra medida, salvo una que ya exista en líneas viejas (copias al adjudicar parcial). Pantalla: `select` Medida con `MEDIDAS_COMPRA` (`src/lib/compras.ts`). |
| 051 | Inhabilitar códigos: `articulos.inhabilitado/_motivo/_por/_en`, `inhabilitar_articulo(id, motivo)`, `habilitar_articulo(id)` (bodega o maestro); triggers `t2_inhabilitado` en `movimientos_inventario` (salvo ajustes) y `compras_lineas`; `v_saldos_articulo` suma las columnas al final. Conteo con corte: `inv_tomas.corte`; `registrar_conteo_toma` usa el saldo al corte; `aprobar_toma` recalcula al corte antes de ajustar. `_cargar_conteo_formal(jsonb)` (solo editor SQL). En pantalla `leerSaldos()` omite inhabilitados salvo `leerSaldos(true)` (Inventarios). Datos del conteo real en `051b_…_PRIVADO.sql`, fuera del repositorio. |
| 052 | Actas al chofer por enlace: política `archivos_subir_actas_pdf` (insert en `archivos/actas_pdf/%` con permiso `operar_ot` o `actas`) y límite del bucket `archivos` a 2 MB. La ficha del acta sube el PDF y crea un enlace firmado (`createSignedUrl`, 30 días) que va en el mensaje `wa.me/<tel>?text=`. El simulador de pruebas imita `/storage/v1/object/sign`. |
| 053 | Próximo cambio de aceite en el acta: `actas_entrega/actas_recepcion.proximo_aceite_motor/_caja`; `vehiculos.proximo_aceite_motor/_caja` + `_acta` + `_en` (último, solo si el acta es la más reciente). `_acta_proximo_aceite(tipo, acta, p)` valida (> lectura) y guarda; se añade a `registrar_acta_completa` con parche dinámico (`pg_get_functiondef`). La ficha del vehículo los toma de `to_jsonb(v)`. Prueba: `prueba_053.sql` y `prueba_fase8.cjs`. |
| 054 | Km diario automático: tabla `odometro_diario(fecha, vehiculo_id, km)` (RLS: solo lectura), trigger `t9_odometro_diario` (after insert/update of `lectura_actual` en `vehiculos`, guarda el mayor del día en hora de Ecuador), punto de partida con la lectura de hoy, vista `v_odometro_diario(id, fecha, codigo, km)`. `cargarFoto()` la combina con `recorrido_hunter` en `combinarRecorrido()`. Prueba: `prueba_054.sql`. |
| 055 | `aplicar_reglas_comunes()` solo pone `t1_columnas_comunes` y `t9_auditoria` en tablas con columna `creado_por` (y las quita de las demás al correr). Mismo criterio en los bucles de 003 y 007. Arregla “record new has no field creado_por/creado_en” al aprobar compras y al subir el km. Prueba: `prueba_055.sql`. |
| 056 | Flota desde la PC: tabla `flota_claves_pc` (bcrypt, RLS sin políticas, una activa), `generar_clave_flota_pc()` (maestro o editor SQL; devuelve la clave una vez), `estado_clave_flota_pc()`, `sincronizar_flota_pc(p, clave)` (solo `service_role`) → `sincronizar_flota(p, 'pc')`; origen `pc` en `flota_sincronizaciones`. Cloudflare `functions/api/flota.js` (POST, encabezado `X-Clave-Flota`, usa `SUPABASE_URL` y `SUPABASE_SERVICE_ROLE_KEY`). Programa Windows en `pc_sincronizar_flota/` (PowerShell 5.1+, tarea programada horaria 06–22 + al iniciar sesión, datos con DPAPI, `registro.txt`). Pantalla: `ClavePc` en `SincronizacionFlota`. Pruebas: `prueba_056.sql`, `prueba_056.mjs` (función de Cloudflare contra PostgREST), `prueba_056.cjs`. |
| 065 | `065_receta_elegir_trabajo.sql`: `cargar_receta_preventiva(p)` acepta `intervencion_por_tarea` (valida trabajo activo de mecánica) y `recordar_enlaces` (actualiza `planes_mantenimiento_tareas.intervencion_id` solo con `editar_catalogos`); devuelve `enlaces`. `components/ot/Receta.tsx`: lista del tempario por tarea sin enlace (`data-trabajo-tarea`, ★ sugeridos), técnico por tarea, aviso de trabajo repetido (`data-trabajo-repetido`), casilla `data-recordar-enlaces`. |
| 066 | `066_receta_tarea_es_trabajo.sql`: `_trabajo_de_tarea_plan(tarea)` (interna, sin permiso para la app) crea/reusa en “Lubricación / preventivo” (mecánica) un trabajo con el nombre de la tarea en mayúsculas (grupo PREVENTIVO, 0,5 h) y lo enlaza; enlaza todas las tareas activas; `cargar_receta_preventiva` usa `coalesce(elegido, enlazado, _trabajo_de_tarea_plan)` → ya no salen hallazgos. `Receta.tsx`: sin lista del tempario ni casilla de recordar; técnico por cada tarea marcada. Se quita `prueba_065.cjs`. |
| 067 | `067_permisos_lineas_montacargas.sql`: nuevo permiso extra `lineas_ot` (regla `usuarios_permisos_extra_check`); `tiene_permiso`/`_permiso_de`: ventas y gerente con `lineas_ot`, supervisor sin `montacargas` (se copia una vez a `permisos_extra` de los supervisores activos); `guardar_linea_venta_ot`, `anular_linea_venta_ot` y `precio_linea_libre` piden `lineas_ot`; política `leer` de `ot_lineas_ventas` incluye `lineas_ot`; `registrar_inspeccion_mc` avisa con `_notificar_permiso('montacargas')`. Front: `formato.ts`, `tipos.ts`, `sesion.tsx` (POR_ROL), `OrdenDetalle.tsx`, `LineasVentas.tsx`, `Usuarios.tsx` (ventana `PermisoAVarios`, `data-permiso-varios`). **Ambiente de montacargas:** rol `jefe_montacargas` (operar_ot + montacargas; puede `asignar_operador_mc`); supervisor sin `montacargas` por rol; `sistemas.equipo` (camion/montacargas); `ve_ot_de(vehiculo)` en la política `leer` de `ordenes_trabajo`; trigger `t6_ambiente_ot` (`tg_ambiente_ot` → `_chequear_ambiente_ot`) en `ordenes_trabajo` y tablas de la OT, que además valida el tempario del trabajo; `v_ot_lista.es_montacargas`. Front: `lib/ot.ts` (`ambienteOT`), `NuevaOrden.tsx` (vehículos por ambiente), `Ambiente.tsx` (cápsulas por equipo), `CatalogoTrabajos.tsx` (`CatalogoMontacargas`, prop `equipo`), `Maestros.tsx` (pestaña montacargas), `Tempario.tsx`, `menu.ts`, `Montacargas.tsx`, `OrdenDetalle.tsx` (sin receta en montacargas), `PlanesPreventivos.tsx`. |
| 068 | `068_sincronizar_sin_borrado_total.sql`: agrega `where true` a los `DELETE`/`UPDATE` sin condición de `revisar_alertas_actas` (rompía la sincronización de flota: “DELETE requires a WHERE clause”, protección safeupdate de Supabase), `fijar_clave_aprobacion` y `aplicar_kardex_importado` (reescribe la función con `pg_get_functiondef` + reemplazo). Sin cambios de datos. |
| 069 | `069_compra_ingreso_manual.sql`: columna `compras_recepciones.ingreso_manual`; función `cerrar_compra_ingreso_manual(p_id, p_motivo)` (compras o maestro; SC en aprobado/ordenado/recibido_parcial): recepción de todo lo pendiente sin `movimiento_id` (no toca el kardex) y `_estado_recepcion`. Front: `src/lib/navegacion.ts` (`useFiltroUrl`, `useFiltrosUrl`, `useVolver`): filtros de Compras, Ordenes, Bodega, Rescates, Flota y Actas en la URL; botón de regresar de CompraDetalle, ActaFicha, ficha de rescate, ficha de vehículo y despacho de bodega con `navigate(-1)` (o la lista si se entró directo). |
| 070 | `070_ventas_guia_repetida_correo.sql`: quita el índice único `ventas_guia_syscompsa` (queda uno normal para buscar); columna `ventas_cotizaciones.correo_referencia`; `finalizar_venta(p_id, p_guia, p_correo, p_correo_ref)` ahora devuelve `jsonb` con `otras_con_la_guia` y exige el asunto/enlace (se borra la versión de 3 parámetros); `v_ventas_cotizaciones` agrega `correo_referencia`. Front: `ModalFinalizar` en `Ventas.tsx` solo pide guía y asunto/enlace (envía `p_correo = null`; ya no abre el correo). |
| 071 | `071_kardex_saldo_corrido.sql`: `v_movimientos_inventario` agrega `saldo_despues` (ventana `sum(entrada − salida) over (partition by articulo_id order by fecha, creado_en, id)` + saldo inicial; sin las anuladas). Front: columnas *Saldo después del movimiento* y *Saldo de hoy del artículo* en `inventario/Movimientos.tsx`. |
| 073 | `073_sid_turnos.sql`: integración con SID. Tablas `sid_config` (1 fila: activo, desde, ultimo_server_time, errores), `sid_turnos` (sid_id único, fallas text[], fotos jsonb, estado nuevo/programado/rechazado/en_ot/cerrado/cancelado, datos = último JSON de SID) y `sid_eventos` (cola: vincular/aprobar/rechazar/iniciar/fase/finalizar; pendiente/enviando/enviado/error/fallido/descartado). RLS solo lectura. Solo `service_role`: `sid_debe_sincronizar(forzar)` (40 s), `sid_recibir_turnos(p)`, `sid_registrar_error`, `sid_tomar_eventos(max)` (el más antiguo de cada turno, `skip locked`, backoff), `sid_resultado_evento` (8 intentos → fallido + aviso al maestro). Usuarios: `sid_activar` (maestro), `sid_programar`, `sid_rechazar`, `sid_agregar_a_ot` (operar_ot), `sid_estado`, `sid_reintentar_evento` (maestro). `abrir_ot(p)` acepta `sid_turnos` (uuid[]) → `_sid_ligar_ot`. Disparador `t8_sid_ot` en `ordenes_trabajo` (estado/anulado → fase, finalizar o reprogramar). Vista `v_sid_turnos`. Cloudflare `functions/api/sid.js` (POST; sesión de usuario o `X-Clave-Cron`; variables `SID_URL`, `SID_API_KEY`, `SID_CRON_CLAVE`). GitHub `.github/workflows/sid-turnos.yml` cada 10 min (secretos `SITIO_URL`, `SID_CRON_CLAVE`). Front: `paginas/SolicitudesFlota.tsx` (pestaña Flota → Solicitudes de SID, ruta `/flota/solicitudes`), `lib/sid.ts`, prellenado `?sid=` en `NuevaOrden.tsx`, recuadro y aviso a SID en `OrdenDetalle.tsx`. |
| 074 | `074_flota_desde_la_nube.sql`: tabla `flota_nube` (1 fila, RLS sin políticas), `flota_nube_debe(forzar)` (pedido pendiente, o cada 9 min de 06 a 22 h Ecuador; mínimo 30 s), `sincronizar_flota_nube(p)` → `sincronizar_flota(p,'automatica')` + pedidos atendidos, `flota_nube_error` (las tres solo `service_role`); `estado_sincronizacion_pc()` agrega `nube_ultimo_ok`, `nube_ultimo_error`, `nube_ultimo_error_en`. `functions/api/sid.js` lee `SID_URL` + `/taller/api/v1/flota/unidades/` (cuerpo `forzar_flota`). Front: `SincronizacionFlota` (estado *Por internet (sin PC)*, Sincronizar ahora llama `/api/sid`), mensajes de error en *Traer ahora* de `SolicitudesFlota`. |
| 075 | `075_flota_cada_5_minutos.sql`: `flota_nube_debe` con espera de 4 min (antes 9). `.github/workflows/sid-turnos.yml` cada 5 min (`*/5`). |
| 082 | `082_marcas_modelos_fichas.sql`: tabla temporal con código → marca/modelo del Excel (256 unidades, 19 modelos) y `update vehiculos` por código normalizado (`pg_temp._cod`: sin símbolos y sin ceros a la izquierda); normaliza mayúsculas/espacios y variantes de las demás; arma `fichas_mantenimiento` + items por consenso de las líneas «Del kardex» de los carros (artículo con más carros, `mode()` de la cantidad) sin pisar items existentes; anula las líneas de carro iguales a su modelo. Sin cambios de pantalla. |
| 083 | `083_compras_mantenimientos.sql`: parcha `analisis_compras` (vía `pg_get_functiondef`) para incluir artículos que están en una ficha técnica activa; recrea `v_ficha_tecnica` con la columna `fuera_cuadrilla`. Pantalla `AnalisisCompras.tsx`: selector de días (15/30/60/90), tarjeta «Cuánto comprar para los cambios programados» (`data-tabla-mant`, `data-pedir-mant`); `analisisCompras.ts`: `vecesEnHorizonte` cuenta cambios repetidos en el horizonte y salta unidades fuera del tablero. Prueba `pruebas/prueba_083.cjs`. |
| 084 | `084_compras_uso_frecuente.sql`: parámetro `compras_meses_frecuente` (2) y `analisis_compras` redefinida (copia de la 026 + 083) con `meses_12` (meses distintos con salidas en 12 meses), `en_ficha` y `frecuente` (= meses_12 ≥ parámetro, o mínimo, o en camino, o en ficha). `AnalisisCompras.tsx` filtra `frecuente !== false` salvo «Ver también los ocasionales» (`data-ver-ocasionales`, `data-ocasionales`); la tarjeta de mantenimientos usa todos. Prueba `pruebas/prueba_084.cjs`. |
| 085 | `085_km_componentes.sql`: `grant select` de `odometro_diario` y `v_odometro_diario` a `authenticated` (faltaba; en la base de pruebas la pantalla no veía las lecturas). `motor.ts`: `Foto.odo` (lecturas por móvil) y `kmDelDia` (lectura del día, interpolación ≤ 15 días o lectura a ≤ 3 días); en `prevData` el cambio sin km usa esa lectura (`kmFlota`) antes que la estimación. `Componentes.tsx`: «(flota)» en historial y ficha, sugerencia de km en `EditarCambio` (`data-km-flota`), columna *Km actual (sistema de flota)* en Flota y km. Prueba `prueba_085.cjs` con `preparar_085.sql`. |
| 086 | `086_rol_analista.sql`: rol `analista` en `usuarios_rol_check`; `ve_costo_km()` (maestro o analista) en `costo_km_leer` y `costo_km_codigos_inventario`; `costo_km_guardar` sin cambio (solo maestro). Front: `Rol` + `ROLES` + `POR_ROL` + nombres; `menu.ts` (costo_km para analista; fuera de flota, tablero del día, OT y contactos); `App.tsx` redirige al analista a `/costo-km` salvo mensajes y manual; `CostoKm.tsx` `soloLectura` y `ModalReporte`/`excelOcS3` (xlsx, hojas Resumen/OC/S3); `public/costo-km.html` `RO`. Pruebas: usuario `analista` en `usuarios_prueba.sql` y el simulador; `prueba_086.cjs`. |
| 087 | Sin SQL. `src/components/Protector.tsx` (error boundary de React): envuelve el contenido de `<main>` en `App.tsx` (con `key` por ruta, el menú sigue visible) y toda la app en `main.tsx`. Muestra `[data-error-pantalla]` con el mensaje del error y la ruta, botones Recargar e Ir al inicio; detecta piezas viejas tras una actualización. |
| 090 | `090_tablero_turnos.sql`: `sid_turnos.reagendado_veces/reagendado_en/hora_anterior`; trigger `t3_sid_reagendar` (before update of hora_programada: programado→programado con otra fecha en Ecuador suma 1); `v_sid_turnos` = la del 076 + `reagendado_veces, reagendado_en, hora_anterior, cambiado_en (actualizado_en)` al final; parámetro `hora_inicio_turno_noche` (19). Pantalla: `src/components/TableroTurnos.tsx` (arrastre con pointer events + `elementFromPoint` sobre `[data-soltar]`, columnas de 128 px, línea de hora cada 30 s); `SolicitudesFlota.tsx` con vista `tablero` por defecto, tarjeta de grupo reutilizada en el detalle y `programar(ids, iso, turno, obs)`. Pruebas: `preparar_090.sql`, `prueba_090.cjs`. 090b: `sid.ts` `mensajeTurno(ts, antes?)` (dice «se cambió del … al …») y `mensajeRechazo(ts)`; `SolicitudesFlota.tsx` guarda la hora anterior antes de `sid_programar` y abre el aviso de WhatsApp también al rechazar. |
| 091 | `091_actas_sid_bitacora_ot.sql` (exige el 090): `sid_turnos.acta_resuelta_en/acta_resuelta_por/acta_nota`; `_sid_tipo_acta(motivo)` ('liberado' / 'mantenimiento' / null); `v_sid_turnos` = la del 090 + `para_acta, acta_numero, acta_tipo, acta_id, acta_resuelta, acta_resuelta_en, acta_nota, acta_resuelta_por, orden_inspeccion` al final (lateral con la primera acta de la unidad desde 2 h antes del pedido; `row_number()` por día de Ecuador solo para `INSPECCION_REPROBADA`); `sid_acta_resolver(id, nota)` (permiso actas o maestro); `condiciones_cierre_ot` con `chofer` informativa (`aplica: false`) y `cambiar_estado_ot` sin la exigencia de solicitudes pendientes; `cuadrilla_bitacora(fecha)` (security definer, filtra con `puede_parados()`). Pantallas: `ActasModulo.tsx` pestaña `camiones` por defecto (`CamionesActas`, usa `Camion` de `TableroCamiones.tsx`; la lista pasa a `/actas/historial`); `Cuadrilla.tsx` pestaña `bitacora`; `Ordenes.tsx` filtros `fecha/desde/hasta/turno` en la URL y píldora DÍA/NOCHE (`turnoOT`, `rangoPeriodoOT` en `lib/ot.ts`); `TableroTurnos.tsx` «!» `.parpadeo` (en `estilos.css`) y orden de inspección; `SolicitudesFlota.tsx` oculta `para_acta = 'liberado'`; `OrdenDetalle.tsx` solicitudes y hallazgos informativos. Pruebas: `preparar_091.sql`, `prueba_091.cjs` (`prueba_059.cjs` entra a `/actas/historial`). |
| 092 | `092_terceros_informativos.sql` (exige el 091): `condiciones_cierre_ot` con `terceros` informativa (`aplica: false`, `ok: true`); `seguimiento_tercero` cambia `_ot_editable` por: permiso `operar_ot` y OT no anulada (se puede con la OT cerrada). Pantalla: `Cierre.tsx` (`SegmentoTerceros`) muestra *Seguimiento* también con la OT cerrada y el texto de que no impide cerrar. Pruebas: `prueba_cierre.sql` (tercero en cotizando no impide cerrar; seguimiento con la OT cerrada → facturado). |
| 093 | `093_cotizacion_rentados.sql` (exige el 092): columnas `ordenes_trabajo.sin_cotizacion_motivo/_por/_en`; funciones `_ot_rentado`, `cotizaciones_para_ot`, `ligar_cotizacion_ot`, `desligar_cotizacion_ot`, `ot_sin_cotizacion`; `condiciones_cierre_ot` con la condición `cotizacion` (solo rentados). Pantalla: `Cierre.tsx` (`CotizacionRentado`). Pruebas: `prueba_093.sql`, `preparar_093.sql` + `prueba_093.cjs`. |
| 094 | `094_tempario_montacargas.sql` (exige el 093): columna `intervenciones.horas_4x4`; carga 10 cápsulas `equipo = 'montacargas'` y 61 intervenciones (por código, se puede repetir); `tg_ot_trabajo` usa `horas_4x4` si la marca del vehículo coincide con `hangcha|4x4`. Pantalla: `ListaIntervenciones.tsx` (etiqueta 4x4), `CatalogoTrabajos.tsx` (campo y columna `HORAS 4X4`), `tipos.ts`. Prueba: `prueba_094.sql`. |
| 095 | `095_sid_solo_turnos.sql` (exige el 094): `sid_config.origenes` (por defecto `{COORDINADOR}`); `_sid_origen_visible(origen, ot)`; `sid_recibir_turnos` salta los tipos no permitidos (`omitidos_por_tipo`); `_sid_cupo_usado` y `v_sid_turnos` (con `security_invoker`) excluyen los no permitidos sin OT. Pruebas: `prueba_095.sql`; las pruebas 073, 076, 090 y 091 habilitan las inspecciones en su preparación. |
| 096 | `096_sid_actas_pedidas.sql` (exige el 095): `_sid_tipo_acta(motivo)` devuelve también `'acta'` cuando el motivo tiene la palabra «acta». Pantallas: `SolicitudesFlota.tsx` (oculta todo `para_acta` distinto de `mantenimiento`), `ActasModulo.tsx` (nombre «Pedido de acta», naranja), `sid.ts`. Prueba: `prueba_096.sql`. |
| 097 | `097_reabrir_ot.sql` (exige el 096): columnas `ordenes_trabajo.reaperturas/reabierta_en/reabierta_por/reabierta_motivo`; función `reabrir_ot(p_ot, p_motivo)` (solo `es_maestro()`, motivo obligatorio, no anulada, sin otra OT abierta de la unidad; vuelve al `estado_anterior` del último cierre en `historial_estados_ot`, limpia `fecha_cierre`/`horas_parado`, registra «Reabierta: …» en el historial). Pantalla: `OrdenDetalle.tsx` (cuadro `data-reabrir-ot` y aviso `data-ot-reabierta`); `BotonAnular` acepta `ayuda` (texto del campo). Prueba: `pruebas/prueba_097.sql`. |
| 098 | `098_inventario_rapido.sql` (exige 097 y 071): índice `movimientos_kardex_orden (articulo_id, fecha, creado_en, id) where not anulado`; vista `v_movimientos_base` (= `v_movimientos_inventario` sin `saldo_articulo`/`saldo_despues`, más `creado_en`); `_kardex_saldo_hoy(art)`, `_kardex_saldo_despues(art, fecha, creado_en, id)` (security definer); `buscar_movimientos` y `opciones_inventario` (ahora security definer) sobre la vista liviana, saldos solo para las filas devueltas; `foto_kardex(p_desde)` → `{hasta, movs: [[27 columnas en orden fijo]], odos: [[fecha, codigo, km]]}` (con `p_desde` incluye anulados). Bloque que reescribe todas las políticas RLS de `public` envolviendo llamadas sin columnas en `(SELECT …)` (idempotente, lookbehind `SELECT `). App: `src/lib/motor.ts` (`leerKardexRapido`, caché en memoria, incremental, recarga completa cada 15 min o al cambiar sesión, respaldo a `paginado` si falta el RPC); `src/lib/inventario.ts` (`leerTodosMovimientos` usa `v_movimientos_base` si existe). Prueba: `pruebas/prueba_098.sql`. |
| 099 | `099_mcp_asistentes.sql` (exige 098): vista `v_trabajos_por_tecnico` (`security_invoker`, una fila por `ot_trabajo_tecnicos` con OT, unidad, técnico, horas, `modificado_en`). Conector MCP de solo lectura: `lib_servidor/mcp.js` + rutas `functions/mcp.js`, `functions/oauth/{registro,autorizar,token}.js`, `functions/_middleware.js` (direcciones `/.well-known/*`; GitHub web no sube carpetas que empiezan con punto) y `public/_routes.json`. OAuth 2.1 + PKCE S256 + registro dinámico, sin estado: tokens AES-GCM con `MCP_CLAVE` que envuelven la sesión Supabase del usuario; solo GET a PostgREST con el JWT del usuario (RLS); lista cerrada de 35 fuentes; quita campos personales. Prueba: `pruebas/prueba_099.sql`, `pruebas/prueba_mcp.mjs`. Doc: `docs/MCP_ASISTENTES.md`. |
| 100 | `100_ot_parados_revision.sql` (exige 099): `_ot_unidad_parada()` y columna `unidad_parada` en `v_ot_lista` (OT en rojo y filtro Parados). Revisión de 20 puntos del mecánico: 20 ítems en `listas_valores` (`checklist_calidad`, mecánica, grupo en `descripcion`; se desactivan los 4 anteriores), `registrar_revision_mecanico(p)` guarda en `ot_control_calidad` (items con estado bien/mal/na) y crea `ot_hallazgos` por cada «mal»; `_ot_exige_revision()` y `condiciones_cierre_ot` (clave `qc_mecanica`). `ot_repuestos.llanta_marca/llanta_serie` + `datos_llanta_repuesto()` y en `v_ot_repuestos`. `ot_trabajos.fecha_programada` y en `v_ot_trabajos`. Tipo de OT `reparacion_stock` (sin vehículo, como fabricación) en `abrir_ot`/`cambiar_tipo_ot` y `ingresar_reparado_ot(p)` (entrada al kardex ligada a la OT, solo bodega). Pantalla: novedad al pasar el estándar (imprevisto pendiente desde `TablaTrabajos`), tiempo total, columna Día, `IngresoReparado.tsx`. Prueba: `pruebas/prueba_100.sql`. |
| 101 | `101_bodega_soldadura_kardex.sql` (exige 100): rol `bodega_soldadura` (permiso `bodega_soldadura`; `tiene_permiso` lo da también al gerente). Tablas `soldadura_articulos` (código propio único, `articulo_matriz_id` único, costo promedio por `tg_soldadura_costo`) y `soldadura_movimientos` (origen saldo_inicial/transferencia/compra/ingreso/ajuste/despacho_ot/consumo/devolucion_ot/devolucion_matriz/devolucion_proveedor). Vistas `v_soldadura_saldos`, `v_soldadura_movimientos`, `_v_soldadura_ot` (costos de OT: bodega anterior + kardex nuevo; reemplaza `bodega_soldadura` en `v_ot_costos` y `v_costos_trabajo`). RPC `guardar_articulo_soldadura`, `inhabilitar_articulo_soldadura`, `transferir_a_soldadura` (nueva: salida matriz + entrada soldadura), `ingresar_soldadura`, `despachar_soldadura`, `devolver_soldadura_ot`, `devolver_soldadura_a_matriz`, `anular_movimiento_soldadura`; las del 023 quedan cerradas con aviso. Compras: `compras_solicitudes.bodega_destino`, `compras_lineas.soldadura_articulo_id`, `compras_recepcion_items/compras_devoluciones.soldadura_movimiento_id`; `guardar_solicitud_compra`, `recibir_compra`, `anular_recepcion_compra` y `devolver_a_proveedor` mueven el kardex de soldadura; `ve_compra()` en las políticas y en `v_compras`/`v_compras_lineas`. Migración `_migrar_bodega_soldadura_anterior()` (saldo inicial con costo promedio; idempotente). Pantallas: `BodegaSoldadura.tsx` (kardex), `components/ot/SoldaduraOT.tsx` (espacio en la OT y ventanas de despacho/devolución), Compras con bodega de destino. Pruebas `prueba_101.sql`, `prueba_101.cjs`; `prueba_fase11.sql` actualizada. |
| 103 | `103_rrhh_choferes_nuevos.sql` (exige 102): rol `rrhh` y permisos extra `rrhh` y `revisiones_360` (constraints de `usuarios` y `tiene_permiso`; el gerente también tiene `rrhh`); contador `CN`; lista `documento_chofer_nuevo`; parámetro `dias_periodo_prueba_chofer`; tabla `choferes_nuevos` (RLS: lee quien tiene `rrhh`; se escribe con `guardar_chofer_nuevo`, `mover_chofer_nuevo`, `reservar_unidad_chofer_nuevo`, `crear_conductor_chofer_nuevo`, `anular_chofer_nuevo`); vistas `v_choferes_nuevos` y `v_unidades_para_nuevos`; trigger `t6_chofer_nuevo` en `actas_entrega`; `actas_novedades` legible con `rrhh`; `registrar_acta_completa` y `firmar_acta`: la recepción deja la unidad sin chofer; `vehiculos.conductor_flota_id` y `sincronizar_flota` cambia el chofer solo si flota trae uno distinto; `mc_inspecciones` legible con `revisiones_360`. Pantalla `src/paginas/ChoferesNuevos.tsx` (`/rrhh`), guardia de rol en `App.tsx`. Pruebas `prueba_103.sql` y `prueba_103.cjs`; usuario de prueba `rrhh@taller.local`. | 
| 102 | `102_personitas_tecnicos.sql` (exige 101): función `ve_estado_tecnicos()` (jefes, `operar_ot`, `gestion_personal`, `bodega`) y vista `v_estado_tecnicos` (técnicos activos de tipo técnico: asistencia y ausencia aprobada de hoy, trabajos abiertos de OT abiertas como JSON con OT, unidad y trabajo, sin contar los de `fecha_programada` futura; `estado` ausente / ocupado / disponible; `foto` = última foto `archivos` con `tabla_origen = tecnicos`, `categoria = perfil`). Parámetros `semaforo_utilizacion_verde` (85) y `semaforo_utilizacion_amarillo` (70). Pantallas: `components/Personitas.tsx` (Personita, Cara, RejillaPersonas, colorSemaforo, useFotosPerfil, BotonFotoPerfil), `components/Autocompletar.tsx` (deja un `select` oculto con el mismo `aria-label`), `paginas/EstadoTecnicos.tsx` (ruta `/tecnicos`), producción en `Tableros.tsx`, asistencia/saldos/utilización en `Personal.tsx`, foto en `MiPerfil.tsx`. Pruebas: `prueba_102.sql`, `prueba_102.cjs`. |
| 089 | `089_actas_ot_rescate_solumar.sql`: (A) tabla `actas_ediciones` (tipo, acta_id, observación ≥ 5, antes/despues jsonb) y RPC `editar_acta(tipo, id, datos, observación)` (lectura, combustible, observaciones y accesorios; en recepción, accesorio corregido a OK anula su novedad pendiente; firmas, daños y llantas no). (B) parámetro `ot_calidad_obligatoria` = `SUSPENSION,FRENO,EMBRAGUE`; `minutos_bloque_trabajo` 30 → 10 (solo si seguía en 30); `tg_ot_trabajo` parchado (redondeo a 3 decimales, mensajes de *veces*); `_ot_exige_calidad(ot, taller)` busca las palabras (sin tildes) en sistema, elemento e intervención; `condiciones_cierre_ot` redefinida: calidad solo si `_ot_exige_calidad`, acta de entrega siempre OK (opcional). (C) `motivo_ingreso` acepta `rescate`; RPC `ligar_rescate_ot(ot, rescate)`. (D) rol `solumar` en `usuarios_rol_check`; `mc_inspecciones.revisada_en/revisada_por/revision_comentario`; política `leer` incluye solumar; RPC `revisar_inspeccion_mc(id, comentario)`. Las reglas comunes (sin borrar, columnas comunes, auditoría) se ponen **solo** en `actas_ediciones` (no se llama `aplicar_reglas_comunes()`: pondría auditoría en tablas SID con id numérico y rompería `sid_programar`). Pantallas: `ActaFicha.tsx` (Editar + historial), `Trabajos.tsx` (`VecesTiempo`), `Cierre.tsx` (WhatsApp al cerrar), `OrdenDetalle.tsx` (pestaña Rescate), `Rescates.tsx` (exporta `ModalRescate` y `FichaRescate`), `ui.tsx` (`CLASE_RESCATE`, `PildoraRescate`), `Montacargas.tsx` (revisada), rol en `tipos.ts`, `formato.ts`, `sesion.tsx`, `menu.ts`, `App.tsx`, `catalogos.ts`, `functions/api/usuarios.js`. Pruebas: `preparar_089.sql`, `prueba_089.cjs`; ajustadas `prueba_fase2`, `prueba_fase4`, `prueba_042`, `prueba_077`, `prueba_cierre.sql`. |
| 088 | Sin SQL. `functions/api/usuarios.js`: `ROLES` incluye `jefe_montacargas` y `analista` (antes «Complete usuario, nombre y rol» al crearlos); mensaje propio si el rol no está en la lista. Prueba `pruebas/prueba_roles.cjs` compara `ROLES` de `formato.ts`, la función y `usuarios_rol_check`. Al crear un rol nuevo hay que tocar los tres. Si la activación falla por `usuarios_rol_check`, el mensaje dice que falta correr el SQL del rol; otro error muestra el detalle. |
| 081 | Sin SQL en GitHub. `FichasTecnicas.tsx`: vistas *Por carro* (`FichasPorCarro`, lee `leerFichasTodas()` de `v_ficha_tecnica`, pivote por carro con columnas principales, búsqueda, contador «Del kardex») y *Por marca y modelo* (lo anterior, ahora `FichasPorModelo`); abre en *Por carro* si `v_fichas_modelos` viene vacío. Carga de datos con script privado aparte (no versionado). Prueba `prueba_081.cjs`. |
| 080 | `080_cuadrilla_excluir_unidades.sql`: columnas `vehiculos.fuera_cuadrilla`, `_motivo`, `_en`, `_por`; marca las 30 unidades indicadas; `marcar_fuera_cuadrilla(uuid, boolean, text)` (es_jefe; al sacar anula el parado `sin_chofer` abierto); `cuadrilla_aplicar_regla_dias()` ajustada por reemplazo de su definición; `v_cuadrilla_pendientes` y `v_tablero_cuadrilla` sin las de fuera; vista nueva `v_fuera_cuadrilla`. UI en `TableroCamiones.tsx` (sacar desde la ficha del camión, lista para volver a poner). Pruebas `prueba_080.sql`, `prueba_079.cjs`. |
| 079 | `079_cuadrilla_tablero.sql`: parámetro `cuadrilla_dias_sin_chofer` (4), origen de parado `sin_chofer`, `_cuadrilla_vigente()`, `cuadrilla_aplicar_regla_dias()` (llamada desde `functions/api/sid.js` cada 5 min y desde el tablero), triggers `t5_cuadrilla_libera_sin_chofer` (revisión lista/observaciones libera) y `t3_vehiculo_chofer_libera_sin_chofer` (asignar chofer libera), `v_cuadrilla_pendientes` con las paradas sin chofer y `revision_vigente`, vista nueva `v_tablero_cuadrilla` (color por unidad). UI: `components/TableroCamiones.tsx` (SVG del camión, contadores-filtro, búsqueda, ficha con consejo) como primera pestaña *Camiones* de `Cuadrilla.tsx` (`?ver=`). Pruebas `prueba_079.sql`, `prueba_079.cjs`; `prueba_fase12.cjs` usa DP162 y `?ver=recorridos`. |
| 078 | Sin SQL. `Montacargas.tsx`: `FotosPorSubir` (fotos guardadas en el celular hasta guardar la revisión), subida al guardar (`mc_inspecciones`/`revision360` y `mc_inspeccion_items`/`punto`), fotos en el resultado, en *Revisiones 360* (conteo, filtro, detalle con fallas primero) y en *Atender novedad*. `Fotos.tsx` exporta `Miniatura`. `prueba_061.cjs` sube 2 fotos y las ve en el historial. |
| 077 | Sin SQL. `OrdenDetalle.tsx` pasa a ventana con cabecera (datos + totales de `v_ot_costos` si `ver_costos`) y pestañas (`?pestana=` con las claves 1, S, MO, 6, 7, FR, LL, !, 8, $, AE, QC, ✓). Nuevo `components/ot/AgregarTrabajo.tsx` (`ModalAgregarTrabajo`: taller → buscador del tempario o sistema → elemento → intervención → `FormTrabajo` → `guardar_trabajo`). *Asignar trabajo* en solicitudes y hallazgos abre esa ventana. `MisTrabajos` abre la OT en la pestaña 8. Pruebas de navegador actualizadas a pestañas (`[data-tab]`). |
| 076 | `076_sid_cupos_whatsapp.sql`: parámetros `cupo_turnos_dia` (25) y `cupo_turnos_noche` (0); columna `sid_turnos.turno` (dia/noche); `_sid_cupo_usado(fecha, turno, excluir)` (unidades distintas), `sid_cupos(desde, días)`; `sid_programar(ids, hora, obs, turno)` reemplaza la versión de 3 parámetros y valida el cupo; `v_sid_turnos` agrega `turno`. Front: cupos y turno en el modal Programar de `SolicitudesFlota.tsx`, `AvisoWhatsApp`, `enlaceWaTexto` y `mensajeTurno` en `lib/sid.ts`; botón *Enviar la OT al chofer por WhatsApp* en `OrdenDetalle.tsx` (lista para entregar o entregada). |
| 064 | `064_supervisor_mc_solo_asigna.sql`: `tiene_permiso`/`_permiso_de` sin `montacargas` para `supervisor_montacargas`; `equipos_montacargas_asignar()`; política de lectura de `mc_asignaciones` incluye ese rol; `registrar_inspeccion_mc` avisa a supervisor (y maestro si NO APTO); `anular_inspeccion_mc` exige permiso montacargas; `guardar_item_checklist_mc` solo maestro. Pantalla: `App.tsx` redirige a ese rol a /montacargas; `menu.ts` (solo Montacargas, Mensajes, Manual); `Montacargas.tsx` (solo la pestaña Operadores por equipo); `sesion.tsx`; `formato.ts`. |
| 063 | `063_tecnico_tarea_sin_iva.sql`. `cargar_receta_preventiva(p)` acepta `tecnicos_por_tarea` (`{id de la tarea: [{tecnico_id}]}`); si la tarea no trae técnico propio usa `tecnicos` (general). `components/ot/Receta.tsx`: lista de técnico por tarea enlazada (`data-tecnico-tarea`), aviso de trabajos sin técnico. Ventas: columnas `ventas_cotizaciones.sin_iva`, `sin_iva_motivo`, disparador `t5_sin_iva` (IVA 0 mientras esté sin IVA), `iva_cotizacion_venta(id, sin_iva, motivo)`, vista `v_ventas_cotizaciones` con las dos columnas; `paginas/Ventas.tsx` (casilla en el editor, botón Quitar/Poner IVA, PDF). Parados: `components/ReporteParados.tsx` (imagen PNG dibujada en canvas, descargar/copiar/compartir), `paginas/Flota.tsx` (barras por tipo, orden por atraso). `paginas/Usuarios.tsx`: el filtro muestra todos los roles. |
| 062 | Sin SQL. `paginas/CostoKm.tsx`: modo pantalla completa (capa fija sobre todo, barra marina, Esc para salir, preferencia en localStorage `costo_km_grande`, botón *Todo el monitor* con la API de pantalla completa). `public/costo-km.html`: `max-width:none` en `.bar`, `nav.tabs` y `main` (antes 1500 px). |
| 061 | Roles `operador_montacargas` y `supervisor_montacargas`, permiso `montacargas` (`tiene_permiso`/`_permiso_de`). Tablas `mc_checklist_items` (30 puntos, 17 críticos), `mc_asignaciones` (vigente = `hasta` nulo), `mc_inspecciones`, `mc_inspeccion_items` (novedades). Funciones `asignar_operador_mc`, `registrar_inspeccion_mc` (calificación ponderada, APTO/observado/NO APTO, avisos), `atender_novedad_mc`, `anular_inspeccion_mc`, `guardar_item_checklist_mc`, `tablero_montacargas(días)`, `mis_montacargas()`. Línea libre: columnas `linea_venta_id`, `costo_unitario`, `margen_pct` (costo sin permiso de lectura: grant por columnas), `linea_venta_por_texto`, `precio_linea_libre`, `guardar_linea_venta_ot` con margen mínimo. Comisiones: parámetros `comision_*` en `configuracion`, `guardar_parametros_comisiones`, `comisiones_mes(mes)` (solo maestro). Pantallas `paginas/Montacargas.tsx`, `paginas/Comisiones.tsx`, filtro y color de OT de montacargas en `Ordenes.tsx`, `components/ot/LineasVentas.tsx`. `functions/api/usuarios.js` acepta los roles nuevos. |
| 060b | `grant select … to authenticated` en `parametros_actas`, `actas_alertas`, `planes_mantenimiento`, `planes_mantenimiento_tareas`, `ot_recetas_cargadas`, `ot_lineas_ventas` y `v_actas_por_unidad` (Supabase no da acceso automático a tablas nuevas; ver 012). Ya va también dentro de 059 y 060. `pruebas/simular_supabase.sql` ya no abre las tablas nuevas a `authenticated`, igual que Supabase, para que las pruebas detecten este olvido. |
| 060 | `cambiar_tipo_ot(ot, tipo, motivo)` (supervisor, gerente, maestro; OT abierta; no a/desde fabricación; fila en `historial_estados_ot`). Tabla `ot_lineas_ventas` (total generado, anulación con motivo, RLS lectura para ventas/operar_ot/ver_costos, sin borrar); `guardar_linea_venta_ot(p)` y `anular_linea_venta_ot(id, motivo)` solo rol `ventas`. Pantalla: botón `data-cambiar-tipo` y `ModalTipo` en OrdenDetalle; bloque `components/ot/LineasVentas.tsx`; menú OT visible para ventas. |
| 059 | Rol `coordinador_flota` (solo consulta: actas, alertas, OT, atención del día, flota). Alertas de actas: `parametros_actas` (horas_gracia 24, dias_sin_acta 30, dias_historia_ot 30; `guardar_parametros_actas` solo maestro), `vehiculos.conductor_cambio_en` (trigger `t2_vehiculo_cambio_chofer`), vista `v_actas_por_unidad`, `alertas_actas_actuales()` (5 tipos, solo flota propia), tabla `actas_alertas` (sin borrar, una abierta por tipo+unidad+referencia), `revisar_alertas_actas()` enganchada al final de `sincronizar_flota` (avisos por tipo a controlista/supervisor/maestro). Recetas: `planes_mantenimiento`, `planes_mantenimiento_tareas`, `ot_recetas_cargadas` (RLS lectura, sin borrar), `guardar_plan_mantenimiento(p)` y `enlazar_tarea_plan` (editar_catalogos), `cargar_receta_preventiva(p)` (operar_ot: trabajos `preventivo` en bloques con cantidad 0 o hallazgos); plan inicial de 48 tareas. Pantalla: `FotosActa` en ActaNueva (fotos con el borrador, subida en `cola.ts` tras registrar el acta), pestaña Actas → Alertas, `ActaNueva ?unidad=&chofer=`, Maestros → Planes preventivos (`PlanesPreventivos.tsx`, `lib/recetas.ts`), `components/ot/Receta.tsx` en OrdenDetalle y en la cápsula Lubricación / preventivo del ambiente (`IntervalosReceta`, `esCapsulaPreventiva`), `CLASE_RENTADO`/`PildoraRentado`/`LeyendaPropiedad` (filtro Todas · Flota propia · Rentados) y `rentados()` en Ordenes, Ambiente, Bodega y TableroDia. |
| 058 | Sincronizar ahora: tabla `flota_pedidos_sincronizar` (RLS sin políticas, sin borrar), columna `flota_claves_pc.ultima_consulta`; `pedir_sincronizacion_flota()` y `estado_sincronizacion_pc()` (usuarios con sesión), `consulta_flota_pc(clave)` (solo `service_role`), `sincronizar_flota_pc` ahora marca los pedidos atendidos; se quita a `authenticated` el permiso sobre `consulta_flota_pc` y `sincronizar_flota_pc`. Cloudflare `functions/api/flota.js`: GET con `X-Clave-Flota` responde `{sincronizar}`. Programa de la PC: tarea cada minuto; sincroniza si pasaron 10 min (`ultimo_intento.txt`) o hay pedido; `ACTUALIZAR.bat` / `actualizar.ps1` reemplazan a CAMBIAR_FRECUENCIA. Pantalla: botón `data-sincronizar-ahora` y estado de la PC en `SincronizacionFlota`. Componente `BuscadorChofer` (apellido, nombre o cédula) en NuevaOrden, ActaNueva, ActasModulo (por chofer), Cierre, Rescates y CajaChica. Pruebas: `prueba_058.sql`, `prueba_058.mjs`, `prueba_058.cjs`; `prueba_fase8.cjs` usa el buscador. |
| 057 | `tg_auditoria()`: no registra un UPDATE si la fila solo cambió en `sincronizado_en`, `actualizado_en` o `actualizado_por`. Programa de la PC: cada 10 minutos 06:00–23:00, límite 8 min por corrida, registro de 2000 líneas, nuevo `CAMBIAR_FRECUENCIA.bat` / `cambiar_frecuencia.ps1` (cambia la tarea existente sin pedir datos). Prueba: `prueba_057.sql`. |
| 020 | Actas de unidades (rol `controlista`, firmas en la base, comparación con la última entrega, descuentos) y llantas por posición en actas y OT. |

Sobre los scripts:
- Todos se pueden **ejecutar más de una vez** (`if not exists`, `create or replace`, `on conflict do nothing`).
- `INSTALAR_TODO.sql` se genera con `sh base_de_datos/generar_instalar_todo.sh`. Ese archivo se usa para una base nueva; en una base en uso se ejecuta solo el script nuevo.

### Ambiente de pruebas

- Cloudflare Pages: rama `pruebas` como *Preview* (Branch control → Custom branches: `pruebas`), con variables propias en el ambiente **Preview**: `VITE_SUPABASE_URL`, `VITE_SUPABASE_ANON_KEY`, `SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY` (de un segundo proyecto de Supabase), `NODE_VERSION`, `VITE_AMBIENTE=pruebas` (franja amarilla en `src/main.tsx` y título "PRUEBAS · …") y `AMBIENTE=pruebas` (`functions/api/fotos` antepone `pruebas_` a la ruta en Drive/R2). Para los avisos al celular, el ambiente de pruebas lleva sus propias `VAPID_PUBLICA`, `VAPID_PRIVADA` y `AVISOS_CLAVE`, y su propio webhook en el Supabase de pruebas.
- `.github/workflows/mantener-activo.yml` consulta también la base de pruebas si existen los secretos `PRUEBAS_SUPABASE_URL` y `PRUEBAS_SUPABASE_ANON_KEY`.
- Base de pruebas: `INSTALAR_TODO.sql` (+ `900_datos_ejemplo.sql` opcional). Guía: `docs/AMBIENTE_PRUEBAS.md`.

### Convenciones (respételas en todo lo nuevo)

- **Nada se borra.** El trigger `t0_sin_borrar` impide `DELETE`. Se anula con `anulado`, `anulado_motivo` (obligatorio), `anulado_por` y `anulado_en`.
- **Auditoría:** `creado_en`, `creado_por`, `actualizado_en` y `actualizado_por` los llena `tg_columnas_comunes`. Cada cambio queda en `bitacora_auditoria`.
- **Tablas nuevas:** después de crear una tabla hay que ejecutar `select aplicar_reglas_comunes();`, que pone los triggers anteriores en todas las tablas.
- **Usuario que opera:** `usuario_actual()` lee `request.jwt.claim.sub`. También existen `rol_actual()`, `tecnico_actual()`, `es_maestro()`, `tiene_permiso(p)` y `es_jefe()`.
- **Permisos:** las tablas tienen RLS. Las escrituras de negocio van por funciones `security definer` que validan permisos y reglas, y devuelven mensajes en español listos para mostrar.
- **Costos ocultos:** las columnas de costo en las vistas usan `case when (select tiene_permiso('ver_costos')) …`. El `(select …)` es a propósito, para que se evalúe una sola vez y no por fila.
- **Numeración:** `siguiente_numero('OT'|'SC'|'AR'|'AE')` produce `OT-2026-00001`. Es correlativa por año.
- **Parámetros:** tabla `configuracion`, leída con `parametro_num(clave, defecto)`. Se editan en Maestros → Parámetros.
- **Zona horaria:** las fechas de negocio se calculan en `America/Guayaquil`.
- **Banderas de sesión** (`set_config('taller.x','si', true)`), para que ciertas escrituras solo se hagan desde su flujo:
  - `taller.importando`: importación del kardex;
  - `taller.desde_ot`: despacho desde la OT;
  - `taller.compra`: entrada por compra;
  - `taller.ajuste` y `taller.cierre`: ajustes y cierre de mes.

### Tablas por módulo

El detalle de cada columna está en `docs/DICCIONARIO_DATOS.md`.

| Módulo | Tablas principales |
|---|---|
| Seguridad | `usuarios`, `bitacora_auditoria`, `clave_aprobacion`, `configuracion`, `contadores_documento` |
| Maestros | `tecnicos`, `tarifas_tecnico`, `turnos`, `feriados`, `vehiculos`, `tipos_vehiculo`, `configuraciones_ejes`, `conductores`, `clientes`, `centros_costo`, `proveedores`, `sistemas`, `elementos`, `intervenciones`, `complejidades`, `sistemas_preventivos`, `listas_valores`, `items_checklist` |
| OT | `ordenes_trabajo`, `ot_solicitudes`, `ot_hallazgos`, `ot_trabajos`, `ot_trabajo_tecnicos`, `ot_imprevistos`, `ot_inspecciones`, `ot_checklist`, `danos_vehiculo`, `comentarios_ot`, `historial_estados_ot` |
| Cierre | `ot_terceros`, `ot_cotizaciones`, `ot_control_calidad`, `ot_actas_entrega` |
| Kardex | `articulos`, `articulos_costos`, `saldo_inicial`, `movimientos_inventario`, `ot_repuestos`, `ot_repuestos_devoluciones`, `inv_tomas`, `inv_toma_lineas`, `inv_conteos_mes`, `inv_cierres`, `cambios_componentes`, `recorrido_hunter`, `planes_preventivos`, `parametros_preventivos`, `compras` (histórico), `herramientas_prestamos`, `perdidas_insumos`, `kardex_importado`, `importaciones_kardex` |
| Compras | `compras_solicitudes`, `compras_lineas`, `compras_cotizaciones`, `compras_cotizacion_items`, `compras_recepciones`, `compras_recepcion_items` |
| Actas y llantas | `actas_entrega`, `actas_recepcion`, `checklist_entrega`, `checklist_recepcion`, `danos_vehiculo`, `llantas_registro`, `actas_novedades` |
| Rescates | `rescates`, `rescate_tecnicos`, `rescate_bitacora`, `rescate_repuestos` |
| Proveedores | `proveedor_invitaciones`, `proveedor_proformas`; bodega: `ot_repuestos_cambios` |
| Personal | `asistencia`, `novedades_personal`, `ausencias` |
| Sistema anterior | `lineas_trabajo`, `repuestos*`, `registros_horas`, `archivos` (firmas de actas antiguas en Storage) |

### Funciones principales (RPC)

| Módulo | Funciones |
|---|---|
| OT | `abrir_ot`, `guardar_trabajo`, `cambiar_estado_ot` (valida las condiciones de cierre), `condiciones_cierre_ot`, `tiempos_estado_ot`, `fijar_fecha_compromiso` |
| Bodega | `despachar_repuesto`, `editar_repuesto`, `anular_repuesto`, `devolver_repuesto` |
| Kardex | `importar_kardex_iniciar` / `_lote` / `_finalizar`, `crear_toma`, `registrar_conteo_toma`, `aprobar_toma`, `cerrar_mes`, `reabrir_mes`, `cargar_recorrido` (Hunter), `buscar_movimientos` |
| Cierre | `guardar_tercero`, `guardar_cotizacion`, `aprobar_cotizacion`, `seguimiento_tercero`, `registrar_control_calidad`, `registrar_acta_entrega` |
| Personal | `guardar_asistencia`, `registrar_ausencia`, `resolver_ausencia`, `calendario_personal`, `utilizacion_personal` |
| Tableros | `tablero_taller`, `tablero_mecanica`, `tablero_soldadura`, `tablero_clientes`, `produccion_tecnico`, `historial_tecnico`, `contactos_taller` |
| Actas y llantas | `registrar_acta_completa` (acta + firmas + llantas + novedades + OT en una llamada, reintentable por `id_local`), `resolver_descuentos`, `corregir_valor_descuento`, `guardar_llantas_ot`, `anular_llanta` |
| Rescates | `guardar_rescate`, `registrar_bitacora_rescate`, `despachar_rescate`, `liquidar_rescate`, `cerrar_rescate` |
| Proveedores | `invitar_proveedores`, `portal_inicio`, `portal_cotizar`, `portal_avance`, `portal_factura`, `portal_proforma`, `vincular_proforma`, `resolver_factura_proveedor`, `pendiente_por_facturar` |
| Bodega (cambios) | `resolver_cambio_repuesto` (editar/anular sin el permiso `aprobar_cambios_bodega` crea la solicitud) |
| Compras | `guardar_solicitud_compra`, `guardar_cotizacion_compra`, `elegir_cotizacion_compra`, `resolver_aprobacion_compra`, `registrar_oc_compra`, `recibir_compra`, `anular_recepcion_compra`, `registrar_factura_compra`, `tablero_compras` |

**Vistas útiles:** `v_ot_lista`, `v_ot_trabajos`, `v_ot_costos`, `v_costos_trabajo`, `v_ot_repuestos`, `v_saldos_articulo`, `v_movimientos_inventario`, `v_compras`, `v_compras_lineas`, `v_saldos_personal`, `v_actas`, `v_actas_novedades`, `v_llantas_actual` y `v_diccionario_datos`.

---

## 5. Levantar una copia y probar

### Copia en Supabase (recomendado para desarrollar)

1. Cree un proyecto nuevo de Supabase.
2. En el SQL Editor ejecute `base_de_datos/INSTALAR_TODO.sql` y, si quiere datos de prueba, `900_datos_ejemplo.sql`.
3. En local, cree `.env.local` con `VITE_SUPABASE_URL` y `VITE_SUPABASE_ANON_KEY`, y luego ejecute `npm install` y `npm run dev`.
4. El primer usuario se crea en Supabase → Authentication. Después se le pone `rol = 'maestro'` y `activo = true` en la tabla `usuarios`.
5. Para trabajar con datos reales, restaure un respaldo: el `base_completa.sql` de la carpeta de Drive. Las instrucciones están en el `LEEME.md`, sección 5.

### Entorno de pruebas local (sin Supabase)

Las pruebas automáticas corren contra:
- PostgreSQL local (puerto 55432, socket en `/tmp/pgtest`);
- PostgREST 12 (`pruebas/postgrest.conf`, puerto 3001);
- `pruebas/servidor_simulado.mjs`, que imita `/auth/v1`, `/rest/v1` y `/storage/v1` de Supabase en el puerto 54321;
- Vite en el puerto 5173.

```bash
sh pruebas/reiniciar_bd.sh          # recrea la base: simular_supabase + INSTALAR_TODO + datos de ejemplo + usuarios de prueba
node pruebas/servidor_simulado.mjs  # (en otra terminal)
npx vite --port 5173                # (en otra terminal; .env.local apuntando a http://localhost:54321 y la anon del simulador)
```

Usuarios de prueba: `admin` (maestro), `jefe` (supervisor), `bodega`, `compras`, `control` (controlista), `proveedor` y `tecnico`. Todos tienen la contraseña `prueba123`.

| Prueba | Antes de correrla | Qué cubre |
|---|---|---|
| `prueba_maestros.sql`, `prueba_ot.sql`, `prueba_flujo.sql` | — | Fases 1 y 2 |
| `prueba_bodega.sql`, `prueba_kardex3c.sql` | — | Kardex y bodega |
| `prueba_cierre.sql` | — | Fase 4 |
| `prueba_personal.sql` | — | Fase 5 |
| `prueba_tableros.sql` | `preparar_fase6.sql` | Fase 6 |
| `prueba_compras.sql` | — | Fase 7 |
| `prueba_actas.sql` | — | Fase 8 |
| `prueba_fase9.sql` | — | Fase 9 |
| `prueba_caja.sql` | — | Fase 10 (caja chica) |
| `prueba_fase11.sql` | — | Fase 11 (líder, bodega de soldadura, horas extras, nómina) |
| `prueba_fase12.sql` | — | Fase 12 (gerente, ventas, parados, cuadrilla, tablero del día, cartera) |
| `prueba_friccion.sql` | — | Taller de fricción (permisos, insumos, entregas, costo a la OT, ahorro) |
| `prueba_ventas_tarifas.sql` | — | Mano de obra por hora, tarifas por tipo de cliente y reporte de ventas |
| `prueba_033.sql` | — | Bodega de controlistas, nombre comercial, proveedor en reparación, revisión del técnico, piezas entre unidades, salidas para el S3 |
| `prueba_035.sql` | `preparar_034.sql` | Cartera: factura del portal en gestión, aceptada sin OC, Poner OC → por pagar, no se programa lo que está en gestión, factura manual con y sin OC |
| `prueba_036.sql` | `preparar_fase9.sql` | El proveedor ve y factura una compra que compras cotizó por su cuenta |
| `prueba_037.sql` | `preparar_fase9.sql` | Proveedor por línea, líneas bloqueadas, cerrar lo pendiente, devolución con reposición y con nota de crédito |
| `prueba_038.sql` | — | El maestro edita una cotización aceptada con motivo; ventas no puede; la finalizada no se edita |
| `prueba_039.sql` | — | Trabajo por bloques (0:30 × 5 = 2:30), bloques enteros, trabajo antiguo sin cambios, bloque configurable |
| `prueba_040.sql` | — | Hallazgos al abrir la OT, técnico asignado anota hallazgos, pieza del kardex y libre |
| `prueba_041.sql` | `flota_api_prueba.json` (datos inventados) | Sincronización: liga y crea unidades, chofer con WhatsApp, km solo sube, cambio de chofer, unidades que ya no vienen, permisos |
| `prueba_042.sql` | — | Personal de apoyo con ficha (no proveedor, no duplica técnicos), fuera del indicador; tope 1:30/3:00→2:00/imprevisto→3:00; acta con checklist y una firma → control de calidad; chat General y privado, proveedor sin chat |
| `prueba_043.sql` | — | Proveedor solo con compras/gerente/maestro, sin General ni bodega; compras ve la empresa y responde; bodega con permiso de compras lo atiende; chat interno igual |
| `prueba_044.sql` / `prueba_044.cjs` | — | Línea sin tipo toma el de la SC; invitar por tipo suma sin duplicar; no invita a tipos que la SC no tiene; el proveedor ve y cotiza solo sus líneas; en pantalla: Qué vende, filtro de proveedores por tipo, Ver todos, ya invitado por tipo |
| `prueba_045.sql` | — | Ve y cotiza solo la línea marcada; reinvitar suma líneas sin duplicar; invitación por tipo + línea suelta queda como lista; rechaza líneas de otra SC; la SC toma el tipo (reparación manda) y la unidad de sus líneas (pantalla: `prueba_044.cjs`) |
| `prueba_046.sql` / `prueba_046.cjs` | `preparar_046.sql` (navegador) | Exige destino para cada línea; aprueba solo lo adjudicado (258,75); pendientes a SC nueva con su cotización e invitación; rechazada con motivo; el proveedor ve la pendiente en su portal; recepción con un ítem sin visto queda *Recibido parcial* |
| `prueba_047.sql` / `prueba_047.cjs` / `prueba_avisos_push.mjs` | — (el .cjs va después del .sql) | Invitación al proveedor; cotizar dos veces = un aviso a compras (no a maestro/gerente); por aprobar → maestro; aprobada → compras y proveedor; chat privado un aviso por conversación, leído al abrirla, General sin aviso; OT a calidad → supervisor y líder; equipos sin duplicar; nadie inserta avisos a mano. Pantalla: campanita con contador, abrir aviso marca leído, botón de celular, claves VAPID en Parámetros. Push: cifrado descifrable, firma VAPID válida, webhook con clave y baja de equipos 410 |
| `prueba_imprimir_proforma.cjs` | después de `prueba_047.sql` | El proveedor imprime su proforma (número, emisor, ítems, total con IVA) y su cotización enviada |
| `prueba_048.cjs` | `CHART_JS` (copia local de chart.js 4.4.1); `ARCHIVO` opcional con el HTML real (no se sube) | Inventario = códigos contables del kardex (049); Solo el maestro ve y entra; carga desde HTML a la base comprimido; abre con los datos; un cambio se guarda solo y persiste al recargar |
| `prueba_050.sql` | — | La medida se guarda como GL, LT y UND (escrita “galones”, “Litros” o vacía); otra medida inventada se rechaza |
| `prueba_051.sql` · `prueba_051.cjs` (+ `preparar_051.sql`) | — | Carga con corte (compara con el saldo al 04/12, reporta códigos que no están y extracontables), no se carga dos veces, unidad confirmada después, movimiento con fecha anterior tomado al aprobar, ajuste con fecha del corte; inhabilitado bloquea movimientos, exige motivo, se ve en rojo, filtro y volver a habilitar |
| `prueba_053.sql` | — | Próximo cambio de aceite: menor o igual al km se rechaza (y el acta no queda), la entrega guarda motor y caja, la recepción solo motor, la unidad queda con el último de cada uno y el número del acta |
| `prueba_054.sql` | — | Km diario: una fila por día, guarda la lectura más alta del día, la vista trae el código |
| `prueba_055.sql` | — | Simula las reglas mal puestas (falla el km), corre 055, el km y los avisos vuelven a funcionar, ninguna tabla sin creado_por queda con las reglas y volver a correr la función no las pone |
| `prueba_065.sql` | — | Tarea sin enlace con trabajo elegido y técnico; trabajo de soldadura rechazado; el supervisor no cambia el plan, el maestro sí; en pantalla: lista del tempario con sugeridos, técnico, aviso de repetido y que la próxima vez ya sale enlazada (la parte en pantalla se quitó con el 066) |
| `prueba_066.sql` · `prueba_066.cjs` | — | Todas las tareas con su trabajo (mismo nombre, mecánica, 0,5 h, sin duplicar); tarea nueva crea su trabajo al cargar; sin hallazgos; en pantalla: cada tarea marcada trae su técnico, sin lista del tempario |
| `prueba_067.sql` · `prueba_067.cjs` | — | Supervisor sin `lineas_ot` no agrega; con el permiso agrega y anula; sin `montacargas` no asigna; ventas y gerente siempre; permiso inventado rechazado; en pantalla: Dar un permiso a varios (ventas fijo por su rol, gerente fijo en montacargas), el supervisor guarda una línea libre y deja de ver Montacargas; ambiente de montacargas: el jefe abre solo OT de montacargas y solo ve esas, el tempario equivocado se rechaza en los dos sentidos, el supervisor no ve ni toca la OT de montacargas, el técnico y el gerente la ven; en pantalla: Catálogo montacargas, menú del jefe, lista de OT y cápsulas por equipo |
| `prueba_068.sql` | — | Recorre todas las funciones de la base y falla si alguna tiene `UPDATE`/`DELETE` sin `WHERE` (Supabase los bloquea); corre la revisión de alertas de actas |
| `prueba_069.sql` / `prueba_069.cjs` | `preparar_fase9.sql` / `preparar_037.sql` | Cierre por ingreso manual (permisos, motivo, kardex sin cambios, anular); en el navegador: volver de la SC deja la misma pestaña y búsqueda. |
| `prueba_070.sql` | — | Misma guía en tres ventas (avisa las otras), asunto o enlace del correo obligatorio y guardado. `prueba_fase12.cjs` revisa que el asunto quede en la ficha. |
| `prueba_077.cjs` | — | La OT abre como ventana con cabecera, combustible y pestañas; *Asignar trabajo* de la línea del chofer abre la ventana con el taller sugerido, busca “bomba agua”, asigna M02 y la línea queda atendida; nueva línea de soldadura por sistema → elemento → trabajo; una sola grilla con los dos talleres; tiempo con +; el maestro ve los totales. |
| `prueba_076.sql` | — | Un carro con dos solicitudes ocupa un cupo; día lleno no deja y dice el siguiente día; reprogramar el mismo carro no pide cupo; sin turno nocturno no deja; con cupo nocturno sí; `sid_cupos`; el técnico no programa; SID recibe “Turno nocturno”. |
| `prueba_074.mjs` | — | Trae las unidades por internet aunque SID esté desconectado; no repite enseguida (espera de 4 min desde 075); atiende el pedido de Sincronizar ahora; 30 s entre consultas; API caída deja el error; la app no puede llamar `sincronizar_flota_nube`. |
| `prueba_073.sql` · `prueba_073_api.mjs` | — | Sin conectar no entra nada; solo turnos desde la conexión; vehículo por código y chofer por id de SID; sin duplicar; programar (no fecha pasada), rechazar (motivo); abrir OT con turnos y agregar a OT abierta sin repetir fallas; orden de avisos; fases, finalizar al entregar, reprogramar al anular, cancelado desde SID; permisos. `/api/sid`: 401 sin sesión o clave, trae y vincula, espera de 40 s, SID caído → error y reintento. |
| `prueba_071.sql` | — | Saldo corrido 9 → 8 → 7 → 6 → 5 con una salida anulada en medio (no cuenta) y saldo de hoy 5 en todas las filas. |
| `prueba_064.sql` · `prueba_064.cjs` | — | El supervisor de montacarguistas asigna, pero no ve tablero, revisiones, OT ni checklist, no abre OT y no recibe avisos; en pantalla solo ve Montacargas (una pestaña), Mensajes y Manual, y una OT por enlace lo regresa a Montacargas |
| `prueba_063.sql` · `prueba_063.cjs` | — | Receta con técnico propio en dos tareas y general en la otra; aviso de trabajos sin técnico; la lista desaparece al desmarcar la tarea. Proforma sin IVA: motivo obligatorio, total = subtotal, sigue sin IVA al editarla, volver a poner, solo maestro después de enviada, técnico no puede. En pantalla además: barras por tipo y orden por atraso en parados, imagen del reporte y su descarga, Quitar IVA y casilla del editor, roles de montacargas en Usuarios |
| `prueba_061.sql` · `prueba_061.cjs` | — | Asignación (solo supervisora, solo montacargas, solo operadores), revisión (asignado, todos los puntos, falla explicada, horómetro), calificación y NO APTO con avisos, tablero con responsables, atender, anular, checklist; línea libre: Llantas por la palabra, precio con margen, mínimo, costo oculto al supervisor; comisiones con los casos del Excel, técnicos por horas y jefe. En pantalla: asignar, revisión en celular, tablero, filtro de OT de montacargas, línea libre con margen, comisiones |
| `prueba_060.sql` · `prueba_060.cjs` | — | Tipo: técnico no, sin motivo no, no a fabricación, el supervisor cambia y queda en el historial, mismo tipo no, OT cerrada no; ventas: solo el rol ventas agrega y anula, cantidad 0 no, total, sin insert directo, el técnico no ve, anulada con motivo y sin borrar. En pantalla: cambiar tipo con motivo, historial, supervisor ve sin agregar, ventas ve OT y agrega/anula, técnico no ve |
| `prueba_059.sql` · `prueba_059.cjs` | — | Coordinador sin permisos de operar; 24 h de gracia; alerta de cambio de chofer e ingreso sin recepción con aviso sin duplicar; se resuelven al hacer el acta; plazos solo el maestro; recetas: 48 tareas, enlazar, cargar 1 trabajo + hallazgos, sin repetir, intervalo inválido, reimportar mantiene enlaces. En pantalla: 3 fotos dentro del acta suben al guardar, pestaña Alertas con Revisar ahora y botón Hacer acta, Maestros → Planes (enlazar e importar Excel), OT rentada en violeta, receta 48K, coordinador solo mira |
| `prueba_058.sql` · `prueba_058.mjs` · `prueba_058.cjs` | — | Un solo pedido aunque se toque varias veces; la app no lee pedidos ni se hace pasar por la PC; clave mala rechazada; la PC ve el pedido, sincroniza y queda atendido; pedido de más de 15 min no cuenta; GET de `/api/flota` 405/401/200; en pantalla: buscador de chofer por apellido sin tilde y por cédula, botón Sincronizar ahora con aviso al llegar los datos y estado de la PC |
| `prueba_057.sql` | — | Repetir el mismo envío de flota no agrega filas a la bitácora; la hora de sincronización sí se renueva; cada envío queda en el historial; un cambio real sí se audita |
| `prueba_056.sql` · `prueba_056.mjs` · `prueba_056.cjs` | — | Solo el maestro genera la clave; la app no puede llamar la sincronización ni leer claves; clave mala rechazada; la anterior deja de servir; origen “pc”; `/api/flota` responde 401/400/200; la pantalla muestra la clave una vez |
| `prueba_ventas_editar.sql` | — | Editar una cotización de venta (agregar y quitar líneas) |
| `prueba_fase13.sql` | — | Fase 13 (ficha técnica por modelo y vehículo, plantilla, análisis de compras, precios, gasto, mín/máx) |
| `prueba_fase1.cjs` … `prueba_fase13.cjs`, `prueba_friccion.cjs`, `prueba_plantillas.cjs`, `prueba_033.cjs`, `prueba_034.cjs`, `prueba_036.cjs`, `prueba_037.cjs`, `prueba_038.cjs`, `prueba_040.cjs`, `prueba_041.cjs`, `prueba_042.cjs` (Playwright) | `preparar_faseN.sql` cuando existe | Flujo en el navegador, por rol |

Notas:
- Las pruebas SQL se ejecutan con `psql -v ON_ERROR_STOP=1 -f pruebas/<archivo>.sql`. Si algo no cuadra, cortan con el mensaje del `assert`.
- Las pruebas de navegador de las entregas 3a–3c necesitan el `inventario_datos.json` real del kardex. Ese archivo **no está en el repositorio** porque tiene datos de la empresa; se carga con `pruebas/prueba_importar_kardex.mjs <json>`.

---

## 6. Cómo se publica hoy

1. **Cambios de base de datos:** se ejecuta en el SQL Editor de Supabase el script nuevo (`0NN_….sql`). No se ejecuta `INSTALAR_TODO.sql` sobre una base en uso.
2. **Cambios de la app:** se suben a `main` en GitHub y Cloudflare Pages compila y publica solo. Las Functions se publican en el mismo despliegue.
3. **Variables de Cloudflare:** si cambian, hay que volver a desplegar para que se apliquen.

---

## 7. Puntos de integración recomendados

Ordenados de menor a mayor esfuerzo:

1. **API REST (PostgREST de Supabase):**
   - Cualquier sistema puede leer las vistas y llamar las funciones con un JWT de un usuario del sistema. Conviene crear un usuario técnico con el rol y permisos justos para la integración.
   - Todas las reglas y permisos se respetan solas, porque están en la base.
   - Integraciones naturales:
     - costos por OT para contabilidad: `v_ot_costos` y `v_costos_trabajo`;
     - consumos de bodega: `v_movimientos_inventario`;
     - compras para cruzar con Alpwin: `v_compras`, que trae `oc_numero` y la factura, y `compras_recepciones.e2`;
     - personal y nómina: `asistencia`, `ausencias` y `v_saldos_personal`;
     - pendiente por facturar a proveedores: `pendiente_por_facturar(desde, hasta)`;
     - descuentos a choferes por accesorios perdidos: `v_actas_novedades` (`tipo = 'accesorio'`);
     - conciliación de clientes: `tablero_clientes`.
2. **Lectura directa de la base:** crear en Postgres un rol de solo lectura sobre vistas específicas, para reportes o un data warehouse. No dé acceso de escritura directa a las tablas: saltarse las funciones rompe las reglas del kardex y de los estados.
3. **Escritura desde otro sistema:** use las mismas funciones RPC que usa la app (por ejemplo `guardar_solicitud_compra` o `despachar_repuesto`), nunca `INSERT` directos.
4. **Login único:** Supabase Auth admite proveedores externos (OAuth; SAML en planes pagos). La ficha de `usuarios` está ligada a `auth.users` por el mismo `id`.
5. **Migración completa a otra plataforma:** todo es PostgreSQL estándar con UUID, y lo único propio de Supabase es el esquema `auth` y el trigger de 008.
   - En otro servidor basta con fijar `request.jwt.claim.sub` en cada conexión para que `usuario_actual()` y los permisos funcionen.
   - La app usa supabase-js solo para Auth, PostgREST y RPC, así que se puede reemplazar por PostgREST propio o por una API.

---

## 8. Pendientes y deuda técnica conocida

| Tema | Detalle |
|---|---|
| **Corte del kardex** | Falta importar el `inventario_datos.json` final el día del cambio (Inventarios → Importar kardex). Desde ese día bodega trabaja solo en el sistema. |
| **Pre-request de PostgREST** | `021` ejecuta `alter role authenticator set pgrst.db_pre_request = 'public.antes_de_cada_consulta'`. Si se migra a otro PostgREST, configure `db-pre-request` igual (ver `pruebas/postgrest.conf`); sin eso, el proveedor podría leer vistas que no filtran por rol. |
| **Fotos (R2)** | No activadas. La versión corregida de `functions/api/fotos/[[ruta]].js` está en el repositorio de desarrollo, pero no en producción, porque la carga web de GitHub no acepta los corchetes del nombre. Súbala con git cuando se active R2. |
| **Clave secreta** | Ya se rotó una vez. Rótela de nuevo al terminar la entrega y retire los accesos temporales. |
| **`xlsx` 0.18.5** | Es la última versión publicada en npm y tiene avisos de seguridad conocidos. Solo se usa para leer archivos que suben usuarios internos y para generar Excel. Conviene migrar a la distribución actual de SheetJS o a otra librería. |
| **ESLint** | No está configurado. `npm run build` corre `tsc --noEmit` (TypeScript estricto). |
| **Plan gratis** | Supabase pausa la base tras días sin uso; lo evita `mantener-activo.yml`. Revise los límites (base de 500 MB, cantidad de usuarios) al crecer. |
| **Sección 6 del LEEME** | Menciona archivos del sistema anterior (003, 005). Para lo actual vale este documento. |
| **Formato `anterior` de OT** | Las OT del sistema previo se conservan (`ordenes_trabajo.formato = 'anterior'`) y solo se consultan en la exportación. |
