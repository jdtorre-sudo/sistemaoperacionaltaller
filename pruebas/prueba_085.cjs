// Prueba 085: el km de cada cambio de componente sale solo de las lecturas del sistema de flota.
// Antes: reiniciar_bd.sh y preparar_085.sql (desde la carpeta del proyecto); Vite + simulador.
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const BASE = 'http://localhost:5173/'
const ok = (c, t) => { if (!c) throw new Error('FALLÓ: ' + t); console.log('✓ ' + t) }
;(async () => {
  const b = await chromium.launch(); const errores = []
  const p = await b.newPage({ viewport: { width: 1440, height: 950 } })
  p.on('pageerror', e => errores.push(String(e)))
  await p.goto(BASE); await p.waitForSelector('#usuario')
  await p.fill('#usuario', 'bodega'); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })
  await p.goto(BASE + '#/inventarios/componentes')
  await p.waitForSelector('text=Km (Hunter + sistema de flota) hasta', { timeout: 60000 })

  // Historial: el cambio sin km toma la lectura de ese día (400.300)
  await p.click('text=Historial de cambios'); await p.waitForSelector('text=cambio de prueba sin km')
  const fila = p.locator('tr:has-text("cambio de prueba sin km")')
  const t = await fila.innerText()
  ok(/400[.,]300\s*\(flota\)/.test(t), 'el cambio sin km toma el km del sistema de flota de ese día: ' + (t.match(/400[.,]\d+[^\t]*/) || [''])[0])

  // Al abrirlo, sugiere ese km y se puede usar
  await fila.click()
  await p.waitForSelector('[data-km-flota]')
  ok(/400[.,]300 km/.test(await p.locator('[data-km-flota]').innerText()), 'el formulario muestra el km del sistema de flota')
  await p.click('[data-km-flota] button:has-text("Usar")')
  ok(await p.inputValue('input[aria-label="Km del cambio"]') === '400300', 'con «Usar» se llena el km')
  // Cambiando la fecha a hoy sugiere la lectura de hoy
  await p.locator('[role=dialog] input[type=date]').fill( new Date(Date.now() - 5 * 3600e3).toISOString().slice(0, 10))
  ok(/400[.,]900 km/.test(await p.locator('[data-km-flota]').innerText()), 'con otra fecha sugiere la lectura de ese día (400.900)')
  await p.click('[role=dialog] button[aria-label="Cerrar"]')

  // Flota y km: km actual de cada unidad
  await p.click('text=Flota y km'); await p.waitForSelector('text=Días con km cargados')
  ok(/400[.,]900/.test(await p.locator('tr:has-text("DP151")').first().innerText()), 'Flota y km muestra el km actual de DP151 (400.900)')
  ok(await p.locator('text=Los km se actualizan solos').count() === 1, 'explica que los km llegan solos cada 5 minutos')
  await p.screenshot({ path: '/tmp/capturas_085.png', fullPage: true })
  ok(!errores.length, 'sin errores de JavaScript ' + errores.join(' | '))
  await b.close(); console.log('PRUEBA 085 (navegador) OK')
})().catch(e => { console.error(e); process.exit(1) })
