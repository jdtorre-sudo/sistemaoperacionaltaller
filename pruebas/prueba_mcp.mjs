// Prueba del conector de asistentes (MCP, script 099 + lib_servidor/mcp.js) de punta a punta:
// registro del asistente, inicio de sesión con usuario del SOT (OAuth + PKCE), herramientas, permisos por rol,
// datos personales ocultos, solo lectura y renovación de sesión.
// Antes: reiniciar_bd.sh (PostgREST en :3001) y `node pruebas/servidor_simulado.mjs` (Supabase simulado en :54321).
// Uso: node pruebas/prueba_mcp.mjs   (o con URL_MCP=http://localhost:8788 para probar contra `wrangler pages dev`)
import crypto from 'node:crypto'
import { execFileSync } from 'node:child_process'
import * as mcp from '../lib_servidor/mcp.js'
import { firmar } from './servidor_simulado.mjs'

const env = { SUPABASE_URL: 'http://localhost:54321', VITE_SUPABASE_ANON_KEY: firmar({ role: 'anon' }), MCP_CLAVE: 'clave-de-pruebas-del-conector-mcp-123456' }
const URL_MCP = process.env.URL_MCP || ''
const BASE = URL_MCP || 'https://sot.prueba'
const RUTAS = {
  '/mcp': mcp.manejarMcp, '/oauth/registro': mcp.registrar, '/oauth/autorizar': mcp.autorizar, '/oauth/token': mcp.token,
  '/.well-known/oauth-protected-resource': r => mcp.metadatosRecurso(r), '/.well-known/oauth-authorization-server': r => mcp.metadatosServidor(r)
}
async function pedir(metodo, ruta, { cab = {}, cuerpo, form } = {}) {
  const u = new URL(BASE + ruta)
  const init = { method: metodo, headers: { ...cab } }
  if (cuerpo !== undefined) { init.body = JSON.stringify(cuerpo); init.headers['Content-Type'] = 'application/json' }
  if (form) { init.body = new URLSearchParams(form).toString(); init.headers['Content-Type'] = 'application/x-www-form-urlencoded' }
  if (URL_MCP) return fetch(u, { ...init, redirect: 'manual' })
  return RUTAS[u.pathname](new Request(u, init), env)
}
const psql = sql => execFileSync('psql', ['-h', '/tmp/pgtest', '-p', '55432', '-U', 'postgres', '-d', 'taller', '-Atc', sql]).toString().trim()
let fallas = 0
const ok = (cond, texto) => { console.log((cond ? '  ok  ' : '  FALLA ') + texto); if (!cond) fallas++ }
const b64u = b => b.toString('base64url')

async function conectar(correo, clave = 'prueba123') {
  const reg = await (await pedir('POST', '/oauth/registro', { cuerpo: { client_name: 'ChatGPT prueba', redirect_uris: ['https://chatgpt.com/connector_platform_oauth_redirect'] } })).json()
  const verificador = b64u(crypto.randomBytes(32)), reto = b64u(crypto.createHash('sha256').update(verificador).digest())
  const params = { response_type: 'code', client_id: reg.client_id, redirect_uri: 'https://chatgpt.com/connector_platform_oauth_redirect', state: 'st123', code_challenge: reto, code_challenge_method: 'S256', scope: 'lectura' }
  const r = await pedir('POST', '/oauth/autorizar', { form: { ...params, correo, clave } })
  if (r.status !== 302) return { reg, r, html: await r.text() }
  const dest = new URL(r.headers.get('location'))
  const tk = await (await pedir('POST', '/oauth/token', { form: { grant_type: 'authorization_code', code: dest.searchParams.get('code'), redirect_uri: params.redirect_uri, client_id: reg.client_id, code_verifier: verificador } })).json()
  return { reg, dest, tk, verificador, params }
}
let nid = 1
async function llamar(tk, metodo, params) {
  const r = await pedir('POST', '/mcp', { cab: { Authorization: 'Bearer ' + tk, Accept: 'application/json, text/event-stream' }, cuerpo: { jsonrpc: '2.0', id: nid++, method: metodo, params } })
  return { estado: r.status, cab: r.headers, d: r.status === 200 ? await r.json() : await r.text() }
}
const herramienta = async (tk, name, args = {}) => { const r = await llamar(tk, 'tools/call', { name, arguments: args }); return { ...r, res: r.d.result, s: r.d.result?.structuredContent } }

// ---------------------------------------------------------------- datos de prueba inventados
psql(`do $$ declare v uuid; o uuid; t uuid; begin
  select id into v from vehiculos where codigo = 'DP180';
  insert into ordenes_trabajo (numero, vehiculo_id, estado, motivo_ingreso, lectura, fecha_apertura, falla_reportada)
  values ('OT-T099-00001', v, 'en_reparacion', 'correctivo', 999999, now() - interval '5 days', 'Ruido en caja (prueba MCP)') returning id into o;
  insert into ot_trabajos (orden_trabajo_id, numero_linea, taller, intervencion_id, sistema_nombre, intervencion_nombre, cantidad, horas_unitarias, horas_estandar, estado, origen, terminado_en)
  select o, 1, 'mecanica', i.id, 'Caja', i.nombre, 1, 2, 2, 'terminado', 'preventivo', now() from intervenciones i limit 1 returning id into t;
  insert into ot_trabajo_tecnicos (trabajo_id, tecnico_id, porcentaje, horas) select t, id, 100, 2 from tecnicos where codigo = 'M01';
end $$;`)

console.log('1. Sin sesión: pide iniciar sesión (OAuth)')
let r = await pedir('POST', '/mcp', { cuerpo: { jsonrpc: '2.0', id: 1, method: 'initialize', params: {} } })
ok(r.status === 401 && r.headers.get('www-authenticate').includes(`resource_metadata="${BASE}/.well-known/oauth-protected-resource"`), '401 con WWW-Authenticate y resource_metadata')
const pr = await (await pedir('GET', '/.well-known/oauth-protected-resource')).json()
const as = await (await pedir('GET', '/.well-known/oauth-authorization-server')).json()
ok(pr.resource === BASE + '/mcp' && pr.authorization_servers[0] === BASE, 'metadatos del recurso')
ok(as.registration_endpoint && as.code_challenge_methods_supported.includes('S256') && as.grant_types_supported.includes('refresh_token'), 'metadatos del servidor OAuth (registro, PKCE, refresh)')

console.log('2. Inicio de sesión con usuario del SOT')
const reg0 = await (await pedir('POST', '/oauth/registro', { cuerpo: { client_name: 'X', redirect_uris: ['http://malo.com/cb'] } })).json()
ok(reg0.error === 'invalid_redirect_uri', 'rechaza direcciones de regreso sin https')
const malo = await conectar('gerente@taller.local', 'clave-equivocada')
ok(malo.r.status === 200 && malo.html.includes('Usuario o contraseña incorrectos'), 'contraseña equivocada: no entra')
const form = await pedir('GET', '/oauth/autorizar?' + new URLSearchParams({ response_type: 'code', client_id: malo.reg.client_id, redirect_uri: 'https://chatgpt.com/connector_platform_oauth_redirect', code_challenge: 'abc', code_challenge_method: 'S256', state: 'z' }))
ok(form.status === 200 && (await form.text()).includes('solo consultar'), 'muestra la pantalla de inicio de sesión')
const otra = await pedir('GET', '/oauth/autorizar?' + new URLSearchParams({ response_type: 'code', client_id: malo.reg.client_id, redirect_uri: 'https://otro.sitio/cb', code_challenge: 'abc' }))
ok(otra.status === 400, 'rechaza una dirección de regreso que no se registró')
const g = await conectar('GERENTE')
ok(g.dest?.searchParams.get('state') === 'st123' && g.tk?.access_token?.startsWith('sot_') && g.tk.refresh_token && g.tk.token_type === 'Bearer', 'gerente entra con su usuario (sin @): código → tokens propios del conector')
ok(!g.tk.access_token.includes('eyJ'), 'el asistente no recibe la sesión real de Supabase (va cifrada)')
const repetido = await pedir('POST', '/oauth/token', { form: { grant_type: 'authorization_code', code: 'sot_falso', code_verifier: g.verificador } })
ok(repetido.status === 400, 'código falso: rechazado')
const sinPkce = await conectar('gerente@taller.local')
const pk = await pedir('POST', '/oauth/token', { form: { grant_type: 'authorization_code', code: new URL(sinPkce.dest).searchParams.get('code'), code_verifier: 'otro-verificador-que-no-coincide-xxxxxxxxxxxx' } })
ok(pk.status === 400 && (await pk.json()).error_description.includes('PKCE'), 'PKCE equivocado: rechazado')

console.log('3. Protocolo MCP')
const T = g.tk.access_token
let x = await llamar(T, 'initialize', { protocolVersion: '2025-06-18', capabilities: {}, clientInfo: { name: 'prueba', version: '1' } })
ok(x.d.result?.protocolVersion === '2025-06-18' && x.d.result.capabilities.tools && x.d.result.instructions.includes('SOLO LECTURA'), 'initialize')
const notif = await pedir('POST', '/mcp', { cab: { Authorization: 'Bearer ' + T }, cuerpo: { jsonrpc: '2.0', method: 'notifications/initialized' } })
ok(notif.status === 202, 'notificación: 202 sin cuerpo')
x = await llamar(T, 'tools/list', {})
const nombres = x.d.result.tools.map(t => t.name)
ok(['estado_taller', 'ver_ot', 'ver_unidad', 'fuentes_de_datos', 'describir_fuente', 'consultar', 'resumir'].every(n => nombres.includes(n)), 'tools/list: 7 herramientas')
ok(x.d.result.tools.every(t => t.annotations.readOnlyHint === true && t.annotations.destructiveHint === false), 'todas marcadas como solo lectura')
const get = await pedir('GET', '/mcp', { cab: { Authorization: 'Bearer ' + T } })
ok(get.status === 405, 'GET /mcp: 405 (sin canal SSE)')

console.log('4. Herramientas')
let h = await herramienta(T, 'estado_taller')
ok(h.s && h.s.ot_abiertas >= 1 && h.s.ot_abiertas_por_estado.en_reparacion >= 1 && h.s.consultado_en_ecuador.includes('Ecuador'), `estado_taller: ${h.s?.ot_abiertas} OT abiertas, ${h.s?.unidades_paradas} paradas, ${h.s?.turnos_sid_pendientes} turnos, ${h.s?.trabajos_terminados_hoy} terminados hoy`)
h = await herramienta(T, 'ver_ot', { ot: 'OT-T099-00001' })
ok(h.s?.ot?.numero === 'OT-T099-00001' && h.s.trabajos.length === 1 && h.s.trabajos[0].tecnicos.length === 1 && h.s.ot.codigo === 'DP180', 'ver_ot por número: datos, trabajo y técnico')
h = await herramienta(T, 'ver_ot', { ot: '1' })
ok(h.s && (h.s.ot || h.s.posibles || h.s.aviso), 've_ot con solo el número corto responde (' + (h.s?.ot?.numero || h.s?.aviso) + ')')
h = await herramienta(T, 'ver_ot', { ot: 'OT-9999-99999' })
ok(h.s?.aviso?.includes('No se encontró'), 'ver_ot inexistente: aviso claro')
h = await herramienta(T, 'ver_unidad', { unidad: 'dp180' })
ok(h.s?.unidad?.codigo === 'DP180' && h.s.ot_abierta?.numero === 'OT-T099-00001', 'ver_unidad (minúsculas): unidad y su OT abierta')
ok(!('conductor_telefono' in (h.s?.unidad || {})), 'ver_unidad sin datos personales')
// (124) estado del sistema de flota, distinto del estado del taller
psql(`update vehiculos set estado_flota = 'logistica', estado_flota_label = 'LOGISTICA IPSP', turno_hoy = '{"cliente":"CLIENTE PRUEBA","destino":"PLANTA"}', sincronizado_en = now() where codigo = 'DP180'`)
h = await herramienta(T, 'ver_unidad', { unidad: 'DP180' })
ok(h.s?.flota?.estado_flota_label === 'LOGISTICA IPSP' && h.s.flota.turno_hoy?.destino === 'PLANTA' && !!h.s.flota.estado_flota_actualizado_en && h.s.flota.estado_taller === h.s.unidad.estado, 'ver_unidad (124): bloque flota con estado de SID, turno de hoy y hora del cambio')
h = await herramienta(T, 'consultar', { fuente: 'unidades', filtros: [{ campo: 'codigo', op: 'igual', valor: 'DP180' }], columnas: ['codigo', 'estado_taller', 'estado_flota_label', 'turno_destino', 'flota_actualizado_en'] })
ok(JSON.stringify(h.s).includes('LOGISTICA IPSP') && JSON.stringify(h.s).includes('PLANTA'), 'consultar unidades (124): trae estado de flota y destino del turno')
h = await herramienta(T, 'fuentes_de_datos')
ok(h.s.fuentes.length >= 30 && h.s.fuentes.some(f => f.fuente === 'trabajos_por_tecnico'), `fuentes_de_datos: ${h.s.fuentes.length} fuentes`)
h = await herramienta(T, 'describir_fuente', { fuente: 'ordenes_trabajo' })
ok(h.s.campos.some(c => c.campo === 'numero' && c.significado), 'describir_fuente con significados del diccionario')
h = await herramienta(T, 'describir_fuente', { fuente: 'tecnicos' })
ok(!h.s.campos.some(c => /cedula|telefono|contacto_emergencia/.test(c.campo)), 'describir_fuente no muestra campos personales')
h = await herramienta(T, 'consultar', { fuente: 'ot', filtros: [{ campo: 'estado', op: 'distinto', valor: 'entregado' }], buscar: 'prueba MCP', columnas: ['numero', 'codigo', 'estado'] })
ok(h.s?.total === 1 && h.s.filas[0].numero === 'OT-T099-00001' && Object.keys(h.s.filas[0]).length === 3, 'consultar con filtro, búsqueda y columnas')
h = await herramienta(T, 'consultar', { fuente: 'unidades', limite: 2, desde: 0, orden: 'codigo.asc', columnas: ['codigo'] })
const h2 = await herramienta(T, 'consultar', { fuente: 'unidades', limite: 2, desde: h.s.siguiente_desde, orden: 'codigo.asc', columnas: ['codigo'] })
ok(h.s.total > 2 && h.s.siguiente_desde === 2 && h2.s.filas[0].codigo > h.s.filas[1].codigo, `paginación (total ${h.s.total})`)
h = await herramienta(T, 'consultar', { fuente: 'ot', fecha_desde: new Date(Date.now() - 6 * 864e5).toISOString().slice(0, 10), filtros: [{ campo: 'numero', op: 'empieza', valor: 'OT-T099' }] })
ok(h.s.total === 1, 'consultar por intervalo de fechas')
h = await herramienta(T, 'consultar', { fuente: 'ordenes_trabajo', modificado_desde: new Date(Date.now() - 60e3).toISOString(), columnas: ['numero'] })
ok(h.s.filas.some(f => f.numero === 'OT-T099-00001'), 'consulta incremental por fecha de cambio')
h = await herramienta(T, 'consultar', { fuente: 'ot', filtros: [{ campo: 'estado', op: 'en', valor: ['en_reparacion', 'diagnostico'] }, { campo: 'fecha_cierre', op: 'es_nulo', valor: true }], columnas: ['numero'] })
ok(h.s.filas.some(f => f.numero === 'OT-T099-00001'), 'filtros «en» y «es_nulo»')
h = await herramienta(T, 'resumir', { fuente: 'trabajos_por_tecnico', agrupar_por: ['tecnico_codigo'], medidas: [{ funcion: 'suma', campo: 'horas' }, { funcion: 'contar' }] })
ok(h.s?.resultado?.some(g => g.tecnico_codigo === 'M01' && g.suma_horas > 0 && g.cantidad >= 1), 'resumir: horas por técnico')
h = await herramienta(T, 'resumir', { fuente: 'ot', agrupar_por: ['estado', 'fecha_apertura:mes'], medidas: [{ funcion: 'promedio', campo: 'horas_parado_actual' }] })
ok(h.s?.grupos >= 1 && 'promedio_horas_parado_actual' in h.s.resultado[0], 'resumir: OT por estado y mes con promedio')

console.log('5. Seguridad')
h = await herramienta(T, 'consultar', { fuente: 'turnos_sid', columnas: ['chofer_telefono'] })
ok(h.res.isError && /dato personal/.test(h.res.content[0].text), 'pedir un teléfono: rechazado')
h = await herramienta(T, 'consultar', { fuente: 'tecnicos', limite: 5 })
ok(h.s.filas.length > 0 && h.s.filas.every(f => !('cedula' in f) && !('telefono' in f) && !('contacto_emergencia' in f)), 'técnicos sin cédula, teléfono ni contacto')
h = await herramienta(T, 'consultar', { fuente: 'usuarios' })
ok(h.res.isError, 'fuente fuera de la lista (usuarios): rechazada')
h = await herramienta(T, 'consultar', { fuente: 'ot', filtros: [{ campo: 'numero;drop table x', op: 'igual', valor: '1' }] })
ok(h.res.isError && /Campo no válido/.test(h.res.content[0].text), 'nombre de campo con trucos: rechazado')
h = await herramienta(T, 'consultar', { fuente: 'ot', buscar: 'x),id.not.is.null,or(numero.eq.y' , columnas: ['numero'] })
ok(!h.res.isError && h.s.total === 0, 'texto de búsqueda con trucos: no abre otros filtros')
const antes = psql('select count(*) || \'/\' || max(coalesce(actualizado_en, creado_en)) from ordenes_trabajo')
await herramienta(T, 'estado_taller'); await herramienta(T, 'ver_ot', { ot: 'OT-T099-00001' })
ok(psql('select count(*) || \'/\' || max(coalesce(actualizado_en, creado_en)) from ordenes_trabajo') === antes, 'las consultas no cambian nada en la base')
const roto = T.slice(0, -4) + (T.endsWith('AAAA') ? 'BBBB' : 'AAAA')
x = await llamar(roto, 'tools/list', {})
ok(x.estado === 401, 'token alterado: 401')
x = await llamar(g.tk.refresh_token, 'tools/list', {})
ok(x.estado === 401, 'usar el refresh_token como acceso: 401')

console.log('6. Permisos del usuario (RLS)')
const p = await conectar('proveedor@taller.local')
if (p.tk?.access_token) {
  h = await herramienta(p.tk.access_token, 'consultar', { fuente: 'ot', columnas: ['numero'] })
  const hg = await herramienta(T, 'consultar', { fuente: 'ot', columnas: ['numero'] })
  ok((h.s?.total ?? 0) < hg.s.total, `el proveedor ve menos OT que el gerente (${h.s?.total ?? 0} vs ${hg.s.total})`)
} else ok(true, 'el proveedor no puede conectarse (sin rol de lectura): ' + (p.html?.match(/class="e">([^<]+)/)?.[1] || p.r?.status))
const tec = await conectar('tecnico@taller.local')
h = await herramienta(tec.tk.access_token, 'consultar', { fuente: 'costos_ot', limite: 5 })
ok(h.res.isError || (h.s.filas || []).every(f => f.total === null || f.total === undefined), 'el técnico no ve costos')

console.log('7. Renovación de sesión (consultas programadas)')
const ren = await (await pedir('POST', '/oauth/token', { form: { grant_type: 'refresh_token', refresh_token: g.tk.refresh_token, client_id: g.reg.client_id } })).json()
ok(ren.access_token && ren.refresh_token && ren.access_token !== T, 'refresh_token → nuevo acceso')
x = await llamar(ren.access_token, 'tools/list', {})
ok(x.estado === 200, 'el acceso renovado funciona')
const ajeno = await pedir('POST', '/oauth/token', { form: { grant_type: 'refresh_token', refresh_token: g.tk.refresh_token, client_id: p.reg.client_id } })
ok(ajeno.status === 400, 'otro asistente no puede usar esa sesión')

console.log(fallas ? `\nPRUEBA MCP: ${fallas} FALLA(S)` : '\nPRUEBA MCP: TODO OK')
process.exit(fallas ? 1 : 0)
