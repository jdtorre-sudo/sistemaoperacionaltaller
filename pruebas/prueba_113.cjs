// Prueba 113: en Inventarios → Registro de componentes las unidades paradas salen en rojo (no tienen recorrido).
// Antes: sh pruebas/reiniciar_bd.sh && psql … -f pruebas/preparar_fase13.sql; Vite (5173) + simulador. La prueba abre una parada inventada.
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const { execSync } = require('child_process')
const BASE = 'http://localhost:5173/'
const ok = (cond, texto) => { if (!cond) throw new Error('FALLÓ: ' + texto); console.log('✓ ' + texto) }
const sql = q => execSync('psql -h /tmp/pgtest -p 55432 -U postgres -d taller -Atq -v ON_ERROR_STOP=1', { input: q, stdio: ['pipe', 'pipe', 'pipe'] }).toString().trim()
;(async () => {
  const cod = sql("select v.codigo from vehiculos v where v.estado = 'activo' and v.codigo is not null and not exists (select 1 from parados p where p.vehiculo_id = v.id and p.estado = 'parado' and not p.anulado) order by v.codigo limit 1")
  sql(`insert into parados (vehiculo_id, tipo_id, fecha_parada, dias_estandar, observacion) select v.id, (select id from parados_tipos order by 1 limit 1), current_date - 4, 3, 'Prueba 113' from vehiculos v where v.codigo = '${cod}'`)
  const nav = await chromium.launch(); const errores = []
  const p = await (await nav.newContext({ viewport: { width: 1500, height: 1000 } })).newPage()
  p.on('pageerror', e => errores.push(String(e)))
  await p.goto(BASE); await p.waitForSelector('#usuario'); await p.fill('#usuario', 'admin'); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })
  await p.goto(BASE + '#/inventarios/componentes'); await p.waitForSelector('[data-filtro-parados]', { timeout: 90000 })
  await p.waitForFunction(() => Number(document.querySelector('[data-parados-total]')?.textContent || 0) > 0, null, { timeout: 30000 })
  const fila = p.locator('tr', { hasText: cod }).filter({ has: p.locator('[data-parado]') }).first()
  ok(await fila.count() === 1, `la unidad parada ${cod} tiene la etiqueta PARADO`)
  ok((await fila.getAttribute('class')).includes('bg-red-50'), 'su fila sale en rojo')
  ok((await fila.locator('[data-parado]').innerText()).includes('4 d'), 'dice cuántos días lleva parada')
  await p.click('[data-filtro-parados]'); await p.waitForTimeout(300)
  ok(await p.locator('tbody tr').count() === await p.locator('tbody tr [data-parado]').count(), 'el filtro Parados muestra solo las paradas')
  await p.screenshot({ path: process.env.CAPTURA || '/tmp/prueba_113.png', fullPage: false })
  sql(`update parados set estado = 'liberado', fecha_salida = current_date, comentario_salida = 'Prueba 113' where observacion = 'Prueba 113'`)
  await p.reload(); await p.waitForSelector('[data-filtro-parados]', { timeout: 90000 }); await p.waitForTimeout(1500)
  ok(await p.locator('tr', { hasText: cod }).filter({ has: p.locator('[data-parado]') }).count() === 0, 'al liberarla deja de salir en rojo')
  ok(errores.length === 0, 'sin errores en la página ' + errores.join(' | '))
  await nav.close(); console.log('PRUEBA 113 OK')
})().catch(e => { console.error(e.message); process.exit(1) })
