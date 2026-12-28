// Prueba de pantalla del 121: el maestro cambia el vendedor de una cotización a «sin vendedor» y vuelve.
// Antes: reiniciar_bd.sh y preparar_121.sql; Vite (5173) + simulador.
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const { execSync } = require('child_process')
const BASE = 'http://localhost:5173/'
const SALIDA = process.env.SALIDA || '/tmp/capturas_121'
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
  await ingresar(p, 'admin')
  await p.goto(BASE + '#/ventas'); await p.click('[data-cotizacion="VC-121"]'); await p.waitForSelector('[data-vendedor-cot]')
  ok((await p.locator('[data-vendedor-cot]').innerText()).includes('Víctor Ventas'), 'Creada por el maestro, el vendedor es Víctor (Ventas)')
  await p.click('[data-cambiar-vendedor]'); await p.waitForSelector('select[aria-label="Cambiar vendedor"]')
  p.once('dialog', d => d.accept('Venta directa de la empresa'))
  await p.selectOption('select[aria-label="Cambiar vendedor"]', '')
  await p.waitForSelector('[data-vendedor-cot]:has-text("sin vendedor")')
  ok(sql("select vendedor_id is null from ventas_cotizaciones where numero = 'VC-121'") === 't', 'Quedó sin vendedor')
  await p.screenshot({ path: SALIDA + '/1_cotizacion.png' })
  await p.goto(BASE + '#/comisiones'); await p.waitForSelector('text=Sin vendedor (venta de la empresa)')
  ok(!(await p.locator('[data-vendedor="Juan Diego Torres"]').count()), 'El maestro no sale como vendedor en Comisiones')
  await p.screenshot({ path: SALIDA + '/2_comisiones.png', fullPage: true })
  ok(!errores.length, 'Sin errores en la página ' + errores.join(' | '))
  await nav.close(); console.log('PRUEBA 121 PANTALLA OK')
})().catch(e => { console.error(e); process.exit(1) })
