// Prueba 126 (pantalla): el botón «Ver en vivo (Hunter)» sale en la ficha del carro solo a quien puede verlo.
// Antes: reiniciar_bd.sh; Vite + simulador. (Vite no tiene /api/hunter_link: el clic debe avisar sin romper la página.)
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const BASE = 'http://localhost:5173/'
const ok = (c, t) => { if (!c) throw new Error('FALLÓ: ' + t); console.log('✓ ' + t) }
;(async () => {
  const b = await chromium.launch(); const errores = []
  const entrar = async u => {
    const p = await (await b.newContext({ viewport: { width: 1500, height: 900 } })).newPage(); p.on('pageerror', e => errores.push(String(e)))
    await p.goto(BASE); await p.waitForSelector('#usuario'); await p.fill('#usuario', u); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")'); await p.waitForTimeout(2500)
    await p.goto(BASE + '#/flota'); await p.waitForTimeout(2500)
    await p.locator('a', { hasText: /^DC001$/ }).first().click(); await p.waitForSelector('[data-ficha]', { timeout: 30000 })
    return p
  }
  let p = await entrar('admin')
  ok(await p.locator('[data-hunter-vivo]').count() === 1, 'el maestro ve «Ver en vivo (Hunter)» en la ficha del DC001')
  const [pop] = await Promise.all([p.waitForEvent('popup'), p.click('[data-hunter-vivo]')])
  await p.waitForTimeout(2500)
  ok(/No se pudo ver en vivo/.test(await p.textContent('body')), 'si no hay link, avisa (aquí no existe la función de Cloudflare)')
  ok(pop.isClosed(), 'la pestaña que se abrió se cierra si no hubo link')
  await p.screenshot({ path: process.argv[2] || '/tmp/vivo.png' })
  p = await entrar('bodega')
  ok(await p.locator('[data-hunter-vivo]').count() === 0, 'bodega no ve el botón')
  ok(!errores.length, 'sin errores en la página: ' + errores.join(' | '))
  await b.close()
})().catch(e => { console.error(e.message); process.exit(1) })
