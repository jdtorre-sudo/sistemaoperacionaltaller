// Prueba de la carga con plantilla de Excel (choferes, técnicos, proveedores, clientes, vehículos y usuarios). Antes: reiniciar_bd.sh.
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const XLSX = require('xlsx')
const fs = require('fs')
const SALIDA = process.env.SALIDA || '/tmp/capturas_plantillas'
fs.mkdirSync(SALIDA, { recursive: true })
const BASE = 'http://localhost:5173/'
const ok = (cond, texto) => { if (!cond) throw new Error('FALLÓ: ' + texto); console.log('✓ ' + texto) }
const dlg = p => p.locator('[role=dialog]').last()

;(async () => {
  const nav = await chromium.launch()
  const errores = []
  const pc = await (await nav.newContext({ viewport: { width: 1440, height: 950 }, acceptDownloads: true })).newPage()
  pc.on('pageerror', e => errores.push(String(e)))
  await pc.goto(BASE); await pc.waitForSelector('#usuario')
  await pc.fill('#usuario', 'admin'); await pc.fill('#clave', 'prueba123'); await pc.click('button:has-text("Ingresar")')
  await pc.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })

  const cargar = async (ruta, filas, nombre) => {
    await pc.goto(BASE + '#/maestros/' + ruta); await pc.waitForSelector('button:has-text("Descargar plantilla")')
    const [d] = await Promise.all([pc.waitForEvent('download'), pc.click('button:has-text("Descargar plantilla")')])
    const ruta1 = `${SALIDA}/${nombre}_plantilla.xlsx`; await d.saveAs(ruta1)
    const libro = XLSX.readFile(ruta1)
    const cab = XLSX.utils.sheet_to_json(libro.Sheets.Plantilla, { header: 1 })[0]
    ok(libro.SheetNames.includes('Instrucciones') && cab.length > 3, `${nombre}: plantilla con ${cab.length} columnas e instrucciones`)
    const ws = XLSX.utils.aoa_to_sheet([cab, ...filas.map(f => cab.map(h => f[h.replace(/ \*$/, '')] ?? ''))])
    const lleno = XLSX.utils.book_new(); XLSX.utils.book_append_sheet(lleno, ws, 'Plantilla')
    const ruta2 = `${SALIDA}/${nombre}_llena.xlsx`; XLSX.writeFile(lleno, ruta2)
    await pc.locator('input[aria-label="Cargar plantilla"]').setInputFiles(ruta2)
    await dlg(pc).locator('[data-resumen-carga]').waitFor()
    return (await dlg(pc).locator('[data-resumen-carga]').innerText())
  }

  // Choferes: 2 nuevos (uno con la cédula escrita como número), 1 con error
  let r = await cargar('choferes', [
    { 'Cédula': 912345671, 'Nombres': 'Pedro', 'Apellidos': 'Plantilla Uno', 'Celular (WhatsApp)': '0991111111', 'Licencia vence': '31/12/2027' },
    { 'Cédula': '0923456782', 'Nombres': 'Luis', 'Apellidos': 'Plantilla Dos', 'Activo': 'NO' },
    { 'Cédula': '0934567893', 'Nombres': 'Sin apellido' }], 'choferes')
  ok(r.includes('2 nuevo') && r.includes('1 con error'), 'choferes: 2 nuevos y 1 con error (falta apellido)')
  await pc.screenshot({ path: `${SALIDA}/01_revision_choferes.png` })
  await dlg(pc).locator('button:has-text("Guardar 2")').click(); await pc.waitForSelector('text=Plantilla cargada')
  await pc.fill('input[placeholder="Buscar…"]', 'Plantilla'); await pc.waitForSelector('td:has-text("0912345671")'); ok(true, 'la cédula conserva el cero inicial')
  // Volver a cargar el mismo chofer: se actualiza, no se duplica
  r = await cargar('choferes', [{ 'Cédula': '0912345671', 'Nombres': 'Pedro', 'Apellidos': 'Plantilla Uno', 'Licencia': 'E' }], 'choferes2')
  ok(r.includes('0 nuevo') && r.includes('1 se actualiza'), 'el chofer que ya existe se actualiza')
  await dlg(pc).locator('button:has-text("Guardar 1")').click(); await pc.waitForSelector('text=Plantilla cargada')

  // Técnicos: especialidad y turno por nombre
  r = await cargar('tecnicos', [{ 'Código': 's09', 'Nombre completo': 'Soldador Plantilla', 'Especialidad': 'Soldadura', 'Jornada (horas/día)': 8, 'Turno base (lunes a viernes)': 'Lunes a viernes', 'Fecha de ingreso': '01/03/2025' },
    { 'Código': 'M09', 'Nombre completo': 'Mecánico Malo', 'Especialidad': 'Pintura', 'Jornada (horas/día)': 8 }], 'tecnicos')
  ok(r.includes('1 nuevo') && r.includes('1 con error'), 'técnicos: especialidad que no está en la lista da error')
  await dlg(pc).locator('button:has-text("Guardar 1")').click(); await pc.waitForSelector('text=Plantilla cargada')
  await pc.waitForSelector('td:has-text("S09")'); ok(true, 'técnico S09 creado (código en mayúsculas)')

  // Proveedores y clientes
  r = await cargar('proveedores', [{ 'Razón social': 'Ferretería Plantilla', 'RUC': 992223334001, 'Tipo': 'Repuestos' }, { 'Razón social': 'Torno Plantilla', 'Tipo': 'Taller externo', 'Especialidad': 'Mecánica' }], 'proveedores')
  ok(r.includes('2 nuevo'), 'proveedores: 2 nuevos')
  await dlg(pc).locator('button:has-text("Guardar 2")').click(); await pc.waitForSelector('text=Plantilla cargada')
  await pc.waitForSelector('td:has-text("0992223334001")'); ok(true, 'el RUC conserva el cero inicial')
  r = await cargar('clientes', [{ 'Nombre o razón social': 'Cliente Plantilla S.A.', 'RUC': '0990000000001', 'Contacto': 'Ana' }], 'clientes')
  ok(r.includes('1 nuevo'), 'clientes: 1 nuevo')
  await dlg(pc).locator('button:has-text("Guardar 1")').click(); await pc.waitForSelector('text=Plantilla cargada')

  // Vehículos: uno nuevo, uno rentado sin cliente (error) y uno que ya existe (se actualiza)
  r = await cargar('vehiculos', [
    { 'Código': 'dp999', 'Placa': 'gba-9999', 'Tipo': 'DP', 'Marca': 'HINO', 'Modelo': '500 FC', 'Año modelo': 2023, 'Tonelaje (t)': '8,5', 'Ingreso a la flota (mes y año)': '03/2023', 'Propiedad': 'Propio', 'Estado': 'Activo', 'Km / horómetro actual': 15000 },
    { 'Código': 'DP998', 'Tipo': 'DP · Plataforma', 'Propiedad': 'Rentado a cliente', 'Estado': 'Activo' },
    { 'Código': 'DC014', 'Modelo': '500 FM', 'Capacidad de bines': 12 }], 'vehiculos')
  ok(r.includes('1 nuevo') && r.includes('1 se actualiza') && r.includes('1 con error'), 'vehículos: 1 nuevo, 1 se actualiza y 1 con error (rentado sin cliente)')
  await pc.screenshot({ path: `${SALIDA}/03_vehiculos.png` })
  await dlg(pc).locator('button:has-text("Guardar 2")').click(); await pc.waitForSelector('text=Plantilla cargada')
  await pc.fill('input[placeholder="Buscar…"]', 'DP999'); await pc.waitForSelector('td:has-text("GBA-9999")'); ok(true, 'vehículo DP999 creado (código y placa en mayúsculas)')
  // Plantilla con los datos actuales: trae toda la flota y se vuelve a cargar sin errores
  await pc.fill('input[placeholder="Buscar…"]', '')
  const [dv] = await Promise.all([pc.waitForEvent('download'), pc.click('button:has-text("Plantilla con los datos actuales")')])
  const rv = `${SALIDA}/vehiculos_actuales.xlsx`; await dv.saveAs(rv)
  const filasV = XLSX.utils.sheet_to_json(XLSX.readFile(rv).Sheets.Plantilla, { header: 1 })
  const cabV = filasV[0], dc = filasV.find(f => f[0] === 'DC014')
  ok(filasV.length >= 13 && dc && dc[cabV.indexOf('Modelo')] === '500 FM' && dc[cabV.indexOf('Capacidad de bines')] === 12 && String(dc[cabV.indexOf('Tipo *')]).startsWith('DC ·'), 'la plantilla con datos actuales trae la flota con lo guardado')
  await pc.locator('input[aria-label="Cargar plantilla"]').setInputFiles(rv)
  r = await dlg(pc).locator('[data-resumen-carga]').innerText()
  ok(r.includes('0 nuevo') && !r.includes('con error'), 'volver a cargarla sin cambios no da errores: ' + r.replace(/\n/g, ' '))
  await dlg(pc).locator('button:has-text("Cancelar")').click()

  // Usuarios con plantilla (crea, pone el rol y vincula al técnico)
  await pc.goto(BASE + '#/maestros/usuarios'); await pc.waitForSelector('button:has-text("Descargar plantilla")')
  const [du] = await Promise.all([pc.waitForEvent('download'), pc.click('button:has-text("Descargar plantilla")')])
  const ru = `${SALIDA}/usuarios_plantilla.xlsx`; await du.saveAs(ru)
  const cabU = XLSX.utils.sheet_to_json(XLSX.readFile(ru).Sheets.Plantilla, { header: 1 })[0]
  const filasU = [['splantilla', 'Soldador Plantilla', 'Técnico', 'clave1234', '0990000001', '', '', 'S09'], ['lplantilla', 'Líder Mecánica', 'Líder de taller', 'clave1234', '', 'Mecánica', '', ''],
    ['admin', 'Repetido', 'Maestro', 'clave1234', '', '', '', ''], ['corto', 'Clave corta', 'Bodega', '123', '', '', '', ''],
    ['0992223334001', 'FERRETERIA PLANTILLA', 'Proveedor', 'clave1234', '', '', '', ''], ['torno', 'TORNO PLANTILLA', 'Proveedor', 'clave1234', '', '', '', ''], ['nadie', 'Proveedor Inexistente', 'Proveedor', 'clave1234', '', '', '', '']]
  const lu = XLSX.utils.book_new(); XLSX.utils.book_append_sheet(lu, XLSX.utils.aoa_to_sheet([cabU, ...filasU]), 'Plantilla'); XLSX.writeFile(lu, `${SALIDA}/usuarios_llena.xlsx`)
  await pc.locator('input[aria-label="Cargar plantilla de usuarios"]').setInputFiles(`${SALIDA}/usuarios_llena.xlsx`)
  r = await dlg(pc).locator('[data-resumen-carga]').innerText()
  ok(r.includes('4 usuario(s) nuevo') && r.includes('3 con error'), 'usuarios: 4 listos, 3 con error (ya existe, clave corta, proveedor que no existe)')
  ok((await dlg(pc).locator('[data-fila="6"]').innerText()).includes('→ Ferretería Plantilla') && (await dlg(pc).locator('[data-fila="7"]').innerText()).includes('→ Torno Plantilla'), 'el proveedor se reconoce por el RUC del usuario o por el nombre')
  await dlg(pc).locator('button:has-text("Crear 4 usuario")').click(); await dlg(pc).locator('[data-fila="7"] >> text=Creado').waitFor(); await dlg(pc).locator('[data-fila="3"] >> text=Creado').waitFor(); await dlg(pc).locator('[data-fila="2"] >> text=Creado').waitFor()
  await pc.screenshot({ path: `${SALIDA}/02_usuarios.png` })
  await dlg(pc).locator('button:has-text("Cerrar")').click()
  await pc.waitForSelector('td:has-text("Líder Mecánica")'); ok(true, 'usuarios creados')
  await pc.fill('input[aria-label="Buscar usuario"]', 'torno'); await pc.waitForFunction(() => document.querySelectorAll('tbody tr').length === 1)
  ok((await pc.locator('tbody tr').innerText()).includes('TORNO PLANTILLA'), 'el buscador de usuarios encuentra por nombre')
  await pc.fill('input[aria-label="Buscar usuario"]', '0992223334001'); await pc.waitForSelector('tbody tr:has-text("FERRETERIA PLANTILLA")')
  await pc.fill('input[aria-label="Buscar usuario"]', ''); await pc.selectOption('select[aria-label="Filtrar por rol"]', 'proveedor')
  ok(await pc.locator('tbody tr').count() === 3, 'filtro por rol: 3 proveedores'); await pc.selectOption('select[aria-label="Filtrar por rol"]', '')
  await pc.goto(BASE + '#/maestros/tecnicos'); await pc.waitForSelector('td:has-text("S09")')
  ok((await pc.locator('tr:has(td:has-text("S09"))').innerText()).includes('Soldador Plantilla'), 'el técnico S09 quedó vinculado a su usuario')

  ok(errores.length === 0, 'sin errores de JavaScript' + (errores.length ? ': ' + errores.join(' | ') : ''))
  await nav.close()
  console.log('Plantillas: TODO OK · capturas en ' + SALIDA)
})().catch(e => { console.error(e.message); process.exit(1) })
