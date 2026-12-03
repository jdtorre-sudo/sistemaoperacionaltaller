// Cloudflare Pages Function: avisos al celular (Web Push).
//  · GET  /api/avisos → la clave pública para que el celular se suscriba ({ publica }).
//  · POST /api/avisos → lo llama Supabase (Database → Webhooks) cada vez que se crea un aviso nuevo
//    en la tabla notificaciones; envía el aviso a los equipos activos de esa persona.
// Variables en Cloudflare Pages:
//   SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY (ya existen),
//   VAPID_PUBLICA y VAPID_PRIVADA (se generan en Maestros → Parámetros → "Avisos al celular"),
//   AVISOS_CLAVE (una clave inventada; la misma va en el encabezado x-clave-avisos del webhook de Supabase).
// El mensaje va cifrado de punta a punta (RFC 8291) y firmado con VAPID (RFC 8292); no se usan librerías externas.
const json = (c, e = 200) => new Response(JSON.stringify(c), { status: e, headers: { 'Content-Type': 'application/json' } })
const enc = new TextEncoder()

export const b64u = {
  a: (buf) => btoa(String.fromCharCode(...new Uint8Array(buf))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, ''),
  de: (s) => { const t = s.replace(/-/g, '+').replace(/_/g, '/'); const b = atob(t + '='.repeat((4 - (t.length % 4)) % 4)); return Uint8Array.from(b, c => c.charCodeAt(0)) }
}
const unir = (...partes) => { const n = partes.reduce((a, p) => a + p.length, 0); const r = new Uint8Array(n); let i = 0; for (const p of partes) { r.set(p, i); i += p.length } return r }
async function hmac(clave, datos) {
  const k = await crypto.subtle.importKey('raw', clave, { name: 'HMAC', hash: 'SHA-256' }, false, ['sign'])
  return new Uint8Array(await crypto.subtle.sign('HMAC', k, datos))
}

/** Firma VAPID (JWT ES256) para el servicio de avisos del equipo. */
export async function firmaVapid(endpoint, publica, privada, contacto) {
  const pub = b64u.de(publica)
  const jwk = { kty: 'EC', crv: 'P-256', d: privada, x: b64u.a(pub.slice(1, 33)), y: b64u.a(pub.slice(33, 65)), ext: true }
  const clave = await crypto.subtle.importKey('jwk', jwk, { name: 'ECDSA', namedCurve: 'P-256' }, false, ['sign'])
  const cab = b64u.a(enc.encode(JSON.stringify({ typ: 'JWT', alg: 'ES256' })))
  const cuerpo = b64u.a(enc.encode(JSON.stringify({ aud: new URL(endpoint).origin, exp: Math.floor(Date.now() / 1000) + 12 * 3600, sub: contacto })))
  const firma = await crypto.subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, clave, enc.encode(`${cab}.${cuerpo}`))
  return `vapid t=${cab}.${cuerpo}.${b64u.a(firma)}, k=${publica}`
}

/** Cifra el mensaje para un equipo (aes128gcm, RFC 8291). */
export async function cifrar(texto, p256dh, auth) {
  const uaPub = b64u.de(p256dh)
  const secreto = b64u.de(auth)
  const efimera = await crypto.subtle.generateKey({ name: 'ECDH', namedCurve: 'P-256' }, true, ['deriveBits'])
  const asPub = new Uint8Array(await crypto.subtle.exportKey('raw', efimera.publicKey))
  const uaClave = await crypto.subtle.importKey('raw', uaPub, { name: 'ECDH', namedCurve: 'P-256' }, false, [])
  const ecdh = new Uint8Array(await crypto.subtle.deriveBits({ name: 'ECDH', public: uaClave }, efimera.privateKey, 256))
  const prkKey = await hmac(secreto, ecdh)
  const ikm = await hmac(prkKey, unir(enc.encode('WebPush: info\0'), uaPub, asPub, new Uint8Array([1])))
  const sal = crypto.getRandomValues(new Uint8Array(16))
  const prk = await hmac(sal, ikm)
  const cek = (await hmac(prk, unir(enc.encode('Content-Encoding: aes128gcm\0'), new Uint8Array([1])))).slice(0, 16)
  const nonce = (await hmac(prk, unir(enc.encode('Content-Encoding: nonce\0'), new Uint8Array([1])))).slice(0, 12)
  const k = await crypto.subtle.importKey('raw', cek, 'AES-GCM', false, ['encrypt'])
  const cifrado = new Uint8Array(await crypto.subtle.encrypt({ name: 'AES-GCM', iv: nonce }, k, unir(enc.encode(texto), new Uint8Array([2]))))
  const rs = new Uint8Array([0, 0, 16, 0]) // 4096
  return unir(sal, rs, new Uint8Array([asPub.length]), asPub, cifrado)
}

export async function enviarAviso(equipo, datos, env, contacto) {
  const cuerpo = await cifrar(JSON.stringify(datos), equipo.p256dh, equipo.auth)
  return fetch(equipo.endpoint, {
    method: 'POST',
    headers: {
      Authorization: await firmaVapid(equipo.endpoint, env.VAPID_PUBLICA, env.VAPID_PRIVADA, contacto),
      'Content-Encoding': 'aes128gcm', 'Content-Type': 'application/octet-stream', TTL: '86400', Urgency: 'normal'
    },
    body: cuerpo
  })
}

export async function onRequestGet({ env }) {
  return json({ publica: env.VAPID_PUBLICA || null })
}

export async function onRequestPost({ request, env }) {
  if (!env.AVISOS_CLAVE || request.headers.get('x-clave-avisos') !== env.AVISOS_CLAVE) return json({ mensaje: 'No autorizado.' }, 401)
  if (!env.VAPID_PUBLICA || !env.VAPID_PRIVADA || !env.SUPABASE_URL || !env.SUPABASE_SERVICE_ROLE_KEY) return json({ mensaje: 'Faltan las claves de avisos en Cloudflare.' }, 500)
  let cuerpo
  try { cuerpo = await request.json() } catch { return json({ mensaje: 'Datos no válidos.' }, 400) }
  const n = cuerpo?.record
  if (!n?.usuario_id || cuerpo.type !== 'INSERT') return json({ enviados: 0 })
  const sb = (ruta, op = {}) => fetch(`${env.SUPABASE_URL}/rest/v1/${ruta}`, {
    ...op, headers: { apikey: env.SUPABASE_SERVICE_ROLE_KEY, Authorization: `Bearer ${env.SUPABASE_SERVICE_ROLE_KEY}`, 'Content-Type': 'application/json', ...(op.headers || {}) }
  })
  const r = await sb(`notif_suscripciones?select=id,endpoint,p256dh,auth&activo=eq.true&usuario_id=eq.${encodeURIComponent(n.usuario_id)}`)
  if (!r.ok) return json({ mensaje: `No se pudieron leer los equipos (${r.status}).` }, 502)
  const equipos = await r.json()
  const datos = { id: n.id, titulo: n.titulo, texto: n.texto || '', enlace: n.enlace || '/', tipo: n.tipo }
  const contacto = new URL(request.url).origin
  let enviados = 0
  for (const e of equipos) {
    let estado = 0
    try { estado = (await enviarAviso(e, datos, env, contacto)).status } catch { estado = -1 }
    if (estado >= 200 && estado < 300) { enviados++; continue }
    // 404/410: el equipo ya no existe (desinstaló la app o quitó el permiso) → se desactiva
    const baja = estado === 404 || estado === 410
    await sb(`notif_suscripciones?id=eq.${e.id}`, { method: 'PATCH', body: JSON.stringify({ ultimo_error: `Código ${estado}`, ...(baja ? { activo: false } : {}), actualizado_en: new Date().toISOString() }) })
  }
  return json({ enviados, equipos: equipos.length })
}
