// Prueba de 074: Cloudflare (/api/sid) trae las unidades de la flota sin la PC de la oficina.
// Antes: reiniciar_bd.sh y servidor_simulado corriendo. Uso: node pruebas/prueba_074.mjs
import fs from 'node:fs'
import http from 'node:http'
import crypto from 'node:crypto'
import { execSync } from 'node:child_process'
import { onRequestPost } from '../functions/api/sid.js'
const SECRETO = process.env.JWT_SECRETO || 'secreto-de-pruebas-local-de-al-menos-32-caracteres'
const b64 = o => Buffer.from(JSON.stringify(o)).toString('base64url')
const firmar = c => { const t = `${b64({ alg: 'HS256', typ: 'JWT' })}.${b64(c)}`; return `${t}.${crypto.createHmac('sha256', SECRETO).update(t).digest('base64url')}` }
const ok = (c, t) => { if (!c) { console.error('FALLÓ: ' + t); process.exit(1) } console.log('✓ ' + t) }
const sql = q => execSync(`psql -h /tmp/pgtest -p 55432 -U postgres -d taller -Atq -c "${q}"`).toString().trim()

const unidades = fs.readFileSync('pruebas/flota_api_prueba.json', 'utf8')
let pedidosUnidades = 0, caido = false
const sid = http.createServer((req, res) => {
  if (req.url === '/taller/api/v1/flota/unidades/') {
    pedidosUnidades++
    if (caido) { res.writeHead(502); return res.end('Bad gateway') }
    res.writeHead(200, { 'Content-Type': 'application/json' }); return res.end(unidades)
  }
  res.writeHead(200, { 'Content-Type': 'application/json' }); res.end(JSON.stringify({ status: 'ok', turnos: [] }))
}).listen(54401)
const env = { SUPABASE_URL: 'http://localhost:54321', SUPABASE_SERVICE_ROLE_KEY: firmar({ role: 'service_role' }), SUPABASE_ANON_KEY: firmar({ role: 'anon' }),
  SID_URL: 'http://localhost:54401', SID_CRON_CLAVE: 'cron-prueba' }
const pedir = (cuerpo = {}) => onRequestPost({ request: new Request('http://x/api/sid', { method: 'POST', headers: { 'X-Clave-Cron': 'cron-prueba' }, body: JSON.stringify(cuerpo) }), env }).then(r => r.json())
const sincs = () => Number(sql('select count(*) from flota_sincronizaciones'))

const antes = sincs()
let d = await pedir({ forzar_flota: true })
ok(d.flota.unidades > 0 && sincs() === antes + 1, 'trae las unidades por internet aunque SID (turnos) no esté conectado')
ok(sql('select origen from flota_sincronizaciones order by creado_en desc limit 1') === 'automatica', 'queda en la bitácora como automática (Por internet)')
d = await pedir()
ok(d.flota.omitido && pedidosUnidades === 1, 'no vuelve a traer enseguida (espera 4 minutos)')
sql("set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111'; select pedir_sincronizacion_flota()")
sql("update flota_nube set ultimo_intento = now() - interval '1 minute'")
d = await pedir()
ok(pedidosUnidades === 2 && sql('select count(*) from flota_pedidos_sincronizar where atendido_en is null') === '0', 'Sincronizar ahora: lo atiende en la siguiente llamada y queda atendido')
caido = true
d = await pedir({ forzar_flota: true })
ok(sql('select count(*) from flota_nube where id = 1 and ultimo_intento > now() - interval \'5 seconds\'') === '1', 'respeta 30 s entre consultas')
sql("update flota_nube set ultimo_intento = now() - interval '1 minute'")
d = await pedir({ forzar_flota: true })
ok(d.flota.error && sql('select ultimo_error is not null from flota_nube') === 't', 'API caída: queda el error para la pantalla')
let r = ''
try { sql("set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1'; select sincronizar_flota_nube('{}')") } catch (e) { r = String(e.stderr || e) }
ok(/permission denied/.test(r), 'la app no puede llamar la sincronización por internet')
ok(sql("set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1'; select estado_sincronizacion_pc() ? 'nube_ultimo_error'") === 't', 'la pantalla ve el estado por internet')
sid.close()
console.log('Prueba 074 (flota por internet): TODO OK'); process.exit(0)
