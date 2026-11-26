// Prueba de la Fase 10 en el navegador: caja chica (gasto con XML que entra a bodega, tope, vale con rendición y reposición).
// Antes: reiniciar_bd.sh y preparar_fase10.sql.   Uso: node pruebas/prueba_fase10.cjs   · capturas en $SALIDA
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const fs = require('fs')
const SALIDA = process.env.SALIDA || '/tmp/capturas_fase10'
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
const XML = `<?xml version="1.0" encoding="UTF-8"?><factura id="comprobante"><infoTributaria><razonSocial>FERRETERIA EL PERNO</razonSocial><ruc>0991111222001</ruc><claveAcceso>2611202601099111122200110010010000004561234567811</claveAcceso><estab>001</estab><ptoEmi>002</ptoEmi><secuencial>000000456</secuencial></infoTributaria><infoFactura><fechaEmision>26/11/2026</fechaEmision><totalSinImpuestos>20.00</totalSinImpuestos><importeTotal>23.00</importeTotal></infoFactura></factura>`
fs.writeFileSync('/tmp/factura_caja.xml', XML)
let respuesta = ''

;(async () => {
  const nav = await chromium.launch()
  const errores = []
  const pc = await (await nav.newContext({ viewport: { width: 1440, height: 950 }, deviceScaleFactor: 1 })).newPage()
  pc.on('pageerror', e => errores.push(String(e)))
  pc.on('dialog', d => void d.accept(respuesta))
  const efectivo = async () => (await pc.locator('[data-efectivo]').innerText()).replace(/[^\d.,]/g, '')
  const esperarEfectivo = async v => { for (let i = 0; i < 40 && !(await efectivo()).startsWith(v); i++) await pc.waitForTimeout(100); return (await efectivo()).startsWith(v) }

  await ingresar(pc, 'compras')
  await pc.goto(BASE + '#/compras'); await pc.click('button:has-text("Caja chica")'); await pc.waitForSelector('[data-caja-chica]')
  ok((await efectivo()).startsWith('300'), 'la caja arranca con $300')

  // Insumo con XML: entra a bodega
  await pc.click('button:has-text("Registrar gasto")')
  await dlg(pc).locator('input[aria-label="XML de la factura"]').setInputFiles('/tmp/factura_caja.xml')
  await dlg(pc).locator('input[aria-label="Total pagado"]').evaluate(e => e.value).then(v => ok(v === '23', 'el XML llena el total'))
  await dlg(pc).locator('select[aria-label="Categoría"]').selectOption('Insumos')
  await dlg(pc).locator('input[aria-label="Detalle del gasto"]').fill('Grasa para el taller')
  await dlg(pc).locator('input[aria-label="Buscar artículo"]').fill('GRA01'); await dlg(pc).locator('button:has-text("GRASA MULTIUSO")').click()
  await dlg(pc).locator('input[aria-label="Cantidad"]').fill('2')
  await dlg(pc).locator('button:has-text("Guardar")').click(); await pc.waitForSelector('text=entró a bodega')
  ok(true, 'gasto de insumo registrado y entró a bodega')

  // Pasa el tope: por aprobar
  await pc.click('button:has-text("Registrar gasto")')
  await dlg(pc).locator('select[aria-label="Categoría"]').selectOption('Rescates')
  await dlg(pc).locator('input[aria-label="Detalle del gasto"]').fill('Grúa pequeña en ruta')
  await dlg(pc).locator('input[aria-label="Total pagado"]').fill('60')
  await dlg(pc).locator('text=queda por aprobar del maestro').waitFor(); ok(true, 'avisa que pasa el tope de $40')
  await dlg(pc).locator('button:has-text("Guardar")').click(); await pc.waitForSelector('text=espera la aprobación del maestro')

  // Vale de $50 al técnico; comprobante de $35; rinde con $15 de vuelto
  await pc.click('button:has-text("Entregar vale")')
  await dlg(pc).locator('select[aria-label="Técnico"]').selectOption({ index: 1 })
  await dlg(pc).locator('input[aria-label="Monto del vale"]').fill('50'); await dlg(pc).locator('input[aria-label="Motivo del vale"]').fill('Comprar pernos')
  await dlg(pc).locator('button:has-text("Entregar")').click(); await pc.waitForSelector('[data-vale]')
  ok(await esperarEfectivo('167'), 'efectivo: 300 − 23 − 60 − 50 = 167')
  await pc.click('[data-vale] button:has-text("+ Comprobante")')
  await dlg(pc).locator('select[aria-label="Categoría"]').selectOption('Repuestos menores')
  await pc.waitForTimeout(200); await dlg(pc).locator('label:has-text("Es repuesto o insumo") input').uncheck()
  await dlg(pc).locator('input[aria-label="Detalle del gasto"]').fill('Pernos'); await dlg(pc).locator('input[aria-label="Total pagado"]').fill('35')
  await dlg(pc).locator('button:has-text("Guardar")').click(); await pc.waitForSelector('text=Gasto registrado')
  await pc.click('[data-vale] button:has-text("Rendir")')
  ok(await dlg(pc).locator('input[aria-label="Vuelto"]').inputValue() === '15', 'propone el vuelto de $15')
  await dlg(pc).locator('button:has-text("Rendir")').last().click(); await pc.waitForSelector('text=Vale rendido')
  ok(await esperarEfectivo('182'), 'volvió el vuelto: efectivo 182')
  await foto(pc, 'caja_compras')

  // Sin aprobar el gasto de $60 no se pide reposición
  respuesta = 'Semana 48'
  await pc.click('button:has-text("Pedir reposición")'); await pc.waitForSelector('text=esperando la aprobación del maestro')
  ok(true, 'no deja pedir reposición con gastos por aprobar')
  await salir(pc)

  await ingresar(pc, 'admin'); await pc.goto(BASE + '#/compras/caja'); await pc.waitForSelector('[data-caja-chica]')
  await pc.click('[data-gasto] button:has-text("Aprobar")'); await pc.waitForSelector('text=Gasto aprobado')
  await pc.click('button:has-text("Pedir reposición")'); await pc.waitForSelector('[data-reposicion]')
  await pc.click('[data-reposicion] button:has-text("Aprobar")'); await pc.waitForSelector('text=Reposición aprobada')
  ok(true, 'el maestro aprueba el gasto y la reposición'); await foto(pc, 'caja_maestro')
  await salir(pc)

  await ingresar(pc, 'compras'); await pc.goto(BASE + '#/compras/caja'); await pc.waitForSelector('[data-reposicion]')
  const descarga = pc.waitForEvent('download'); await pc.click('[data-reposicion] button:has-text("Excel")'); await descarga; ok(true, 'liquidación en Excel')
  respuesta = 'CE-2026-100'
  await pc.click('[data-reposicion] button:has-text("Registrar dinero recibido")'); await pc.waitForSelector('text=Caja repuesta')
  ok(await esperarEfectivo('300'), 'la caja vuelve a $300'); await foto(pc, 'caja_repuesta')

  ok(errores.length === 0, 'sin errores de JavaScript' + (errores.length ? ': ' + errores.join(' | ') : ''))
  await nav.close()
  console.log('Fase 10: TODO OK · capturas en ' + SALIDA)
})().catch(e => { console.error(e.message); process.exit(1) })
