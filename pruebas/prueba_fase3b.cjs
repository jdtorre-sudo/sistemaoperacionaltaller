// Prueba de la entrega 3b (bodega y repuestos en la OT) en el navegador, contra el entorno local simulado.
// Antes: reiniciar_bd.sh, prueba_importar_kardex.mjs <json> y preparar_fase3b.sql.
// Uso: node pruebas/prueba_fase3b.cjs   · capturas en $SALIDA (por defecto /tmp/capturas_fase3b)
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const fs = require('fs')
const SALIDA = process.env.SALIDA || '/tmp/capturas_fase3b'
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
const dialogo = p => p.locator('[role=dialog]')

;(async () => {
  const nav = await chromium.launch()
  const errores = []
  const pc = await (await nav.newContext({ viewport: { width: 1440, height: 900 }, deviceScaleFactor: 1 })).newPage()
  pc.on('pageerror', e => errores.push(String(e)))

  // ------------------------------------------------ Bodega: tablero de OT abiertas
  await ingresar(pc, 'bodega')
  await pc.click('nav a:has-text("Bodega")'); await pc.waitForSelector('text=Bodega · OT abiertas')
  await pc.waitForSelector('[data-ot]')
  ok(await pc.locator('[data-ot]').count() >= 1, 'tablero con las OT abiertas en tarjetas'); await foto(pc, 'tablero')
  await pc.locator('[data-ot]').filter({ hasText: 'DP176' }).first().click()
  await pc.waitForSelector('text=Repuestos e insumos (segmento 6)'); await pc.waitForSelector('text=Todavía no se han despachado')

  // Despacho 1: ATF al trabajo de kit de embrague → autollenado del componente
  await pc.click('button:has-text("Despachar repuesto")'); await pc.waitForSelector('text=Despachar repuesto ·')
  await dialogo(pc).locator('input[placeholder^="Escriba el código"]').fill('ATF')
  await dialogo(pc).locator('button').filter({ hasText: 'HIDRAULICO ATF' }).first().click()
  await dialogo(pc).locator('.etiqueta:has-text("Cantidad") + input').fill('2')
  await dialogo(pc).locator('.etiqueta:has-text("Técnico que retira") + select').selectOption({ label: /M01/ }).catch(async () => {
    const opt = await dialogo(pc).locator('.etiqueta:has-text("Técnico que retira") + select option').filter({ hasText: 'M01' }).first().getAttribute('value')
    await dialogo(pc).locator('.etiqueta:has-text("Técnico que retira") + select').selectOption(opt)
  })
  const trab = await dialogo(pc).locator('.etiqueta:has-text("Trabajo al que va") + select option').filter({ hasText: 'EMBRAGUE' }).first().getAttribute('value')
  await dialogo(pc).locator('.etiqueta:has-text("Trabajo al que va") + select').selectOption(trab)
  await pc.waitForSelector('text=detectado por el trabajo')
  ok(await dialogo(pc).locator('.etiqueta:has-text("Cambio kit de embrague") + select').inputValue() === 'COMPLETO', 'componente detectado por el trabajo: kit de embrague COMPLETO')
  await foto(pc, 'despachar')
  await dialogo(pc).locator('button:has-text("Despachar")').last().click()
  await pc.waitForSelector('text=Repuesto despachado'); await pc.waitForSelector('[role=dialog]', { state: 'detached' })
  ok(await pc.locator('tbody tr').filter({ hasText: 'HIDRAULICO ATF' }).count() === 1, 'línea 1 despachada y visible en el segmento 6')

  // Despacho 2: sin trabajo concreto → taller manual; sin técnico → avisa
  await pc.click('button:has-text("Despachar repuesto")'); await pc.waitForSelector('text=Despachar repuesto ·')
  await dialogo(pc).locator('input[placeholder^="Escriba el código"]').fill('CANDADO')
  await dialogo(pc).locator('[role=dialog] button, button').filter({ hasText: 'CANDADO' }).first().click()
  await dialogo(pc).locator('.etiqueta:has-text("Trabajo al que va") + select').selectOption('')
  await dialogo(pc).locator('button:has-text("Despachar")').last().click()
  await pc.waitForSelector('text=Elija el técnico que retira'); ok(true, 'exige el técnico que retira')
  const s01 = await dialogo(pc).locator('.etiqueta:has-text("Técnico que retira") + select option').filter({ hasText: 'S01' }).first().getAttribute('value')
  await dialogo(pc).locator('.etiqueta:has-text("Técnico que retira") + select').selectOption(s01)
  await dialogo(pc).locator('button:has-text("Despachar")').last().click()
  await pc.waitForSelector('text=Elija el trabajo al que va'); ok(true, 'sin trabajo exige el taller')
  await dialogo(pc).locator('.etiqueta:has-text("Taller") + select').selectOption('soldadura')
  await dialogo(pc).locator('button:has-text("Despachar")').last().click()
  await pc.waitForSelector('[role=dialog]', { state: 'detached' })
  ok(await pc.locator('tbody tr').filter({ hasText: 'CANDADO' }).count() === 1, 'línea 2 a soldadura sin trabajo concreto')
  await foto(pc, 'lineas')

  // Corregir cantidad de la línea 1 y devolución parcial
  await pc.locator('tbody tr').filter({ hasText: 'HIDRAULICO ATF' }).locator('button[title="Corregir"]').click()
  await dialogo(pc).locator('.etiqueta:has-text("Cantidad") + input').fill('3')
  await dialogo(pc).locator('button:has-text("Guardar corrección")').click(); await pc.waitForSelector('text=Línea corregida')
  await pc.waitForSelector('[role=dialog]', { state: 'detached' })
  await pc.locator('tbody tr').filter({ hasText: 'HIDRAULICO ATF' }).locator('button[title="Devolución a bodega"]').click()
  await dialogo(pc).locator('.etiqueta:has-text("Cantidad que regresa") + input').fill('1')
  await dialogo(pc).locator('.etiqueta:has-text("Motivo") + input').fill('Sobró un galón')
  await dialogo(pc).locator('button:has-text("Registrar devolución")').click(); await pc.waitForSelector('text=Devolución registrada')
  await pc.waitForSelector('text=1 devuelto')
  ok(true, 'corrección de cantidad y devolución parcial (3 − 1 devuelto)')
  // Anular la línea 2
  await pc.locator('tbody tr').filter({ hasText: 'CANDADO' }).locator('button[title="Corregir"]').click()
  await dialogo(pc).locator('button:has-text("Anular línea")').click()
  await pc.fill('input[placeholder^="Motivo de la anulación"]', 'Se registró por error'); await pc.click('button:has-text("Confirmar")')
  await pc.waitForSelector('text=Línea anulada'); ok(true, 'línea anulada con motivo')
  await foto(pc, 'despues_de_corregir')

  // ------------------------------------------------ Movimientos del kardex: la salida nació sola y no se corrige ahí
  await pc.goto(BASE + '#/inventarios/movimientos'); await pc.waitForSelector('text=Historial de movimientos')
  await pc.fill('input[placeholder="OT"]', 'OT-2026'); await pc.waitForTimeout(1000)
  ok(await pc.locator('tbody tr').filter({ hasText: 'HIDRAULICO ATF' }).count() >= 2, 'la salida y la devolución aparecen en el kardex con la OT')
  await foto(pc, 'kardex_con_ot')
  await pc.locator('tbody tr').filter({ hasText: 'Despacho a OT' }).first().click(); await pc.waitForSelector('text=Este movimiento es un despacho a la')
  ok(await dialogo(pc).locator('.etiqueta:has-text("Cantidad") + input').isDisabled(), 'el despacho a OT no se cambia desde Movimientos')
  await dialogo(pc).locator('.etiqueta:has-text("S3") + input').fill('S3-777')
  await dialogo(pc).locator('button').filter({ hasText: /^\s*Guardar\s*$/ }).click(); await pc.waitForSelector('text=S3 / E2 actualizados')
  ok(true, 'el S3 del despacho se completa desde Movimientos')

  // ------------------------------------------------ Maestro: costos en la OT; técnico: sin costos
  await salir(pc); await ingresar(pc, 'admin')
  await pc.goto(BASE + '#/ot'); await pc.waitForTimeout(800)
  await pc.locator('a, tr, button').filter({ hasText: 'DP176' }).first().click()
  await pc.waitForSelector('[data-segmento="6"]')
  if (!(await pc.locator('[data-segmento="6"]').getAttribute('open') !== null)) await pc.locator('[data-segmento="6"] summary').click()
  await pc.waitForSelector('text=Total repuestos'); ok(true, 'el maestro ve el costo de repuestos por taller en la OT')
  await pc.locator('[data-segmento="6"]').scrollIntoViewIfNeeded(); await foto(pc, 'ot_segmento6_maestro')
  ok(await pc.locator('[data-segmento="6"] >> text=S3 S3-777').count() === 1, 'la línea muestra el S3 completado')

  ok(errores.length === 0, 'sin errores de JavaScript' + (errores.length ? ': ' + errores.join(' | ') : ''))
  await nav.close(); console.log('Capturas en', SALIDA)
})().catch(e => { console.error(e); process.exit(1) })
