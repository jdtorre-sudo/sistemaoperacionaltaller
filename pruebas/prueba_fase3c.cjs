// Prueba de la entrega 3c (resto del kardex) en el navegador, contra el entorno local simulado.
// Antes: reiniciar_bd.sh, prueba_importar_kardex.mjs <json> y preparar_fase3c.sql.
// Uso: node pruebas/prueba_fase3c.cjs   · capturas en $SALIDA (por defecto /tmp/capturas_fase3c)
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const fs = require('fs')
const SALIDA = process.env.SALIDA || '/tmp/capturas_fase3c'
fs.mkdirSync(SALIDA, { recursive: true })
const BASE = 'http://localhost:5173/'
let n = 0
const foto = async (p, nombre) => { n++; await p.screenshot({ path: `${SALIDA}/${String(n).padStart(2, '0')}_${nombre}.png` }) }
const ok = (cond, texto) => { if (!cond) throw new Error('FALLÓ: ' + texto); console.log('✓ ' + texto) }
async function ingresar(p, usuario) {
  await p.goto(BASE); await p.waitForSelector('#usuario')
  await p.fill('#usuario', usuario); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })
}
const dlg = p => p.locator('[role=dialog]').last()
const pestana = async (p, nombre, espera) => { await p.locator('button').filter({ hasText: new RegExp('^\\s*' + nombre + '\\s*$') }).first().click(); await p.waitForSelector(espera, { timeout: 60000 }) }
async function clave(p) { await dlg(p).locator('input[type=password]').fill('4321'); await dlg(p).locator('button:has-text("Aprobar")').click() }

;(async () => {
  const nav = await chromium.launch()
  const errores = []
  const ctx = await nav.newContext({ viewport: { width: 1600, height: 950 }, deviceScaleFactor: 1 })
  const pc = await ctx.newPage()
  pc.on('pageerror', e => errores.push(String(e)))
  await ingresar(pc, 'bodega')
  await pc.goto(BASE + '#/inventarios/resumen'); await pc.waitForSelector('text=Indicadores de despachos', { timeout: 60000 })
  await pc.waitForSelector('text=Despachos del mes'); ok(true, 'resumen con indicadores de despachos'); await foto(pc, 'resumen')
  await pc.click('button:has-text("Expandir todo")'); await pc.waitForSelector('text=Cambios por mes (últimos 6 meses)')
  ok(await pc.locator('text=Conteos por aprobar').count() === 1, 'resumen con gestión de bodega y componentes')

  // ------------------------------------------------ Conteos
  await pestana(pc, 'Conteos', 'text=Hoja de conteo')
  ok(await pc.locator('tbody tr').filter({ hasText: 'Conteo 23/11/2026' }).count() >= 2, 'los conteos del kardex aparecen'); await foto(pc, 'conteos')
  await pc.click('button:has-text("Nuevo conteo")'); await dlg(pc).locator('select').selectOption('neg')
  await dlg(pc).locator('button:has-text("Crear conteo")').click(); await pc.waitForSelector('text=Terminar y enviar a aprobación')
  ok(await pc.locator('th', { hasText: 'Saldo kardex al contar' }).count() === 0, 'a ciegas: no se ve el saldo del kardex al contar')
  const ins = pc.locator('[data-fis]'); await ins.nth(0).fill('0'); await ins.nth(0).press('Enter'); await pc.waitForTimeout(900)
  await ins.nth(1).fill('0'); await ins.nth(1).press('Tab'); await pc.waitForTimeout(1200)
  await foto(pc, 'conteo_a_ciegas')
  pc.once('dialog', d => d.accept())
  await pc.click('button:has-text("Terminar y enviar a aprobación")'); await pc.waitForSelector('text=Aprobar y ajustar saldos')
  ok(await pc.locator('th', { hasText: 'Saldo kardex al contar' }).count() === 1, 'al aprobar sí se ve el saldo y la diferencia')
  await pc.click('button:has-text("Aprobar y ajustar saldos")'); await clave(pc); await pc.waitForSelector('text=saldos ajustados', { timeout: 30000 })
  await pc.waitForSelector('text=ajustes generados en Movimientos'); ok(true, 'conteo aprobado con clave: ajustes generados'); await foto(pc, 'conteo_aprobado')

  // ------------------------------------------------ Comparación mensual
  await pestana(pc, 'Comparación mensual', 'text=Comparación mensual — físico vs sistema')
  await pc.click('button:has-text("Pegar saldos del sistema")'); await dlg(pc).locator('textarea').fill('ATF\t140\nNOEXISTE-XYZ\t3')
  await pc.waitForSelector('text=códigos que no existen'); await dlg(pc).locator('button:has-text("Cargar saldos")').click(); await pc.waitForSelector('text=Saldos del sistema cargados')
  await pc.fill('input[placeholder="Buscar código o artículo…"]', 'HIDRAULICO ATF'); await pc.waitForTimeout(500)
  const fila = pc.locator('tbody tr').filter({ hasText: 'HIDRAULICO ATF' }).first()
  ok((await fila.locator('[data-c="sist"]').inputValue()) === '140', 'saldo del sistema pegado en la fila')
  await fila.locator('[data-c="fis"]').fill('141'); await fila.locator('[data-c="fis"]').press('Tab'); await pc.waitForTimeout(800)
  await pc.waitForSelector('text=🔵 SOBRA'); ok(true, 'conteo físico: estado SOBRA contra el sistema'); await foto(pc, 'comparacion')
  await pc.click('button:has-text("Ajustar kardex al físico")'); await clave(pc); await pc.waitForSelector('text=ajustes generados', { timeout: 30000 })
  ok(true, 'kardex ajustado al físico con clave')
  await pc.click('button:has-text("Cerrar mes")'); await clave(pc); await pc.waitForSelector('text=Mes cerrado.', { timeout: 30000 })
  ok(await pc.locator('[data-c="fis"]').first().isDisabled(), 'mes cerrado: conteos bloqueados'); await foto(pc, 'mes_cerrado')
  // Un movimiento en el mes cerrado se rechaza
  await pestana(pc, 'Movimientos', 'text=Historial de movimientos')
  await pc.click('button:has-text("Entrada con formulario")'); await dlg(pc).locator('input[list="dlArticulos"]').fill('ATF')
  await dlg(pc).locator('.etiqueta:has-text("Cantidad") + input').fill('1')
  await dlg(pc).locator('button').filter({ hasText: /^\s*Guardar\s*$/ }).click(); await pc.waitForSelector('text=está CERRADO')
  ok(true, 'mes cerrado: no deja registrar movimientos'); await dlg(pc).locator('button[aria-label=Cerrar]').click()
  await pestana(pc, 'Comparación mensual', 'text=Comparación mensual — físico vs sistema')
  await pc.click('button:has-text("Reabrir mes")'); await clave(pc); await pc.waitForSelector('text=Mes reabierto'); ok(true, 'mes reabierto con clave')

  // ------------------------------------------------ Compras, herramientas, pérdidas
  await pestana(pc, 'Compras', 'text=solicitudes')
  const totalCompras = await pc.locator('text=/\\d[\\d.]* solicitudes/').innerText(); console.log('  ', totalCompras)
  const h0 = pc.locator('[data-r="0"]'); await h0.locator('[data-k="rubro"]').fill('FILTRO DE PRUEBA'); await h0.locator('[data-k="cantidad"]').fill('3')
  await h0.locator('[data-k="proveedor1"]').fill('PROV X'); await pc.locator('input[placeholder^="Buscar rubro"]').click(); await pc.waitForSelector('[data-r="0"] >> text=✓ Guardado')
  ok(true, 'compra agregada con el ingreso rápido'); await foto(pc, 'compras')
  await pestana(pc, 'Herramientas', 'text=Herramientas — préstamos a técnicos')
  await pc.locator('button:has-text("Marcar recibido")').first().click()
  await pc.waitForSelector('text=Marcado como recibido'); ok(true, 'herramienta marcada como recibida'); await foto(pc, 'herramientas')
  await pestana(pc, 'Pérdida de insumos', 'text=Registro de pérdida de insumos'); ok(await pc.locator('tbody tr').count() >= 4, 'pérdidas del kardex visibles')

  // ------------------------------------------------ Componentes
  await pestana(pc, 'Registro de componentes', 'text=Registro de componentes — cambios y pronóstico')
  await pc.waitForSelector('text=Vencidos'); await foto(pc, 'componentes_matriz')
  await pc.locator('tbody tr').first().click(); await pc.waitForSelector('text=Historial de cambios ('); ok(true, 'ficha del móvil con todos sus componentes'); await foto(pc, 'ficha_movil')
  await dlg(pc).locator('button[aria-label=Cerrar]').click()
  await pc.locator('button').filter({ hasText: /Por confirmar desde kardex \(\d+\)/ }).click(); await pc.waitForSelector('text=✓ Es cambio')
  const antes = await pc.locator('button').filter({ hasText: /Por confirmar desde kardex/ }).innerText()
  await pc.locator('button:has-text("✕ No (relleno)")').first().click(); await pc.waitForSelector('text=Descartado'); await pc.waitForTimeout(1500)
  const despues = await pc.locator('button').filter({ hasText: /Por confirmar desde kardex/ }).innerText()
  ok(antes !== despues, `sugerencia descartada (${antes.trim()} → ${despues.trim()})`); await foto(pc, 'por_confirmar')
  await pc.locator('button').filter({ hasText: 'Plan semanal' }).click(); await pc.waitForSelector('text=Meta'); await foto(pc, 'plan')
  await pc.locator('button').filter({ hasText: 'Flota y km (Hunter)' }).click(); await pc.waitForSelector('text=Días con km cargados')
  await pc.click('button:has-text("Pegar (sin internet)")'); await dlg(pc).locator('textarea').fill('Año\tMes\tDia\tDP176--GSD2209\n2026\t11\t24\t130')
  await dlg(pc).locator('button:has-text("Revisar")').click(); await pc.waitForSelector('text=1 móviles'); await dlg(pc).locator('button:has-text("Actualizar pronóstico")').click()
  await pc.waitForSelector('text=Km de Hunter actualizados'); ok(true, 'km de Hunter cargados pegando el reporte'); await foto(pc, 'flota_hunter')
  await pc.locator('button').filter({ hasText: 'Parámetros' }).click(); await pc.waitForSelector('text=Intervalos de mantenimiento'); await foto(pc, 'parametros')

  // ------------------------------------------------ Reportes
  await pestana(pc, 'Resumen', 'text=Indicadores de inventario')
  await pc.click('button:has-text("Reporte de gestión de inventario")')
  const [popup] = await Promise.all([ctx.waitForEvent('page'), dlg(pc).locator('button:has-text("PDF")').click()])
  await popup.waitForSelector('text=Reporte de gestión de inventario'); ok(true, 'reporte de gestión de inventario en PDF'); await popup.close()
  await pc.click('button:has-text("Reporte de componentes")')
  const [dl] = await Promise.all([pc.waitForEvent('download'), dlg(pc).locator('button:has-text("Excel")').click()])
  ok(/REPORTE_COMPONENTES/.test(dl.suggestedFilename()), 'reporte de componentes en Excel')
  await pestana(pc, 'Listas y ajustes', 'text=Listas desplegables'); await pc.waitForSelector('text=Definida'); ok(true, 'clave de aprobación definida'); await foto(pc, 'listas')

  ok(errores.length === 0, 'sin errores de JavaScript' + (errores.length ? ': ' + errores.join(' | ') : ''))
  await nav.close(); console.log('Capturas en', SALIDA)
})().catch(e => { console.error(e); process.exit(1) })
