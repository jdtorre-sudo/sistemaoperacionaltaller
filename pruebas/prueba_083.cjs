// Prueba 083 en pantalla: Compras → Análisis → «Cuánto comprar para los cambios programados».
// Antes: reiniciar_bd.sh, preparar_fase13.sql, 083 y Vite + simulador.   Uso: node pruebas/prueba_083.cjs   · capturas en $SALIDA
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const fs = require('fs')
const { execSync } = require('child_process')
const SALIDA = process.env.SALIDA || '/tmp/capturas_083'
fs.mkdirSync(SALIDA, { recursive: true })
const BASE = 'http://localhost:5173/'
let n = 0
const foto = async (p, nombre) => { n++; await p.screenshot({ path: `${SALIDA}/${String(n).padStart(2, '0')}_${nombre}.png`, fullPage: true }) }
const ok = (c, t) => { if (!c) throw new Error('FALLÓ: ' + t); console.log('✓ ' + t) }
const sql = q => execSync('psql -h /tmp/pgtest -p 55432 -U postgres -d taller -Atq', { input: q }).toString().trim()
const num = t => Number(String(t).replace(/\./g, '').replace(',', '.').replace(/[^\d.-]/g, ''))
async function ingresar(p, usuario) {
  await p.evaluate(() => { localStorage.clear(); sessionStorage.clear() }).catch(() => undefined)
  await p.goto(BASE + '#/'); await p.reload(); await p.waitForSelector('#usuario')
  await p.fill('#usuario', usuario); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })
}
async function abrir(p) {
  await p.goto(BASE + '#/compras/analisis'); await p.reload(); await p.waitForSelector('[data-tabla-analisis]')
  await p.waitForSelector('[data-tabla-mant]', { timeout: 30000 })
}
const celdas = async p => p.locator('[data-mant-art="AC1540"] td').allInnerTexts()

;(async () => {
  // Fichas inventadas: DP176 y DP1034 llevan el aceite AC1540 (DC014 ya lo tiene desde preparar_fase13)
  sql(`insert into fichas_mantenimiento_items (vehiculo_id, componente_id, cantidad, articulo_id, cantidad_articulo)
       select v.id, c.id, x.q, a.id, x.qa from (values ('DP176', 22, 5.8), ('DP1034', 20, 5.25)) x(cod, q, qa)
       join vehiculos v on v.codigo = x.cod join componentes_ficha c on c.nombre = 'ACEITE DE MOTOR' join articulos a on a.codigo = 'AC1540'
      where not exists (select 1 from fichas_mantenimiento_items i where i.vehiculo_id = v.id and i.componente_id = c.id and not i.anulado);`)
  ok(sql(`select count(*) from information_schema.columns where table_name = 'v_ficha_tecnica' and column_name = 'fuera_cuadrilla'`) === '1', 'la ficha técnica dice si la unidad está fuera del tablero')
  const b = await chromium.launch()
  const pc = await b.newPage({ viewport: { width: 1400, height: 900 } })
  const errores = []; pc.on('pageerror', e => errores.push(e.message))
  await ingresar(pc, 'compras'); await abrir(pc)

  let c = await celdas(pc)
  ok(Math.abs(num(c[3]) - 15.8) < 0.01, `se necesitan 15,8 L de aceite para los 3 cambios (${c[3]})`)
  ok(num(c[2]) === 3, `3 cambios (${c[2]})`)
  ok(num(c[6]) === 16, `falta comprar 16 (no hay en bodega): ${c[6]}`)
  await foto(pc, 'cuanto_comprar')

  // Más días: nunca menos que con 30
  await pc.selectOption('select[aria-label="Días de mantenimientos"]', '90')
  await pc.waitForSelector('text=próximos 90 días')
  c = await celdas(pc)
  ok(num(c[3]) >= 15.8, `con 90 días se necesita lo mismo o más (${c[3]})`)
  await pc.selectOption('select[aria-label="Días de mantenimientos"]', '30')

  // Las unidades que no son de la empresa no suman
  sql(`update vehiculos set fuera_cuadrilla = true, fuera_cuadrilla_motivo = 'prueba' where codigo = 'DP176'`)
  await abrir(pc)
  c = await celdas(pc)
  ok(Math.abs(num(c[3]) - 10) < 0.01, `sin DP176 (fuera del tablero) se necesitan 10 L (${c[3]})`)
  sql(`update vehiculos set fuera_cuadrilla = false, fuera_cuadrilla_motivo = null where codigo = 'DP176'`)
  await abrir(pc)

  // Pedir lo que falta
  await pc.click('[data-pedir-mant]')
  const dlg = pc.locator('[role=dialog]').last(); await dlg.waitFor()
  const t = (await dlg.innerText()) + ' ' + await dlg.locator('input, textarea').evaluateAll(es => es.map(e => e.value).join(' '))
  ok(/AC1540/.test(t), 'la solicitud llega con el aceite que falta')
  ok(/\b16\b/.test(t), 'con la cantidad que falta (16)')
  ok(/Cambios programados/.test(t), 'con la nota de los cambios programados')
  await foto(pc, 'pedir_lo_que_falta')

  ok(!errores.length, 'sin errores de JavaScript ' + errores.join(' | '))
  await b.close()
  console.log('PRUEBA 083 (navegador) OK')
})().catch(e => { console.error(e); process.exit(1) })
