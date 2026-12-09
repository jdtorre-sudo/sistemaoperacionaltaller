// Flota → Sistema de flota: el maestro genera la clave de la PC (se muestra una vez). Antes: reiniciar_bd.sh.
const { chromium } = require('playwright')
const BASE = 'http://localhost:5173/'
const ok = (c, t) => { if (!c) throw new Error('FALLÓ: ' + t); console.log('✓ ' + t) }
;(async () => {
  const nav = await chromium.launch(); const errores = []
  const p = await (await nav.newContext({ viewport: { width: 1440, height: 950 } })).newPage()
  p.on('pageerror', e => errores.push(String(e))); p.on('dialog', d => d.accept())
  await p.goto(BASE); await p.waitForSelector('#usuario')
  await p.fill('#usuario', 'admin'); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForTimeout(1500); await p.goto(BASE + '#/flota'); await p.waitForSelector('[data-sincronizacion-flota]')
  await p.click('[data-sincronizacion-flota] summary'); await p.waitForSelector('[data-clave-pc]')
  ok(await p.locator('[data-clave-pc] >> text=sin clave todavía').count() === 1, 'al inicio no hay clave')
  await p.click('button:has-text("Generar clave para la PC")')
  const clave = await p.locator('input[aria-label="Clave de la PC"]').inputValue()
  ok(clave.length >= 20, 'muestra la clave una sola vez (' + clave.length + ' caracteres)')
  ok(await p.locator('[data-clave-pc] >> text=todavía no ha enviado datos').count() === 1, 'dice que la PC todavía no envió datos')
  ok(!errores.length, 'sin errores de JavaScript ' + errores.join(' | '))
  console.log('Prueba 056 (pantalla): TODO OK'); await nav.close()
})().catch(e => { console.error(e.message); process.exit(1) })
