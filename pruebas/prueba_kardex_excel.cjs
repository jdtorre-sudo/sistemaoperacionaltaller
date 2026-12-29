// Prueba: Inventarios → Saldo actual → artículo → «Descargar Excel» del kardex, con fechas Desde/Hasta.
// Antes: reiniciar_bd.sh y preparar_kardex_excel.sql; Vite + simulador.
let chromium, XLSX
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
XLSX = require('xlsx')
const BASE = 'http://localhost:5173/'
const ok = (c, t) => { if (!c) throw new Error('FALLÓ: ' + t); console.log('✓ ' + t) }
;(async () => {
  const b = await chromium.launch(); const errores = []
  const p = await b.newPage({ viewport: { width: 1600, height: 950 }, acceptDownloads: true })
  p.on('pageerror', e => errores.push(String(e)))
  await p.goto(BASE); await p.waitForSelector('#usuario')
  await p.fill('#usuario', 'bodega'); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")'); await p.waitForTimeout(2500)
  await p.goto(BASE + '#/inventarios/saldo'); await p.waitForSelector('[data-vista-saldo]', { timeout: 60000 })
  if (await p.locator('[data-vista="tabla"]').count()) await p.click('[data-vista="tabla"]')
  await p.locator('tbody tr').filter({ hasText: 'KX124' }).first().click()
  await p.waitForSelector('[data-kx-excel]:not([disabled])'); await p.waitForTimeout(500)
  const bajar = async () => { const [d] = await Promise.all([p.waitForEvent('download'), p.click('[data-kx-excel]')]); const f = await d.path(); return { nombre: d.suggestedFilename(), filas: XLSX.utils.sheet_to_json(XLSX.readFile(f).Sheets.KARDEX, { header: 1 }) } }
  // 1. todo
  let x = await bajar(); const val = (f, t) => (f.find(r => r[0] === t) || [])[1]
  ok(/^KARDEX_KX124_.*\.xlsx$/.test(x.nombre), 'el archivo se llama KARDEX_KX124_fecha.xlsx')
  ok(val(x.filas, 'Entradas') === 17 && val(x.filas, 'Salidas') === 7 && val(x.filas, 'Saldo al final del período') === 10, 'todo el kardex: entran 17, salen 7, saldo 10')
  // 2. solo noviembre
  await p.fill('[data-kx-desde]', '2026-11-01'); await p.fill('[data-kx-hasta]', '2026-11-30')
  x = await bajar()
  const movs = x.filas.slice(x.filas.findIndex(r => r[0] === 'FECHA') + 1)
  ok(movs.length === 2, 'noviembre tiene 2 movimientos')
  ok(val(x.filas, 'Saldo al inicio del período') === 7 && val(x.filas, 'Entradas') === 5 && val(x.filas, 'Salidas') === 4 && val(x.filas, 'Saldo al final del período') === 8, 'noviembre: empieza en 7, entran 5, salen 4, termina en 8')
  await p.screenshot({ path: process.env.CAPTURA || '/tmp/kardex_excel.png' })
  ok(errores.length === 0, 'sin errores en la página ' + errores.join(' | '))
  await b.close(); console.log('PRUEBA KARDEX EXCEL OK')
})().catch(e => { console.error(e.message); process.exit(1) })
