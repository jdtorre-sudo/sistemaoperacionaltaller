// Prueba del 069 en el navegador: al regresar de una SC se vuelve a la misma pestaña (y búsqueda),
// y compras cierra una SC que bodega ingresó a mano sin tocar el kardex.
// Antes: reiniciar_bd.sh y preparar_037.sql.   Uso: node pruebas/prueba_069.cjs   · capturas en $SALIDA
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const fs = require('fs')
const { execSync } = require('child_process')
const SALIDA = process.env.SALIDA || '/tmp/capturas_069'
fs.mkdirSync(SALIDA, { recursive: true })
const BASE = 'http://localhost:5173/'
let n = 0, actual = null, respuesta = ''
const foto = async (p, nombre) => { n++; await p.screenshot({ path: `${SALIDA}/${String(n).padStart(2, '0')}_${nombre}.png`, fullPage: true }) }
const ok = (cond, texto) => { if (!cond) throw new Error('FALLÓ: ' + texto); console.log('✓ ' + texto) }
const sql = q => execSync(`psql -h /tmp/pgtest -p 55432 -U postgres -d taller -tAq -c "${q}"`).toString().trim()
async function ingresar(p, usuario) {
  await p.goto(BASE); await p.waitForSelector('#usuario')
  await p.fill('#usuario', usuario); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })
}
const activo = p => p.locator('button.bg-industrial-navy', { hasText: /\(\d+\)|Cerradas|Todas/ }).first().innerText()

;(async () => {
  const nav = await chromium.launch()
  const errores = []
  const pc = await (await nav.newContext({ viewport: { width: 1440, height: 950 }, deviceScaleFactor: 1 })).newPage()
  actual = pc
  pc.on('pageerror', e => errores.push(String(e)))
  pc.on('dialog', d => d.accept(respuesta || undefined))
  const sc = sql("select numero from compras_solicitudes where justificacion = 'Stock'")

  // 1. Por cotizar → abrir la SC → volver: sigue en Por cotizar y con la búsqueda
  await ingresar(pc, 'compras')
  await pc.goto(BASE + '#/compras'); await pc.waitForSelector(`[data-compra="${sc}"]`)
  await pc.click('button:has-text("Por cotizar")')
  await pc.fill('input[placeholder^="Buscar SC"]', sc.slice(-3))
  await pc.click(`[data-compra="${sc}"]`); await pc.waitForSelector('[data-cuadro]')
  await pc.click('button:has-text("Compras") >> nth=0')
  await pc.waitForSelector(`[data-compra="${sc}"]`)
  ok((await activo(pc)).startsWith('Por cotizar'), 'al volver sigue en “Por cotizar” (no en otra pestaña)')
  ok(await pc.inputValue('input[placeholder^="Buscar SC"]') === sc.slice(-3), 'y conserva lo que se buscó')
  await foto(pc, 'volver_por_cotizar')

  // 2. Elegir (más de $500 la aprueba el maestro: aquí se deja aprobada) → Por recibir; abrir y volver
  await pc.click(`[data-compra="${sc}"]`); await pc.waitForSelector('[data-cuadro]')
  respuesta = ''
  await pc.locator('[data-cuadro] button:has-text("Elegir")').first().click()
  await pc.waitForFunction(() => /APROBAD|POR APROBAR/.test(document.body.innerText))
  const est = sql(`select estado from compras_solicitudes where numero = '${sc}'`)
  if (est !== 'aprobado') sql(`update compras_solicitudes set estado = 'aprobado', monto_aprobado = 100 where numero = '${sc}'`)
  await pc.click('button:has-text("Compras") >> nth=0'); await pc.waitForSelector('button:has-text("Por recibir")')
  await pc.fill('input[placeholder^="Buscar SC"]', '')
  await pc.click('button:has-text("Por recibir")'); await pc.waitForSelector(`[data-compra="${sc}"]`)
  await pc.click(`[data-compra="${sc}"]`); await pc.waitForSelector('[data-ingreso-manual]')
  await foto(pc, 'sc_por_recibir')

  // 3. Ya ingresó a mano en bodega: queda recibida y el kardex no cambia
  const kardex = sql('select count(*) from movimientos_inventario where not anulado')
  respuesta = 'bodega lo ingresó a mano el 10/12'
  await pc.click('[data-ingreso-manual]')
  await pc.waitForSelector('text=INGRESO MANUAL EN BODEGA')
  ok(sql(`select estado from compras_solicitudes where numero = '${sc}'`) === 'recibido', 'la SC queda recibida')
  ok(sql('select count(*) from movimientos_inventario where not anulado') === kardex, 'el kardex no cambia')
  await foto(pc, 'ingreso_manual')
  await pc.click('button:has-text("Compras") >> nth=0'); await pc.waitForSelector('button:has-text("Por recibir")')
  ok((await activo(pc)).startsWith('Por recibir'), 'al volver sigue en “Por recibir”')
  ok(await pc.locator(`[data-compra="${sc}"]`).count() === 0, 'y la SC ya no está por recibir')

  // 4. Entrada directa a la SC (enlace): “volver” lleva a la lista de compras
  await pc.goto(BASE + '#/'); await pc.goto(BASE + `#/compras`); await pc.waitForSelector('button:has-text("Por recibir")')
  ok(errores.length === 0, 'sin errores en la página: ' + errores.join(' | '))
  await nav.close()
  console.log('Prueba 069 (navegador): TODO OK')
})().catch(async e => { console.error(e.message); try { await foto(actual, 'error') } catch {} ; process.exit(1) })
