// Prueba de pantalla del 093: la OT de un carro rentado pide ligar una cotización de Ventas para cerrarse.
// Antes: sh pruebas/reiniciar_bd.sh && psql ... -f pruebas/preparar_093.sql; Vite + simulador.
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const { execSync } = require('child_process')
const BASE = 'http://localhost:5173/'
const SALIDA = process.env.SALIDA || '/tmp/capturas_093'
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
  const ot = sql("select o.id from ordenes_trabajo o join vehiculos v on v.id = o.vehiculo_id where v.codigo = 'DP1034' and o.estado <> 'entregado' order by o.creado_en desc limit 1")
  const url = BASE + `#/ot/${ot}?pestana=${encodeURIComponent('✓')}`

  // Gerente: ve la opción de cerrar sin cotización, pero no la usa
  await ingresar(p, 'gerente'); await p.goto(url); await p.waitForSelector('[data-cotizacion-rentado]')
  ok(await p.locator('[data-sin-cotizacion-boton]').count() === 1, 'el gerente ve «No se cobra: cerrar sin cotización»')

  await ingresar(p, 'jefe'); await p.goto(url); await p.waitForSelector('[data-cotizacion-rentado]')
  ok((await p.locator('text=Cotización de Ventas ligada (carro rentado)').count()) === 1, 'aparece la condición de cotización en la lista para cerrar')
  ok(await p.locator('button:has-text("Cerrar OT")').isDisabled(), 'sin cotización ligada no deja cerrar')
  ok(await p.locator('[data-sin-cotizacion-boton]').count() === 0, 'el supervisor no ve la excepción')
  const opciones = await p.$$eval('[data-elegir-cotizacion] option', x => x.map(o => o.textContent))
  ok(opciones.length === 3 && opciones.every(o => !o.includes('CV-T093-3')), 'ofrece las 2 cotizaciones de la unidad/cliente, no la rechazada')
  await p.selectOption('[data-elegir-cotizacion]', { label: opciones.find(o => o.includes('CV-T093-1')) })
  await p.click('[data-ligar-cotizacion]'); await p.waitForSelector('[data-cotizacion-ligada="CV-T093-1"]')
  ok(true, 'la cotización CV-T093-1 queda ligada')
  await p.waitForFunction(() => { const b = [...document.querySelectorAll('button')].find(x => x.textContent.includes('Cerrar OT')); return b && !b.disabled })
  ok(true, 'con la cotización ligada ya deja cerrar')
  await p.locator('[data-cotizacion-rentado]').screenshot({ path: SALIDA + '/cotizacion_rentado.png' })
  ok(sql("select o.numero from ventas_cotizaciones q join ordenes_trabajo o on o.id = q.orden_trabajo_id where q.numero = 'CV-T093-1'") !== '', 'en Ventas la cotización queda con su OT')

  // Una OT de flota propia no muestra el cuadro
  const propia = sql("select o.id from ordenes_trabajo o join vehiculos v on v.id = o.vehiculo_id where v.propiedad = 'propio' and not o.anulado limit 1")
  if (propia) { await p.goto(BASE + `#/ot/${propia}?pestana=${encodeURIComponent('✓')}`); await p.waitForSelector('text=Condiciones para cerrar'); await p.waitForTimeout(800)
    ok(await p.locator('[data-cotizacion-rentado]').count() === 0, 'en una OT de flota propia no aparece') }
  ok(errores.length === 0, 'sin errores en la página ' + errores.join(' | '))
  await nav.close(); console.log('PRUEBA 093 (pantalla) OK')
})().catch(e => { console.error(e); process.exit(1) })
