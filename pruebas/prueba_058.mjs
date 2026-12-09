// Prueba del GET de /api/flota (la PC pregunta si alguien tocó "Sincronizar ahora") contra el PostgREST local.
// Antes: reiniciar_bd.sh, 058 aplicado, servidor_simulado corriendo y una clave:
//   CLAVE=$(psql … -Atc "select generar_clave_flota_pc()") node pruebas/prueba_058.mjs
import fs from 'fs'
import crypto from 'crypto'
import { execSync } from 'child_process'
import { onRequestGet, onRequestPost } from '../functions/api/flota.js'
const SECRETO = process.env.JWT_SECRETO || 'secreto-de-pruebas-local-de-al-menos-32-caracteres'
const b64 = o => Buffer.from(JSON.stringify(o)).toString('base64url')
const firmar = c => { const t = `${b64({ alg: 'HS256', typ: 'JWT' })}.${b64(c)}`; return `${t}.${crypto.createHmac('sha256', SECRETO).update(t).digest('base64url')}` }
const ok = (c, t) => { if (!c) { console.error('FALLÓ: ' + t); process.exit(1) } console.log('✓ ' + t) }
const env = { SUPABASE_URL: 'http://localhost:54321', SUPABASE_SERVICE_ROLE_KEY: firmar({ role: 'service_role' }) }
const sql = q => execSync(`psql -h /tmp/pgtest -p 55432 -U postgres -d taller -Atq -c "${q}"`).toString().trim()
const preguntar = clave => onRequestGet({ env, request: new Request('http://x/api/flota', { headers: clave ? { 'X-Clave-Flota': clave } : {} }) })
let r = await preguntar(); ok(r.status === 405, 'sin clave (alguien que abre la dirección): 405')
r = await preguntar('mala'); ok(r.status === 401, 'clave equivocada: 401')
r = await preguntar(process.env.CLAVE); ok(r.status === 200 && (await r.json()).sincronizar === false, 'sin pedido: no sincroniza')
sql("set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111'; select pedir_sincronizacion_flota()")
r = await preguntar(process.env.CLAVE); ok((await r.json()).sincronizar === true, 'alguien tocó Sincronizar ahora: la PC lo ve')
r = await onRequestPost({ env, request: new Request('http://x/api/flota', { method: 'POST', body: fs.readFileSync('pruebas/flota_api_prueba.json', 'utf8'), headers: { 'X-Clave-Flota': process.env.CLAVE } }) })
ok(r.status === 200, 'la PC sincroniza')
r = await preguntar(process.env.CLAVE); ok((await r.json()).sincronizar === false, 'el pedido quedó atendido')
console.log('Prueba 058 (/api/flota GET): TODO OK'); process.exit(0)
