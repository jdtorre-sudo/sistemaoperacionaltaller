// Prueba de pantalla del 103: rol Recursos humanos (choferes nuevos con proceso, agenda, registro y unidades),
// consulta de actas sin crearlas, acta de entrega que asigna al chofer nuevo, y revisiones 360 para el técnico con permiso.
// Antes: sh pruebas/reiniciar_bd.sh (sin correr prueba_103.sql); Vite (5173) + simulador.
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const { execSync } = require('child_process')
const BASE = 'http://localhost:5173/'
const SALIDA = process.env.SALIDA || '/tmp/capturas_103'
const ok = (c, t) => { if (!c) throw new Error('FALLÓ: ' + t); console.log('✓ ' + t) }
const sql = q => execSync('psql -h /tmp/pgtest -p 55432 -U postgres -d taller -Atq -v ON_ERROR_STOP=1', { input: q, stdio: ['pipe', 'pipe', 'pipe'] }).toString().trim()
async function ingresar(p, usuario) {
  await p.evaluate(() => { localStorage.clear(); sessionStorage.clear() }).catch(() => undefined)
  await p.goto(BASE + '#/'); await p.reload(); await p.waitForSelector('#usuario')
  await p.fill('#usuario', usuario); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })
}
const etapaEn = async (ced, et) => { for (let i = 0; i < 40; i++) { if (sql(`select etapa from choferes_nuevos where cedula = '${ced}'`) === et) return true; await new Promise(r => setTimeout(r, 250)) } return false }
const hoy = new Date(new Date().toLocaleString('en-US', { timeZone: 'America/Guayaquil' }))
const p2 = n => String(n).padStart(2, '0')
const dia = d => `${d.getFullYear()}-${p2(d.getMonth() + 1)}-${p2(d.getDate())}`
;(async () => {
  require('fs').mkdirSync(SALIDA, { recursive: true })
  const nav = await chromium.launch(); const errores = []
  const p = await nav.newPage({ viewport: { width: 1440, height: 1000 }, timezoneId: 'America/Guayaquil' })
  p.on('pageerror', e => errores.push(String(e)))
  p.on('dialog', d => void d.accept())

  // 1) RRHH entra directo a Choferes nuevos; solo tiene sus cápsulas
  await ingresar(p, 'rrhh')
  await p.waitForSelector('[data-choferes-nuevos]')
  const caps = await p.$$eval('nav a', x => x.map(e => e.textContent.trim()))
  ok(caps.some(c => c.includes('Choferes nuevos')) && caps.some(c => c.includes('Actas')) && !caps.some(c => c.includes('Órdenes de trabajo')) && !caps.some(c => c.includes('Flota')), 'RRHH ve Choferes nuevos y Actas, no OT ni flota')
  await p.goto(BASE + '#/ot'); await p.waitForSelector('[data-choferes-nuevos]')
  ok(p.url().includes('#/rrhh'), 'si intenta abrir OT vuelve a Choferes nuevos')

  // 2) Registra un chofer nuevo con la entrevista de hoy
  await p.click('[data-nuevo-chofer]'); await p.waitForSelector('[data-ficha-chofer]')
  await p.fill('[aria-label="Cédula"]', '0911111111'); await p.fill('[aria-label="Nombres"]', 'Pedro Pablo'); await p.fill('[aria-label="Apellidos"]', 'Nuevo Prueba')
  await p.fill('[aria-label="Teléfono / WhatsApp"]', '0991111111'); await p.selectOption('[aria-label="¿Cómo llegó?"]', 'referido')
  await p.fill('[aria-label="Tipo de licencia"]', 'E'); await p.fill('[aria-label="Licencia vence"]', `${hoy.getFullYear() + 2}-01-15`)
  await p.fill('[aria-label="Fecha y hora de la entrevista"]', `${dia(hoy)}T23:30`)
  await p.click('[data-guardar-chofer]'); await p.waitForSelector('[data-acciones-chofer]')
  ok((await p.locator('[data-ficha-chofer]').innerText()).includes('Postulantes'), 'queda como postulante')
  await p.screenshot({ path: `${SALIDA}/01_ficha_nuevo.png`, fullPage: true })
  // Intentar «listo» sin cumplir: avanzar hasta inducción y luego pedir listo
  for (const et of ['entrevista', 'prueba_manejo', 'documentos', 'induccion']) { await p.click('[data-avanzar]'); await etapaEn('0911111111', et); await p.waitForTimeout(500) }
  ok(await etapaEn('0911111111', 'induccion'), 'avanzó etapa por etapa hasta Inducción')
  await p.click('[data-avanzar]'); await p.waitForSelector('text=Le falta')
  ok(sql(`select etapa from choferes_nuevos where cedula = '0911111111'`) === 'induccion', 'no pasa a «Listo» si le falta algo')
  // Completa entrevista, prueba, documentos e inducción
  await p.selectOption('[aria-label="Resultado de la entrevista"]', 'aprobado'); await p.selectOption('[aria-label="Resultado de la prueba"]', 'aprobado')
  for (const c of await p.$$('[data-doc]')) await c.check()
  await p.check('[data-induccion-ok]')
  await p.click('[data-guardar-chofer]'); await p.waitForTimeout(700)
  await p.click('[data-avanzar]')
  ok(await etapaEn('0911111111', 'listo'), 'con todo completo pasa a «Listo para ingresar»')
  // Separa la unidad DR010 y crea la ficha de chofer
  await p.fill('[aria-label="Escribir unidad a separar"]', 'DR010'); await p.click('[data-opcion-auto]')
  await p.click('[data-separar-unidad]'); await p.waitForTimeout(700)
  await p.click('[data-crear-ficha]'); await p.waitForTimeout(700)
  ok(sql(`select v.codigo || '|' || (c.conductor_id is not null) from choferes_nuevos c join vehiculos v on v.id = c.vehiculo_reservado_id where c.cedula = '0911111111'`) === 'DR010|true', 'separa DR010 y crea su ficha de chofer')
  await p.screenshot({ path: `${SALIDA}/02_ficha_listo.png`, fullPage: true })
  await p.click('[aria-label="Cerrar"]'); await p.waitForSelector('[data-etapa="listo"] [data-personita]')
  ok(await p.getAttribute('[data-etapa="listo"] [data-personita]', 'data-color') === 'verde', 'en el tablero sale como personita verde en «Listo»')
  await p.screenshot({ path: `${SALIDA}/03_proceso.png`, fullPage: true })

  // 3) Otro postulante con prueba atrasada → agenda
  sql(`set role authenticated; set request.jwt.claim.sub = '10301030-1030-1030-1030-103010301030';
    select guardar_chofer_nuevo(jsonb_build_object('cedula','0922222222','nombres','Luis','apellidos','Atrasado Prueba','prueba_fecha',(now() - interval '2 days')::text));
    select guardar_chofer_nuevo(jsonb_build_object('cedula','0933333333','nombres','Mario','apellidos','Hoy Entrevista',
      'entrevista_fecha',(((now() at time zone 'America/Guayaquil')::date + time '23:00') at time zone 'America/Guayaquil')::text));`)
  await p.goto(BASE + '#/rrhh/agenda'); await p.waitForSelector('[data-agenda="atrasado"]')
  ok((await p.locator('[data-agenda="atrasado"]').innerText()).includes('ATRASADO PRUEBA'), 'la prueba vencida sale en «Atrasado»')
  ok((await p.locator('[data-agenda="hoy"]').innerText()).includes('HOY ENTREVISTA'), 'la entrevista de hoy sale en «Hoy»')
  await p.screenshot({ path: `${SALIDA}/04_agenda.png`, fullPage: true })

  // 4) Registro con Excel y unidades
  await p.goto(BASE + '#/rrhh/registro'); await p.waitForSelector('[data-tabla-rrhh]')
  const [desc] = await Promise.all([p.waitForEvent('download'), p.click('[data-excel-rrhh]')])
  ok(desc.suggestedFilename().startsWith('choferes_nuevos_'), 'descarga el registro en Excel')
  await p.goto(BASE + '#/rrhh/unidades'); await p.waitForSelector('[data-unidad-nuevo="DR010"]')
  ok(await p.getAttribute('[data-unidad-nuevo="DR010"]', 'data-reservada') === 'si' && await p.getAttribute('[data-unidad-nuevo="DR012"]', 'data-reservada') === 'no', 'DR010 sale separado (azul) y DR012 libre (blanco)')
  ok(await p.locator('[data-unidad-nuevo="DC001"]').count() === 0, 'las unidades con chofer no salen')
  await p.screenshot({ path: `${SALIDA}/05_unidades.png`, fullPage: true })

  // 5) Actas: RRHH las ve pero no las crea
  await p.goto(BASE + '#/actas/historial'); await p.waitForTimeout(800)
  ok(await p.locator('a:has-text("Entregar unidad")').count() === 0, 'RRHH ve el módulo de actas sin botones para crearlas')

  // 6) El supervisor hace el acta de entrega → pasa a Asignado
  const condNuevo = sql(`select conductor_id from choferes_nuevos where cedula = '0911111111'`)
  sql(`set role authenticated; set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
    select registrar_acta_completa('entrega', jsonb_build_object('id_local','10300000-0000-0000-0000-0000000000b1','vehiculo_id',(select id from vehiculos where codigo='DR010'),
      'conductor_id','${condNuevo}','lectura',999999,'combustible','3/4','motivo','reingreso','proximo_aceite_motor',1005000,
      'firma_conductor','data:image/png;base64,iVBORw0KGgo=','firma_responsable','data:image/png;base64,iVBORw0KGgo='));`)
  await p.goto(BASE + '#/rrhh'); await p.waitForSelector('[data-ver-cerrados]'); await p.check('[data-ver-cerrados]')
  await p.waitForSelector('[data-etapa="asignado"] [data-personita]')
  ok((await p.locator('[data-etapa="asignado"]').innerText()).includes('DR010'), 'tras el acta de entrega sale en «Asignados» con su unidad DR010')
  await p.click('[data-etapa="asignado"] [data-personita]'); await p.waitForSelector('[data-ficha-chofer]')
  ok((await p.locator('[data-ficha-chofer]').innerText()).includes('fin de prueba'), 'la ficha muestra ingreso y fin del período de prueba')
  await p.screenshot({ path: `${SALIDA}/06_asignado.png`, fullPage: true })

  // 7) Técnico con permiso «Ver revisiones 360»
  sql(`insert into mc_inspecciones (vehiculo_id, operador_id, calificacion, resultado) values ((select id from vehiculos where codigo='MC002'), '61616161-6161-6161-6161-616161616161', 90, 'observado');
       update usuarios set permisos_extra = array_append(permisos_extra, 'revisiones_360') where correo = 'tecnico@taller.local';`)
  await ingresar(p, 'tecnico')
  ok(await p.locator('nav a:has-text("Montacargas")').count() > 0, 'el técnico con el permiso tiene la cápsula Montacargas')
  await p.goto(BASE + '#/montacargas'); await p.waitForSelector('[data-revision-fila="MC002"]')
  const pest = await p.$$eval('[data-pestana-mc]', x => x.map(e => e.getAttribute('data-pestana-mc')))
  ok(pest.join() === 'revisiones', 'solo tiene la pestaña Revisiones 360')
  await p.click('[data-revision-fila="MC002"]'); await p.waitForTimeout(800)
  ok(await p.locator('[data-marcar-revisada]').count() === 0, 'puede abrir la revisión pero no marcarla como revisada')
  await p.screenshot({ path: `${SALIDA}/07_revisiones_tecnico.png`, fullPage: true })

  ok(errores.length === 0, 'sin errores en la página ' + errores.join(' | '))
  await nav.close()
  console.log('PRUEBA 103 PANTALLA OK')
})().catch(e => { console.error(e); process.exit(1) })
