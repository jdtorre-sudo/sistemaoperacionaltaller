// Prueba del 044 en el navegador: tipo por línea, "Qué vende" del proveedor e invitación por tipo.
// Antes: reiniciar_bd.sh.   Uso: node pruebas/prueba_044.cjs   · capturas en $SALIDA
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const fs = require('fs')
const SALIDA = process.env.SALIDA || '/tmp/capturas_044'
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
const { execSync } = require('child_process')
const sql = q => execSync(`psql -h /tmp/pgtest -p 55432 -U postgres -d taller -tAc "${q.replace(/"/g, '\\"')}"`).toString().trim()
const dlg = p => p.locator('[role=dialog]').last()

;(async () => {
  const nav = await chromium.launch()
  const errores = []
  const pc = await (await nav.newContext({ viewport: { width: 1440, height: 950 }, deviceScaleFactor: 1 })).newPage()
  pc.on('pageerror', e => errores.push(String(e)))

  // ------------------------------------------------ Maestros → Proveedores: qué vende
  await ingresar(pc, 'admin')
  await pc.goto(BASE + '#/maestros/proveedores'); await pc.click('tr:has-text("Importadora de Repuestos Andina")')
  await dlg(pc).locator('[data-varios="vende"] label').filter({ hasText: /^Repuesto$/ }).click()
  await foto(pc, 'que_vende')
  await dlg(pc).locator('button:has-text("Guardar")').click(); await pc.waitForSelector('text=el registro se guardó')
  ok(await pc.locator('tr:has-text("Importadora de Repuestos Andina") >> text=Repuesto').count() >= 1, 'el proveedor queda marcado: vende repuestos')
  ok(await pc.locator('tr:has-text("Rectificadora El Pistón") >> text=Sin clasificar').count() === 1, 'los demás quedan “Sin clasificar”')
  await salir(pc)

  // ------------------------------------------------ Compras: SC con líneas de distinto tipo
  await ingresar(pc, 'compras')
  await pc.goto(BASE + '#/compras'); await pc.click('button:has-text("Nueva solicitud")')
  ok(await dlg(pc).locator('.etiqueta:has-text("Tipo") + select').count() === 0, 'ya no hay tipo general: cada línea tiene el suyo')
  await dlg(pc).locator('[data-linea="0"] input[aria-label="Artículo o descripción"]').fill('MOTOR DE ARRANQUE FRR')
  await dlg(pc).locator('[data-linea="0"] input[aria-label="Para qué unidad"]').fill('DC001')
  await dlg(pc).locator('button:has-text("+ Agregar línea")').click()
  ok(await dlg(pc).locator('[data-linea="1"] input[aria-label="Para qué unidad"]').inputValue() === 'DC001', 'la línea nueva copia la unidad de la anterior')
  await dlg(pc).locator('[data-linea="1"] input[aria-label="Artículo o descripción"]').fill('WAIPE')
  await dlg(pc).locator('[data-linea="1"] select[aria-label="Tipo de la línea"]').selectOption('insumo')
  await dlg(pc).locator('[data-linea="1"] input[aria-label="Para qué unidad"]').fill('DC003')
  ok(await dlg(pc).locator('[data-linea="0"] select[aria-label="Tipo de la línea"]').inputValue() === 'repuesto', 'la línea nueva viene como repuesto')
  await foto(pc, 'sc_lineas_con_tipo')
  await dlg(pc).locator('button:has-text("Enviar a compras")').click(); await pc.waitForSelector('text=Solicitud registrada')
  await pc.waitForSelector('[data-tipo-linea="insumo"]')
  ok(await pc.locator('[data-tipo-linea="repuesto"]').count() === 1 && await pc.locator('[data-tipo-linea="insumo"]').count() === 1, 'el detalle muestra el tipo de cada línea')
  ok(await pc.locator('[data-unidad-linea="DC001"]').count() === 1 && await pc.locator('[data-unidad-linea="DC003"]').count() === 1, 'el detalle muestra la unidad de cada línea')

  // ------------------------------------------------ Invitar por tipo
  await pc.click('button:has-text("Invitar proveedores")')
  await dlg(pc).locator('[data-proveedor-invitar]').first().waitFor()
  ok(await dlg(pc).locator('[data-tipo-invitar]').count() === 2, 'pregunta para qué líneas: Repuesto (1) e Insumo (1)')
  ok(await dlg(pc).locator('[data-tipo-invitar="repuesto"]').getAttribute('aria-pressed') === 'true', 'viene elegido el primer tipo')
  ok(await dlg(pc).locator('[data-proveedor-invitar="Importadora de Repuestos Andina"]').count() === 1, 'para repuestos aparece la importadora')
  await dlg(pc).locator('[data-tipo-invitar="insumo"]').click(); await dlg(pc).locator('[data-tipo-invitar="repuesto"]').click()
  ok(await dlg(pc).locator('[data-proveedor-invitar="Importadora de Repuestos Andina"]').count() === 0, 'para insumos no aparece quien solo vende repuestos')
  ok(await dlg(pc).locator('[data-proveedor-invitar="Rectificadora El Pistón"]').count() === 1, 'los sin clasificar aparecen para todo')
  await dlg(pc).locator('label:has-text("Ver todos") input').check()
  ok(await dlg(pc).locator('[data-proveedor-invitar="Importadora de Repuestos Andina"]').count() === 1, '“Ver todos” muestra a todos')
  await dlg(pc).locator('label:has-text("Ver todos") input').uncheck()
  await dlg(pc).locator('[data-tipo-invitar="repuesto"]').click(); await dlg(pc).locator('[data-tipo-invitar="insumo"]').click()
  await dlg(pc).locator('[data-proveedor-invitar="Importadora de Repuestos Andina"] input').check()
  await foto(pc, 'invitar_por_tipo')
  await dlg(pc).locator('button:has-text("Invitar")').last().click(); await pc.waitForSelector('text=Invitaciones enviadas')
  await pc.waitForSelector('[data-invitaciones] >> text=(1 línea)')
  ok(true, 'la invitación muestra cuántas líneas cotiza')
  await pc.click('button:has-text("Invitar proveedores")'); await dlg(pc).locator('[data-proveedor-invitar]').first().waitFor()
  ok(await dlg(pc).locator('[data-proveedor-invitar="Importadora de Repuestos Andina"] input').isDisabled(), 'para repuestos ya figura como invitada')
  // 045: marcar con visto una línea suelta e invitar a otro proveedor solo a esa
  await dlg(pc).locator('[data-linea-invitar="MOTOR DE ARRANQUE FRR"] input').uncheck()
  await dlg(pc).locator('[data-linea-invitar="WAIPE"] input').check()
  ok(await dlg(pc).locator('text=1 de 2 línea(s)').count() === 1, 'se marcan las líneas una por una')
  await dlg(pc).locator('[data-proveedor-invitar="Metalmecánica Guayas"] input').check()
  await foto(pc, 'invitar_por_linea')
  await dlg(pc).locator('button:has-text("Invitar")').last().click(); await pc.waitForSelector('text=Invitaciones enviadas')
  ok(sql("select array_to_string(array(select l.descripcion from proveedor_invitaciones i join proveedores p on p.id = i.proveedor_id join compras_lineas l on l.id = any(i.lineas) where p.nombre = 'Metalmecánica Guayas'), ',')") === 'WAIPE', 'Metalmecánica queda invitada solo al waipe')
  await salir(pc)

  // ------------------------------------------------ Proveedor: ve y cotiza solo sus líneas
  await ingresar(pc, 'proveedor'); await pc.waitForSelector('text=Portal de proveedores')
  await pc.waitForSelector('[data-invitacion] >> text=MOTOR DE ARRANQUE FRR')
  ok(await pc.locator('[data-invitacion] >> text=WAIPE').count() === 0, 'el proveedor de repuestos no ve la línea de insumo')
  await foto(pc, 'portal_solo_sus_lineas')
  await salir(pc)

  ok(!errores.length, 'sin errores en la página' + (errores.length ? ': ' + errores.join(' | ') : ''))
  await nav.close(); console.log('PRUEBA 044 NAVEGADOR OK')
})().catch(e => { console.error(e); process.exit(1) })
