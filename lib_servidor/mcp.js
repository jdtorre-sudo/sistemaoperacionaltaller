// Conector para asistentes de IA (MCP, ej. ChatGPT) — SOLO LECTURA.
// Lo usan las funciones de Cloudflare: /mcp, /oauth/* y /.well-known/*.
//
// Cómo funciona:
//  1) El asistente se registra solo (/oauth/registro) y abre /oauth/autorizar: la persona entra con SU usuario del SOT.
//  2) La base (Supabase) le da una sesión de ese usuario. El conector la guarda CIFRADA dentro de sus propios tokens
//     (clave MCP_CLAVE en Cloudflare): el asistente nunca recibe la sesión real de Supabase y no puede usarla para escribir.
//  3) Cada consulta va a la base con la sesión del usuario: se aplican sus mismos permisos (reglas RLS).
//     Solo se hacen lecturas (GET), que la base ejecuta en modo solo lectura. No hay SQL libre.
//  4) Cuando la sesión vence, el asistente la renueva solo (/oauth/token con refresh_token).
//
// Variables en Cloudflare Pages > Settings > Variables:
//   SUPABASE_URL, VITE_SUPABASE_ANON_KEY (ya existen)
//   MCP_CLAVE  (tipo Secret) texto largo inventado (40+ letras y números). Si se cambia, todos deben volver a conectarse.

export const VERSION = '1.0.0'
const PROTOCOLOS = ['2025-06-18', '2025-03-26', '2024-11-05']
const ALCANCE = 'lectura'
const DOMINIO_INTERNO = 'taller.local' // el mismo de src/lib/sesion.tsx

// ------------------------------------------------------------------ utilidades
const enc = new TextEncoder(), dec = new TextDecoder()
const b64u = buf => { let s = ''; const b = new Uint8Array(buf); for (let i = 0; i < b.length; i++) s += String.fromCharCode(b[i]); return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '') }
const deB64u = t => { const s = atob(String(t).replace(/-/g, '+').replace(/_/g, '/')); const b = new Uint8Array(s.length); for (let i = 0; i < s.length; i++) b[i] = s.charCodeAt(i); return b }
const ahora = () => Math.floor(Date.now() / 1000)
export const CORS = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'Authorization, Content-Type, Accept, Mcp-Session-Id, Mcp-Protocol-Version', 'Access-Control-Allow-Methods': 'GET, POST, OPTIONS', 'Access-Control-Expose-Headers': 'WWW-Authenticate, Mcp-Session-Id' }
export const json = (cuerpo, estado = 200, cab = {}) => new Response(JSON.stringify(cuerpo), { status: estado, headers: { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store', ...CORS, ...cab } })
export const origen = req => new URL(req.url).origin
const apikey = env => env.VITE_SUPABASE_ANON_KEY || env.SUPABASE_ANON_KEY
const sbUrl = env => String(env.SUPABASE_URL || env.VITE_SUPABASE_URL || '').replace(/\/+$/, '')

export function configurado(env) {
  const falta = []
  if (!sbUrl(env)) falta.push('SUPABASE_URL')
  if (!apikey(env)) falta.push('VITE_SUPABASE_ANON_KEY')
  if (String(env.MCP_CLAVE || '').length < 24) falta.push('MCP_CLAVE (mínimo 24 caracteres)')
  return falta
}

// ------------------------------------------------------------------ tokens cifrados (AES-GCM con MCP_CLAVE)
const claves = new Map()
async function clave(env) {
  const s = String(env.MCP_CLAVE)
  if (!claves.has(s)) claves.set(s, crypto.subtle.importKey('raw', await crypto.subtle.digest('SHA-256', enc.encode('sot-mcp:' + s)), 'AES-GCM', false, ['encrypt', 'decrypt']))
  return claves.get(s)
}
export async function sellar(env, datos) {
  const iv = crypto.getRandomValues(new Uint8Array(12))
  const c = new Uint8Array(await crypto.subtle.encrypt({ name: 'AES-GCM', iv }, await clave(env), enc.encode(JSON.stringify(datos))))
  const t = new Uint8Array(12 + c.length); t.set(iv); t.set(c, 12)
  return 'sot_' + b64u(t)
}
export async function abrir(env, token, tipo) {
  try {
    if (!String(token || '').startsWith('sot_')) return null
    const t = deB64u(String(token).slice(4))
    const d = JSON.parse(dec.decode(await crypto.subtle.decrypt({ name: 'AES-GCM', iv: t.slice(0, 12) }, await clave(env), t.slice(12))))
    if (d.t !== tipo) return null
    if (d.exp && d.exp < ahora()) return null
    return d
  } catch { return null }
}
async function sha256b64u(texto) { return b64u(await crypto.subtle.digest('SHA-256', enc.encode(texto))) }

// ------------------------------------------------------------------ Supabase (sesión del usuario)
async function sbAuth(env, tipo, cuerpo) {
  const r = await fetch(`${sbUrl(env)}/auth/v1/token?grant_type=${tipo}`, { method: 'POST', headers: { apikey: apikey(env), 'Content-Type': 'application/json' }, body: JSON.stringify(cuerpo) })
  const d = await r.json().catch(() => ({}))
  if (!r.ok || !d.access_token) return { error: d.error_description || d.msg || d.message || 'No se pudo iniciar sesión' }
  return d
}
export const iniciarSesion = (env, correo, clave) => sbAuth(env, 'password', { email: correo, password: clave })
export const renovarSesion = (env, refresh) => sbAuth(env, 'refresh_token', { refresh_token: refresh })

class ErrorSesion extends Error {}
/** GET a la base con la sesión del usuario. Siempre GET: la base lo ejecuta en modo solo lectura. */
async function leer(ctx, ruta, params = {}, conteo = false) {
  const u = new URL(`${sbUrl(ctx.env)}/rest/v1/${ruta}`)
  for (const [k, v] of Object.entries(params)) if (v !== undefined && v !== null && v !== '') u.searchParams.append(k, String(v))
  const cab = { apikey: apikey(ctx.env), Authorization: `Bearer ${ctx.sb}`, Accept: 'application/json' }
  if (conteo) cab.Prefer = 'count=exact'
  const r = await fetch(u, { method: 'GET', headers: cab })
  const texto = await r.text()
  let d = null; try { d = JSON.parse(texto) } catch { /* */ }
  if (r.status === 401 || (d && /jwt expired/i.test(d.message || ''))) throw new ErrorSesion('La sesión venció')
  if (!r.ok) throw new Error((d && (d.message || d.hint)) || texto.slice(0, 200) || `Error ${r.status}`)
  let total = null
  const rango = r.headers.get('content-range')
  if (rango && rango.includes('/')) { const n = Number(rango.split('/')[1]); if (!isNaN(n)) total = n }
  return { filas: d, total }
}
export async function rolDe(env, sb) {
  try { const { filas } = await leer({ env, sb }, 'rpc/rol_actual'); return typeof filas === 'string' ? filas : null } catch { return null }
}

// ------------------------------------------------------------------ datos que se pueden consultar (lista cerrada)
// mod: columnas de fecha de creación/cambio para consultas incrementales. buscar: columnas de texto para «buscar».
const F = (vista, descripcion, extra = {}) => ({ vista, descripcion, buscar: [], mod: [], fecha: null, ...extra })
export const FUENTES = {
  ot: F('v_ot_lista', 'Órdenes de trabajo: número, unidad (código, placa), estado, tipo (motivo_ingreso), prioridad, fecha de apertura y cierre, horas paradas hasta ahora, trabajos abiertos/terminados, solicitudes y hallazgos pendientes. Estados: recepcion, diagnostico, cotizando, esperando_repuestos, en_reparacion, control_calidad, listo_entrega, entregado (= cerrada).', { buscar: ['numero', 'codigo', 'placa', 'falla_reportada', 'cliente'], fecha: 'fecha_apertura' }),
  ordenes_trabajo: F('ordenes_trabajo', 'Órdenes de trabajo (tabla completa, con diagnóstico, observaciones, reaperturas y fecha de cambio). Úsela para consultas incrementales de OT.', { buscar: ['numero', 'falla_reportada', 'diagnostico'], mod: ['creado_en', 'actualizado_en'], fecha: 'fecha_apertura' }),
  trabajos_ot: F('v_ot_trabajos', 'Trabajos (mano de obra) de cada OT: taller, sistema, elemento, trabajo del tempario, horas estándar, estado (pendiente, en_proceso, terminado, no_realizado), origen, técnicos asignados, fecha de terminado.', { buscar: ['intervencion_nombre', 'sistema_nombre', 'elemento_nombre', 'observacion'], mod: ['creado_en', 'actualizado_en'], fecha: 'terminado_en' }),
  trabajos_por_tecnico: F('v_trabajos_por_tecnico', 'Una fila por técnico y trabajo: técnico (código, nombre), OT, unidad, trabajo, estado, horas de ese técnico, porcentaje, fecha de terminado. Para producción y tiempos por técnico. (Requiere el script 099.)', { buscar: ['tecnico_codigo', 'tecnico_nombre', 'ot_numero', 'unidad', 'intervencion_nombre'], mod: ['creado_en', 'modificado_en'], fecha: 'terminado_en' }),
  historial_estados_ot: F('historial_estados_ot', 'Cada cambio de estado de una OT: estado anterior y nuevo, fecha_hora, usuario y comentario (incluye reaperturas).', { buscar: ['comentario'], mod: ['creado_en', 'actualizado_en'], fecha: 'fecha_hora' }),
  solicitudes_chofer: F('ot_solicitudes', 'Lo que reportó el chofer al ingresar la unidad (líneas de solicitud de cada OT) y su estado.', { buscar: ['descripcion'], mod: ['creado_en', 'actualizado_en'] }),
  hallazgos: F('ot_hallazgos', 'Hallazgos encontrados por el taller en cada OT y su estado.', { buscar: ['descripcion'], mod: ['creado_en', 'actualizado_en'] }),
  imprevistos: F('ot_imprevistos', 'Imprevistos y novedades de los trabajos (demoras, faltantes) y su estado.', { mod: ['creado_en', 'actualizado_en'] }),
  observaciones_ot: F('v_observaciones_ot', 'Observaciones escritas en cada OT por técnicos y jefes.', { buscar: ['texto'], fecha: 'fecha_hora' }),
  repuestos_ot: F('v_ot_repuestos', 'Repuestos despachados a cada OT: artículo, cantidad, devuelto, neto, técnico que retiró, trabajo, fecha.', { buscar: ['articulo', 'codigo'], mod: ['creado_en'], fecha: 'fecha' }),
  terceros_ot: F('v_ot_terceros', 'Trabajos de terceros (talleres externos) de cada OT: proveedor, estado, OC, fechas de salida y retorno, factura.', { buscar: ['descripcion', 'proveedor'], mod: ['creado_en'] }),
  costos_ot: F('v_ot_costos', 'Costos de cada OT (repuestos, terceros, mano de obra) por taller. Solo con permiso de ver costos.'),
  control_calidad: F('ot_control_calidad', 'Controles de calidad de las OT.', { mod: ['creado_en', 'actualizado_en'] }),
  unidades: F('v_vehiculos', 'Unidades de la flota: código, placa, tipo, marca, modelo, km/horómetro actual, propiedad (propio/rentado), cliente. DOS estados distintos: «estado» = estado_taller (activo, parado, venta, tramite, inhabilitado, baja, vendido; lo decide el taller) y «estado_flota» / «estado_flota_label» = estado en el sistema de flota SID (ej. LOGISTICA IPSP, EN CAMARONERA). «turno_hoy» (y turno_cliente, turno_camaronera, turno_destino) = asignación del día según SID; «flota_actualizado_en» = última vez que cambió algún dato de flota de la unidad; «chofer» = nombre del chofer asignado. (Datos de flota: requiere el script 124.)', { buscar: ['codigo', 'placa', 'marca', 'modelo', 'nombre_hunter', 'estado_flota_label', 'chofer'], mod: ['creado_en', 'actualizado_en', 'flota_actualizado_en'] }),
  historial_estados_unidad: F('historial_estados_vehiculo', 'Cambios de estado de cada unidad (activo, parado…).', { mod: ['creado_en', 'actualizado_en'] }),
  parados: F('v_parados', 'Unidades paradas: motivo (tipo de daño), fecha de parada, pronóstico de salida, días parado, atraso, repuestos faltantes, responsable, OT, estado y fecha de salida (liberación).', { buscar: ['codigo', 'placa', 'observacion', 'tipo_dano', 'repuestos_faltantes'], mod: ['creado_en'], fecha: 'fecha_parada' }),
  seguimiento_parados: F('parados_seguimiento', 'Notas de seguimiento de cada unidad parada.', { mod: ['creado_en', 'actualizado_en'], fecha: 'fecha_hora' }),
  turnos_sid: F('v_sid_turnos', 'Turnos de mantenimiento que llegan de SID (coordinador de flota): unidad, motivo, prioridad, estado en el taller (pendiente, programado, en_ot, rechazado, cerrado…), hora programada, OT ligada.', { buscar: ['movil_codigo', 'movil_placa', 'motivo', 'solicitante'], fecha: 'fecha_solicitud' }),
  actas: F('v_actas', 'Actas de recepción y entrega de unidades: número, fecha, unidad, conductor, km, estado, novedades, OT.', { buscar: ['numero', 'codigo', 'placa', 'motivo'], fecha: 'fecha_hora' }),
  rescates: F('v_rescates', 'Rescates (auxilios en ruta): unidad, falla, ubicación, técnicos, estado, resultado, OT.', { buscar: ['numero', 'vehiculo', 'falla_reportada', 'ubicacion'], mod: ['creado_en'], fecha: 'fecha_reporte' }),
  cuadrilla_revisiones: F('v_cuadrilla_revisiones', 'Revisiones de la cuadrilla en patio/ruta: unidad, resultado, observación, daños.', { buscar: ['codigo', 'placa', 'observacion'], mod: ['creado_en'], fecha: 'fecha_hora' }),
  cuadrilla_pendientes: F('v_cuadrilla_pendientes', 'Unidades pendientes de revisión por la cuadrilla.'),
  montacargas_inspecciones: F('mc_inspecciones', 'Inspecciones (checklist 360) de montacargas.', { mod: ['creado_en', 'actualizado_en'], fecha: 'fecha' }),
  montacargas_inspeccion_items: F('mc_inspeccion_items', 'Ítems de cada inspección de montacargas (novedades mecánicas).', { mod: ['creado_en', 'actualizado_en'] }),
  montacargas_asignaciones: F('mc_asignaciones', 'Asignaciones de montacargas.', { mod: ['creado_en', 'actualizado_en'] }),
  inventario_saldos: F('v_saldos_articulo', 'Saldo de cada artículo de bodega: código, nombre, tipo, saldo, mínimo, máximo, estado (OK, BAJO MÍNIMO, SIN STOCK, NEGATIVO), último movimiento.', { buscar: ['codigo', 'nombre', 'ubicacion'] }),
  movimientos_inventario: F('v_movimientos_base', 'Entradas y salidas de bodega (kardex): fecha, artículo, cantidad, OT, móvil, proveedor, factura.', { buscar: ['codigo', 'articulo', 'movil', 'ot_numero', 'ot_referencia', 'proveedor', 'factura'], mod: ['creado_en', 'modificado_en'], fecha: 'fecha' }),
  compras: F('v_compras', 'Solicitudes de compra: número, fecha, OT, unidad, estado, prioridad, proveedor, OC, fecha de entrega estimada, si la unidad está parada, días abierta.', { buscar: ['numero', 'ot_numero', 'vehiculo', 'proveedor', 'detalle', 'justificacion'], mod: ['creado_en'], fecha: 'fecha' }),
  compras_lineas: F('v_compras_lineas', 'Líneas (ítems) de cada solicitud de compra.'),
  catalogo_trabajos: F('v_catalogo_trabajos', 'Tempario: trabajos del catálogo con sus horas estándar por taller y sistema.', { buscar: ['sistema', 'intervencion', 'codigo'] }),
  km_diario: F('v_odometro_diario', 'Lectura de km/horómetro por día de cada unidad.', { buscar: ['codigo'], fecha: 'fecha' }),
  llamados_taller: F('llamados_taller', 'Llamados de unidades al taller.', { mod: ['creado_en', 'actualizado_en'], fecha: 'fecha' }),
  tecnicos: F('tecnicos', 'Técnicos y personal del taller: código, nombres, especialidad, cargo, activo.', { buscar: ['codigo', 'nombres', 'cargo'], mod: ['creado_en', 'actualizado_en'] }),
  asistencia: F('asistencia', 'Asistencia diaria del personal.', { mod: ['creado_en', 'actualizado_en'], fecha: 'fecha' }),
  ausencias: F('ausencias', 'Ausencias, vacaciones y permisos del personal.', { mod: ['creado_en', 'actualizado_en'] })
}

// Datos personales que nunca se entregan al asistente (aunque el usuario los vea en la app)
const PRIVADO = /(telefono|celular|cedula|correo|email|clave|password|contrasena|token|secret|contacto_emergencia)/i
function limpiar(v) {
  if (Array.isArray(v)) return v.map(limpiar)
  if (v && typeof v === 'object') { const o = {}; for (const [k, x] of Object.entries(v)) if (!PRIVADO.test(k)) o[k] = limpiar(x); return o }
  return v
}

// ------------------------------------------------------------------ armado de filtros (sin SQL libre)
const NOMBRE = /^[a-z_][a-z0-9_]{0,62}$/
const OPS = { igual: 'eq', distinto: 'neq', mayor: 'gt', mayor_igual: 'gte', menor: 'lt', menor_igual: 'lte', contiene: 'ilike', empieza: 'ilike', en: 'in', es_nulo: 'is' }
const campo = c => { const s = String(c || '').trim().toLowerCase(); if (!NOMBRE.test(s)) throw new Error(`Campo no válido: «${c}»`); if (PRIVADO.test(s)) throw new Error(`El campo «${c}» es un dato personal y no se entrega.`); return s }
const valorPg = v => { const s = String(v ?? ''); return /[,().:"\s]/.test(s) ? '"' + s.replace(/\\/g, '\\\\').replace(/"/g, '\\"') + '"' : s }
const comodin = v => String(v ?? '').replace(/[*%]/g, '')
function zonaIso(v, nombre) {
  const s = String(v || '').trim()
  if (!s) return null
  const d = new Date(/^\d{4}-\d{2}-\d{2}$/.test(s) ? s + 'T00:00:00-05:00' : s)
  if (isNaN(d.getTime())) throw new Error(`${nombre}: fecha no válida «${v}». Use AAAA-MM-DD o fecha y hora ISO.`)
  return d.toISOString()
}
function armarFiltros(fuente, a) {
  const p = []
  for (const f of a.filtros || []) {
    const c = campo(f.campo), op = OPS[f.op]
    if (!op) throw new Error(`Operador no válido: «${f.op}». Use: ${Object.keys(OPS).join(', ')}.`)
    let v
    if (f.op === 'en') { const lista = Array.isArray(f.valor) ? f.valor : String(f.valor ?? '').split(','); v = `(${lista.map(valorPg).join(',')})` }
    else if (f.op === 'es_nulo') v = f.valor === false || f.valor === 'false' ? 'not.null' : 'null'
    else if (f.op === 'contiene') v = `*${comodin(f.valor)}*`
    else if (f.op === 'empieza') v = `${comodin(f.valor)}*`
    else v = String(f.valor ?? '')
    p.push([c, f.op === 'es_nulo' && v === 'not.null' ? 'not.is.null' : `${op}.${v}`])
  }
  const o = []
  if (a.buscar && String(a.buscar).trim()) {
    if (!fuente.buscar.length) throw new Error('Esta fuente no tiene búsqueda de texto; use filtros con «contiene».')
    const t = comodin(String(a.buscar).trim())
    o.push(fuente.buscar.map(c => `${c}.ilike.${valorPg('*' + t + '*')}`).join(','))
  }
  if (a.modificado_desde) {
    if (!fuente.mod.length) throw new Error('Esta fuente no tiene fecha de cambio; filtre por su campo de fecha.')
    const d = zonaIso(a.modificado_desde, 'modificado_desde')
    o.push(fuente.mod.map(c => `${c}.gte.${valorPg(d)}`).join(','))
  }
  if (o.length === 1) p.push(['or', `(${o[0]})`])
  else if (o.length > 1) p.push(['and', `(${o.map(x => `or(${x})`).join(',')})`])
  if (a.fecha_desde || a.fecha_hasta) {
    const fc = a.campo_fecha ? campo(a.campo_fecha) : fuente.fecha
    if (!fc) throw new Error('Esta fuente no tiene un campo de fecha principal; indique campo_fecha.')
    if (a.fecha_desde) p.push([fc, `gte.${zonaIso(a.fecha_desde, 'fecha_desde')}`])
    if (a.fecha_hasta) { const s = String(a.fecha_hasta).trim(); p.push([fc, /^\d{4}-\d{2}-\d{2}$/.test(s) ? `lt.${new Date(new Date(s + 'T00:00:00-05:00').getTime() + 864e5).toISOString()}` : `lte.${zonaIso(s, 'fecha_hasta')}`]) }
  }
  return p
}
async function leerFuente(ctx, nombre, a, { limite, desde, columnas, conteo }) {
  const fuente = FUENTES[nombre]
  if (!fuente) throw new Error(`Fuente desconocida «${nombre}». Use la herramienta fuentes_de_datos para ver la lista.`)
  const u = new URL(`${sbUrl(ctx.env)}/rest/v1/${fuente.vista}`)
  u.searchParams.set('select', columnas && columnas.length ? columnas.map(campo).join(',') : '*')
  for (const [k, v] of armarFiltros(fuente, a)) u.searchParams.append(k, v)
  if (a.orden) {
    const partes = String(a.orden).split(',').map(x => { const [c, d] = x.trim().split('.'); return `${campo(c)}.${d === 'asc' ? 'asc' : 'desc'}.nullslast` })
    u.searchParams.set('order', partes.join(','))
  } else if (fuente.fecha) u.searchParams.set('order', `${fuente.fecha}.desc.nullslast`)
  u.searchParams.set('limit', String(limite)); u.searchParams.set('offset', String(desde))
  const ruta = u.pathname.replace(/^.*\/rest\/v1\//, '') + u.search
  const { filas, total } = await leer(ctx, ruta, {}, conteo)
  return { filas: limpiar(filas || []), total }
}

// ------------------------------------------------------------------ herramientas
const ecuador = d => new Date(new Date(d).getTime() - 5 * 3600e3).toISOString().replace('T', ' ').slice(0, 19) + ' (Ecuador)'
const sello = () => { const n = new Date().toISOString(); return { consultado_en: n, consultado_en_ecuador: ecuador(n) } }
const ESQ_FILTROS = {
  type: 'array', description: 'Condiciones (todas deben cumplirse).',
  items: { type: 'object', properties: { campo: { type: 'string' }, op: { type: 'string', enum: Object.keys(OPS) }, valor: { description: 'Texto, número, lista (para «en») o true/false (para «es_nulo»).' } }, required: ['campo', 'op'] }
}
const ESQ_COMUNES = {
  fuente: { type: 'string', enum: Object.keys(FUENTES), description: 'Qué datos consultar (vea fuentes_de_datos).' },
  filtros: ESQ_FILTROS,
  buscar: { type: 'string', description: 'Texto a buscar en los campos principales de la fuente (código, placa, número, descripción…).' },
  fecha_desde: { type: 'string', description: 'AAAA-MM-DD (hora de Ecuador) o fecha-hora ISO. Filtra el campo de fecha principal de la fuente.' },
  fecha_hasta: { type: 'string', description: 'AAAA-MM-DD (incluye todo ese día) o fecha-hora ISO.' },
  campo_fecha: { type: 'string', description: 'Opcional: otro campo de fecha para fecha_desde/fecha_hasta.' },
  modificado_desde: { type: 'string', description: 'Consulta incremental: solo filas creadas o cambiadas desde esta fecha-hora ISO.' }
}
const SOLO_LECTURA = { readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false }

export const HERRAMIENTAS = [
  {
    name: 'estado_taller', title: 'Estado actual del taller',
    description: 'Foto del momento: OT abiertas por estado, OT abiertas más antiguas (demoradas), unidades paradas con pronóstico de salida, turnos de SID pendientes y trabajos terminados hoy.',
    inputSchema: { type: 'object', properties: {} }, annotations: SOLO_LECTURA
  },
  {
    name: 'ver_ot', title: 'Detalle de una OT',
    description: 'Todo de una orden de trabajo: datos, trabajos con técnicos y horas, solicitudes del chofer, hallazgos, repuestos, terceros, observaciones e historial de estados. Acepta el número (ej. OT-2026-00012, o solo 12) o el id.',
    inputSchema: { type: 'object', properties: { ot: { type: 'string' } }, required: ['ot'] }, annotations: SOLO_LECTURA
  },
  {
    name: 'ver_unidad', title: 'Detalle de una unidad',
    description: 'Una unidad por código (ej. DP043) o placa: datos, estado en el taller y estado en el sistema de flota SID con el turno de hoy y la hora del último cambio (bloque «flota»), OT abierta y últimas OT, si está parada (motivo y fecha prevista de salida), turnos de SID y últimas revisiones de cuadrilla.',
    inputSchema: { type: 'object', properties: { unidad: { type: 'string' } }, required: ['unidad'] }, annotations: SOLO_LECTURA
  },
  {
    name: 'fuentes_de_datos', title: 'Fuentes de datos disponibles',
    description: 'Lista de las fuentes que se pueden consultar con «consultar» y «resumir», con qué contiene cada una, su campo de fecha y si admite consultas incrementales.',
    inputSchema: { type: 'object', properties: {} }, annotations: SOLO_LECTURA
  },
  {
    name: 'describir_fuente', title: 'Campos de una fuente',
    description: 'Los campos (columnas) de una fuente y, si hay, su significado. Úsela antes de filtrar por un campo que no conoce.',
    inputSchema: { type: 'object', properties: { fuente: ESQ_COMUNES.fuente }, required: ['fuente'] }, annotations: SOLO_LECTURA
  },
  {
    name: 'consultar', title: 'Consultar datos',
    description: 'Lee filas de una fuente con filtros, búsqueda, rango de fechas, orden y paginación. Devuelve el total, las filas y «siguiente_desde» para pedir la página siguiente. Para totales o promedios use «resumir».',
    inputSchema: {
      type: 'object', required: ['fuente'],
      properties: {
        ...ESQ_COMUNES,
        columnas: { type: 'array', items: { type: 'string' }, description: 'Campos a traer (por defecto todos).' },
        orden: { type: 'string', description: 'campo.asc o campo.desc (varios separados por coma). Por defecto, la fecha principal descendente.' },
        limite: { type: 'integer', minimum: 1, maximum: 500, description: 'Filas por página (máx. 500, por defecto 100).' },
        desde: { type: 'integer', minimum: 0, description: 'Desde qué fila (paginación).' }
      }
    }, annotations: SOLO_LECTURA
  },
  {
    name: 'resumir', title: 'Totales, promedios y agrupaciones',
    description: 'Agrupa y calcula sobre una fuente (con los mismos filtros de «consultar»): contar, suma, promedio, mínimo, máximo. Ej.: horas por técnico, OT por estado, paradas por tipo de daño. Lee hasta 20.000 filas.',
    inputSchema: {
      type: 'object', required: ['fuente'],
      properties: {
        ...ESQ_COMUNES,
        agrupar_por: { type: 'array', items: { type: 'string' }, description: 'Campos para agrupar (vacío = un solo total). Para fechas puede usar campo:dia, campo:semana o campo:mes.' },
        medidas: {
          type: 'array', description: 'Qué calcular (por defecto contar).',
          items: { type: 'object', properties: { funcion: { type: 'string', enum: ['contar', 'suma', 'promedio', 'minimo', 'maximo'] }, campo: { type: 'string' } }, required: ['funcion'] }
        },
        limite_grupos: { type: 'integer', minimum: 1, maximum: 500, description: 'Máximo de grupos a devolver (por defecto 100).' }
      }
    }, annotations: SOLO_LECTURA
  }
]

const uno = async (ctx, ruta) => (await leer(ctx, ruta)).filas?.[0] || null
const lista = async (ctx, ruta) => limpiar((await leer(ctx, ruta)).filas || [])

async function estadoTaller(ctx) {
  const abiertas = await lista(ctx, 'v_ot_lista?select=numero,codigo,placa,estado,motivo_ingreso,prioridad,fecha_apertura,horas_parado_actual,trabajos_abiertos,trabajos_terminados&estado=neq.entregado&anulado=is.false&order=fecha_apertura.asc&limit=1000')
  const porEstado = {}
  for (const o of abiertas) porEstado[o.estado] = (porEstado[o.estado] || 0) + 1
  const hoy = new Date(Date.now() - 5 * 3600e3).toISOString().slice(0, 10)
  const inicioHoy = new Date(hoy + 'T00:00:00-05:00').toISOString()
  const [parados, turnos, terminados] = await Promise.all([
    lista(ctx, 'v_parados?select=codigo,placa,tipo_dano,categoria,fecha_parada,pronostico_actual,dias_parado,atraso,dias_para_salida,repuestos_faltantes,responsable,ot_numero,ot_estado,compras_pendientes&estado=eq.parado&anulado=is.false&order=dias_parado.desc.nullslast&limit=200').catch(e => [{ error: e.message }]),
    lista(ctx, 'v_sid_turnos?select=movil_codigo,motivo,prioridad,estado,hora_programada,fecha_solicitud,turno,ot_numero&estado=in.(pendiente,programado)&order=fecha_solicitud.asc&limit=200').catch(e => [{ error: e.message }]),
    leer(ctx, `v_ot_trabajos?select=id&estado=eq.terminado&anulado=is.false&terminado_en=gte.${inicioHoy}&limit=1`, {}, true).then(r => r.total).catch(() => null)
  ])
  return {
    ...sello(),
    ot_abiertas: abiertas.length, ot_abiertas_por_estado: porEstado,
    ot_mas_antiguas: abiertas.slice(0, 20).map(o => ({ ...o, dias_abierta: Math.round((Date.now() - new Date(o.fecha_apertura).getTime()) / 864e5 * 10) / 10 })),
    unidades_paradas: parados.length, paradas: parados,
    turnos_sid_pendientes: turnos.length, turnos_sid: turnos,
    trabajos_terminados_hoy: terminados
  }
}

async function verOt(ctx, a) {
  const t = String(a.ot || '').trim()
  if (!t) throw new Error('Indique el número de OT.')
  let ot = null
  if (/^[0-9a-f-]{36}$/i.test(t)) ot = await uno(ctx, `ordenes_trabajo?select=*&id=eq.${t}`)
  if (!ot) ot = await uno(ctx, `ordenes_trabajo?select=*&numero=eq.${encodeURIComponent(t.toUpperCase())}`)
  if (!ot && /^\d+$/.test(t)) {
    const posibles = await lista(ctx, `ordenes_trabajo?select=id,numero&numero=like.*-${t.padStart(5, '0')}&order=fecha_apertura.desc&limit=5`)
    if (posibles.length === 1) ot = await uno(ctx, `ordenes_trabajo?select=*&id=eq.${posibles[0].id}`)
    else if (posibles.length > 1) return { ...sello(), aviso: 'Hay varias OT con ese número; elija una.', posibles }
  }
  if (!ot) return { ...sello(), aviso: `No se encontró la OT «${t}» (o su usuario no tiene permiso para verla).` }
  const id = ot.id, q = `orden_trabajo_id=eq.${id}`
  const [resumen, trabajos, solicitudes, hallazgos, repuestos, terceros, observaciones, historial] = await Promise.all([
    uno(ctx, `v_ot_lista?select=codigo,placa,tipo_vehiculo,propiedad,cliente,horas_parado_actual,trabajos_abiertos,trabajos_terminados,solicitudes_pendientes,hallazgos_pendientes&id=eq.${id}`),
    lista(ctx, `v_ot_trabajos?select=numero_linea,taller,sistema_nombre,elemento_nombre,intervencion_nombre,cantidad,horas_estandar,horas_registradas,estado,origen,causa,observacion,motivo_no_realizado,terminado_en,tecnicos,solicitud_descripcion,hallazgo_descripcion&${q}&anulado=is.false&order=numero_linea`),
    lista(ctx, `ot_solicitudes?select=*&${q}&anulado=is.false&order=numero_linea`).catch(() => []),
    lista(ctx, `ot_hallazgos?select=*&${q}&anulado=is.false`).catch(() => []),
    lista(ctx, `v_ot_repuestos?select=numero_linea,codigo,articulo,cantidad,devuelto,neto,tecnico_nombre,trabajo_intervencion,fecha&${q}&anulado=is.false&order=numero_linea`).catch(() => []),
    lista(ctx, `v_ot_terceros?select=descripcion,proveedor,estado,oc_numero,fecha_salida,fecha_retorno,factura_numero&${q}&anulado=is.false`).catch(() => []),
    lista(ctx, `v_observaciones_ot?select=fecha_hora,texto,tecnico_nombre,usuario&${q}&anulado=is.false&order=fecha_hora`).catch(() => []),
    lista(ctx, `historial_estados_ot?select=fecha_hora,estado_anterior,estado_nuevo,comentario&${q}&order=fecha_hora`).catch(() => [])
  ])
  return { ...sello(), ot: limpiar({ ...ot, ...(resumen || {}) }), trabajos, solicitudes_chofer: solicitudes, hallazgos, repuestos, terceros, observaciones, historial_estados: historial }
}

async function verUnidad(ctx, a) {
  const t = String(a.unidad || '').trim().toUpperCase()
  if (!t) throw new Error('Indique el código o la placa de la unidad.')
  let u = await uno(ctx, `v_vehiculos?select=*&or=(codigo.eq.${valorPg(t)},placa.eq.${valorPg(t)})`)
  if (!u) {
    const m = t.match(/^([A-Z]+)0*(\d+)$/)
    if (m) u = await uno(ctx, `v_vehiculos?select=*&codigo=in.(${[m[1] + m[2], m[1] + m[2].padStart(3, '0'), m[1] + m[2].padStart(4, '0')].join(',')})`)
  }
  if (!u) {
    const posibles = await lista(ctx, `v_vehiculos?select=codigo,placa,tipo_vehiculo,estado&or=(codigo.ilike.${valorPg('*' + comodin(t) + '*')},placa.ilike.${valorPg('*' + comodin(t) + '*')})&limit=10`)
    return { ...sello(), aviso: posibles.length ? 'No hay una unidad exacta con ese código; ¿es alguna de estas?' : `No se encontró la unidad «${t}».`, posibles }
  }
  const q = `vehiculo_id=eq.${u.id}`
  const [ots, parados, turnos, revisiones] = await Promise.all([
    lista(ctx, `v_ot_lista?select=numero,estado,motivo_ingreso,prioridad,fecha_apertura,fecha_cierre,falla_reportada,horas_parado_actual,trabajos_abiertos,trabajos_terminados&${q}&anulado=is.false&order=fecha_apertura.desc&limit=10`),
    lista(ctx, `v_parados?select=tipo_dano,categoria,fecha_parada,pronostico_inicial,pronostico_actual,dias_parado,atraso,dias_para_salida,repuestos_faltantes,responsable,observacion,estado,fecha_salida,ot_numero,ultimo_seguimiento&${q}&anulado=is.false&order=fecha_parada.desc&limit=5`).catch(() => []),
    lista(ctx, `v_sid_turnos?select=motivo,prioridad,estado,fecha_solicitud,hora_programada,turno,ot_numero&${q}&order=fecha_solicitud.desc&limit=5`).catch(() => []),
    lista(ctx, `v_cuadrilla_revisiones?select=fecha_hora,resultado,observacion,revisado_por&${q}&anulado=is.false&order=fecha_hora.desc&limit=5`).catch(() => [])
  ])
  const sinc = await lista(ctx, 'flota_sincronizaciones?select=creado_en&order=creado_en.desc&limit=1').catch(() => [])
  const flota = {
    estado_taller: u.estado ?? null, estado_flota: u.estado_flota ?? null, estado_flota_label: u.estado_flota_label ?? null,
    observacion_flota: u.observaciones_flota ?? null, turno_hoy: u.turno_hoy ?? null, chofer: u.chofer ?? null,
    estado_flota_actualizado_en: u.flota_actualizado_en ?? null, ultima_sincronizacion: sinc[0]?.creado_en || null,
    nota: 'estado_taller lo decide el taller; estado_flota viene de SID y se revisa cada 5 minutos de 06:00 a 23:00. El historial de viajes está en SID.'
  }
  const abierta = ots.find(o => o.estado !== 'entregado') || null
  const parado = parados.find(p => p.estado === 'parado') || null
  return { ...sello(), unidad: limpiar(u), flota: limpiar(flota), ot_abierta: abierta, parado_actual: parado, fecha_prevista_salida: parado?.pronostico_actual || null, ultimas_ot: ots, historial_paradas: parados, turnos_sid: turnos, revisiones_cuadrilla: revisiones }
}

async function describirFuente(ctx, a) {
  const f = FUENTES[a.fuente]
  if (!f) throw new Error(`Fuente desconocida «${a.fuente}».`)
  const [muestra, dicc] = await Promise.all([
    leer(ctx, `${f.vista}?select=*&limit=1`).then(r => r.filas?.[0] || null),
    lista(ctx, `v_diccionario_datos?select=campo,tipo,significado&tabla=eq.${f.vista}&order=orden`).catch(() => [])
  ])
  const sig = new Map(dicc.map(d => [d.campo, d]))
  const nombres = dicc.length ? dicc.map(d => d.campo) : Object.keys(muestra || {})
  return {
    fuente: a.fuente, descripcion: f.descripcion, campo_fecha: f.fecha, incremental: f.mod.length > 0, campos_busqueda: f.buscar,
    campos: nombres.filter(n => !PRIVADO.test(n)).map(n => ({ campo: n, tipo: sig.get(n)?.tipo || (muestra ? typeof muestra[n] : null), significado: sig.get(n)?.significado || null })),
    aviso: !dicc.length && !muestra ? 'No hay filas visibles para su usuario; no se pudieron listar los campos.' : undefined
  }
}

async function consultar(ctx, a) {
  const limite = Math.min(500, Math.max(1, Number(a.limite) || 100)), desde = Math.max(0, Number(a.desde) || 0)
  const { filas, total } = await leerFuente(ctx, a.fuente, a, { limite, desde, columnas: a.columnas, conteo: true })
  const sig = total != null ? (desde + filas.length < total ? desde + filas.length : null) : (filas.length === limite ? desde + limite : null)
  return { ...sello(), fuente: a.fuente, total, desde, devueltas: filas.length, siguiente_desde: sig, filas }
}

function claveFecha(v, modo) {
  if (!v) return null
  const d = new Date(new Date(v).getTime() - 5 * 3600e3)
  if (isNaN(d.getTime())) return String(v)
  if (modo === 'dia') return d.toISOString().slice(0, 10)
  if (modo === 'mes') return d.toISOString().slice(0, 7)
  const w = (d.getUTCDay() + 6) % 7; d.setUTCDate(d.getUTCDate() - w); return 'semana ' + d.toISOString().slice(0, 10)
}
async function resumir(ctx, a) {
  const grupos = (a.agrupar_por || []).map(g => { const [c, m] = String(g).split(':'); return { c: campo(c), m: ['dia', 'semana', 'mes'].includes(m) ? m : null, n: String(g) } })
  const medidas = (a.medidas && a.medidas.length ? a.medidas : [{ funcion: 'contar' }]).map(m => ({ f: m.funcion, c: m.campo ? campo(m.campo) : null }))
  for (const m of medidas) if (m.f !== 'contar' && !m.c) throw new Error(`La medida «${m.f}» necesita un campo.`)
  const cols = [...new Set([...grupos.map(g => g.c), ...medidas.filter(m => m.c).map(m => m.c)])]
  const filas = []; let total = null
  for (let desde = 0; desde < 20000; desde += 1000) {
    const r = await leerFuente(ctx, a.fuente, { ...a, orden: undefined }, { limite: 1000, desde, columnas: cols, conteo: desde === 0 })
    if (desde === 0) total = r.total
    filas.push(...r.filas); if (r.filas.length < 1000) break
  }
  const mapa = new Map()
  for (const f of filas) {
    const k = grupos.map(g => g.m ? claveFecha(f[g.c], g.m) : (f[g.c] ?? null))
    const id = JSON.stringify(k)
    let g = mapa.get(id); if (!g) { g = { k, acc: medidas.map(() => ({ n: 0, s: 0, min: null, max: null })) }; mapa.set(id, g) }
    medidas.forEach((m, i) => {
      const x = g.acc[i]
      if (m.f === 'contar') { if (!m.c || (f[m.c] !== null && f[m.c] !== undefined)) x.n++; return }
      const v = Number(f[m.c]); if (f[m.c] === null || f[m.c] === undefined || f[m.c] === '' || isNaN(v)) return
      x.n++; x.s += v; x.min = x.min === null ? v : Math.min(x.min, v); x.max = x.max === null ? v : Math.max(x.max, v)
    })
  }
  const r3 = v => v === null ? null : Math.round(v * 1000) / 1000
  const nombreMedida = m => m.f === 'contar' ? (m.c ? `contar_${m.c}` : 'cantidad') : `${m.f}_${m.c}`
  let salida = [...mapa.values()].map(g => {
    const o = {}; grupos.forEach((x, i) => { o[x.n] = g.k[i] })
    medidas.forEach((m, i) => { const x = g.acc[i]; o[nombreMedida(m)] = m.f === 'contar' ? x.n : m.f === 'suma' ? r3(x.s) : m.f === 'promedio' ? (x.n ? r3(x.s / x.n) : null) : m.f === 'minimo' ? r3(x.min) : r3(x.max) })
    return o
  })
  const primera = nombreMedida(medidas[0])
  salida.sort((x, y) => (Number(y[primera]) || 0) - (Number(x[primera]) || 0))
  const lim = Math.min(500, Math.max(1, Number(a.limite_grupos) || 100))
  return { ...sello(), fuente: a.fuente, filas_leidas: filas.length, total_filas: total, incompleto: total != null && filas.length < total, grupos: salida.length, resultado: salida.slice(0, lim) }
}

async function ejecutar(ctx, nombre, a) {
  switch (nombre) {
    case 'estado_taller': return estadoTaller(ctx)
    case 'ver_ot': return verOt(ctx, a)
    case 'ver_unidad': return verUnidad(ctx, a)
    case 'fuentes_de_datos': return { fuentes: Object.entries(FUENTES).map(([k, f]) => ({ fuente: k, descripcion: f.descripcion, campo_fecha: f.fecha, incremental: f.mod.length > 0, busqueda: f.buscar })) }
    case 'describir_fuente': return describirFuente(ctx, a)
    case 'consultar': return consultar(ctx, a)
    case 'resumir': return resumir(ctx, a)
    default: throw new Error(`Herramienta desconocida: ${nombre}`)
  }
}

// ------------------------------------------------------------------ protocolo MCP (JSON-RPC sobre HTTP)
export const INSTRUCCIONES = 'Conector de SOLO LECTURA del Sistema de Operaciones del Taller (SOT) de Distrilógico. ' +
  'Usa los permisos del usuario que se conectó. Para preguntas generales use estado_taller; para una OT, ver_ot; para una unidad, ver_unidad. ' +
  'Para cualquier otra consulta: fuentes_de_datos → describir_fuente → consultar (filas) o resumir (totales y promedios). ' +
  'Las fechas se guardan en UTC; Ecuador es UTC-5. Horas en decimal (1.5 = 1 h 30 min). No se puede crear, editar ni anular nada.'

const rpcError = (id, code, message) => ({ jsonrpc: '2.0', id: id ?? null, error: { code, message } })
async function atender(ctx, m) {
  const id = m.id
  if (m.method === 'initialize') {
    const pedido = m.params?.protocolVersion
    return { jsonrpc: '2.0', id, result: { protocolVersion: PROTOCOLOS.includes(pedido) ? pedido : PROTOCOLOS[0], capabilities: { tools: { listChanged: false } }, serverInfo: { name: 'sot-taller-distrilogico', title: 'SOT Taller Distrilógico', version: VERSION }, instructions: INSTRUCCIONES } }
  }
  if (m.method === 'ping') return { jsonrpc: '2.0', id, result: {} }
  if (m.method === 'tools/list') return { jsonrpc: '2.0', id, result: { tools: HERRAMIENTAS } }
  if (m.method === 'resources/list') return { jsonrpc: '2.0', id, result: { resources: [] } }
  if (m.method === 'prompts/list') return { jsonrpc: '2.0', id, result: { prompts: [] } }
  if (m.method === 'tools/call') {
    const nombre = m.params?.name, args = m.params?.arguments || {}
    if (!HERRAMIENTAS.some(h => h.name === nombre)) return rpcError(id, -32602, `Herramienta desconocida: ${nombre}`)
    try {
      const r = await ejecutar(ctx, nombre, args)
      return { jsonrpc: '2.0', id, result: { content: [{ type: 'text', text: JSON.stringify(r) }], structuredContent: r } }
    } catch (e) {
      if (e instanceof ErrorSesion) throw e
      return { jsonrpc: '2.0', id, result: { content: [{ type: 'text', text: 'Error: ' + (e.message || String(e)) }], isError: true } }
    }
  }
  return rpcError(id, -32601, `Método no disponible: ${m.method}`)
}

export function sinAutorizacion(req, motivo = 'Se requiere iniciar sesión') {
  const o = origen(req)
  return json({ error: 'invalid_token', error_description: motivo }, 401, { 'WWW-Authenticate': `Bearer realm="SOT", resource_metadata="${o}/.well-known/oauth-protected-resource", error="invalid_token", error_description="${motivo}"` })
}

export async function manejarMcp(req, env) {
  if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: CORS })
  if (req.method !== 'POST') return json({ error: 'Use POST (MCP Streamable HTTP).' }, 405, { Allow: 'POST, OPTIONS' })
  const falta = configurado(env)
  if (falta.length) return json({ error: 'Conector sin configurar en Cloudflare: falta ' + falta.join(', ') }, 503)
  const auth = req.headers.get('authorization') || ''
  const tok = await abrir(env, auth.replace(/^Bearer\s+/i, ''), 'acc')
  if (!tok) return sinAutorizacion(req, auth ? 'Sesión vencida o no válida' : 'Se requiere iniciar sesión')
  let cuerpo
  try { cuerpo = await req.json() } catch { return json(rpcError(null, -32700, 'JSON no válido'), 400) }
  const ctx = { env, sb: tok.a }
  const lote = Array.isArray(cuerpo) ? cuerpo : [cuerpo]
  const respuestas = []
  try {
    for (const m of lote) {
      if (!m || m.jsonrpc !== '2.0' || typeof m.method !== 'string') { respuestas.push(rpcError(m?.id, -32600, 'Pedido no válido')); continue }
      if (m.id === undefined || m.id === null) continue // notificación: no lleva respuesta
      respuestas.push(await atender(ctx, m))
    }
  } catch (e) {
    if (e instanceof ErrorSesion) return sinAutorizacion(req, 'Sesión vencida')
    throw e
  }
  if (!respuestas.length) return new Response(null, { status: 202, headers: CORS })
  return json(Array.isArray(cuerpo) ? respuestas : respuestas[0])
}

// ------------------------------------------------------------------ OAuth 2.1 (registro, autorización con usuario del SOT, tokens)
export function metadatosRecurso(req) {
  const o = origen(req)
  return json({ resource: `${o}/mcp`, authorization_servers: [o], scopes_supported: [ALCANCE], bearer_methods_supported: ['header'], resource_name: 'SOT Taller Distrilógico (solo lectura)', resource_documentation: `${o}/` })
}
export function metadatosServidor(req) {
  const o = origen(req)
  return json({
    issuer: o, authorization_endpoint: `${o}/oauth/autorizar`, token_endpoint: `${o}/oauth/token`, registration_endpoint: `${o}/oauth/registro`,
    response_types_supported: ['code'], response_modes_supported: ['query'], grant_types_supported: ['authorization_code', 'refresh_token'],
    code_challenge_methods_supported: ['S256'], token_endpoint_auth_methods_supported: ['none', 'client_secret_post', 'client_secret_basic'],
    scopes_supported: [ALCANCE], service_documentation: `${o}/`
  })
}

const urlValida = u => { try { const x = new URL(u); return x.protocol === 'https:' || ((x.protocol === 'http:') && ['localhost', '127.0.0.1'].includes(x.hostname)) } catch { return false } }
export async function registrar(req, env) {
  if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: CORS })
  if (req.method !== 'POST') return json({ error: 'invalid_request' }, 405)
  const falta = configurado(env); if (falta.length) return json({ error: 'server_error', error_description: 'Falta ' + falta.join(', ') }, 503)
  let d; try { d = await req.json() } catch { return json({ error: 'invalid_client_metadata', error_description: 'JSON no válido' }, 400) }
  const uris = Array.isArray(d.redirect_uris) ? d.redirect_uris.map(String) : []
  if (!uris.length || uris.length > 10 || !uris.every(urlValida)) return json({ error: 'invalid_redirect_uri', error_description: 'redirect_uris debe tener direcciones https.' }, 400)
  const nombre = String(d.client_name || 'Asistente').slice(0, 80)
  const client_id = await sellar(env, { t: 'cli', u: uris, n: nombre })
  return json({
    client_id, client_id_issued_at: ahora(), client_name: nombre, redirect_uris: uris,
    grant_types: ['authorization_code', 'refresh_token'], response_types: ['code'], token_endpoint_auth_method: 'none', scope: ALCANCE
  }, 201)
}

const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]))
function pagina(titulo, cuerpo, estado = 200) {
  return new Response(`<!doctype html><html lang="es"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>${esc(titulo)}</title>
<style>body{font-family:system-ui,sans-serif;background:#0f172a;margin:0;min-height:100vh;display:flex;align-items:center;justify-content:center;color:#0f172a}
.c{background:#fff;border-radius:16px;padding:28px;max-width:380px;width:calc(100% - 32px);box-shadow:0 10px 30px #0006}h1{font-size:19px;margin:0 0 6px}p{font-size:13px;color:#475569;line-height:1.45}
label{display:block;font-size:12px;font-weight:700;margin:14px 0 4px;color:#334155}input{width:100%;box-sizing:border-box;padding:10px;border:1px solid #cbd5e1;border-radius:10px;font-size:15px}
button{margin-top:18px;width:100%;padding:12px;border:0;border-radius:10px;background:#1e3a8a;color:#fff;font-weight:700;font-size:15px;cursor:pointer}
.e{background:#fee2e2;color:#991b1b;padding:10px;border-radius:10px;font-size:13px;margin-top:12px}.s{background:#eff6ff;color:#1e3a8a;padding:10px;border-radius:10px;font-size:12px;margin-top:10px}</style></head>
<body><div class="c">${cuerpo}</div></body></html>`, { status: estado, headers: { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store', 'X-Frame-Options': 'DENY', 'Content-Security-Policy': "default-src 'none'; style-src 'unsafe-inline'; form-action 'self' https:; frame-ancestors 'none'", 'Referrer-Policy': 'no-referrer' } })
}
const CAMPOS_AUT = ['response_type', 'client_id', 'redirect_uri', 'state', 'code_challenge', 'code_challenge_method', 'scope', 'resource']
function formulario(p, cliente, error = '', correo = '') {
  const ocultos = CAMPOS_AUT.map(k => p[k] ? `<input type="hidden" name="${k}" value="${esc(p[k])}">` : '').join('')
  return pagina('Conectar asistente · SOT', `<h1>Conectar «${esc(cliente)}» al SOT</h1>
<p>Entre con <b>su usuario del SOT</b> (el mismo con que entra a la app). El asistente podrá <b>solo consultar</b> lo que usted ya ve en el sistema (no puede crear, editar ni anular nada).</p>
<form method="post">${ocultos}<label>Usuario o correo</label><input name="correo" type="text" autocapitalize="none" autocorrect="off" spellcheck="false" autocomplete="username" required value="${esc(correo)}">
<label>Contraseña</label><input name="clave" type="password" autocomplete="current-password" required>
${error ? `<div class="e">${esc(error)}</div>` : ''}<button type="submit">Autorizar acceso de solo lectura</button></form>
<div class="s">Su contraseña no se entrega al asistente. Puede quitar el acceso cuando quiera desde la configuración del asistente.</div>`)
}
export async function autorizar(req, env) {
  const falta = configurado(env); if (falta.length) return pagina('Conector sin configurar', `<h1>Conector sin configurar</h1><p>Falta en Cloudflare: ${esc(falta.join(', '))}.</p>`, 503)
  const p = {}
  if (req.method === 'POST') { const f = await req.formData(); for (const [k, v] of f.entries()) p[k] = String(v) }
  else for (const [k, v] of new URL(req.url).searchParams.entries()) p[k] = v
  const cli = await abrir(env, p.client_id, 'cli')
  if (!cli) return pagina('Asistente no registrado', '<h1>Asistente no reconocido</h1><p>Vuelva a agregar el conector en el asistente.</p>', 400)
  if (!cli.u.includes(p.redirect_uri)) return pagina('Dirección no válida', '<h1>Dirección de regreso no válida</h1><p>Vuelva a agregar el conector en el asistente.</p>', 400)
  const volver = (q) => { const u = new URL(p.redirect_uri); for (const [k, v] of Object.entries(q)) if (v) u.searchParams.set(k, v); if (p.state) u.searchParams.set('state', p.state); return Response.redirect(u.toString(), 302) }
  if (p.response_type !== 'code') return volver({ error: 'unsupported_response_type' })
  if (!p.code_challenge || (p.code_challenge_method || 'S256') !== 'S256') return volver({ error: 'invalid_request', error_description: 'Se requiere PKCE S256' })
  if (req.method !== 'POST') return formulario(p, cli.n)
  const correo = String(p.correo || '').trim().toLowerCase()
  const email = correo.includes('@') ? correo : `${correo}@${DOMINIO_INTERNO}` // igual que la app: «rmorales» = rmorales@taller.local
  const s = await iniciarSesion(env, email, String(p.clave || ''))
  if (s.error) return formulario(p, cli.n, 'Usuario o contraseña incorrectos.', correo)
  const rol = await rolDe(env, s.access_token)
  if (!rol) return formulario(p, cli.n, 'Su usuario no está activo en el SOT. Pida al maestro que lo active.', correo)
  const code = await sellar(env, { t: 'cod', a: s.access_token, r: s.refresh_token, ea: ahora() + Number(s.expires_in || 3600), c: p.client_id, u: p.redirect_uri, ch: p.code_challenge, exp: ahora() + 300 })
  return volver({ code })
}

async function emitir(env, s, cliente) {
  const exp = ahora() + Math.max(60, Number(s.expires_in || 3600)) - 30
  return json({
    access_token: await sellar(env, { t: 'acc', a: s.access_token, exp }),
    token_type: 'Bearer', expires_in: exp - ahora(),
    refresh_token: await sellar(env, { t: 'ref', r: s.refresh_token, c: cliente }), scope: ALCANCE
  })
}
export async function token(req, env) {
  if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: CORS })
  if (req.method !== 'POST') return json({ error: 'invalid_request' }, 405)
  const falta = configurado(env); if (falta.length) return json({ error: 'server_error', error_description: 'Falta ' + falta.join(', ') }, 503)
  const p = {}
  const tipo = req.headers.get('content-type') || ''
  if (tipo.includes('application/json')) Object.assign(p, await req.json().catch(() => ({})))
  else { const f = await req.formData().catch(() => null); if (f) for (const [k, v] of f.entries()) p[k] = String(v) }
  const basic = (req.headers.get('authorization') || '').match(/^Basic\s+(.+)$/i)
  if (basic && !p.client_id) { try { p.client_id = decodeURIComponent(atob(basic[1]).split(':')[0]) } catch { /* */ } }
  const malo = (d = 'Código o sesión no válidos o vencidos') => json({ error: 'invalid_grant', error_description: d }, 400)
  if (p.grant_type === 'authorization_code') {
    const c = await abrir(env, p.code, 'cod')
    if (!c) return malo()
    if (p.client_id && p.client_id !== c.c) return malo('El código no es de este asistente')
    if (p.redirect_uri && p.redirect_uri !== c.u) return malo('redirect_uri distinto')
    if (!p.code_verifier || await sha256b64u(p.code_verifier) !== c.ch) return malo('PKCE no coincide')
    return emitir(env, { access_token: c.a, refresh_token: c.r, expires_in: c.ea - ahora() }, c.c)
  }
  if (p.grant_type === 'refresh_token') {
    const r = await abrir(env, p.refresh_token, 'ref')
    if (!r) return malo()
    if (p.client_id && p.client_id !== r.c) return malo('La sesión no es de este asistente')
    const s = await renovarSesion(env, r.r)
    if (s.error) return malo('La sesión del SOT terminó; vuelva a conectar el asistente')
    if (!await rolDe(env, s.access_token)) return malo('El usuario ya no está activo en el SOT')
    return emitir(env, s, r.c)
  }
  return json({ error: 'unsupported_grant_type' }, 400)
}
