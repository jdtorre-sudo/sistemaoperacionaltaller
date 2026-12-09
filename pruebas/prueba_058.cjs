// Prueba 058 en pantalla: botón "Sincronizar ahora" de la flota y buscador de choferes por apellido en la OT.
// Antes: reiniciar_bd.sh (con 058) y una clave en la variable CLAVE (CLAVE=$(psql … -Atc "select generar_clave_flota_pc()")).
const { chromium } = require('playwright')
const { execSync } = require('child_process')
const fs = require('fs')
const BASE = 'http://localhost:5173/'
const ok = (c, t) => { if (!c) throw new Error('FALLÓ: ' + t); console.log('✓ ' + t) }
const sql = q => execSync('psql -h /tmp/pgtest -p 55432 -U postgres -d taller -Atq', { input: q }).toString().trim()
;(async () => {
  const nav = await chromium.launch(); const errores = []
  const p = await (await nav.newContext({ viewport: { width: 1440, height: 950 } })).newPage()
  p.on('pageerror', e => errores.push(String(e))); p.on('dialog', d => d.accept())
  await p.goto(BASE); await p.waitForSelector('#usuario')
  await p.fill('#usuario', 'jefe'); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForTimeout(1500)

  // ---- Buscador de choferes en la OT
  await p.goto(BASE + '#/ot/nueva'); await p.waitForSelector('#buscar-vehiculo')
  await p.fill('#buscar-vehiculo', 'DP151'); await p.click('button:has-text("DP151")')
  if (await p.locator('[data-chofer-elegido]').count()) await p.click('[data-chofer-elegido] button:has-text("Cambiar")')
  await p.fill('input[aria-label="Chofer"]', 'quinonez')
  ok(await p.locator('[data-chofer-opcion]').count() === 1, 'escribiendo el apellido sin tilde aparece solo ese chofer')
  await p.click('[data-chofer-opcion]:has-text("Quiñónez Bravo")')
  ok(await p.locator('[data-chofer-elegido] >> text=Quiñónez Bravo Ángel David').count() === 1, 'queda elegido (apellidos primero)')
  await p.click('[data-chofer-elegido] button:has-text("Cambiar")'); await p.fill('input[aria-label="Chofer"]', '0923456789')
  ok(await p.locator('[data-chofer-opcion]:has-text("Mendoza Ruiz")').count() === 1, 'también por cédula')

  // ---- Sincronizar ahora
  await p.goto(BASE + '#/flota'); await p.waitForSelector('[data-sincronizar-ahora]')
  await p.click('[data-sincronizacion-flota] summary span'); await p.waitForSelector('[data-estado-pc]')
  ok(await p.locator('[data-estado-pc] >> text=sin conexión').count() === 1, 'si la PC no ha dado señal, lo dice')
  await p.click('[data-sincronizar-ahora]'); await p.waitForSelector('text=Sincronizando…')
  ok(sql("select count(*) from flota_pedidos_sincronizar where atendido_en is null") === '1', 'el botón deja un pedido para la PC')
  // La PC (simulada) ve el pedido y sincroniza
  const flota = fs.readFileSync('pruebas/flota_api_prueba.json', 'utf8').replace(/'/g, "''")
  ok(sql(`select consulta_flota_pc('${process.env.CLAVE}')->>'sincronizar'`) === 'true', 'la PC ve el pedido')
  sql(`select sincronizar_flota_pc('${flota}'::jsonb, '${process.env.CLAVE}')`)
  await p.waitForSelector('text=Flota sincronizada', { timeout: 20000 })
  ok(await p.locator('[data-sincronizar-ahora]:has-text("Sincronizar ahora")').isEnabled(), 'al llegar los datos avisa y el botón vuelve a estar listo')
  ok(await p.locator('[data-estado-pc] >> text=PC de la oficina conectada').count() === 1, 'muestra la PC conectada')
  ok(!errores.length, 'sin errores de JavaScript ' + errores.join(' | '))
  console.log('Prueba 058 (pantalla): TODO OK'); await nav.close()
})().catch(e => { console.error(e.message); process.exit(1) })
