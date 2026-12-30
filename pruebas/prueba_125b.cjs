// Prueba 125 (pantalla): Inventarios → Registro de componentes → Flota muestra el recuadro de Hunter y «Actualizar ahora».
// Antes: reiniciar_bd.sh + prueba_125.sql (deja una lectura y un carro no reconocido); Vite + simulador.
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const BASE = 'http://localhost:5173/'
const ok = (c, t) => { if (!c) throw new Error('FALLÓ: ' + t); console.log('✓ ' + t) }
;(async () => {
  const b = await chromium.launch(); const errores = []
  const p = await b.newPage({ viewport: { width: 1600, height: 950 } })
  p.on('pageerror', e => errores.push(String(e)))
  await p.goto(BASE); await p.waitForSelector('#usuario')
  await p.fill('#usuario', 'bodega'); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")'); await p.waitForTimeout(2500)
  await p.goto(BASE + '#/inventarios/componentes'); await p.waitForTimeout(4000)
  await p.locator('button', { hasText: /Flota/ }).first().click()
  await p.waitForSelector('[data-hunter-estado]', { timeout: 30000 })
  const t = await p.textContent('[data-hunter-estado]')
  ok(/funcionando/.test(t) && /Última lectura/.test(t), 'muestra que Hunter funciona y la última lectura')
  ok(/2 de 2 carros reconocidos/.test(t), 'dice cuántos carros reconoció')
  await p.click('[data-hunter-pedir]'); await p.waitForTimeout(1500)
  ok(/Pedido a Hunter/.test(await p.textContent('body')), '«Actualizar ahora» queda pedido')
  await p.screenshot({ path: process.argv[2] || '/tmp/hunter.png' })
  ok(!errores.length, 'sin errores en la página: ' + errores.join(' | '))
  await b.close()
})().catch(e => { console.error(e.message); process.exit(1) })
