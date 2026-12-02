// Prueba del 041 en el navegador: el maestro carga a mano la respuesta de la API de flota; la lista y la ficha muestran
// el estado de flota, el turno del día y el WhatsApp del chofer. Antes: reiniciar_bd.sh.   Uso: node pruebas/prueba_041.cjs
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const path = require('path')
const BASE = 'http://localhost:5173/'
const ok = (cond, texto) => { if (!cond) throw new Error('FALLÓ: ' + texto); console.log('✓ ' + texto) }
async function ingresar(p, u) { await p.goto(BASE); await p.waitForSelector('#usuario'); await p.fill('#usuario', u); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")'); await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' }) }
async function salir(p) { await p.evaluate(() => { localStorage.clear(); sessionStorage.clear() }); await p.goto(BASE + '#/'); await p.reload(); await p.waitForSelector('#usuario') }
;(async () => {
  const nav = await chromium.launch(); const errores = []
  const pc = await (await nav.newContext({ viewport: { width: 1366, height: 900 } })).newPage()
  pc.on('pageerror', e => errores.push(String(e)))
  await ingresar(pc, 'jefe'); await pc.goto(BASE + '#/flota'); await pc.waitForSelector('[data-sincronizacion-flota]')
  await pc.click('[data-sincronizacion-flota] summary')
  ok(await pc.locator('input[aria-label="Archivo de la API de flota"]').count() === 0, 'el supervisor ve la sincronización pero no carga archivos')
  await salir(pc); await ingresar(pc, 'admin'); await pc.goto(BASE + '#/flota'); await pc.waitForSelector('[data-sincronizacion-flota]')
  await pc.click('[data-sincronizacion-flota] summary')
  await pc.locator('input[aria-label="Archivo de la API de flota"]').setInputFiles(path.join(__dirname, 'flota_api_prueba.json'))
  await pc.waitForSelector('text=Flota sincronizada'); ok(true, 'el maestro sincroniza con el archivo de la API')
  await pc.waitForSelector('[data-unidades] >> text=Flota: EN CAMARONERA')
  const fila = pc.locator('[data-unidades] tr', { has: pc.locator('a:text-is("DP176")') })
  ok((await fila.locator('[data-whatsapp]').getAttribute('href')) === 'https://wa.me/593991112233', 'el chofer tiene su enlace de WhatsApp')
  await pc.screenshot({ path: '/tmp/capturas_041_flota.png', fullPage: false })
  await fila.locator('a:text-is("DP176")').click(); await pc.waitForSelector('[data-estado-flota]')
  ok((await pc.locator('[data-estado-flota]').innerText()).includes('CAMARONERA X'), 'la ficha muestra el estado de flota y el turno de hoy')
  ok(await pc.locator('[data-ficha] [data-whatsapp]').count() >= 1, 'y el WhatsApp del chofer')
  await pc.screenshot({ path: '/tmp/capturas_041_ficha.png', fullPage: false })
  ok(!errores.length, 'sin errores de JavaScript' + (errores.length ? ': ' + errores.join(' | ') : ''))
  await nav.close(); console.log('PRUEBA 041 EN NAVEGADOR OK')
})().catch(e => { console.error(e); process.exit(1) })
