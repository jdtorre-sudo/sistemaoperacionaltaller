// Prueba de pantalla del 119: carros de 2 baterías. Inventario inicial con posición, control por carro y cambio del par en la OT.
// Antes: reiniciar_bd.sh, preparar_fase13.sql y preparar_117.sql; Vite (5173) + simulador.
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const { execSync } = require('child_process')
const BASE = 'http://localhost:5173/'
const SALIDA = process.env.SALIDA || '/tmp/capturas_119'
const ok = (c, t) => { if (!c) throw new Error('FALLÓ: ' + t); console.log('✓ ' + t) }
const sql = q => execSync('psql -h /tmp/pgtest -p 55432 -U postgres -d taller -Atq -v ON_ERROR_STOP=1', { input: q, stdio: ['pipe', 'pipe', 'pipe'] }).toString().trim()
const PNG = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==', 'base64')
async function ingresar(p, usuario) {
  await p.evaluate(() => { localStorage.clear(); sessionStorage.clear() }).catch(() => undefined)
  await p.goto(BASE + '#/'); await p.reload(); await p.waitForSelector('#usuario')
  await p.fill('#usuario', usuario); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })
}
;(async () => {
  require('fs').mkdirSync(SALIDA, { recursive: true })
  const nav = await chromium.launch(); const errores = []
  const p = await nav.newPage({ viewport: { width: 1440, height: 1000 }, timezoneId: 'America/Guayaquil' })
  p.on('pageerror', e => errores.push(String(e)))
  await p.route('**/api/fotos/**', r => r.request().method() === 'POST' ? r.fulfill({ status: 200, contentType: 'application/json', body: '{"ok":true}' }) : r.fulfill({ status: 200, contentType: 'image/png', body: PNG }))
  const ot = sql("select id from ordenes_trabajo where id_local = 'dddddddd-0117-0000-0000-000000000001'")
  sql("set role authenticated; set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333'; select registrar_baterias('aaaaaaaa-0117-0000-0000-000000000001', array['PAR001','PAR002']);")

  await ingresar(p, 'bodega')
  await p.goto(BASE + '#/inventarios/baterias'); await p.waitForSelector('[data-ver-carros]')
  await p.click('[data-ver-carros]'); await p.waitForSelector('[data-carro="DP176"]')
  ok((await p.locator('[data-carro="DP176"]').innerText()).includes('Faltan 2'), 'Por carro: al DP176 le faltan registrar 2 baterías')
  // inventario inicial: las 2 que tiene puestas
  for (const [serie, pos] of [['VIEJA01', '1'], ['VIEJA02', '2']]) {
    await p.locator('[data-carro="DP176"] [data-registrar-en-carro]').click(); await p.waitForSelector('[data-serie-instalada]')
    await p.fill('[data-serie-instalada]', serie); await p.selectOption('[data-posicion-instalada]', pos)
    await p.click('[data-guardar-instalada]'); await p.waitForSelector('[data-serie-instalada]', { state: 'detached' })
  }
  await p.click('text=Todos'); await p.waitForSelector('[data-carro="DP176"] >> text=Cuadra')
  ok((await p.locator('[data-carro="DP176"]').innerText()).includes('#1 VIEJA01 · #2 VIEJA02'), 'el carro queda con sus 2 baterías y su posición')
  await p.screenshot({ path: SALIDA + '/por_carro.png' })

  // cambio del par en la OT
  await p.goto(BASE + `#/ot/${ot}?pestana=6`); await p.click('button:has-text("Un repuesto")')
  await p.fill('input[placeholder^="Escriba el código"]', 'BAT-T117'); await p.click('button:has-text("BATERIA 12V 27 PLACAS PRUEBA")')
  await p.waitForSelector('[data-cuantas-baterias]')
  await p.locator('select[aria-label="Técnico que retira"]').selectOption({ index: 1 })
  await p.click('[data-cambiar="2"]'); await p.waitForSelector('[data-par="2"]')
  ok(await p.locator('input[aria-label="Cantidad"], [data-par]').count() >= 2, 'al elegir «Cambia las 2» aparecen dos filas')
  ok(await p.locator('[data-par="1"] [data-serie-casco]').inputValue() === 'VIEJA01' && await p.locator('[data-par="2"] [data-serie-casco]').inputValue() === 'VIEJA02', 'cada fila propone el casco registrado en esa posición')
  await p.waitForFunction(() => document.querySelectorAll('[data-par="1"] datalist option').length === 2)
  await p.locator('[data-par="1"] [data-serie-nueva]').fill('PAR001')
  await p.waitForFunction(() => document.querySelectorAll('[data-par="2"] datalist option').length === 1)
  ok(!(await p.locator('[data-par="2"] datalist option').evaluateAll(o => o.map(x => x.value))).includes('PAR001'), 'la serie ya elegida no se ofrece en la otra fila')
  await p.locator('[data-par="2"] [data-serie-nueva]').fill('PAR002')
  await p.locator('[data-par="2"] [data-estado-casco]').selectOption('chatarra')
  await p.setInputFiles('[data-par="1"] [data-foto-casco] input', { name: 'c1.png', mimeType: 'image/png', buffer: PNG })
  await p.setInputFiles('[data-par="2"] [data-foto-casco] input', { name: 'c2.png', mimeType: 'image/png', buffer: PNG })
  await p.screenshot({ path: SALIDA + '/despacho_par.png' })
  await p.click('[data-guardar-repuesto]'); await p.waitForSelector('[data-revisar-bateria="PAR002"]')
  ok(sql("select string_agg(serie || ':' || posicion, ',' order by serie) from baterias where estado = 'instalada'") === 'PAR001:1,PAR002:2', 'las 2 nuevas quedan instaladas en sus posiciones')
  ok(sql("select string_agg(serie || ':' || estado, ',' order by serie) from baterias where serie like 'VIEJA%'") === 'VIEJA01:casco,VIEJA02:chatarra', 'los 2 cascos quedan en bodega con su estado')
  ok(sql(`select count(*) from ot_repuestos where orden_trabajo_id = '${ot}' and not anulado`) === '2', 'quedan 2 líneas de repuesto (una por batería)')
  await p.goto(BASE + '#/inventarios/baterias'); await p.waitForSelector('[data-bateria="PAR001"]')
  ok((await p.locator('[data-bateria="VIEJA02"]').innerText()).includes('chatarra') || (await p.locator('[data-bateria="VIEJA02"]').innerText()).toLowerCase().includes('chatarra'), 'el casco sale en la lista')
  ok(!errores.length, 'sin errores de la página ' + errores.join(' | '))
  await nav.close(); console.log('OK prueba 119 de pantalla')
})().catch(e => { console.error(e.message); process.exit(1) })
