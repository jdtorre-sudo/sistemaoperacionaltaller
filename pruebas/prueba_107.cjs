// Prueba 107: las consultas automáticas se detienen cuando la pantalla no está a la vista.
// Antes: reiniciar_bd.sh. Uso: node pruebas/prueba_107.cjs
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const BASE = 'http://localhost:5173/'
const ok = (cond, texto) => { if (!cond) throw new Error('FALLÓ: ' + texto); console.log('✓ ' + texto) }
;(async () => {
  const nav = await chromium.launch(); const errores = []; const pedidos = []
  const p = await (await nav.newContext({ viewport: { width: 1400, height: 900 } })).newPage()
  // permite simular "pestaña escondida" desde la prueba
  await p.addInitScript(() => {
    window.__oculta = false
    Object.defineProperty(document, 'visibilityState', { configurable: true, get: () => (window.__oculta ? 'hidden' : 'visible') })
  })
  p.on('pageerror', e => errores.push(String(e))); p.on('request', q => pedidos.push({ u: q.url(), t: Date.now() }))
  await p.goto(BASE); await p.waitForSelector('#usuario'); await p.fill('#usuario', 'admin'); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })
  await p.goto(BASE + '#/mensajes'); await p.waitForTimeout(3000)
  // a la vista: Mensajes consulta sola cada 10 s
  let desde = Date.now(); await p.waitForTimeout(22000)
  const vistos = pedidos.filter(r => r.t > desde && r.u.includes(':54321')).length
  ok(vistos >= 2, 'a la vista sigue actualizándose sola (' + vistos + ' pedidos en 22 s)')
  // escondida: no consulta nada
  await p.evaluate(() => { window.__oculta = true; document.dispatchEvent(new Event('visibilitychange')) })
  desde = Date.now(); await p.waitForTimeout(25000)
  const ocultos = pedidos.filter(r => r.t > desde && r.u.includes(':54321')).length
  ok(ocultos === 0, 'escondida no consulta la base (' + ocultos + ' pedidos en 25 s)')
  // al volver: se actualiza enseguida
  desde = Date.now()
  await p.evaluate(() => { window.__oculta = false; document.dispatchEvent(new Event('visibilitychange')) })
  await p.waitForTimeout(1500)
  const alVolver = pedidos.filter(r => r.t > desde && r.u.includes(':54321')).length
  ok(alVolver >= 1, 'al volver a mirarla se actualiza al instante (' + alVolver + ' pedidos)')
  ok(errores.length === 0, 'sin errores en la página ' + errores.join(' | '))
  await nav.close(); console.log('PRUEBA 107 OK')
})().catch(e => { console.error(e.message); process.exit(1) })
