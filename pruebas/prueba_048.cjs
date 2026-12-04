// Prueba del 048: tablero de costo por km dentro del sistema (solo el maestro). Antes: reiniciar_bd.sh.
// Uso: CHART_JS=/ruta/chart.umd.js node pruebas/prueba_048.cjs   (ARCHIVO=/ruta/Costo_Mnto_vs_Km.html para probar con datos reales; no se suben)
// El tablero usa xlsx y chart.js desde cdn.jsdelivr.net; aquí se sirven desde copias locales.
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const fs = require('fs'), path = require('path'), os = require('os')
const { execSync } = require('child_process')
const SALIDA = process.env.SALIDA || '/tmp/capturas_048'
fs.mkdirSync(SALIDA, { recursive: true })
const BASE = 'http://localhost:5173/'
const ok = (cond, texto) => { if (!cond) throw new Error('FALLÓ: ' + texto); console.log('✓ ' + texto) }
const sql = q => execSync(`psql -h /tmp/pgtest -p 55432 -U postgres -d taller -tAq -c "${q}"`).toString().trim()
const XLSX = path.join(__dirname, '../node_modules/xlsx/dist/xlsx.full.min.js')
const CHART = process.env.CHART_JS || (() => { try { return require.resolve('chart.js/dist/chart.umd.js') } catch { return '' } })()
async function ingresar(p, usuario) {
  await p.goto(BASE); await p.waitForSelector('#usuario')
  await p.fill('#usuario', usuario); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })
}
// Datos inventados mínimos (si no se da ARCHIVO)
function archivoPrueba() {
  const db = { version: 1, updated: '2026-11-01T00:00:00', params: { meta: 0.1183 }, tablas: { cc: { DP900: ['SI', 'Activo'] }, t9: {}, t10: {} },
    oc: [['2026-10-05', '00000001', 'DP900', 'X1', 'REPUESTO DE PRUEBA', 'PROVEEDOR DE PRUEBA', '', 100, 'PRUEBA', 1, '00001', 'CORRECTIVO - FRENOS (REPUESTOS)', 100, 'USR']],
    s3: [], e2: [], km: { '2026-10-05': { DP900: 500 } }, hist: {}, mes: {}, tablasMes: {} }
  const f = path.join(os.tmpdir(), 'costo_km_prueba.html')
  fs.writeFileSync(f, `<html><body><script type="application/json" id="db">${JSON.stringify(db)}</script></body></html>`)
  return f
}

;(async () => {
  if (!CHART) throw new Error('Falta chart.js local (CHART_JS=...)')
  const ARCHIVO = process.env.ARCHIVO || archivoPrueba()
  const nav = await chromium.launch()
  const errores = []
  const ctx = await nav.newContext({ viewport: { width: 1500, height: 1000 } })
  await ctx.route('https://cdn.jsdelivr.net/npm/xlsx@0.18.5/**', r => r.fulfill({ path: XLSX, contentType: 'application/javascript' }))
  await ctx.route('https://cdn.jsdelivr.net/npm/chart.js@4.4.1/**', r => r.fulfill({ path: CHART, contentType: 'application/javascript' }))
  const p = await ctx.newPage()
  p.on('pageerror', e => errores.push(String(e)))
  // Otro usuario no ve la cápsula ni entra por la dirección
  await ingresar(p, 'jefe')
  ok(!(await p.isVisible('[data-capsula="costo_km"]')), 'el supervisor no ve la cápsula')
  await p.goto(BASE + '#/costo-km'); await p.waitForTimeout(800)
  ok(!(await p.isVisible('[data-costo-km]')), 'y no puede entrar por la dirección')
  await p.context().clearCookies(); await p.evaluate(() => localStorage.clear())

  sql("insert into articulos(id_kardex, codigo, nombre, tipo) values ('K-049', 'FLT-INV049', 'FILTRO DE PRUEBA 049', 'CONTABLE') on conflict (id_kardex) do nothing")
  sql("insert into articulos(id_kardex, codigo, nombre, tipo) values ('K-049X', 'MC011', 'MATERIAL SIN INVENTARIO', 'EXTRACONTABLE') on conflict (id_kardex) do nothing")
  await ingresar(p, 'admin')
  await p.click('[data-capsula="costo_km"]')
  await p.waitForSelector('text=todavía no tiene datos')
  ok(true, 'el maestro entra; sin datos le explica cómo cargarlos')
  await p.setInputFiles('input[aria-label="Archivo del tablero"]', ARCHIVO)
  await p.waitForSelector('[data-costo-km-guardado]', { timeout: 60000 })
  ok(Number(sql('select bytes from tablero_costo_km')) > 100, 'los datos quedaron en la base (comprimidos)')
  const fr = p.frameLocator('[data-costo-km]')
  await fr.locator('#saveSt:has-text("Datos al")').waitFor({ timeout: 60000 })
  ok(true, 'el tablero abre con los datos de la base')
  await p.waitForTimeout(1500)
  await p.screenshot({ path: `${SALIDA}/01_tablero.png` })
  // Cambiar de ambiente y de pestaña, como en el archivo
  await fr.locator('#envSw button[data-env="2"]').click()
  await fr.locator('#tabs button[data-t="param"]').click()
  await p.waitForTimeout(800)
  await p.screenshot({ path: `${SALIDA}/02_parametros.png` })
  // Un cambio en el tablero se guarda solo en la base
  const antes = sql('select actualizado_en from tablero_costo_km')
  await fr.locator('#envSw button[data-env="1"]').click()
  await fr.locator('#tabs1 button[data-t="e_prem"]').click()
  await fr.locator('#pMin').fill('11'); await fr.locator('#pMin').dispatchEvent('change')
  await fr.locator('#saveSt:has-text("Guardado en el sistema")').waitFor({ timeout: 30000 })
  ok(sql('select actualizado_en from tablero_costo_km') !== antes, 'lo que se cambia en el tablero se guarda solo en la base')
  // Al volver a entrar se ve lo guardado
  await p.reload(); await p.frameLocator('[data-costo-km]').locator('#saveSt:has-text("Datos al")').waitFor({ timeout: 60000 })
  await p.frameLocator('[data-costo-km]').locator('#tabs1 button[data-t="e_prem"]').click()
  ok(await p.frameLocator('[data-costo-km]').locator('#pMin').inputValue() === '11', 'al volver a entrar mantiene el cambio')
  // 049: inventario = artículos contables del kardex; compra para stock sin código contable = gasto
  const f2 = p.frameLocator('[data-costo-km]')
  await f2.locator('#saveSt:has-text("Datos al")').waitFor()
  const cls = await p.frames().find(f => f.url().includes('costo-km.html')).evaluate(() => {
    const fila = (cc, cod) => ['2026-11-10', '1', cc, cod, 'x', 'GERONIMO ONETO GERONETO S.A.', 'MANTENIMIENTO CAMIONES', 50, '', 1, '', '', 50, 'U']
    return { inv: INV ? INV.size : 0, contable: ocClass(fila('DP', 'FLT-INV049')).cat, sinCodigo: ocClass(fila('DP', 'MC011')).cat, minus: ocClass(fila('DP', 'flt-inv049')).cat }
  })
  ok(cls.inv >= 1, 'el tablero lee los códigos contables del kardex (' + cls.inv + ')')
  ok(cls.contable === 'INV. RECIBIDO' && cls.minus === 'INV. RECIBIDO', 'OC a DP genérico con código contable = inventario recibido')
  ok(cls.sinCodigo === 'CORRECTIVO', 'OC a DP genérico sin código de inventario (ej. GERONETO) = gasto (' + cls.sinCodigo + ')')
  ok(!errores.length, 'sin errores en la página ' + errores.join(' | '))
  await nav.close()
  console.log('PRUEBA 048 OK')
})().catch(e => { console.error(e); process.exit(1) })
