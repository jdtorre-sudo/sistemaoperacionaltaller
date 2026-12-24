// Prueba de pantalla del 102: estado de los técnicos con personitas, producción con semáforo,
// asistencia con personitas y autocompletar al buscar técnicos.
// Antes: sh pruebas/reiniciar_bd.sh (sin correr prueba_102.sql); Vite (5173) + simulador.
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const { execSync } = require('child_process')
const BASE = 'http://localhost:5173/'
const SALIDA = process.env.SALIDA || '/tmp/capturas_102'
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
  // Una OT abierta de DP176 con un trabajo de M01 en proceso
  const ot = sql(`set role authenticated; set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
    select abrir_ot(jsonb_build_object('id_local','dddddddd-0102-0000-0000-0000000000c1','vehiculo_id',(select id from vehiculos where codigo='DP176'),'lectura',999999,'motivo_ingreso','correctivo'))->>'ot_id';`).split('\n').pop()
  const tr = sql(`set role authenticated; set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
    select guardar_trabajo(jsonb_build_object('orden_trabajo_id','${ot}','intervencion_id',(select i.id from intervenciones i join sistemas s on s.id = i.sistema_id where s.taller = 'mecanica' limit 1),
      'cantidad',1,'origen','preventivo','tecnicos',jsonb_build_array(jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='M01')))))->>'trabajo_id';`).split('\n').pop()
  sql(`update ot_trabajos set estado = 'en_proceso' where id = '${tr}'`)
  const nav = await chromium.launch(); const errores = []
  const p = await nav.newPage({ viewport: { width: 1440, height: 1000 }, timezoneId: 'America/Guayaquil' })
  p.on('pageerror', e => errores.push(String(e)))

  // 1) Estado de los técnicos
  await ingresar(p, 'jefe')
  ok(await p.locator('nav a:has-text("Estado de técnicos")').count() > 0, 'el jefe tiene la cápsula «Estado de técnicos»')
  await p.goto(BASE + '#/tecnicos'); await p.waitForSelector('[data-personita="M01"]')
  ok(await p.getAttribute('[data-personita="M01"]', 'data-color') === 'naranja', 'M01 sale naranja: trabajando')
  ok(await p.getAttribute('[data-personita="S01"]', 'data-color') === 'verde', 'S01 sale verde: disponible')
  await p.screenshot({ path: `${SALIDA}/01_estado_tecnicos.png`, fullPage: true })
  await p.click('[data-personita="M01"]'); await p.waitForSelector('[data-ot-tecnico]')
  ok((await p.locator('[data-ot-tecnico]').innerText()).includes('DP176'), 'al tocar M01 se ve la OT y la unidad DP176')
  await p.screenshot({ path: `${SALIDA}/02_detalle_tecnico.png` })
  await p.click('[data-ot-tecnico] a:has-text("Abrir OT")'); await p.waitForURL(/#\/ot\//)
  ok(p.url().includes(ot), 'el botón lleva a la OT')
  await p.goto(BASE + '#/tecnicos'); await p.waitForSelector('[data-personita="M01"]')
  await p.click('[data-filtro-estado="disponible"]')
  ok(await p.locator('[data-personita="M01"]').count() === 0 && await p.locator('[data-personita="S01"]').count() === 1, 'el filtro «Disponible» deja solo a los libres')

  // 2) Autocompletar: buscar escribiendo
  await p.click('[data-filtro-estado="disponible"]')
  await p.fill('input[aria-label="Escribir buscar técnico"]', 'zamb')
  const opciones = await p.locator('[data-opcion-auto]').allInnerTexts()
  ok(opciones.length >= 1 && opciones.every(o => /zamb/i.test(o.normalize('NFD').replace(/[\u0300-\u036f]/g, ''))), 'al escribir «zamb» solo sugiere a quien coincide: ' + opciones.join(', '))
  await p.keyboard.press('Enter')
  ok(await p.locator('[data-personita]').count() === 1, 'con Enter queda elegido y se muestra solo esa persona')

  // 3) Producción por técnico con semáforo
  await p.goto(BASE + '#/tableros'); await p.click('button:has-text("Producción por técnico")'); await p.waitForSelector('text=Todos los técnicos')
  await p.waitForSelector('[data-rejilla-personas] [data-personita]')
  const colores = await p.locator('[data-rejilla-personas] [data-personita]').evaluateAll(l => l.map(e => e.getAttribute('data-color')))
  ok(colores.length > 0 && colores.every(c => ['verde', 'amarillo', 'rojo', 'gris'].includes(c)), 'producción con personitas en semáforo: ' + colores.join(','))
  await p.screenshot({ path: `${SALIDA}/03_produccion_semaforo.png`, fullPage: true })
  await p.fill('input[aria-label="Escribir técnico"]', 'M01'); await p.keyboard.press('Enter'); await p.waitForSelector('text=Evolución diaria')
  ok(true, 'el detalle del técnico se elige escribiendo su código')
  await p.click('button:has-text("Ver como tabla")'); await p.waitForSelector('th:has-text("Utilización %")')
  ok(true, 'se puede ver como tabla')

  // 4) Asistencia con personitas
  await p.goto(BASE + '#/personal'); await p.waitForSelector('text=Guardar asistencia'); await p.waitForSelector('[data-personita="M02"]')
  await p.click('[data-personita="M02"]'); await p.waitForSelector('[data-editar-asistencia="M02"]')
  await p.click('[data-editar-asistencia="M02"] button[title="Falta"]'); await p.click('button:has-text("Listo")')
  ok(await p.getAttribute('[data-personita="M02"]', 'data-color') === 'rojo', 'marcar falta pinta a M02 de rojo')
  await p.screenshot({ path: `${SALIDA}/04_asistencia_personitas.png`, fullPage: true })
  await p.click('button:has-text("Guardar asistencia")'); await p.waitForSelector('text=Asistencia guardada')
  ok(sql(`select estado from asistencia a join tecnicos t on t.id = a.tecnico_id where t.codigo = 'M02' and fecha = (now() at time zone 'America/Guayaquil')::date`) === 'falta', 'la falta quedó guardada')
  await p.goto(BASE + '#/tecnicos'); await p.waitForSelector('[data-personita="M02"]')
  ok(await p.getAttribute('[data-personita="M02"]', 'data-color') === 'gris', 'en el estado de técnicos M02 sale ausente (gris)')

  // 5) El técnico no tiene la cápsula
  await ingresar(p, 'tecnico')
  ok(await p.locator('nav a:has-text("Estado de técnicos")').count() === 0, 'el técnico no ve el estado de los demás')
  await p.goto(BASE + '#/perfil'); await p.waitForSelector('[data-cambiar-foto]'); ok(true, 'el técnico puede poner su foto desde su perfil')

  ok(errores.length === 0, 'sin errores de pantalla ' + errores.join(' | '))
  await nav.close(); console.log('PRUEBA 102 (pantalla) OK')
})().catch(e => { console.error(e); process.exit(1) })
