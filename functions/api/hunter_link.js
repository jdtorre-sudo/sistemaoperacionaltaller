// Cloudflare Pages Function (126): link en vivo de Hunter para ver dónde está un carro.
// La app manda { vehiculo_id } con la sesión del usuario. La base revisa que pueda verlo (hunter_link_pedir);
// si ya hay un link vigente lo devuelve, si no lo pide a Hunter (CrearLinkSeguimiento, dura 4 horas) y lo guarda.
// Variables en Cloudflare: SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, HUNTER_USUARIO, HUNTER_CLAVE (las del 125).
import { crearLinkHunter } from '../../lib_servidor/hunter.js'

const json = (cuerpo, estado = 200) => new Response(JSON.stringify(cuerpo), { status: estado, headers: { 'Content-Type': 'application/json; charset=utf-8' } })
const clavePublica = env => env.VITE_SUPABASE_ANON_KEY || env.SUPABASE_ANON_KEY || env.SUPABASE_SERVICE_ROLE_KEY

async function rpc(env, token, funcion, cuerpo) {
  const r = await fetch(`${env.SUPABASE_URL}/rest/v1/rpc/${funcion}`, {
    method: 'POST', body: JSON.stringify(cuerpo),
    headers: { apikey: token ? clavePublica(env) : env.SUPABASE_SERVICE_ROLE_KEY, Authorization: `Bearer ${token || env.SUPABASE_SERVICE_ROLE_KEY}`, 'Content-Type': 'application/json' }
  })
  const texto = await r.text()
  let d = null
  try { d = JSON.parse(texto) } catch { /* sin JSON */ }
  if (!r.ok) throw new Error(d?.message || texto.slice(0, 200) || `código ${r.status}`)
  return d
}

export async function onRequestPost({ request, env }) {
  if (!env.SUPABASE_URL || !env.SUPABASE_SERVICE_ROLE_KEY) return json({ mensaje: 'Falta configurar SUPABASE_URL y SUPABASE_SERVICE_ROLE_KEY en Cloudflare.' }, 500)
  const token = (request.headers.get('Authorization') || '').replace('Bearer ', '').trim()
  if (!token) return json({ mensaje: 'Sesión no válida.' }, 401)
  let p = {}
  try { p = await request.json() } catch { /* sin cuerpo */ }
  if (!p.vehiculo_id) return json({ mensaje: 'Falta el carro.' }, 400)
  let q
  try { q = await rpc(env, token, 'hunter_link_pedir', { p_vehiculo: p.vehiculo_id }) } catch (e) { return json({ mensaje: String(e.message || e) }, 403) }
  if (!q?.crear) return json(q)
  if (!env.HUNTER_USUARIO || !env.HUNTER_CLAVE) return json({ mensaje: 'Falta poner HUNTER_USUARIO y HUNTER_CLAVE en Cloudflare (Variables, tipo Secret).' }, 500)
  try {
    const r = await crearLinkHunter(env, q, 4)
    return json(await rpc(env, null, 'hunter_link_guardar', { p_vehiculo: p.vehiculo_id, p_link: r.link, p_hasta: r.hasta.toISOString(), p_usuario: q.usuario_id }))
  } catch (e) {
    return json({ mensaje: `Hunter no dio el link del ${q.codigo}: ${String(e.message || e)}` }, 502)
  }
}
