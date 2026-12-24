// Prueba de pantalla de la Bitácora de cambios: solo el maestro la ve; buscar, filtrar y Excel.
// Antes: sh pruebas/reiniciar_bd.sh; Vite (5173) + simulador.
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const BASE = 'http://localhost:5173/'
const ok = (c, t) => { if (!c) throw new Error('FALLÓ: ' + t); console.log('✓ ' + t) }
async function ingresar(p, usuario) {
  await p.evaluate(() => { localStorage.clear(); sessionStorage.clear() }).catch(() => undefined)
  await p.goto(BASE + '#/'); await p.reload(); await p.waitForSelector('#usuario')
  await p.fill('#usuario', usuario); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })
}
;(async () => {
  const nav = await chromium.launch(); const errores = []
  const p = await nav.newPage({ viewport: { width: 1440, height: 1000 }, acceptDownloads: true })
  p.on('pageerror', e => errores.push(String(e)))

  await ingresar(p, 'admin')
  const caps = await p.$$eval('nav a', x => x.map(e => e.textContent.trim()))
  ok(caps.some(c => c.includes('Bitácora de cambios')), 'el maestro ve la cápsula Bitácora de cambios')
  await p.goto(BASE + '#/bitacora'); await p.waitForSelector('[data-cambio-bitacora]')
  const total = await p.$$eval('[data-cambio-bitacora]', x => x.length)
  ok(total > 50, `muestra todas las entregas (${total})`)
  const primero = await p.$eval('[data-dia-bitacora]', e => e.getAttribute('data-dia-bitacora'))
  const ultimo = await p.$$eval('[data-dia-bitacora]', x => x[x.length - 1].getAttribute('data-dia-bitacora'))
  ok(primero > ultimo, 'ordenada de la más nueva a la más antigua')

  await p.fill('[data-buscar-bitacora]', 'montacargas')
  const n1 = await p.$$eval('[data-cambio-bitacora]', x => x.length)
  ok(n1 > 0 && n1 < total, `el buscador filtra (${n1} con «montacargas»)`)
  await p.fill('[data-buscar-bitacora]', '')
  await p.click('[data-filtro-bitacora="quitado"]')
  const textos = await p.$$eval('[data-cambio-bitacora]', x => x.map(e => e.textContent))
  ok(textos.length > 0 && textos.every(t => t.includes('Se quitó')), `filtro «Se quitó» (${textos.length})`)

  const [d] = await Promise.all([p.waitForEvent('download'), p.click('[data-excel-bitacora]')])
  ok(d.suggestedFilename().includes('bitacora'), 'descarga el Excel')

  await ingresar(p, 'jefe')
  const caps2 = await p.$$eval('nav a', x => x.map(e => e.textContent.trim()))
  ok(!caps2.some(c => c.includes('Bitácora')), 'el supervisor no ve la cápsula')
  await p.goto(BASE + '#/bitacora'); await p.waitForTimeout(800)
  ok(!(await p.$('[data-cambio-bitacora]')) && !p.url().includes('bitacora'), 'el supervisor no puede abrirla por la dirección')

  ok(!errores.length, 'sin errores en la página ' + errores.join(' | '))
  await nav.close(); console.log('TODO OK')
})().catch(e => { console.error(e.message); process.exit(1) })
