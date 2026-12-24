// Prueba de pantalla del 100: OT de unidad parada en rojo y filtro, tiempo total, día por trabajo, novedad al pasar el estándar,
// revisión de 20 puntos, marca de llanta y OT de reparación para stock.
// Antes: sh pruebas/reiniciar_bd.sh && psql ... -f pruebas/prueba_100.sql; Vite (5173) + simulador.
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const { execSync } = require('child_process')
const BASE = 'http://localhost:5173/'
const SALIDA = process.env.SALIDA || '/tmp/capturas_100'
const ok = (c, t) => { if (!c) throw new Error('FALLÓ: ' + t); console.log('✓ ' + t) }
const sql = q => execSync('psql -h /tmp/pgtest -p 55432 -U postgres -d taller -Atq -v ON_ERROR_STOP=1', { input: q, stdio: ['pipe', 'pipe', 'pipe'] }).toString().trim()
async function ingresar(p, usuario) {
  await p.evaluate(() => { localStorage.clear(); sessionStorage.clear() }).catch(() => undefined)
  await p.goto(BASE + '#/'); await p.reload(); await p.waitForSelector('#usuario')
  await p.fill('#usuario', usuario); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })
}
;(async () => {
  require('fs').mkdirSync(SALIDA, { recursive: true })
  const nav = await chromium.launch(); const errores = []
  const p = await nav.newPage({ viewport: { width: 1440, height: 1000 }, timezoneId: 'America/Guayaquil' })
  p.on('pageerror', e => errores.push(String(e)))
  const ot = sql("select id from ordenes_trabajo where id_local = 'dddddddd-0100-0000-0000-000000000001'")
  const ot2 = sql("select id from ordenes_trabajo where id_local = 'dddddddd-0100-0000-0000-000000000003'")
  // El trabajo pasa a bloques de 0:10 con estándar de 0:30 para probar la novedad
  sql(`update ot_trabajos set modo_horas = 'bloques', horas_unitarias = 1.0/6, horas_tempario = 0.5, cantidad = 2, estado = 'en_proceso' where orden_trabajo_id = '${ot}'`)

  await ingresar(p, 'jefe')
  await p.goto(BASE + '#/ot'); await p.waitForSelector('[data-filtro-parados]'); await p.waitForSelector('[data-pildora-parado]')
  ok(await p.locator('[data-pildora-parado]').count() === 1, 'la OT de la unidad parada sale con la etiqueta UNIDAD PARADA')
  await p.click('[data-filtro-parados]'); await p.waitForTimeout(300)
  ok(await p.locator('[data-pildora-parado]').count() === 1 && (await p.content()).includes('DP176'), 'el botón Parados deja solo esa OT')
  await p.screenshot({ path: SALIDA + '/lista_parados.png' })

  await p.goto(BASE + `#/ot/${ot}?pestana=MO`); await p.waitForSelector('[data-total-tiempo]')
  ok(await p.locator('[data-parado-ot]').count() === 1, 'dentro de la OT dice UNIDAD PARADA')
  ok((await p.locator('[data-total-tiempo]').innerText()).toLowerCase().includes('tiempo total'), 'sale el tiempo total de los trabajos')
  ok(await p.locator('[data-dia-trabajo="1"] input').inputValue() !== '', 'la columna Día trae la fecha del trabajo')
  // Pasar el estándar: 6 veces de 0:10 = 1:00 > 0:30
  const caja = p.locator('[data-tiempo-trabajo="1"] input').first()
  await caja.fill('6'); await caja.press('Enter'); await caja.blur()
  await p.waitForSelector('[data-guardar-novedad]')
  ok(true, 'al pasar el estándar se abre la ventana para poner la novedad')
  await p.fill('input[aria-label="Qué pasó"]', 'Pernos soldados, hubo que cortarlos')
  await p.click('[data-guardar-novedad]'); await p.waitForSelector('[data-novedad-pendiente]')
  ok(sql(`select count(*) from ot_imprevistos where orden_trabajo_id = '${ot}' and estado = 'pendiente' and minutos = 30`) === '1', 'queda una novedad pendiente de 30 minutos en ese trabajo')
  ok(sql(`select cantidad from ot_trabajos where orden_trabajo_id = '${ot}'`).startsWith('6'), 'y se guarda el tiempo registrado')
  await p.locator('[data-grilla-mano-obra]').screenshot({ path: SALIDA + '/trabajos_total_novedad.png' })

  await p.goto(BASE + `#/ot/${ot}?pestana=QC`); await p.waitForSelector('[data-revision-20]')
  ok((await p.locator('[data-revision-20]').innerText()).includes('PENDIENTE'), 'al reabrir el trabajo la revisión de 20 puntos vuelve a pendiente')
  sql(`update ot_trabajos set estado = 'terminado' where orden_trabajo_id = '${ot}'`)
  await p.reload(); await p.waitForSelector('[data-hacer-revision]'); await p.click('[data-hacer-revision]'); await p.waitForSelector('[data-todo-bien]')
  ok(await p.locator('button[data-estado="bien"]').count() === 20, 'la ventana tiene los 20 puntos')
  await p.click('[data-todo-bien]'); await p.click('[data-guardar-revision]'); await p.waitForSelector('text=REVISADA · TODO BIEN')
  ok(true, 'se rehace la revisión con todo bien')
  ok(sql(`select count(*) from ot_control_calidad where orden_trabajo_id = '${ot}' and not anulado and taller = 'mecanica'`) === '1', 'queda una sola revisión vigente')
  await p.locator('[data-revision-20]').screenshot({ path: SALIDA + '/revision_20.png' })

  await ingresar(p, 'bodega')
  await p.goto(BASE + `#/ot/${ot}?pestana=6`); await p.waitForSelector('[data-marca-llanta]')
  ok((await p.locator('[data-marca-llanta]').innerText()).includes('MICHELIN'), 'la línea de la llanta muestra la marca')
  await p.goto(BASE + `#/ot/${ot2}?pestana=6`); await p.waitForSelector('[data-ingreso-reparado]')
  ok(await p.locator('[data-fila-ingreso]').count() === 1, 'la OT de reparación para stock muestra lo que entró a bodega')
  await p.click('[data-nuevo-ingreso]'); await p.fill('input[aria-label="Buscar artículo"]', 'BAT-T100'); await p.click('button:has-text("BATERIA 12V PRUEBA")')
  await p.fill('input[aria-label="Cantidad"]', '2'); await p.click('[data-guardar-ingreso]')
  await p.waitForFunction(() => document.querySelectorAll('[data-fila-ingreso]').length === 2)
  ok(sql("select sum(entrada - salida) from movimientos_inventario where articulo_id = 'aaaaaaaa-0100-0000-0000-000000000002' and not anulado").startsWith('6'), 'el bodeguero registra otro ingreso y suma al saldo')
  await p.locator('[data-ingreso-reparado]').screenshot({ path: SALIDA + '/ingreso_reparado.png' })
  ok(!errores.length, 'sin errores de la página ' + errores.join(' | '))
  await nav.close(); console.log('OK prueba 100 de pantalla')
})().catch(e => { console.error(e.message); process.exit(1) })
