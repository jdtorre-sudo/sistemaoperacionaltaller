// Prueba del manual: cada rol ve sus fichas; el maestro filtra por rol, ve el manual maestro e imprime.
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const fs = require('fs')
const SALIDA = process.env.SALIDA || '/tmp/capturas_manual'
fs.mkdirSync(SALIDA, { recursive: true })
const BASE = 'http://localhost:5173/'
const ok = (cond, texto) => { if (!cond) throw new Error('FALLÓ: ' + texto); console.log('✓ ' + texto) }
async function ingresar(p, usuario) {
  await p.goto(BASE); await p.waitForSelector('#usuario')
  await p.fill('#usuario', usuario); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })
}
async function salir(p) { await p.evaluate(() => { localStorage.clear(); sessionStorage.clear() }); await p.goto(BASE + '#/'); await p.reload(); await p.waitForSelector('#usuario') }
;(async () => {
  const nav = await chromium.launch(); const errores = []
  const ctx = await nav.newContext({ viewport: { width: 1280, height: 900 } }); const pc = await ctx.newPage(); pc.on('pageerror', e => errores.push(String(e)))
  await ingresar(pc, 'tecnico'); await pc.goto(BASE + '#/manual'); await pc.waitForSelector('[data-ficha-manual]')
  const t = await pc.locator('main, section').first().innerText()
  ok(t.includes('Mis trabajos y observaciones') && !t.includes('Nómina del taller') && !t.includes('Cartera por pagar'), 'el técnico ve sus fichas y no las de nómina o cartera')
  await pc.screenshot({ path: `${SALIDA}/01_tecnico.png`, fullPage: false }); await salir(pc)
  await ingresar(pc, 'admin'); await pc.goto(BASE + '#/manual'); await pc.waitForSelector('[data-ficha-manual]')
  await pc.click('button:has-text("Controlista")'); await pc.waitForSelector('[data-ficha-manual="cuadrilla"]')
  ok(await pc.locator('[data-ficha-manual="nomina"]').count() === 0, 'el maestro filtra el manual por rol (controlista)')
  const [imp] = await Promise.all([ctx.waitForEvent('page'), pc.click('button:has-text("Imprimir / PDF")')]); await imp.waitForSelector('text=MANUAL DE USUARIO'); ok((await imp.content()).includes('Controlista'), 'imprime el manual del controlista'); await imp.close()
  await pc.click('button:has-text("Manual maestro")'); await pc.waitForSelector('[data-manual-maestro] h2')
  ok((await pc.locator('[data-manual-maestro]').innerText()).includes('Historia de decisiones'), 'manual maestro dentro del sistema')
  await pc.screenshot({ path: `${SALIDA}/02_maestro.png` })
  await salir(pc); await ingresar(pc, 'proveedor'); await pc.goto(BASE + '#/manual'); await pc.waitForSelector('[data-ficha-manual="portal"]'); ok(true, 'el proveedor ve su ficha')
  ok(errores.length === 0, 'sin errores de JavaScript' + (errores.length ? ': ' + errores.join(' | ') : ''))
  await nav.close(); console.log('Manual: TODO OK')
})().catch(e => { console.error(e.message); process.exit(1) })
