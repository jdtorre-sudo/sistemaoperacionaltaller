// Prueba de la Fase 4 (terceros, control de calidad, acta de entrega con firmas, cierre y costos) en el navegador.
// Antes: reiniciar_bd.sh y preparar_fase4.sql.   Uso: node pruebas/prueba_fase4.cjs   · capturas en $SALIDA
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const fs = require('fs')
const SALIDA = process.env.SALIDA || '/tmp/capturas_fase4'
fs.mkdirSync(SALIDA, { recursive: true })
const BASE = 'http://localhost:5173/'
let n = 0
const foto = async (p, nombre) => { n++; await p.screenshot({ path: `${SALIDA}/${String(n).padStart(2, '0')}_${nombre}.png` }) }
const ok = (cond, texto) => { if (!cond) throw new Error('FALLÓ: ' + texto); console.log('✓ ' + texto) }
async function ingresar(p, usuario) {
  await p.goto(BASE); await p.waitForSelector('#usuario')
  await p.fill('#usuario', usuario); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })
}
async function salir(p) { await p.evaluate(() => { localStorage.clear(); sessionStorage.clear() }); await p.goto(BASE + '#/'); await p.reload(); await p.waitForSelector('#usuario') }
const dlg = p => p.locator('[role=dialog]').last()
const abrirSeg = async (p, n) => { const s = p.locator(`[data-segmento="${n}"]`); if (await s.getAttribute('open') === null) await s.locator('summary').click(); return s }
async function firmar(p, canvas) {
  await canvas.scrollIntoViewIfNeeded(); const b = await canvas.boundingBox(); await p.mouse.move(b.x + 20, b.y + 30); await p.mouse.down()
  for (let i = 1; i < 12; i++) await p.mouse.move(b.x + 20 + i * 15, b.y + 30 + (i % 2 ? 25 : -5))
  await p.mouse.up()
}

;(async () => {
  const nav = await chromium.launch()
  const errores = []
  const pc = await (await nav.newContext({ viewport: { width: 1440, height: 950 }, deviceScaleFactor: 1 })).newPage()
  pc.on('pageerror', e => errores.push(String(e)))
  await ingresar(pc, 'jefe')
  await pc.click('nav a:has-text("Órdenes de trabajo")'); await pc.waitForTimeout(800)
  await pc.locator('a, tr, button').filter({ hasText: 'DP176' }).first().click(); await pc.waitForSelector('[data-segmento="7"]')

  // ------------------------------------------------ Terceros
  const s7 = await abrirSeg(pc, 7)
  await s7.locator('button:has-text("Enviar trabajo a tercero")').click()
  await dlg(pc).locator('.etiqueta:has-text("Trabajo que se envía") + input').fill('Rectificar volante')
  const trab = await dlg(pc).locator('.etiqueta:has-text("Trabajo de la OT") + select option').nth(1).getAttribute('value')
  await dlg(pc).locator('.etiqueta:has-text("Trabajo de la OT") + select').selectOption(trab)
  await dlg(pc).locator('button:has-text("Guardar")').click(); await pc.waitForSelector('text=Trabajo de tercero agregado')
  for (const [i, monto] of [[0, '120'], [1, '95']]) {
    await s7.locator('button:has-text("Cotización")').click()
    const pid = await dlg(pc).locator('.etiqueta:has-text("Proveedor") + select option').nth(i + 1).getAttribute('value')
    await dlg(pc).locator('.etiqueta:has-text("Proveedor") + select').selectOption(pid)
    await dlg(pc).locator('.etiqueta:has-text("Subtotal") + input').fill(monto)
    await dlg(pc).locator('button:has-text("Agregar")').click(); await pc.waitForSelector('[role=dialog]', { state: 'detached' })
  }
  await pc.waitForSelector('text=MÁS BARATA'); ok(true, 'cuadro comparativo con la cotización más barata resaltada'); await foto(pc, 'cotizaciones')
  await s7.locator('tr').filter({ hasText: 'MÁS BARATA' }).locator('button:has-text("Aprobar")').click(); await pc.waitForSelector('text=Cotización aprobada')
  ok(true, 'cotización aprobada por el supervisor')
  await s7.locator('button:has-text("Seguimiento")').click()
  await dlg(pc).locator('.etiqueta:has-text("N.º de OC") + input').fill('OC-77')
  await dlg(pc).locator('.etiqueta:has-text("Fecha de salida") + input').fill('2026-11-20')
  await dlg(pc).locator('.etiqueta:has-text("Fecha de retorno") + input').fill('2026-11-22')
  await dlg(pc).locator('.etiqueta:has-text("N.º de factura") + input').fill('F-100')
  await dlg(pc).locator('.etiqueta:has-text("Valor facturado") + input').fill('130')
  await dlg(pc).locator('button:has-text("Guardar")').click(); await pc.waitForSelector('text=Seguimiento guardado')
  await pc.waitForSelector('[data-segmento="7"] >> text=Facturado'); ok(true, 'seguimiento: OC, salida, retorno y factura → Facturado')
  await pc.waitForSelector('text=La factura supera lo aprobado'); ok(true, 'aviso: la factura supera lo aprobado más que la tolerancia'); await foto(pc, 'tercero_facturado')

  // ------------------------------------------------ Control de calidad
  const qc = await abrirSeg(pc, 'QC')
  await qc.locator('button:has-text("Hacer control")').click()
  await dlg(pc).locator('button:has-text("Aprobar control")').click(); await pc.waitForSelector('text=todos los puntos deben estar OK')
  ok(true, 'no aprueba con puntos sin revisar')
  await dlg(pc).locator('button:has-text("Todo OK")').click(); await dlg(pc).locator('button:has-text("Aprobar control")').click()
  await pc.waitForSelector('text=Control de calidad aprobado'); await pc.waitForSelector('[data-qc="mecanica"] >> text=APROBADO'); ok(true, 'control de calidad de mecánica aprobado')

  // ------------------------------------------------ Cierre sin acta
  const cierre = await abrirSeg(pc, '✓')
  ok(await cierre.locator('button:has-text("Cerrar OT")').isDisabled(), 'no se puede cerrar sin el acta de entrega')
  await foto(pc, 'condiciones_cierre')

  // ------------------------------------------------ Acta de entrega con firmas
  const ae = await abrirSeg(pc, 'AE')
  await ae.locator('button:has-text("Registrar acta de entrega")').click()
  await dlg(pc).locator('.etiqueta:has-text("Km de salida") + input').fill('99150')
  await dlg(pc).locator('button').filter({ hasText: /^F$/ }).click()
  await dlg(pc).locator('button:has-text("Marcar todo OK")').click()
  await dlg(pc).locator('button:has-text("Firmar y guardar")').click(); await pc.waitForSelector('text=Faltan las firmas'); ok(true, 'el acta exige las dos firmas')
  const lienzos = dlg(pc).locator('canvas'); await firmar(pc, lienzos.nth(0)); await firmar(pc, lienzos.nth(1))
  await foto(pc, 'acta_firmas')
  await dlg(pc).locator('button:has-text("Firmar y guardar")').click(); await pc.waitForSelector('text=Acta de entrega registrada')
  await pc.waitForSelector('text=ACTA FIRMADA'); ok(await ae.locator('img[alt="Firma Recibe"]').count() === 1, 'acta firmada con las firmas guardadas')

  // ------------------------------------------------ Cierre
  pc.once('dialog', d => d.accept())
  await cierre.locator('button:has-text("Cerrar OT")').click(); await pc.waitForSelector('text=OT cerrada', { timeout: 15000 })
  await pc.waitForSelector('text=ENTREGADO / CERRADO'); ok(true, 'OT cerrada con todas las condiciones'); await foto(pc, 'ot_cerrada')

  // ------------------------------------------------ Maestro: costos; técnico: sin costos
  const urlOT = pc.url()
  await salir(pc); await ingresar(pc, 'admin')
  await pc.goto(urlOT); await pc.waitForSelector('[data-segmento="✓"]')
  await pc.waitForSelector('[data-costos]', { timeout: 15000 }); ok(await pc.locator('[data-costos] >> text=Total de la OT').count() === 1, 'el maestro ve los costos de la OT por taller')
  await pc.locator('[data-costos]').scrollIntoViewIfNeeded(); await foto(pc, 'costos')

  ok(errores.length === 0, 'sin errores de JavaScript' + (errores.length ? ': ' + errores.join(' | ') : ''))
  await nav.close(); console.log('Capturas en', SALIDA)
})().catch(e => { console.error(e); process.exit(1) })
