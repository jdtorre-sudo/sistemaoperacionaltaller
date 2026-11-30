// Prueba del 034 en el navegador: el proveedor sube su factura con PDF y XML; compras abre el PDF y la acepta.
// Antes: reiniciar_bd.sh y preparar_034.sql.   Uso: node pruebas/prueba_034.cjs   · capturas en $SALIDA
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const fs = require('fs')
const { execSync } = require('child_process')
const SALIDA = process.env.SALIDA || '/tmp/capturas_034'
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
const XML = `<?xml version="1.0" encoding="UTF-8"?><autorizacion><estado>AUTORIZADO</estado><comprobante><![CDATA[<factura id="comprobante"><infoTributaria><razonSocial>IMPORTADORA DE REPUESTOS ANDINA</razonSocial><ruc>0995555666001</ruc><claveAcceso>2611202601099555566600110010010000001231234567811</claveAcceso><estab>001</estab><ptoEmi>001</ptoEmi><secuencial>000000777</secuencial></infoTributaria><infoFactura><fechaEmision>26/11/2026</fechaEmision><totalSinImpuestos>120.00</totalSinImpuestos><importeTotal>138.00</importeTotal></infoFactura></factura>]]></comprobante></autorizacion>`
fs.writeFileSync('/tmp/factura_034.xml', XML)
fs.writeFileSync('/tmp/factura_034.pdf', '%PDF-1.4\n1 0 obj<</Type/Catalog>>endobj\ntrailer<</Root 1 0 R>>\n%%EOF\n')

;(async () => {
  const nav = await chromium.launch()
  const errores = []
  const pc = await (await nav.newContext({ viewport: { width: 1366, height: 900 }, deviceScaleFactor: 1 })).newPage()
  actual = pc
  pc.on('pageerror', e => errores.push(String(e)))

  // ------------------------------------------------ El proveedor sube su factura con PDF y XML
  await ingresar(pc, 'proveedor')
  await pc.click('button:has-text("Adjudicad")'); await pc.click('button:has-text("Subir factura")')
  await dlg(pc).locator('button:has-text("Enviar factura")').click(); await pc.waitForSelector('text=Adjunte el PDF o el XML')
  ok(true, 'pide el PDF o el XML')
  await dlg(pc).locator('input[aria-label="PDF de la factura"]').setInputFiles('/tmp/factura_034.pdf')
  await dlg(pc).locator('text=PDF listo').waitFor()
  await dlg(pc).locator('input[aria-label="XML de la factura"]').setInputFiles('/tmp/factura_034.xml')
  await dlg(pc).locator('text=XML leído').waitFor()
  await foto(pc, 'portal_factura_pdf')
  await dlg(pc).locator('button:has-text("Enviar factura")').click(); await pc.waitForSelector('[role=dialog]', { state: 'detached' })
  ok(sql("select string_agg(tipo, ',' order by tipo) from facturas_adjuntos where not anulado") === 'pdf,xml', 'quedan el PDF y el XML de la factura')
  await pc.waitForSelector('[data-adjuntos-factura] >> text=Ver PDF'); ok(true, 'el proveedor ve sus archivos en el portal')

  // ------------------------------------------------ Compras abre el PDF y acepta
  await salir(pc); await ingresar(pc, 'compras')
  const sc = sql("select id from compras_solicitudes where tipo = 'reparacion'")
  await pc.goto(BASE + '#/compras/sc/' + sc); await pc.waitForSelector('[data-factura-proveedor]')
  const [pestana] = await Promise.all([pc.context().waitForEvent('page'), pc.click('[data-factura-proveedor] button:has-text("Ver PDF")')])
  ok(!!pestana, 'compras abre el PDF del proveedor')
  const [bajada] = await Promise.all([pc.waitForEvent('download'), pc.click('[data-factura-proveedor] button:has-text("Descargar XML")')])
  ok(bajada.suggestedFilename().endsWith('.xml'), 'y descarga el XML')
  await foto(pc, 'compras_revisa')
  await pc.click('button:has-text("Aceptar factura")'); await pc.waitForSelector('text=Factura aceptada')
  await pc.waitForSelector('text=Factura que subió'); ok(true, 'aceptada, los archivos siguen a la vista')

  // ------------------------------------------------ Cartera: sin OC queda en pendiente de gestión, con su PDF
  await salir(pc); await ingresar(pc, 'gerente')
  await pc.goto(BASE + '#/cartera/documentos'); await pc.click('button:has-text("Pendiente de gestión")')
  await pc.waitForSelector('[data-factura="001-001-000000777"] >> text=Falta OC')
  ok(await pc.locator('[data-factura="001-001-000000777"] button:has-text("Ver PDF")').count() === 1, 'la factura del proveedor está en pendiente de gestión con su PDF')
  await foto(pc, 'cartera_gestion')
  ok(!errores.length, 'sin errores de JavaScript' + (errores.length ? ': ' + errores.join(' | ') : ''))
  await nav.close()
  console.log('PRUEBA 034 EN NAVEGADOR OK')
})().catch(async e => { console.error(e); if (actual) await actual.screenshot({ path: `${SALIDA}/ERROR.png`, fullPage: true }).catch(() => {}); process.exit(1) })
