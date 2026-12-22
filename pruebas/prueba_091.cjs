// Prueba del 091: SID para actas, orden de inspección, ! que parpadea, solicitudes informativas,
// bitácora de la cuadrilla, OT de día / noche con filtro de fecha y camioncitos en Actas.
// Antes: sh pruebas/reiniciar_bd.sh && psql ... -f pruebas/preparar_091.sql; Vite + simulador.
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const { execSync } = require('child_process')
const BASE = 'http://localhost:5173/'
const SALIDA = process.env.SALIDA || '/tmp/capturas_091'
const ok = (c, t) => { if (!c) throw new Error('FALLÓ: ' + t); console.log('✓ ' + t) }
const sql = q => execSync('psql -h /tmp/pgtest -p 55432 -U postgres -d taller -Atq -v ON_ERROR_STOP=1', { input: q, stdio: ['pipe', 'pipe', 'pipe'] }).toString().trim()
async function ingresar(p, usuario) {
  await p.evaluate(() => { localStorage.clear(); sessionStorage.clear() }).catch(() => undefined)
  await p.goto(BASE + '#/'); await p.reload(); await p.waitForSelector('#usuario')
  await p.fill('#usuario', usuario); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })
}

;(async () => {
  require('fs').mkdirSync(SALIDA, { recursive: true })
  const nav = await chromium.launch(); const errores = []
  const p = await nav.newPage({ viewport: { width: 1440, height: 1000 }, timezoneId: 'America/Guayaquil' })
  p.on('pageerror', e => errores.push(String(e)))

  // ---------------------------------------------------------------- SID del taller
  await ingresar(p, 'jefe')
  await p.goto(BASE + '#/flota/v/solicitudes'); await p.waitForSelector('[data-tablero-turnos]')
  ok(await p.locator('[data-camion-turno="DP1034"]').count() === 0, 'la de «chofer liberado» (DP1034) no está en el tablero del taller')
  ok(await p.locator('[data-aviso-solo-actas]').count() === 1, 'se avisa que la de chofer liberado está en Actas')
  ok((await p.locator('[data-camion-turno="DC001"]').innerText()).includes('ACTA'), 'la de «asignada a mantenimiento» se ve en el taller con la marca ACTA')
  ok(await p.locator('[data-por-programar] [data-sin-gestion].parpadeo').count() === 3, 'las 3 sin gestión del taller tienen el ! rojo que parpadea')
  ok(await p.locator('[data-camion-turno="DP176"] [data-orden-inspeccion="1"]').count() === 1 && await p.locator('[data-camion-turno="DP151"] [data-orden-inspeccion="2"]').count() === 1,
    'cada camión trae el orden en que se llenó la inspección visual (DP176 1.º, DP151 2.º)')
  await p.screenshot({ path: SALIDA + '/1_tablero_sid.png' })
  await p.click('text=Por atender')
  await p.waitForSelector('[data-turno-sid="9111"]')
  ok((await p.locator('[data-turno-sid="9111"]').innerText()).includes('1.º inspección del día'), 'en la lista también se ve el orden de la inspección')
  ok(await p.locator('[data-turno-sid="9111"] [data-sin-gestion]').count() === 1, 'y el ! de sin gestión')

  // ---------------------------------------------------------------- OT: día / noche y fecha
  await p.goto(BASE + '#/ot'); await p.waitForSelector('[data-filtro-fecha]')
  const nA = sql("select numero from ordenes_trabajo where id_local='09109109-0000-0000-0000-00000000000a'"), nB = sql("select numero from ordenes_trabajo where id_local='09109109-0000-0000-0000-00000000000b'")
  await p.waitForSelector(`[data-ot-tarjeta="${nA}"]`)
  ok(await p.locator(`[data-ot-tarjeta="${nA}"] [data-pildora-turno="noche"]`).count() === 1, 'la OT abierta anoche a las 21:00 sale como NOCHE')
  ok(await p.locator(`[data-ot-tarjeta="${nB}"] [data-pildora-turno="dia"]`).count() === 1, 'la OT abierta hoy a las 10:00 sale como DÍA')
  await p.click('[data-periodo="ayer"]'); await p.waitForTimeout(600)
  ok(await p.locator(`[data-ot-tarjeta="${nA}"]`).count() === 1 && await p.locator(`[data-ot-tarjeta="${nB}"]`).count() === 0, 'filtro «Ayer»: solo la de anoche')
  await p.click('[data-periodo="hoy"]'); await p.waitForTimeout(600)
  ok(await p.locator(`[data-ot-tarjeta="${nA}"]`).count() === 0 && await p.locator(`[data-ot-tarjeta="${nB}"]`).count() === 1, 'filtro «Hoy»: solo la de hoy')
  await p.click('[data-periodo="7d"]'); await p.click('[data-turno-ot="noche"]'); await p.waitForTimeout(600)
  ok(await p.locator(`[data-ot-tarjeta="${nA}"]`).count() === 1 && await p.locator(`[data-ot-tarjeta="${nB}"]`).count() === 0, 'filtro «Noche»: solo la de noche')
  await p.screenshot({ path: SALIDA + '/2_ot_noche.png' })

  // ---------------------------------------------------------------- OT: solicitudes informativas
  await p.locator(`[data-ot-tarjeta="${nA}"]`).click(); await p.waitForURL(/#\/ot\//)
  await p.click('button:has-text("Solicitudes y hallazgos")'); await p.waitForSelector('[data-solicitudes-informativas]')
  ok((await p.locator('[data-chofer]').innerText()).includes('Informativa'), 'la presión de llanta sin trabajo sale como «Informativa»')
  const idA = sql("select id from ordenes_trabajo where id_local='09109109-0000-0000-0000-00000000000a'")
  sql(`set role authenticated; set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111'; select cambiar_estado_ot('${idA}', 'entregado', null);`)
  ok(sql(`select estado from ordenes_trabajo where id='${idA}'`) === 'entregado', 'la OT se cierra aunque la presión de llanta no tenga trabajo')

  // ---------------------------------------------------------------- Cuadrilla: bitácora
  await p.goto(BASE + '#/flota/v/cuadrilla?ver=bitacora'); await p.waitForSelector('[data-bitacora]')
  await p.waitForSelector('[data-fila-bitacora="DP1034"][data-tipo="revision"]')
  const rev = await p.locator('[data-fila-bitacora="DP1034"][data-tipo="revision"]').innerText()
  ok(rev.includes('Pablo Control') && rev.includes('CON OBSERVACIONES'), 'la bitácora dice quién revisó DP1034 y con qué resultado')
  const est = await p.locator('[data-fila-bitacora="DP1034"][data-tipo="estado"]').first().innerText()
  ok(est.includes('Pablo Control') && est.includes('Disponible'), 'y el cambio de estado a Disponible con su usuario')
  ok(await p.locator('[data-usuario-bitacora="Pablo Control"]').count() === 1, 'resumen por usuario')
  await p.screenshot({ path: SALIDA + '/3_bitacora.png' })

  // ---------------------------------------------------------------- Actas: camioncitos y SID
  await ingresar(p, 'control')
  await p.goto(BASE + '#/actas'); await p.waitForSelector('[data-camiones-actas]')
  ok(await p.locator('[data-sid-acta="DP1034"] .parpadeo').count() === 1 && await p.locator('[data-sid-acta="DC001"]').count() === 1, 'Actas abre en Camiones con las 2 solicitudes de SID para actas (con ! que parpadea)')
  ok(await p.locator('[data-camion-acta]').count() > 5, 'todas las unidades propias como camioncitos')
  ok(await p.locator('[data-camion-acta="DP151"][data-color="azul"]').count() === 1, 'DP151 tiene OT abierta: camión azul (en taller)')
  await p.screenshot({ path: SALIDA + '/4_actas_camiones.png', fullPage: true })
  await p.click('[data-sid-acta="DP1034"]'); await p.waitForSelector('[data-ficha-sid-acta]')
  ok((await p.locator('[data-ficha-sid-acta]').innerText()).includes('liberado'), 'la ficha muestra el motivo de SID')
  ok(await p.locator('[data-hacer-acta-sid]').count() === 1, 'botón para hacer el acta de recepción')
  await p.fill('[data-nota-sid]', 'Se recibió en papel, se pasa mañana'); await p.click('[data-resolver-sid]')
  await p.waitForSelector('[data-sid-acta="DP1034"][data-resuelta="si"]', { state: 'attached' })
  ok(sql("select acta_nota from sid_turnos where sid_id=9101") === 'Se recibió en papel, se pasa mañana', 'marcada como atendida con la nota del controlista')
  // un acta hecha en el sistema la da por atendida sola
  sql(`insert into actas_recepcion (numero, vehiculo_id, conductor_id, recibido_por, fecha_hora, lectura, combustible, motivo) select 'AR-PRUEBA-091', t.vehiculo_id, (select id from conductores order by apellidos limit 1), '55555555-5555-5555-5555-555555555555', now(), 1000, '1/2', 'ingreso_taller' from sid_turnos t where t.sid_id = 9102`)
  ok(sql("select acta_resuelta from v_sid_turnos where sid_id=9102") === 't', 'la de mantenimiento queda atendida sola al hacerse el acta de recepción')
  await p.click('[data-camion-acta]:first-child'); await p.waitForSelector('[data-ficha-acta]')
  ok((await p.locator('[data-ficha-acta]').innerText()).includes('Última acta'), 'cada camión abre su ficha de actas')

  ok(!errores.length, 'sin errores en la página' + (errores.length ? ': ' + errores.join(' | ') : ''))
  await nav.close()
  console.log('PRUEBA 091 OK')
})().catch(e => { console.error(e); process.exit(1) })
