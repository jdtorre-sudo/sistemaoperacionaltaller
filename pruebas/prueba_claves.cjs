// Prueba de contraseñas en el navegador: cada usuario cambia la suya (con la actual), el maestro ve quién la cambió,
// puede apagar el cambio propio y ponerla él. Antes: reiniciar_bd.sh (y reiniciar el simulador para volver a las claves de prueba).
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const { execSync } = require('child_process')
const BASE = 'http://localhost:5173/'
const ok = (cond, texto) => { if (!cond) throw new Error('FALLÓ: ' + texto); console.log('✓ ' + texto) }
const dlg = p => p.locator('[role=dialog]').last()
async function ingresar(p, usuario, clave = 'prueba123') {
  await p.goto(BASE); await p.waitForSelector('#usuario')
  await p.fill('#usuario', usuario); await p.fill('#clave', clave); await p.click('button:has-text("Ingresar")')
}
async function salir(p) { await p.evaluate(() => { localStorage.clear(); sessionStorage.clear(); indexedDB.deleteDatabase('keyval-store') }); await p.goto(BASE + '#/'); await p.reload(); await p.waitForSelector('#usuario') }

;(async () => {
  const nav = await chromium.launch()
  const errores = []
  const pc = await (await nav.newContext({ viewport: { width: 1440, height: 950 } })).newPage()
  pc.on('pageerror', e => errores.push(String(e)))

  // El técnico cambia su contraseña
  await ingresar(pc, 'tecnico'); await pc.waitForSelector('[data-lanzador]')
  await pc.click('button[aria-label="Mi cuenta"]'); await dlg(pc).locator('[data-mi-cuenta]').waitFor()
  await dlg(pc).locator('input[aria-label="Contraseña actual"]').fill('equivocada')
  await dlg(pc).locator('input[aria-label="Contraseña nueva"]').fill('nueva12345'); await dlg(pc).locator('input[aria-label="Repetir contraseña nueva"]').fill('nueva12345')
  await dlg(pc).locator('button:has-text("Cambiar contraseña")').click(); await dlg(pc).locator('text=La contraseña actual no es correcta').waitFor()
  ok(true, 'con la contraseña actual equivocada no deja cambiarla')
  await dlg(pc).locator('input[aria-label="Contraseña actual"]').fill('prueba123')
  await dlg(pc).locator('button:has-text("Cambiar contraseña")').click(); await pc.waitForSelector('text=Contraseña cambiada')
  ok(true, 'el técnico cambió su contraseña')
  await salir(pc)
  await ingresar(pc, 'tecnico', 'prueba123'); await pc.waitForSelector('text=Usuario o contraseña incorrectos')
  ok(true, 'la contraseña vieja ya no sirve')
  await ingresar(pc, 'tecnico', 'nueva12345'); await pc.waitForSelector('[data-lanzador]')
  ok(true, 'entra con la nueva'); await salir(pc)

  // El maestro ve quién la cambió y la vuelve a poner él
  await ingresar(pc, 'admin'); await pc.waitForSelector('[data-lanzador]')
  await pc.goto(BASE + '#/maestros/usuarios'); await pc.fill('input[aria-label="Buscar usuario"]', 'Carlos Mora')
  await pc.waitForSelector('tbody tr [data-clave-cambiada]:has-text("La cambió la persona")')
  ok(true, 'el maestro ve que la persona cambió su contraseña (y la fecha)')
  await pc.click('tbody tr button[title="Cambiar contraseña"]'); await dlg(pc).locator('input').fill('prueba123'); await dlg(pc).locator('button.btn-azul').click()
  await pc.waitForSelector('tbody tr [data-clave-cambiada]:has-text("La puso el maestro")')
  ok(true, 'el maestro le pone otra y queda “La puso el maestro”')
  await salir(pc)

  // El proveedor también cambia la suya desde su portal; el maestro se la vuelve a poner
  await ingresar(pc, 'proveedor'); await pc.waitForSelector('text=Portal de proveedores')
  await pc.click('button[aria-label="Mi cuenta"]'); await dlg(pc).locator('input[aria-label="Contraseña actual"]').fill('prueba123')
  await dlg(pc).locator('input[aria-label="Contraseña nueva"]').fill('proveedor2026'); await dlg(pc).locator('input[aria-label="Repetir contraseña nueva"]').fill('proveedor2026')
  await dlg(pc).locator('button:has-text("Cambiar contraseña")').click(); await pc.waitForSelector('text=Contraseña cambiada')
  await salir(pc); await ingresar(pc, 'proveedor', 'proveedor2026'); await pc.waitForSelector('text=Portal de proveedores')
  ok(true, 'el proveedor cambia su contraseña desde su portal y entra con la nueva'); await salir(pc)
  await ingresar(pc, 'admin'); await pc.waitForSelector('[data-lanzador]')
  await pc.goto(BASE + '#/maestros/usuarios'); await pc.fill('input[aria-label="Buscar usuario"]', 'Taller Externo Pruebas')
  await pc.waitForSelector('tbody tr [data-clave-cambiada]:has-text("La cambió la persona")')
  await pc.click('tbody tr button[title="Cambiar contraseña"]'); await dlg(pc).locator('input').fill('prueba123'); await dlg(pc).locator('button.btn-azul').click()
  await pc.waitForSelector('tbody tr [data-clave-cambiada]:has-text("La puso el maestro")'); await salir(pc)

  // Con el cambio propio apagado
  execSync(`psql -h /tmp/pgtest -p 55432 -U postgres -d taller -qc "update configuracion set valor = 'no' where clave = 'permitir_cambio_clave'"`)
  await ingresar(pc, 'tecnico'); await pc.waitForSelector('[data-lanzador]')
  await pc.click('button[aria-label="Mi cuenta"]'); await dlg(pc).locator('text=Las contraseñas las pone el maestro').waitFor()
  ok(await dlg(pc).locator('input[aria-label="Contraseña nueva"]').count() === 0, 'con el parámetro en “no” el usuario no puede cambiarla')
  execSync(`psql -h /tmp/pgtest -p 55432 -U postgres -d taller -qc "update configuracion set valor = 'si' where clave = 'permitir_cambio_clave'"`)

  ok(!errores.length, 'sin errores de JavaScript ' + errores.join(' | '))
  await nav.close()
  console.log('PRUEBA CLAVES OK')
})().catch(e => { console.error(e); process.exit(1) })
