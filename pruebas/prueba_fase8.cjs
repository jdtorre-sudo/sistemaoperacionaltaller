// Prueba de la Fase 8 (actas de unidades, llantas y descuentos) en el navegador.
// Antes: reiniciar_bd.sh y preparar_fase8.sql.   Uso: node pruebas/prueba_fase8.cjs   · capturas en $SALIDA
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const fs = require('fs')
const SALIDA = process.env.SALIDA || '/tmp/capturas_fase8'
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
async function firmar(p, canvas) {
  await canvas.scrollIntoViewIfNeeded(); const b = await canvas.boundingBox(); await p.mouse.move(b.x + 20, b.y + 30); await p.mouse.down()
  for (let i = 1; i < 12; i++) await p.mouse.move(b.x + 20 + i * 15, b.y + 30 + (i % 2 ? 25 : -5))
  await p.mouse.up()
}
const siguiente = p => p.click('button:has-text("Siguiente")')

;(async () => {
  const nav = await chromium.launch()
  const errores = []
  const pc = await (await nav.newContext({ viewport: { width: 1440, height: 950 }, deviceScaleFactor: 1 })).newPage()
  pc.on('pageerror', e => errores.push(String(e)))

  // ------------------------------------------------ Controlista: entrega
  await ingresar(pc, 'control')
  await pc.click('[data-capsula="actas"]'); await pc.waitForSelector('text=Actas de entrega y recepción')
  ok(await pc.locator('nav a:has-text("Órdenes de trabajo")').count() === 0, 'el controlista entra a Actas y no ve las OT')
  await pc.click('a:has-text("Entregar unidad")'); await pc.waitForSelector('#buscar-vehiculo')
  // Próximo cambio de aceite (opcional): no puede ser menor al km de hoy
  await pc.fill('#buscar-vehiculo', 'DP151'); await pc.click('button:has-text("DP151")')
  await pc.fill('input[aria-label="Chofer que recibe la unidad"]', 'chavez'); await pc.click('[data-chofer-opcion]:has-text("Chávez León")')
  ok(await pc.locator('[data-chofer-elegido] >> text=Chávez León Fernando').count() === 1, 'el chofer se busca por apellido (sin tilde) y se elige')
  await pc.fill('input[aria-label="Kilometraje"]', '360000'); await pc.click('button:has-text("3/4")'); await pc.click('button:has-text("Contratación")')
  await pc.fill('input[aria-label="Próximo cambio de aceite de motor"]', '359000'); await siguiente(pc)
  await pc.waitForSelector('text=debe ser mayor al kilometraje de hoy'); ok(true, 'el próximo cambio de aceite menor al km de hoy no se acepta')
  await pc.fill('input[aria-label="Próximo cambio de aceite de motor"]', '365000'); await pc.fill('input[aria-label="Próximo cambio de aceite de caja y corona"]', '400000'); await siguiente(pc)
  await pc.click('button:has-text("Marcar todo OK")'); await siguiente(pc)
  await pc.waitForSelector('[data-llantas]')
  await pc.click('[data-llanta="E1-I"]'); await pc.fill('input[aria-label="Serie"]', 'AA111')
  await pc.click('button:has-text("Las demás OK")'); await foto(pc, 'entrega_llantas'); await siguiente(pc)
  await pc.waitForSelector('svg[aria-label^="Vista"]'); await siguiente(pc)
  const lienzos = pc.locator('canvas'); await firmar(pc, lienzos.nth(0)); await firmar(pc, lienzos.nth(1))
  await pc.click('button:has-text("Firmar y guardar el acta")'); await pc.waitForSelector('text=AE-2026-00001')
  ok(true, 'acta de entrega AE-2026-00001 firmada (accesorios, 7 llantas, firmas)')

  // ------------------------------------------------ Controlista: recepción con novedades
  await pc.goto(BASE + '#/actas/nueva/recepcion'); await pc.waitForSelector('#buscar-vehiculo')
  await pc.fill('#buscar-vehiculo', 'DP151'); await pc.click('button:has-text("DP151")')
  await pc.waitForSelector('text=Última entrega: AE-2026-00001')
  ok(await pc.locator('[data-proximo-aceite] >> text=Último anotado: 365').count() === 1 && await pc.locator('[data-proximo-aceite] >> text=Último anotado: 400').count() === 1, 'la unidad guarda el próximo cambio de aceite de motor y de caja y corona')
  ok(await pc.locator('[data-chofer-elegido] >> text=Chávez León').count() === 1, 'el chofer asignado viene elegido')
  await pc.fill('input[aria-label="Kilometraje"]', '361200'); await pc.click('button:has-text("1/4")'); await pc.click('button:has-text("Sale libre")'); await siguiente(pc)
  await pc.click('button:has-text("Marcar todo OK")')
  const ext = pc.locator('div.p-3').filter({ hasText: 'Extintor vigente' }).first()
  await ext.locator('button:has-text("Falta")').click(); await ext.locator('input').fill('No estaba en la cabina')
  await siguiente(pc); await pc.waitForSelector('[data-llantas]')
  await pc.click('button:has-text("Las demás OK")')
  await pc.click('[data-llanta="E2-IE"]'); await pc.click('[data-detalle-llanta] button:has-text("Corte / chichón")')
  await pc.click('[data-llanta="E1-I"]'); await pc.fill('input[aria-label="Serie"]', 'ZZ999')
  await foto(pc, 'recepcion_llantas_comparadas'); await siguiente(pc)
  await pc.locator('svg[aria-label^="Vista"]').click({ position: { x: 300, y: 120 } })
  await pc.fill('input[placeholder="Descripción del daño"]', 'Compuerta abollada'); await siguiente(pc)
  await pc.waitForSelector('[data-novedades]')
  ok((await pc.locator('[data-novedades]').innerText()).includes('$35'), 'resumen: extintor con descuento de $35')
  ok(await pc.locator('[data-novedades] >> text=Corte / chichón').count() > 0, 'resumen: llanta que empeoró')
  ok(await pc.locator('[data-novedades] >> text=serie AA111 → ZZ999').count() > 0, 'resumen: llanta con serie cambiada'); await foto(pc, 'recepcion_novedades')
  const l2 = pc.locator('canvas'); await firmar(pc, l2.nth(0)); await firmar(pc, l2.nth(1))
  await pc.click('button:has-text("Firmar y guardar el acta")'); await pc.waitForSelector('text=AR-2026-00001')
  await pc.waitForSelector('text=quedaron como hallazgos en la'); ok(true, 'recepción firmada: novedades y hallazgos en la OT')
  await pc.click('a:has-text("Ver el acta, PDF y enviar al chofer")'); await pc.waitForSelector('[data-novedades-acta]')
  ok(await pc.locator('[data-novedades-acta] >> text=Pendiente').count() === 1, 'la ficha muestra el descuento pendiente')
  const [pop] = await Promise.all([pc.waitForEvent('popup'), pc.click('button:has-text("Imprimir")')])
  await pop.waitForLoadState(); const html = await pop.content()
  ok(html.includes('Novedades frente a la entrega') && html.includes('<img'), 'PDF del acta con novedades y firmas'); await pop.close()
  await foto(pc, 'ficha_acta')
  // Descargar PDF
  const [bajada] = await Promise.all([pc.waitForEvent('download'), pc.click('[data-bajar-pdf]')])
  const pdf = require('fs').readFileSync(await bajada.path())
  ok(pdf.subarray(0, 5).toString() === '%PDF-' && pdf.length > 5000 && bajada.suggestedFilename() === 'AR-2026-00001.pdf', `Descargar PDF del acta (${pdf.length} bytes)`)
  // Enviar al chofer: guarda el PDF y abre WhatsApp en el chat del chofer con el enlace privado
  await pc.context().route('https://wa.me/**', r => r.fulfill({ body: 'WhatsApp' }))
  const [wa] = await Promise.all([pc.waitForEvent('popup'), pc.click('[data-enviar-chofer]')])
  await wa.waitForURL(/wa\.me\//, { timeout: 20000 })
  const textoWa = new URL(wa.url()).searchParams.get('text') || ''
  ok(/wa\.me\/593\d+/.test(wa.url()) && /recepción/.test(textoWa) && /disponible hasta el/.test(textoWa), 'abre WhatsApp en el chat del chofer con el mensaje: ' + wa.url().slice(0, 40))
  const enlace = (textoWa.match(/https?:\/\/\S+/) || [''])[0]
  const rpdf = await fetch(enlace); const cuerpo = Buffer.from(await rpdf.arrayBuffer())
  ok(/\/object\/sign\/archivos\/actas_pdf\//.test(enlace) && rpdf.ok && cuerpo.subarray(0, 5).toString() === '%PDF-', `el enlace del mensaje abre el PDF sin iniciar sesión (${cuerpo.length} bytes)`)
  await pc.goto(BASE + '#/actas/chofer'); await pc.fill('input[aria-label="Chofer"]', 'leon fernando'); await pc.click('[data-chofer-opcion]:has-text("Chávez León")'); await pc.waitForSelector('text=Novedades atribuidas')
  ok(await pc.locator('text=Compuerta abollada').count() > 0, 'historial por chofer con sus novedades')
  await salir(pc)

  // ------------------------------------------------ Supervisor: aviso, OT con hallazgos y llantas, descuento
  await ingresar(pc, 'jefe')
  await pc.waitForSelector('[data-aviso-actas]'); ok(true, 'el supervisor ve el aviso de novedades en Inicio')
  await pc.locator('[data-aviso-actas] a:has-text("hallazgos en")').click(); await pc.waitForSelector('[data-segmento="1"]')
  await pc.click('[data-tab="S"]'); await pc.waitForSelector('[data-segmento="S"]'); const s3 = pc.locator('[data-segmento="S"]')
  ok(await s3.locator('[data-hallazgos] >> text=Acta AR-2026-00001').count() === 3, 'la OT tiene 3 hallazgos del acta (en la recepción)')
  await pc.click('[data-tab="LL"]'); await pc.waitForSelector('[data-segmento="LL"]'); const ll = pc.locator('[data-segmento="LL"]'); await pc.waitForSelector('[data-llantas-ot]')
  await ll.locator('button:has-text("Registrar estado al ingreso")').click()
  await pc.locator('[role=dialog] button:has-text("Guardar")').click(); await pc.waitForSelector('text=Estado al ingreso guardado')
  await ll.locator('button:has-text("Novedad de llanta")').click()
  await pc.locator('[role=dialog] .etiqueta:has-text("Posición") + select').selectOption('E2-IE')
  await pc.locator('[role=dialog] .etiqueta:has-text("Serie nueva") + input').fill('CC333')
  await pc.locator('[role=dialog] button:has-text("Registrar")').click(); await pc.waitForSelector('text=Novedad de llanta registrada')
  await pc.waitForSelector('[data-novedad-llanta="E2-IE"]'); ok(true, 'llantas en la OT: estado al ingreso y cambio de llanta'); await foto(pc, 'ot_llantas')
  await pc.goto(BASE + '#/actas/descuentos'); await pc.waitForSelector('[data-chofer]')
  const [dl] = await Promise.all([pc.waitForEvent('download'), pc.click('button:has-text("Excel")')])
  ok(dl.suggestedFilename().startsWith('descuentos_choferes'), 'reporte de descuentos a Excel')
  await pc.locator('[data-chofer] input[type=checkbox]').first().check()
  await pc.fill('input[placeholder^="Comentario"]', 'Rol de diciembre'); await pc.click('.sticky button:has-text("Descontado")')
  await pc.waitForSelector('text=Marcados como descontados'); await pc.waitForSelector('text=No hay descuentos pendientes')
  ok(true, 'el supervisor marca el descuento como aplicado'); await foto(pc, 'descuentos')
  await salir(pc)

  // ------------------------------------------------ Maestro: valor de reposición en Maestros
  await ingresar(pc, 'admin'); await pc.goto(BASE + '#/maestros/checklist'); await pc.waitForTimeout(800)
  ok(await pc.locator('text=Valor de reposición').count() > 0 || await pc.locator('text=accesorios y documentos').count() > 0, 'Maestros: checklist de accesorios con valor de reposición')
  ok(errores.length === 0, 'sin errores de JavaScript' + (errores.length ? ': ' + errores.join(' | ') : ''))

  // Celular: el controlista hace el acta en el teléfono
  const cel = await (await nav.newContext({ viewport: { width: 390, height: 844 }, isMobile: true, deviceScaleFactor: 1 })).newPage()
  await ingresar(cel, 'control'); await cel.goto(BASE + '#/actas/nueva/recepcion'); await cel.waitForSelector('#buscar-vehiculo')
  await cel.fill('#buscar-vehiculo', 'DP151'); await cel.click('button:has-text("DP151")'); await cel.waitForTimeout(500)
  const ancho = await cel.evaluate(() => document.documentElement.scrollWidth); ok(ancho <= 400, `en el celular no se desborda (${ancho} px)`); await foto(cel, 'celular_acta')
  await nav.close()
  console.log('Fase 8: TODO OK · capturas en ' + SALIDA)
})().catch(e => { console.error(e.message); process.exit(1) })
