// Cloudflare Pages Function: conexión con SID (sistema de flota de la empresa), scripts 073 y 074.
//  1) Manda a SID la cola de avisos del taller (sid_eventos): vincular, aprobar, rechazar, iniciar, fase, finalizar.
//  2) Trae los turnos nuevos o cambiados (inspección visual reprobada, coordinador) y los guarda (sid_recibir_turnos).
//  3) (074) Trae las unidades (km, chofer) cada 5 min de 06:00 a 23:00 (075) o si alguien tocó "Sincronizar ahora"
//     y las guarda con sincronizar_flota_nube. Así ya no hace falta la PC de la oficina.
// La llaman: la app (cualquier usuario con sesión, al abrir Solicitudes de flota y después de cambiar una OT)
// y la tarea de GitHub cada 5 minutos (encabezado X-Clave-Cron). La base decide si toca traer turnos (máx. cada 40 s).
// Variables en Cloudflare Pages > Settings > Variables:
//   SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY (ya existen)
//   SID_URL        dirección de SID (solo el dominio, ej. https://servidor-de-flota)
//   SID_API_KEY    clave de la API de integración (si SID la pide; recomendado)
//   SID_CRON_CLAVE clave que usa la tarea de GitHub (cualquier texto largo; la misma va en el secreto de GitHub)
//   HUNTER_USUARIO, HUNTER_CLAVE (125) usuario y contraseña de XService de Hunter: el km de Hunter se lee solo cada hora

import { consultarHunter } from '../../lib_servidor/hunter.js'

const json = (cuerpo, estado = 200) => new Response(JSON.stringify(cuerpo), { status: estado, headers: { 'Content-Type': 'application/json; charset=utf-8' } })
const clavePublica = env => env.VITE_SUPABASE_ANON_KEY || env.SUPABASE_ANON_KEY || env.SUPABASE_SERVICE_ROLE_KEY
const RUTA = '/taller/api/v1/integracion'
const RUTA_UNIDADES = '/taller/api/v1/flota/unidades/'

async function rpc(env, funcion, cuerpo = {}) {
  const r = await fetch(`${env.SUPABASE_URL}/rest/v1/rpc/${funcion}`, {
    method: 'POST',
    headers: { apikey: env.SUPABASE_SERVICE_ROLE_KEY, Authorization: `Bearer ${env.SUPABASE_SERVICE_ROLE_KEY}`, 'Content-Type': 'application/json' },
    body: JSON.stringify(cuerpo)
  })
  const texto = await r.text()
  let d = null
  try { d = JSON.parse(texto) } catch { /* sin JSON */ }
  if (!r.ok) throw new Error(`Base (${funcion}): ${d?.message || texto.slice(0, 200)}`)
  return d
}

function dominio(env) {
  const u = String(env.SID_URL || '').trim().replace(/\/+$/, '')
  const i = u.indexOf('/taller/api')
  return i > 0 ? u.slice(0, i) : u
}
const base = env => dominio(env) + RUTA

async function llamarSid(env, metodo, ruta, cuerpo, completa = false) {
  const ctl = new AbortController()
  const t = setTimeout(() => ctl.abort(), 20000)
  const h = { Accept: 'application/json', 'User-Agent': 'TallerDistrilogico' }
  if (env.SID_API_KEY) h.Authorization = `Bearer ${env.SID_API_KEY}`
  if (cuerpo) h['Content-Type'] = 'application/json'
  try {
    const r = await fetch(completa ? ruta : base(env) + ruta, { method: metodo, headers: h, body: cuerpo ? JSON.stringify(cuerpo) : undefined, signal: ctl.signal })
    const texto = await r.text()
    let d = null
    try { d = JSON.parse(texto) } catch { /* sin JSON */ }
    return { ok: r.ok, http: r.status, d, texto: completa && r.ok ? '' : texto.slice(0, 1000) }
  } catch (e) {
    return { ok: false, http: 0, d: null, texto: e.name === 'AbortError' ? 'SID no respondió en 20 s' : String(e.message || e) }
  } finally { clearTimeout(t) }
}

async function autorizado(request, env) {
  const cron = request.headers.get('X-Clave-Cron')
  if (cron && env.SID_CRON_CLAVE && cron === env.SID_CRON_CLAVE) return true
  const token = (request.headers.get('Authorization') || '').replace('Bearer ', '').trim()
  if (!token) return false
  const u = await fetch(`${env.SUPABASE_URL}/auth/v1/user`, { headers: { apikey: clavePublica(env), Authorization: `Bearer ${token}` } })
  return u.ok
}

// 1) Cola de avisos: en rondas, porque de cada turno sale uno a la vez (en orden)
async function mandarAvisos(env, limiteMs) {
  const t0 = Date.now()
  let enviados = 0, errores = 0
  for (let ronda = 0; ronda < 6 && Date.now() - t0 < limiteMs; ronda++) {
    const lote = await rpc(env, 'sid_tomar_eventos', { p_max: 20 })
    if (!Array.isArray(lote) || !lote.length) break
    await Promise.all(lote.map(async e => {
      const r = await llamarSid(env, 'POST', `/turnos/${e.sid_id}/${e.accion}/`, e.cuerpo || {})
      const ok = r.ok && (!r.d || r.d.status === undefined || r.d.status === 'ok' || r.d.ok === true)
      if (ok) enviados++; else errores++
      await rpc(env, 'sid_resultado_evento', { p_id: e.id, p_ok: ok, p_http: r.http, p_respuesta: r.texto })
    }))
  }
  return { enviados, errores }
}

// 2) Turnos nuevos o cambiados desde la última consulta (por páginas)
async function traerTurnos(env, forzar) {
  const q = await rpc(env, 'sid_debe_sincronizar', { p_forzar: !!forzar })
  if (!q?.activo) return { activo: false }
  if (!q.toca) return { activo: true, omitido: 'consultado hace menos de 40 s' }
  const turnos = []
  let serverTime = null
  for (let pagina = 0, offset = 0; pagina < 10; pagina++) {
    const params = new URLSearchParams({ limit: '200', offset: String(offset) })
    if (q.updated_since) params.set('updated_since', q.updated_since)
    const r = await llamarSid(env, 'GET', `/turnos/?${params}`)
    if (!r.ok || r.d?.status !== 'ok' || !Array.isArray(r.d?.turnos)) {
      const msg = `SID respondió ${r.http || 'sin conexión'}: ${r.texto.slice(0, 200)}`
      await rpc(env, 'sid_registrar_error', { p_error: msg })
      return { activo: true, error: msg }
    }
    if (pagina === 0) serverTime = r.d.server_time || null
    turnos.push(...r.d.turnos)
    if (r.d.turnos.length < 200) break
    offset += 200
  }
  const res = await rpc(env, 'sid_recibir_turnos', { p: { turnos, server_time: serverTime } })
  return { activo: true, leidos: turnos.length, ...res }
}

// 3) Unidades de la flota (074): la misma API que leía la PC de la oficina
async function traerFlota(env, forzar) {
  const toca = await rpc(env, 'flota_nube_debe', { p_forzar: !!forzar })
  if (!toca) return { omitido: 'no toca' }
  const r = await llamarSid(env, 'GET', dominio(env) + RUTA_UNIDADES, null, true)
  if (!r.ok || r.d?.status !== 'ok' || !Array.isArray(r.d?.unidades) || !r.d.unidades.length) {
    const msg = `La API de unidades respondió ${r.http || 'sin conexión'}${r.texto ? ': ' + r.texto.slice(0, 200) : ''}`
    await rpc(env, 'flota_nube_error', { p_error: msg })
    return { error: msg }
  }
  const res = await rpc(env, 'sincronizar_flota_nube', { p: r.d })
  return { unidades: r.d.unidades.length, nuevas: res?.nuevas, km: res?.km_actualizados }
}

// 4) (125) Odómetro de Hunter: una vez por hora de 06:00 a 23:00 (lo decide la base) o si alguien tocó «Actualizar ahora»
async function traerHunter(env) {
  if (!env.HUNTER_USUARIO || !env.HUNTER_CLAVE) return { omitido: 'sin HUNTER_USUARIO / HUNTER_CLAVE' }
  let toca = false
  try { toca = await rpc(env, 'hunter_debe', { p_forzar: false }) } catch (e) { return { omitido: 'falta el script 125' } }
  if (!toca) return { omitido: 'no toca' }
  try {
    const activos = await consultarHunter(env)
    return await rpc(env, 'hunter_recibir', { p: { activos } })
  } catch (e) {
    const msg = String(e.message || e)
    await rpc(env, 'hunter_error', { p_error: msg }).catch(() => {})
    return { error: msg }
  }
}

export async function onRequestPost({ request, env }) {
  if (!env.SUPABASE_URL || !env.SUPABASE_SERVICE_ROLE_KEY) return json({ mensaje: 'Falta configurar SUPABASE_URL y SUPABASE_SERVICE_ROLE_KEY en Cloudflare.' }, 500)
  if (!env.SID_URL) return json({ mensaje: 'Falta configurar SID_URL (dirección de SID) en Cloudflare.' }, 500)
  if (!(await autorizado(request, env))) return json({ mensaje: 'Sesión no válida.' }, 401)
  let p = {}
  try { p = await request.json() } catch { /* sin cuerpo */ }
  try {
    const avisos = await mandarAvisos(env, 15000)
    const turnos = p.solo_avisos ? { omitido: 'solo avisos' } : await traerTurnos(env, p.forzar)
    let flota = { omitido: 'solo avisos' }
    if (!p.solo_avisos) { try { flota = await traerFlota(env, p.forzar_flota) } catch (e) { flota = { error: String(e.message || e) } } }
    let hunter = { omitido: 'solo avisos' }
    if (!p.solo_avisos) { try { hunter = await traerHunter(env) } catch (e) { hunter = { error: String(e.message || e) } } }
    // 079: regla de la cuadrilla (revisada y sin chofer pasados los días → parados)
    let cuadrilla = null
    try { cuadrilla = await rpc(env, 'cuadrilla_aplicar_regla_dias') } catch (e) { cuadrilla = { error: String(e.message || e) } }
    // Lo recibido puede dejar avisos nuevos (vincular): se mandan de una vez
    const avisos2 = turnos.nuevos ? await mandarAvisos(env, 8000) : { enviados: 0, errores: 0 }
    return json({ mensaje: 'ok', avisos: { enviados: avisos.enviados + avisos2.enviados, errores: avisos.errores + avisos2.errores }, turnos, flota, hunter, cuadrilla_a_parados: cuadrilla })
  } catch (e) {
    try { await rpc(env, 'sid_registrar_error', { p_error: String(e.message || e) }) } catch { /* sin base */ }
    return json({ mensaje: String(e.message || e) }, 500)
  }
}
