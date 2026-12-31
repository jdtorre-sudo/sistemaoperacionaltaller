// Prueba 129 (pantalla): el tablero de costo por km toma solo el recorrido diario de Hunter.
// Antes: reiniciar_bd.sh, preparar_fase13.sql y 129 instalado; Vite (5173) + simulador. Datos inventados.
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const { execSync } = require('child_process'); const zlib = require('zlib')
const BASE = 'http://localhost:5173/'
const ok = (cond, texto) => { if (!cond) throw new Error('FALLÓ: ' + texto); console.log('✓ ' + texto) }
const sql = q => execSync('psql -h /tmp/pgtest -p 55432 -U postgres -d taller -Atq -v ON_ERROR_STOP=1', { input: q, stdio: ['pipe', 'pipe', 'pipe'] }).toString().trim()
;(async () => {
  const hoy = sql("select (now() at time zone 'America/Guayaquil')::date")
  const menos = n => sql(`select ('${hoy}'::date - ${n})::text`)
  // el tablero ya tiene anteayer cargado del Excel (DC001 con el código largo); ayer no lo tiene
  const km = { [menos(2)]: { DC001: 999 } }
  const datos = { oc: [], s3: [], e2: [], km, hist: {}, mes: {}, tablasMes: {}, edad: null, params: {} }
  const gz = zlib.gzipSync(Buffer.from(JSON.stringify(datos))).toString('base64')
  sql(`insert into tablero_costo_km (id, datos_gz, bytes, actualizado_en) values (1, '${gz}', 100, now()) on conflict (id) do update set datos_gz = excluded.datos_gz`)
  // Hunter: lecturas de 4 días para DC001 y DC003
  sql(`insert into hunter_odometro (fecha, vehiculo_id, alias_hunter, odo_inicio_km, odo_fin_km)
       select '${hoy}'::date - x.d, v.id, 'PRUEBA129', x.i + v.o, x.f + v.o
         from (values (3, 1000, 1100), (2, 1100, 1350), (1, 1350, 1420.5), (0, 1420.5, 1500)) x(d, i, f)
         cross join (select id, case codigo when 'DC001' then 0 else 5000 end o from vehiculos where codigo in ('DC001', 'DC003')) v
       on conflict do nothing`)
  const nav = await chromium.launch(); const errores = []
  const p = await (await nav.newContext({ viewport: { width: 1400, height: 900 } })).newPage()
  p.on('pageerror', e => errores.push(String(e)))
  await p.goto(BASE); await p.waitForSelector('#usuario'); await p.fill('#usuario', 'admin'); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })
  await p.goto(BASE + '#/costo-km'); await p.waitForSelector('[data-recorrido-hunter]', { timeout: 60000 })
  ok(/1 día de recorrido agregado/.test(await p.textContent('[data-recorrido-hunter]')), 'avisa que agregó 1 día solo: ' + await p.textContent('[data-recorrido-hunter]'))
  await p.waitForTimeout(2000)
  const guardado = JSON.parse(zlib.gunzipSync(Buffer.from(sql('select datos_gz from tablero_costo_km where id = 1'), 'base64')).toString())
  console.log('  ' + JSON.stringify(guardado.km))
  ok(guardado.km[menos(1)] && guardado.km[menos(1)].DC001 === 70.5 && guardado.km[menos(1)].DC003 === 70.5, 'ayer quedó guardado con el recorrido de Hunter de cada carro')
  ok(guardado.km[menos(2)].DC001 === 999 && Object.keys(guardado.km[menos(2)]).length === 1, 'el día que ya venía del Excel no se tocó')
  ok(!guardado.km[hoy] && !guardado.km[menos(3)], 'hoy (sin terminar) y el primer día de Hunter (incompleto) no entran')
  await p.reload(); await p.waitForSelector('[data-recorrido-hunter]', { timeout: 60000 })
  ok(/al día/.test(await p.textContent('[data-recorrido-hunter]')), 'al volver a abrir ya está al día')
  ok(errores.length === 0, 'sin errores en la página ' + errores.join(' | '))
  await nav.close(); console.log('PRUEBA 129 OK')
})().catch(e => { console.error(e.message); process.exit(1) })
