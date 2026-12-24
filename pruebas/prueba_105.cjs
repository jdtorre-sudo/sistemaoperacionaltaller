// Prueba 105: Conteos rápidos (sin bajar todo el kardex). Antes: reiniciar_bd.sh y preparar_105.sql.
// Uso: node pruebas/prueba_105.cjs
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const { execSync } = require('child_process')
const BASE = 'http://localhost:5173/'
const ok = (cond, texto) => { if (!cond) throw new Error('FALLÓ: ' + texto); console.log('✓ ' + texto) }
const sql = q => execSync(`psql -h /tmp/pgtest -p 55432 -U postgres -d taller -Atq -c "${q}"`).toString().trim()
const dlg = p => p.locator('[role=dialog]').last()
;(async () => {
  const nav = await chromium.launch(); const errores = []; const pedidos = []
  const p = await (await nav.newContext({ viewport: { width: 1500, height: 900 } })).newPage()
  p.on('pageerror', e => errores.push(String(e))); p.on('request', q => pedidos.push(q.url()))
  await p.goto(BASE); await p.waitForSelector('#usuario'); await p.fill('#usuario', 'bodega'); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })
  await p.goto(BASE + '#/inventarios/conteos'); await p.waitForSelector('text=Hoja de conteo', { timeout: 60000 })
  ok(true, 'Conteos abre')
  await p.click('button:has-text("Nuevo conteo")'); await p.waitForSelector('text=/\\d+ artículos en este conteo/')
  const t = await dlg(p).locator('text=/artículos en este conteo/').innerText()
  ok(/^3 artículos/.test(t), 'el conteo "últimos 30 días" toma solo los 3 artículos con movimiento: ' + t)
  await dlg(p).locator('button:has-text("Crear conteo")').click(); await p.waitForSelector('text=Terminar y enviar a aprobación')
  ok(await p.locator('[data-fis]').count() === 3, 'la hoja tiene 3 líneas')
  ok(await p.locator('th', { hasText: 'Saldo kardex al contar' }).count() === 0, 'a ciegas: no se ve el saldo')
  const filaDe = n => p.locator('tr', { hasText: n }).locator('[data-fis]')
  const antes = pedidos.length
  await filaDe('C105 FILTRO ACEITE').fill('10'); await filaDe('C105 FILTRO ACEITE').press('Enter'); await p.waitForTimeout(800)
  await filaDe('C105 FILTRO AIRE').fill('7'); await filaDe('C105 FILTRO AIRE').press('Enter'); await p.waitForTimeout(800)
  const nuevos = pedidos.slice(antes).filter(u => u.includes(':54321'))
  ok(nuevos.length <= 4 && !nuevos.some(u => /foto_kardex|v_saldos_articulo|v_movimientos/.test(u)), 'cada número guarda y relee solo su línea (' + nuevos.length + ' pedidos)')
  ok(sql("select string_agg(fisico::int::text, ',' order by fisico) from inv_toma_lineas where fisico is not null") === '7,10', 'los dos números quedaron guardados en la base')
  ok((await p.locator('text=Contados').locator('..').innerText()).includes('2'), 'la tarjeta Contados dice 2')
  p.once('dialog', d => d.accept())
  await p.click('button:has-text("Terminar y enviar a aprobación")'); await p.waitForSelector('text=Aprobar y ajustar saldos')
  ok(await p.locator('th', { hasText: 'Saldo kardex al contar' }).count() === 1, 'al aprobar se ve el saldo')
  ok((await p.locator('text=Con diferencia').first().locator('..').innerText()).includes('1'), 'una línea con diferencia (filtro de aire: 8 en kardex, 7 contados)')
  await p.click('button:has-text("Aprobar y ajustar saldos")'); await dlg(p).locator('input[type=password]').fill('4321'); await dlg(p).locator('button:has-text("Aprobar")').click()
  await p.waitForSelector('text=ajustes generados en Movimientos', { timeout: 30000 }); ok(true, 'aprobado con clave')
  ok(sql("select sum(m.entrada - m.salida)::int from movimientos_inventario m join articulos a on a.id = m.articulo_id where a.codigo = 'C105B' and not m.anulado") === '7', 'el saldo del filtro de aire quedó en 7')
  await p.click('button:has(.fa-arrow-left)'); await p.waitForSelector('text=Hoja de conteo')
  const fila = p.locator('tbody tr').first(); await p.waitForSelector('tbody tr:has-text("APROBADO")')
  const tx = await fila.innerText()
  ok(/APROBADO/.test(tx) && /\t3\t/.test(tx) && /\t2\t/.test(tx), 'la lista muestra el conteo aprobado con 3 artículos y 2 contados')
  ok(!pedidos.some(u => u.includes('foto_kardex')), 'Conteos nunca bajó el kardex completo')
  ok(!errores.length, 'sin errores ' + errores.join(' | '))
  await nav.close(); console.log('PRUEBA 105 NAVEGADOR OK')
})().catch(e => { console.error(e); process.exit(1) })
