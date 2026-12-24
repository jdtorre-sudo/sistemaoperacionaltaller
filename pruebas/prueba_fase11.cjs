// Prueba de la Fase 11 en el navegador: líder de taller, pestañas, horas 1:20, bodega de soldadura, horas extras, nómina e impresión de la OT.
// Antes: reiniciar_bd.sh y preparar_fase11.sql.   Uso: node pruebas/prueba_fase11.cjs   · capturas en $SALIDA
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const fs = require('fs')
const SALIDA = process.env.SALIDA || '/tmp/capturas_fase11'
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
let respuesta = ''

;(async () => {
  const nav = await chromium.launch()
  const errores = []
  const ctx = await nav.newContext({ viewport: { width: 1440, height: 950 }, deviceScaleFactor: 1 })
  const pc = await ctx.newPage()
  pc.on('pageerror', e => errores.push(String(e)))
  pc.on('dialog', d => void d.accept(respuesta))

  // ------------------------------------------------ Líder de soldadura
  await ingresar(pc, 'lider')
  const menu = await pc.locator('nav, aside').first().innerText()
  ok(menu.includes('Soldadura') && !menu.includes('Mecánica') && menu.includes('Bodega de soldadura') && !menu.includes('Rescates'), 'el líder ve Soldadura y su bodega, no Mecánica ni Rescates')
  await pc.goto(BASE + '#/ambiente/mecanica'); await pc.waitForSelector('text=solo trabaja en ese ambiente'); ok(true, 'no entra al ambiente de mecánica')
  await pc.goto(BASE + '#/ambiente/soldadura'); await pc.locator('button:has-text("OT-")').first().click()
  await pc.waitForSelector('[role=tab]:has-text("Trabajos")'); ok(await pc.locator('[data-capsula]').count() > 0, 'pestaña Trabajos con las cápsulas')
  await pc.click('[role=tab]:has-text("Novedades e indicadores")'); await pc.waitForSelector('text=Resumen de trabajos registrados')
  ok(await pc.locator('[data-capsula]').count() === 0, 'pestaña Novedades e indicadores sin las cápsulas')
  ok(/\d+:\d\d h/.test(await pc.locator('text=Producción estándar').locator('..').innerText()), 'horas en formato 1:20')
  await foto(pc, 'lider_novedades')
  await pc.goto(BASE + '#/bodega-soldadura'); await pc.waitForSelector('text=Bodega de soldadura')
  ok(await pc.locator('[data-transferir-sold]').count() === 0, 'el líder no transfiere (lo hace bodega)')
  await salir(pc)

  // ------------------------------------------------ Bodega transfiere
  await ingresar(pc, 'bodega'); await pc.goto(BASE + '#/bodega-soldadura')
  // (101: la bodega de soldadura tiene su propio kardex; la transferencia entra como ingreso)
  await pc.click('[data-transferir-sold]'); await pc.fill('input[aria-label="Artículo de bodega matriz"]', 'ELE01'); await pc.click('[data-opcion-art="ELE01"]')
  await pc.fill('input[aria-label="Cantidad"]', '4'); await pc.click('[data-guardar-transferencia-sold]')
  await pc.click('text=Todos los artículos'); await pc.waitForSelector('[data-articulo="ELE01"]')
  ok((await pc.locator('[data-articulo="ELE01"] [data-saldo-sold]').innerText()).startsWith('4'), 'transferidos 4 a soldadura')
  await salir(pc)

  // ------------------------------------------------ Líder registra lo usado
  await ingresar(pc, 'lider'); await pc.goto(BASE + '#/bodega-soldadura'); await pc.waitForSelector('[data-articulo="ELE01"]')
  await pc.click('[data-articulo="ELE01"] button:has-text("Despachar")'); await dlg(pc).locator('select[aria-label="OT"]').selectOption({ index: 1 })
  await dlg(pc).locator('input[aria-label="Cantidad"]').fill('1'); await pc.click('[data-guardar-despacho-sold]')
  await pc.waitForFunction(() => /^3/.test(document.querySelector('[data-articulo="ELE01"] [data-saldo-sold]')?.textContent || ''))
  ok(true, 'el líder despacha 1 a la OT: quedan 3'); await foto(pc, 'bodega_soldadura')
  await salir(pc)

  // ------------------------------------------------ Supervisor registra horas extras (sugeridas por la asistencia)
  await ingresar(pc, 'jefe'); await pc.goto(BASE + '#/personal/horas_extras')
  // La marcación es de ayer: si hoy empieza un período nuevo (día de corte), se abre el rango desde ayer
  const ayer = new Date(Date.now() - 864e5 - 5 * 36e5).toISOString().slice(0, 10)
  await pc.locator('.etiqueta:has-text("Desde") + input').fill(ayer); await pc.waitForSelector('[data-sugerida="M01"]')
  ok((await pc.locator('[data-sugerida="M01"]').innerText()).includes('2:00'), 'sugiere 2:00 h por la marcación de salida')
  await pc.click('[data-sugerida="M01"] button:has-text("Registrar")'); await dlg(pc).locator('input[aria-label="Motivo"]').fill('Terminar embrague')
  await dlg(pc).locator('button:has-text("Guardar")').click(); await pc.waitForSelector('[data-he="M01"]')
  ok((await pc.locator('[data-he="M01"]').innerText()).includes('50 %'), 'registradas al 50 %, por validar')
  await salir(pc)

  // ------------------------------------------------ Maestro: valida, esquema de pago, nómina
  await ingresar(pc, 'admin'); await pc.goto(BASE + '#/personal/horas_extras'); await pc.locator('.etiqueta:has-text("Desde") + input').fill(ayer); await pc.waitForSelector('[data-he="M01"]')
  await pc.click('[data-he="M01"] button:has-text("Validar")'); await pc.waitForSelector('[data-he="M01"] >> text=Validada'); ok(true, 'el maestro valida las horas extras')
  await pc.goto(BASE + '#/nomina/esquema'); await pc.click('button[aria-label="Editar esquema M01"]')
  await dlg(pc).locator('input[aria-label="sueldo_base"]').fill('600'); await dlg(pc).locator('input[aria-label="bono_piso0"]').fill('105')
  await dlg(pc).locator('button:has-text("Guardar")').click(); await pc.waitForSelector('text=Esquema guardado')
  await pc.goto(BASE + '#/nomina'); await pc.locator('.etiqueta:has-text("Desde") + input').fill(ayer); await pc.click('button:has-text("Calcular nómina")'); await pc.waitForSelector('[data-linea="M01"]')
  const lin = await pc.locator('[data-linea="M01"]').innerText()
  ok(/PISO|BASE/.test(lin) && lin.includes('7,50'), 'nómina con piso y horas extras ($7,50 = 2 h × 2,50 × 1,5)')
  ok(await pc.locator('text=Costo hora hombre').count() > 0, 'muestra el costo de la hora hombre')
  await pc.click('button[aria-label="Editar M01"]'); await dlg(pc).locator('select[aria-label="Piso a mano"]').selectOption('PISO 1')
  await dlg(pc).locator('button:has-text("Guardar")').click(); await dlg(pc).locator('text=Escriba por qué').waitFor(); ok(true, 'piso a mano pide motivo')
  await dlg(pc).locator('.etiqueta:has-text("Motivo del piso") + input').fill('Revisión del jefe'); await dlg(pc).locator('button:has-text("Guardar")').click(); await pc.waitForSelector('text=Línea actualizada')
  const d = pc.waitForEvent('download'); await pc.click('button:has-text("Excel para RRHH")'); await d; ok(true, 'Excel para RRHH')
  await foto(pc, 'nomina')
  await pc.click('button:has-text("Cerrar nómina")'); await pc.waitForSelector('text=Nómina cerrada'); await pc.waitForSelector('button:has-text("Reabrir")'); ok(true, 'nómina cerrada')

  // ------------------------------------------------ Impresión de la OT
  await pc.goto(BASE + '#/ot'); await pc.locator('button:has-text("OT-")').first().click(); await pc.waitForSelector('[data-segmento]')
  await pc.click('[data-tab="✓"]'); await pc.waitForSelector('[data-segmento="✓"]')
  const [ventana] = await Promise.all([ctx.waitForEvent('page'), pc.click('button:has-text("Imprimir OT")')])
  await ventana.waitForLoadState(); await ventana.waitForSelector('.seg')
  const segs = await ventana.locator('.seg h2').allInnerTexts()
  ok(segs.length >= 8 && segs.some(s => /veh/i.test(s)) && segs.some(s => /observaciones de t/i.test(s)), `impresión por segmentos (${segs.length})`)
  await ventana.screenshot({ path: `${SALIDA}/${String(++n).padStart(2, '0')}_impresion_ot.png`, fullPage: true })

  ok(errores.length === 0, 'sin errores de JavaScript' + (errores.length ? ': ' + errores.join(' | ') : ''))
  await nav.close()
  console.log('Fase 11: TODO OK · capturas en ' + SALIDA)
})().catch(e => { console.error(e.message); process.exit(1) })
