// Prueba 067 en pantalla: el maestro da "Líneas libres en la OT" y quita "Montacargas" a usuarios elegidos (Maestros → Usuarios → Dar un permiso a varios).
// Antes: reiniciar_bd.sh (con 067) y Vite + simulador.   Uso: node pruebas/prueba_067.cjs   · capturas en $SALIDA
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const fs = require('fs')
const { execSync } = require('child_process')
const SALIDA = process.env.SALIDA || '/tmp/capturas_067'
fs.mkdirSync(SALIDA, { recursive: true })
const BASE = 'http://localhost:5173/'
const ok = (c, t) => { if (!c) throw new Error('FALLÓ: ' + t); console.log('✓ ' + t) }
const sql = q => execSync('psql -h /tmp/pgtest -p 55432 -U postgres -d taller -Atq', { input: q }).toString().trim()
async function ingresar(p, usuario) {
  await p.evaluate(() => { localStorage.clear(); sessionStorage.clear() }).catch(() => undefined)
  await p.goto(BASE + '#/'); await p.reload(); await p.waitForSelector('#usuario')
  await p.fill('#usuario', usuario); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })
}
const JEFE = 'Jorge Salazar'

;(async () => {
  const nav = await chromium.launch(); const errores = []
  const p = await (await nav.newContext({ viewport: { width: 1440, height: 950 }, deviceScaleFactor: 1 })).newPage()
  p.on('pageerror', e => errores.push(e.message))
  const ot = sql(`set role authenticated; set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
    select abrir_ot(jsonb_build_object('id_local', gen_random_uuid(), 'vehiculo_id', (select id from vehiculos where codigo = 'DP1034'), 'lectura', 48100, 'motivo_ingreso', 'correctivo')) ->> 'ot_id';`).split('\n').pop()

  // ---------- Antes: el supervisor ve las líneas pero no puede agregar
  await ingresar(p, 'jefe')
  await p.goto(BASE + `#/ot/${ot}`); await p.waitForSelector('text=Líneas libres de ventas')
  ok(await p.locator('[data-agregar-linea-venta]').count() === 0, 'sin el permiso, el supervisor no tiene “Agregar línea libre”')

  // ---------- Maestro: dar un permiso a varios
  await ingresar(p, 'admin')
  await p.goto(BASE + '#/maestros/usuarios'); await p.click('[data-permiso-varios]'); await p.waitForSelector('[data-permiso-varios-ventana]')
  ok(await p.locator('[aria-label="Permiso a dar"]').inputValue() === 'lineas_ot', 'la ventana empieza con “Líneas libres en la OT”')
  ok(await p.locator('[data-usuario-permiso="Víctor Ventas"] input').isDisabled() && await p.locator('[data-usuario-permiso="Víctor Ventas"] input').isChecked(), 'ventas lo tiene por su rol (marcado y fijo)')
  await p.locator(`[data-usuario-permiso="${JEFE}"] input`).check()
  await p.screenshot({ path: `${SALIDA}/01_permiso_a_varios.png` })
  await p.click('[data-guardar-permiso-varios]'); await p.waitForSelector('text=Permisos guardados')
  ok(sql(`select 'lineas_ot' = any(permisos_extra) from usuarios where correo = 'jefe@taller.local'`) === 't', 'el supervisor queda con el permiso')
  // Montacargas: quitárselo
  await p.click('[data-permiso-varios]'); await p.locator('[aria-label="Permiso a dar"]').selectOption('montacargas')
  ok(await p.locator(`[data-usuario-permiso="${JEFE}"] input`).isChecked(), 'en Montacargas el supervisor sale marcado (se lo dejó el 067)')
  ok(await p.locator('[data-usuario-permiso="Gabriela Gerente"] input').isDisabled(), 'el gerente lo tiene siempre')
  await p.locator(`[data-usuario-permiso="${JEFE}"] input`).uncheck()
  await p.click('[data-guardar-permiso-varios]'); await p.waitForSelector('text=Permisos guardados')
  ok(sql(`select 'montacargas' = any(permisos_extra) from usuarios where correo = 'jefe@taller.local'`) === 'f', 'se le quitó montacargas')

  // ---------- Supervisor: ahora agrega la línea libre y ya no ve Montacargas
  await ingresar(p, 'jefe')
  ok(await p.locator('nav a:has-text("Montacargas")').count() === 0, 'sin el permiso, el supervisor no ve Montacargas en el menú')
  await p.goto(BASE + `#/ot/${ot}`); await p.waitForSelector('text=Líneas libres de ventas')
  await p.click('text=Líneas libres de ventas'); await p.click('[data-agregar-linea-venta]')
  const dlg = p.locator('[role=dialog]')
  await dlg.locator('input').nth(0).fill('Lavado de la unidad'); await dlg.locator('input').nth(3).fill('15')
  await p.screenshot({ path: `${SALIDA}/02_supervisor_linea_libre.png` })
  await dlg.locator('button:has-text("Guardar")').click(); await p.waitForSelector('[data-lineas-ventas] >> text=Lavado de la unidad')
  ok(sql(`select count(*) from ot_lineas_ventas where orden_trabajo_id = '${ot}' and precio_unitario = 15`) === '1', 'con el permiso, el supervisor guarda la línea libre')
  ok(!errores.length, 'sin errores en la página ' + errores.join(' | '))
  await nav.close(); console.log('Prueba 067 en pantalla: TODO OK')
})().catch(e => { console.error(e); process.exit(1) })
