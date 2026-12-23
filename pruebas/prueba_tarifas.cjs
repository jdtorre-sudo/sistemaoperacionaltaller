// Prueba de "Misma tarifa para todos" (Maestros → Tarifas). Antes: reiniciar_bd.sh.
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const { execSync } = require('child_process')
const BASE = 'http://localhost:5173/'
const ok = (cond, texto) => { if (!cond) throw new Error('FALLÓ: ' + texto); console.log('✓ ' + texto) }
const dlg = p => p.locator('[role=dialog]').last()
const sql = q => execSync(`psql -h /tmp/pgtest -p 55432 -U postgres -d taller -Atc "${q}"`).toString().trim()
;(async () => {
  const nav = await chromium.launch(); const errores = []
  const pc = await (await nav.newContext({ viewport: { width: 1440, height: 950 } })).newPage(); pc.on('pageerror', e => errores.push(String(e)))
  await pc.goto(BASE); await pc.fill('#usuario', 'admin'); await pc.fill('#clave', 'prueba123'); await pc.click('button:has-text("Ingresar")'); await pc.waitForSelector('[data-lanzador]')
  const activos = Number(sql('select count(*) from tecnicos where activo')), sold = Number(sql("select count(*) from tecnicos where activo and especialidad in ('soldadura','ambas')"))
  await pc.goto(BASE + '#/maestros/tarifas'); await pc.click('button:has-text("Misma tarifa para todos")')
  await dlg(pc).locator('input[aria-label="Tarifa general"]').fill('4,50'); await dlg(pc).locator('input[aria-label="Vigente desde"]').fill('2027-01-01')
  await dlg(pc).locator(`button:has-text("Poner a ${activos} técnico(s)")`).click(); await pc.waitForSelector('text=Tarifa puesta')
  ok(Number(sql("select count(*) from tarifas_tecnico where vigente_desde = '2027-01-01' and tarifa_hora = 4.5 and not anulado")) === activos, `todos los técnicos activos (${activos}) con $4,50 desde el 01/01/2027`)
  await pc.click('button:has-text("Misma tarifa para todos")')
  await dlg(pc).locator('input[aria-label="Tarifa general"]').fill('5'); await dlg(pc).locator('input[aria-label="Vigente desde"]').fill('2027-01-01')
  await dlg(pc).locator('select[aria-label="A quiénes"]').selectOption('soldadura')
  await dlg(pc).locator(`button:has-text("Poner a ${sold} técnico(s)")`).click(); await pc.waitForSelector('text=Tarifa puesta')
  // El aviso anterior puede seguir en pantalla: esperar a que la base tenga el cambio
  for (let i = 0; i < 20 && Number(sql("select count(*) from tarifas_tecnico where vigente_desde = '2027-01-01' and tarifa_hora = 5 and not anulado")) !== sold; i++) await pc.waitForTimeout(250)
  ok(Number(sql("select count(*) from tarifas_tecnico where vigente_desde = '2027-01-01' and not anulado")) === activos && Number(sql("select count(*) from tarifas_tecnico where vigente_desde = '2027-01-01' and tarifa_hora = 5 and not anulado")) === sold,
    `solo soldadura (${sold}) pasa a $5; con la misma fecha se corrige, no se duplica`)
  ok(!errores.length, 'sin errores de JavaScript ' + errores.join(' | '))
  await nav.close(); console.log('PRUEBA TARIFAS OK')
})().catch(e => { console.error(e); process.exit(1) })
