// Prueba del 040 en el navegador: recepción con lo que dice el chofer y hallazgos (sin aprobación), hallazgo del técnico,
// y pieza entre unidades buscada en el kardex o escrita libre. Antes: reiniciar_bd.sh.   Uso: node pruebas/prueba_040.cjs
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const { execSync } = require('child_process')
const BASE = 'http://localhost:5173/'
const ok = (cond, texto) => { if (!cond) throw new Error('FALLÓ: ' + texto); console.log('✓ ' + texto) }
const sql = q => execSync(`psql -h /tmp/pgtest -p 55432 -U postgres -d taller -tAq -c "${q}"`).toString().trim()
const dlg = p => p.locator('[role=dialog]').last()
async function ingresar(p, u) { await p.goto(BASE); await p.waitForSelector('#usuario'); await p.fill('#usuario', u); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")'); await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' }) }
async function salir(p) { await p.evaluate(() => { localStorage.clear(); sessionStorage.clear() }); await p.goto(BASE + '#/'); await p.reload(); await p.waitForSelector('#usuario') }
;(async () => {
  const nav = await chromium.launch(); const errores = []
  const pc = await (await nav.newContext({ viewport: { width: 1366, height: 900 } })).newPage(); globalThis.pc = pc
  pc.on('pageerror', e => errores.push(String(e)))
  sql("insert into articulos (id, codigo, nombre, tipo) values ('aaaaaaaa-4040-0000-0000-000000000001', 'ARR24', 'MOTOR DE ARRANQUE 24V', 'CONTABLE')")
  // 1. El asesor recibe la unidad: lo que dice el chofer y hallazgos en el mismo lugar
  await ingresar(pc, 'jefe'); await pc.goto(BASE + '#/ot/nueva'); await pc.waitForSelector('text=Nueva orden de trabajo')
  await pc.fill('#buscar-vehiculo', 'dp176'); await pc.click('button:has-text("DP176")'); await pc.fill('#lectura', '99999')
  await pc.locator('button').filter({ hasText: /^F$/ }).click(); await pc.click('button:has-text("Marcar todo OK")')
  await pc.fill('[aria-label="Solicitud 1"]', 'No frena bien')
  await pc.fill('[aria-label="Hallazgo 1"]', 'Llanta delantera lisa')
  await pc.screenshot({ path: '/tmp/capturas_040_nueva.png', fullPage: true })
  await pc.click('button:has-text("Abrir orden de trabajo")'); await pc.waitForSelector('[data-segmento="1"]'); await pc.click('[data-tab="S"]'); await pc.waitForSelector('[data-segmento="S"]')
  ok(await pc.locator('[data-segmento="S"] [data-chofer] >> text=No frena bien').count() === 1 && await pc.locator('[data-segmento="S"] [data-hallazgos] >> text=Llanta delantera lisa').count() === 1, 'la recepción muestra lo del chofer y los hallazgos juntos')
  ok(await pc.locator('[data-segmento="S"] >> text=Informativo').count() >= 1 && await pc.locator('text=Aprobar y registrar').count() === 0, 'el hallazgo queda como informativo (por atender), sin aprobación')
  ok(await pc.locator('[data-segmento="2"], [data-segmento="3"]').count() === 0, 'ya no hay partes 2 y 3 separadas')
  await pc.screenshot({ path: '/tmp/capturas_040_ot.png', fullPage: true })
  // 2. El técnico asignado anota un hallazgo
  const ot = sql("select id from ordenes_trabajo"), tec = sql("select id from tecnicos where usuario_id = '22222222-2222-2222-2222-222222222222'")
  sql(`set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111'; set role authenticated; select guardar_trabajo(jsonb_build_object('orden_trabajo_id', '${ot}', 'intervencion_id', (select i.id from intervenciones i join sistemas s on s.id = i.sistema_id where s.taller = 'mecanica' limit 1), 'cantidad', 0, 'origen', 'chofer', 'solicitud_id', (select id from ot_solicitudes limit 1), 'tecnicos', jsonb_build_array(jsonb_build_object('tecnico_id', '${tec}'))))`)
  await salir(pc); await ingresar(pc, 'tecnico'); await pc.goto(BASE + '#/ot/' + ot); await pc.waitForSelector('[data-segmento="1"]')
  await pc.click('[data-tab="S"]'); await pc.waitForSelector('[data-segmento="S"]')
  await pc.click('button:has-text("Anotar hallazgo")'); await dlg(pc).locator('input, textarea').first().fill('Fuga de aceite en el cárter')
  await dlg(pc).locator('button:has-text("Guardar")').click(); await pc.waitForSelector('[data-hallazgos] >> text=Fuga de aceite en el cárter')
  ok(true, 'el técnico asignado anota un hallazgo')
  // 3. Pieza entre unidades: del kardex o libre
  await salir(pc); await ingresar(pc, 'admin'); await pc.goto(BASE + '#/flota/v/piezas'); await pc.click('button:has-text("Pasar una pieza")')
  await dlg(pc).locator('#buscar-vehiculo').first().fill('DC014'); await dlg(pc).locator('button:has-text("DC014")').first().click()
  await dlg(pc).locator('#buscar-vehiculo').fill('DP176'); await dlg(pc).locator('button:has-text("DP176")').first().click()
  await dlg(pc).locator('input[aria-label="Pieza"]').fill('ARR24 · MOTOR DE ARRANQUE 24V'); await dlg(pc).locator('[data-tipo-pieza] >> text=Del kardex').waitFor()
  ok(true, 'reconoce el artículo del kardex')
  await dlg(pc).locator('button:has-text("Registrar")').click(); await pc.waitForSelector('[data-pieza="MOTOR DE ARRANQUE 24V"] >> text=ARR24')
  await pc.click('button:has-text("Pasar una pieza")')
  await dlg(pc).locator('#buscar-vehiculo').first().fill('DC014'); await dlg(pc).locator('button:has-text("DC014")').first().click()
  await dlg(pc).locator('#buscar-vehiculo').fill('DP176'); await dlg(pc).locator('button:has-text("DP176")').first().click()
  await dlg(pc).locator('input[aria-label="Pieza"]').fill('Espejo lateral'); await dlg(pc).locator('[data-tipo-pieza] >> text=Línea libre').waitFor()
  await dlg(pc).locator('button:has-text("Registrar")').click(); await pc.waitForSelector('[data-pieza="ESPEJO LATERAL"]')
  ok(sql("select count(*) from piezas_entre_unidades where articulo_id is not null") === '1' && sql("select count(*) from piezas_entre_unidades") === '2', 'una del kardex y una línea libre')
  ok(!errores.length, 'sin errores de JavaScript' + (errores.length ? ': ' + errores.join(' | ') : ''))
  await nav.close(); console.log('PRUEBA 040 EN NAVEGADOR OK')
})().catch(async e => { console.error(e); if (globalThis.pc) await globalThis.pc.screenshot({ path: '/tmp/capturas_040_error.png', fullPage: true }).catch(() => {}); process.exit(1) })
