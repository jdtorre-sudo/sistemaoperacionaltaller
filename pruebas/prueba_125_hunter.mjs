// Prueba 125: la tarea automática (functions/api/sid.js) lee el odómetro de Hunter (XService simulado) y lo guarda.
// Antes: reiniciar_bd.sh. Este archivo levanta el Supabase simulado (:54321) y un Hunter falso (:54399).
import http from 'node:http'
import { execFileSync } from 'node:child_process'
import { firmar } from './servidor_simulado.mjs'
import { leerRespuestaHunter, sobreConsultarActivo } from '../lib_servidor/hunter.js'
import { onRequestPost } from '../functions/api/sid.js'

let fallas = 0
const ok = (c, t) => { console.log((c ? '  ok  ' : '  FALLA ') + t); if (!c) fallas++ }
const psql = sql => execFileSync('psql', ['-h', '/tmp/pgtest', '-p', '55432', '-U', 'postgres', '-d', 'taller', '-Atc', sql]).toString().trim()
const ahoraUTC = new Date().toISOString().replace('T', ' ').slice(0, 19) + '.0'
const escapar = s => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;')

// 1. Lectura de la respuesta, también con el formato «flojo» del ejemplo de la guía
const ejemplo = `{"ConsultaActivo": {"Usuario":"prueba"}, "Activos": [ { "IdActivo":1, "Alias":"DC001--GSA4512", "Chasis":"X", "Odometro":314243616, "FechaHora":"2026-12-30 13:00:00.0", "FechaUltimoChequeo": 2025-01-22 00:00:00.000, } ] }`
const r = leerRespuestaHunter(`<S:Envelope><S:Body><ns2:ConsultarActivoResponse xmlns:ns2="http://x.me.org/"><return>${escapar(ejemplo)}</return></ns2:ConsultarActivoResponse></S:Body></S:Envelope>`)
ok(r.length === 1 && r[0].Alias === 'DC001--GSA4512' && r[0].Odometro === 314243616 && !('Latitud' in r[0]), 'lee la respuesta (también el JSON flojo de la guía) y no guarda la ubicación')
let err = ''; try { leerRespuestaHunter('<S:Fault><faultstring>Usuario o contraseña incorrectos</faultstring></S:Fault>') } catch (e) { err = e.message }
ok(err.includes('Usuario o contraseña incorrectos'), 'un error de Hunter se muestra claro')
ok(sobreConsultarActivo('a<b', 'c&d').includes('<Usuario>a&lt;b</Usuario><Contrasena>c&amp;d</Contrasena>'), 'el usuario y la clave van escapados en el pedido')

// 2. De punta a punta
let pedidos = 0, cuerpo = ''
const hunter = http.createServer((req, res) => {
  let b = ''; req.on('data', c => (b += c)); req.on('end', () => {
    if (req.url.startsWith('/xws')) {
      pedidos++; cuerpo = b
      const json = JSON.stringify({ ConsultaActivo: { Usuario: 'prueba' }, Activos: [
        { Alias: 'DC001--GSA4512', Odometro: 191230000, FechaHora: ahoraUTC },
        { Alias: 'OTRO (GSA-4410)', Odometro: 80000000, FechaHora: ahoraUTC },
        { Alias: 'NO EXISTE', Odometro: 1000 }] })
      res.writeHead(200, { 'Content-Type': 'text/xml' })
      res.end(`<?xml version='1.0'?><S:Envelope xmlns:S="http://schemas.xmlsoap.org/soap/envelope/"><S:Body><ns2:ConsultarActivoResponse xmlns:ns2="http://x.me.org/"><return>${escapar(json)}</return></ns2:ConsultarActivoResponse></S:Body></S:Envelope>`)
    } else { res.writeHead(503); res.end('sin SID en la prueba') }
  })
}).listen(54399)
const env = { SUPABASE_URL: 'http://localhost:54321', SUPABASE_SERVICE_ROLE_KEY: firmar({ role: 'service_role' }), SID_URL: 'http://localhost:54399',
  SID_CRON_CLAVE: 'cron-prueba', HUNTER_USUARIO: 'usuario-prueba', HUNTER_CLAVE: 'clave-prueba', HUNTER_URL: 'http://localhost:54399/xws/wsService' }
const llamar = () => onRequestPost({ request: new Request('https://sot.prueba/api/sid', { method: 'POST', headers: { 'X-Clave-Cron': 'cron-prueba' }, body: '{}' }), env }).then(x => x.json())
psql("update hunter_nube set ultimo_intento = null, pedido_en = null")
psql(`insert into hunter_odometro (fecha, vehiculo_id, odo_inicio_km, odo_fin_km) select (now() at time zone 'America/Guayaquil')::date - 1, id, 190900, 191000 from vehiculos where codigo = 'DC001' on conflict do nothing`)
const hora = Number(psql("select extract(hour from now() at time zone 'America/Guayaquil')"))
let d = await llamar()
if (hora >= 6 && hora <= 22) {
  ok(pedidos === 1 && cuerpo.includes('<x:ConsultarActivo>') && cuerpo.includes('usuario-prueba'), 'la tarea le pidió a Hunter ConsultarActivo con el usuario')
  ok(d.hunter?.reconocidas === 2 && d.hunter?.no_reconocidas === 1, 'reconoce 2 carros y avisa 1 que no existe: ' + JSON.stringify(d.hunter))
  ok(psql(`select km->>'DC1' from recorrido_hunter where fecha = (now() at time zone 'America/Guayaquil')::date`) === '230.0', 'el recorrido de hoy del DC001 (230 km) pasó al Registro de componentes')
  d = await llamar()
  ok(pedidos === 1 && d.hunter?.omitido === 'no toca', 'en la siguiente pasada (5 min después) no vuelve a consultar')
} else console.log('  (fuera de 06:00-23:00: se prueba solo «Actualizar ahora»)')
psql("update hunter_nube set ultimo_intento = now() - interval '5 minutes', pedido_en = now()")
const antes = pedidos; d = await llamar()
ok(pedidos === antes + 1, '«Actualizar ahora» consulta en la siguiente pasada')
ok(psql("select no_reconocidas::text from hunter_nube") === '["NO EXISTE"]', 'guarda la lista de carros de Hunter que no se reconocieron')
// sin usuario configurado: no hace nada y no falla
d = await onRequestPost({ request: new Request('https://sot.prueba/api/sid', { method: 'POST', headers: { 'X-Clave-Cron': 'cron-prueba' }, body: '{}' }), env: { ...env, HUNTER_USUARIO: '' } }).then(x => x.json())
ok(d.hunter?.omitido?.includes('HUNTER_USUARIO'), 'sin usuario de Hunter en Cloudflare no consulta ni falla')
hunter.close()
console.log(fallas ? `PRUEBA 125 HUNTER: ${fallas} FALLAS` : 'PRUEBA 125 HUNTER: TODO OK')
process.exit(fallas ? 1 : 0)
