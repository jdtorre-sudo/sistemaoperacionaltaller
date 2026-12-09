// Registro de componentes con el km que llega solo (054), sin reporte de Hunter.
// Antes: reiniciar_bd.sh y preparar_054.sql; servidor de pruebas (npm run dev) y Supabase simulado.
const { chromium } = require('playwright')
const BASE = 'http://localhost:5173/'
const ok = (cond, texto) => { if (!cond) throw new Error('FALLÓ: ' + texto); console.log('✓ ' + texto) }
;(async () => {
  const nav = await chromium.launch(); const errores = []
  const p = await (await nav.newContext({ viewport: { width: 1440, height: 950 } })).newPage()
  p.on('pageerror', e => errores.push(String(e)))
  await p.goto(BASE); await p.waitForSelector('#usuario')
  await p.fill('#usuario', 'bodega'); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForTimeout(1500); await p.goto(BASE + '#/inventarios/componentes')
  await p.waitForSelector('text=Km (Hunter + sistema de flota) hasta', { timeout: 60000 })
  const hasta = await p.locator('text=Km (Hunter + sistema de flota) hasta').textContent()
  ok(!/sin datos/.test(hasta), 'componentes tiene km sin reporte de Hunter: ' + hasta.trim())
  await p.click('text=Flota y km (Hunter)'); await p.waitForSelector('text=Días con km cargados')
  const dias = await p.locator('div:has(> :text("Días con km cargados"))').first().textContent()
  ok(/[3-9]/.test(dias), 'días con km desde el sistema de flota: ' + dias.trim())
  ok(!errores.length, 'sin errores de JavaScript ' + errores.join(' | '))
  console.log('Prueba 054: TODO OK'); await nav.close()
})().catch(e => { console.error(e.message); process.exit(1) })
