// Prueba de pantalla del 118: el supervisor compara las fotos con la serie escrita y marca Coincide / No coincide.
// Antes: reiniciar_bd.sh, preparar_fase13.sql, preparar_117.sql y preparar_118.sql; Vite (5173) + simulador.
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const { execSync } = require('child_process')
const BASE = 'http://localhost:5173/'
const SALIDA = process.env.SALIDA || '/tmp/capturas_118'
const ok = (c, t) => { if (!c) throw new Error('FALLÓ: ' + t); console.log('✓ ' + t) }
const sql = q => execSync('psql -h /tmp/pgtest -p 55432 -U postgres -d taller -Atq -v ON_ERROR_STOP=1', { input: q, stdio: ['pipe', 'pipe', 'pipe'] }).toString().trim()
const PNG = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==', 'base64')
async function ingresar(p, usuario) {
  await p.evaluate(() => { localStorage.clear(); sessionStorage.clear() }).catch(() => undefined)
  await p.goto(BASE + '#/'); await p.reload(); await p.waitForSelector('#usuario')
  await p.fill('#usuario', usuario); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })
}
const cond = ot => sql(`select (c->>'ok') from jsonb_array_elements(condiciones_cierre_ot('${ot}')) c where c->>'k' = 'baterias'`)
;(async () => {
  require('fs').mkdirSync(SALIDA, { recursive: true })
  const nav = await chromium.launch(); const errores = []
  const p = await nav.newPage({ viewport: { width: 1440, height: 1000 }, timezoneId: 'America/Guayaquil' })
  p.on('pageerror', e => errores.push(String(e)))
  await p.route('**/api/fotos/**', r => r.request().method() === 'POST' ? r.fulfill({ status: 200, contentType: 'application/json', body: '{"ok":true}' }) : r.fulfill({ status: 200, contentType: 'image/png', body: PNG }))
  const ot = sql("select id from ordenes_trabajo where id_local = 'dddddddd-0117-0000-0000-000000000001'")

  await ingresar(p, 'jefe')
  await p.goto(BASE + `#/ot/${ot}?pestana=6`); await p.waitForSelector('[data-revisar-bateria="RV1001"]')
  ok((await p.locator('[data-baterias-pendientes]').innerText()).includes('1 por completar'), 'la OT dice que hay una batería por revisar')
  ok(await p.locator('[data-coincide]').count() === 2, 'el supervisor ve Coincide / No coincide en las dos fotos')
  await p.locator('[data-revisar-bateria]').screenshot({ path: SALIDA + '/por_revisar.png' })
  await p.locator('[data-lado="casco"] [data-coincide]').click(); await p.waitForSelector('[data-lado="casco"][data-rev="coincide"]')
  await p.locator('[data-lado="instalada"] [data-no-coincide]').click()
  await p.fill('[data-obs-no-coincide]', 'En la foto se lee RV1007'); await p.click('[data-confirmar-no-coincide]')
  await p.waitForSelector('[data-lado="instalada"][data-rev="no_coincide"]')
  ok(sql("select count(*) from notificaciones where tipo = 'bateria_no_coincide'") === '1', 'al marcar NO coincide se avisa al maestro')
  ok(cond(ot) === 'false', 'con una foto que no coincide la OT no cierra')
  await p.locator('[data-baterias-ot]').screenshot({ path: SALIDA + '/no_coincide.png' })
  // El supervisor sube una foto nueva: vuelve a revisión, pero él no la puede revisar
  await p.setInputFiles('[data-subir-foto="instalada"] input', { name: 'nueva.png', mimeType: 'image/png', buffer: PNG })
  await p.waitForSelector('[data-lado="instalada"][data-rev="pendiente"]')
  ok(await p.locator('[data-lado="instalada"] >> text=la revisa otra persona').count() === 1, 'quien subió la foto no puede revisarla')

  await ingresar(p, 'admin')
  await p.goto(BASE + '#/inventarios/baterias'); await p.waitForSelector('[data-n-por-revisar]')
  ok((await p.locator('[data-n-por-revisar]').innerText()).trim() === '1', 'Inventarios → Baterías cuenta 1 por revisar')
  await p.click('[data-n-por-revisar]'); await p.click('[data-bateria="RV1001"]')
  await p.waitForSelector('[data-lado="instalada"] [data-coincide]'); await p.locator('[data-lado="instalada"] [data-coincide]').click()
  await p.waitForSelector('[data-lado="instalada"][data-rev="coincide"]')
  ok(cond(ot) === 'true', 'con las dos fotos que coinciden la OT ya puede cerrar')
  await p.screenshot({ path: SALIDA + '/revisada.png' })
  ok(!errores.length, 'sin errores de la página ' + errores.join(' | '))
  await nav.close(); console.log('OK prueba 118 de pantalla')
})().catch(e => { console.error(e.message); process.exit(1) })
