// Prueba de la Fase 13 en el navegador: fichas técnicas (modelo, plantilla, excepción por carro) y análisis de compras.
// Antes: reiniciar_bd.sh y preparar_fase13.sql.   Uso: node pruebas/prueba_fase13.cjs   · capturas en $SALIDA
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const fs = require('fs')
const path = require('path')
const XLSX = require(path.join(__dirname, '..', 'node_modules', 'xlsx'))
const SALIDA = process.env.SALIDA || '/tmp/capturas_fase13'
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
const dlg = p => p.locator('[role=dialog]').last()

;(async () => {
  const nav = await chromium.launch()
  const errores = []
  const ctx = await nav.newContext({ viewport: { width: 1440, height: 950 }, deviceScaleFactor: 1, acceptDownloads: true })
  const pc = await ctx.newPage()
  pc.on('pageerror', e => errores.push(String(e)))
  pc.on('dialog', d => void d.accept())

  // ------------------------------------------------ Bodega: ficha técnica del HINO 500 FC
  await ingresar(pc, 'bodega')
  await pc.goto(BASE + '#/flota/v/fichas'); await pc.waitForSelector('[data-modelos]')
  ok(await pc.locator('[data-modelo="HINO 500 FM"]:has-text("2 componente(s)")').count() === 1, 'el 500 FM ya tiene ficha (2 componentes)')
  ok(await pc.locator('[data-modelo="HINO 500 FC"]:has-text("Sin ficha")').count() === 1, 'el 500 FC sale sin ficha')
  await pc.locator('[data-modelo="HINO 500 FC"] button:has-text("Llenar")').click()
  await dlg(pc).locator('[data-comp="ACEITE DE MOTOR"]').waitFor()
  await dlg(pc).locator('input[aria-label="Cantidad ACEITE DE MOTOR"]').fill('20')
  await dlg(pc).locator('input[aria-label="Especificación ACEITE DE MOTOR"]').fill('15W40')
  await dlg(pc).locator('input[aria-label="Artículo ACEITE DE MOTOR"]').fill('AC1540 · ACEITE 15W40 GALON')
  await dlg(pc).locator('input[aria-label="Cantidad kardex ACEITE DE MOTOR"]').fill('5,25')
  await dlg(pc).locator('input[aria-label="Cantidad FILTRO DE ACEITE"]').fill('1')
  await dlg(pc).locator('input[aria-label="Artículo FILTRO DE ACEITE"]').fill('FA-HINO · FILTRO DE ACEITE HINO 500')
  await dlg(pc).locator('input[aria-label="Cantidad FILTRO SECANTE"]').fill('0')
  await foto(pc, 'ficha_modelo')
  await dlg(pc).locator('button:has-text("Guardar ficha")').click()
  await pc.waitForSelector('[data-modelo="HINO 500 FC"]:has-text("3 componente(s)")')
  ok(true, 'ficha del 500 FC guardada (aceite 20 L = 5,25 gal, filtro y “no lleva secante”)')

  // Plantilla: descarga y carga
  const [desc] = await Promise.all([pc.waitForEvent('download'), pc.click('button:has-text("Descargar plantilla")')])
  const ruta = path.join(SALIDA, 'plantilla_fichas.xlsx'); await desc.saveAs(ruta)
  const libro = XLSX.readFile(ruta), filas = XLSX.utils.sheet_to_json(libro.Sheets.Plantilla, { header: 1 })
  ok(filas.some(f => f[0] === 'HINO' && f[1] === '500 FC' && f[2] === 'ACEITE DE MOTOR' && f[3] === 20), 'la plantilla trae una fila por modelo y componente con lo guardado')
  const nuevo = [filas[0], ['VOLVO', 'FH 460', 'ACEITE DE MOTOR', 36, 'L', '15W40', 'AC1540', '9,5'], ['VOLVO', 'FH 460', 'FILTRO DE ACEITE', 2, 'UND', 'VOLVO 21707134', '', ''],
    ['VOLVO', 'FH 460', 'FILTRO DE AIRE PRIMARIO', 'dos', 'UND', '', '', ''], ['KENWORTH', 'T800', 'COMPONENTE RARO', 1, '', '', '', '']]
  const lb = XLSX.utils.book_new(); XLSX.utils.book_append_sheet(lb, XLSX.utils.aoa_to_sheet(nuevo), 'Plantilla'); const ruta2 = path.join(SALIDA, 'carga_fichas.xlsx'); XLSX.writeFile(lb, ruta2)
  await pc.setInputFiles('input[data-cargar-fichas]', ruta2)
  await dlg(pc).locator('text=no se pueden leer').waitFor()
  ok(await dlg(pc).locator('text=Fila 4: la cantidad “dos” no es un número').count() === 1, 'la plantilla avisa la cantidad mal escrita')
  await dlg(pc).locator('button:has-text("Cargar 3 línea(s)")').click()
  await dlg(pc).locator('p:has-text("Se guardaron")').waitFor()
  ok(await dlg(pc).locator('text=Fila 5: No existe el componente').count() === 1, 'el componente desconocido se reporta con su fila')
  await foto(pc, 'carga_plantilla')
  await dlg(pc).locator('button:has-text("Listo")').click()
  await pc.waitForSelector('[data-modelo="VOLVO FH 460"]:has-text("2 componente(s)")')
  ok(true, 'el VOLVO FH 460 quedó con 2 componentes desde Excel')

  // Ficha del vehículo: hereda del modelo y excepción solo de este carro
  await pc.goto(BASE + '#/flota'); await pc.click('a:has-text("DP176")'); await pc.waitForSelector('[data-ficha-tecnica] [data-item="ACEITE DE MOTOR"]')
  ok((await pc.locator('[data-ficha-tecnica] [data-item="ACEITE DE MOTOR"]').innerText()).includes('20 L · 15W40 · kardex AC1540 (5,25)'), 'DP176 hereda la ficha del 500 FC')
  await pc.click('button:has-text("Distinto en este carro")')
  await dlg(pc).locator('[data-comp="ACEITE DE MOTOR"] input[type=checkbox]').check()
  await dlg(pc).locator('input[aria-label="Cantidad ACEITE DE MOTOR"]').fill('22')
  await dlg(pc).locator('input[aria-label="Cantidad kardex ACEITE DE MOTOR"]').fill('5,8')
  await dlg(pc).locator('button:has-text("Guardar")').click()
  await pc.waitForSelector('[data-ficha-tecnica] [data-item="ACEITE DE MOTOR"]:has-text("solo este carro")')
  ok((await pc.locator('[data-ficha-tecnica] [data-item="ACEITE DE MOTOR"]').innerText()).includes('22 L'), 'excepción: DP176 lleva 22 L')
  ok((await pc.locator('[data-ficha-tecnica] [data-item="FILTRO SECANTE"]').innerText()).includes('No lleva'), 'el secante en 0 dice “No lleva”')
  await foto(pc, 'ficha_vehiculo')

  // Bodega ve el análisis y puede aplicar mín/máx, pero no ve el gasto ni precios
  await pc.goto(BASE + '#/compras/analisis'); await pc.waitForSelector('[data-tabla-analisis]')
  await pc.waitForSelector('[data-mantenimientos]', { timeout: 30000 })
  ok(await pc.locator('[data-gasto]').count() === 0, 'bodega no ve el gasto de compras')
  await pc.click('button:has-text("Todos (")')
  await pc.locator('[data-art="FA-HINO"] input[type=checkbox]').check()
  await pc.click('button:has-text("Aplicar mín/máx sugerido")')
  await pc.waitForSelector('text=Mínimo y máximo actualizados')
  ok(true, 'bodega aplica el mínimo y máximo sugeridos')
  await salir(pc)

  // ------------------------------------------------ Compras: análisis
  await ingresar(pc, 'compras')
  await pc.goto(BASE + '#/compras/analisis'); await pc.waitForSelector('[data-tabla-analisis]')
  await pc.waitForSelector('[data-mantenimientos]', { timeout: 30000 })
  const fila = pc.locator('[data-art="AC1540"]')
  ok(await fila.count() === 1, 'el aceite sale en “Pedir ahora”')
  const txt = await fila.innerText()
  ok(/Sin stock|punto de pedido/.test(txt), 'motivo visible: ' + txt.split('\n')[1])
  const celdas = await fila.locator('td').allInnerTexts()
  const prev = Number(celdas[7].replace(',', '.')), sug = Number(celdas[9].replace(/\./g, '').replace(',', '.'))
  ok(Math.abs(prev - (4.75 + 5.8 + 5.25)) < 0.01, `mantenimientos próximos del aceite = 4,75 (DC014) + 5,8 (DP176) + 5,25 (DP1034) = ${prev}`)
  ok(sug >= 24 + 15.8, `cantidad sugerida cubre el saldo negativo y los mantenimientos (${sug})`)
  ok(await pc.locator('[data-mantenimientos]:has-text("Ver 3 mantenimientos")').count() === 1, 'tres mantenimientos de aceite próximos')
  await pc.click('button:has-text("Ver 3 mantenimientos")')
  ok(await pc.locator('[data-mantenimientos]:has-text("Vencido")').count() === 1, 'DC014 vencido')
  await pc.click('button:has-text("¿Cómo se calcula?")'); await pc.waitForSelector('[data-ayuda]')
  await pc.waitForSelector('[data-gasto]:has-text("$188,50")')
  ok(true, 'gasto de compras: $188,50 (sin IVA)')
  await foto(pc, 'analisis_compras')
  // Historial de precios
  await pc.click('button:has-text("Todos (")')
  await pc.locator('[data-art="FA-HINO"] button[title="Historial de precios"]').click()
  await dlg(pc).locator('text=Elegida').first().waitFor()
  ok(await dlg(pc).locator('tbody tr').count() === 3 && (await dlg(pc).innerText()).includes('+7 %'), 'historial: 3 precios y el último subió 7 %')
  await dlg(pc).locator('button:has-text("Cerrar")').click()
  // Pedir lo sugerido
  await pc.click('button:has-text("Pedir ahora (")')
  await pc.click('button:has-text("Pedir lo sugerido")')
  await dlg(pc).locator('[data-linea="0"]').waitFor()
  ok((await dlg(pc).locator('input[aria-label="Artículo o descripción"]').first().inputValue()).startsWith('AC1540'), 'la solicitud llega con el aceite y la cantidad sugerida')
  ok(Number((await dlg(pc).locator('input[aria-label="Cantidad"]').first().inputValue())) === sug, 'misma cantidad sugerida')
  await foto(pc, 'pedir_sugerido')
  await dlg(pc).locator('button:has-text("Enviar a compras")').click()
  await pc.waitForURL(/compras\/sc\//)
  ok(true, 'solicitud creada desde el análisis')
  await pc.goto(BASE + '#/compras/analisis'); await pc.waitForSelector('[data-tabla-analisis]'); await pc.waitForSelector('[data-mantenimientos]', { timeout: 30000 }); await pc.click('button:has-text("Todos (")')
  await pc.waitForFunction(() => { const t = document.querySelectorAll(`[data-art="AC1540"] td`)[3]; return t && t.textContent.trim() !== "—" }, null, { timeout: 15000 }).catch(() => undefined)
  ok(Number((await pc.locator('[data-art="AC1540"] td').nth(3).innerText()).replace(/\./g, '').replace(',', '.')) === sug, 'el aceite ahora figura como “Ya pedido” y no se vuelve a sugerir')
  await salir(pc)

  // ------------------------------------------------ Técnico: sin acceso; maestro: componentes
  await ingresar(pc, 'tecnico'); await pc.goto(BASE + '#/compras/analisis'); await pc.waitForTimeout(800)
  ok(await pc.locator('[data-tabla-analisis]').count() === 0, 'el técnico no ve el análisis de compras')
  await salir(pc)
  await ingresar(pc, 'admin'); await pc.goto(BASE + '#/maestros/componentes_ficha'); await pc.waitForSelector('text=FILTRO DE COMBUSTIBLE PRIMARIO')
  ok(true, 'el maestro administra los componentes de la ficha')
  await foto(pc, 'componentes')

  ok(!errores.length, 'sin errores de JavaScript ' + errores.join(' | '))
  await nav.close()
  console.log('PRUEBA FASE 13 (navegador) OK')
})().catch(async e => { console.error(e); process.exit(1) })
