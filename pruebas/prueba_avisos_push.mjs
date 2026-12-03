// Prueba de functions/api/avisos.js sin internet: cifra un aviso como lo haría Cloudflare y lo descifra
// como lo haría el celular (RFC 8291), revisa la firma VAPID y simula el webhook de Supabase.
// Uso: node pruebas/prueba_avisos_push.mjs
import assert from 'node:assert/strict'
import nodeCrypto from 'node:crypto'
import { cifrar, firmaVapid, b64u, onRequestPost, onRequestGet } from '../functions/api/avisos.js'

const s = globalThis.crypto.subtle
const hmac = (k, d) => nodeCrypto.createHmac('sha256', k).update(d).digest()

// "Celular": par de claves del navegador + secreto de 16 bytes
const ua = nodeCrypto.createECDH('prime256v1'); ua.generateKeys()
const auth = nodeCrypto.randomBytes(16)
const p256dh = b64u.a(ua.getPublicKey())

// 1. Cifrar y descifrar
const mensaje = JSON.stringify({ titulo: 'SC-2026-00001 espera su aprobación', texto: 'Compra de $184,00 · ñandú' })
const cuerpo = Buffer.from(await cifrar(mensaje, p256dh, b64u.a(auth)))
const sal = cuerpo.subarray(0, 16), rs = cuerpo.readUInt32BE(16), idlen = cuerpo[20], asPub = cuerpo.subarray(21, 21 + idlen), cif = cuerpo.subarray(21 + idlen)
assert.equal(rs, 4096); assert.equal(idlen, 65)
const ecdh = ua.computeSecret(asPub)
const ikm = hmac(hmac(auth, ecdh), Buffer.concat([Buffer.from('WebPush: info\0'), ua.getPublicKey(), asPub, Buffer.from([1])]))
const prk = hmac(sal, ikm)
const cek = hmac(prk, Buffer.concat([Buffer.from('Content-Encoding: aes128gcm\0'), Buffer.from([1])])).subarray(0, 16)
const nonce = hmac(prk, Buffer.concat([Buffer.from('Content-Encoding: nonce\0'), Buffer.from([1])])).subarray(0, 12)
const d = nodeCrypto.createDecipheriv('aes-128-gcm', cek, nonce)
d.setAuthTag(cif.subarray(cif.length - 16))
const plano = Buffer.concat([d.update(cif.subarray(0, cif.length - 16)), d.final()])
assert.equal(plano[plano.length - 1], 2, 'delimitador de último registro')
assert.equal(plano.subarray(0, -1).toString('utf8'), mensaje, 'el celular lee el mismo mensaje')
console.log('OK cifrado aes128gcm')

// 2. Claves VAPID como las genera la pantalla de Parámetros (JWK → d, y pública 0x04||x||y)
const par = await s.generateKey({ name: 'ECDSA', namedCurve: 'P-256' }, true, ['sign', 'verify'])
const jwk = await s.exportKey('jwk', par.privateKey)
const publica = b64u.a(new Uint8Array([4, ...b64u.de(jwk.x), ...b64u.de(jwk.y)]))
const privada = jwk.d
const cab = await firmaVapid('https://fcm.googleapis.com/fcm/send/xyz', publica, privada, 'https://pruebas.example')
const [, token, k] = cab.match(/^vapid t=([^,]+), k=(.+)$/)
assert.equal(k, publica)
const [h, c, f] = token.split('.')
const claims = JSON.parse(Buffer.from(b64u.de(c)).toString())
assert.equal(claims.aud, 'https://fcm.googleapis.com'); assert.equal(claims.sub, 'https://pruebas.example')
assert.ok(await s.verify({ name: 'ECDSA', hash: 'SHA-256' }, par.publicKey, b64u.de(f), new TextEncoder().encode(`${h}.${c}`)), 'firma VAPID válida')
console.log('OK firma VAPID')

// 3. Webhook: clave, lectura de equipos y baja de los que ya no existen
const env = { AVISOS_CLAVE: 'abc', VAPID_PUBLICA: publica, VAPID_PRIVADA: privada, SUPABASE_URL: 'https://sb.test', SUPABASE_SERVICE_ROLE_KEY: 'srv' }
const llamadas = []
globalThis.fetch = async (url, op = {}) => {
  llamadas.push({ url: String(url), op })
  if (String(url).includes('/rest/v1/notif_suscripciones?select')) return new Response(JSON.stringify([
    { id: 'e1', endpoint: 'https://fcm.googleapis.com/fcm/send/vivo', p256dh, auth: b64u.a(auth) },
    { id: 'e2', endpoint: 'https://web.push.apple.com/muerto', p256dh, auth: b64u.a(auth) }]), { status: 200 })
  if (String(url).includes('/vivo')) return new Response('', { status: 201 })
  if (String(url).includes('/muerto')) return new Response('', { status: 410 })
  return new Response(null, { status: 204 })
}
const req = (clave, cuerpo) => new Request('https://taller.example/api/avisos', { method: 'POST', headers: { 'x-clave-avisos': clave }, body: JSON.stringify(cuerpo) })
assert.equal((await onRequestPost({ request: req('mala', {}), env })).status, 401, 'sin la clave no envía nada')
const r = await onRequestPost({ request: req('abc', { type: 'INSERT', record: { id: 'n1', usuario_id: 'u1', titulo: 'Hola', texto: 'x', enlace: '/compras' } }), env })
assert.deepEqual(await r.json(), { enviados: 1, equipos: 2 })
const envio = llamadas.find(l => l.url.includes('/vivo'))
assert.equal(envio.op.headers['Content-Encoding'], 'aes128gcm'); assert.match(envio.op.headers.Authorization, /^vapid t=/)
const baja = llamadas.find(l => l.op.method === 'PATCH')
assert.ok(baja.url.endsWith('id=eq.e2') && JSON.parse(baja.op.body).activo === false, 'el equipo que ya no existe queda inactivo')
assert.deepEqual(await (await onRequestGet({ env })).json(), { publica })
console.log('OK webhook')
console.log('PRUEBA AVISOS PUSH OK')
