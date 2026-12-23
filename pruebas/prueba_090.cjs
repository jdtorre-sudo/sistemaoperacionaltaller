// Prueba del 090: tablero gráfico de turnos de SID (arrastrar camiones a la hora, a Reagendar y a Rechazar).
// Antes: sh pruebas/reiniciar_bd.sh && psql ... -f pruebas/preparar_090.sql; Vite + simulador.
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const { execSync } = require('child_process')
const BASE = 'http://localhost:5173/'
const SALIDA = process.env.SALIDA || '/tmp/capturas_090'
const ok = (c, t) => { if (!c) throw new Error('FALLÓ: ' + t); console.log('✓ ' + t) }
const sql = q => execSync('psql -h /tmp/pgtest -p 55432 -U postgres -d taller -Atq -v ON_ERROR_STOP=1', { input: q, stdio: ['pipe', 'pipe', 'pipe'] }).toString().trim()
async function ingresar(p, usuario) {
  await p.evaluate(() => { localStorage.clear(); sessionStorage.clear() }).catch(() => undefined)
  await p.goto(BASE + '#/'); await p.reload(); await p.waitForSelector('#usuario')
  await p.fill('#usuario', usuario); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })
}
/** Arrastra con el mouse paso a paso (como lo haría una persona). */
async function arrastrar(p, desde, hasta) {
  await p.locator(desde).first().scrollIntoViewIfNeeded(); await p.locator(hasta).first().scrollIntoViewIfNeeded()
  const a = await p.locator(desde).first().boundingBox(), b = await p.locator(hasta).first().boundingBox()
  await p.mouse.move(a.x + a.width / 2, a.y + a.height / 2); await p.mouse.down()
  await p.mouse.move(a.x + a.width / 2 + 10, a.y + a.height / 2 + 10, { steps: 3 })
  await p.mouse.move(b.x + b.width / 2, b.y + Math.min(60, b.height / 2), { steps: 12 })
  await p.mouse.up()
}

;(async () => {
  require('fs').mkdirSync(SALIDA, { recursive: true })
  const nav = await chromium.launch(); const errores = []
  const p = await nav.newPage({ viewport: { width: 1440, height: 1000 }, timezoneId: 'America/Guayaquil' })
  p.on('pageerror', e => errores.push(String(e)))

  await ingresar(p, 'jefe')
  await p.goto(BASE + '#/flota/v/solicitudes'); await p.waitForSelector('[data-tablero-turnos]')
  ok(true, 'Solicitudes de SID abre directo en el Tablero')
  ok(await p.locator('[data-por-programar] [data-camion-turno]').count() === 3, 'las 3 unidades nuevas están en «Por programar» como camioncitos')
  const primero = await p.locator('[data-por-programar] [data-camion-turno]').first().getAttribute('data-camion-turno')
  ok(primero === 'DP1034', 'primero el de prioridad alta (DP1034)')
  ok((await p.locator('[data-camion-turno="DP1034"]').innerText()).includes('Falla de prueba 1'), 'el camión trae la falla de SID adentro')
  ok(await p.locator('[data-hora-actual]').count() === 1, 'hoy se ve la línea roja de la hora actual')
  ok(await p.locator('[data-lista-rechazados] [data-camion-turno="DPX-RECH"]').count() === 1, 'el rechazado de hace 3 días sale en la zona Rechazar')
  await p.screenshot({ path: `${SALIDA}/01_tablero.png` })

  // Tocar un camión: abre todo lo que mandó SID
  await p.click('[data-por-programar] [data-camion-turno="DP151"]'); await p.waitForSelector('[data-detalle-turno]')
  ok((await p.locator('[data-detalle-turno]').innerText()).includes('CHOFER PRUEBA 2'), 'al tocarlo se ve el detalle con chofer y fallas')
  await p.keyboard.press('Escape'); await p.locator('[data-detalle-turno]').waitFor({ state: 'detached' }).catch(async () => { await p.click('[role=dialog] button[aria-label="Cerrar"]') })

  // Arrastrar DP1034 a mañana a las 9:00
  const manana = sql("select ((now() at time zone 'America/Guayaquil')::date + 1)::text")
  await p.click(`[data-dia="${manana}"]`); await p.waitForSelector('[data-hora-actual]', { state: 'detached' })
  ok(true, 'en otro día no hay línea de la hora actual')
  await arrastrar(p, '[data-por-programar] [data-camion-turno="DP1034"]', '[data-soltar="h:9"]')
  await p.waitForSelector('text=Avisar al chofer por WhatsApp')
  ok((await p.locator('[data-aviso-wa] pre').innerText()).includes('tiene turno en el taller'), 'la primera vez el mensaje es el normal de turno')
  ok(sql("select to_char(hora_programada at time zone 'America/Guayaquil', 'YYYY-MM-DD HH24:MI') || '|' || turno || '|' || estado from sid_turnos where sid_id = 9001") === `${manana} 09:00|dia|programado`, 'al soltarlo en las 9:00 queda programado para mañana a las 9:00, turno de día')
  ok(sql("select count(*) from sid_eventos e join sid_turnos t on t.id = e.turno_id where t.sid_id = 9001 and e.accion = 'aprobar'") === '1', 'se encola el aviso a SID')
  ok(await p.locator('[data-aviso-wa] a[href*="wa.me/593980000001"]').count() === 1, 'sale el botón de WhatsApp al chofer')
  await p.click('button:has-text("Listo")')
  await p.waitForSelector('[data-soltar="h:9"] [data-camion-turno="DP1034"]'); ok(true, 'el camión queda en la columna de las 9:00 (azul)')
  await p.screenshot({ path: `${SALIDA}/02_programado.png` })

  // Moverlo dentro del mismo día no es reagendar
  await arrastrar(p, '[data-soltar="h:9"] [data-camion-turno="DP1034"]', '[data-soltar="h:11"]')
  await p.waitForSelector('text=Avisar al chofer por WhatsApp'); await p.click('button:has-text("Listo")')
  await p.waitForSelector('[data-soltar="h:11"] [data-camion-turno="DP1034"]')
  ok(sql("select reagendado_veces from sid_turnos where sid_id = 9001") === '0', 'cambiar la hora el mismo día es un ajuste: no cuenta como reagendado')

  // Turno de noche sin cupo: avisa
  await arrastrar(p, '[data-por-programar] [data-camion-turno="DP176"]', '[data-soltar="h:21"]')
  await p.waitForSelector('text=No hay turno nocturno'); ok(true, 'a las 21:00 va al turno de noche: sin cupo nocturno, lo avisa')

  // Reagendar: soltar en la zona amarilla y elegir otro día
  await arrastrar(p, '[data-soltar="h:11"] [data-camion-turno="DP1034"]', '[data-soltar="reagendar"]')
  await p.waitForSelector('[role=dialog] >> text=Reagendar a otro día')
  const pasado = sql("select ((now() at time zone 'America/Guayaquil')::date + 3)::text")
  await p.fill('[role=dialog] input[type="datetime-local"]', `${pasado}T08:00`)
  await p.click('[role=dialog] button:has-text("Programar")'); await p.waitForSelector('text=Avisar al chofer por WhatsApp')
  const msgReag = await p.locator('[data-aviso-wa] pre').innerText()
  ok(/se cambió del .*11:00 al .*08:00/.test(msgReag), 'el WhatsApp del reagendado dice de cuándo a cuándo se cambió: ' + msgReag.split('\n')[1])
  await p.click('button:has-text("Listo")')
  ok(sql("select reagendado_veces || '|' || to_char(hora_anterior at time zone 'America/Guayaquil', 'HH24:MI') from sid_turnos where sid_id = 9001") === '1|11:00', 'pasarlo a otro día cuenta como reagendado y guarda la hora que tenía')
  await p.waitForSelector('[data-lista-reagendados] [data-camion-turno="DP1034"]'); ok(true, 'sale en la zona Reagendar')

  // Rechazar: soltar en la zona roja con el motivo
  await arrastrar(p, '[data-por-programar] [data-camion-turno="DP151"]', '[data-soltar="rechazar"]')
  await p.waitForSelector('[role=dialog] >> text=Rechazar solicitud')
  await p.fill('[role=dialog] textarea', 'Duplicada con otra solicitud'); await p.click('[role=dialog] button:has-text("Rechazar")')
  await p.waitForSelector('text=Avisar al chofer por WhatsApp')
  const msgRech = await p.locator('[data-aviso-wa] pre').innerText()
  ok(msgRech.includes('no aceptó la solicitud de turno de la unidad DP151') && msgRech.includes('Motivo: Duplicada con otra solicitud'), 'al rechazar se abre el WhatsApp al chofer con el motivo')
  ok(await p.locator('[data-aviso-wa] a[href*="wa.me/593980000002"]').count() === 1, 'el botón va al celular del chofer de DP151')
  await p.click('button:has-text("Listo")')
  await p.waitForSelector('[data-lista-rechazados] [data-camion-turno="DP151"]')
  ok(sql("select estado || '|' || rechazo_motivo from sid_turnos where sid_id = 9002") === 'rechazado|Duplicada con otra solicitud', 'queda rechazada con su motivo y aparece en la zona Rechazar')

  // Atrasado: el de ayer que no llegó
  const ayer = sql("select ((now() at time zone 'America/Guayaquil')::date - 1)::text")
  await p.fill('input[aria-label="Otro día"]', ayer).catch(() => undefined)
  const atr = await p.locator('[data-soltar="h:10"] [data-camion-turno]').count()
  ok(atr === 1, 'ayer a las 10:00 está el programado que no llegó')
  await p.click('[data-dia]:first-child')
  await p.screenshot({ path: `${SALIDA}/03_zonas.png` })

  // Vista de lista sigue disponible
  await p.click('button:has-text("Por atender")'); await p.waitForSelector('[data-grupo-sid]'); ok(true, 'la lista de antes sigue en «Por atender»')

  // Coordinador de flota: ve el tablero pero no arrastra
  await ingresar(p, 'coordinador')
  await p.goto(BASE + '#/flota/v/solicitudes'); await p.waitForSelector('[data-tablero-turnos]').catch(() => undefined)
  if (await p.locator('[data-tablero-turnos]').count()) {
    ok(await p.locator('[data-por-programar] .touch-none').count() === 0, 'quien no opera OT ve el tablero pero no puede arrastrar')
  } else ok(true, 'el coordinador no tiene esta pantalla')

  ok(!errores.length, 'sin errores de JavaScript ' + errores.join(' | '))
  await nav.close(); console.log('PRUEBA 090 (navegador) OK')
})().catch(e => { console.error(e); process.exit(1) })
