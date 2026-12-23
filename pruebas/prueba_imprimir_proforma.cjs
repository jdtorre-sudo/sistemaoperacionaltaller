// Proveedor imprime sus proformas y cotizaciones del portal. Antes: reiniciar_bd.sh y prueba_047.sql (Rectificadora cotizó y ganó una SC).
// Uso: node pruebas/prueba_imprimir_proforma.cjs   · capturas en $SALIDA
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const fs = require('fs')
const { execSync } = require('child_process')
const SALIDA = process.env.SALIDA || '/tmp/capturas_imprimir_proforma'
fs.mkdirSync(SALIDA, { recursive: true })
const BASE = 'http://localhost:5173/'
const ok = (cond, texto) => { if (!cond) throw new Error('FALLÓ: ' + texto); console.log('✓ ' + texto) }
const sql = q => execSync(`psql -h /tmp/pgtest -p 55432 -U postgres -d taller -tAq -c "${q}"`).toString().trim()

;(async () => {
  sql("begin; set local role authenticated; set local request.jwt.claim.sub = '66666666-6666-6666-6666-666666666666'; select portal_proforma(jsonb_build_object('referencia', 'PF-0099', 'descripcion', 'Rectificado de cabezote', 'unidad_texto', 'DC001', 'iva_pct', '15', 'items', jsonb_build_array(jsonb_build_object('descripcion', 'Rectificar cabezote', 'cantidad', '1', 'precio_unitario', '120'), jsonb_build_object('descripcion', 'Empaque', 'cantidad', '2', 'precio_unitario', '15.50')))); commit;")
  const nav = await chromium.launch()
  const errores = []
  const ctx = await nav.newContext({ viewport: { width: 1300, height: 900 } })
  const p = await ctx.newPage()
  p.on('pageerror', e => errores.push(String(e)))
  await p.goto(BASE); await p.waitForSelector('#usuario')
  await p.fill('#usuario', 'proveedor'); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Portal de proveedores')
  await p.click('text=Mis proformas')
  const [doc] = await Promise.all([ctx.waitForEvent('page'), p.click('[data-imprimir-proforma]')])
  await doc.waitForLoadState()
  await doc.evaluate(() => { window.print = () => undefined })
  const t = await doc.textContent('body')
  ok(/PF-0099/.test(t) && /Rectificadora/.test(t) && /Rectificar cabezote/.test(t), 'la proforma sale con su número, el proveedor y los ítems')
  ok(/173[.,]65/.test(t), 'total 151 + IVA 15% = 173,65')
  await doc.screenshot({ path: `${SALIDA}/01_proforma.png`, fullPage: true }); await doc.close()
  await p.click('button:has-text("Adjudicadas (")')
  const [doc2] = await Promise.all([ctx.waitForEvent('page'), p.click('[data-imprimir-cotizacion]')])
  await doc2.waitForLoadState()
  const t2 = await doc2.textContent('body')
  ok(/COTIZACIÓN/.test(t2) && /SC-/.test(t2) && /BOMBA/.test(t2), 'la cotización enviada también se imprime')
  await doc2.screenshot({ path: `${SALIDA}/02_cotizacion.png`, fullPage: true })
  ok(!errores.length, 'sin errores en la página ' + errores.join(' | '))
  await nav.close()
  console.log('PRUEBA IMPRIMIR PROFORMA OK')
})().catch(e => { console.error(e); process.exit(1) })
