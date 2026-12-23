# Conector para asistentes de IA (MCP) — SOT Taller Distrilógico

Permite que un asistente (ChatGPT, Claude u otro compatible con MCP) **consulte** el SOT con el usuario de una persona.
Es **solo lectura**: no puede crear, editar ni anular nada.

## Datos de conexión (entregable)

| Dato | Valor |
|---|---|
| URL del servidor MCP | `https://sistemaoperacionaltaller.pages.dev/mcp` |
| Transporte | MCP Streamable HTTP (POST JSON-RPC; respuestas JSON) |
| Autenticación | OAuth 2.1 con PKCE (S256) y registro automático del cliente (Dynamic Client Registration) |
| Descubrimiento | `/.well-known/oauth-protected-resource` y `/.well-known/oauth-authorization-server` |
| Endpoints OAuth | `/oauth/registro`, `/oauth/autorizar`, `/oauth/token` |
| Alcance | `lectura` |
| Renovación | `refresh_token` (para consultas programadas; dura mientras la sesión del SOT siga activa) |

## Cómo se conecta (ChatGPT)

1. ChatGPT → Configuración → Aplicaciones y conectores (modo desarrollador) → **Agregar servidor MCP personalizado**.
2. **Nombre:** `SOT Taller`. **Descripción:** `Consultas de solo lectura del taller (OT, unidades, turnos, técnicos, repuestos)`.
3. **Conexión:** URL del servidor → `https://sistemaoperacionaltaller.pages.dev/mcp`.
4. **Autenticación:** `OAuth`. No hace falta llenar la configuración avanzada: el conector se registra solo.
5. Marque **Entiendo y quiero continuar** → **Crear**.
6. Se abre la pantalla **Conectar «…» al SOT**: la persona entra con **su correo y contraseña del SOT** → **Autorizar acceso de solo lectura**.
7. Listo. Para quitar el acceso: borrar el conector en ChatGPT (o desactivar el usuario en el SOT).

Cada persona se conecta con su propio usuario y el asistente ve exactamente lo que esa persona ve en la app.

## Seguridad

- La contraseña se escribe en la pantalla del SOT, no en el asistente. El asistente recibe tokens propios del conector,
  **cifrados** con la clave `MCP_CLAVE`; dentro va la sesión del usuario, que el asistente no puede leer ni usar directamente.
- Todas las consultas van a la base con la sesión del usuario: se aplican sus **mismos permisos** (reglas RLS).
- Solo se hacen lecturas (`GET`), que la base ejecuta en modo solo lectura. No hay SQL libre: solo fuentes de una lista cerrada,
  campos validados y filtros armados por el conector.
- Nunca se entregan datos personales sensibles (teléfonos, cédulas, correos, contacto de emergencia, claves), aunque el usuario los vea en la app.
- Un usuario inactivo en el SOT no puede conectarse, y si se desactiva, el asistente pierde el acceso al renovar la sesión.
- Si se cambia `MCP_CLAVE` en Cloudflare, todas las conexiones se cortan y hay que volver a conectarse.

## Herramientas

Todas son de solo lectura (`readOnlyHint: true`). Las respuestas traen `consultado_en` (UTC) y `consultado_en_ecuador`.

| Herramienta | Para qué | Parámetros |
|---|---|---|
| `estado_taller` | Foto del momento: OT abiertas por estado, OT más antiguas, unidades paradas con pronóstico de salida, turnos de SID pendientes, trabajos terminados hoy. | — |
| `ver_ot` | Todo de una OT: datos, trabajos con técnicos y horas, solicitudes del chofer, hallazgos, repuestos, terceros, observaciones, historial de estados. | `ot`: número (OT-2026-00012 o solo 12) o id |
| `ver_unidad` | Una unidad: datos, OT abierta y últimas OT, si está parada (motivo y **fecha prevista de salida**), turnos de SID, revisiones de cuadrilla. | `unidad`: código (DP043) o placa |
| `fuentes_de_datos` | Lista de fuentes consultables, su campo de fecha y si admiten consulta incremental. | — |
| `describir_fuente` | Campos de una fuente y su significado. | `fuente` |
| `consultar` | Filas de una fuente con filtros, búsqueda, fechas, orden y paginación. | ver abajo |
| `resumir` | Totales, promedios, mínimos, máximos y conteos agrupados (hasta 20.000 filas). | ver abajo |

### Parámetros de `consultar` y `resumir`

- `fuente` (obligatorio): una de la lista de abajo.
- `filtros`: lista de `{campo, op, valor}`. Operadores: `igual`, `distinto`, `mayor`, `mayor_igual`, `menor`, `menor_igual`, `contiene`, `empieza`, `en` (lista), `es_nulo` (true/false).
- `buscar`: texto que se busca en los campos principales (código, placa, número, descripción…).
- `fecha_desde`, `fecha_hasta`: `AAAA-MM-DD` (día completo, hora de Ecuador) o fecha-hora ISO; filtran el campo de fecha principal (o `campo_fecha`).
- `modificado_desde`: **consulta incremental**: solo filas creadas o cambiadas desde esa fecha-hora (fuentes con «incremental»).
- Solo `consultar`: `columnas`, `orden` (`campo.desc`), `limite` (máx. 500), `desde` (paginación). Responde `total`, `devueltas`, `siguiente_desde`.
- Solo `resumir`: `agrupar_por` (campos; para fechas `campo:dia`, `campo:semana`, `campo:mes`), `medidas` (`{funcion: contar|suma|promedio|minimo|maximo, campo}`), `limite_grupos`.

### Fuentes

| Fuente | Contenido | Fecha principal | Incremental |
|---|---|---|---|
| `ot` | Lista de OT con unidad, estado, horas paradas, trabajos abiertos/terminados | fecha_apertura | no |
| `ordenes_trabajo` | OT completas (diagnóstico, reaperturas) | fecha_apertura | sí |
| `trabajos_ot` | Trabajos de cada OT, técnicos, horas, estado | terminado_en | sí |
| `trabajos_por_tecnico` | Una fila por técnico y trabajo, con sus horas (script 099) | terminado_en | sí |
| `historial_estados_ot` | Cambios de estado de las OT | fecha_hora | sí |
| `solicitudes_chofer`, `hallazgos`, `imprevistos` | Pedidos del chofer, hallazgos y novedades de cada OT | — | sí |
| `observaciones_ot` | Observaciones escritas en las OT | fecha_hora | no |
| `repuestos_ot` | Repuestos despachados a cada OT | fecha | sí |
| `terceros_ot` | Trabajos en talleres externos | — | sí |
| `costos_ot` | Costos por OT (solo con permiso de ver costos) | — | no |
| `control_calidad` | Controles de calidad | — | sí |
| `unidades`, `historial_estados_unidad` | Flota y sus cambios de estado | — | sí |
| `parados`, `seguimiento_parados` | Unidades paradas, pronóstico de salida, liberación, seguimiento | fecha_parada / fecha_hora | sí |
| `turnos_sid` | Turnos de mantenimiento de SID | fecha_solicitud | no |
| `actas` | Actas de recepción y entrega | fecha_hora | no |
| `rescates` | Auxilios en ruta | fecha_reporte | sí |
| `cuadrilla_revisiones`, `cuadrilla_pendientes` | Revisiones de la cuadrilla | fecha_hora | sí / no |
| `montacargas_inspecciones`, `montacargas_inspeccion_items`, `montacargas_asignaciones` | Checklist 360 y novedades de montacargas | fecha | sí |
| `inventario_saldos`, `movimientos_inventario` | Saldos y kardex de bodega | — / fecha | no / sí |
| `compras`, `compras_lineas` | Solicitudes de compra (repuestos pendientes) | fecha | sí / no |
| `catalogo_trabajos` | Tempario | — | no |
| `km_diario` | Km/horómetro por día | fecha | no |
| `llamados_taller` | Llamados de unidades al taller | fecha | sí |
| `tecnicos`, `asistencia`, `ausencias` | Personal (sin datos personales sensibles) | — / fecha | sí |

### Ejemplos (cómo los resuelve el asistente)

- *¿Qué unidades están paradas y por qué?* → `estado_taller` (o `consultar` `parados` con `estado = parado`).
- *¿Qué OT tiene el DP043 y su fecha prevista de salida?* → `ver_unidad` `DP043`.
- *¿Qué trabajos se ejecutaron hoy y quién los realizó?* → `consultar` `trabajos_por_tecnico`, `fecha_desde` = hoy, `estado = terminado`.
- *¿Tiempo promedio por técnico?* → `resumir` `trabajos_por_tecnico`, agrupar por `tecnico_codigo`, medida `promedio` de `horas`.
- *¿Qué repuestos están pendientes y bloquean reparaciones?* → `consultar` `compras` con `vehiculo_parado = true` y estado no cerrado.
- *¿Cuántas unidades fueron liberadas en la semana?* → `resumir` `parados` con `campo_fecha = fecha_salida` y `fecha_desde`.
- *Sincronizar cada 30 minutos sin repetir todo* → `consultar` con `modificado_desde` = hora de la consulta anterior.

## Instalación (una sola vez)

1. Supabase → SQL Editor → correr `base_de_datos/099_mcp_asistentes.sql` (después del 098).
2. Cloudflare → Workers & Pages → el proyecto → **Settings → Variables and secrets** → **Add** (en *Production*):
   `MCP_CLAVE`, tipo **Secret**, un texto largo inventado (40 o más letras y números al azar). Nunca lo pegue en un chat.
3. Subir los archivos del zip y esperar la publicación (o **Deployments → Retry deployment** para que tome la variable).
4. Probar: abrir `https://sistemaoperacionaltaller.pages.dev/.well-known/oauth-authorization-server` → debe mostrar un texto que empieza con `{"issuer":`.

## Archivos

- `lib_servidor/mcp.js`: toda la lógica (OAuth, tokens cifrados, protocolo MCP, herramientas, lista de fuentes).
- `functions/mcp.js`, `functions/oauth/*.js`, `functions/_middleware.js` (direcciones `/.well-known/*`; GitHub web no sube carpetas que empiezan con punto) y `public/_routes.json`: rutas de Cloudflare (solo llaman a la lógica).
- `base_de_datos/099_mcp_asistentes.sql`: vista `v_trabajos_por_tecnico`.
- `pruebas/prueba_mcp.mjs`: prueba de punta a punta (44 comprobaciones).
