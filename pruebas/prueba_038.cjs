// Prueba del 038 en el navegador: el maestro edita una cotización de venta aceptada (con motivo); ventas no puede.
// Antes: reiniciar_bd.sh y preparar_038.sql.   Uso: node pruebas/prueba_038.cjs
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const { execSync } = require('child_process')
const BASE = 'http://localhost:5173/'
const ok = (cond, texto) => { if (!cond) throw new Error('FALLÓ: ' + texto); console.log('✓ ' + texto) }
const sql = q => execSync(`psql -h /tmp/pgtest -p 55432 -U postgres -d taller -tAq -c "${q}"`).toString().trim()
const dlg = p => p.locator('[role=dialog]').last()
async function ingresar(p, u) { await p.goto(BASE); await p.waitForSelector('#usuario'); await p.fill('#usuario', u); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")'); await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' }) }
async function salir(p) { await p.evaluate(() => { localStorage.clear(); sessionStorage.clear() }); await p.goto(BASE + '#/'); await p.reload(); await p.waitForSelector('#usuario') }
;(async () => {
  const nav = await chromium.launch(); const errores = []
  const pc = await (await nav.newContext({ viewport: { width: 1366, height: 900 } })).newPage()
  pc.on('pageerror', e => errores.push(String(e)))
  const num = sql('select numero from ventas_cotizaciones'), antes = sql('select total from ventas_cotizaciones')
  await ingresar(pc, 'ventas'); await pc.goto(BASE + '#/ventas'); await pc.click(`[data-cotizacion="${num}"]`); await dlg(pc).locator('text=Formato para facturación').waitFor()
  ok(await pc.locator('[data-editar-maestro]').count() === 0, 'ventas no ve el botón de editar una cotización aceptada')
  await salir(pc); await ingresar(pc, 'admin'); await pc.goto(BASE + '#/ventas'); await pc.click(`[data-cotizacion="${num}"]`)
  await pc.click('[data-editar-maestro]'); await pc.waitForSelector('[data-edicion-maestro]')
  await dlg(pc).locator('input[aria-label="Cantidad 1"]').fill('2')
  await dlg(pc).locator('button:has-text("Guardar")').click(); await dlg(pc).locator('text=Escriba por qué edita').waitFor()
  ok(true, 'pide el motivo')
  await dlg(pc).locator('input[aria-label="Motivo del cambio"]').fill('El cliente pidió 2 unidades')
  await pc.screenshot({ path: '/tmp/capturas_038.png', fullPage: true })
  await dlg(pc).locator('button:has-text("Guardar")').click(); await pc.waitForSelector('[data-ediciones] >> text=El cliente pidió 2 unidades')
  ok(sql('select estado from ventas_cotizaciones') === 'aceptada' && Number(sql('select total from ventas_cotizaciones')) > Number(antes) * 1.9, 'el maestro la editó: sigue aceptada y con el total nuevo')
  ok(!errores.length, 'sin errores de JavaScript' + (errores.length ? ': ' + errores.join(' | ') : ''))
  await nav.close(); console.log('PRUEBA 038 EN NAVEGADOR OK')
})().catch(e => { console.error(e); process.exit(1) })
