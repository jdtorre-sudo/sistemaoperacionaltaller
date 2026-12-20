// Prueba 060 en pantalla: cambiar el tipo de la OT y líneas libres de ventas. Antes: reiniciar_bd.sh (con 060).
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const fs = require('fs')
const { execSync } = require('child_process')
const SALIDA = process.env.SALIDA || '/tmp/capturas_060'
fs.mkdirSync(SALIDA, { recursive: true })
const BASE = 'http://localhost:5173/'
let n = 0
const foto = async (p, nombre) => { n++; await p.screenshot({ path: `${SALIDA}/${String(n).padStart(2, '0')}_${nombre}.png`, fullPage: true }) }
const ok = (c, t) => { if (!c) throw new Error('FALLÓ: ' + t); console.log('✓ ' + t) }
const sql = q => execSync('psql -h /tmp/pgtest -p 55432 -U postgres -d taller -Atq', { input: q }).toString().trim()
async function ingresar(p, usuario) {
  await p.evaluate(() => { localStorage.clear(); sessionStorage.clear() }).catch(() => undefined)
  await p.goto(BASE + '#/'); await p.reload(); await p.waitForSelector('#usuario')
  await p.fill('#usuario', usuario); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })
}

;(async () => {
  const nav = await chromium.launch(); const errores = []
  const p = await (await nav.newContext({ viewport: { width: 1440, height: 950 }, deviceScaleFactor: 1 })).newPage()
  p.on('pageerror', e => errores.push(String(e)))
  const ot = sql(`set role authenticated; set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
    select abrir_ot(jsonb_build_object('id_local', gen_random_uuid(), 'vehiculo_id', (select id from vehiculos where codigo = 'DC001'), 'lectura', 999999, 'motivo_ingreso', 'correctivo')) ->> 'ot_id';`).split('\n').pop()

  // ---------------- Supervisor: cambiar el tipo
  await ingresar(p, 'jefe')
  await p.goto(BASE + `#/ot/${ot}`); await p.waitForSelector('[data-cambiar-tipo]')
  await p.click('[data-cambiar-tipo]'); await p.waitForSelector('[data-modal-tipo]')
  ok(await p.locator('[data-tipo-ot="correctivo"]').count() === 0 && await p.locator('[data-tipo-ot="fabricacion"]').count() === 0, 'no ofrece el tipo actual ni fabricación')
  await p.click('[data-tipo-ot="preventivo"]')
  ok(await p.locator('[data-guardar-tipo]').isDisabled(), 'sin motivo no deja cambiar')
  await p.fill('input[aria-label="Motivo del cambio"]', 'Venía a su mantenimiento de 48K'); await foto(p, 'cambiar_tipo')
  await p.click('[data-guardar-tipo]'); await p.waitForSelector('text=Tipo de OT cambiado')
  ok(sql(`select motivo_ingreso from ordenes_trabajo where id = '${ot}'`) === 'preventivo', 'la OT queda como Preventivo')
  await p.click('summary:has-text("Historial de estados")')
  ok(await p.locator('text=Tipo cambiado: Correctivo → Preventivo. Motivo: Venía a su mantenimiento de 48K').count() === 1, 'el cambio aparece en el historial con el motivo')
  await p.click('[data-tab="$"]'); await p.waitForSelector('[data-segmento="$"]'); await p.waitForSelector('[data-lineas-ventas]')
  ok(await p.locator('[data-lineas-ventas]').count() === 1 && await p.locator('[data-agregar-linea-venta]').count() === 0, 'el supervisor ve las líneas de ventas pero no puede agregarlas')

  // ---------------- Ventas: línea libre
  await ingresar(p, 'ventas')
  ok(await p.locator('nav a:has-text("Órdenes de trabajo")').count() > 0, 'ventas ya ve Órdenes de trabajo en el menú')
  await p.goto(BASE + `#/ot/${ot}`); await p.waitForSelector('[data-lineas-ventas]')
  ok(await p.locator('[data-cambiar-tipo]').count() === 0, 'ventas no puede cambiar el tipo')
  await p.click('[data-agregar-linea-venta]')
  await p.fill('input[aria-label="Descripción de la línea"]', 'Lavado y engrase de la unidad'); await p.fill('input[aria-label="Cantidad"]', '2'); await p.fill('input[aria-label="Precio unitario"]', '12,50')
  ok(await p.locator('text=Total: $25').count() + await p.locator('text=Total: 25').count() > 0, 'muestra el total antes de guardar')
  await p.click('[data-guardar-linea-venta]'); await p.waitForSelector('[data-linea-venta="Lavado y engrase de la unidad"]')
  ok((await p.locator('[data-total-ventas]').innerText()).includes('25'), 'la línea queda en la OT con su total')
  await foto(p, 'linea_ventas')
  await p.locator('[data-linea-venta] button:has-text("Anular")').click()
  await p.locator('[data-linea-venta] input, [role="dialog"] input, textarea').last().fill('Se cobró en la cotización')
  await p.locator('button:has-text("Confirmar"), button:has-text("Anular")').last().click()
  await p.waitForSelector('text=Línea anulada')
  ok(sql(`select anulado::text || '|' || anulado_motivo from ot_lineas_ventas`) === 'true|Se cobró en la cotización', 'ventas anula la línea con motivo (no se borra)')

  // ---------------- Técnico: no ve precios
  await ingresar(p, 'tecnico')
  await p.goto(BASE + `#/ot/${ot}`); await p.waitForTimeout(2500)
  ok(await p.locator('[data-lineas-ventas]').count() === 0 && await p.locator('[data-tab="$"]').count() === 0, 'el técnico no ve las líneas de ventas')

  ok(!errores.length, 'sin errores en la página' + (errores.length ? ': ' + errores.join(' | ') : ''))
  await nav.close()
  console.log('Prueba 060 en pantalla: TODO OK · capturas en ' + SALIDA)
})().catch(e => { console.error(e.message); process.exit(1) })
