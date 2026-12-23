// Prueba de /api/sid (073) con un SID simulado en el puerto 54400 y el PostgREST local.
// Antes: reiniciar_bd.sh y servidor_simulado corriendo. Uso: node pruebas/prueba_073_api.mjs
import http from 'node:http'
import crypto from 'node:crypto'
import { execSync } from 'node:child_process'
import { onRequestPost } from '../functions/api/sid.js'
const SECRETO = process.env.JWT_SECRETO || 'secreto-de-pruebas-local-de-al-menos-32-caracteres'
const b64 = o => Buffer.from(JSON.stringify(o)).toString('base64url')
const firmar = c => { const t = `${b64({ alg: 'HS256', typ: 'JWT' })}.${b64(c)}`; return `${t}.${crypto.createHmac('sha256', SECRETO).update(t).digest('base64url')}` }
const ok = (c, t) => { if (!c) { console.error('FALLÓ: ' + t); process.exit(1) } console.log('✓ ' + t) }
const sql = q => execSync(`psql -h /tmp/pgtest -p 55432 -U postgres -d taller -Atq -c "${q}"`).toString().trim()

const hoy = new Date(Date.now() - 5 * 3600e3).toISOString().slice(0, 19)   // hora de Ecuador sin zona, como SID
const llegadas = []
let caido = false
const turnos = [{ id: 99001, estado: 'PENDIENTE', origen_solicitud: 'INSPECCION_REPROBADA', prioridad: 'ALTA', fecha_solicitud: hoy, actualizado: hoy,
  motivo_mantenimiento: 'Inspección reprobada', movil: { codigo: 'DP-A73' }, chofer: { id: 99173, nombre: 'Chofer Simulado' },
  inspeccion_visual: { puntaje: 60, kilometraje: 1000, fallas_vehiculo: ['Freno largo'], fallas_conductor: [], fotos: [] } }]
const sid = http.createServer((req, res) => {
  let b = ''; req.on('data', c => b += c); req.on('end', () => {
    llegadas.push({ metodo: req.method, url: req.url, auth: req.headers.authorization, cuerpo: b })
    if (caido) { res.writeHead(503); return res.end('caido') }
    res.writeHead(200, { 'Content-Type': 'application/json' })
    res.end(JSON.stringify(req.method === 'GET' ? { status: 'ok', server_time: hoy, count: turnos.length, turnos } : { status: 'ok' }))
  })
}).listen(54400)

sql("insert into vehiculos (codigo, placa, tipo_vehiculo_id, estado) select 'DP-A73', 'TST-A73', id, 'activo' from tipos_vehiculo limit 1 on conflict do nothing")
sql("update sid_config set activo = true, desde = now() - interval '1 day', ultimo_server_time = null, ultimo_intento = null, origenes = array['COORDINADOR','INSPECCION_REPROBADA'] where id = 1")
const env = { SUPABASE_URL: 'http://localhost:54321', SUPABASE_SERVICE_ROLE_KEY: firmar({ role: 'service_role' }), SUPABASE_ANON_KEY: firmar({ role: 'anon' }),
  SID_URL: 'http://localhost:54400/', SID_API_KEY: 'k-prueba', SID_CRON_CLAVE: 'cron-prueba' }
const pedir = (h, cuerpo = {}) => onRequestPost({ request: new Request('http://x/api/sid', { method: 'POST', headers: h, body: JSON.stringify(cuerpo) }), env })
const tok = firmar({ sub: '00000000-0000-0000-0000-0000000000a1', role: 'authenticated', aud: 'authenticated', exp: Math.floor(Date.now() / 1000) + 600 })

ok((await pedir({})).status === 401, 'sin sesión ni clave: 401')
ok((await pedir({ 'X-Clave-Cron': 'mala' })).status === 401, 'clave de GitHub equivocada: 401')
let r = await pedir({ 'X-Clave-Cron': 'cron-prueba' }); let d = await r.json()
ok(r.status === 200 && d.turnos.nuevos === 1, 'la tarea de GitHub trae el turno nuevo')
ok(llegadas.some(l => l.metodo === 'GET' && l.url.startsWith('/taller/api/v1/integracion/turnos/?') && l.auth === 'Bearer k-prueba'), 'consulta a SID con la clave de la API')
ok(llegadas.some(l => l.url === '/taller/api/v1/integracion/turnos/99001/vincular/'), 'avisa a SID (vincular) en la misma llamada')
ok(sql("select estado || '|' || array_to_string(fallas, ',') from sid_turnos where sid_id = 99001") === 'nuevo|Freno largo', 'turno guardado con la falla del chofer')
r = await pedir({ Authorization: 'Bearer ' + tok }); d = await r.json()
ok(r.status === 200 && d.turnos.omitido, 'usuario con sesión: no vuelve a consultar antes de 40 s')
caido = true
sql("set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1'; select sid_rechazar(array(select id from sid_turnos where sid_id = 99001), 'Prueba de rechazo')")
r = await pedir({ Authorization: 'Bearer ' + tok }, { forzar: true }); d = await r.json()
ok(d.avisos.errores === 1 && sql("select estado from sid_eventos where sid_id = 99001 and accion = 'rechazar'") === 'error', 'SID caído: el aviso queda en error para reintentar')
ok(sql('select ultimo_error is not null from sid_config') === 't', 'el error de consulta queda registrado')
caido = false
sql("update sid_eventos set tomado_en = now() - interval '1 hour' where sid_id = 99001 and estado = 'error'")
r = await pedir({ Authorization: 'Bearer ' + tok }, { solo_avisos: true }); d = await r.json()
ok(d.avisos.enviados === 1 && sql("select estado from sid_eventos where sid_id = 99001 and accion = 'rechazar'") === 'enviado', 'al volver SID, el aviso se reintenta y se envía')
sid.close()
console.log('Prueba 073 (/api/sid): TODO OK'); process.exit(0)
