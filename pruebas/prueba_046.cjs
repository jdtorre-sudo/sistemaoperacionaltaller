// Prueba del 046 en el navegador: elegir una cotización a la que le faltan precios (pendiente / rechazar).
// Antes: reiniciar_bd.sh y preparar_046.sql.   Uso: node pruebas/prueba_046.cjs   · capturas en $SALIDA
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const fs = require('fs')
const { execSync } = require('child_process')
const SALIDA = process.env.SALIDA || '/tmp/capturas_046'
fs.mkdirSync(SALIDA, { recursive: true })
const BASE = 'http://localhost:5173/'
let n = 0
const foto = async (p, nombre) => { n++; await p.screenshot({ path: `${SALIDA}/${String(n).padStart(2, '0')}_${nombre}.png`, fullPage: true }) }
const ok = (cond, texto) => { if (!cond) throw new Error('FALLÓ: ' + texto); console.log('✓ ' + texto) }
const sql = q => execSync(`psql -h /tmp/pgtest -p 55432 -U postgres -d taller -tAq -c "${q}"`).toString().trim()
async function ingresar(p, usuario) {
  await p.goto(BASE); await p.waitForSelector('#usuario')
  await p.fill('#usuario', usuario); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })
}

;(async () => {
  const nav = await chromium.launch()
  const errores = []
  const pc = await (await nav.newContext({ viewport: { width: 1440, height: 950 }, deviceScaleFactor: 1 })).newPage()
  pc.on('pageerror', e => errores.push(String(e)))
  const sc = sql("select id from compras_solicitudes where justificacion = 'Parcial'")

  await ingresar(pc, 'compras')
  await pc.goto(BASE + '#/compras/sc/' + sc); await pc.waitForSelector('[data-cuadro]')
  await pc.click('[data-cuadro] button:has-text("Elegir")')
  await pc.waitForSelector('[data-sin-proveedor]')
  ok(await pc.locator('input[aria-label="VOLANTE DE FRR pendiente por cotizar"]').isChecked(), 'lo que no tiene precio viene marcado como pendiente')
  ok(await pc.locator('input[aria-label="FARO POSTERIOR RH con Importadora de Repuestos Andina"]').isChecked(), 'lo que tiene precio queda con ese proveedor')
  await pc.check('input[aria-label="RETENEDOR 65X136X13 rechazar"]')
  await pc.click('button:text-is("Adjudicar")'); await pc.waitForSelector('text=Escriba por qué se rechaza')
  ok(true, 'para rechazar pide el motivo')
  await pc.fill('input[aria-label="Motivo del rechazo"]', 'Ya no hace falta')
  await foto(pc, 'parcial')
  await pc.click('button:text-is("Adjudicar")'); await pc.waitForSelector('text=Compras aprobadas')
  await pc.waitForSelector('text=Pendiente por cotizar: SC-')
  ok(sql("select estado || ' ' || monto_aprobado from compras_solicitudes where justificacion = 'Parcial'") === 'aprobado 258.75', 'quedan aprobados los faros: 225 + IVA')
  ok(sql("select string_agg(descripcion, ',') from compras_lineas l join compras_solicitudes s on s.id = l.solicitud_id where s.solicitud_origen_id is not null and not l.anulado") === 'VOLANTE DE FRR', 'el volante pasa a una SC nueva por cotizar')
  ok(sql("select anulado_motivo from compras_lineas where descripcion like 'RETENEDOR%'") === 'Rechazada: Ya no hace falta', 'el retenedor queda rechazado con su motivo')
  await pc.reload(); await pc.waitForSelector('[data-division]')
  await foto(pc, 'despues')

  // Recepción: llega un faro y el otro no
  await pc.click('button:has-text("Registrar recepción")')
  await pc.waitForSelector('[data-recibir]')
  ok(await pc.locator('[role=dialog] input[aria-label="Llegó FARO POSTERIOR LH"]').isChecked(), 'en la recepción todo viene marcado como llegado')
  await pc.uncheck('[role=dialog] input[aria-label="Llegó FARO POSTERIOR LH"]')
  ok(await pc.locator('[role=dialog] >> text=No llegó · sigue pendiente').count() === 1, 'al quitar el visto dice que sigue pendiente')
  await pc.click('[role=dialog] button:has-text("Nada")')
  await pc.click('[role=dialog] button:text-is("Recibir")'); await pc.waitForSelector('text=Marque con visto al menos un ítem')
  ok(true, 'sin nada marcado no deja recibir')
  await pc.check('[role=dialog] input[aria-label="Llegó FARO POSTERIOR RH"]')
  await foto(pc, 'recepcion_por_item')
  await pc.click('[role=dialog] button:text-is("Recibir")'); await pc.waitForSelector('text=Recepción registrada')
  ok(sql("select estado from compras_solicitudes where justificacion = 'Parcial'") === 'recibido_parcial', 'queda “Recibido parcial”')
  ok(sql("select string_agg(descripcion || '=' || _pendiente_linea(l.id)::int, ',' order by descripcion) from compras_lineas l join compras_solicitudes s on s.id = l.solicitud_id where s.justificacion = 'Parcial' and not l.anulado") === 'FARO POSTERIOR LH=6,FARO POSTERIOR RH=0', 'llegó el RH completo; el LH sigue pendiente (6)')

  ok(!errores.length, 'sin errores en la página' + (errores.length ? ': ' + errores.join(' | ') : ''))
  await nav.close(); console.log('PRUEBA 046 NAVEGADOR OK')
})().catch(e => { console.error(e); process.exit(1) })
