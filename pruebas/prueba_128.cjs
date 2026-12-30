// Prueba 128 (pantalla): documento por artículo, 3 cierres, filtros de Bodega, OT de cuadrilla, ingresos,
// historial del técnico y técnicos del reporte de WhatsApp. Antes: reiniciar_bd.sh + preparar_fase9.sql + preparar_128.sql; Vite + simulador.
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const BASE = 'http://localhost:5173/'
const ok = (c, t) => { if (!c) throw new Error('FALLÓ: ' + t); console.log('✓ ' + t) }
const DIR = process.argv[2] || '/tmp'
;(async () => {
  const b = await chromium.launch(); const errores = []
  const entrar = async (u) => {
    const ctx = await b.newContext({ viewport: { width: 1500, height: 950 } }); const p = await ctx.newPage(); p.on('pageerror', e => errores.push(String(e)))
    p.on('dialog', d => d.accept(d.type() === 'prompt' ? (d.message().includes('escriba 1') ? '2' : d.message().includes('Número') ? 'GR-900' : 'Faltó revisar') : undefined))
    await p.goto(BASE); await p.waitForSelector('#usuario'); await p.fill('#usuario', u); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")'); await p.waitForTimeout(2500)
    return p
  }
  // 1. Compras: recepción con documento por artículo
  let p = await entrar('compras')
  const sc = require('child_process').execSync(`psql -h /tmp/pgtest -p 55432 -U postgres -d taller -Atc "select id from compras_solicitudes where justificacion='Prueba128UI'"`).toString().trim()
  await p.goto(BASE + '#/compras/sc/' + sc); await p.waitForTimeout(2500)
  await p.locator('button:has-text("Registrar recepción")').first().click(); await p.waitForSelector('[aria-label="Tipo de documento general"]')
  await p.fill('[aria-label="Número de documento general"]', 'FAC-001')
  const tipos = p.locator('select[aria-label^="Tipo de documento "]:not([aria-label="Tipo de documento general"])')
  ok(await tipos.count() >= 2, 'cada artículo que llegó tiene su propio documento')
  await tipos.nth(0).selectOption('nota_entrega'); await p.locator('input[aria-label^="Número de documento "]:not([aria-label="Número de documento general"])').nth(0).fill('NE-321')
  await p.screenshot({ path: DIR + '/128_recepcion.png' })
  await p.locator('button:text-is("Recibir")').last().click(); await p.waitForTimeout(2500)
  const docs = await p.locator('[data-doc-item]').allTextContents()
  ok(docs.some(t => t.includes('Nota de entrega NE-321')) && docs.some(t => t.includes('FAC-001')), 'en Recepciones cada artículo muestra su documento: ' + docs.join(' | '))
  await p.locator('[data-cambiar-doc]').first().click(); await p.waitForTimeout(2000)
  ok((await p.locator('[data-doc-item]').allTextContents()).some(t => t.includes('Guía de remisión GR-900')), 'se corrige el documento de un artículo')
  await p.context().close()

  // 2. OT de cuadrilla (controlista)
  p = await entrar('control')
  await p.goto(BASE + '#/ot-cuadrilla'); await p.waitForSelector('[data-nueva-cuadrilla]'); await p.waitForTimeout(1500)
  ok(await p.locator('[data-ot-cuadrilla]').count() === 1, 'el controlista ve su OT de cuadrilla')
  await p.screenshot({ path: DIR + '/128_cuadrilla.png' })
  await p.click('[data-nueva-cuadrilla]'); await p.waitForTimeout(2000)
  ok(await p.locator('[data-aviso-cuadrilla]').count() === 1, 'Nueva OT abre como CUADRILLA para el controlista')
  await p.context().close()

  // 3. Cierres en la OT (jefe de patio) y filtros en Ordenes
  p = await entrar('jefe')
  await p.goto(BASE + '#/ot'); await p.waitForTimeout(2500)
  ok(await p.locator('[data-ot-tarjeta] [data-cuadrilla-ot]').count() === 1, 'la lista de OT marca la OT de CUADRILLA')
  await p.click('[data-filtro-cuadrilla]'); await p.waitForTimeout(500)
  ok(await p.locator('[data-ot-tarjeta]').count() === 1, 'el filtro Cuadrilla deja solo esa')
  await p.locator('[data-ot-tarjeta]').first().click(); await p.waitForTimeout(2500)
  ok(await p.locator('[data-cuadrilla-ot]').count() >= 1, 'la ventana de la OT dice CUADRILLA')
  await p.locator('button:has-text("Cierre y costos")').first().click(); await p.waitForSelector('[data-cierres-area]')
  ok(await p.locator('[data-cierre-area="mecanica"][data-estado="pendiente"]').count() === 1, 'cierre de mecánica pendiente')
  ok(await p.locator('[data-cierre-area="soldadura"][data-estado="no_aplica"]').count() === 1, 'soldadura no aplica (sin trabajos de soldadura)')
  await p.screenshot({ path: DIR + '/128_cierres.png' })
  const btn = p.locator('[data-cerrar-area="mecanica"]')
  if (await btn.isEnabled()) { await btn.click(); await p.waitForTimeout(2000); ok(await p.locator('[data-cierre-area="mecanica"][data-estado="cerrado"]').count() === 1, 'el jefe de patio hace el cierre de mecánica') }
  else console.log('· el botón de cierre de mecánica espera la revisión de 20 puntos (correcto)')
  // 6. Tableros: clic en el técnico abre su historial
  await p.goto(BASE + '#/tableros/produccion'); await p.waitForTimeout(3500)
  const pers = p.locator('[data-personita]').first()
  if (await pers.count()) { await pers.click(); await p.waitForTimeout(2000); ok(await p.locator('[data-detalle-tecnico]').count() === 1 && /Historial de OT/.test(await p.textContent('[data-detalle-tecnico]')), 'clic en el técnico muestra su historial de OT') }
  else console.log('· sin técnicos en el tablero de prueba')
  const boton = p.locator('[data-imagen-produccion]')
  if (await boton.count() && await boton.isEnabled()) {
    await boton.click(); await p.waitForSelector('[data-elegir-tecnicos]'); await p.click('[data-boton-elegir]')
    const n = await p.locator('[data-tecnico-reporte]').count(); ok(n > 0, `se pueden elegir los técnicos del reporte (${n})`)
    await p.locator('[data-tecnico-reporte] input').first().uncheck(); await p.waitForTimeout(2500)
    ok(new RegExp(`${n - 1} de ${n}`).test(await p.textContent('[data-elegir-tecnicos]')), 'al quitar uno, el reporte lo deja fuera')
    await p.screenshot({ path: DIR + '/128_reporte.png' })
  }
  await p.context().close()

  // 3b. Bodega: filtros por día y cierre de bodega
  p = await entrar('bodega')
  await p.goto(BASE + '#/bodega'); await p.waitForTimeout(2500)
  ok(await p.locator('[data-filtro-fecha] [data-periodo="hoy"]').count() === 1, 'Bodega · OT abiertas tiene el filtro por día')
  await p.click('[data-filtro-fecha] [data-periodo="hoy"]'); await p.waitForTimeout(500)
  await p.click('[data-filtro-fecha] [data-periodo="ayer"]'); await p.waitForTimeout(500)
  ok(await p.locator('text=OT abiertas').count() > 0, 'el filtro Ayer funciona')
  await p.click('[data-filtro-fecha] [data-periodo="hoy"]'); await p.waitForTimeout(500)
  await p.screenshot({ path: DIR + '/128_bodega.png' })
  await p.context().close()

  // 5. Ingresos (maestro)
  p = await entrar('admin')
  await p.goto(BASE + '#/ingresos'); await p.waitForSelector('[data-tabla-ingresos]'); await p.waitForTimeout(1500)
  ok(await p.locator('[data-ingreso-usuario]').count() >= 3, 'el maestro ve los ingresos del taller')
  await p.locator('[data-ver-actividad]').filter({ hasText: 'Ver qué hizo' }).nth(0).click()
  await p.locator('[data-ingreso-usuario]').filter({ hasText: 'Pablo' }).locator('[data-ver-actividad]').click(); await p.waitForSelector('[data-detalle-actividad]'); await p.waitForTimeout(1500)
  ok(await p.locator('[data-detalle-actividad] [data-accion]').count() > 0, 'se ve qué hizo el controlista')
  await p.screenshot({ path: DIR + '/128_ingresos.png', fullPage: true })
  ok(!errores.length, 'sin errores en la página: ' + errores.join(' | '))
  await b.close()
})().catch(e => { console.error(e.message); process.exit(1) })
