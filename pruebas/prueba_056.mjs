// Prueba de /api/flota (functions/api/flota.js) contra el PostgREST local con la clave de servicio.
// Antes: reiniciar_bd.sh y una clave: CLAVE=$(psql … -Atc "select generar_clave_flota_pc()") node pruebas/prueba_056.mjs
import fs from 'fs'
import crypto from 'crypto'
// Misma firma que el Supabase simulado (servidor_simulado.mjs, que debe estar corriendo)
const SECRETO = process.env.JWT_SECRETO || 'secreto-de-pruebas-local-de-al-menos-32-caracteres'
const b64 = o => Buffer.from(JSON.stringify(o)).toString('base64url')
const firmar = c => { const t = `${b64({ alg: 'HS256', typ: 'JWT' })}.${b64(c)}`; return `${t}.${crypto.createHmac('sha256', SECRETO).update(t).digest('base64url')}` }
import { onRequestPost } from '../functions/api/flota.js'
const ok = (c, t) => { if (!c) { console.error('FALLÓ: ' + t); process.exit(1) } console.log('✓ ' + t) }
const env = { SUPABASE_URL: 'http://localhost:54321', SUPABASE_SERVICE_ROLE_KEY: firmar({ role: 'service_role' }) }
const api = fs.readFileSync('pruebas/flota_api_prueba.json', 'utf8')
const pedir = (cuerpo, clave) => onRequestPost({ env, request: new Request('http://x/api/flota', { method: 'POST', body: cuerpo, headers: clave ? { 'X-Clave-Flota': clave } : {} }) })
let r = await pedir(api); ok(r.status === 401, 'sin clave: 401')
r = await pedir(api, 'mala'); ok(r.status === 401 && /Clave de la PC no válida/.test((await r.json()).mensaje), 'clave equivocada: 401 con el motivo')
r = await pedir('<html>error</html>', process.env.CLAVE); ok(r.status === 400, 'si la API manda otra cosa (no JSON): 400')
r = await pedir(api, process.env.CLAVE); const d = await r.json()
ok(r.status === 200 && d.resultado.total === 3, 'con la clave correcta sincroniza: ' + JSON.stringify(d.resultado).slice(0, 80))
console.log('Prueba 056 (/api/flota): TODO OK'); process.exit(0)
