// Prueba del 037 en el navegador: proveedor por línea, entrega incompleta, devolución al proveedor y tempario del técnico.
// Antes: reiniciar_bd.sh y preparar_037.sql.   Uso: node pruebas/prueba_037.cjs   · capturas en $SALIDA
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const fs = require('fs')
const { execSync } = require('child_process')
const SALIDA = process.env.SALIDA || '/tmp/capturas_037'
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
async function salir(p) { await p.evaluate(() => { localStorage.clear(); sessionStorage.clear() }); await p.goto(BASE + '#/'); await p.reload(); await p.waitForSelector('#usuario') }
const dlg = p => p.locator('[role=dialog]').last()

;(async () => {
  const nav = await chromium.launch()
  const errores = []
  const pc = await (await nav.newContext({ viewport: { width: 1440, height: 950 }, deviceScaleFactor: 1 })).newPage()
  actual = pc
  pc.on('pageerror', e => errores.push(String(e)))
  pc.on('dialog', d => d.accept(respuesta || undefined))
  const sc = sql("select id from compras_solicitudes where justificacion = 'Stock'")

  // ------------------------------------------------ 4. Con cotizaciones, bodega ya no edita las líneas
  await ingresar(pc, 'bodega')
  await pc.goto(BASE + '#/compras/sc/' + sc); await pc.waitForSelector('text=Qué se compra')
  ok(await pc.locator('button:has-text("Editar")').count() === 0, 'bodega ya no puede editar la solicitud (hay cotizaciones)')
  await salir(pc)

  // ------------------------------------------------ 1. Proveedor por línea
  await ingresar(pc, 'compras')
  await pc.goto(BASE + '#/compras/sc/' + sc); await pc.waitForSelector('[data-cuadro]')
  await pc.click('button:has-text("Elegir proveedor por línea")')
  ok(await pc.locator('[data-cuadro] input[type=radio]:checked').count() === 2, 'viene marcado lo más barato de cada línea')
  await foto(pc, 'por_linea')
  await pc.click('button:has-text("Adjudicar por línea")'); await pc.waitForSelector('text=Compras aprobadas')
  await pc.waitForSelector('[data-division] >> text=Se dividió por proveedor')
  ok(sql("select count(*) from compras_solicitudes where estado = 'aprobado'") === '2', 'quedan dos compras aprobadas, una por proveedor')
  await pc.click('[data-division] a'); await pc.waitForSelector('[data-division] >> text=Salió de')
  ok(true, 'la nueva enlaza a la original'); await foto(pc, 'dividida')

  // ------------------------------------------------ 3. Llega una parte; el resto no llegará
  await pc.click('button:has-text("Registrar recepción")')
  await dlg(pc).locator('input[aria-label^="Cantidad"]').first().fill('2'); await dlg(pc).locator('button:has-text("Recibir")').click()
  await pc.waitForSelector('text=Falta llegar una parte'); ok(true, 'entrega incompleta: queda pendiente')
  respuesta = 'El proveedor no tiene más stock'
  await pc.click('button:has-text("Cerrar lo pendiente")'); await pc.waitForSelector('text=Pendiente cerrado')
  ok(sql("select estado from compras_solicitudes where solicitud_origen_id is not null") === 'recibido', 'se cierra lo pendiente y queda recibida')

  // ------------------------------------------------ 2. Devolución al proveedor
  await pc.click('button:has-text("Devolver al proveedor")')
  await dlg(pc).locator('input[aria-label^="Devuelve"]').first().fill('1'); await dlg(pc).locator('input[aria-label="Motivo de la devolución"]').fill('Vino roto')
  await foto(pc, 'devolucion')
  await dlg(pc).locator('button:has-text("Registrar devolución")').click(); await pc.waitForSelector('[data-devoluciones] >> text=Lo repone')
  ok(sql("select estado from compras_solicitudes where solicitud_origen_id is not null") === 'recibido_parcial', 'si el proveedor lo repone, vuelve a quedar pendiente')
  ok(sql("select count(*) from movimientos_inventario where observacion like 'Devolución a proveedor%'") === '1', 'y sale del kardex')
  await foto(pc, 'devuelto')
  await salir(pc)

  // ------------------------------------------------ 5. Tempario para el técnico
  await ingresar(pc, 'tecnico')
  await pc.goto(BASE + '#/'); await pc.click('[data-capsula="tempario"]'); await pc.waitForSelector('[data-tempario]')
  await pc.locator('[data-sistema]').first().locator('button').click()
  ok(await pc.locator('[data-tempario] td:has-text(" h")').count() > 0, 'el técnico ve las horas estándar de cada trabajo')
  await pc.fill('input[aria-label="Buscar en el tempario"]', 'zzzz'); await pc.waitForSelector('text=Nada con')
  await pc.fill('input[aria-label="Buscar en el tempario"]', ''); await foto(pc, 'tempario')

  ok(!errores.length, 'sin errores de JavaScript' + (errores.length ? ': ' + errores.join(' | ') : ''))
  await nav.close()
  console.log('PRUEBA 037 EN NAVEGADOR OK')
})().catch(async e => { console.error(e); if (actual) await actual.screenshot({ path: `${SALIDA}/ERROR.png`, fullPage: true }).catch(() => {}); process.exit(1) })
