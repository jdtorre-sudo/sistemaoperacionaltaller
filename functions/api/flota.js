// Cloudflare Pages Function: recibe los datos del sistema de flota que manda la PC de la oficina
// (el servidor de flota no deja entrar a GitHub, una PC en Ecuador sí). La PC envía la respuesta
// completa de la API (JSON) con su clave en el encabezado X-Clave-Flota. La clave se valida en la
// base (sincronizar_flota_pc, script 056), cifrada; aquí no se guarda nada.
// Variables necesarias en Cloudflare Pages > Settings > Variables: SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY

const json = (cuerpo, estado = 200) => new Response(JSON.stringify(cuerpo), { status: estado, headers: { 'Content-Type': 'application/json; charset=utf-8' } })

export async function onRequestPost({ request, env }) {
  if (!env.SUPABASE_URL || !env.SUPABASE_SERVICE_ROLE_KEY) return json({ mensaje: 'Falta configurar SUPABASE_URL y SUPABASE_SERVICE_ROLE_KEY en Cloudflare.' }, 500)
  const clave = (request.headers.get('X-Clave-Flota') || '').trim()
  if (!clave) return json({ mensaje: 'Falta la clave de la PC.' }, 401)
  let p
  try { p = JSON.parse(await request.text()) } catch { return json({ mensaje: 'Lo enviado no es la respuesta de la API (JSON).' }, 400) }
  if (!p || p.status !== 'ok' || !Array.isArray(p.unidades)) return json({ mensaje: 'La respuesta de la API no trae status "ok" y la lista de unidades.' }, 400)
  const r = await fetch(`${env.SUPABASE_URL}/rest/v1/rpc/sincronizar_flota_pc`, {
    method: 'POST',
    headers: { apikey: env.SUPABASE_SERVICE_ROLE_KEY, Authorization: `Bearer ${env.SUPABASE_SERVICE_ROLE_KEY}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ p, p_clave: clave })
  })
  const texto = await r.text()
  let d = null
  try { d = JSON.parse(texto) } catch { /* respuesta no JSON */ }
  if (!r.ok) {
    const msg = d?.message || texto.slice(0, 300) || `código ${r.status}`
    return json({ mensaje: msg }, /Clave de la PC/.test(msg) ? 401 : 400)
  }
  return json({ mensaje: 'Flota sincronizada', resultado: d })
}

export const onRequestGet = () => json({ mensaje: 'Use POST desde el programa de la PC.' }, 405)
