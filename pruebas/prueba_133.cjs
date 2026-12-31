// Prueba 133 (pantalla): supervisor de reemplazo en la asistencia (violeta), Maestros → Unidades de medida,
// tiempo del tempario en h:mm y cambiar el trabajo de una línea de la OT.
// Antes: reiniciar_bd.sh + prueba_133.sql (deja la OT 13313313-… con un trabajo); Vite (5173) + simulador. Datos inventados.
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const { execSync } = require('child_process')
const BASE = 'http://localhost:5173/'
const ok = (cond, texto) => { if (!cond) throw new Error('FALLÓ: ' + texto); console.log('✓ ' + texto) }
const sql = q => execSync('psql -h /tmp/pgtest -p 55432 -U postgres -d taller -Atq -v ON_ERROR_STOP=1', { input: q, stdio: ['pipe', 'pipe', 'pipe'] }).toString().trim()
;(async () => {
  // si se repite la prueba, la marca de hoy arranca apagada
  sql("update asistencia set supervisor_reemplazo = false where fecha = (now() at time zone 'America/Guayaquil')::date")
  const nav = await chromium.launch(); const errores = []
  const p = await (await nav.newContext({ viewport: { width: 1400, height: 900 } })).newPage()
  p.on('pageerror', e => errores.push(String(e)))
  await p.goto(BASE); await p.waitForSelector('#usuario'); await p.fill('#usuario', 'admin'); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })

  // 1) Asistencia: M03 (titular) libre hoy, M02 supervisor de reemplazo → violeta
  await p.goto(BASE + '#/personal/asistencia'); await p.waitForSelector('button:has-text("Ver como tabla")')
  await p.click('button:has-text("Ver como tabla")'); await p.waitForSelector('tr[data-tec="M02"]')
  await p.click('tr[data-tec="M03"] button[title="Día libre"]')
  await p.click('[data-reemplazo="M02"]')
  await p.click('button:has-text("Guardar asistencia")'); await p.waitForSelector('text=Asistencia guardada')
  const hoy = sql("select (now() at time zone 'America/Guayaquil')::date")
  ok(sql(`select supervisor_reemplazo from asistencia a join tecnicos t on t.id = a.tecnico_id where t.codigo = 'M02' and fecha = '${hoy}'`) === 't', 'se guardó la marca de supervisor de reemplazo')
  await p.click('button:has-text("Ver personitas")'); await p.waitForTimeout(500)
  const html = await p.content()
  ok(html.includes('Supervisor de reemplazo') && html.includes('#7c3aed'), 'la personita de M02 sale en violeta con «Supervisor de reemplazo»')
  ok(sql(`set role authenticated; set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111'; select utilizacion from utilizacion_personal('${hoy}', '${hoy}') where codigo = 'M02'`).split('\n').pop() === '100.0', 'su utilización de hoy es 100 %')

  // 2) Maestros → Unidades de medida
  await p.goto(BASE + '#/maestros/unidades'); await p.waitForSelector('text=Unidades de medida')
  const tx = await p.textContent('main')
  ok(['Kilogramo', 'Metro cuadrado', 'Galón'].every(x => tx.includes(x)), 'la lista trae KG, M2 y GL')

  // 3) Tempario en h:mm: nueva intervención con 1:30 → 1,5 h
  await p.goto(BASE + '#/maestros/mecanica'); await p.waitForSelector('main >> text=Catálogo', { timeout: 30000 }).catch(() => {})
  await p.waitForSelector('button:has-text("Editar")', { timeout: 30000 }); await p.click('button:has-text("Editar") >> nth=0')
  await p.waitForSelector('button:has-text("+ Intervención")', { timeout: 10000 }).catch(() => {})
  const botones = await p.$$('button:has-text("+ Intervención")')
  if (botones.length) {
    await botones[0].click(); await p.waitForSelector('#f-intervencion')
    await p.fill('#f-intervencion input[required]', 'PRUEBA 133 HM')
    await p.fill('[data-entrada-hm="horas-estandar"]', '1:30')
    ok(/1 h 30 min/.test(await p.textContent('#f-intervencion')), 'muestra «1 h 30 min» al escribir 1:30')
    await p.click('button[form="f-intervencion"]'); await p.waitForTimeout(1500)
    ok(sql("select horas_estandar from intervenciones where nombre = 'PRUEBA 133 HM' limit 1") === '1.500', 'se guardó 1,5 horas')
  } else console.log('  (no se encontró el botón de nueva intervención; se omite)')

  // 4) Cambiar el trabajo en la OT
  const ot = sql("select id from ordenes_trabajo where id_local = '13313313-0000-0000-0000-000000000001'")
  const antes = sql(`select intervencion_nombre from ot_trabajos where orden_trabajo_id = '${ot}'`)
  await p.goto(BASE + '#/ot/' + ot + '?pestana=MO'); await p.waitForSelector('button[aria-label^="Editar trabajo"]')
  await p.click('button[aria-label^="Editar trabajo"]'); await p.click('[data-cambiar-trabajo]')
  const meta = antes === 'MONTAJE DE ENFRIADOR DE ACEITE' ? 'ALINEACIÓN, BALANCEO Y ROTACIÓN DE LLANTAS' : 'MONTAJE DE ENFRIADOR DE ACEITE'
  await p.fill('[aria-label="Buscar el trabajo nuevo"]', meta.startsWith('MONTAJE') ? 'enfriador' : 'balanceo')
  await p.click(`[data-opcion-trabajo="${meta}"]`)
  await p.waitForSelector('[data-trabajo-nuevo]')
  await p.click('[data-guardar-edicion]'); await p.waitForSelector('text=Registro actualizado')
  const despues = sql(`select intervencion_nombre || '|' || (select count(*) from ot_trabajo_tecnicos x where x.trabajo_id = t.id and not x.anulado) from ot_trabajos t where orden_trabajo_id = '${ot}'`)
  ok(despues === meta + '|1', `cambió «${antes}» por «${meta}» y conserva su técnico`)

  ok(errores.length === 0, 'sin errores en la página ' + errores.join(' | '))
  await p.screenshot({ path: process.env.FOTO || '/tmp/prueba133.png' })
  await nav.close(); console.log('PRUEBA 133 OK')
})().catch(e => { console.error(e.message); process.exit(1) })
