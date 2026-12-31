// Cloudflare Pages Function: fotos del sistema.
// Guarda en Google Drive (gratis) a través del programa de Google Apps Script (docs/fotos_google_drive/Codigo.gs):
//   variables en Cloudflare: FOTOS_DRIVE_URL (la dirección /exec) y FOTOS_DRIVE_CLAVE (Secret, la misma clave del programa).
// Si no están, usa Cloudflare R2 (binding FOTOS), como antes.
//   POST /api/fotos/<ruta>  (cuerpo = imagen)  → cualquier usuario interno activo (no proveedores).
//   GET  /api/fotos/<ruta>                     → cualquier usuario interno activo.
// Variables: SUPABASE_URL y VITE_SUPABASE_ANON_KEY (las mismas de /api/usuarios).
const json = (c, e = 200) => new Response(JSON.stringify(c), { status: e, headers: { 'Content-Type': 'application/json' } })

const clavePublica = env => env.VITE_SUPABASE_ANON_KEY || env.SUPABASE_ANON_KEY || env.SUPABASE_SERVICE_ROLE_KEY
async function rolDe(env, request) {
  const token = (request.headers.get('Authorization') || '').replace('Bearer ', '')
  if (!token) return null
  const r = await fetch(`${env.SUPABASE_URL}/rest/v1/rpc/rol_actual`, {
    method: 'POST', headers: { apikey: clavePublica(env), Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' }, body: '{}'
  })
  return r.ok ? r.json() : null   // null = sin sesión, inactivo o proveedor
}

const aBase64 = buf => { const b = new Uint8Array(buf); let s = ''; for (let i = 0; i < b.length; i += 0x8000) s += String.fromCharCode.apply(null, b.subarray(i, i + 0x8000)); return btoa(s) }
const deBase64 = t => { const s = atob(t); const b = new Uint8Array(s.length); for (let i = 0; i < s.length; i++) b[i] = s.charCodeAt(i); return b }

// 134: si Google responde con una página de error (no con el resultado del programa), se reintenta 2 veces
// y, si sigue, se muestra lo que dijo Google (código y título de la página) para saber la causa.
const textoDeError = t => {
  const titulo = (t.match(/<title>([^<]*)<\/title>/i) || [])[1]
  const cuerpo = t.replace(/<style[\s\S]*?<\/style>|<script[\s\S]*?<\/script>/gi, ' ').replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' ').trim()
  return (titulo && titulo.trim() ? titulo.trim() + ' · ' : '') + cuerpo.slice(0, 160)
}
async function drive(env, cuerpo) {
  let ultimo = ''
  for (let intento = 0; intento < 3; intento++) {
    if (intento) await new Promise(r => setTimeout(r, 1500 * intento))
    try {
      const r = await fetch(env.FOTOS_DRIVE_URL, { method: 'POST', headers: { 'Content-Type': 'text/plain' }, body: JSON.stringify({ ...cuerpo, clave: env.FOTOS_DRIVE_CLAVE }), redirect: 'follow' })
      const t = await r.text()
      try { return JSON.parse(t) } catch { ultimo = `Google respondió ${r.status}: ${textoDeError(t) || 'página vacía'}` }
    } catch (e) { ultimo = 'No se pudo conectar con Google: ' + String(e && e.message || e) }
  }
  return { ok: false, mensaje: `Google Drive no respondió bien (${ultimo}). Si dice «acceso», «Iniciar sesión» o «autorización», revise que el programa siga implementado para "Cualquier usuario" y autorizado.` }
}

export async function onRequest({ request, env, params }) {
  const usaDrive = !!(env.FOTOS_DRIVE_URL && env.FOTOS_DRIVE_CLAVE)
  if (!usaDrive && !env.FOTOS) return json({ mensaje: 'Falta conectar el almacenamiento de fotos: ponga FOTOS_DRIVE_URL y FOTOS_DRIVE_CLAVE en Cloudflare (ver docs/fotos_google_drive).' }, 500)
  const ruta = (Array.isArray(params.ruta) ? params.ruta.join('/') : params.ruta || '')
  if (!/^[a-z_]+\/\d{4}\/\d{2}\/[\w.\- ]+\/[\w-]+\/[\w-]+\.jpg$/.test(ruta)) return json({ mensaje: 'Ruta de foto no válida.' }, 400)
  // Ambiente de pruebas (variable AMBIENTE = pruebas): sus fotos van a otra carpeta y no se mezclan con las reales.
  const destino = env.AMBIENTE === 'pruebas' ? 'pruebas_' + ruta : ruta
  const rol = await rolDe(env, request)
  if (!rol) return json({ mensaje: 'Sesión no válida. Vuelva a ingresar.' }, 401)

  if (request.method === 'POST') {
    const cuerpo = await request.arrayBuffer()
    if (cuerpo.byteLength > 5 * 1024 * 1024) return json({ mensaje: 'La foto pesa más de 5 MB.' }, 400)
    if (usaDrive) {
      const r = await drive(env, { accion: 'subir', ruta: destino, datos: aBase64(cuerpo) })
      return r.ok ? json({ ruta }) : json({ mensaje: `No se pudo guardar en Google Drive: ${r.mensaje}` }, 502)
    }
    await env.FOTOS.put(destino, cuerpo, { httpMetadata: { contentType: 'image/jpeg' }, customMetadata: { rol } })
    return json({ ruta })
  }
  if (request.method === 'GET') {
    if (usaDrive) {
      const r = await drive(env, { accion: 'leer', ruta: destino })
      if (!r.ok) return json({ mensaje: r.mensaje || 'Foto no encontrada.' }, 404)
      return new Response(deBase64(r.datos), { headers: { 'Content-Type': 'image/jpeg', 'Cache-Control': 'private, max-age=604800' } })
    }
    const o = await env.FOTOS.get(destino)
    if (!o) return json({ mensaje: 'Foto no encontrada.' }, 404)
    return new Response(o.body, { headers: { 'Content-Type': 'image/jpeg', 'Cache-Control': 'private, max-age=604800' } })
  }
  return json({ mensaje: 'Método no permitido.' }, 405)
}
