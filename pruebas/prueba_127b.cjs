// Prueba 127 (pantalla): «REVISAR RASTREO» en Flota y parados. Antes: reiniciar_bd.sh + preparar_127.sql; Vite + simulador.
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const BASE = 'http://localhost:5173/'
const ok = (c, t) => { if (!c) throw new Error('FALLÓ: ' + t); console.log('✓ ' + t) }
;(async () => {
  const b = await chromium.launch(); const errores = []
  const p = await b.newPage({ viewport: { width: 1500, height: 950 } }); p.on('pageerror', e => errores.push(String(e)))
  await p.goto(BASE); await p.waitForSelector('#usuario'); await p.fill('#usuario', 'admin'); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")'); await p.waitForTimeout(2500)
  await p.goto(BASE + '#/flota'); await p.waitForSelector('[data-unidades]'); await p.waitForTimeout(1500)
  const fila = c => p.locator('[data-unidades] tbody tr').filter({ has: p.locator('a', { hasText: new RegExp('^' + c + '$') }) })
  ok(await fila('DC007').locator('[data-revisar-rastreo]').count() === 1, 'DC007 (no está en Hunter) dice REVISAR RASTREO')
  ok(await fila('DC003').locator('[data-revisar-rastreo]').count() === 1, 'DC003 (sin reporte hace 3 días) dice REVISAR RASTREO')
  ok(await fila('DC001').locator('[data-revisar-rastreo]').count() === 0, 'DC001 (reportando) no lo dice')
  ok(await fila('DC001').locator('[data-hunter-vivo-fila]').count() === 1, 'DC001 tiene el botón de ubicación en la fila')
  ok(await fila('DC007').locator('[data-hunter-vivo-fila]').count() === 0, 'DC007 (no está en Hunter) no tiene el botón')
  await p.click('[data-filtro-rastreo]'); await p.waitForTimeout(500)
  const n = await p.locator('[data-unidades] tbody tr').count()
  ok(n === await p.locator('[data-unidades] tbody tr [data-revisar-rastreo]').count() && n >= 2, `el filtro «Revisar rastreo» deja solo esos carros (${n})`)
  await p.screenshot({ path: process.argv[2] || '/tmp/rastreo.png' })
  await fila('DC003').locator('a').first().click(); await p.waitForSelector('[data-ficha]')
  await p.waitForTimeout(1000)
  ok(/REVISAR RASTREO: Hunter no recibe reporte/.test(await p.textContent('[data-ficha]')), 'la ficha del DC003 explica por qué')
  ok(!errores.length, 'sin errores en la página: ' + errores.join(' | '))
  await b.close()
})().catch(e => { console.error(e.message); process.exit(1) })
