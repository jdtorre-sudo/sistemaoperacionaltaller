// Prueba de la Fase 12 en el navegador: ventas (descuento aprobado por el gerente), parados, cuadrilla, ficha, tablero del día y cartera.
// Antes: reiniciar_bd.sh y preparar_fase12.sql.   Uso: node pruebas/prueba_fase12.cjs   · capturas en $SALIDA
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const fs = require('fs')
const SALIDA = process.env.SALIDA || '/tmp/capturas_fase12'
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

  // ------------------------------------------------ Ventas: cotización con descuento
  await ingresar(pc, 'ventas'); await pc.click('[data-capsula="ventas"]'); await pc.waitForSelector('text=Ventas de servicios de mantenimiento')
  const menu = await pc.locator('nav').first().innerText()
  ok(menu.includes('Ventas') && menu.includes('Órdenes de trabajo') && !menu.includes('Cartera'), 'Ventas ve su módulo y las OT (060), no Cartera')
  await pc.click('button:has-text("Nueva cotización")')
  await dlg(pc).locator('button[title="Cliente nuevo"]').click()
  await dlg(pc).locator('input[aria-label="Nombre del cliente"]').fill('Juan Particular'); await dlg(pc).locator('button:has-text("Guardar")').click()
  await dlg(pc).locator('input[aria-label="Unidad del cliente"]').fill('Camión HINO GBA-1234')
  await dlg(pc).locator('button:has-text("Repuesto del kardex")').click(); await dlg(pc).locator('input[aria-label="Buscar"]').fill('LLA12'); await dlg(pc).locator('[data-item="LLA12"]').click()
  await dlg(pc).locator('button:has-text("Trabajo del catálogo")').click(); await dlg(pc).locator('input[aria-label="Buscar"]').fill('motor'); await dlg(pc).locator('[data-item]').first().click()
  await dlg(pc).locator('input[aria-label="Descuento 1"]').fill('20')
  await dlg(pc).locator('text=máx. 10,8 %').waitFor(); ok(await dlg(pc).locator('tr.bg-red-50').count() === 1, 'descuento de 20 % en llantas: pasa el máximo rentable (10,8 %)')
  await dlg(pc).locator('input[aria-label="Descuento 1"]').fill('5')
  await foto(pc, 'cotizacion')
  await dlg(pc).locator('button:has-text("Guardar")').click(); await pc.waitForSelector('text=Cotización guardada')
  await dlg(pc).locator('button:has-text("Enviar al cliente")').click(); await pc.waitForSelector('text=queda por aprobar')
  ok(true, 'con descuento queda por aprobar del maestro o gerente'); await salir(pc)

  await ingresar(pc, 'gerente'); await pc.goto(BASE + '#/ventas'); await pc.waitForSelector('text=esperando su aprobación')
  await pc.locator('[data-cotizacion]').first().click(); respuesta = 'Cliente nuevo'
  await dlg(pc).locator('button:has-text("Aprobar descuento")').click(); await pc.waitForSelector('text=Descuento aprobado')
  ok((await dlg(pc).innerText()).includes('margen'), 'el gerente aprueba y ve el margen'); await salir(pc)

  await ingresar(pc, 'ventas'); await pc.click('[data-capsula="ventas"]'); await pc.locator('[data-cotizacion]').first().click()
  await dlg(pc).locator('button:has-text("El cliente aceptó")').click(); await pc.waitForSelector('text=Aceptada por el cliente')
  const [fact] = await Promise.all([ctx.waitForEvent('page'), dlg(pc).locator('button:has-text("Formato para facturación")').click()])
  await fact.waitForSelector('text=SOLICITUD DE FACTURACIÓN'); ok(true, 'formato para facturación'); await fact.close()
  respuesta = '001-002-000004567'; await dlg(pc).locator('button:has-text("Registrar factura")').click(); await pc.waitForSelector('text=Factura registrada')
  ok(true, 'factura de Alpwin registrada')
  await dlg(pc).locator('button[data-finalizar]').click()
  await dlg(pc).locator('input[aria-label="Guía Syscompsa"]').fill('GR-778899'); await dlg(pc).locator('input[aria-label="Correo de descuento"]').fill('contabilidad@empresa.com')
  await dlg(pc).locator('label:has-text("Abrir mi correo") input').uncheck(); await dlg(pc).locator('button:has-text("Finalizar venta")').click()
  await pc.waitForSelector('[data-finalizada]:has-text("GR-778899")')
  ok((await pc.locator('[data-finalizada]').innerText()).includes('contabilidad@empresa.com'), 'venta finalizada con la guía de Syscompsa y el correo de descuento')
  ok((await pc.locator('[data-correo-ref]').innerText()).includes('GR-778899'), 'queda registrado el asunto del correo (se arma solo con la guía)')
  ok(await pc.locator('a:has-text("Reenviar correo de descuento")').getAttribute('href').then(h => h.startsWith('mailto:contabilidad%40empresa.com?subject=')), 'botón para reenviar el correo con el reporte'); await salir(pc)

  // ------------------------------------------------ Parados, ficha y cuadrilla (supervisor)
  await ingresar(pc, 'jefe'); await pc.goto(BASE + '#/flota/v/parados'); await pc.waitForSelector('button:has-text("Unidad parada")')
  await pc.click('button:has-text("Unidad parada")'); await dlg(pc).locator('#buscar-vehiculo').fill('DP176'); await dlg(pc).locator('button:has-text("DP176")').first().click()
  await dlg(pc).locator('select[aria-label="Categoría"]').selectOption('FRENOS'); await dlg(pc).locator('input[aria-label="Observación (qué tiene)"]').fill('Revestimiento de zapatas')
  await dlg(pc).locator('input[aria-label="Repuestos que faltan"]').fill('Zapatas traseras')
  await dlg(pc).locator('button:has-text("Guardar")').click(); await pc.waitForSelector('[data-parado="DP176"]')
  ok((await pc.locator('[data-parado="DP176"]').innerText()).includes('Zapatas traseras'), 'DP176 entra a la tabla de parados con sus repuestos'); await foto(pc, 'parados')
  await pc.goto(BASE + '#/flota/v/cuadrilla'); await pc.click('button:has-text("Por atacar (")'); await pc.waitForSelector('[data-pendiente="DP1034"]')
  await pc.check('input[aria-label="Elegir DP1034"]'); await pc.click('button:has-text("Armar recorrido")')
  await dlg(pc).locator('input[aria-label="Lugar"]').fill('Patio norte'); await dlg(pc).locator('button:has-text("Armar recorrido")').click(); await pc.waitForSelector('text=Recorrido armado')
  ok(true, 'recorrido armado'); await salir(pc)

  await ingresar(pc, 'control'); await pc.goto(BASE + '#/flota/v/cuadrilla'); await pc.waitForSelector('[data-recorrido]')
  await pc.click('button[aria-label="Revisar DP1034"]'); await dlg(pc).locator('button:has-text("Marcar todo OK")').click()
  await dlg(pc).locator('button:has-text("Siguiente")').click(); await dlg(pc).locator('button:has-text("Las demás OK")').click()
  await dlg(pc).locator('button:has-text("Siguiente")').click(); await dlg(pc).locator('button:has-text("Siguiente")').click()
  await dlg(pc).locator('button:has-text("Lista para asignación")').click(); await dlg(pc).locator('button:has-text("Guardar revisión")').click()
  await pc.waitForSelector('text=lista para asignación'); await pc.click('button:has-text("Listas para asignación (")'); await pc.waitForSelector('[data-lista="DP1034"]')
  ok(true, 'controlista revisa DP1034: queda lista para asignación'); await foto(pc, 'cuadrilla_listas'); await salir(pc)

  await ingresar(pc, 'jefe'); await pc.goto(BASE + '#/flota'); await pc.click('a:has-text("DP176")'); await pc.waitForSelector('[data-ficha]')
  ok((await pc.locator('[data-ficha]').innerText()).includes('Revestimiento de zapatas'), 'la ficha muestra la parada')
  await pc.goto(BASE + '#/tablero-dia'); await pc.waitForSelector('[data-fila-ot="DP176"]')
  ok((await pc.locator('[data-fila-ot="DP176"]').innerText()).includes('PARADO'), 'tablero del día: DP176 en atención y parada')
  await pc.selectOption('select[aria-label="Locación DP176"]', 'LAVADORA'); await pc.waitForFunction(() => document.querySelector('select[aria-label="Locación DP176"]')?.value === 'LAVADORA')
  await foto(pc, 'tablero_dia'); await salir(pc)

  // ------------------------------------------------ Cartera (gerente)
  await ingresar(pc, 'gerente'); await pc.goto(BASE + '#/cartera'); await pc.waitForSelector('[data-resumen-cartera]')
  ok((await pc.locator('[data-resumen-cartera]').innerText()).includes('203,50'), 'la factura del tercero entra sola: $203,50 con retenciones (en pendiente de gestión: no tiene OC)')
  await pc.goto(BASE + '#/cartera/documentos'); await pc.click('button:has-text("Pendiente de gestión")')
  await pc.waitForSelector('[data-factura="001-001-000777"] >> text=Falta OC')
  respuesta = 'OC-55'; await pc.click('[data-factura="001-001-000777"] button:has-text("Poner OC")'); await pc.waitForSelector('text=pasó a por pagar')
  ok(true, 'sin OC queda en pendiente de gestión; con la OC pasa a por pagar')
  await pc.click('button:has-text("Por pagar")'); await pc.check('input[aria-label="Elegir 001-001-000777"]')
  respuesta = new Date(Date.now() + 3 * 864e5).toLocaleDateString('es-EC', { day: '2-digit', month: '2-digit', year: 'numeric' })
  await pc.click('button:has-text("Programar pago")'); await pc.waitForSelector('text=Facturas programadas')
  await pc.goto(BASE + '#/cartera/planes'); await pc.click('button:has-text("Aprobar plan")'); await pc.waitForSelector('text=Plan aprobado')
  await pc.goto(BASE + '#/cartera/calendario'); await pc.waitForSelector('[data-calendario]'); await foto(pc, 'cartera_calendario')
  ok(true, 'programada, plan aprobado y en el calendario')

  ok(errores.length === 0, 'sin errores de JavaScript' + (errores.length ? ': ' + errores.join(' | ') : ''))
  await nav.close()
  console.log('Fase 12: TODO OK · capturas en ' + SALIDA)
})().catch(e => { console.error(e.message); process.exit(1) })
