// Prueba del 086: rol Analista de información. Solo ve el tablero de costo por km (sin poder cambiarlo)
// y descarga en Excel las OC y S3 del período que elija. Antes: reiniciar_bd.sh; Vite + simulador.
// Uso: CHART_JS=/ruta/chart.umd.js node pruebas/prueba_086.cjs
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const fs = require('fs'), path = require('path'), os = require('os')
const { execSync } = require('child_process')
const XL = require('xlsx')
const BASE = 'http://localhost:5173/'
const ok = (c, t) => { if (!c) throw new Error('FALLÓ: ' + t); console.log('✓ ' + t) }
const sql = q => execSync('psql -h /tmp/pgtest -p 55432 -U postgres -d taller -Atq -v ON_ERROR_STOP=1', { input: q, stdio: ['pipe', 'pipe', 'pipe'] }).toString().trim()
const XLSXJS = path.join(__dirname, '../node_modules/xlsx/dist/xlsx.full.min.js')
const CHART = process.env.CHART_JS || (() => { try { return require.resolve('chart.js/dist/chart.umd.js') } catch { return '' } })()
async function ingresar(p, usuario) {
  await p.evaluate(() => { localStorage.clear(); sessionStorage.clear() }).catch(() => undefined)
  await p.goto(BASE + '#/'); await p.reload(); await p.waitForSelector('#usuario')
  await p.fill('#usuario', usuario); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })
}
function archivoPrueba() {
  const oc = (f, n, monto) => [f, n, 'DP900', 'X1', 'REPUESTO DE PRUEBA', 'PROVEEDOR DE PRUEBA', 'CORRECTIVO - FRENOS (REPUESTOS)', monto, 'PRUEBA', 1, '00001', 'REPUESTO DE PRUEBA', monto, 'USR']
  const s3 = (f, n, costo) => [f, n, 'DP900', 'F1', 'FILTRO DE PRUEBA', costo, 'CONSUMO', 2]
  const db = { version: 1, updated: '2026-11-01T00:00:00', params: { meta: 0.1183 }, tablas: { cc: { DP900: ['SI', 'Activo'] }, t9: {}, t10: {} },
    oc: [oc('2026-10-05', '00000001', 100), oc('2026-11-03', '00000002', 250), oc('2026-11-28', '00000003', 40)],
    s3: [s3('2026-10-20', 'S3-1', 30), s3('2026-11-10', 'S3-2', 12.5)], e2: [], km: { '2026-10-05': { DP900: 500 }, '2026-11-03': { DP900: 600 } }, hist: {}, mes: {}, tablasMes: {} }
  const f = path.join(os.tmpdir(), 'costo_km_086.html')
  fs.writeFileSync(f, `<html><body><script type="application/json" id="db">${JSON.stringify(db)}</script></body></html>`)
  return f
}

;(async () => {
  if (!CHART) throw new Error('Falta chart.js local (CHART_JS=...)')
  const b = await chromium.launch(); const errores = []
  const ctx = await b.newContext({ viewport: { width: 1500, height: 1000 }, acceptDownloads: true })
  await ctx.route('https://cdn.jsdelivr.net/npm/xlsx@0.18.5/**', r => r.fulfill({ path: XLSXJS, contentType: 'application/javascript' }))
  await ctx.route('https://cdn.jsdelivr.net/npm/chart.js@4.4.1/**', r => r.fulfill({ path: CHART, contentType: 'application/javascript' }))
  const p = await ctx.newPage(); p.on('pageerror', e => errores.push(String(e)))

  // El maestro carga los datos del tablero
  await ingresar(p, 'admin')
  await p.goto(BASE + '#/costo-km'); await p.waitForSelector('text=todavía no tiene datos')
  await p.setInputFiles('input[aria-label="Archivo del tablero"]', archivoPrueba())
  await p.waitForSelector('[data-costo-km-guardado]', { timeout: 60000 })
  const antes = sql('select actualizado_en from tablero_costo_km')
  ok(!!antes, 'el maestro cargó los datos del tablero')

  // El analista
  await ingresar(p, 'analista')
  await p.evaluate(() => localStorage.setItem('costo_km_grande', 'no')); await p.reload()
  await p.waitForSelector('aside:has-text("Costo mnto. vs km")', { timeout: 30000 })
  const menu = (await p.locator('aside').first().innerText()).split('\n').map(x => x.trim()).filter(Boolean)
  ok(menu.includes('Costo mnto. vs km') && !menu.some(c => /Órdenes de trabajo|Flota|Compras|Inventarios|Atención del día|Bodega/i.test(c)), 'el analista solo ve el tablero (y mensajes/manual): ' + menu.join(', '))
  await p.goto(BASE + '#/ot'); await p.waitForTimeout(800)
  ok(/costo-km/.test(p.url()), 'si escribe otra dirección (OT) lo lleva al tablero')
  await p.waitForSelector('[data-costo-km]')
  ok(await p.locator('text=Cargar datos desde un HTML').count() === 0, 'no tiene «Cargar datos desde un HTML»')
  const fr = p.frameLocator('[data-costo-km]')
  await fr.locator('#saveSt:has-text("Datos al")').waitFor({ timeout: 60000 })
  ok(!(await fr.locator('#btnCargar').isVisible()), 'dentro del tablero no está «Cargar archivos»')
  ok(true, 'el analista ve el tablero con los datos')

  // Reporte OC y S3 de noviembre
  await p.click('[data-reporte-oc-s3]')
  await p.fill('input[aria-label="Desde"]', '2026-11-01'); await p.fill('input[aria-label="Hasta"]', '2026-11-30')
  const [dl] = await Promise.all([p.waitForEvent('download'), p.click('[data-descargar-oc-s3]')])
  const f = path.join(os.tmpdir(), dl.suggestedFilename()); await dl.saveAs(f)
  ok(/OC_y_S3_2026-11-01_a_2026-11-30\.xlsx/.test(dl.suggestedFilename()), 'descarga ' + dl.suggestedFilename())
  const wb = XL.readFile(f)
  ok(wb.SheetNames.join(',') === 'Resumen,OC,S3', 'hojas Resumen, OC y S3')
  const oc = XL.utils.sheet_to_json(wb.Sheets.OC), s3 = XL.utils.sheet_to_json(wb.Sheets.S3)
  ok(oc.length === 2 && oc.map(x => x['N° OC']).join(',') === '00000002,00000003', 'OC solo de noviembre (2): ' + oc.map(x => x['N° OC']).join(','))
  ok(oc[0]['Proveedor'] === 'PROVEEDOR DE PRUEBA' && oc[0]['Monto'] === 250, 'con proveedor y monto')
  ok(s3.length === 1 && s3[0]['N° S3'] === 'S3-2' && s3[0]['Costo total'] === 12.5, 'S3 solo de noviembre (1)')
  const res = XL.utils.sheet_to_json(wb.Sheets.Resumen, { header: 1 })
  ok(res.some(r => r[0] === 'OC' && r[1] === 2 && r[2] === 290), 'resumen: 2 OC por $290')

  // No puede guardar (la base lo impide aunque lo intente)
  let fallo = ''
  try { sql(`select set_config('request.jwt.claim.sub','86868686-8686-8686-8686-868686868686',false); select costo_km_guardar('${'x'.repeat(30)}', 30);`) } catch (e) { fallo = String(e.stderr || e) }
  ok(/solo para el maestro/.test(fallo), 'la base no deja que el analista guarde el tablero')
  ok(sql('select actualizado_en from tablero_costo_km') === antes, 'los datos del tablero siguen iguales')
  // Otro rol sigue sin entrar
  ok(sql(`select set_config('request.jwt.claim.sub','11111111-1111-1111-1111-111111111111',false); select ve_costo_km();`).split('\n').pop() === 'f', 'el supervisor sigue sin ver el tablero')
  await p.screenshot({ path: '/tmp/capturas_086.png' })
  ok(!errores.length, 'sin errores de JavaScript ' + errores.join(' | '))
  await b.close(); console.log('PRUEBA 086 (navegador) OK')
})().catch(e => { console.error(e); process.exit(1) })
