// Prueba 116: el plan de compra convierte los litros de la ficha a la unidad del kardex (galón) cuando la ficha no trae
// «cantidad en unidad del kardex», y usa el costo del kardex. Antes: reiniciar_bd.sh, preparar_fase13.sql y preparar_112.sql.
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const { execSync } = require('child_process')
const BASE = 'http://localhost:5173/'
const ok = (cond, texto) => { if (!cond) throw new Error('FALLÓ: ' + texto); console.log('✓ ' + texto) }
const sql = q => execSync('psql -h /tmp/pgtest -p 55432 -U postgres -d taller -Atq -v ON_ERROR_STOP=1', { input: q, stdio: ['pipe', 'pipe', 'pipe'] }).toString().trim()
const leer = async (p, cod) => {
  await p.goto(BASE + '#/compras/plan'); await p.waitForSelector('[data-tabla-plan]', { timeout: 90000 })
  for (const m of await p.locator('[data-mes-plan] option').evaluateAll(o => o.map(x => x.value))) {
    await p.selectOption('[data-mes-plan]', m); await p.waitForTimeout(600)
    const f = p.locator(`[data-linea-plan="${cod}"]`); if (await f.count()) return f
  }
  return null
}
;(async () => {
  const nav = await chromium.launch(); const errores = []
  const p = await (await nav.newContext({ viewport: { width: 1500, height: 1000 } })).newPage()
  p.on('pageerror', e => errores.push(String(e)))
  await p.goto(BASE); await p.waitForSelector('#usuario'); await p.fill('#usuario', 'admin'); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })
  let f = await leer(p, 'AC1540'); ok(!!f, 'el aceite AC1540 sale en el plan')
  const num = async (f, i) => Number((await f.locator('td').nth(i).innerText()).replace(/\./g, '').replace(',', '.')) || 0
  const conCant = await num(f, 2) + await num(f, 3)
  ok(await f.locator('[data-conversion]').count() === 0, 'con la cantidad en galones llena en la ficha no convierte nada')
  sql("update fichas_mantenimiento_items set cantidad_articulo = null where articulo_id = (select id from articulos where codigo = 'AC1540')")
  await p.evaluate(() => { try { sessionStorage.clear() } catch { /* */ } }); await p.reload()
  f = await leer(p, 'AC1540')
  const sinCant = await num(f, 2) + await num(f, 3)
  console.log(`  galones del mes: con la ficha llena ${conCant}, sin llenar ${sinCant}`)
  ok((await f.locator('[data-conversion]').innerText()).includes('galones'), 'sin la cantidad del kardex convierte litros → galones')
  ok(Math.abs(sinCant - conCant * (18 / 3.785) / 4.75) < 0.05 * conCant + 0.01, 'la cantidad queda en galones (18 L ≈ 4,76 gal por cambio), no en litros')
  ok(errores.length === 0, 'sin errores en la página ' + errores.join(' | '))
  await nav.close(); console.log('PRUEBA 116 OK')
})().catch(e => { console.error(e.message); process.exit(1) })
