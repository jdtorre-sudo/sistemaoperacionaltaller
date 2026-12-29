// Prueba 123b: la bitácora (Maestros → Exportación y bitácora) muestra «Qué cambió» y busca por carro.
// Antes: reiniciar_bd.sh, luego:  update vehiculos set lectura_actual = lectura_actual + 250 where codigo = 'DC001';  Vite + simulador.
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const BASE = 'http://localhost:5173/'
const ok = (c, t) => { if (!c) throw new Error('FALLÓ: ' + t); console.log('✓ ' + t) }
;(async () => {
  const b = await chromium.launch(); const errores = []
  const p = await b.newPage({ viewport: { width: 1600, height: 950 } })
  p.on('pageerror', e => errores.push(String(e)))
  await p.goto(BASE); await p.waitForSelector('#usuario')
  await p.fill('#usuario', 'admin'); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForTimeout(2500)
  await p.goto(BASE + '#/maestros/exportacion'); await p.waitForSelector('[data-buscar-bitacora]', { timeout: 15000 })
  await p.fill('[data-buscar-bitacora]', 'DC001'); await p.click('button:has-text("Buscar")')
  await p.waitForSelector('text=Historial de «DC001»'); await p.waitForTimeout(1500)
  const filas = await p.locator('tbody tr').filter({ has: p.locator('[data-que-cambio]') }).allInnerTexts()
  ok(filas.length > 0 && filas.every(f => f.includes('vehiculos')), 'el buscador trae solo el historial del carro DC001 (' + filas.length + ' filas)')
  ok(filas.some(f => /km: .*→/.test(f)), 'la columna «Qué cambió» muestra el km antes → después')
  await p.screenshot({ path: process.env.CAPTURA || '/tmp/bitacora_123b.png' })
  await p.fill('[data-buscar-bitacora]', 'NOEXISTE99'); await p.click('button:has-text("Buscar")')
  await p.waitForSelector('text=No encontré ningún carro ni chofer'); ok(true, 'avisa si el carro no existe')
  ok(errores.length === 0, 'sin errores en la página ' + errores.join(' | '))
  await b.close(); console.log('PRUEBA 123b OK')
})().catch(e => { console.error(e.message); process.exit(1) })
