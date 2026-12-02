// Prueba de las fotos en los módulos (con el servidor simulado, que guarda en disco como lo haría Google Drive).
// Antes: reiniciar_bd.sh y preparar_fase9.sql.   Uso: node pruebas/prueba_fotos.cjs
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const fs = require('fs')
const SALIDA = process.env.SALIDA || '/tmp/capturas_fotos'
fs.mkdirSync(SALIDA, { recursive: true })
const BASE = 'http://localhost:5173/'
const ok = (cond, texto) => { if (!cond) throw new Error('FALLÓ: ' + texto); console.log('✓ ' + texto) }
async function ingresar(p, usuario) {
  await p.goto(BASE); await p.waitForSelector('#usuario')
  await p.fill('#usuario', usuario); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })
}
async function salir(p) { await p.evaluate(() => { localStorage.clear(); sessionStorage.clear() }); await p.goto(BASE + '#/'); await p.reload(); await p.waitForSelector('#usuario') }
const dlg = p => p.locator('[role=dialog]').last()
;(async () => {
  const nav = await chromium.launch(); const errores = []
  const pc = await (await nav.newContext({ viewport: { width: 1280, height: 900 } })).newPage(); pc.on('pageerror', e => errores.push(String(e)))
  await pc.goto(BASE); await pc.screenshot({ path: `${SALIDA}/foto.png` }); const FOTO = `${SALIDA}/foto.png`
  // Bodega: foto del repuesto retirado al despachar
  await ingresar(pc, 'bodega'); await pc.goto(BASE + '#/bodega'); await pc.click('[data-ot="OT-2026-00001"]'); await pc.waitForSelector('button:has-text("Un repuesto")')
  await pc.click('button:has-text("Un repuesto")'); await dlg(pc).locator('input[placeholder^="Escriba el código"]').fill('FIL09'); await dlg(pc).locator('button:has-text("FILTRO DE AIRE")').click()
  await dlg(pc).locator('.etiqueta:has-text("Técnico que retira") + select').selectOption({ index: 1 }); await dlg(pc).locator('.etiqueta:has-text("Taller") + select').selectOption('mecanica')
  await dlg(pc).locator('input[aria-label="Foto del repuesto retirado"]').setInputFiles(FOTO); await dlg(pc).locator('text=lista (').waitFor()
  await dlg(pc).locator('button:has-text("Despachar")').last().click(); await pc.waitForSelector('text=Repuesto despachado')
  await pc.waitForSelector('[data-fotos="retirado"] img'); ok(true, 'la foto del repuesto retirado se sube y se ve en la OT')
  await salir(pc)
  // Compras: fotos de la solicitud
  await ingresar(pc, 'compras'); await pc.goto(BASE + '#/compras'); await pc.click('button:has-text("Nueva solicitud")')
  await dlg(pc).locator('[data-linea="0"] select[aria-label="Tipo de la línea"]').selectOption('reparacion')
  await dlg(pc).locator('[data-linea="0"] input[aria-label="Artículo o descripción"]').fill('ALT01 · ALTERNADOR 24V')
  await dlg(pc).locator('.etiqueta:has-text("justificación") + input').fill('Reparar alternador para stock')
  await dlg(pc).locator('button:has-text("Enviar a compras")').click(); await pc.waitForSelector('[data-fotos-compra]')
  await pc.locator('[data-fotos="envio"] input[type=file]').setInputFiles(FOTO); await pc.waitForSelector('[data-fotos="envio"] img'); ok(true, 'fotos del repuesto que se envía a reparar')
  // Caja chica: foto del comprobante
  await pc.goto(BASE + '#/compras/caja'); await pc.click('button:has-text("Registrar gasto")'); await dlg(pc).locator('select[aria-label="Categoría"]').selectOption('Movilización')
  await dlg(pc).locator('input[aria-label="Detalle del gasto"]').fill('Taxi'); await dlg(pc).locator('input[aria-label="Total pagado"]').fill('5'); await dlg(pc).locator('button:has-text("Guardar")').click(); await pc.waitForSelector('[data-gasto]')
  await pc.locator('[data-gasto] button[title="Foto del comprobante"]').first().click(); await dlg(pc).locator('input[type=file]').setInputFiles(FOTO); await dlg(pc).locator('img').waitFor(); ok(true, 'foto del comprobante de caja chica')
  await salir(pc)
  // Controlista: ficha del vehículo y parados
  await ingresar(pc, 'control'); await pc.goto(BASE + '#/flota'); await pc.locator('a:has-text("DP176")').first().click(); await pc.waitForSelector('[data-ficha]')
  await pc.locator('[data-fotos="unidad"] input[type=file]').setInputFiles(FOTO); await pc.waitForSelector('[data-fotos="unidad"] img'); ok(true, 'fotos en la ficha del vehículo')
  await pc.screenshot({ path: `${SALIDA}/ficha.png` })
  ok(errores.length === 0, 'sin errores de JavaScript' + (errores.length ? ': ' + errores.join(' | ') : ''))
  await nav.close(); console.log('Fotos: TODO OK')
})().catch(e => { console.error(e.message); process.exit(1) })
