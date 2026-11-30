// Prueba en el navegador: tarifas por tipo de cliente, precio de la mano de obra por hora y reporte de ventas.
// Antes: reiniciar_bd.sh y preparar_fase12.sql.
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const BASE = 'http://localhost:5173/'
const SALIDA = process.env.SALIDA || '/tmp/capturas_ventas_tarifas'
require('fs').mkdirSync(SALIDA, { recursive: true })
const ok = (cond, texto) => { if (!cond) throw new Error('FALLÓ: ' + texto); console.log('✓ ' + texto) }
const dlg = p => p.locator('[role=dialog]').last()

;(async () => {
  const nav = await chromium.launch(); const errores = []
  const pc = await (await nav.newContext({ viewport: { width: 1440, height: 950 } })).newPage()
  pc.on('pageerror', e => errores.push(String(e)))
  pc.on('dialog', d => void d.accept())
  await pc.goto(BASE); await pc.fill('#usuario', 'admin'); await pc.fill('#clave', 'prueba123'); await pc.click('button:has-text("Ingresar")'); await pc.waitForSelector('[data-lanzador]')

  // Tarifa de particulares: hora a $18 y repuestos al 40 %
  await pc.goto(BASE + '#/ventas/tarifas'); await pc.waitForSelector('[data-tarifa="PARTICULARES"]')
  ok((await pc.locator('[data-tarifa="EMPRESAS"]').innerText()).includes('$15,00'), 'tarifa EMPRESAS por defecto: hora a $15')
  await pc.locator('[data-tarifa="PARTICULARES"] button:has-text("Editar")').click()
  await dlg(pc).locator('input[aria-label="Hora mecánica"]').fill('18')
  await dlg(pc).locator('input[aria-label="Objetivo Repuestos"]').fill('40'); await dlg(pc).locator('input[aria-label="Mínimo Repuestos"]').fill('20')
  await dlg(pc).locator('input[aria-label="Objetivo Filtros"]').fill('40'); await dlg(pc).locator('input[aria-label="Mínimo Filtros"]').fill('20')
  await dlg(pc).locator('button:has-text("Guardar")').click(); await pc.waitForSelector('[data-tarifa="PARTICULARES"]:has-text("$18,00")')
  ok((await pc.locator('[data-tarifa="PARTICULARES"]').innerText()).includes('Filtros: 40 %'), 'PARTICULARES: hora $18 y márgenes propios')
  await pc.screenshot({ path: `${SALIDA}/01_tarifas.png`, fullPage: true })

  // Cotización a un particular nuevo
  await pc.goto(BASE + '#/ventas'); await pc.click('button:has-text("Nueva cotización")')
  await dlg(pc).locator('button[title="Cliente nuevo"]').click()
  await dlg(pc).locator('input[aria-label="Nombre del cliente"]').fill('Pedro Particular')
  await pc.waitForTimeout(500)
  ok((await dlg(pc).locator('select[aria-label="Tarifa del cliente"] option:checked').innerText()) === 'PARTICULARES', 'el cliente particular nuevo toma la tarifa PARTICULARES')
  await dlg(pc).locator('button:has-text("Guardar")').click()
  await dlg(pc).locator('[data-tarifa-cliente]:has-text("PARTICULARES")').waitFor()
  await dlg(pc).locator('input[aria-label="Unidad del cliente"]').fill('Camioneta GBA-1111')
  await dlg(pc).locator('button:has-text("Trabajo del catálogo")').click(); await dlg(pc).locator('input[aria-label="Buscar"]').fill('motor'); await dlg(pc).locator('[data-item]').first().click()
  await dlg(pc).locator('button:has-text("Repuesto del kardex")').click(); await dlg(pc).locator('input[aria-label="Buscar"]').fill('FIL12'); await dlg(pc).locator('[data-item="FIL12"]').click()
  await pc.waitForTimeout(1200)
  const filas = await dlg(pc).locator('[data-lineas-venta] tbody tr').allInnerTexts()
  const horas = Number(/(\d+(?:,\d+)?) h/.exec(filas[0])[1].replace(',', '.'))
  const esperado = '$' + (horas * 18).toFixed(2).replace('.', ',')
  ok(filas[0].includes(esperado), `mano de obra: ${horas} h × $18 = ${esperado} (sin margen encima)`)
  ok(filas[1].includes('$16,70'), 'filtro con la tarifa del cliente: $10 ÷ (1 − 40 %) = $16,67 → $16,70')
  await pc.screenshot({ path: `${SALIDA}/02_cotizacion.png`, fullPage: true })
  await dlg(pc).locator('button:has-text("Guardar")').last().click()
  // Al guardar se abre la ficha de la cotización
  await dlg(pc).locator('button:has-text("Enviar al cliente")').click(); await pc.waitForSelector('text=Cotización lista')
  await dlg(pc).locator('button:has-text("El cliente aceptó")').click(); await pc.waitForSelector('text=Aceptada por el cliente')

  // Reporte de ventas
  await pc.goto(BASE + '#/ventas/tablero'); await pc.waitForSelector('[data-reporte-ventas] >> text=Utilidad bruta')
  const t = (await pc.locator('[data-reporte-ventas]').innerText()).toLowerCase()
  await pc.screenshot({ path: `${SALIDA}/03_reporte.png`, fullPage: true })
  ok(t.includes('costo de venta') && t.includes('margen bruto') && t.includes('particulares') && t.includes('lo más vendido') && t.includes('detalle de ventas'),
    'reporte con costo de venta, utilidad, margen, tarifas, lo más vendido y detalle')
  await pc.screenshot({ path: `${SALIDA}/03_reporte.png`, fullPage: true })
  ok(!errores.length, 'sin errores de JavaScript ' + errores.join(' | '))
  await nav.close(); console.log('PRUEBA VENTAS TARIFAS (navegador) OK')
})().catch(e => { console.error(e); process.exit(1) })
