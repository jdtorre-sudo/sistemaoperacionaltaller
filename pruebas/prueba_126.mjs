// Prueba 126: botón «Ver en vivo (Hunter)»: /api/hunter_link pide el link a un Hunter simulado, lo guarda y lo reusa.
// Antes: reiniciar_bd.sh. Levanta el Supabase simulado (:54321) y un Hunter falso (:54398).
import http from 'node:http'
import { execFileSync } from 'node:child_process'
import { firmar } from './servidor_simulado.mjs'
import { leerLinkHunter, sobreCrearLink } from '../lib_servidor/hunter.js'
import { onRequestPost } from '../functions/api/hunter_link.js'

let fallas = 0
const ok = (c, t) => { console.log((c ? '  ok  ' : '  FALLA ') + t); if (!c) fallas++ }
const psql = sql => execFileSync('psql', ['-h', '/tmp/pgtest', '-p', '55432', '-U', 'postgres', '-d', 'taller', '-Atc', sql]).toString().trim()
const LINK = 'http://www.huntermonitoreo.com/Geo/Paginas/SeguimientoLink.aspx?o=0CC974F06D5549D980C6969A9FCAF860'

// 1. lectura de la respuesta (el link viene partido en dos renglones como en la guía)
ok(leerLinkHunter(`<S:Envelope xmlns:S="http://schemas.xmlsoap.org/soap/envelope/"><S:Body><ns2:CrearLinkSeguimientoResponse><return>&lt;LinkSeguimiento&gt;http://www.huntermonitoreo.com/Geo/Paginas/SeguimientoLink.aspx?o=0CC974F06D5549D98\n0C6969A9FCAF860&lt;/LinkSeguimiento&gt;</return></ns2:CrearLinkSeguimientoResponse></S:Body></S:Envelope>`) === LINK, 'lee el link de la respuesta de Hunter')
let err = ''; try { leerLinkHunter('<S:Envelope xmlns:S="http://schemas.xmlsoap.org/soap/envelope/"><S:Body><return>Vehiculo no encontrado</return></S:Body></S:Envelope>') } catch (e) { err = e.message }
ok(/Vehiculo no encontrado/.test(err), 'si Hunter no da link, se muestra lo que dijo (y no toma otra dirección del mensaje)')
err = ''; try { leerLinkHunter('<return>&lt;LinkSeguimiento&gt;Vehiculo no Existe o no Pertenece a su Usuario; &lt;/LinkSeguimiento&gt;</return>') } catch (e) { err = e.message }
ok(err === 'Vehiculo no Existe o no Pertenece a su Usuario', 'el error de Hunter se muestra limpio, sin etiquetas: ' + err)
const s = sobreCrearLink('u', 'c', 'JHHUCS4H5KK01233', new Date('2026-12-30T17:00:00Z'), new Date('2026-12-30T22:00:00Z'))
ok(s.includes('<VigenteDesde>2026-12-30T12:00:00</VigenteDesde>') && s.includes('<VigenteHasta>2026-12-30T17:00:00</VigenteHasta>') && s.includes('<Vehiculo>JHHUCS4H5KK01233</Vehiculo>'), 'arma el pedido con fechas «AAAA-MM-DDTHH:MM:SS» en hora de Ecuador y el chasis')

// 2. de punta a punta
let pedidos = []
const hunter = http.createServer((req, res) => {
  let b = ''; req.on('data', c => (b += c)); req.on('end', () => {
    res.writeHead(200, { 'Content-Type': 'text/xml' })
    if (b.includes('ConsultarActivo')) { pedidos.push('lista'); return res.end(`<S:Envelope><S:Body><return>${JSON.stringify({ Activos: [{ Alias: 'DC003--GSA4410', Chasis: 'CHASISHUNTER3', Odometro: 1 }] }).replace(/"/g, '&quot;')}</return></S:Body></S:Envelope>`) }
    const veh = b.match(/<Vehiculo>(.*?)<\/Vehiculo>/)?.[1]; pedidos.push(veh)
    const fechasOk = /<VigenteDesde>\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d<\/VigenteDesde>/.test(b)
    const ret = !fechasOk ? '&lt;LinkSeguimiento&gt;Fechas de Seguimiento no Validas; &lt;/LinkSeguimiento&gt;'
      : veh === 'JHHUCS4H5KK01233' || veh === 'CHASISHUNTER3' ? `&lt;LinkSeguimiento&gt;${LINK}&lt;/LinkSeguimiento&gt;` : '&lt;LinkSeguimiento&gt;Vehiculo no Existe o no Pertenece a su Usuario; &lt;/LinkSeguimiento&gt;'
    res.end(`<?xml version='1.0'?><S:Envelope xmlns:S="http://schemas.xmlsoap.org/soap/envelope/"><S:Body><ns2:CrearLinkSeguimientoResponse xmlns:ns2="http://x.me.org/"><return>${ret}</return></ns2:CrearLinkSeguimientoResponse></S:Body></S:Envelope>`)
  })
}).listen(54398)
const env = { SUPABASE_URL: 'http://localhost:54321', SUPABASE_SERVICE_ROLE_KEY: firmar({ role: 'service_role' }), VITE_SUPABASE_ANON_KEY: firmar({ role: 'anon' }),
  HUNTER_USUARIO: 'u', HUNTER_CLAVE: 'c', HUNTER_URL: 'http://localhost:54398/xws/wsService' }
const token = id => firmar({ sub: id, role: 'authenticated', aud: 'authenticated', exp: Math.floor(Date.now() / 1000) + 3600 })
const ADMIN = psql("select id from usuarios where rol = 'maestro' and activo order by 1 limit 1")
const BODEGA = psql("select id from usuarios where rol = 'bodega' and activo order by 1 limit 1")
const DC001 = psql("select id from vehiculos where codigo = 'DC001'")
const llamar = (id, veh) => onRequestPost({ request: new Request('https://sot.prueba/api/hunter_link', { method: 'POST', headers: { Authorization: 'Bearer ' + token(id) }, body: JSON.stringify({ vehiculo_id: veh }) }), env }).then(async r => ({ s: r.status, d: await r.json() }))

let r = await llamar(BODEGA, DC001)
ok(r.s === 403 && pedidos.length === 0, 'bodega no puede pedir la ubicación (y no se le pide nada a Hunter): ' + r.d.mensaje)
r = await llamar(ADMIN, DC001)
ok(r.s === 200 && r.d.link === LINK && r.d.nuevo === true, 'el maestro recibe el link en vivo: ' + JSON.stringify(r.d))
ok(pedidos.join(',') === 'JHHUCS4H5KK01233', 'pidió el link con el chasis, a la primera')
ok(psql(`select count(*) || '|' || (pedido_por = '${ADMIN}') || '|' || (vigente_hasta between now() + interval '3 hours 50 minutes' and now() + interval '4 hours 10 minutes') from hunter_links group by pedido_por, vigente_hasta`) === '1|true|true', 'queda guardado quién lo pidió y que dura 4 horas')
r = await llamar(ADMIN, DC001)
ok(r.d.link === LINK && r.d.nuevo === false && pedidos.length === 1, 'la segunda vez reusa el mismo link (no crea otro en Hunter)')
// DC003 con un chasis que Hunter no conoce: toma el chasis de la lista de Hunter (por el código al inicio del nombre)
const DC003 = psql("select id from vehiculos where codigo = 'DC003'")
pedidos = []; r = await llamar(ADMIN, DC003)
ok(r.s === 200 && r.d.link === LINK && pedidos.join(',') === 'YV2RT40A5LB123456,lista,CHASISHUNTER3', 'si el chasis del SOT no sirve, usa el que tiene Hunter: ' + pedidos.join(','))
// DP1034 no está en Hunter: aviso claro y no se guarda nada
const DP = psql("select id from vehiculos where codigo = 'DP1034'")
r = await llamar(ADMIN, DP)
ok(r.s === 502 && /no está en la cuenta de Hunter/.test(r.d.mensaje) && /DP1034/.test(r.d.mensaje), 'si el carro no está en Hunter, el aviso lo dice claro: ' + r.d.mensaje)
// chasis repetido en Hunter: no se usa (abriría otro carro)
const { chasisEnHunter } = await import('../lib_servidor/hunter.js')
const lista = [{ Alias: 'DP087-GTA1965', Chasis: 'LM6X' }, { Alias: 'DP088-GTA1966', Chasis: 'LM6X' }, { Alias: 'DP2002-GTT8004', Chasis: 'JAL1' }]
ok(chasisEnHunter(lista, { codigo: 'DP2002' }) === 'JAL1', 'encuentra el chasis de Hunter por el código (DP2002)')
ok(chasisEnHunter(lista, { codigo: 'DP088' })?.repetido === 'DP088-GTA1966', 'si el chasis está repetido en Hunter, no lo usa')
ok(psql("select count(*) from hunter_links") === '2', 'un error no guarda links')
hunter.close()
console.log(fallas ? `PRUEBA 126: ${fallas} FALLAS` : 'PRUEBA 126: TODO OK')
process.exit(fallas ? 1 : 0)
