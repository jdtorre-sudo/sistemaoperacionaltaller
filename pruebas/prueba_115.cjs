// Prueba 115: los km de Hunter del tablero Costo de mantenimiento vs km pasan solos al Registro de componentes.
// Antes: reiniciar_bd.sh y preparar_fase13.sql; Vite (5173) + simulador. Datos inventados.
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const { execSync } = require('child_process'); const zlib = require('zlib')
const BASE = 'http://localhost:5173/'
const ok = (cond, texto) => { if (!cond) throw new Error('FALLÓ: ' + texto); console.log('✓ ' + texto) }
const sql = q => execSync('psql -h /tmp/pgtest -p 55432 -U postgres -d taller -Atq -v ON_ERROR_STOP=1', { input: q, stdio: ['pipe', 'pipe', 'pipe'] }).toString().trim()
;(async () => {
  const km = { '2026-11-01': { DC001: 210, DC003: 180, ZZ999: 50 }, '2026-11-02': { DC001: 230 }, '2026-11-03': { DC003: 0 } }
  const datos = { oc: [], s3: [], e2: [], km, hist: {}, mes: {}, tablasMes: {}, edad: null, params: {} }
  const gz = zlib.gzipSync(Buffer.from(JSON.stringify(datos))).toString('base64')
  sql(`insert into tablero_costo_km (id, datos_gz, bytes, actualizado_en) values (1, '${gz}', 100, now()) on conflict (id) do update set datos_gz = excluded.datos_gz`)
  const nav = await chromium.launch(); const errores = []
  const p = await (await nav.newContext({ viewport: { width: 1400, height: 900 } })).newPage()
  p.on('pageerror', e => errores.push(String(e)))
  await p.goto(BASE); await p.waitForSelector('#usuario'); await p.fill('#usuario', 'admin'); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })
  await p.goto(BASE + '#/costo-km'); await p.waitForSelector('[data-costo-km-guardado]', { timeout: 60000 })
  let filas = ''
  for (let i = 0; i < 20 && !filas.includes('2026-11-02'); i++) { await p.waitForTimeout(500); filas = sql("select string_agg(fecha || ' ' || km::text, ' | ' order by fecha) from recorrido_hunter where fecha between '2026-11-01' and '2026-11-03'") }
  console.log('  ' + filas)
  ok(filas.includes('2026-11-01') && filas.includes('"DC1": 210') && filas.includes('"DC3": 180'), 'los km del 1 de noviembre pasaron al Registro de componentes')
  ok(filas.includes('2026-11-02') && filas.includes('"DC1": 230'), 'y los del 2 de noviembre')
  ok(!filas.includes('ZZ999') && !filas.includes('ZZ'), 'un carro que no existe en el sistema no se pasa (no crea carros)')
  ok(!filas.includes('2026-11-03'), 'un día sin km no crea nada')
  ok(sql("select count(*) from vehiculos where codigo ilike 'ZZ%'") === '0', 'no se creó ningún vehículo')
  ok(errores.length === 0, 'sin errores en la página ' + errores.join(' | '))
  await nav.close(); console.log('PRUEBA 115 OK')
})().catch(e => { console.error(e.message); process.exit(1) })
