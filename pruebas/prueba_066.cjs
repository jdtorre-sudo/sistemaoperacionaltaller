// Prueba 066 en pantalla: en la receta preventiva cada tarea marcada pide solo su técnico (ya no se elige trabajo del tempario).
// Antes: reiniciar_bd.sh (con 066) y Vite + simulador.   Uso: node pruebas/prueba_066.cjs   · capturas en $SALIDA
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const fs = require('fs')
const { execSync } = require('child_process')
const SALIDA = process.env.SALIDA || '/tmp/capturas_066'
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
const MOTOR = 'Cambio de aceite de motor', CORONA = 'Cambio de aceite de corona'

;(async () => {
  const nav = await chromium.launch(); const errores = []
  const p = await (await nav.newContext({ viewport: { width: 1440, height: 950 }, deviceScaleFactor: 1 })).newPage()
  p.on('pageerror', e => errores.push(e.message))
  const ot = sql(`set role authenticated; set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
    select abrir_ot(jsonb_build_object('id_local', gen_random_uuid(), 'vehiculo_id', (select id from vehiculos where codigo = 'DP1034'), 'lectura', 48100, 'motivo_ingreso', 'preventivo')) ->> 'ot_id';`).split('\n').pop()
  const [ta, tb] = sql(`select nombres from tecnicos where activo and especialidad in ('mecanica', 'ambas') order by nombres limit 2`).split('\n')

  await ingresar(p, 'jefe')
  await p.goto(BASE + `#/ot/${ot}?pestana=S`); await p.waitForSelector('[data-boton-receta]')
  await p.click('[data-boton-receta]'); await p.waitForSelector('[data-receta]')
  await p.locator('[data-receta] select').first().selectOption({ label: 'Plan preventivo de plataformas' })
  await p.locator('[data-intervalo]').selectOption('48000')
  await p.waitForSelector(`[data-tecnico-tarea="${MOTOR}"]`)
  const marcadas = await p.locator('[data-tarea-receta] input:checked').count()
  ok(marcadas > 20 && await p.locator('[data-tecnico-tarea]').count() === marcadas, `cada tarea marcada (${marcadas}) trae directo su lista de técnico`)
  ok(await p.locator('[data-trabajo-tarea]').count() === 0, 'ya no sale la lista de trabajos del tempario')
  ok(!(await p.locator(`[data-tarea-receta="${MOTOR}"]`).textContent()).includes('→'), 'no repite el nombre del trabajo cuando es igual a la tarea')
  ok(await p.locator('[data-tecnico-receta]').count() > 0, 'están los técnicos generales')
  await p.click('button:has-text("Quitar todas")')
  for (const t of [MOTOR, CORONA]) await p.locator(`[data-tarea-receta="${t}"] input`).check()
  await p.locator(`[data-tecnico-tarea="${MOTOR}"]`).selectOption({ label: ta })
  await p.click('[data-cargar-receta]'); await p.waitForSelector('text=1 trabajo(s) sin técnico')
  ok(true, 'avisa que a la corona le falta técnico')
  await p.locator(`[data-tecnico-tarea="${CORONA}"]`).selectOption({ label: tb })
  await p.screenshot({ path: `${SALIDA}/01_receta_solo_tecnico.png` })
  await p.click('[data-cargar-receta]'); await p.waitForSelector('text=Receta 48K cargada')
  const r = sql(`select string_agg(t.nombres, ',' order by t.nombres) from ot_trabajos w join ot_trabajo_tecnicos tt on tt.trabajo_id = w.id and not tt.anulado join tecnicos t on t.id = tt.tecnico_id
     where w.orden_trabajo_id = '${ot}' and w.origen = 'preventivo' and not w.anulado`)
  ok(r === [ta, tb].sort().join(','), `los dos trabajos entran con su técnico (${r})`)
  ok(sql(`select count(*) from ot_hallazgos where orden_trabajo_id = '${ot}'`) === '0', 'no quedan hallazgos')
  ok(!errores.length, 'sin errores en la página ' + errores.join(' | '))
  await nav.close(); console.log('Prueba 066 en pantalla: TODO OK')
})().catch(e => { console.error(e); process.exit(1) })
