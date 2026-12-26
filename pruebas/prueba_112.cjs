// Prueba 112: inventario visual (tanques, filtros, baterías, motores de arranque) y plan de compra del mes.
// Antes: sh pruebas/reiniciar_bd.sh && psql … -f pruebas/preparar_fase13.sql && psql … -f pruebas/preparar_112.sql; Vite (5173) + simulador.
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const { execSync } = require('child_process')
const BASE = 'http://localhost:5173/'
const ok = (cond, texto) => { if (!cond) throw new Error('FALLÓ: ' + texto); console.log('✓ ' + texto) }
const sql = q => execSync('psql -h /tmp/pgtest -p 55432 -U postgres -d taller -Atq -v ON_ERROR_STOP=1', { input: q, stdio: ['pipe', 'pipe', 'pipe'] }).toString().trim()
;(async () => {
  const nav = await chromium.launch(); const errores = []
  const p = await (await nav.newContext({ viewport: { width: 1400, height: 1000 } })).newPage()
  p.on('pageerror', e => errores.push(String(e))); p.on('dialog', d => d.accept())
  await p.goto(BASE); await p.waitForSelector('#usuario'); await p.fill('#usuario', 'admin'); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })

  // ---------- 1. Vista visual
  await p.goto(BASE + '#/inventarios/saldo'); await p.waitForSelector('[data-vista-saldo]', { timeout: 60000 })
  await p.click('[data-vista="visual"]'); await p.waitForSelector('[data-inventario-visual]'); await p.waitForSelector('[data-visual-item]')
  const item = c => p.locator(`[data-visual-item="${sql(`select id from articulos where codigo='${c}'`)}"]`)
  ok(await item('F112A').count() === 1 && await item('F112D').count() === 1 && await item('F112H').count() === 1 && await item('F112I').count() === 1, 'aceite, filtro, batería y motor de arranque se ven por su nombre')
  ok(await item('F112J').count() === 0 && await item('F112K').count() === 0, 'el retén de aceite y la grasa no salen como fluido')
  ok(await p.locator('[data-seccion="filtro"] [data-grupo="separador"]').count() === 1, 'los filtros se agrupan por tipo (separador de agua)')
  ok((await item('F112I').innerText()).includes('SIN STOCK'), 'el motor de arranque sin stock se marca')
  ok((await item('F112A').locator('[data-stock]').innerText()).startsWith('220'), 'el tanque de aceite muestra 220')
  // capacidad real del tanque
  await item('F112A').locator('[data-capacidad]').click(); await p.waitForSelector('[data-modal-clasificar]')
  await p.fill('[data-cap]', '500'); await p.click('[data-guardar-visual]'); await p.waitForSelector('[data-modal-clasificar]', { state: 'detached' })
  await p.waitForFunction(id => document.querySelector(`[data-visual-item="${id}"]`)?.textContent?.includes('de 500'), sql("select id from articulos where codigo='F112A'"))
  ok((await item('F112A').innerText()).includes('44 %'), 'con capacidad de 500 el tanque queda al 44 %')
  ok(sql("select capacidad from inventario_visual where articulo_id=(select id from articulos where codigo='F112A')") === '500.000', 'la capacidad se guarda')
  // corregir: el retén se agrega como filtro (prueba de clasificar a mano)
  await p.click('[data-clasificar]'); await p.waitForSelector('[data-lista-clasificar]')
  await p.selectOption('[data-lista-clasificar] select', 'sin'); await p.fill('[data-buscar-clasificar]', 'RETEN')
  await p.click('[data-editar-visual="F112J"]'); await p.waitForSelector('[data-modal-clasificar]')
  await p.selectOption('[data-categoria]', 'filtro'); await p.selectOption('[data-subtipo]', 'otro'); await p.click('[data-guardar-visual]')
  await p.waitForSelector('[data-modal-clasificar]', { state: 'detached' }); await p.click('[data-lista-clasificar] ~ * button:has-text("Cerrar"), button:has-text("Cerrar")')
  await p.waitForFunction(id => !!document.querySelector(`[data-visual-item="${id}"]`), sql("select id from articulos where codigo='F112J'"))
  ok(true, 'un artículo corregido a mano aparece en la vista')
  // el tanque baja solo con una salida (se refresca cada 30 s)
  sql("insert into movimientos_inventario (fecha, articulo_id, origen, entrada, salida, observacion) values (current_date, 'aaaaaaaa-0112-0000-0000-000000000001', 'manual', 0, 20, 'Prueba 112: salida')")
  await p.waitForFunction(id => document.querySelector(`[data-visual-item="${id}"] [data-stock]`)?.textContent?.startsWith('200'), sql("select id from articulos where codigo='F112A'"), { timeout: 45000 })
  ok((await item('F112A').locator('[data-cambio]').innerText()).includes('20'), 'el tanque baja a 200 sin recargar y marca ▼ 20')

  // ---------- 2. Plan de compra del mes
  await p.goto(BASE + '#/compras/plan'); await p.waitForSelector('[data-tabla-plan]', { timeout: 90000 })
  const mes = await p.locator('[data-mes-plan]').inputValue()
  ok(mes > new Date().toISOString().slice(0, 10), 'el plan abre en el mes que viene (' + mes + ')')
  const meses = await p.locator('[data-mes-plan] option').evaluateAll(o => o.map(x => x.value))
  let elegido = null
  for (const m of meses) { await p.selectOption('[data-mes-plan]', m); await p.waitForTimeout(500); if (Number(await p.locator('[data-cambios-mes]').innerText()) > 0 && await p.locator('[data-linea-plan]').count() > 0) { elegido = m; break } }
  ok(elegido, 'hay un mes con cambios pronosticados y artículos que piden (' + elegido + ')')
  const linea = p.locator('[data-linea-plan]').first()
  await linea.locator('[data-comprar]').fill('7')
  await p.click('[data-guardar-plan]'); await p.waitForSelector('[data-aprobar-plan]')
  ok(sql(`select estado || '|' || (lineas->0->>'comprar') from planes_compra where mes='${elegido}' and not anulado`).startsWith('borrador|'), 'el plan se guarda como borrador')
  ok(sql(`select count(*) from planes_compra p, jsonb_array_elements(p.lineas) x where p.mes='${elegido}' and (x->>'comprar')::numeric = 7`) === '1', 'se guarda la cantidad corregida a mano')
  await p.click('[data-aprobar-plan]'); await p.waitForSelector('[data-pedir-plan]')
  ok(sql(`select estado from planes_compra where mes='${elegido}' and not anulado`) === 'aprobado', 'el maestro aprueba el plan')
  ok(await p.locator('[data-comprar]').count() === 0, 'un plan aprobado ya no se cambia')
  let err = ''; try { sql(`set role authenticated; set request.jwt.claim.sub='00000000-0000-0000-0000-0000000000a1'; select guardar_plan_compra('{"mes":"${elegido}","lineas":[]}')`) } catch (e) { err = String(e.stderr || e) }
  ok(err.includes('ya está aprobado'), 'la base no deja reemplazar un plan aprobado')
  ok(sql(`set role authenticated; set request.jwt.claim.sub='00000000-0000-0000-0000-0000000000a1'; select (plan_compra_real('${elegido}', array['aaaaaaaa-0112-0000-0000-000000000001'::uuid])->'aaaaaaaa-0112-0000-0000-000000000001'->>'entradas_6m')::numeric > 0`) === 't', 'calcula lo que antes se compraba por mes')
  ok(errores.length === 0, 'sin errores en la página ' + errores.join(' | '))
  await nav.close(); console.log('PRUEBA 112 OK')
})().catch(e => { console.error(e.message); process.exit(1) })
