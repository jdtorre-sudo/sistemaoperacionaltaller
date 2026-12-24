// Prueba 108/109: imagen de producción de técnicos para WhatsApp (con trabajos y carros). Antes: reiniciar_bd.sh y preparar_fase6.sql.
// Uso: node pruebas/prueba_108.cjs [carpeta_para_guardar_la_imagen]
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const fs = require('fs')
const BASE = 'http://localhost:5173/'
const ok = (cond, texto) => { if (!cond) throw new Error('FALLÓ: ' + texto); console.log('✓ ' + texto) }
;(async () => {
  const nav = await chromium.launch(); const errores = []
  const p = await (await nav.newContext({ viewport: { width: 1400, height: 900 }, acceptDownloads: true })).newPage()
  p.on('pageerror', e => errores.push(String(e))); const rpcs = []; p.on('response', r => { if (r.url().includes('produccion_trabajos_carros')) rpcs.push(r.status()) })
  await p.goto(BASE); await p.waitForSelector('#usuario'); await p.fill('#usuario', 'admin'); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })
  await p.goto(BASE + '#/tableros/produccion'); await p.waitForSelector('[data-imagen-produccion]', { timeout: 60000 })
  ok(await p.locator('text=Carlos Mora').count() > 0, 'se ven los técnicos del período')
  await p.click('[data-imagen-produccion]')
  await p.waitForSelector('img[data-reporte-produccion]', { timeout: 30000 })
  const tam = await p.locator('img[data-reporte-produccion]').evaluate(i => [i.naturalWidth, i.naturalHeight])
  ok(tam[0] === 2160 && tam[1] > 1000, 'la imagen se genera en alta resolución (' + tam.join('×') + ')')
  console.log('  respuestas 109:', JSON.stringify(rpcs)); ok(rpcs.length >= 1 && rpcs.every(s => s === 200), 'lee los trabajos y carros atendidos (SQL 109)')
  const [desc] = await Promise.all([p.waitForEvent('download'), p.click('[data-descargar-produccion]')])
  ok(/^produccion_tecnicos_.*\.png$/.test(desc.suggestedFilename()), 'se descarga como PNG: ' + desc.suggestedFilename())
  if (process.argv[2]) await desc.saveAs(process.argv[2] + '/' + desc.suggestedFilename())
  ok(errores.length === 0, 'sin errores en la página ' + errores.join(' | '))
  await nav.close(); console.log('PRUEBA 108 OK')
})().catch(e => { console.error(e.message); process.exit(1) })
