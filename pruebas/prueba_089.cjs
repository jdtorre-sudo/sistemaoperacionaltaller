// Prueba del 089: editar actas con observación, OT en veces de 10 min, acta y calidad opcionales,
// WhatsApp al cerrar, OT de rescate (color y pestaña Rescate) y rol Administrativo Solumar.
// Antes: sh pruebas/reiniciar_bd.sh && psql ... -f pruebas/preparar_089.sql; Vite + simulador.
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const { execSync } = require('child_process')
const BASE = 'http://localhost:5173/'
const ok = (c, t) => { if (!c) throw new Error('FALLÓ: ' + t); console.log('✓ ' + t) }
const sql = q => execSync('psql -h /tmp/pgtest -p 55432 -U postgres -d taller -Atq -v ON_ERROR_STOP=1', { input: q, stdio: ['pipe', 'pipe', 'pipe'] }).toString().trim()
async function ingresar(p, usuario) {
  await p.evaluate(() => { localStorage.clear(); sessionStorage.clear() }).catch(() => undefined)
  await p.goto(BASE + '#/'); await p.reload(); await p.waitForSelector('#usuario')
  await p.fill('#usuario', usuario); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })
}

;(async () => {
  const b = await chromium.launch(); const errores = []
  const p = await b.newPage({ viewport: { width: 1400, height: 950 } })
  p.on('pageerror', e => errores.push(String(e))); p.on('dialog', d => d.accept())
  const acta = sql("select id from actas_entrega where numero = 'AE-P089'")
  const otA = sql("select id from ordenes_trabajo where id_local = '08908908-0000-0000-0000-00000000000a'")
  const otB = sql("select id from ordenes_trabajo where id_local = '08908908-0000-0000-0000-00000000000b'")
  const otC = sql("select id from ordenes_trabajo where id_local = '08908908-0000-0000-0000-00000000000c'")

  // ---- A) El controlista corrige el acta con una observación
  await ingresar(p, 'control')
  await p.goto(BASE + `#/actas/ver/entrega/${acta}`)
  await p.click('[data-editar-acta]')
  await p.fill('[aria-label="Lectura del acta"]', '12350')
  await p.click('[data-item-edicion="Botiquín"] button:has-text("Falta")')
  await p.fill('[aria-label="Observación Botiquín"]', 'No estaba en la cabina')
  await p.click('[data-guardar-edicion]')
  await p.waitForSelector('text=Escriba la observación')
  ok(true, 'sin observación de la corrección no deja guardar')
  await p.fill('[aria-label="Observación de la corrección"]', 'El km estaba mal digitado y faltaba el botiquín')
  await p.click('[data-guardar-edicion]')
  await p.waitForSelector('[data-ediciones-acta]')
  const hist = await p.textContent('[data-ediciones-acta]')
  ok(/12345 → 12350/.test(hist) && /Botiquín: OK → Falta/.test(hist) && /mal digitado/.test(hist), 'la corrección queda en el historial del acta (qué cambió y por qué)')
  ok(sql(`select lectura || '|' || (select resultado from checklist_entrega c join items_checklist i on i.id = c.item_checklist_id where c.acta_entrega_id = a.id and i.nombre = 'Botiquín') from actas_entrega a where id = '${acta}'`) === '12350.0|falta', 'el acta quedó corregida en la base')
  ok(sql(`select count(*) from actas_ediciones where acta_id = '${acta}'`) === '1', 'una corrección registrada con antes y después')

  // ---- B) OT: veces de 10 minutos, sin acta ni calidad, WhatsApp al cerrar
  await ingresar(p, 'jefe')
  await p.goto(BASE + `#/ot/${otB}?pestana=MO`)
  await p.waitForSelector('[aria-label="Veces de tiempo 1"]')
  ok(!(await p.$('[aria-label="Más tiempo 1"]')), 'ya no está el botón + de 0:30')
  await p.fill('[aria-label="Veces de tiempo 1"]', '6'); await p.press('[aria-label="Veces de tiempo 1"]', 'Enter')
  await p.waitForFunction(() => /= 1:00/.test(document.querySelector('[data-veces="1"]')?.textContent || ''))
  ok(sql(`select cantidad::int || '|' || horas_estandar from ot_trabajos where orden_trabajo_id = '${otB}'`) === '6|1.00', '6 veces × 0:10 = 1:00 h guardado')
  await p.selectOption('[aria-label="Estado del trabajo 1"]', 'terminado')
  await p.waitForTimeout(800)
  // Desde el 100 la revisión de 20 puntos del mecánico reemplaza al control de calidad y se hace siempre
  await p.goto(BASE + `#/ot/${otB}?pestana=QC`); await p.waitForSelector('[data-hacer-revision]'); await p.click('[data-hacer-revision]')
  await p.waitForSelector('[data-todo-bien]'); await p.click('[data-todo-bien]'); await p.click('[data-guardar-revision]'); await p.waitForSelector('text=REVISADA · TODO BIEN')
  await p.goto(BASE + `#/ot/${otB}?pestana=${encodeURIComponent('✓')}`)
  await p.waitForSelector('button:has-text("Cerrar OT")')
  const cond = await p.textContent('[data-segmento]')
  ok(!/Control de calidad de mecánica/.test(cond) && !/Acta de entrega firmada/.test(cond), 'sin frenos/suspensión/embrague no pide calidad ni acta')
  await p.waitForSelector('button:has-text("Cerrar OT"):not([disabled])')
  await p.click('button:has-text("Cerrar OT")')
  await p.waitForSelector('[data-wa-cierre]')
  const href = await p.getAttribute('[data-wa-cierre]', 'href')
  ok(/wa\.me\/593964567890/.test(href) && /fue entregada/.test(decodeURIComponent(href)), 'al cerrar aparece el botón de WhatsApp al chofer con la OT')
  ok(sql(`select estado from ordenes_trabajo where id = '${otB}'`) === 'entregado', 'la OT se cerró sin acta ni control de calidad')

  await p.goto(BASE + `#/ot/${otA}?pestana=${encodeURIComponent('✓')}`)
  await p.waitForSelector('button:has-text("Cerrar OT")'); await p.waitForTimeout(800)
  ok(await p.isDisabled('button:has-text("Cerrar OT")'), 'sin la revisión de 20 puntos no deja cerrar (antes: control de calidad por el embrague)')

  // ---- C) OT de rescate
  await p.goto(BASE + '#/ot')
  await p.waitForSelector('[data-ot-tarjeta]')
  const tarjeta = await p.$(`[data-ot-tarjeta="${sql(`select numero from ordenes_trabajo where id = '${otC}'`)}"]`)
  ok(/orange/.test(await tarjeta.getAttribute('class')) && await tarjeta.$('[data-rescate-ot]'), 'la OT de rescate sale en naranja con la etiqueta RESCATE')
  await p.goto(BASE + `#/ot/${otC}?pestana=RC`)
  await p.click('[data-iniciar-rescate]')
  const modal = p.locator('[role="dialog"]')
  await modal.locator('div.min-w-0:has(> label:text-is("Dónde está (ruta, referencia, km)")) input').fill('Km 20 vía a la costa')
  await modal.locator('button:has-text("M01")').first().click()
  await modal.locator('button:has-text("Asignar rescate")').click()
  await p.waitForSelector('[data-rescate-en-ot] [data-bitacora]')
  ok(sql(`select count(*) from rescates where orden_trabajo_id = '${otC}' and ubicacion like 'Km 20%'`) === '1', 'el rescate se creó ligado a la OT (pestaña Rescate con bitácora)')
  await p.goto(BASE + '#/ot/nueva')
  await p.click('button:has-text("Rescate")')
  ok(await p.$('[data-aviso-rescate]'), 'en Nueva OT está el tipo Rescate')

  // ---- D) Administrativo Solumar
  await ingresar(p, 'solumar')
  await p.goto(BASE + '#/ot'); await p.waitForTimeout(800)
  ok((await p.evaluate(() => location.hash)).startsWith('#/montacargas'), 'Solumar va directo a Montacargas (no ve OT)')
  await p.waitForSelector('[data-revision-fila="MC002"]')
  const pest = await p.$$eval('[data-pestana-mc]', x => x.map(e => e.getAttribute('data-pestana-mc')))
  ok(pest.join() === 'revisiones', 'Solumar solo tiene la pestaña Revisiones 360')
  await p.click('[data-revision-fila="MC002"]')
  await p.fill('[aria-label="Comentario de la revisión"]', 'Revisar nivel de aceite hidráulico mañana')
  await p.click('[data-marcar-revisada] button')
  await p.waitForTimeout(800)
  ok(sql("select revisada_por || '|' || revision_comentario from mc_inspecciones where comentario = 'Revisión de prueba 089'") === '89898989-8989-8989-8989-898989898989|Revisar nivel de aceite hidráulico mañana', 'Solumar marca la revisión 360 como revisada con su comentario')
  const menu = await p.textContent('aside')
  ok(/Montacargas/.test(menu) && !/Órdenes de trabajo/.test(menu) && !/Flota y parados/.test(menu), 'el menú de Solumar solo tiene Montacargas (más inicio, mensajes y manual)')

  ok(!errores.length, 'sin errores de JavaScript ' + errores.join(' | '))
  await b.close(); console.log('PRUEBA 089 (navegador) OK')
})().catch(e => { console.error(e); process.exit(1) })
