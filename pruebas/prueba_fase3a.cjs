// Prueba de la entrega 3a (Inventarios) en el navegador, contra el entorno local simulado.
// Uso: KARDEX_JSON=/ruta/inventario_datos.json node pruebas/prueba_fase3a.cjs   · capturas en $SALIDA
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const fs = require('fs')
const SALIDA = process.env.SALIDA || '/tmp/capturas_fase3a'
const JSON_KARDEX = process.env.KARDEX_JSON
if (!JSON_KARDEX) { console.error('Falta KARDEX_JSON'); process.exit(1) }
fs.mkdirSync(SALIDA, { recursive: true })
const BASE = 'http://localhost:5173/'
let n = 0
const foto = async (p, nombre) => { n++; await p.screenshot({ path: `${SALIDA}/${String(n).padStart(2, '0')}_${nombre}.png`, fullPage: false }) }
const ok = (cond, texto) => { if (!cond) throw new Error('FALLÓ: ' + texto); console.log('✓ ' + texto) }

async function ingresar(p, usuario) {
  await p.goto(BASE); await p.waitForSelector('#usuario')
  await p.fill('#usuario', usuario); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })
}
async function salir(p) { await p.evaluate(() => { localStorage.clear(); sessionStorage.clear() }); await p.goto(BASE + '#/'); await p.reload(); await p.waitForSelector('#usuario') }
const saldoDe = async (p, texto) => {
  await p.fill('input[placeholder="Buscar código o artículo…"]', texto)
  await p.waitForTimeout(300)
  const fila = p.locator('tbody tr').filter({ hasText: texto }).first()
  return (await fila.locator('td').nth(7).innerText()).trim()
}

;(async () => {
  const nav = await chromium.launch()
  const errores = []
  const pc = await (await nav.newContext({ viewport: { width: 1440, height: 900 }, deviceScaleFactor: 1 })).newPage()
  pc.on('pageerror', e => errores.push(String(e)))

  // ------------------------------------------------ Maestro importa el kardex desde la pantalla
  await ingresar(pc, 'admin')
  await pc.click('nav a:has-text("Inventarios")'); await pc.waitForSelector('text=Inventarios · Kardex de bodega')
  await pc.waitForSelector('text=Todavía no hay artículos', { timeout: 30000 }); ok(true, 'sin datos antes de importar, avisa que hay que importar')
  await pc.click('button:has-text("Importar kardex")'); await pc.waitForSelector('text=Importar inventario_datos.json')
  await pc.locator('input[type=file]').setInputFiles(JSON_KARDEX)
  await pc.waitForSelector('button:has-text("Importar ahora")'); await foto(pc, 'archivo_elegido')
  await pc.click('button:has-text("Importar ahora")')
  await pc.waitForSelector('text=Todos los saldos coinciden', { timeout: 180000 })
  ok(true, 'importación desde la pantalla: todos los saldos coinciden'); await foto(pc, 'verificacion')
  await pc.click('button:has-text("Todos los artículos")'); await pc.waitForTimeout(300); await foto(pc, 'verificacion_todos')

  // ------------------------------------------------ Pestañas
  await pc.click('button:has-text("Resumen")'); await pc.waitForSelector('text=Indicadores de inventario'); await pc.waitForTimeout(800)
  ok(await pc.locator('text=Artículos totales').count() === 1, 'resumen con indicadores'); await foto(pc, 'resumen')
  await pc.click('button:has-text("Saldo inicial 1-ago")'); await pc.waitForSelector('text=conteo oficial 1 de agosto'); await pc.waitForTimeout(500)
  await foto(pc, 'saldo_inicial')
  await pc.click('button:has-text("Saldo actual")'); await pc.waitForSelector('text=Saldo actual — saldo inicial + movimientos')
  const s0 = await saldoDe(pc, 'HIDRAULICO ATF'); console.log('  saldo ATF:', s0)
  await foto(pc, 'saldo_actual')
  await pc.locator('tbody tr').filter({ hasText: 'HIDRAULICO ATF' }).first().click()
  await pc.waitForSelector('text=Kardex del artículo'); await pc.waitForSelector('text=Saldo inicial (conteo 1-ago)'); await pc.waitForTimeout(500)
  await foto(pc, 'ficha_articulo'); await pc.click('button:has-text("Cerrar")')

  // ------------------------------------------------ Movimientos: ingreso rápido
  await pc.click('button:has-text("Movimientos")'); await pc.waitForSelector('text=Historial de movimientos'); await pc.waitForSelector('text=líneas ·')
  await foto(pc, 'movimientos')
  const fila0 = pc.locator('[data-r="0"]')
  await fila0.locator('[data-k="cod"]').fill('ATF')
  await fila0.locator('[data-k="sal"]').fill('2')
  await fila0.locator('[data-k="movil"]').fill('DP176')
  await pc.locator('input[placeholder="Buscar artículo, proveedor, S3, observación…"]').click()
  await pc.waitForSelector('[data-r="0"] >> text=Salida sin OT')
  ok(true, 'salida sin OT ni motivo: pide el motivo')
  await fila0.locator('[data-k="observacion"]').fill('Prueba de ingreso rápido')
  await pc.locator('input[placeholder="Buscar artículo, proveedor, S3, observación…"]').click()
  await pc.waitForSelector('[data-r="0"] >> text=✓ Guardado')
  ok(true, 'fila del ingreso rápido guardada al salir de la fila')
  const fila1 = pc.locator('[data-r="1"]')
  await fila1.locator('[data-k="cod"]').fill('ARTICULO QUE NO EXISTE XYZ')
  await fila1.locator('[data-k="ent"]').fill('3')
  await pc.locator('input[placeholder="Buscar artículo, proveedor, S3, observación…"]').click()
  await pc.waitForSelector('[data-r="1"] >> text=Artículo no existe')
  await fila1.locator('button:has-text("Crear")').click()
  await pc.waitForSelector('[data-r="1"] >> text=✓ Guardado', { timeout: 15000 })
  ok(true, 'artículo inexistente: se crea como extracontable y la fila se guarda')
  await foto(pc, 'ingreso_rapido')

  // Formulario: entrada y anulación
  await pc.click('button:has-text("Entrada con formulario")'); await pc.waitForSelector('text=Nuevo movimiento')
  await pc.locator('[role=dialog] input[list="dlArticulos"]').fill('ATF')
  await pc.locator('[role=dialog] .etiqueta:has-text("Cantidad") + input').fill('10')
  await pc.locator('[role=dialog] .etiqueta:has-text("Proveedor") + input').fill('PROVEEDOR PRUEBA')
  await foto(pc, 'form_entrada')
  await pc.locator('[role=dialog] button').filter({ hasText: /^\s*Guardar\s*$/ }).click(); await pc.waitForSelector('text=Movimiento guardado')
  await pc.waitForSelector('[role=dialog]', { state: 'detached' })
  ok(true, 'entrada con formulario guardada')
  await pc.fill('input[placeholder="Buscar artículo, proveedor, S3, observación…"]', 'PROVEEDOR PRUEBA'); await pc.waitForTimeout(900)
  ok(await pc.locator('tbody tr').filter({ hasText: 'PROVEEDOR PRUEBA' }).count() === 1, 'filtro de texto en el historial')
  await pc.locator('tbody tr').filter({ hasText: 'PROVEEDOR PRUEBA' }).first().click(); await pc.waitForSelector('text=Editar movimiento')
  await pc.click('[role=dialog] button:has-text("Anular")'); await pc.fill('input[placeholder^="Motivo de la anulación"]', 'Era una prueba')
  await pc.click('button:has-text("Confirmar")'); await pc.waitForSelector('text=Movimiento anulado')
  await pc.waitForTimeout(900)
  ok(await pc.locator('tbody tr').filter({ hasText: 'PROVEEDOR PRUEBA' }).count() === 0, 'movimiento anulado ya no aparece ni suma')
  await pc.click('button:has-text("Quitar filtros")')

  // Saldo actualizado: −2 de la salida (la entrada anulada no cuenta)
  await pc.waitForTimeout(1800)
  await pc.click('button:has-text("Saldo actual")'); await pc.waitForSelector('text=Saldo actual — saldo inicial + movimientos')
  const s1 = await saldoDe(pc, 'HIDRAULICO ATF'); console.log('  saldo ATF después:', s1)
  const num = t => Number(t.replace(/\./g, '').replace(',', '.'))
  ok(Math.abs(num(s0) - 2 - num(s1)) < 0.001, 'saldo actual baja exactamente la salida registrada')

  // ------------------------------------------------ Bodega (sin ver costos, sin importar)
  await salir(pc); await ingresar(pc, 'bodega')
  await pc.click('nav a:has-text("Inventarios")'); await pc.waitForSelector('text=Inventarios · Kardex de bodega')
  ok(await pc.locator('button:has-text("Importar kardex")').count() === 0, 'bodega no ve la pestaña Importar')
  await pc.click('button:has-text("Saldo actual")'); await pc.waitForSelector('text=Saldo actual — saldo inicial + movimientos')
  ok(await pc.locator('th', { hasText: /^Costo$/ }).count() === 0, 'bodega sin permiso Ver costos no ve costos')
  await foto(pc, 'bodega_saldo_sin_costos')

  // ------------------------------------------------ Celular
  const cel = await (await nav.newContext({ ...require('playwright').devices['iPhone 13'] })).newPage()
  cel.on('pageerror', e => errores.push(String(e)))
  await ingresar(cel, 'bodega')
  await cel.goto(BASE + '#/inventarios/movimientos'); await cel.waitForSelector('text=Historial de movimientos'); await cel.waitForTimeout(800)
  await foto(cel, 'celular_movimientos')

  ok(errores.length === 0, 'sin errores de JavaScript' + (errores.length ? ': ' + errores.join(' | ') : ''))
  await nav.close()
  console.log('Capturas en', SALIDA)
})().catch(e => { console.error(e); process.exit(1) })
