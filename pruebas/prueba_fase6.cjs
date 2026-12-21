// Prueba de la Fase 6 (tableros, portal del técnico y contactos) en el navegador.
// Antes: reiniciar_bd.sh y preparar_fase6.sql.   Uso: node pruebas/prueba_fase6.cjs   · capturas en $SALIDA
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const fs = require('fs')
const SALIDA = process.env.SALIDA || '/tmp/capturas_fase6'
fs.mkdirSync(SALIDA, { recursive: true })
const BASE = 'http://localhost:5173/'
let n = 0
const foto = async (p, nombre) => { n++; await p.screenshot({ path: `${SALIDA}/${String(n).padStart(2, '0')}_${nombre}.png`, fullPage: true }) }
const ok = (cond, texto) => { if (!cond) throw new Error('FALLÓ: ' + texto); console.log('✓ ' + texto) }
async function ingresar(p, usuario) {
  await p.goto(BASE); await p.waitForSelector('#usuario')
  await p.fill('#usuario', usuario); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })
}
async function salir(p) { await p.evaluate(() => { localStorage.clear(); sessionStorage.clear() }); await p.goto(BASE + '#/'); await p.reload(); await p.waitForSelector('#usuario') }
const tarjeta = (p, k) => p.locator('.tarjeta').filter({ has: p.locator(`p:text-is("${k}")`) }).first()

;(async () => {
  const nav = await chromium.launch()
  const errores = []
  const ctx = await nav.newContext({ viewport: { width: 1440, height: 950 }, deviceScaleFactor: 1, acceptDownloads: true })
  const pc = await ctx.newPage()
  pc.on('pageerror', e => errores.push(String(e)))

  // ------------------------------------------------ Técnico: producción, historial y contactos
  await ingresar(pc, 'tecnico')
  await pc.click('nav a:has-text("Producción estándar")'); await pc.waitForSelector('text=Evolución diaria')
  // El período va del 24 al 23: el embrague de hace 20 días cae en este período según el día en que se corra la prueba
  const iniPer = ms => { const d = new Date(new Date(ms).toLocaleString('en-US', { timeZone: 'America/Guayaquil' })); return d.getDate() >= 24 ? `${d.getFullYear()}-${d.getMonth()}` : `${new Date(d.getFullYear(), d.getMonth() - 1, 1).getFullYear()}-${new Date(d.getFullYear(), d.getMonth() - 1, 1).getMonth()}` }
  const hPer = iniPer(Date.now() - 20 * 864e5) === iniPer(Date.now()) ? '8:00 h' : '4:00 h'
  ok((await tarjeta(pc, 'Producción acumulada').innerText()).includes(hPer), `producción del período: ${hPer} (embrague de hoy${hPer === '8:00 h' ? ' y el de hace 20 días' : ''})`)
  await pc.waitForSelector('text=EN CURSO'); ok(await pc.locator('text=Últimos períodos oficiales').count() === 1, 'últimos 5 períodos oficiales')
  ok(await pc.locator('svg[aria-label="Gráfico de barras"] rect').count() > 0, 'gráfico de barras de horas estándar'); await foto(pc, 'tecnico_produccion')
  await pc.click('button:has-text("Mes")'); await pc.waitForTimeout(600)
  // Uno de hoy y otro de hace 20 días: el segundo solo cae en "este mes" si hoy es después del día 20
  const mesEc = d => new Date(d).toLocaleDateString('en-CA', { timeZone: 'America/Guayaquil' }).slice(0, 7)
  const esperados = mesEc(Date.now() - 20 * 864e5) === mesEc(Date.now()) ? '2' : '1'
  ok((await tarjeta(pc, 'Trabajos realizados').innerText()).includes(esperados), `en el mes: ${esperados} trabajo(s)`)
  const [dl] = await Promise.all([pc.waitForEvent('download'), pc.click('button:has-text("Excel")')])
  ok(dl.suggestedFilename().endsWith('.xlsx'), 'exporta su producción a Excel')
  await pc.click('nav a:has-text("Historial de trabajos")'); await pc.waitForSelector('text=Intervención ejecutada')
  await pc.waitForSelector('td:has-text("CAMBIO DE KIT DE EMBRAGUE")'); ok(true, 'historial con sus intervenciones'); await foto(pc, 'tecnico_historial')
  await pc.click('nav a:has-text("Contactos del taller")'); await pc.waitForSelector('[data-contacto]')
  { const total = Number(require('child_process').execSync("psql -h /tmp/pgtest -p 55432 -U postgres -d taller -tAq -c \"select count(*) from tecnicos where activo\"").toString().trim())
    ok(await pc.locator('[data-contacto]').count() === total, `directorio con todo el personal activo (${total}: técnicos y personal de apoyo)`) }
  ok(await pc.locator('[data-contacto="S01"] >> text=Disponible').count() === 1, 'disponibilidad de hoy'); await foto(pc, 'contactos')
  ok(await pc.locator('nav a:has-text("Tableros")').count() === 0, 'el técnico no ve Tableros')
  await salir(pc)

  // ------------------------------------------------ Supervisor: tableros
  await ingresar(pc, 'jefe')
  await pc.click('nav a:has-text("Tableros y reportes")'); await pc.waitForSelector('text=Cumplimiento de fecha')
  ok((await tarjeta(pc, 'OT atrasadas').innerText()).includes('1'), 'una OT atrasada')
  ok(await pc.locator('td:has-text("OT-2026-00002")').count() > 0, 'retrabajo detectado (mismo embrague en DP151)'); await foto(pc, 'tablero_taller')
  const [dl2] = await Promise.all([pc.waitForEvent('download'), pc.click('button:has-text("Excel")')])
  ok(dl2.suggestedFilename().startsWith('tablero_taller'), 'tablero del taller a Excel')
  const [pop] = await Promise.all([pc.waitForEvent('popup'), pc.click('button:has-text("PDF")')])
  await pop.waitForLoadState(); ok((await pop.content()).includes('OT atrasadas'), 'tablero del taller a PDF'); await pop.close()

  await pc.click('button:has-text("Producción por técnico")'); await pc.waitForSelector('text=Todos los técnicos')
  await pc.locator('button:has-text("Carlos Mora")').click(); await pc.waitForSelector('text=Evolución diaria')
  ok(true, 'detalle de producción de un técnico'); await foto(pc, 'tablero_produccion')

  await pc.click('button:has-text("Mecánica")'); await pc.waitForSelector('text=Costo por km por unidad')
  await pc.waitForSelector('text=Preventivos vencidos y próximos')
  ok(await pc.locator('text=Ver costos').count() > 0, 'aviso: sin permiso Ver costos no se ven dólares')
  ok(await pc.locator('td:has-text("DP151")').count() > 0, 'DP151 con sus km de Hunter'); await foto(pc, 'tablero_mecanica')

  await pc.click('button:has-text("Soldadura")'); await pc.waitForSelector('text=Gasto por causa')
  ok(await pc.locator('text=Corrosión').count() > 0 && await pc.locator('text=Golpe').count() > 0, 'causas de daño')
  ok(await pc.locator('h3:text-is("Fabricar o comprar")').count() === 0, 'sin costos no hay fabricar o comprar')

  await pc.click('button:has-text("Bodega")'); await pc.waitForSelector('text=Indicadores de inventario')
  ok(true, 'indicadores del kardex para el supervisor (solo lectura)'); await foto(pc, 'tablero_bodega')

  await pc.click('button:has-text("Clientes")'); await pc.waitForSelector('text=Reciclajes del Pacífico')
  ok(await pc.locator('td:has-text("PLANCHA ACERO 3MM")').count() > 0, 'insumos de la unidad rentada para la conciliación'); await foto(pc, 'tablero_clientes')

  // Fecha de compromiso en la OT
  await pc.goto(BASE + '#/tableros/taller'); await pc.waitForSelector('text=OT atrasadas')
  await pc.locator('a:has-text("OT-2026-00003")').first().click(); await pc.waitForSelector('[aria-label="Fecha de compromiso"]')
  const manana = new Date(Date.now() + 2 * 864e5).toISOString().slice(0, 10)
  await pc.fill('[aria-label="Fecha de compromiso"]', manana); await pc.waitForSelector('text=Fecha de compromiso guardada')
  ok(true, 'el supervisor fija la fecha de compromiso en la OT')
  await salir(pc)

  // ------------------------------------------------ Maestro: costos, fabricar o comprar
  await ingresar(pc, 'admin')
  await pc.goto(BASE + '#/tableros/soldadura'); await pc.waitForSelector('text=Fabricar o comprar')
  ok(await pc.locator('text=Pieza nueva').count() > 0, 'fabricar o comprar: conviene pieza nueva en DP1034'); await foto(pc, 'tablero_soldadura')
  await pc.goto(BASE + '#/tableros/mecanica'); await pc.waitForSelector('text=Costo por km por unidad')
  // Rango de los últimos 30 días (con "Mes" depende de qué día del mes se corra la prueba)
  await pc.click('button:has-text("Rango")'); await pc.fill('input[aria-label="Desde"]', new Date(Date.now() - 30 * 864e5).toLocaleDateString('en-CA', { timeZone: 'America/Guayaquil' }))
  await pc.waitForSelector('td:has-text("52")')
  ok(await pc.locator('td:has-text("$0,052")').count() > 0 || await pc.locator('td:has-text("$0.052")').count() > 0, 'DP151: $0,052 por km')
  await pc.goto(BASE + '#/tableros/taller'); await pc.waitForSelector('text=OT atrasadas')
  ok((await tarjeta(pc, 'OT atrasadas').innerText()).includes('0'), 'con la nueva fecha ya no hay OT atrasadas')
  await pc.goto(BASE + '#/maestros/soldadura'); await pc.waitForSelector('text=Perfiles')
  ok(errores.length === 0, 'sin errores de JavaScript' + (errores.length ? ': ' + errores.join(' | ') : ''))

  // Celular: producción del técnico
  const cel = await (await nav.newContext({ viewport: { width: 390, height: 844 }, isMobile: true, deviceScaleFactor: 1 })).newPage()
  await ingresar(cel, 'tecnico'); await cel.goto(BASE + '#/mi-produccion'); await cel.waitForSelector('text=Evolución diaria')
  const ancho = await cel.evaluate(() => document.documentElement.scrollWidth)
  ok(ancho <= 400, 'en el celular no se desborda la página (' + ancho + ' px)'); await foto(cel, 'celular_produccion')
  await nav.close()
  console.log('Fase 6: TODO OK · capturas en ' + SALIDA)
})().catch(e => { console.error(e.message); process.exit(1) })
