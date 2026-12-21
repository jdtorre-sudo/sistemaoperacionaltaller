// Prueba 077 en pantalla: la OT como ventana con pestañas (estilo Innova) y "Agregar trabajo" desde la misma OT.
// Antes: reiniciar_bd.sh y Vite + simulador.   Uso: node pruebas/prueba_077.cjs   · capturas en $SALIDA
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const fs = require('fs')
const { execSync } = require('child_process')
const SALIDA = process.env.SALIDA || '/tmp/capturas_077'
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

;(async () => {
  const nav = await chromium.launch(); const errores = []
  const p = await (await nav.newContext({ viewport: { width: 1440, height: 950 }, deviceScaleFactor: 1 })).newPage()
  p.on('pageerror', e => errores.push(e.message))
  // Una OT de DP176 con dos líneas del chofer (una de mecánica y una de soldadura) y combustible 1/2
  const ot = sql(`set role authenticated; set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
    select abrir_ot(jsonb_build_object('id_local', gen_random_uuid(), 'vehiculo_id', (select id from vehiculos where codigo = 'DP176'), 'lectura', 99000, 'combustible', '1/2',
      'motivo_ingreso', 'correctivo', 'solicitudes', jsonb_build_array(jsonb_build_object('descripcion', 'Bomba de agua gotea', 'taller_sugerido', 'mecanica'),
                                                                        jsonb_build_object('descripcion', 'Compuerta no cierra', 'taller_sugerido', 'soldadura')))) ->> 'ot_id';`).split('\n').pop()

  await ingresar(p, 'jefe')
  await p.goto(BASE + `#/ot/${ot}`); await p.waitForSelector('[data-ventana-ot]')
  ok(await p.locator('[data-cabecera-ot] >> text=Número orden').count() === 1 && await p.locator('[data-cabecera-ot] >> text=Kilometraje').count() === 1, 'cabecera con los datos de la OT (como el Innova)')
  ok(await p.locator('[data-combustible] span.bg-emerald-500').count() === 2, 'indicador de combustible en 1/2')
  ok(await p.locator('[data-tab]').count() >= 10 && await p.locator('details[data-segmento]').count() === 0, 'la OT va en pestañas, no en bloques uno debajo de otro')
  await foto(p, 'ot_datos')

  // Solicitudes: "Asignar trabajo" abre la ventana sin ir al ambiente
  await p.click('[data-tab="S"]'); await p.waitForSelector('[data-segmento="S"]'); await p.waitForSelector('[data-chofer]')
  await p.click('[data-atender="1"]'); await p.waitForSelector('[data-modal-agregar-trabajo]')
  ok(await dlg(p).locator('text=Bomba de agua gotea').count() === 1, 'la ventana dice para qué línea del chofer es')
  ok(await dlg(p).locator('[data-taller-trabajo="mecanica"].bg-industrial-navy').count() === 1, 'toma el taller sugerido (mecánica)')
  await dlg(p).locator('[aria-label="Buscar trabajo en el tempario"]').fill('bomba agua')
  await dlg(p).locator('[data-resultados-trabajo] button').filter({ hasText: 'MONTAJE DE BOMBA DE AGUA' }).first().click()
  await dlg(p).locator('button:has-text("M02")').click()
  await foto(p, 'agregar_trabajo')
  await dlg(p).locator('[data-guardar-trabajo]').click(); await p.waitForSelector('text=Trabajo agregado')
  await p.waitForSelector('[data-grilla-mano-obra] td:has-text("MONTAJE DE BOMBA DE AGUA")')
  ok(p.url().includes('pestana=MO'), 'después de agregar se ve la pestaña Mano de obra')
  ok(sql(`select estado from ot_solicitudes where orden_trabajo_id = '${ot}' and numero_linea = 1`) === 'atendida', 'la línea 1 del chofer quedó atendida')

  // Mano de obra: nueva línea de soldadura navegando sistema → elemento → trabajo
  await p.click('[data-agregar-trabajo]'); await p.waitForSelector('[data-modal-agregar-trabajo]')
  await dlg(p).locator('[data-taller-trabajo="soldadura"]').click()
  await dlg(p).locator('[data-sistemas-trabajo] button:has-text("Compuertas")').click()
  await dlg(p).locator('button:has-text("Bisagras")').click()
  await dlg(p).locator('button:has-text("Resoldar")').first().click()
  await dlg(p).locator('button:has-text("S01")').click()
  await dlg(p).locator('[data-guardar-trabajo]').click(); await p.waitForSelector('text=Trabajo agregado >> nth=-1')
  await p.waitForSelector('[data-grilla-mano-obra] td:has-text("Resoldar")')
  ok(await p.locator('[data-grilla-mano-obra] td:text-is("Soldadura")').count() === 1 && await p.locator('[data-grilla-mano-obra] td:text-is("Mecánica")').count() === 1, 'una sola grilla con mecánica y soldadura')
  ok(sql(`select count(*) from ot_trabajos t join ot_trabajo_tecnicos x on x.trabajo_id = t.id where t.orden_trabajo_id = '${ot}'`) === '2', 'cada trabajo quedó con su técnico')
  await p.fill(`[aria-label="Veces de tiempo 1"]`, '1'); await p.press(`[aria-label="Veces de tiempo 1"]`, 'Enter'); await p.waitForFunction(() => /= /.test(document.querySelector('[data-veces="1"]')?.textContent || ''))
  ok(true, 'el tiempo se registra en la misma grilla')
  await foto(p, 'mano_de_obra')

  // El maestro ve los totales en la cabecera
  await ingresar(p, 'admin'); await p.goto(BASE + `#/ot/${ot}`); await p.waitForSelector('[data-totales-ot]')
  ok(await p.locator('[data-totales-ot] >> text=Mano de obra').count() === 1, 'el maestro ve el recuadro de totales')
  await p.click('[data-tab="✓"]'); await p.waitForSelector('[data-segmento="✓"]')
  await foto(p, 'cierre')
  ok(!errores.length, 'sin errores en la página ' + errores.join(' | '))
  await nav.close()
})().catch(e => { console.error(e); process.exit(1) })
