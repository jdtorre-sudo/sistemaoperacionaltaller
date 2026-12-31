// Prueba 136 (pantalla): nómina con parte operativa y administrativa, esquema del administrativo,
// reporte para RRHH (imagen + Excel con el detalle + correo). Datos inventados.
// Antes: reiniciar_bd.sh; Vite (5173) + simulador.
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const { execSync } = require('child_process')
const XLSX = require('xlsx')
const BASE = 'http://localhost:5173/'
const ok = (cond, texto) => { if (!cond) throw new Error('FALLÓ: ' + texto); console.log('✓ ' + texto) }
const sql = q => execSync('psql -h /tmp/pgtest -p 55432 -U postgres -d taller -Atq -v ON_ERROR_STOP=1', { input: q, stdio: ['pipe', 'pipe', 'pipe'] }).toString().trim()
;(async () => {
  // Asistencia de los últimos 3 días para M01 y A01, y 2 h extra validadas de A01
  sql(`insert into asistencia (fecha, tecnico_id, estado, horas_presentes)
       select current_date - d, t.id, 'presente', 8 from tecnicos t, generate_series(1, 3) d where t.codigo in ('M01', 'A01') on conflict (fecha, tecnico_id) do nothing;
       insert into horas_extras (fecha, tecnico_id, horas, recargo, motivo, estado)
       select current_date - 2, id, 2, 50, 'Inventario de fin de mes', 'validada' from tecnicos where codigo = 'A01' and not exists (select 1 from horas_extras h where h.tecnico_id = tecnicos.id and h.motivo = 'Inventario de fin de mes');
       update configuracion set valor = 'rrhh@ejemplo.local' where clave = 'correo_rrhh';
       update tecnicos set en_nomina = true where codigo = 'A01';`)
  const nav = await chromium.launch(); const errores = []
  const ctx = await nav.newContext({ viewport: { width: 1400, height: 900 }, acceptDownloads: true })
  const p = await ctx.newPage()
  p.on('pageerror', e => errores.push(String(e))); p.on('dialog', d => d.accept())
  await p.goto(BASE); await p.waitForSelector('#usuario'); await p.fill('#usuario', 'admin'); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })

  // 1) Esquema: el administrativo A01 sale en su tabla y se le pone el sueldo (sin bonos)
  await p.goto(BASE + '#/nomina/esquema'); await p.waitForSelector('[data-esquema-administrativa]')
  ok(await p.locator('[data-esquema-administrativa] tr[data-tecnico="A01"]').count() === 1, 'A01 sale en la tabla administrativa del esquema')
  ok(await p.locator('[data-esquema] tr[data-tecnico="A01"]').count() === 0, 'A01 no sale entre los técnicos')
  // 137: A02 está fuera de la nómina; se agrega desde «Fuera de la nómina» y pasa a la tabla administrativa
  ok(await p.locator('[data-esquema-administrativa] tr[data-tecnico="A02"]').count() === 0, 'A02 (sin marca) no está en la nómina')
  await p.click('[data-fuera-nomina] button >> nth=0'); await p.click('[aria-label="Agregar A02 a la nómina"]'); await p.waitForSelector('text=Agregado a la nómina')
  await p.waitForSelector('[data-esquema-administrativa] tr[data-tecnico="A02"]')
  ok(true, 'A02 agregado a la nómina desde «Fuera de la nómina»')
  await p.click('[aria-label="Quitar A02 de la nómina"]', { noWaitAfter: true }).catch(() => {})
  await p.click('[aria-label="Editar esquema A01"]')
  ok(await p.locator('text=Bono PISO 0').count() === 0, 'el administrativo no tiene bonos por piso')
  await p.fill('[aria-label="sueldo_base"]', '480'); await p.click('.fixed button:has-text("Guardar")'); await p.waitForSelector('text=Esquema guardado')
  await p.click('[aria-label="Editar esquema M01"]'); await p.fill('[aria-label="sueldo_base"]', '600'); await p.click('.fixed button:has-text("Guardar")'); await p.waitForSelector('text=Esquema guardado >> nth=0')

  // 2) Calcular la nómina del período y ver las dos partes
  await p.goto(BASE + '#/nomina'); await p.waitForSelector('button:has-text("Calcular nómina"), button:has-text("Recalcular")')
  const hoy = sql("select current_date"), desde = sql("select current_date - 5")
  await p.fill('input[type="date"] >> nth=0', desde); await p.fill('input[type="date"] >> nth=1', hoy)
  await p.click('button:has-text("Calcular nómina"), button:has-text("Recalcular")'); await p.waitForSelector('[data-resumen-general]')
  ok(await p.locator('[data-nomina] tr[data-linea="M01"]').count() === 1, 'M01 en la parte operativa')
  ok(await p.locator('[data-nomina] tr[data-linea="A01"]').count() === 0, 'A01 no está en la parte operativa')
  await p.click('[data-parte="administrativa"]'); await p.waitForSelector('[data-nomina-administrativa]')
  const fila = await p.textContent('[data-nomina-administrativa] tr[data-linea="A01"]')
  ok(fila.includes('480') && fila.includes('3 día'), 'A01 en la administrativa con su sueldo y sus días: ' + fila.replace(/\s+/g, ' ').slice(0, 120))
  ok(fila.includes('$6,00'), 'HX de A01: 480/30/8 = 2 × 1,5 × 2 h = 6')

  // 3) Reporte para RRHH: imagen, Excel con detalle y correo
  await p.click('[data-abrir-reporte-rrhh]'); await p.waitForSelector('img[data-reporte-nomina]', { timeout: 20000 })
  const href = await p.getAttribute('[data-correo-rrhh]', 'href')
  ok(href.startsWith('mailto:rrhh@ejemplo.local?subject=') && decodeURIComponent(href).includes('Administrativa'), 'el correo va a RRHH con asunto y resumen')
  await p.locator('img[data-reporte-nomina]').screenshot({ path: process.env.CAPTURA || '/tmp/p136.png' })
  const [dl] = await Promise.all([p.waitForEvent('download'), p.click('[data-excel-rrhh]')])
  const ruta = await dl.path(); const wb = XLSX.readFile(ruta)
  ok(['VARIABLES', 'ADMINISTRATIVA', 'HE DETALLE', 'PRODUCCIÓN DETALLE', 'ASISTENCIA DIARIA'].every(h => wb.SheetNames.includes(h)), 'Excel con hojas: ' + wb.SheetNames.join(', '))
  const he = XLSX.utils.sheet_to_json(wb.Sheets['HE DETALLE'], { header: 1 }).flat().join(' ')
  ok(he.includes('Inventario de fin de mes'), 'la hoja de horas extras trae el detalle')
  ok(errores.length === 0, 'sin errores en la página ' + errores.join(' | '))
  await nav.close(); console.log('PRUEBA 136 OK')
})().catch(e => { console.error(e); process.exit(1) })
