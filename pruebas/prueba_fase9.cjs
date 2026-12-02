// Prueba de la Fase 9 en el navegador: bodega con aprobación, reparación con portal de proveedores y factura XML, rescates.
// Antes: reiniciar_bd.sh y preparar_fase9.sql.   Uso: node pruebas/prueba_fase9.cjs   · capturas en $SALIDA
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const fs = require('fs')
const SALIDA = process.env.SALIDA || '/tmp/capturas_fase9'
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
const XML = `<?xml version="1.0" encoding="UTF-8"?><autorizacion><estado>AUTORIZADO</estado><comprobante><![CDATA[<factura id="comprobante"><infoTributaria><razonSocial>IMPORTADORA DE REPUESTOS ANDINA</razonSocial><ruc>0995555666001</ruc><claveAcceso>2611202601099555566600110010010000001231234567811</claveAcceso><estab>001</estab><ptoEmi>001</ptoEmi><secuencial>000000123</secuencial></infoTributaria><infoFactura><fechaEmision>26/11/2026</fechaEmision><totalSinImpuestos>120.00</totalSinImpuestos><importeTotal>138.00</importeTotal></infoFactura></factura>]]></comprobante></autorizacion>`
fs.writeFileSync('/tmp/factura_prueba.xml', XML)

;(async () => {
  const nav = await chromium.launch()
  const errores = []
  const pc = await (await nav.newContext({ viewport: { width: 1440, height: 950 }, deviceScaleFactor: 1 })).newPage()
  pc.on('pageerror', e => errores.push(String(e)))

  // ------------------------------------------------ Bodega: saldo y corrección con aprobación
  await ingresar(pc, 'bodega')
  await pc.goto(BASE + '#/bodega'); await pc.click('[data-ot="OT-2026-00001"]'); await pc.waitForSelector('button:has-text("Un repuesto")')
  await pc.click('button:has-text("Un repuesto")'); await dlg(pc).locator('input[placeholder^="Escriba el código"]').fill('ALT01')
  await dlg(pc).locator('button:has-text("ALTERNADOR")').click()
  await dlg(pc).locator('.etiqueta:has-text("Técnico que retira") + select').selectOption({ index: 1 })
  await dlg(pc).locator('.etiqueta:has-text("Taller") + select').selectOption('mecanica')
  ok(await dlg(pc).locator('[data-foto-retirado]').count() === 1, 'espacio para la foto del repuesto retirado')
  await dlg(pc).locator('button:has-text("Despachar")').last().click(); await dlg(pc).locator('text=No hay saldo suficiente').waitFor()
  ok(true, 'no deja despachar un artículo con saldo 0'); await dlg(pc).locator('button:has-text("Cancelar")').click()
  await pc.locator('button[title="Corregir"]').first().click()
  await dlg(pc).locator('.etiqueta:has-text("Cantidad") + input').fill('1')
  await dlg(pc).locator('.etiqueta:has-text("Motivo de la corrección") + input').fill('Se despachó uno de más')
  await dlg(pc).locator('button:has-text("Guardar corrección")').click(); await pc.waitForSelector('text=Corrección enviada')
  await pc.waitForSelector('text=POR APROBAR'); ok(true, 'la corrección de bodega queda esperando aprobación'); await foto(pc, 'bodega_cambio_pendiente')
  await salir(pc)
  await ingresar(pc, 'admin'); await pc.goto(BASE + '#/bodega'); await pc.waitForSelector('[data-cambios-pendientes]')
  await pc.locator('[data-cambios-pendientes] button:has-text("Aprobar")').click(); await pc.waitForSelector('text=Cambio aprobado')
  ok(true, 'el maestro aprueba el cambio desde Bodega')
  await salir(pc)

  // ------------------------------------------------ Compras: servicio de reparación e invitación al proveedor
  await ingresar(pc, 'compras')
  await pc.goto(BASE + '#/compras'); await pc.click('button:has-text("Nueva solicitud")')
  await dlg(pc).locator('[data-linea="0"] select[aria-label="Tipo de la línea"]').selectOption('reparacion')
  await dlg(pc).locator('[data-linea="0"] input[aria-label="Artículo o descripción"]').fill('ALT01 · ALTERNADOR 24V')
  await dlg(pc).locator('.etiqueta:has-text("justificación") + input').fill('Reparar alternador para stock')
  await dlg(pc).locator('button:has-text("Enviar a compras")').click(); await pc.waitForSelector('text=Solicitud registrada')
  ok(await pc.locator('text=Orden de compra (Alpwin)').count() === 0, 'ya no está el bloque de OC (pasó a la factura)')
  await pc.waitForSelector('[data-fotos-compra]'); ok(true, 'espacio para fotos listo')
  await pc.click('button:has-text("Registrar envío")'); await dlg(pc).locator('.etiqueta:has-text("Guía") + input').fill('GR-001'); await dlg(pc).locator('button:has-text("Guardar")').click()
  await pc.waitForSelector('text=Envío registrado')
  await pc.click('button:has-text("Invitar proveedores")')
  { await dlg(pc).locator('[data-proveedor-invitar]').first().waitFor(); const todos = await dlg(pc).locator('[data-proveedor-invitar]').count()
    await dlg(pc).locator('input[aria-label="Buscar proveedor a invitar"]').fill('importa')
    const quedan = await dlg(pc).locator('[data-proveedor-invitar]').count()
    ok(quedan >= 1 && quedan < todos, `el buscador filtra los proveedores (${todos} → ${quedan})`) }
  await dlg(pc).locator('label:has-text("Importadora") input').check()
  await dlg(pc).locator('input[aria-label="Buscar proveedor a invitar"]').fill('')
  ok(await dlg(pc).locator('[data-invitados] >> text=Importadora').count() === 1, 'el elegido queda arriba aunque se cambie la búsqueda')
  await dlg(pc).locator('button:has-text("Invitar")').click(); await pc.waitForSelector('text=Invitaciones enviadas'); ok(true, 'reparación registrada, enviada e invitada al portal')
  const urlSC = pc.url()
  await salir(pc)

  // ------------------------------------------------ Proveedor: cotiza y envía una proforma propia
  await ingresar(pc, 'proveedor'); await pc.waitForSelector('text=Portal de proveedores')
  ok(await pc.locator('nav a').count() <= 3 && await pc.locator('nav a:has-text("Órdenes de trabajo")').count() === 0, 'el proveedor solo ve su portal')
  const bloqueo = await pc.evaluate(async () => {
    const k = Object.keys(localStorage).find(x => x.includes('auth')); const t = k ? JSON.parse(localStorage.getItem(k)).access_token : ''
    const r = await fetch('http://localhost:54321/rest/v1/ordenes_trabajo?select=numero', { headers: { apikey: 'x', Authorization: 'Bearer ' + t } }); return r.status
  })
  ok(bloqueo >= 400, `la API le niega las tablas del sistema (código ${bloqueo})`)
  await pc.locator('[data-invitacion] button:has-text("Cotizar")').first().click()
  await dlg(pc).locator('input[aria-label^="Precio"]').first().fill('120'); await dlg(pc).locator('.etiqueta:has-text("proforma") + input').fill('PRO-77')
  await dlg(pc).locator('button:has-text("Enviar cotización")').click(); await pc.waitForSelector('text=Cotización enviada')
  await pc.click('button:has-text("Enviar una proforma")')
  await dlg(pc).locator('.etiqueta:has-text("Qué cotiza") + input').fill('Reparación de bomba de agua')
  await dlg(pc).locator('[data-item="0"] input[aria-label="Descripción"]').fill('Reparación bomba de agua'); await dlg(pc).locator('[data-item="0"] input[aria-label="Precio unitario"]').fill('90')
  await dlg(pc).locator('button:has-text("Enviar proforma")').click(); await pc.waitForSelector('text=Proforma enviada')
  ok(true, 'el proveedor cotiza y envía una proforma propia'); await foto(pc, 'portal_proveedor')
  await salir(pc)

  // ------------------------------------------------ Compras: elige, recibe sin OC y registra la factura con XML + OC
  await ingresar(pc, 'compras'); await pc.goto(urlSC); await pc.waitForSelector('text=DESDE EL PORTAL')
  await pc.locator('[data-cuadro] button:has-text("Elegir")').click(); await pc.waitForSelector('text=APROBADA')
  await pc.click('button:has-text("Registrar recepción")'); await dlg(pc).locator('button:has-text("Recibir")').click(); await pc.waitForSelector('text=1 entrada(s) en el kardex')
  ok(true, 'aprobada y recibida sin OC: el alternador reparado entra al kardex')
  await pc.click('button:has-text("Registrar factura")'); await dlg(pc).locator('input[aria-label="XML de la factura"]').setInputFiles('/tmp/factura_prueba.xml')
  await dlg(pc).locator('[data-xml-leido]').waitFor(); ok((await dlg(pc).locator('.etiqueta:has-text("N.º de factura") + input').inputValue()) === '001-001-000000123', 'el XML llena número, fecha y valor')
  await dlg(pc).locator('.etiqueta:has-text("OC de Alpwin") + input').fill('OC-ALP-901'); await dlg(pc).locator('button:has-text("Guardar")').click()
  await pc.waitForSelector('text=Factura registrada'); await pc.waitForSelector('text=OC-ALP-901'); ok(true, 'factura con XML y OC de Alpwin en el mismo bloque'); await foto(pc, 'compra_factura_xml')
  await pc.goto(BASE + '#/compras/proformas'); await pc.waitForSelector('[data-proforma]')
  await pc.click('button:has-text("Vincular")'); await dlg(pc).locator('button:has-text("Vincular")').click(); await pc.waitForSelector('text=Proforma vinculada')
  ok(true, 'la proforma del proveedor crea la solicitud con su cotización')
  await pc.goto(BASE + '#/compras/por_facturar'); await pc.waitForSelector('[data-por-facturar]'); ok(true, 'tablero de pendiente por facturar'); await foto(pc, 'por_facturar')
  await salir(pc)

  // ------------------------------------------------ Rescate: supervisor, técnico, bodega
  await ingresar(pc, 'jefe'); await pc.goto(BASE + '#/rescates'); await pc.click('button:has-text("Nuevo rescate")')
  await dlg(pc).locator('#buscar-vehiculo').fill('DC001'); await dlg(pc).locator('button:has-text("DC001")').click()
  await dlg(pc).locator('.etiqueta:has-text("Dónde está") + input').fill('Vía a la Costa km 18')
  await dlg(pc).locator('.etiqueta:has-text("Qué reporta") + input').fill('No arranca')
  await dlg(pc).locator('button:has-text("M01")').click(); await dlg(pc).locator('button:has-text("Asignar rescate")').click()
  await pc.waitForSelector('[data-bitacora]'); ok(true, 'el supervisor asigna el rescate')
  await salir(pc)
  await ingresar(pc, 'tecnico'); await pc.click('nav a:has-text("Mis rescates")'); await pc.locator('[data-rescate]').first().click(); await pc.waitForSelector('[data-bitacora]')
  await pc.fill('textarea[aria-label="Qué pasó"]', 'Filtro de aire tapado'); await pc.click('button:has-text("Diagnóstico")'); await pc.click('button:has-text("Agregar a la bitácora")')
  await pc.waitForSelector('text=Filtro de aire tapado'); ok(true, 'el técnico escribe la bitácora desde su usuario'); await foto(pc, 'rescate_bitacora')
  await salir(pc)
  await ingresar(pc, 'bodega'); await pc.goto(BASE + '#/rescates'); await pc.locator('[data-rescate]').first().click(); await pc.waitForSelector('[data-repuestos-rescate]')
  await pc.click('[data-repuestos-rescate] button:has-text("Despachar")'); await dlg(pc).locator('input[placeholder^="Escriba"]').fill('FIL09'); await dlg(pc).locator('button:has-text("FILTRO DE AIRE")').click()
  await dlg(pc).locator('.etiqueta:has-text("Cantidad") + input').fill('2'); await dlg(pc).locator('button:has-text("Despachar")').last().click(); await pc.waitForSelector('text=Repuesto despachado')
  await pc.click('button:has-text("Usado / devolver")'); await dlg(pc).locator('input[aria-label^="Usado"]').fill('1'); await dlg(pc).locator('button:has-text("Guardar")').last().click()
  await pc.waitForSelector('text=volvió a bodega'); await pc.waitForSelector('text=LIQUIDADO'); ok(true, 'bodega despacha y liquida: lo no usado vuelve al kardex')
  await salir(pc)
  await ingresar(pc, 'jefe'); await pc.goto(BASE + '#/rescates'); await pc.click('button:has-text("Todos")'); await pc.locator('[data-rescate]').first().click()
  await pc.click('button:has-text("Cerrar rescate")'); await dlg(pc).locator('.etiqueta:has-text("Cómo terminó") + select').selectOption('requiere_taller')
  await dlg(pc).locator('input[aria-label="Horas M01"]').fill('3.5'); await dlg(pc).locator('button:has-text("Cerrar rescate")').click()
  await pc.waitForSelector('text=Rescate cerrado'); await pc.waitForSelector('text=CERRADO'); ok(await pc.locator('a:has-text("OT-2026-")').count() > 0, 'al cerrar se abre la OT con la bitácora'); await foto(pc, 'rescate_cerrado')

  ok(errores.length === 0, 'sin errores de JavaScript' + (errores.length ? ': ' + errores.join(' | ') : ''))
  await nav.close()
  console.log('Fase 9: TODO OK · capturas en ' + SALIDA)
})().catch(e => { console.error(e.message); process.exit(1) })
