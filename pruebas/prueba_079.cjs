// Prueba 079 en pantalla: tablero de camiones de colores de la cuadrilla y regla de los 4 días sin chofer.
// Antes: reiniciar_bd.sh y Vite + simulador.   Uso: node pruebas/prueba_079.cjs   · capturas en $SALIDA
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const fs = require('fs')
const { execSync } = require('child_process')
const SALIDA = process.env.SALIDA || '/tmp/capturas_079'
fs.mkdirSync(SALIDA, { recursive: true })
const BASE = 'http://localhost:5173/'
let n = 0
const foto = async (p, nombre) => { n++; await p.screenshot({ path: `${SALIDA}/${String(n).padStart(2, '0')}_${nombre}.png`, fullPage: true }) }
const ok = (c, t) => { if (!c) throw new Error('FALLÓ: ' + t); console.log('✓ ' + t) }
const sql = q => execSync('psql -h /tmp/pgtest -p 55432 -U postgres -d taller -Atq', { input: q }).toString().trim()
const dlg = p => p.locator('[role=dialog]').last()
async function ingresar(p, usuario) {
  await p.evaluate(() => { localStorage.clear(); sessionStorage.clear() }).catch(() => undefined)
  await p.goto(BASE + '#/'); await p.reload(); await p.waitForSelector('#usuario')
  await p.fill('#usuario', usuario); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })
}
const color = (p, c) => p.locator(`[data-camion="${c}"]`).getAttribute('data-color')

;(async () => {
  // Unidades inventadas: K1 revisada hace 6 días (entra a parados al abrir el tablero), K2 revisada hace 1 día (blanca), K3 nunca revisada (naranja)
  sql(`insert into vehiculos (id, codigo, placa, tipo_vehiculo_id, propiedad)
         select ('eeeeeeee-7979-0000-0000-00000000010' || n)::uuid, 'K79' || n, 'TST-K79' || n, (select id from tipos_vehiculo where coalesce(diagrama, '') <> 'montacargas' limit 1), 'propio' from generate_series(1, 3) n;
       update vehiculos set conductor_cambio_en = now() - interval '60 days' where codigo like 'K79%';
       insert into cuadrilla_revisiones (vehiculo_id, fecha_hora, resultado) values
         ('eeeeeeee-7979-0000-0000-000000000101', now() - interval '6 days', 'lista'), ('eeeeeeee-7979-0000-0000-000000000102', now() - interval '1 day', 'lista');`)
  const nav = await chromium.launch(); const errores = []
  const p = await (await nav.newContext({ viewport: { width: 1440, height: 950 }, deviceScaleFactor: 1 })).newPage()
  p.on('pageerror', e => errores.push(e.message))

  await ingresar(p, 'jefe')
  await p.goto(BASE + '#/flota/v/cuadrilla'); await p.waitForSelector('[data-tablero-camiones]'); await p.waitForSelector('[data-camion="K791"]')
  ok(await color(p, 'K791') === 'rojo', 'K791: revisada hace 6 días y sin chofer → entró sola a parados (rojo)')
  ok(await color(p, 'K792') === 'blanco', 'K792: revisada ayer y sin chofer → blanco')
  ok(await color(p, 'K793') === 'naranja', 'K793: nunca revisada → naranja')
  ok(sql(`select p.origen || '/' || t.nombre from parados p join parados_tipos t on t.id = p.tipo_id join vehiculos v on v.id = p.vehiculo_id where v.codigo = 'K791' and p.estado = 'parado'`) === 'sin_chofer/MISCELÁNEA', 'el parado es MISCELÁNEA con origen sin chofer')
  ok(await p.locator('[data-grupo="naranja"]').count() === 1 && await p.locator('[data-grupo="verde"]').count() === 1, 'camiones agrupados por color')
  await foto(p, 'tablero')

  // Tocar el contador filtra
  await p.click('[data-color-filtro="naranja"]')
  ok(await p.locator('[data-grupo]').count() === 1 && await p.locator('[data-camion="K791"]').count() === 0, 'tocar «Por revisar» deja solo los naranjas')
  await p.click('[data-color-filtro=""]')
  // Buscar por número
  await p.fill('input[aria-label="Buscar unidad por número o placa"]', 'K79')
  ok(await p.locator('[data-camion]').count() === 3, 'buscar por número')

  // Armar recorrido con las por revisar (incluye la parada por falta de chofer)
  ok((await p.locator('[data-armar-naranjas]').innerText()).includes('por revisar'), 'botón para armar el recorrido con las por revisar')

  // Tocar el camión rojo: explica qué hacer y deja revisar; la revisión «lista» lo saca solo de parados
  await p.click('[data-camion="K791"]'); await p.waitForSelector('[data-ficha-camion="K791"]')
  ok((await dlg(p).locator('[data-consejo]').innerText()).includes('sale sola de parados'), 'la ficha explica qué hacer con la parada sin chofer')
  await foto(p, 'ficha_rojo')
  await dlg(p).locator('[data-revisar-ahora]').click()
  await dlg(p).locator('button:has-text("Marcar todo OK")').click()
  await dlg(p).locator('button:has-text("Siguiente")').click(); await dlg(p).locator('button:has-text("Las demás OK")').click()
  await dlg(p).locator('button:has-text("Siguiente")').click(); await dlg(p).locator('button:has-text("Siguiente")').click()
  await dlg(p).locator('button:has-text("Lista para asignación")').click(); await dlg(p).locator('button:has-text("Guardar revisión")').click()
  await p.waitForSelector('text=lista para asignación')
  await p.waitForFunction(() => document.querySelector('[data-camion="K791"]')?.getAttribute('data-color') === 'blanco')
  ok(sql(`select estado from vehiculos where codigo = 'K791'`) === 'disponible', 'revisada otra vez: sale sola de parados y queda blanca')

  // La blanca dice hasta cuándo puede esperar chofer
  await p.click('[data-camion="K792"]'); await p.waitForSelector('[data-ficha-camion="K792"]')
  ok(/pasa sola a parados/.test(await dlg(p).locator('[data-consejo]').innerText()), 'la blanca avisa cuándo pasa a parados')
  await dlg(p).locator('button[aria-label="Cerrar"]').first().click().catch(async () => { await p.keyboard.press('Escape') })

  // 080: el supervisor saca del tablero una unidad que no es de la empresa y la vuelve a poner
  await p.click('[data-camion="K793"]'); await p.waitForSelector('[data-ficha-camion="K793"]')
  await dlg(p).locator('[data-sacar-tablero]').click(); await dlg(p).locator('input[aria-label="Motivo para sacarla del tablero"]').fill('Es de un contratista')
  await dlg(p).locator('[data-confirmar-sacar]').click()
  await p.waitForSelector('[data-camion="K793"]', { state: 'detached' })
  await p.click('[data-ver-fuera]'); await p.waitForSelector('[data-fuera="K793"]')
  ok((await p.locator('[data-fuera="K793"]').innerText()).includes('contratista'), 'K793 sale del tablero y queda en la lista de las que no son de la empresa')
  await foto(p, 'fuera_del_tablero')
  await p.locator('[data-fuera="K793"] button:has-text("Volver a poner")').click(); await p.waitForSelector('[data-camion="K793"]')
  ok(await color(p, 'K793') === 'naranja', 'se vuelve a poner y sale naranja')

  // En el celular: camiones grandes y sin desplazamiento horizontal
  const m = await (await nav.newContext({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 1, isMobile: true, hasTouch: true })).newPage()
  m.on('pageerror', e => errores.push(e.message))
  await ingresar(m, 'control'); await m.goto(BASE + '#/flota/v/cuadrilla'); await m.waitForSelector('[data-camion="K793"]')
  const ancho = await m.evaluate(() => document.documentElement.scrollWidth)
  const caja = await m.locator('[data-camion="K793"]').boundingBox()
  ok(ancho <= 390 && caja.width >= 60, `celular: sin desplazamiento lateral (${ancho}px) y camión de ${Math.round(caja.width)}px`)
  ok(await m.locator('[data-armar-naranjas]').count() === 0, 'el controlista no arma recorridos (lo hace el supervisor)')
  await m.click('[data-camion="K793"]'); await m.waitForSelector('[data-ficha-camion="K793"]')
  ok(await m.locator('[data-sacar-tablero]').count() === 0, 'el controlista no saca unidades del tablero')
  await foto(m, 'celular')

  ok(!errores.length, 'sin errores en la página' + (errores.length ? ': ' + errores.join(' | ') : ''))
  await nav.close()
  console.log('OK prueba 079 en pantalla')
})().catch(e => { console.error(e); process.exit(1) })
