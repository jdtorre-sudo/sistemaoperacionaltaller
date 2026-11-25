// Prueba de la Fase 7 (módulo de compras) en el navegador.
// Antes: reiniciar_bd.sh y preparar_fase7.sql.   Uso: node pruebas/prueba_fase7.cjs   · capturas en $SALIDA
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const fs = require('fs')
const SALIDA = process.env.SALIDA || '/tmp/capturas_fase7'
fs.mkdirSync(SALIDA, { recursive: true })
const BASE = 'http://localhost:5173/'
let n = 0
const foto = async (p, nombre) => { n++; await p.screenshot({ path: `${SALIDA}/${String(n).padStart(2, '0')}_${nombre}.png`, fullPage: true }) }
const ok = (cond, texto) => { if (!cond) throw new Error('FALLÓ: ' + texto); console.log('✓ ' + texto) }
async function ingresar(p, usuario) {
  await p.goto(BASE); await p.waitForSelector('#usuario')
  await p.fill('#usuario', usuario); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })
}
async function salir(p) { await p.evaluate(() => { localStorage.clear(); sessionStorage.clear() }); await p.goto(BASE + '#/'); await p.reload(); await p.waitForSelector('#usuario') }
const dlg = p => p.locator('[role=dialog]').last()
async function cotizar(p, proveedor, precios) {
  await p.click('button:has-text("Agregar cotización")')
  await dlg(p).locator('.etiqueta:has-text("Proveedor") + select').selectOption({ label: proveedor })
  await dlg(p).locator('.etiqueta:has-text("Plazo") + input').fill('3')
  const inputs = dlg(p).locator('input[aria-label^="Precio"]')
  for (let i = 0; i < precios.length; i++) await inputs.nth(i).fill(precios[i])
  await dlg(p).locator('button:has-text("Guardar")').click(); await p.waitForSelector('text=Cotización guardada'); await p.waitForSelector('[role=dialog]', { state: 'detached' })
}

;(async () => {
  const nav = await chromium.launch()
  const errores = []
  const pc = await (await nav.newContext({ viewport: { width: 1440, height: 950 }, deviceScaleFactor: 1, acceptDownloads: true })).newPage()
  pc.on('pageerror', e => errores.push(String(e)))

  // ------------------------------------------------ Supervisor pide desde la OT
  await ingresar(pc, 'jefe')
  await pc.click('nav a:has-text("Órdenes de trabajo")'); await pc.waitForTimeout(800)
  await pc.locator('a, tr, button').filter({ hasText: 'DP176' }).first().click(); await pc.waitForSelector('[data-segmento="6"]')
  const s6 = pc.locator('[data-segmento="6"]'); if (await s6.getAttribute('open') === null) await s6.locator('summary').click()
  await s6.locator('button:has-text("Pedir compra")').click()
  await dlg(pc).locator('[data-linea="0"] input[aria-label="Artículo o descripción"]').fill('FIL01 · FILTRO DE ACEITE')
  await dlg(pc).locator('[data-linea="0"] input[aria-label="Cantidad"]').fill('4')
  await dlg(pc).locator('text=Artículo del kardex').waitFor(); ok(true, 'reconoce el artículo del kardex')
  await dlg(pc).locator('button:has-text("+ Agregar línea")').click()
  await dlg(pc).locator('[data-linea="1"] input[aria-label="Artículo o descripción"]').fill('Servicio de torno de volante')
  await dlg(pc).locator('[data-linea="1"] input[aria-label="Unidad"]').fill('SERV')
  await dlg(pc).locator('.etiqueta:has-text("justificación") + input').fill('No hay filtros en bodega')
  await foto(pc, 'pedir_desde_ot')
  await dlg(pc).locator('button:has-text("Enviar a compras")').click(); await pc.waitForSelector('text=Compra pedida')
  await pc.waitForSelector('[data-compras-ot] >> text=SC-2026-00001'); ok(true, 'la SC queda en el segmento 6 de la OT')
  ok(await pc.locator('select[aria-label="Estado de la OT"]').inputValue() === 'esperando_repuestos', 'la OT pasó a Esperando repuestos')
  await salir(pc)

  // ------------------------------------------------ Compras cotiza y elige (≤ $500)
  await ingresar(pc, 'compras')
  ok(await pc.locator('nav a:has-text("Inventarios")').count() === 0, 'compras no ve Inventarios')
  await pc.click('nav a:has-text("Compras")'); await pc.waitForSelector('[data-compra="SC-2026-00001"]')
  ok(await pc.locator('[data-compra="SC-2026-00001"] >> text=UNIDAD PARADA').count() === 1, 'marca la unidad parada')
  await pc.click('[data-compra="SC-2026-00001"]'); await pc.waitForSelector('text=Cuadro comparativo')
  await cotizar(pc, 'Repuestos El Sol', ['12', '300'])
  await cotizar(pc, 'Importadora Andina', ['11', '320'])
  await pc.waitForSelector('[data-cuadro] >> text=MÁS BARATA'); ok(true, 'cuadro comparativo con la más barata'); await foto(pc, 'cuadro_comparativo')
  await pc.locator('[data-cuadro] th').filter({ hasText: 'Repuestos El Sol' }).waitFor()
  const col = await pc.locator('[data-cuadro] thead th').allInnerTexts(), ix = col.findIndex(t => t.includes('Repuestos El Sol'))
  await pc.locator('[data-cuadro] tbody tr').last().locator('td').nth(ix - 1).locator('button:has-text("Elegir")').click()
  await pc.waitForSelector('text=Cotización elegida'); await pc.waitForSelector('text=APROBADA')
  ok(await pc.locator('text=compras, dentro del límite').count() === 1, 'aprobada por compras ($400,20 ≤ $500)')
  await pc.click('button:has-text("Registrar OC")')
  await dlg(pc).locator('.etiqueta:has-text("N.º de OC") + input').fill('5521')
  await dlg(pc).locator('button:has-text("Guardar")').click(); await pc.waitForSelector('text=OC registrada')
  await pc.waitForSelector('text=OC EMITIDA'); ok(true, 'OC de Alpwin registrada')
  // Compra grande: queda por aprobar
  await pc.goto(BASE + '#/compras'); await pc.click('button:has-text("Nueva solicitud")')
  await dlg(pc).locator('.etiqueta:has-text("Tipo") + select').selectOption('herramienta')
  await dlg(pc).locator('[data-linea="0"] input[aria-label="Artículo o descripción"]').fill('Soldadora MIG 250A')
  await dlg(pc).locator('button:has-text("Enviar a compras")').click(); await pc.waitForSelector('text=Solicitud registrada')
  await cotizar(pc, 'Importadora Andina', ['1200'])
  await pc.locator('[data-cuadro] button:has-text("Elegir")').click(); await pc.waitForSelector('text=queda esperando la aprobación')
  await pc.waitForSelector('text=POR APROBAR'); ok(true, 'más de $500 → espera al maestro')
  await pc.goto(BASE + '#/compras/indicadores'); await pc.waitForSelector('text=Compras abiertas')
  const [dl] = await Promise.all([pc.waitForEvent('download'), pc.click('button:has-text("Excel")')])
  ok(dl.suggestedFilename().endsWith('.xlsx'), 'indicadores a Excel'); await foto(pc, 'indicadores')
  await salir(pc)

  // ------------------------------------------------ El supervisor no aprueba; el maestro sí
  await ingresar(pc, 'jefe')
  await pc.goto(BASE + '#/compras'); await pc.click('button:has-text("Por aprobar")'); await pc.click('[data-compra="SC-2026-00002"]'); await pc.waitForSelector('text=Supera el límite')
  ok(await pc.locator('[data-bloque="3"] button:has-text("Aprobar")').count() === 0, 'el supervisor no ve el botón Aprobar')
  await salir(pc)
  await ingresar(pc, 'admin')
  await pc.click('nav a:has-text("Compras")'); await pc.waitForSelector('[data-compra="SC-2026-00002"]')
  ok(await pc.locator('[data-compra="SC-2026-00001"]').count() === 0, 'el maestro entra directo a las que esperan su aprobación')
  await pc.click('[data-compra="SC-2026-00002"]'); await pc.waitForSelector('text=La debe aprobar el maestro')
  await pc.click('[data-bloque="3"] button:has-text("Aprobar")'); await pc.waitForSelector('text=Compra aprobada')
  await pc.waitForSelector('text=APROBADA'); ok(true, 'el maestro aprueba la compra grande')
  await salir(pc)

  // ------------------------------------------------ Bodega recibe parcial → kardex
  await ingresar(pc, 'bodega')
  await pc.click('nav a:has-text("Compras")'); await pc.waitForSelector('[data-compra="SC-2026-00001"]')
  await pc.click('[data-compra="SC-2026-00001"]'); await pc.waitForSelector('button:has-text("Registrar recepción")')
  ok(await pc.locator('[data-bloque="2"]').count() === 0, 'bodega no ve los precios')
  await pc.click('button:has-text("Registrar recepción")')
  await dlg(pc).locator('.etiqueta:has-text("Factura") + input').fill('FAC-123')
  await dlg(pc).locator('input[aria-label^="Cantidad FILTRO"]').fill('3')
  await dlg(pc).locator('button:has-text("Recibir")').click(); await pc.waitForSelector('text=1 entrada(s) en el kardex')
  await pc.waitForSelector('text=RECIBIDO PARCIAL'); ok(true, 'recepción parcial con entrada en el kardex'); await foto(pc, 'recepcion')
  await pc.goto(BASE + '#/inventarios/movimientos'); await pc.waitForTimeout(1500)
  ok(await pc.locator('text=Compra SC-2026-00001').count() > 0, 'la entrada aparece en los movimientos del kardex')
  await salir(pc)

  // ------------------------------------------------ Técnico y usuarios
  await ingresar(pc, 'tecnico')
  ok(await pc.locator('nav a:has-text("Compras")').count() === 0, 'el técnico no ve Compras')
  await salir(pc)
  await ingresar(pc, 'admin'); await pc.goto(BASE + '#/maestros/usuarios'); await pc.waitForSelector('text=Ana Compras')
  ok(await pc.locator('option[value="compras"]').count() > 0, 'el rol Compras se puede asignar en Usuarios')
  ok(errores.length === 0, 'sin errores de JavaScript' + (errores.length ? ': ' + errores.join(' | ') : ''))
  await nav.close()
  console.log('Fase 7: TODO OK · capturas en ' + SALIDA)
})().catch(e => { console.error(e.message); process.exit(1) })
