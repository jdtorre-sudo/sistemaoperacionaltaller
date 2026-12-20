// Prueba 063 en pantalla: técnico por cada tarea en la receta preventiva, reporte de parados en imagen, proforma sin IVA y roles en Usuarios.
// Antes: reiniciar_bd.sh (con 063) y Vite + simulador.   Uso: node pruebas/prueba_063.cjs   · capturas en $SALIDA
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const fs = require('fs')
const { execSync } = require('child_process')
const SALIDA = process.env.SALIDA || '/tmp/capturas_063'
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
const TAREAS = ['Cambio de aceite de corona', 'Cambio de aceite de motor', 'Cambio de aceite de transmisión']

;(async () => {
  const nav = await chromium.launch(); const errores = []
  const p = await (await nav.newContext({ viewport: { width: 1440, height: 950 }, deviceScaleFactor: 1 })).newPage()
  p.on('pageerror', e => errores.push(e.message))
  // Datos: tres tareas del plan enlazadas a tres trabajos del tempario, y una OT abierta de DP1034 con 48.100 km
  sql(`update planes_mantenimiento_tareas pt set intervencion_id = i.id
         from (select id, row_number() over (order by descripcion) n from planes_mantenimiento_tareas where descripcion in ('${TAREAS.join("','")}')) x
         join (select i.id, row_number() over (order by i.nombre) n from intervenciones i join sistemas s on s.id = i.sistema_id where s.taller = 'mecanica' and i.activo) i on i.n = x.n
        where pt.id = x.id`)
  const ot = sql(`set role authenticated; set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
    select abrir_ot(jsonb_build_object('id_local', gen_random_uuid(), 'vehiculo_id', (select id from vehiculos where codigo = 'DP1034'), 'lectura', 48100, 'motivo_ingreso', 'preventivo')) ->> 'ot_id';`).split('\n').pop()
  const [ta, tb, tc] = sql(`select nombres from tecnicos where activo and especialidad in ('mecanica', 'ambas') order by nombres limit 3`).split('\n')

  await ingresar(p, 'jefe')
  await p.goto(BASE + `#/ot/${ot}?pestana=S`); await p.waitForSelector('[data-boton-receta]')
  await p.click('[data-boton-receta]'); await p.waitForSelector('[data-receta]')
  await p.locator('[data-receta] select').first().selectOption({ label: 'Plan preventivo de plataformas' })
  ok(await p.locator('[data-intervalo]').inputValue() === '48000', 'sugiere el intervalo 48K')
  // Solo las tres tareas de aceite (desde el 066 todas las tareas traen su lista de técnico)
  await p.click('button:has-text("Quitar todas")')
  for (const t of TAREAS) await p.locator(`[data-tarea-receta="${t}"] input`).check()
  ok(await p.locator('[data-tecnico-tarea]').count() === 3, 'cada tarea marcada trae su lista de técnico (3)')
  ok(await p.locator(`[data-tecnico-tarea="${TAREAS[0]}"] option`).first().textContent() === '— Técnico —', 'sin técnico general, la lista pide elegir técnico')
  // Sin ningún técnico no deja cargar
  await p.click('[data-cargar-receta]'); await p.waitForSelector('text=3 trabajo(s) sin técnico')
  ok(true, 'avisa cuántos trabajos quedan sin técnico')
  // Técnico propio para la corona y la transmisión; general para el resto
  await p.locator(`[data-tecnico-tarea="${TAREAS[0]}"]`).selectOption({ label: ta })
  await p.locator(`[data-tecnico-tarea="${TAREAS[2]}"]`).selectOption({ label: tb })
  await p.click('[data-cargar-receta]'); await p.waitForSelector('text=1 trabajo(s) sin técnico')
  ok(true, 'todavía falta el técnico del aceite de motor')
  await p.click(`[data-tecnico-receta="${tc}"]`)
  ok(await p.locator(`[data-tecnico-tarea="${TAREAS[1]}"] option`).first().textContent() === 'Igual que el general', 'con técnico general, las demás dicen “Igual que el general”')
  // Quitar una tarea oculta su lista
  await p.locator(`[data-tarea-receta="${TAREAS[1]}"] input`).uncheck()
  ok(await p.locator(`[data-tecnico-tarea="${TAREAS[1]}"]`).count() === 0, 'al desmarcar una tarea desaparece su lista de técnico')
  await p.locator(`[data-tarea-receta="${TAREAS[1]}"] input`).check()
  await p.locator(`[data-tarea-receta="${TAREAS[0]}"]`).scrollIntoViewIfNeeded(); await foto(p, 'receta_tecnico_por_tarea')
  await p.click('[data-cargar-receta]'); await p.waitForSelector('text=Receta 48K cargada')
  const r = Object.fromEntries(sql(`select w.observacion, string_agg(t.nombres, ',') from ot_trabajos w join ot_trabajo_tecnicos tt on tt.trabajo_id = w.id and not tt.anulado join tecnicos t on t.id = tt.tecnico_id
     where w.orden_trabajo_id = '${ot}' and w.origen = 'preventivo' and not w.anulado group by 1`).split('\n').map(l => { const [o, t] = l.split('|'); return [o.split(': ').pop(), t] }))
  ok(r[TAREAS[0]] === ta, `la corona queda con ${ta}`)
  ok(r[TAREAS[2]] === tb, `la transmisión queda con ${tb}`)
  ok(r[TAREAS[1]] === tc, `el aceite de motor queda con el general (${tc})`)
  await p.waitForTimeout(500); await foto(p, 'ot_con_trabajos')

  // ------------------------------------------------ Tabla de parados + reporte para gerencia (imagen)
  const parar = (cod, tipo, cat, dias, pron, resp, obs, rep) => sql(`set role authenticated; set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
    select guardar_parado(jsonb_build_object('vehiculo_id', (select id from vehiculos where codigo = '${cod}'), 'tipo_id', (select id from parados_tipos where nombre = '${tipo}'), 'categoria', '${cat}',
      'fecha_parada', current_date - ${dias}, 'pronostico_inicial', ${pron === null ? 'null' : `current_date + ${pron}`}, 'pronostico_actual', ${pron === null ? 'null' : `current_date + ${pron}`},
      'responsable', '${resp}', 'observacion', '${obs}', 'repuestos_faltantes', '${rep}')) is not null;`)
  parar('DP176', 'MISCELÁNEA', 'FRENOS', 8, 1, 'BOLÍVAR', 'Revestimiento de zapatas y cambio de tambores traseros, se espera el repuesto del proveedor', 'Zapatas traseras')
  parar('DC003', 'CATASTRÓFICO', 'MOTOR', 20, 4, 'TALLER MECÁNICA', 'Motor desarmado: cambio de cigüeñal y cojinetes', 'Kit de cojinetes')
  parar('DR010', 'TALLER EXTERNO', 'CAJA', 6, null, 'PROVEEDOR CAJAS', 'Caja de cambios en el taller externo', '')
  parar('DP151', 'MISCELÁNEA', 'ELÉCTRICO', 1, 3, 'BOLÍVAR', 'Alternador', '')
  await p.goto(BASE + '#/flota/v/parados'); await p.waitForSelector('[data-parados]')
  ok(await p.locator('[data-resumen-tipos] button').count() === 3, 'resumen de paradas por tipo de daño (3 tipos)')
  ok((await p.locator('[data-parado]').first().getAttribute('data-parado')) === 'DC003', 'la tabla sale ordenada por atraso: primero DC003 (5 días de atraso)')
  await p.locator('[data-resumen-tipos] button:has-text("MISCELÁNEA")').click(); await p.waitForTimeout(200)
  ok(await p.locator('[data-parado]').count() === 2, 'tocar un tipo filtra la tabla')
  await p.locator('[data-resumen-tipos] button:has-text("MISCELÁNEA")').click(); await p.waitForTimeout(200)
  await foto(p, 'tabla_parados')
  await p.click('[data-reporte-gerencia]'); await p.waitForSelector('img[data-reporte-parados]')
  const tam = await p.locator('img[data-reporte-parados]').evaluate(i => [i.naturalWidth, i.naturalHeight])
  ok(tam[0] === 3000 && tam[1] > 1500, `se genera la imagen del reporte (${tam[0]}×${tam[1]} px)`)
  const [desc] = await Promise.all([p.waitForEvent('download'), p.click('[data-descargar-reporte]')])
  const ruta = `${SALIDA}/reporte_parados_descargado.png`; await desc.saveAs(ruta)
  ok(desc.suggestedFilename().startsWith('parados_') && fs.statSync(ruta).size > 50000, 'Descargar imagen baja el PNG ' + desc.suggestedFilename())
  await foto(p, 'reporte_parados_vista')
  await p.click('[role="dialog"] button:has-text("Cerrar")')

  // ------------------------------------------------ Ventas: proforma sin IVA
  sql(`insert into articulos (id, codigo, nombre, tipo) values ('aaaaaaaa-6363-0000-0000-000000000002', 'BOOST632', 'BOOSTER FRENO', 'CONTABLE');
    insert into articulos_costos (articulo_id, costo) values ('aaaaaaaa-6363-0000-0000-000000000002', 180);
    insert into clientes (id, nombre, tipo) values ('cccccccc-6363-0000-0000-000000000002', 'Cliente Exento', 'empresa');`)
  const num = sql(`set role authenticated; set request.jwt.claim.sub = '99999999-9999-9999-9999-999999999999';
    select guardar_cotizacion_venta(jsonb_build_object('cliente_id', 'cccccccc-6363-0000-0000-000000000002', 'vehiculo_texto', 'Camión', 'lineas',
      jsonb_build_array(jsonb_build_object('tipo','articulo','articulo_id','aaaaaaaa-6363-0000-0000-000000000002','cantidad',1)))) ->> 'numero';`).split('\n').pop()
  await ingresar(p, 'ventas'); await p.goto(BASE + '#/ventas'); await p.click(`[data-cotizacion="${num}"]`); await p.waitForSelector('[data-cambiar-iva]')
  p.once('dialog', d => d.accept('Cliente exento de IVA'))
  await p.click('[data-cambiar-iva]'); await p.waitForSelector('[data-pildora-sin-iva]')
  const q = sql(`select sin_iva, iva, total = subtotal from ventas_cotizaciones where numero = '${num}'`)
  ok(q === 't|0.00|t', 'Quitar IVA: la proforma queda sin IVA y el total = subtotal')
  ok(await p.locator('[data-ediciones] >> text=Sin IVA: Cliente exento de IVA').count() === 1, 'queda en el historial de cambios con el motivo')
  await foto(p, 'proforma_sin_iva')
  // En el editor sale marcado y se puede volver a poner
  await p.click('[role="dialog"] button:has-text("Editar")'); await p.waitForSelector('[data-sin-iva]')
  ok(await p.locator('[aria-label="Proforma sin IVA"]').isChecked(), 'al editar, la casilla “Proforma sin IVA” sale marcada')
  await p.locator('[aria-label="Proforma sin IVA"]').uncheck()
  await p.fill('[aria-label="Motivo del IVA"]', '')
  await p.click('[role="dialog"] button:has-text("Guardar")'); await p.waitForSelector('text=Escriba por qué se vuelve a poner el IVA')
  ok(true, 'pide el motivo para volver a poner el IVA')
  await p.fill('[aria-label="Motivo del IVA"]', 'El cliente sí paga IVA')
  await p.click('[role="dialog"] button:has-text("Guardar")'); await p.waitForSelector('text=Cotización guardada')
  ok(sql(`select sin_iva, iva > 0 from ventas_cotizaciones where numero = '${num}'`) === 'f|t', 'desde el editor vuelve a tener IVA')

  // ------------------------------------------------ Usuarios: los roles nuevos aparecen aunque nadie los tenga
  sql(`update usuarios set rol = 'supervisor' where rol in ('operador_montacargas', 'supervisor_montacargas')`)
  await ingresar(p, 'admin'); await p.goto(BASE + '#/maestros/usuarios'); await p.waitForSelector('[aria-label="Filtrar por rol"]')
  const ops = await p.locator('[aria-label="Filtrar por rol"] option').allTextContents()
  ok(ops.some(o => o.startsWith('Operador de montacargas (0)')) && ops.some(o => o.startsWith('Supervisor de montacarguistas (0)')), 'el filtro de roles muestra Operador de montacargas y Supervisor de montacarguistas aunque tengan 0 usuarios')
  await p.click('button:has-text("Nuevo usuario")')
  const roles = await p.locator('[role="dialog"] select').first().locator('option').allTextContents()
  ok(roles.includes('Operador de montacargas') && roles.includes('Supervisor de montacarguistas'), 'al crear un usuario se pueden elegir los dos roles de montacargas')
  ok(!errores.length, 'sin errores en la página ' + errores.join(' | '))
  await nav.close(); console.log('Prueba 063 en pantalla: TODO OK')
})().catch(e => { console.error(e); process.exit(1) })
