// Prueba 061 en pantalla: montacargas (asignar, revisión 360 en celular, tablero, OT), línea libre con margen y comisiones. Antes: reiniciar_bd.sh (con 061).
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const fs = require('fs')
const { execSync } = require('child_process')
const SALIDA = process.env.SALIDA || '/tmp/capturas_061'
fs.mkdirSync(SALIDA, { recursive: true })
const BASE = 'http://localhost:5173/'
let n = 0
const foto = async (p, nombre) => { n++; await p.screenshot({ path: `${SALIDA}/${String(n).padStart(2, '0')}_${nombre}.png`, fullPage: true }) }
const ok = (c, t) => { if (!c) throw new Error('FALLÓ: ' + t); console.log('✓ ' + t) }
// 078: una foto PNG pequeña para la revisión 360
const PNG = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAIAAACQkWg2AAAAHUlEQVR4nGP4z8BAEmIY1TCqYVTDqIZRDcNWAwB9W/8B0vX1VQAAAABJRU5ErkJggg==', 'base64')
fs.writeFileSync(`${SALIDA}/foto.png`, PNG)
const sql = q => execSync('psql -h /tmp/pgtest -p 55432 -U postgres -d taller -Atq', { input: q }).toString().trim()
async function ingresar(p, usuario) {
  await p.evaluate(() => { localStorage.clear(); sessionStorage.clear() }).catch(() => undefined)
  await p.goto(BASE + '#/'); await p.reload(); await p.waitForSelector('#usuario')
  await p.fill('#usuario', usuario); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })
}

;(async () => {
  const nav = await chromium.launch(); const errores = []
  const p = await (await nav.newContext({ viewport: { width: 1440, height: 950 }, deviceScaleFactor: 1 })).newPage()
  p.on('pageerror', e => errores.push(String(e)))
  const cel = await (await nav.newContext({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 1, isMobile: true, hasTouch: true })).newPage()
  cel.on('pageerror', e => errores.push(String(e)))

  // ---------------- Supervisora de montacarguistas: asigna el operador
  await ingresar(p, 'supmc')
  ok(await p.locator('nav a:has-text("Montacargas")').count() > 0 && await p.locator('nav a:has-text("Mecánica")').count() === 0, 'la supervisora ve Montacargas y no los ambientes del taller')
  await p.goto(BASE + '#/montacargas/asignar'); await p.waitForSelector('[data-asignar-equipo="MC002"]')
  await p.selectOption('select[aria-label="Operador de MC002"]', { label: 'Omar Operador' })
  await p.click('[data-guardar-asignacion="MC002"]'); await p.waitForSelector('text=Operador asignado')
  ok(sql(`select u.nombre_completo from mc_asignaciones a join usuarios u on u.id = a.operador_id where a.hasta is null`) === 'Omar Operador', 'MC002 queda asignado a Omar')
  await foto(p, 'asignar')

  // ---------------- Operador en el celular: revisión 360
  await ingresar(cel, 'operador')
  ok(await cel.locator('a:has-text("Órdenes de trabajo")').count() === 0, 'el operador no ve las OT')
  await cel.goto(BASE + '#/montacargas'); await cel.waitForSelector('[data-mi-equipo="MC002"]')
  ok(await cel.locator('text=Falta la revisión de hoy').count() === 1, 'avisa que falta la revisión de hoy')
  await cel.click('[data-revisar="MC002"]'); await cel.waitForSelector('[data-revision-360]')
  ok(await cel.locator('[data-guardar-revision]').isDisabled(), 'sin contestar todo no deja guardar')
  await cel.fill('input[aria-label="Horómetro"]', '8600'); await cel.selectOption('select[aria-label="Turno"]', 'Mañana')
  await cel.locator('[data-punto="Freno de servicio"] [data-estado="falla"]').click()
  await cel.locator('[data-punto="Espejos"] [data-estado="observacion"]').click()
  await cel.fill('input[aria-label="Detalle de Espejos"]', 'Espejo derecho flojo')
  for (const b of await cel.locator('[data-todo-bien]').all()) await b.click()
  ok(await cel.locator('text=Explique 1 falla(s)').count() === 1 && await cel.locator('[data-guardar-revision]').isDisabled(), 'pide explicar la falla')
  await cel.fill('input[aria-label="Detalle de Freno de servicio"]', 'El pedal se va al fondo')
  ok(await cel.locator('[data-revision-360] >> text=NO APTO').count() > 0, 'antes de guardar ya muestra NO APTO')
  await cel.locator('[data-punto="Freno de servicio"] input[type=file]').setInputFiles(`${SALIDA}/foto.png`)
  await cel.locator('[data-revision-360] .sticky input[type=file]').setInputFiles(`${SALIDA}/foto.png`)
  ok(await cel.locator('[data-fotos-por-subir] img').count() === 2, 'foto del punto con falla y foto del equipo antes de guardar')
  await foto(cel, 'revision_celular')
  await cel.click('[data-guardar-revision]'); await cel.waitForSelector('[data-resultado-revision="no_apto"]')
  const cal = sql(`select calificacion from mc_inspecciones`)
  ok(Number(cal) > 80 && Number(cal) < 100 && (await cel.locator('[data-calificacion]').innerText()).replace(',', '.').startsWith(String(Number(cal)).slice(0, 2)), `calificación ${cal}/100 guardada`)
  await cel.waitForSelector('[data-fotos-subidas="2"]'); ok(sql(`select count(*) from archivos where tabla_origen in ('mc_inspecciones', 'mc_inspeccion_items')`) === '2', 'las 2 fotos quedaron guardadas con la revisión')
  await foto(cel, 'resultado_no_apto')

  // ---------------- Supervisor del taller: tablero, responsables y atender (desde 064 la supervisora de montacarguistas solo asigna)
  await ingresar(p, 'jefe')
  await p.goto(BASE + '#/montacargas'); await p.waitForSelector('[data-tablero-mc]')
  ok((await p.locator('[data-kpi-noapto]').innerText()) === '1' && (await p.locator('[data-kpi-novedades]').innerText()) === '2', 'tablero: 1 NO APTO y 2 novedades')
  ok((await p.locator('[data-novedad-mc="Freno de servicio"] [data-responsable]').innerText()).includes('Omar Operador'), 'la novedad muestra al responsable')
  ok(await p.locator('[data-operador-mc="Omar Operador"]').count() === 1, 'cumplimiento por operador')
  await foto(p, 'tablero')
  await p.click('[data-atender="Espejos"]'); await p.fill('input[aria-label="Qué se hizo"]', 'Se ajustó el espejo')
  await p.click('[data-guardar-atencion]'); await p.waitForSelector('text=Novedad atendida')
  ok((await p.locator('[data-kpi-novedades]').innerText()) === '1', 'queda una novedad')
  await p.goto(BASE + '#/montacargas/revisiones'); await p.waitForSelector('[data-revision-fila="MC002"]')
  await p.waitForSelector('[data-revision-fila="MC002"] [data-n-fotos="2"]'); ok(true, 'el historial muestra que la revisión tiene 2 fotos')
  await p.click('[data-revision-fila="MC002"]'); await p.waitForSelector('text=El pedal se va al fondo')
  await p.waitForSelector('[data-fotos-punto] img'); await p.waitForSelector('[data-fotos-revision] img')
  ok(true, 'el detalle muestra la foto de la falla y la del equipo'); await foto(p, 'revision_con_fotos')
  ok(await p.locator('text=✔ Se ajustó el espejo').count() === 1, 'el detalle muestra la atención')

  // ---------------- OT de montacargas diferenciadas
  sql(`set role authenticated; set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
    select abrir_ot(jsonb_build_object('id_local', gen_random_uuid(), 'vehiculo_id', (select id from vehiculos where codigo = 'MC002'), 'lectura', 8600, 'motivo_ingreso', 'correctivo'));
    select abrir_ot(jsonb_build_object('id_local', gen_random_uuid(), 'vehiculo_id', (select id from vehiculos where codigo = 'DC001'), 'lectura', 999999, 'motivo_ingreso', 'correctivo'));`)
  await p.goto(BASE + '#/montacargas/ot'); await p.waitForSelector('[data-ot-mc]')
  ok(await p.locator('[data-ot-mc]').count() === 1, 'la pestaña OT muestra solo la del montacargas')
  await ingresar(p, 'jefe')
  await p.goto(BASE + '#/ot'); await p.waitForSelector('[data-ot-tarjeta]')
  ok(await p.locator('[data-ot-tarjeta]').count() === 2 && await p.locator('[data-pildora-mc]').count() === 1, 'en la lista la OT del montacargas lleva su etiqueta')
  await p.click('[data-equipo="montacargas"]')
  ok(await p.locator('[data-ot-tarjeta]').count() === 1, 'filtro Montacargas')
  await foto(p, 'ot_montacargas')
  await p.click('[data-equipo="camiones"]')
  ok(await p.locator('[data-ot-tarjeta]').count() === 1 && await p.locator('[data-pildora-mc]').count() === 0, 'filtro Camiones')
  const otCamion = sql(`select o.id from ordenes_trabajo o join vehiculos v on v.id = o.vehiculo_id where v.codigo = 'DC001'`)

  // ---------------- Ventas: línea libre con margen por la descripción
  await ingresar(p, 'ventas')
  await p.goto(BASE + `#/ot/${otCamion}`); await p.waitForSelector('[data-agregar-linea-venta]')
  await p.click('[data-agregar-linea-venta]')
  await p.fill('input[aria-label="Descripción de la línea"]', 'Llanta 9.5 para montacargas'); await p.fill('input[aria-label="Cantidad"]', '2'); await p.fill('input[aria-label="Costo unitario"]', '100')
  await p.waitForSelector('[data-linea-sugerida="Llantas"]'); await p.waitForSelector('[data-precio-sugerido]')
  ok(await p.inputValue('input[aria-label="Precio unitario"]') === '122', 'busca Llantas por la palabra y pone el precio con 18 % de margen')
  await p.fill('input[aria-label="Precio unitario"]', '105')
  ok(await p.locator('text=por debajo del mínimo').count() === 1 && await p.locator('[data-guardar-linea-venta]').isDisabled(), 'bajo el margen mínimo no deja guardar')
  await p.fill('input[aria-label="Precio unitario"]', '125'); await foto(p, 'linea_libre_margen')
  await p.click('[data-guardar-linea-venta]'); await p.waitForSelector('[data-linea-venta="Llanta 9.5 para montacargas"]')
  ok(sql(`select l.codigo || '|' || o.precio_unitario || '|' || o.costo_unitario from ot_lineas_ventas o join lineas_venta l on l.id = o.linea_venta_id`) === 'LLA|125.00|100.0000', 'guardada con línea Llantas, precio y costo')
  ok((await p.locator('[data-linea-venta="Llanta 9.5 para montacargas"]').innerText()).includes('Llantas'), 'la tabla muestra la línea de venta')

  // ---------------- Maestro: comisiones
  sql(`set session_replication_role = replica;
    insert into ventas_cotizaciones (id, numero, fecha, cliente_id, estado, factura_fecha, factura_numero, vendedor_id, vehiculo_texto) values
      ('c0000000-0000-0000-0000-000000000001', 'VC-T1', '2026-11-03', (select id from clientes order by nombre limit 1), 'facturada', '2026-11-05', '001-1', '99999999-9999-9999-9999-999999999999', 'Camión cliente');
    insert into ventas_cotizacion_lineas (cotizacion_id, tipo, descripcion, cantidad, costo_unitario, precio_lista, precio_unitario, subtotal) values
      ('c0000000-0000-0000-0000-000000000001', 'articulo', 'Repuestos', 1, 9000, 15000, 15000, 15000);`)
  await ingresar(p, 'admin')
  ok(await p.locator('nav a:has-text("Comisiones")').count() > 0, 'el maestro ve Comisiones')
  await p.goto(BASE + '#/comisiones'); await p.waitForSelector('[data-comisiones]')
  await p.fill('input[aria-label="Mes"]', '2026-11'); await p.waitForSelector('[data-vendedor="Víctor Ventas"]')
  ok((await p.locator('[data-vendedor="Víctor Ventas"] [data-comision]').innerText()).includes('675'), 'venta $15.000 con 40 % de margen: 4,5 % = $675 (como el Excel)')
  await p.click('[data-parametros-comisiones]'); await p.selectOption('select[aria-label="Jefe administrativo"]', { label: 'Juan Diego Torres' })
  await p.click('[data-guardar-parametros]'); await p.waitForSelector('text=Parámetros guardados'); await p.waitForSelector('[data-jefe-comision]')
  ok((await p.locator('[data-jefe-comision]').innerText()).includes('120'), 'jefe administrativo: 2 % de $6.000 de utilidad = $120')
  ok((await p.locator('[data-total-comisiones]').innerText()).includes('795'), 'total de comisiones $795')
  await foto(p, 'comisiones')
  await ingresar(p, 'ventas')
  ok(await p.locator('nav a:has-text("Comisiones")').count() === 0, 'ventas no ve Comisiones')

  ok(!errores.length, 'sin errores en la página' + (errores.length ? ': ' + errores.join(' | ') : ''))
  await nav.close()
  console.log('Prueba 061 en pantalla: TODO OK · capturas en ' + SALIDA)
})().catch(e => { console.error(e.message); process.exit(1) })
