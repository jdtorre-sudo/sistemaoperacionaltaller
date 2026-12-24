// Prueba de la Fase 5 (gestión de personal) en el navegador.
// Antes: reiniciar_bd.sh.   Uso: node pruebas/prueba_fase5.cjs   · capturas en $SALIDA
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const fs = require('fs')
const SALIDA = process.env.SALIDA || '/tmp/capturas_fase5'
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
const hoy = new Intl.DateTimeFormat('en-CA', { timeZone: 'America/Guayaquil' }).format(new Date())
const sumar = (f, d) => { const x = new Date(f + 'T12:00:00'); x.setDate(x.getDate() + d); return x.toISOString().slice(0, 10) }

;(async () => {
  const nav = await chromium.launch()
  const errores = []
  const pc = await (await nav.newContext({ viewport: { width: 1440, height: 950 }, deviceScaleFactor: 1 })).newPage()
  pc.on('pageerror', e => errores.push(String(e)))

  // ------------------------------------------------ Maestro: turnos y feriado de hoy
  await ingresar(pc, 'admin')
  await pc.goto(BASE + '#/maestros/turnos'); await pc.waitForSelector('text=Sábado · grupo mediodía')
  ok(await pc.locator('text=20:00 – 05:00').count() === 1, 'turno nocturno 20:00–05:00 (cruza la medianoche)')
  ok(await pc.locator('text=09:00 – 15:00').count() === 1, 'turno de domingo 09:00–15:00'); await foto(pc, 'turnos')
  await pc.goto(BASE + '#/maestros/feriados'); await pc.click('button:has-text("Nuevo")')
  await dlg(pc).locator('.etiqueta:has-text("Fecha") + input').fill(hoy)
  await dlg(pc).locator('.etiqueta:has-text("Feriado") + input').fill('Feriado de prueba')
  await dlg(pc).locator('button:has-text("Guardar")').click(); await pc.waitForSelector('text=el registro se guardó')
  ok(true, 'feriado registrado en Maestros → Feriados')
  await salir(pc)

  // ------------------------------------------------ Supervisor: asistencia del día
  await ingresar(pc, 'jefe')
  await pc.click('nav a:has-text("Gestión de personal")'); await pc.waitForSelector('text=Guardar asistencia')
  await pc.click('button:has-text("Ver como tabla")'); await pc.waitForSelector('tr[data-tec="M01"]')
  ok(await pc.locator('text=Feriado de prueba').count() > 0, 'aviso de feriado: se trabaja y suma un día libre')
  ok(await pc.locator('text=Sin guardar').count() === 1, 'el día empieza sin guardar, con valores por defecto')
  await pc.locator('tr[data-tec="M02"] button[title="Falta"]').click()
  await pc.locator('tr[data-tec="S01"] button[title="Atraso"]').click()
  await pc.locator('tr[data-tec="S01"] td:nth-child(6) input').fill('1.5')
  ok((await pc.locator('tr[data-tec="S01"] td:nth-child(7)').innerText()).trim() === '7:30', 'atraso con 1,5 h de descuento → 7,5 h')
  await pc.click('button:has-text("Guardar asistencia")'); await pc.waitForSelector('text=Asistencia guardada')
  await pc.waitForSelector('text=Guardada'); ok(true, 'asistencia guardada para todos los técnicos'); await foto(pc, 'asistencia')

  // Saldos: M01 trabajó el feriado → 1 día libre a favor
  await pc.click('button:has-text("Saldos")'); await pc.click('button:has-text("Ver como tabla")'); await pc.waitForSelector('text=Saldo vacaciones')
  const filaM01 = pc.locator('tr').filter({ hasText: 'Carlos Mora' })
  ok((await filaM01.locator('td').nth(6).innerText()).trim().startsWith('1'), 'M01 trabajó el feriado → 1 día libre a favor')
  ok(await pc.locator('text=falta el saldo de arranque').count() > 0, 'aviso: técnicos sin saldo de arranque'); await foto(pc, 'saldos')
  await salir(pc)

  // ------------------------------------------------ Técnico: solicita vacaciones
  await ingresar(pc, 'tecnico')
  await pc.click('nav a:has-text("Calendario y licencias")'); await pc.waitForSelector('text=Saldo de vacaciones')
  await pc.click('button:has-text("Solicitar vacaciones / día libre")')
  await dlg(pc).locator('.etiqueta:has-text("Desde") + input').fill(sumar(hoy, 2))
  await dlg(pc).locator('.etiqueta:has-text("Hasta") + input').fill(sumar(hoy, 4))
  ok(await dlg(pc).locator('text=3').first().count() > 0, 'cuenta 3 días calendario')
  await dlg(pc).locator('.etiqueta:has-text("Motivo") + textarea').fill('Viaje familiar')
  await dlg(pc).locator('button:has-text("Enviar solicitud")').click(); await pc.waitForSelector('text=Solicitud enviada')
  await pc.waitForSelector('text=Pendiente'); ok(true, 'la solicitud queda pendiente en su lista')
  ok(await pc.locator(`[data-dia="${sumar(hoy, 3)}"] >> text=Vacaciones`).count() > 0 || sumar(hoy, 3).slice(0, 7) !== hoy.slice(0, 7), 'aparece en su calendario')
  await foto(pc, 'tecnico_calendario')
  await salir(pc)

  // ------------------------------------------------ Supervisor: aprueba, calendario, novedades, utilización
  await ingresar(pc, 'jefe')
  await pc.goto(BASE + '#/personal/solicitudes'); await pc.waitForSelector('text=Viaje familiar')
  await pc.click('button:has-text("Aprobar / rechazar")'); await dlg(pc).locator('button:has-text("Aprobar")').click()
  await pc.waitForSelector('text=Solicitud aprobada'); ok(true, 'el supervisor aprueba la solicitud')
  await pc.click('button:has-text("Registrar (ya aprobada)")')
  const tid = await dlg(pc).locator('select[aria-label="Persona"] option').filter({ hasText: 'M03' }).getAttribute('value')
  await dlg(pc).locator('select[aria-label="Persona"]').selectOption(tid)
  await dlg(pc).locator('.etiqueta:has-text("Tipo") + select').selectOption('licencia_medica')
  await dlg(pc).locator('button:has-text("Registrar")').click(); await pc.waitForSelector('text=Registrada y aprobada')
  ok(true, 'licencia médica registrada directamente por el supervisor')
  await pc.click('button:has-text("Calendario")'); await pc.waitForSelector('[data-dia]')
  if (sumar(hoy, 3).slice(0, 7) === hoy.slice(0, 7)) ok(await pc.locator(`[data-dia="${sumar(hoy, 3)}"] >> text=M01`).count() > 0, 'calendario del taller con las vacaciones de M01')
  await foto(pc, 'calendario')
  await pc.click('button:has-text("Novedades")'); await pc.waitForSelector('text=Horas afectadas')
  const t2 = await pc.locator('select[aria-label="Persona"] option').filter({ hasText: 'M02' }).getAttribute('value')
  await pc.locator('select[aria-label="Persona"]').selectOption(t2)
  await pc.locator('.etiqueta:has-text("Tipo") + select').selectOption('Capacitación')
  await pc.locator('.etiqueta:has-text("Horas afectadas") + input').fill('2')
  await pc.click('button:has-text("Registrar")'); await pc.waitForSelector('text=Novedad registrada')
  await pc.waitForSelector('td:has-text("Capacitación")'); ok(true, 'novedad registrada'); await foto(pc, 'novedades')
  await pc.click('button:has-text("Horas y utilización")'); await pc.waitForSelector('text=Utilización del taller')
  await pc.click('button:has-text("Diario")'); await pc.click('button:has-text("Ver como tabla")'); await pc.waitForTimeout(800)
  const fS01 = pc.locator('tr').filter({ hasText: 'Diego Vera' })
  ok((await fS01.locator('td').nth(5).innerText()).trim() === '7:30', 'utilización diaria: S01 con 7,5 h presentes')
  ok((await pc.locator('tr').filter({ hasText: 'Pedro Zambrano' }).locator('td').nth(3).innerText()).trim() === '1', 'M02 con 1 falta'); await foto(pc, 'utilizacion')

  // Celular
  const cel = await (await nav.newContext({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 1, isMobile: true })).newPage()
  await cel.goto(BASE); await cel.evaluate(() => undefined)
  ok(errores.length === 0, 'sin errores de JavaScript' + (errores.length ? ': ' + errores.join(' | ') : ''))
  await nav.close()
  console.log('Fase 5: TODO OK')
})().catch(e => { console.error(e.message); process.exit(1) })
