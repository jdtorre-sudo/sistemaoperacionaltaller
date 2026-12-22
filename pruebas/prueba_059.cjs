// Prueba 059 en pantalla: fotos en el acta, alertas de actas, coordinador de flota, OT de carros rentados y recetas preventivas.
// Antes: reiniciar_bd.sh (con 059).   Uso: node pruebas/prueba_059.cjs   · capturas en $SALIDA
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const fs = require('fs')
const XLSX = require('xlsx')
const { execSync } = require('child_process')
const SALIDA = process.env.SALIDA || '/tmp/capturas_059'
fs.mkdirSync(SALIDA, { recursive: true })
const BASE = 'http://localhost:5173/'
let n = 0
const foto = async (p, nombre) => { n++; await p.screenshot({ path: `${SALIDA}/${String(n).padStart(2, '0')}_${nombre}.png`, fullPage: true }) }
const ok = (c, t) => { if (!c) throw new Error('FALLÓ: ' + t); console.log('✓ ' + t) }
const sql = q => execSync('psql -h /tmp/pgtest -p 55432 -U postgres -d taller -Atq', { input: q }).toString().trim()
async function ingresar(p, usuario) {
  await p.evaluate(() => { localStorage.clear(); sessionStorage.clear() }).catch(() => undefined)
  await p.goto(BASE + '#/'); await p.reload(); await p.waitForSelector('#usuario')
  await p.fill('#usuario', usuario); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })
}
async function firmar(p, canvas) {
  await canvas.scrollIntoViewIfNeeded(); const b = await canvas.boundingBox(); await p.mouse.move(b.x + 20, b.y + 30); await p.mouse.down()
  for (let i = 1; i < 12; i++) await p.mouse.move(b.x + 20 + i * 15, b.y + 30 + (i % 2 ? 25 : -5))
  await p.mouse.up()
}
const siguiente = p => p.click('button:has-text("Siguiente")')

;(async () => {
  const nav = await chromium.launch(); const errores = []
  const p = await (await nav.newContext({ viewport: { width: 1440, height: 950 }, deviceScaleFactor: 1 })).newPage()
  p.on('pageerror', e => errores.push(String(e))); p.on('dialog', d => d.accept())
  await p.goto(BASE)
  const imagen = { name: 'foto.png', mimeType: 'image/png', buffer: await p.screenshot() }

  // ------------------------------------------------ Controlista: acta de entrega con fotos
  await ingresar(p, 'control')
  await p.goto(BASE + '#/actas/nueva/entrega'); await p.waitForSelector('#buscar-vehiculo')
  await p.fill('#buscar-vehiculo', 'DP151'); await p.click('button:has-text("DP151")')
  await p.fill('input[aria-label="Chofer que recibe la unidad"]', 'chavez'); await p.click('[data-chofer-opcion]:has-text("Chávez León")')
  await p.fill('input[aria-label="Kilometraje"]', '360000'); await p.click('button:has-text("3/4")'); await p.click('button:has-text("Contratación")'); await siguiente(p)
  await p.click('button:has-text("Marcar todo OK")'); await siguiente(p)
  await p.waitForSelector('[data-llantas]'); await p.click('button:has-text("Las demás OK")')
  await p.setInputFiles('input[aria-label="Fotos de las llantas"]', [imagen, { ...imagen, name: 'foto2.png' }])
  await p.waitForFunction(() => document.querySelectorAll('[data-fotos-acta="llantas"] img').length === 2)
  ok(true, 'el controlista toma 2 fotos de las llantas dentro del acta')
  await siguiente(p); await p.waitForSelector('svg[aria-label^="Vista"]')
  await p.setInputFiles('input[aria-label="Fotos de daños y de la unidad"]', imagen)
  await p.waitForFunction(() => document.querySelectorAll('[data-fotos-acta="unidad"] img').length === 1)
  await p.click('[data-fotos-acta="unidad"] button[aria-label="Quitar foto"]')
  ok(await p.locator('[data-fotos-acta="unidad"] img').count() === 0, 'una foto se puede quitar antes de guardar')
  await p.setInputFiles('input[aria-label="Fotos de daños y de la unidad"]', imagen)
  await p.waitForFunction(() => document.querySelectorAll('[data-fotos-acta="unidad"] img').length === 1)
  await foto(p, 'acta_fotos'); await siguiente(p)
  ok(await p.locator('text=3 fotos').count() > 0, 'el resumen dice cuántas fotos lleva el acta')
  const lienzos = p.locator('canvas'); await firmar(p, lienzos.nth(0)); await firmar(p, lienzos.nth(1))
  await p.click('button:has-text("Firmar y guardar el acta")'); await p.waitForSelector('text=AE-2026-00001')
  await p.waitForFunction(() => !document.body.innerText.includes('foto(s) por subir'), null, { timeout: 15000 }).catch(() => undefined)
  await p.waitForTimeout(1500)
  ok(sql("select count(*) from archivos where tabla_origen = 'actas_entrega' and tipo = 'foto'") === '3', 'al guardar el acta se suben las 3 fotos')
  ok(sql("select string_agg(categoria, ',' order by categoria) from archivos where tabla_origen = 'actas_entrega'") === 'llantas,llantas,unidad', 'quedan con su categoría (llantas / unidad)')
  await p.click('a:has-text("Ver el acta, PDF y enviar al chofer")'); await p.waitForSelector('[data-novedades-acta], text=Fotos', { timeout: 10000 }).catch(() => undefined)
  await p.waitForSelector('img[src*="blob:"], img[src*="archivos"], img[src*="data:"], img[alt]', { timeout: 10000 }).catch(() => undefined)
  await foto(p, 'ficha_con_fotos')

  // ------------------------------------------------ Alertas: cambio de chofer sin acta
  sql(`update vehiculos set conductor_asignado_id = (select id from conductores where cedula = '0923456789') where codigo = 'DP151';
       update vehiculos set conductor_cambio_en = now() - interval '2 days' where codigo = 'DP151';`)
  await p.goto(BASE + '#/actas/alertas'); await p.waitForSelector('[data-alertas-actas]')
  await p.click('[data-revisar-alertas]'); await p.waitForSelector('[data-grupo-alerta="cambio_chofer"] [data-alerta="DP151"]')
  ok(true, 'Revisar ahora: DP151 aparece en “Cambio de chofer sin acta de entrega”')
  ok(await p.locator('[data-unidad-acta="DP151"] >> text=AE-2026-00001').count() === 1, 'la tabla muestra la última acta de cada unidad')
  ok(sql("select count(*) from notificaciones n join usuarios u on u.id = n.usuario_id where u.correo = 'jefe@taller.local' and n.enlace = '/actas/alertas' and n.titulo like 'Cambio de chofer%'") === '1', 'al supervisor le llega el aviso en la campanita (a quien revisó no se le avisa de lo que ya está viendo)')
  await foto(p, 'alertas_actas')
  await p.click('[data-alerta="DP151"] a:has-text("Hacer acta de entrega")')
  await p.waitForSelector('[data-chofer-elegido]')
  ok(await p.locator('[data-chofer-elegido] >> text=Mendoza Ruiz').count() === 1 && /DP151/.test(await p.locator('#buscar-vehiculo').inputValue().catch(() => '') || await p.locator('text=DP151').first().innerText()), 'el botón abre el acta con la unidad y el chofer nuevo ya elegidos')

  // ------------------------------------------------ Maestro: planes preventivos (recetas)
  await ingresar(p, 'admin')
  await p.goto(BASE + '#/maestros/planes'); await p.waitForSelector('[data-planes-preventivos] table')
  ok(await p.locator('[data-tarea-plan]').count() === 48, 'Maestros → Planes preventivos muestra las 48 tareas del Excel')
  const fila = p.locator('[data-tarea-plan="Cambio de aceite de motor"]')
  ok(await p.locator('[data-enlazadas]').innerText() === '48', 'desde el 066 cada tarea ya tiene su propio trabajo (48 enlazadas)')
  const actual = await fila.locator('select').inputValue()
  const opcion = await fila.locator(`option:not([value=""]):not([value="${actual}"])`).first().getAttribute('value')
  await fila.locator('select').selectOption(opcion); await p.waitForSelector('text=Tarea enlazada')
  ok(sql("select intervencion_id from planes_mantenimiento_tareas where descripcion = 'Cambio de aceite de motor'") === opcion, 'el maestro puede cambiar el trabajo con que se enlaza la tarea')
  await foto(p, 'planes_preventivos')
  // Importar otro plan desde Excel (mismo formato)
  const libro = XLSX.utils.book_new()
  XLSX.utils.book_append_sheet(libro, XLSX.utils.aoa_to_sheet([['PLAN DE PRUEBA'], ['Categoría', 'Descripción', '5K', '10K'], ['MOTOR', 'Cambio de aceite', 'C', 'C'], ['', 'Revisión de frenos', 'I', 'A']]), 'Plan')
  const ruta = SALIDA + '/plan_prueba.xlsx'; XLSX.writeFile(libro, ruta)
  await p.setInputFiles('[data-importar-plan]', ruta); await p.waitForSelector('text=Importar plan preventivo')
  await p.fill('input.campo-texto >> nth=-1', 'Plan livianos'); await p.click('[data-guardar-plan]'); await p.waitForSelector('text=Plan guardado')
  ok(sql("select intervalo_km::int || '|' || ciclo_km::int || '|' || (select count(*) from planes_mantenimiento_tareas t where t.plan_id = p.id) from planes_mantenimiento p where nombre = 'Plan livianos'") === '5000|10000|2', 'importa un plan desde Excel (2 tareas, cada 5.000 km)')

  // ------------------------------------------------ Supervisor: OT de un carro rentado + receta preventiva
  const otR = sql(`set role authenticated; set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
    select abrir_ot(jsonb_build_object('id_local', gen_random_uuid(), 'vehiculo_id', (select id from vehiculos where codigo = 'DP1034'), 'lectura', 48100, 'motivo_ingreso', 'preventivo')) ->> 'ot_id';
    select abrir_ot(jsonb_build_object('id_local', gen_random_uuid(), 'vehiculo_id', (select id from vehiculos where codigo = 'DC001'), 'lectura', 999999, 'motivo_ingreso', 'correctivo')) ->> 'ot_id';`).split('\n').slice(-2)[0]
  await ingresar(p, 'jefe')
  await p.goto(BASE + '#/ot'); await p.waitForSelector('[data-ot-tarjeta]')
  const tarj = p.locator('[data-ot-tarjeta]', { hasText: 'DP1034' }).first()
  ok(await tarj.locator('[data-rentado]').count() === 1 && /violet/.test(await tarj.getAttribute('class')), 'la OT del carro rentado sale en color violeta con la etiqueta RENTADO')
  const propias = p.locator('[data-ot-tarjeta]:not(:has([data-rentado]))')
  ok(await propias.count() > 0 && !/violet/.test(await propias.first().getAttribute('class')), 'la OT del carro propio queda con su color normal')
  await foto(p, 'ot_rentado')
  await p.click('[data-filtro-propiedad="rentado"]'); await p.waitForTimeout(300)
  ok(await p.locator('[data-ot-tarjeta]').count() === 1 && await p.locator('[data-ot-tarjeta] [data-rentado]').count() === 1, 'filtro “Rentados”: solo queda la OT del carro rentado')
  await p.click('[data-filtro-propiedad="propio"]'); await p.waitForTimeout(300)
  ok(await p.locator('[data-ot-tarjeta]').count() > 0 && await p.locator('[data-ot-tarjeta] [data-rentado]').count() === 0, 'filtro “Flota propia”: no sale ningún rentado')
  await p.click('[data-filtro-propiedad="todas"]'); await p.waitForTimeout(300)
  ok(await p.locator('[data-ot-tarjeta] [data-rentado]').count() === 1 && await p.locator('[data-ot-tarjeta]').count() > 1, 'filtro “Todas”: vuelven todas')
  await p.goto(BASE + '#/ambiente/mecanica'); await p.waitForSelector('[data-leyenda-propiedad]')
  await p.click('[data-filtro-propiedad="rentado"]'); await p.waitForTimeout(300)
  ok(await p.locator('button:has-text("DP1034")').count() === 1 && await p.locator('button:has-text("DC001")').count() === 0, 'en el ambiente también filtra los rentados')
  // Intervalos en la cápsula Lubricación / preventivo
  await p.click('button:has-text("DP1034")'); await p.waitForSelector('[data-capsula="Lubricación / preventivo"]')
  const caps = p.locator('[data-capsula="Lubricación / preventivo"]')
  await caps.locator('button:has-text("Inspeccionar")').click(); await caps.locator('[data-intervalos-receta]').waitFor()
  ok(await caps.locator('[data-intervalo-boton]').count() === 22 && await caps.locator('[data-intervalo-boton="120K"]').count() === 1, 'la cápsula Lubricación / preventivo muestra los intervalos de cada plan (20 de plataformas, 6K a 120K, + 2 del plan de prueba)')
  ok(/industrial-blue/.test(await caps.locator('[data-intervalo-boton="48K"]').getAttribute('class')), 'resalta el sugerido por el km (48K)')
  await foto(p, 'capsula_intervalos')
  await caps.locator('[data-intervalo-boton="12K"]').click(); await p.waitForSelector('[data-receta]')
  ok(await p.locator('[data-intervalo]').inputValue() === '12000', 'al tocar 12K se abren las tareas de ese intervalo')
  await p.click('[role="dialog"] button:has-text("Cancelar")')
  await p.goto(BASE + `#/ot/${otR}?pestana=S`); await p.waitForSelector('[data-boton-receta]')
  await p.click('[data-boton-receta]'); await p.waitForSelector('[data-receta]')
  await p.locator('[data-receta] select').first().selectOption({ label: 'Plan preventivo de plataformas' })
  ok(await p.locator('[data-intervalo]').inputValue() === '48000', 'con 48.100 km sugiere el intervalo 48K')
  const esperadas = Number(sql("select count(*) from planes_mantenimiento_tareas t join planes_mantenimiento p on p.id = t.plan_id where p.nombre = 'Plan preventivo de plataformas' and t.activo and t.acciones ? '48000' and t.acciones->>'48000' <> 'RCS'"))
  ok(await p.locator('[data-tarea-receta] input:checked').count() === esperadas, `vienen marcadas ${esperadas} tareas (las “RCS” quedan sin marcar)`)
  await p.click('[data-tecnico-receta="Pedro Zambrano"]'); await foto(p, 'receta_preventiva')
  await p.click('[data-cargar-receta]'); await p.waitForSelector('text=Receta 48K cargada')
  ok(sql(`select count(*) from ot_trabajos where orden_trabajo_id = '${otR}' and origen = 'preventivo' and not anulado`) === String(esperadas), 'todas las tareas entran como trabajos preventivos (066)')
  ok(sql(`select count(*) from ot_hallazgos where orden_trabajo_id = '${otR}' and descripcion like 'Preventivo 48K%'`) === '0', 'ya no quedan hallazgos')
  await p.waitForTimeout(800); await foto(p, 'ot_con_receta')

  // ------------------------------------------------ Coordinador de flota: solo mira
  await ingresar(p, 'coordinador')
  for (const m of ['Actas', 'Órdenes de trabajo', 'Atención del día']) ok(await p.locator(`nav a:has-text("${m}")`).count() > 0, `el coordinador ve “${m}” en el menú`)
  ok(await p.locator('nav a:has-text("Maestros")').count() === 0 && await p.locator('nav a:has-text("Bodega")').count() === 0, 'no ve Maestros ni Bodega')
  await p.goto(BASE + '#/actas/historial'); await p.waitForSelector('text=Actas de entrega y recepción'); await p.waitForSelector('[data-acta="AE-2026-00001"]')
  ok(await p.locator('a:has-text("Entregar unidad")').count() === 0, 've las actas realizadas pero no puede hacer actas')
  await p.click('[data-acta="AE-2026-00001"]'); await p.waitForSelector('text=AE-2026-00001')
  ok(await p.locator('[data-enviar-chofer]').count() === 0, 'en la ficha del acta no le sale “Enviar al chofer”')
  await p.goto(BASE + '#/actas/alertas'); await p.waitForSelector('[data-alertas-actas]')
  ok(await p.locator('a:has-text("Hacer acta de")').count() === 0, 've las alertas sin botones para hacer actas')
  await p.goto(BASE + `#/ot/${otR}?pestana=S`); await p.waitForSelector('[data-hallazgos]', { state: 'attached' })
  ok(await p.locator('[data-boton-receta]').count() === 0, 've la OT pero no puede cargar recetas ni modificarla')
  await p.goto(BASE + '#/tablero-dia'); await p.waitForTimeout(2000)
  ok(await p.locator('text=DP1034').count() > 0, 've el tablero de atención del día'); await foto(p, 'coordinador_tablero')

  await ingresar(p, 'bodega')
  await p.goto(BASE + '#/bodega'); await p.waitForSelector('[data-ot]')
  const nBod = await p.locator('[data-ot]').count()
  await p.click('[data-filtro-propiedad="rentado"]'); await p.waitForTimeout(300)
  ok(await p.locator('[data-ot]').count() === 1 && nBod > 1, 'en bodega también filtra los rentados')
  ok(!errores.length, 'sin errores en la página' + (errores.length ? ': ' + errores.join(' | ') : ''))
  await nav.close()
  console.log('Prueba 059 en pantalla: TODO OK · capturas en ' + SALIDA)
})().catch(e => { console.error(e.message); process.exit(1) })
