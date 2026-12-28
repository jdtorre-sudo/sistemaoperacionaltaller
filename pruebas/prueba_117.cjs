// Prueba de pantalla del 117: baterías por serie. Bodega registra series, despacha en la OT con el casco,
// el técnico sube la foto instalada y la OT ya puede cerrar; el casco cambia de estado.
// Antes: sh pruebas/reiniciar_bd.sh && psql ... -f pruebas/preparar_fase13.sql -f pruebas/preparar_117.sql; Vite (5173) + simulador.
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const { execSync } = require('child_process')
const BASE = 'http://localhost:5173/'
const SALIDA = process.env.SALIDA || '/tmp/capturas_117'
const ok = (c, t) => { if (!c) throw new Error('FALLÓ: ' + t); console.log('✓ ' + t) }
const sql = q => execSync('psql -h /tmp/pgtest -p 55432 -U postgres -d taller -Atq -v ON_ERROR_STOP=1', { input: q, stdio: ['pipe', 'pipe', 'pipe'] }).toString().trim()
// 1 px PNG para las fotos
const PNG = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==', 'base64')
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
  await p.route('**/api/fotos/**', r => r.request().method() === 'POST' ? r.fulfill({ status: 200, contentType: 'application/json', body: '{"ok":true}' }) : r.fulfill({ status: 200, contentType: 'image/png', body: PNG }))
  const ot = sql("select id from ordenes_trabajo where id_local = 'dddddddd-0117-0000-0000-000000000001'")

  await ingresar(p, 'bodega')
  await p.goto(BASE + '#/inventarios/baterias'); await p.waitForSelector('[data-baterias]')
  ok(true, 'bodega ve la pestaña Baterías')
  await p.click('[data-registrar-baterias]'); await p.waitForSelector('[data-articulo-bateria]')
  const opc = await p.locator('[data-articulo-bateria] option').allInnerTexts()
  ok(opc.some(o => o.includes('BAT-T117')) && !opc.some(o => o.includes('FIL-T117')), 'la lista de artículos muestra solo baterías')
  await p.selectOption('[data-articulo-bateria]', { label: opc.find(o => o.includes('BAT-T117')) })
  await p.fill('[data-series-baterias]', 'ab-1001\nAB1002\nAB 1003')
  await p.click('[data-guardar-baterias]'); await p.waitForSelector('[data-bateria="AB1003"]')
  ok(sql("select count(*) from baterias where estado = 'bodega'") === '3', 'quedan 3 baterías en bodega con su serie (limpias: AB1001, AB1002, AB1003)')
  ok(await p.locator('text=no cuadran').count() === 0, 'kardex (3) y series (3) cuadran')
  await p.screenshot({ path: SALIDA + '/baterias_bodega.png' })

  // Despacho en la OT
  await p.goto(BASE + `#/ot/${ot}?pestana=6`); await p.click('button:has-text("Un repuesto")')
  await p.fill('input[placeholder^="Escriba el código"]', 'BAT-T117'); await p.click('button:has-text("BATERIA 12V 27 PLACAS PRUEBA")')
  await p.waitForSelector('[data-despacho-bateria]')
  ok(await p.locator('[data-foto-retirado]').count() === 0, 'para batería se pide la foto del casco en lugar de la del repuesto retirado')
  await p.waitForFunction(() => document.querySelectorAll('datalist[id^=series-bodega] option').length === 3)
  await p.locator('select[aria-label="Técnico que retira"]').selectOption({ index: 1 })
  // sin la foto del casco no deja (122: la serie del casco es opcional, la foto no)
  await p.fill('[data-serie-nueva]', 'AB1002')
  await p.click('[data-guardar-repuesto]'); await p.waitForSelector('text=Tome la foto del casco')
  ok(sql(`select count(*) from ot_repuestos where orden_trabajo_id = '${ot}'`) === '0', 'sin la foto del casco no sale la batería')
  await p.fill('[data-serie-casco]', 'vieja-555'); await p.selectOption('[data-estado-casco]', 'reclamo')
  await p.setInputFiles('[data-foto-casco] input', { name: 'casco.png', mimeType: 'image/png', buffer: PNG })
  await p.screenshot({ path: SALIDA + '/despacho_bateria.png' })
  await p.click('[data-guardar-repuesto]'); await p.waitForSelector('[data-revisar-bateria="AB1002"]')
  ok(sql("select estado || ' ' || (select codigo from vehiculos where id = vehiculo_id) from baterias where serie = 'AB1002'") === 'instalada DP176', 'la nueva queda instalada en el DP176')
  ok(sql("select estado || ' ' || origen from baterias where serie = 'VIEJA555'") === 'reclamo existente', 'el casco queda en bodega para reclamo')
  ok(sql("select count(*) from baterias_movimientos where tipo = 'retiro' and foto_casco like 'ot/%bateria_casco%'") === '1', 'se guardó la foto del casco')
  ok(await p.locator('[data-lado="instalada"] >> text=Falta la foto').count() === 1, 'la OT avisa que falta la foto de la batería instalada')
  const cond = sql(`select (c->>'ok') from jsonb_array_elements(condiciones_cierre_ot('${ot}')) c where c->>'k' = 'baterias'`)
  ok(cond === 'false', 'la OT no se puede cerrar sin la foto')
  await p.setInputFiles('[data-subir-foto="instalada"] input', { name: 'instalada.png', mimeType: 'image/png', buffer: PNG })
  await p.waitForSelector('[data-lado="instalada"] >> text=Por revisar')
  ok(sql("select count(*) from baterias_movimientos where tipo = 'instalacion' and foto_instalada like '%bateria_instalada%'") === '1', 'se guarda la foto instalada y queda por revisar (118)')
  ok(await p.locator('[data-coincide]').count() === 0, 'bodega no ve los botones para revisar')
  await p.locator('[data-baterias-ot]').screenshot({ path: SALIDA + '/bateria_ot.png' })

  // Casco: cambio de estado con detalle
  await p.goto(BASE + '#/inventarios/baterias'); await p.waitForSelector('[data-bateria="VIEJA555"]')
  ok((await p.locator('[data-n-cascos]').innerText()).trim() === '1', 'la tarjeta Cascos en bodega cuenta 1')
  await p.click('[data-bateria="VIEJA555"]'); await p.waitForSelector('[data-cambiar-estado]')
  await p.selectOption('[data-nuevo-estado]', 'salida'); await p.click('[data-guardar-estado]')
  await p.waitForSelector('text=Escriba el detalle')
  await p.fill('[data-obs-estado]', 'Entregada al proveedor para garantía'); await p.click('[data-guardar-estado]')
  await p.waitForSelector('[data-cambiar-estado]', { state: 'detached' })
  ok(sql("select estado from baterias where serie = 'VIEJA555'") === 'salida', 'el casco sale con el detalle de a quién se entregó')
  await p.click('[data-bateria="AB1002"]'); await p.waitForSelector('text=Instalada en la OT')
  await p.waitForTimeout(500)
  await p.screenshot({ path: SALIDA + '/historia_bateria.png' })
  ok(!errores.length, 'sin errores de la página ' + errores.join(' | '))
  await nav.close(); console.log('OK prueba 117 de pantalla')
})().catch(e => { console.error(e.message); process.exit(1) })
