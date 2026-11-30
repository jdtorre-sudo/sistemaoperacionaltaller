// Prueba del 036 en el navegador: el proveedor ve lo adjudicado (aunque compras cargó la cotización) y sube la factura.
// Antes: reiniciar_bd.sh y preparar_036.sql.   Uso: node pruebas/prueba_036.cjs
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const fs = require('fs')
const BASE = 'http://localhost:5173/'
const ok = (cond, texto) => { if (!cond) throw new Error('FALLÓ: ' + texto); console.log('✓ ' + texto) }
const dlg = p => p.locator('[role=dialog]').last()
fs.writeFileSync('/tmp/factura_036.pdf', '%PDF-1.4\n%%EOF\n')
;(async () => {
  const nav = await chromium.launch()
  const errores = []
  const pc = await (await nav.newContext({ viewport: { width: 1366, height: 900 } })).newPage()
  pc.on('pageerror', e => errores.push(String(e)))
  await pc.goto(BASE); await pc.waitForSelector('#usuario')
  await pc.fill('#usuario', 'proveedor'); await pc.fill('#clave', 'prueba123'); await pc.click('button:has-text("Ingresar")')
  await pc.waitForSelector('text=trabajo(s) adjudicado(s) por facturar'); ok(true, 'el portal avisa que tiene trabajos por facturar')
  await pc.click('button:has-text("Ver y subir la factura")'); await pc.click('button:has-text("Subir factura")')
  await dlg(pc).locator('input[aria-label="PDF de la factura"]').setInputFiles('/tmp/factura_036.pdf')
  await dlg(pc).locator('.etiqueta:has-text("N.º de factura") + input').fill('001-002-000010')
  await pc.screenshot({ path: '/tmp/capturas_036.png', fullPage: true })
  await dlg(pc).locator('button:has-text("Enviar factura")').click(); await pc.waitForSelector('text=EN REVISIÓN')
  ok(true, 'sube la factura de un trabajo que compras cotizó por su cuenta')
  ok(!errores.length, 'sin errores de JavaScript' + (errores.length ? ': ' + errores.join(' | ') : ''))
  await nav.close(); console.log('PRUEBA 036 EN NAVEGADOR OK')
})().catch(e => { console.error(e); process.exit(1) })
