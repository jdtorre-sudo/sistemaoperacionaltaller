// Prueba 123: en el Registro de componentes el km actual es el odómetro real si hay lectura reciente (no el estimado con Hunter).
// Antes: reiniciar_bd.sh y preparar_123.sql; Vite + simulador.
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const BASE = 'http://localhost:5173/'
const ok = (c, t) => { if (!c) throw new Error('FALLÓ: ' + t); console.log('✓ ' + t) }
;(async () => {
  const b = await chromium.launch(); const errores = []
  const p = await b.newPage({ viewport: { width: 1600, height: 950 } })
  p.on('pageerror', e => errores.push(String(e)))
  await p.goto(BASE); await p.waitForSelector('#usuario')
  await p.fill('#usuario', 'bodega'); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })
  await p.goto(BASE + '#/inventarios/componentes')
  await p.waitForSelector('text=Km (Hunter + sistema de flota) hasta', { timeout: 60000 })
  await p.click('button:has-text("Aceite")').catch(() => {})
  const fila = p.locator('tr:has-text("DP151")').first(); await fila.waitFor()
  const t = await fila.innerText()
  ok(/400[.,]900/.test(t) && !/401[.,]800/.test(t), 'km actual = odómetro real 400.900 (no el estimado 401.800): ' + t.replace(/\s+/g, ' ').slice(0, 160))
  ok(/\b600\b/.test(t), 'recorrido desde el cambio = 600 km (400.900 − 400.300)')
  if (process.argv[2]) await p.screenshot({ path: process.argv[2] })
  ok(!errores.length, 'sin errores de la página ' + errores.join(' | '))
  await b.close(); console.log('PRUEBA 123 OK')
})().catch(e => { console.error(e.message); process.exit(1) })
