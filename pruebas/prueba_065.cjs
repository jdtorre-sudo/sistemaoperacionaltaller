// Prueba 065 en pantalla: en la receta preventiva, elegir el trabajo del tempario y el técnico de tareas que no están enlazadas.
// Antes: reiniciar_bd.sh (con 065) y Vite + simulador.   Uso: node pruebas/prueba_065.cjs   · capturas en $SALIDA
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const fs = require('fs')
const { execSync } = require('child_process')
const SALIDA = process.env.SALIDA || '/tmp/capturas_065'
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
const abrirReceta = async (p, ot) => {
  await p.goto(BASE + `#/ot/${ot}`); await p.waitForSelector('[data-boton-receta]')
  await p.click('[data-boton-receta]'); await p.waitForSelector('[data-receta]')
  await p.locator('[data-receta] select').first().selectOption({ label: 'Plan preventivo de plataformas' })
  await p.locator('[data-intervalo]').selectOption('48000')
  await p.waitForSelector('[data-trabajo-tarea="Cambio de aceite de corona"] option >> nth=5', { state: 'attached' })
}
const MOTOR = 'Cambio de aceite de motor', CORONA = 'Cambio de aceite de corona'

;(async () => {
  const nav = await chromium.launch(); const errores = []
  const p = await (await nav.newContext({ viewport: { width: 1440, height: 950 }, deviceScaleFactor: 1 })).newPage()
  p.on('pageerror', e => errores.push(e.message))
  const abrir = (cod, km) => sql(`set role authenticated; set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
    select abrir_ot(jsonb_build_object('id_local', gen_random_uuid(), 'vehiculo_id', (select id from vehiculos where codigo = '${cod}'), 'lectura', ${km}, 'motivo_ingreso', 'preventivo')) ->> 'ot_id';`).split('\n').pop()
  const ot1 = abrir('DP1034', 48100), ot2 = abrir('DC001', 999999)
  const [trabajo, trabajo2] = sql(`select i.nombre from intervenciones i join sistemas s on s.id = i.sistema_id where s.taller = 'mecanica' and i.activo and i.nombre ilike '%aceite%' order by i.nombre limit 2`).split('\n')
  const [ta, tb] = sql(`select nombres from tecnicos where activo and especialidad in ('mecanica', 'ambas') order by nombres limit 2`).split('\n')

  // ---------- Supervisor: ninguna tarea está enlazada todavía
  await ingresar(p, 'jefe'); await abrirReceta(p, ot1)
  ok(await p.locator('[data-tecnico-tarea]').count() === 0 && await p.locator('[data-trabajo-tarea]').count() > 20, 'sin enlaces: cada tarea marcada trae su lista “Trabajo del tempario”')
  ok(await p.locator(`[data-trabajo-tarea="${MOTOR}"] optgroup[label="Sugeridos"] option`).count() > 0, 'sugiere trabajos parecidos (★) para el aceite de motor')
  await p.locator(`[data-trabajo-tarea="${MOTOR}"]`).selectOption({ label: trabajo })
  ok(await p.locator(`[data-tecnico-tarea="${MOTOR}"]`).count() === 1, 'al elegir el trabajo aparece la lista de técnico de esa tarea')
  ok(await p.locator('[data-tecnico-receta]').count() > 0, 'y los técnicos generales')
  ok(await p.locator('[data-recordar-enlaces]').count() === 0, 'el supervisor no ve “guardar enlaces en el plan” (no edita catálogos)')
  await p.locator(`[data-trabajo-tarea="${CORONA}"]`).selectOption({ label: trabajo })
  ok(await p.locator('[data-trabajo-repetido]').count() === 1, 'avisa si dos tareas usan el mismo trabajo')
  await p.locator(`[data-trabajo-tarea="${CORONA}"]`).selectOption({ label: trabajo2 })
  ok(await p.locator('[data-trabajo-repetido]').count() === 0, 'con trabajos distintos el aviso se va')
  await p.locator(`[data-tecnico-tarea="${MOTOR}"]`).selectOption({ label: ta })
  await p.click('[data-cargar-receta]'); await p.waitForSelector('text=1 trabajo(s) sin técnico')
  ok(true, 'avisa que a la corona le falta técnico')
  await p.locator(`[data-tecnico-tarea="${CORONA}"]`).selectOption({ label: tb })
  await p.locator(`[data-tarea-receta="${MOTOR}"]`).scrollIntoViewIfNeeded(); await p.screenshot({ path: `${SALIDA}/01_receta_elegir_trabajo.png` })
  await p.click('[data-cargar-receta]'); await p.waitForSelector('text=Receta 48K cargada')
  const r = sql(`select string_agg(t.nombres, ',' order by t.nombres) from ot_trabajos w join ot_trabajo_tecnicos tt on tt.trabajo_id = w.id and not tt.anulado join tecnicos t on t.id = tt.tecnico_id
     where w.orden_trabajo_id = '${ot1}' and w.origen = 'preventivo' and not w.anulado`)
  ok(r === [ta, tb].sort().join(','), `los dos trabajos entran con su técnico (${r})`)
  ok(sql(`select count(*) from planes_mantenimiento_tareas where intervencion_id is not null`) === '0', 'el plan no cambia (lo hizo el supervisor)')

  // ---------- Maestro: guarda el enlace en el plan
  await ingresar(p, 'admin'); await abrirReceta(p, ot2)
  await p.locator(`[data-trabajo-tarea="${MOTOR}"]`).selectOption({ label: trabajo })
  ok(await p.locator('[data-recordar-enlaces] input').isChecked(), 'el maestro ve “Guardar estos enlaces en el plan” (marcado)')
  await p.click(`[data-tecnico-receta="${ta}"]`)
  await p.click('[data-cargar-receta]'); await p.waitForSelector('text=enlace(s) guardados en el plan')
  ok(sql(`select count(*) from planes_mantenimiento_tareas where descripcion = '${MOTOR}' and intervencion_id is not null`) === '1', 'el enlace queda en el plan')
  // La próxima vez ya sale enlazada, con su técnico directo
  await abrirReceta(p, ot2)
  ok(await p.locator(`[data-trabajo-tarea="${MOTOR}"]`).count() === 0 && await p.locator(`[data-tecnico-tarea="${MOTOR}"]`).count() === 1, 'la próxima vez la tarea ya sale con su trabajo y solo pide técnico')
  ok(!errores.length, 'sin errores en la página ' + errores.join(' | '))
  await nav.close(); console.log('Prueba 065 en pantalla: TODO OK')
})().catch(e => { console.error(e); process.exit(1) })
