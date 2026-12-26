// Prueba de pantalla del 120: reingresos. Antes: reiniciar_bd.sh y preparar_120.sql; Vite (5173) + simulador.
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const { execSync } = require('child_process')
const BASE = 'http://localhost:5173/'
const SALIDA = process.env.SALIDA || '/tmp/capturas_120'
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
  const ot2 = sql("select id from ordenes_trabajo where id_local = 'dddddddd-0120-0000-0000-000000000002'")

  await ingresar(p, 'jefe')
  await p.goto(BASE + '#/tableros/reingresos'); await p.waitForSelector('[data-fila-reingreso]')
  const fila = await p.locator('[data-fila-reingreso]').first().innerText()
  ok(fila.includes('DP176') && fila.includes('Embrague') && fila.includes('M01'), 'Tablero: el DP176 volvió por embrague y se carga a M01')
  ok((await p.locator('[data-tablero-reingresos]').innerText()).includes('Por técnico'), 'Tablero: sale la tabla por técnico')
  await p.screenshot({ path: SALIDA + '/1_tablero.png', fullPage: true })

  await p.goto(BASE + `#/ot/${ot2}`); await p.waitForSelector('[data-aviso-reingreso]')
  ok((await p.locator('[data-aviso-reingreso]').innerText()).includes('REINGRESO'), 'OT: aviso de reingreso arriba')
  await p.screenshot({ path: SALIDA + '/2_ot.png' })
  await p.click('[data-aviso-reingreso] [data-descartar-reingreso]')
  await p.fill('textarea[aria-label="Motivo del descarte"]', 'Mal uso del chofer, patinó el embrague en subida')
  await p.click('[data-confirmar-descarte]')
  await p.waitForSelector('[data-aviso-reingreso] >> text=Reingreso descartado')
  ok(sql("select count(*) from ot_reingresos_descartes where not anulado") === '1', 'Descartado con su motivo')

  await p.goto(BASE + '#/tableros/reingresos'); await p.waitForSelector('text=Ningún carro volvió', { state: 'attached' }).catch(() => undefined)
  ok((await p.locator('[data-fila-reingreso]').count()) === 0, 'El descartado no sale en la lista (no cuenta)')

  await ingresar(p, 'bodega')
  await p.goto(BASE + `#/ot/${ot2}`); await p.waitForTimeout(1500)
  ok((await p.locator('[data-descartar-reingreso]').count()) === 0, 'Bodega no puede descartar')
  ok(!errores.length, 'Sin errores en la página ' + errores.join(' | '))
  await nav.close(); console.log('PRUEBA 120 PANTALLA OK')
})().catch(e => { console.error(e); process.exit(1) })
