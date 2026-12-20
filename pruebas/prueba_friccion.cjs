// Prueba del taller de fricción en el navegador: la OT manda zapatas, bodega despacha insumos, el técnico de fricción
// trabaja, bodega entrega (a la OT y a bodega) e indicadores con el ahorro.
// Antes: reiniciar_bd.sh y preparar_friccion.sql.   Uso: node pruebas/prueba_friccion.cjs   · capturas en $SALIDA
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const fs = require('fs')
const SALIDA = process.env.SALIDA || '/tmp/capturas_friccion'
fs.mkdirSync(SALIDA, { recursive: true })
const BASE = 'http://localhost:5173/'
let n = 0
const foto = async (p, nombre) => { n++; await p.screenshot({ path: `${SALIDA}/${String(n).padStart(2, '0')}_${nombre}.png`, fullPage: true }) }
const ok = (cond, texto) => { if (!cond) throw new Error('FALLÓ: ' + texto); console.log('✓ ' + texto) }
async function ingresar(p, usuario, espera = 'text=Cápsulas de navegación') {
  await p.goto(BASE); await p.waitForSelector('#usuario')
  await p.fill('#usuario', usuario); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector(espera, { state: 'attached' })
}
async function salir(p) { await p.evaluate(() => { localStorage.clear(); sessionStorage.clear(); indexedDB.deleteDatabase('keyval-store') }); await p.goto(BASE + '#/'); await p.reload(); await p.waitForSelector('#usuario') }
const dlg = p => p.locator('[role=dialog]').last()
let respuesta = ''

;(async () => {
  const nav = await chromium.launch()
  const errores = []
  const ctx = await nav.newContext({ viewport: { width: 1440, height: 950 }, deviceScaleFactor: 1 })
  const pc = await ctx.newPage()
  pc.on('pageerror', e => errores.push(String(e)))
  pc.on('dialog', d => void d.accept(respuesta))

  // ------------------------------------------------ Supervisor: manda 4 zapatas desde la OT
  await ingresar(pc, 'jefe')
  const otId = require('child_process').execSync(`psql -h /tmp/pgtest -p 55432 -U postgres -d taller -Atc "select id from ordenes_trabajo where id_local = '27272727-0000-0000-0000-000000000001'"`).toString().trim()
  await pc.goto(BASE + '#/ot/' + otId); await pc.click('[data-tab="FR"]'); await pc.waitForSelector('[data-segmento="FR"]')
  await pc.waitForSelector('[data-friccion-ot]')
  await pc.click('button:has-text("Mandar pieza a fricción")')
  await dlg(pc).locator('select[aria-label="Pieza y trabajo"]').selectOption({ label: 'ZAPATA DE FRENO · REMACHADO DE BANDA' })
  await dlg(pc).locator('input[aria-label="Cantidad"]').fill('4')
  await dlg(pc).locator('input[aria-label="Detalle"]').fill('Zapatas traseras')
  await dlg(pc).locator('button:has-text("Registrar")').click()
  await pc.waitForSelector('[data-friccion-ot]:has-text("FR-")')
  ok((await pc.locator('[data-friccion-ot]').innerText()).includes('4 × ZAPATA DE FRENO'), 'la OT manda 4 zapatas a fricción (FR creada)')
  await foto(pc, 'ot_friccion')
  await salir(pc)

  // ------------------------------------------------ Bodega: despacha insumos
  await ingresar(pc, 'bodega')
  await pc.goto(BASE + '#/friccion'); await pc.waitForSelector('[data-friccion] [data-fr]')
  await pc.locator('[data-fr]').first().click()
  await dlg(pc).locator('input[aria-label="Insumo"]').fill('BANDA-ZAP · BANDA PARA ZAPATA 7"'); await dlg(pc).locator('input[aria-label="Cantidad insumo"]').fill('2')
  await dlg(pc).locator('button:has-text("Despachar")').click(); await dlg(pc).locator('[data-insumo="BANDA-ZAP"]').waitFor()
  await dlg(pc).locator('input[aria-label="Insumo"]').fill('REMACHE · REMACHE DE COBRE'); await dlg(pc).locator('input[aria-label="Cantidad insumo"]').fill('40')
  await dlg(pc).locator('button:has-text("Despachar")').click(); await dlg(pc).locator('[data-insumo="REMACHE"]').waitFor()
  ok(true, 'bodega despacha bandas y remaches (salen del kardex)')
  await dlg(pc).locator('button:has-text("Cerrar")').last().click()
  await salir(pc)

  // ------------------------------------------------ Técnico de fricción: entra por su cápsula y trabaja
  await ingresar(pc, 'tecnico', '[data-capsula="friccion"]'); await pc.click('[data-capsula="friccion"]'); await pc.waitForSelector('[data-friccion]')
  const menu = await pc.locator('nav').first().innerText()
  ok(menu.includes('Taller de fricción'), 'el técnico de fricción tiene la cápsula de su taller')
  await pc.locator('[data-fr]').first().click()
  ok(await dlg(pc).locator('button:has-text("Despachar")').count() === 0, 'el técnico no saca insumos del kardex')
  await dlg(pc).locator('button:has-text("Iniciar")').click(); await dlg(pc).locator('text=En proceso').first().waitFor()
  await dlg(pc).locator('button:has-text("Terminada")').click()
  await dlg(pc).locator('input[aria-label="Horas reales"]').fill('3,5'); await dlg(pc).locator('button:has-text("Confirmar terminada")').click()
  await dlg(pc).locator('text=Terminada · por entregar').first().waitFor()
  ok(await dlg(pc).locator('button:has-text("Entregar")').count() === 0, 'terminada; la entrega la hace bodega')
  await foto(pc, 'tecnico_termina')
  await dlg(pc).locator('button:has-text("Cerrar")').last().click()
  await salir(pc)

  // ------------------------------------------------ Bodega: entrega a la OT; recibe 2 para stock y las entra a bodega
  await ingresar(pc, 'bodega')
  await pc.goto(BASE + '#/friccion'); await pc.waitForSelector('[data-friccion] [data-fr]')
  await pc.locator('[data-fr]').first().click()
  await dlg(pc).locator('button:has-text("Entregar")').click(); await dlg(pc).locator('button:has-text("Confirmar entrega")').click()
  await dlg(pc).locator('text=Entregada').first().waitFor(); await dlg(pc).locator('button:has-text("Cerrar")').last().click()
  ok(true, 'bodega entrega las zapatas a la OT')
  await pc.click('button:has-text("Recibir pieza")')
  await dlg(pc).locator('select[aria-label="Pieza y trabajo"]').selectOption({ label: 'ZAPATA DE FRENO · REMACHADO DE BANDA' })
  await dlg(pc).locator('input[aria-label="Cantidad"]').fill('2'); await dlg(pc).locator('button:has-text("Registrar")').click()
  await pc.waitForSelector('[data-fr]:has-text("para stock")')
  await pc.locator('[data-fr]:has-text("para stock")').click()
  await dlg(pc).locator('button:has-text("Terminada")').click(); await dlg(pc).locator('button:has-text("Confirmar terminada")').click()
  await dlg(pc).locator('button:has-text("Entregar")').click()
  await dlg(pc).locator('input[aria-label="Artículo destino"]').fill('ZAP-REC · ZAPATA DE FRENO RECONSTRUIDA')
  await dlg(pc).locator('button:has-text("Confirmar entrega")').click(); await dlg(pc).locator('text=Bodega · ZAP-REC').waitFor()
  ok(true, 'las 2 zapatas para stock entran a bodega como ZAP-REC')
  await dlg(pc).locator('button:has-text("Cerrar")').last().click()
  await pc.click('button:has-text("Todas")'); await foto(pc, 'lista')
  await salir(pc)

  // ------------------------------------------------ Gerente: precio de nueva e indicadores
  await ingresar(pc, 'gerente')
  await pc.goto(BASE + '#/friccion/catalogo'); await pc.waitForSelector('[data-catalogo-friccion]')
  await pc.locator('[data-trabajo="ZAPATA DE FRENO · REMACHADO DE BANDA"] button:has-text("Editar")').click()
  await dlg(pc).locator('input[aria-label="Precio de nueva"]').fill('60'); await dlg(pc).locator('button:has-text("Guardar")').click()
  await pc.waitForSelector('[data-trabajo="ZAPATA DE FRENO · REMACHADO DE BANDA"]:has-text("$60,00")')
  ok(true, 'precio de la zapata nueva: $60')
  await pc.goto(BASE + '#/friccion/indicadores'); await pc.waitForSelector('[data-indicadores-friccion] >> text=Ahorro por reconstruir')
  const t = await pc.locator('[data-indicadores-friccion]').innerText()
  ok(/Piezas reconstruidas\s*6/i.test(t), '6 piezas reconstruidas')
  ok(t.includes('$34,00') && t.includes('$326,00'), 'insumos $34 y ahorro $326 (6 × $60 − $34)')
  await foto(pc, 'indicadores')
  ok(!errores.length, 'sin errores de JavaScript ' + errores.join(' | '))
  await nav.close()
  console.log('PRUEBA FRICCIÓN (navegador) OK')
})().catch(async e => { console.error(e); process.exit(1) })
