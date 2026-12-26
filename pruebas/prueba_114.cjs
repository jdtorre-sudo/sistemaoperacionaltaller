// Prueba 114: estados Inhabilitado, Dado de baja y Vendido. Antes: reiniciar_bd.sh, preparar_fase13.sql y el 114; Vite (5173) + simulador.
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const { execSync } = require('child_process')
const BASE = 'http://localhost:5173/'
const ok = (cond, texto) => { if (!cond) throw new Error('FALLÓ: ' + texto); console.log('✓ ' + texto) }
const sql = q => execSync('psql -h /tmp/pgtest -p 55432 -U postgres -d taller -Atq -v ON_ERROR_STOP=1', { input: q, stdio: ['pipe', 'pipe', 'pipe'] }).toString().trim()
const comoPersona = q => sql(`set role authenticated; set request.jwt.claim.sub='00000000-0000-0000-0000-0000000000a1'; ${q}`)
;(async () => {
  comoPersona("update vehiculos set estado = 'baja' where codigo = 'DC007'; update vehiculos set estado = 'vendido' where codigo = 'DC014'; update vehiculos set estado = 'inhabilitado' where codigo = 'DC003'")
  sql("update vehiculos set estado = 'activo' where codigo in ('DC007','DC014','DC003')") // una función automática no los cambia
  ok(sql("select string_agg(estado, ',' order by codigo) from vehiculos where codigo in ('DC003','DC007','DC014')") === 'inhabilitado,baja,vendido', 'lo automático no cambia los tres estados')
  const nav = await chromium.launch(); const errores = []
  const p = await (await nav.newContext({ viewport: { width: 1500, height: 1000 } })).newPage()
  p.on('pageerror', e => errores.push(String(e)))
  await p.goto(BASE); await p.waitForSelector('#usuario'); await p.fill('#usuario', 'admin'); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })
  await p.goto(BASE + '#/flota'); await p.waitForSelector('text=Dado de baja', { timeout: 60000 })
  for (const t of ['Inhabilitado', 'Dado de baja', 'Vendido']) ok(await p.locator(`button:has-text("${t}")`).count() > 0, `Flota tiene la tarjeta ${t}`)
  await p.screenshot({ path: process.env.CAPTURA || '/tmp/prueba_114.png' })
  await p.goto(BASE + '#/inventarios/componentes'); await p.waitForSelector('[data-filtro-parados]', { timeout: 90000 }); await p.waitForTimeout(800)
  ok(await p.locator('tbody tr', { hasText: 'DC007' }).count() === 0 && await p.locator('tbody tr', { hasText: 'DC014' }).count() === 0, 'la matriz no muestra los dados de baja ni vendidos en Todos')
  ok(await p.locator('tbody tr', { hasText: 'DC003' }).count() === 1, 'el inhabilitado sí sale')
  await p.click('button:has-text("Dados de baja")'); await p.waitForTimeout(300)
  ok(await p.locator('tbody tr', { hasText: 'DC007' }).count() === 1, 'el filtro Dados de baja lo muestra')
  ok(errores.length === 0, 'sin errores en la página ' + errores.join(' | '))
  await nav.close(); console.log('PRUEBA 114 OK')
})().catch(e => { console.error(e.message); process.exit(1) })
