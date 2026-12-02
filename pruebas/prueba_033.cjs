// Prueba del 033 en el navegador: despacho de varios, salidas masivas Syscompsa, bodega de controlistas,
// proveedor en la reparación (nombre comercial), revisión del técnico, piezas entre unidades, rescates y buscador en celular.
// Antes: reiniciar_bd.sh y preparar_033.sql.   Uso: node pruebas/prueba_033.cjs   · capturas en $SALIDA
let chromium, devices
try { ({ chromium, devices } = require('playwright')) } catch { ({ chromium, devices } = require('/opt/node-tools/node_modules/playwright')) }
const fs = require('fs')
const { execSync } = require('child_process')
const SALIDA = process.env.SALIDA || '/tmp/capturas_033'
fs.mkdirSync(SALIDA, { recursive: true })
const BASE = 'http://localhost:5173/'
let n = 0, actual = null
const foto = async (p, nombre) => { n++; await p.screenshot({ path: `${SALIDA}/${String(n).padStart(2, '0')}_${nombre}.png`, fullPage: true }) }
const ok = (cond, texto) => { if (!cond) throw new Error('FALLÓ: ' + texto); console.log('✓ ' + texto) }
const sql = q => execSync(`psql -h /tmp/pgtest -p 55432 -U postgres -d taller -tAq -c "${q}"`).toString().trim()
async function ingresar(p, usuario) {
  await p.goto(BASE); await p.waitForSelector('#usuario')
  await p.fill('#usuario', usuario); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })
}
async function salir(p) { await p.evaluate(() => { localStorage.clear(); sessionStorage.clear() }); await p.goto(BASE + '#/'); await p.reload(); await p.waitForSelector('#usuario') }
const dlg = p => p.locator('[role=dialog]').last()

;(async () => {
  const nav = await chromium.launch()
  const errores = []
  const pc = await (await nav.newContext({ viewport: { width: 1440, height: 950 }, deviceScaleFactor: 1 })).newPage()
  actual = pc
  pc.on('pageerror', e => errores.push(String(e)))
  pc.on('dialog', d => d.accept(d.type() === 'prompt' ? 'Prueba' : undefined))

  // ------------------------------------------------ 1. Despachar varios repuestos de una vez
  await ingresar(pc, 'bodega')
  await pc.goto(BASE + '#/bodega'); await pc.click('[data-ot="OT-2026-00001"]'); await pc.click('button:has-text("Despachar varios")')
  await dlg(pc).locator('select[aria-label="Técnico que retira"]').selectOption({ index: 1 })
  await dlg(pc).locator('select[aria-label="Taller"]').selectOption('mecanica')
  await dlg(pc).locator('input[aria-label="Repuesto 1"]').fill('SAE15W40 · ACEITE SAE 15W40 (GL)'); await dlg(pc).locator('input[aria-label="Cantidad 1"]').fill('8')
  await dlg(pc).locator('input[aria-label="Repuesto 2"]').fill('PENETRANTE'); await dlg(pc).locator('input[aria-label="Cantidad 2"]').fill('2')
  await dlg(pc).locator('input[aria-label="Repuesto 3"]').fill('GUAIPE'); await dlg(pc).locator('input[aria-label="Cantidad 3"]').fill('3')
  ok(await dlg(pc).locator('input[aria-label="Repuesto 4"]').count() === 1, 'al llenar la última fila aparece otra vacía')
  await foto(pc, 'despacho_varios')
  await dlg(pc).locator('button:has-text("Despachar 3 repuesto")').click(); await pc.waitForSelector('text=3 repuesto(s) despachados')
  ok(sql("select count(*) from ot_repuestos where not anulado") === '3', 'tres líneas despachadas en un solo paso')

  // ------------------------------------------------ 2. Salidas masivas para el S3 del Syscompsa
  await pc.goto(BASE + '#/inventarios'); await pc.click('button:has-text("Movimientos")'); await pc.waitForSelector('text=Historial de movimientos')
  await pc.click('button:has-text("Salidas masivas Syscompsa")'); await pc.waitForSelector('[data-syscompsa]')
  const tabla = await pc.locator('[data-syscompsa]').innerText()
  ok(tabla.includes('SAE15W40') && tabla.includes('PENETRANTE') && !tabla.includes('GUAIPE'), 'solo salen los contables (el guaipe extracontable no)')
  ok(tabla.includes('DP176') && tabla.includes('PREVENTIVO') && tabla.includes('CORRECTIVO'), 'centro = la unidad; subcentro del artículo o del tipo de OT')
  await foto(pc, 'syscompsa')
  const [bajada] = await Promise.all([pc.waitForEvent('download'), pc.click('button:has-text("1. Descargar Excel")')])
  ok(/salidas_syscompsa_.*\.xlsx$/.test(bajada.suggestedFilename()), 'descarga el Excel con el formato')
  await dlg(pc).locator('input[aria-label="Número de S3"]').fill('S3-777'); await dlg(pc).locator('button:has-text("Poner el S3 a todas")').click()
  await pc.waitForSelector('text=No hay salidas contables sin S3')
  ok(sql("select count(*) from movimientos_inventario where s3 = 'S3-777'") === '2', 'las 2 salidas quedan con el S3 y ya no vuelven a salir')
  await dlg(pc).locator('button:has-text("Cerrar")').click()

  // ------------------------------------------------ 3. Bodega de controlistas: entregar
  await pc.goto(BASE + '#/bodega-controlistas'); await pc.waitForSelector('[data-bodega-controlistas]')
  await pc.click('button:has-text("Entregar desde bodega principal")')
  await dlg(pc).locator('input[aria-label="Buscar artículo"]').fill('SAE'); await dlg(pc).locator('button:has-text("ACEITE SAE")').click()
  await dlg(pc).locator('input[aria-label="Cantidad"]').fill('10'); await dlg(pc).locator('button:has-text("Guardar")').click()
  await pc.waitForSelector('[data-saldos-controlistas] [data-articulo="SAE15W40"]')
  ok(true, 'bodega entrega 10 a la bodega de controlistas')

  // ------------------------------------------------ 4. Reparación con proveedor por nombre comercial
  await pc.goto(BASE + '#/compras'); await pc.click('button:has-text("Nueva solicitud")')
  await dlg(pc).locator('[data-linea="0"] select[aria-label="Tipo de la línea"]').selectOption('reparacion')
  await dlg(pc).locator('input[aria-label="Proveedor"]').fill('truck')
  await pc.waitForSelector('[data-lista-proveedores] >> text=VERGARA OTTO LUGO'); ok(true, 'buscando “truck” aparece VERGARA OTTO LUGO')
  await dlg(pc).locator('[data-lista-proveedores] button').first().click(); await pc.waitForSelector('[data-proveedor-elegido] >> text=TRUCKING')
  await dlg(pc).locator('[data-linea="0"] input[aria-label="Artículo o descripción"]').fill('Alternador 24V')
  await dlg(pc).locator('.etiqueta:has-text("justificación") + input').fill('Reparar alternador')
  await foto(pc, 'reparacion_proveedor')
  await dlg(pc).locator('button:has-text("Enviar a compras")').click(); await pc.waitForSelector('text=Solicitud registrada')
  ok(sql("select count(*) from compras_solicitudes where proveedor_id = 'bbbbbbbb-3333-0000-0000-000000000001'") === '1', 'la solicitud de reparación queda con el proveedor')

  // ------------------------------------------------ 5. Piezas entre unidades (Flota)
  await salir(pc); await ingresar(pc, 'admin')
  await pc.goto(BASE + '#/flota'); await pc.click('button:has-text("Piezas entre unidades")'); await pc.click('button:has-text("Pasar una pieza")')
  const bus = dlg(pc).locator('#buscar-vehiculo')
  await bus.first().fill('DC014'); await dlg(pc).locator('button:has-text("DC014")').first().click()
  await dlg(pc).locator('#buscar-vehiculo').fill('DP176'); await dlg(pc).locator('button:has-text("DP176")').first().click()
  await dlg(pc).locator('input[aria-label="Pieza"]').fill('Motor de arranque'); await dlg(pc).locator('input[aria-label="Motivo"]').fill('DC014 está parada')
  await dlg(pc).locator('button:has-text("Registrar")').click(); await pc.waitForSelector('[data-pieza="MOTOR DE ARRANQUE"]')
  ok(sql("select count(*) from piezas_entre_unidades where estado = 'por_reponer' and orden_trabajo_id is not null") === '1', 'pieza por reponer, ligada a la OT abierta de la unidad que se repara')
  await foto(pc, 'piezas_entre_unidades')
  await pc.locator('[data-pieza="MOTOR DE ARRANQUE"] button:has-text("Repuesta")').click()
  await pc.waitForSelector('[data-pieza="MOTOR DE ARRANQUE"]', { state: 'detached' })
  ok(sql("select estado from piezas_entre_unidades") === 'repuesta', 'se marca como repuesta')

  // ------------------------------------------------ 6. Revisión de la unidad desde el usuario técnico
  await salir(pc); await ingresar(pc, 'tecnico')
  const ot = sql("select id from ordenes_trabajo where id_local = '33333333-0000-0000-0000-000000000033'")
  await pc.goto(BASE + '#/ot/' + ot); await pc.waitForSelector('[data-segmento="1"]')
  if (await pc.locator('[data-segmento="1"]').getAttribute('open') === null) await pc.click('[data-segmento="1"] summary')
  await pc.click('button:has-text("Hacer la revisión")')
  await dlg(pc).locator('button:has-text("Marcar todo OK")').click()
  await foto(pc, 'revision_tecnico')
  await dlg(pc).locator('button:has-text("Guardar revisión")').click(); await pc.waitForSelector('[role=dialog]', { state: 'detached' })
  ok(Number(sql(`select count(*) from ot_checklist where orden_trabajo_id = '${ot}'`)) > 0, 'el técnico guarda el checklist de la OT')
  ok(sql(`select revision_por is not null from ordenes_trabajo where id = '${ot}'`) === 't', 'queda quién hizo la revisión')

  // ------------------------------------------------ 7. Controlista: registra lo usado en una unidad
  await salir(pc); await ingresar(pc, 'control')
  await pc.goto(BASE + '#/bodega-controlistas'); await pc.click('button:has-text("Registrar lo usado en una unidad")')
  await dlg(pc).locator('input[aria-label="Buscar artículo"]').fill('SAE'); await dlg(pc).locator('button:has-text("ACEITE SAE")').click()
  await dlg(pc).locator('input[aria-label="Cantidad"]').fill('4')
  await dlg(pc).locator('#buscar-vehiculo').fill('DP176'); await dlg(pc).locator('button:has-text("DP176")').first().click()
  await pc.waitForSelector('[data-ot-controlista] >> text=OT-2026-00001'); ok(true, 'avisa que la unidad tiene OT abierta')
  await dlg(pc).locator('input[aria-label="Lugar"]').fill('Patio norte'); await dlg(pc).locator('button:has-text("Guardar")').click()
  await pc.waitForSelector('[role=dialog]', { state: 'detached' })
  ok(sql("select sum(case tipo when 'transferencia' then cantidad else -cantidad end) from bodega_controlistas where not anulado").startsWith('6'), 'quedan 6 en la bodega de controlistas')
  await foto(pc, 'controlistas')

  // ------------------------------------------------ 8. Celular: buscador de artículos para registrar una salida
  const cel = await (await nav.newContext({ ...devices['iPhone 13'] })).newPage()
  cel.on('pageerror', e => errores.push(String(e)))
  await ingresar(cel, 'bodega')
  await cel.goto(BASE + '#/inventarios'); await cel.click('button:has-text("Movimientos")'); await cel.waitForSelector('text=Historial de movimientos')
  await cel.click('button:has-text("Salida con formulario")')
  const campo = cel.locator('[role=dialog] input[data-lista], [role=dialog] input[list="dlArticulos"]').first()
  await campo.tap(); await campo.fill('pene')
  await cel.waitForSelector('[data-lista-movil] >> text=PENETRANTE'); ok(true, 'en el celular se despliega la lista al escribir')
  await foto(cel, 'celular_lista')
  await cel.locator('[data-lista-movil] button').first().tap()
  ok((await campo.inputValue()).includes('PENETRANTE'), 'al tocar una opción se llena el campo')

  ok(!errores.length, 'sin errores de JavaScript' + (errores.length ? ': ' + errores.join(' | ') : ''))
  await nav.close()
  console.log('PRUEBA 033 EN NAVEGADOR OK')
})().catch(async e => { console.error(e); if (actual) await actual.screenshot({ path: `${SALIDA}/ERROR.png`, fullPage: true }).catch(() => {}); process.exit(1) })
