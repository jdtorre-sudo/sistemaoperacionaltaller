// Prueba 064 en pantalla: el supervisor de montacarguistas solo asigna operadores.
// Antes: reiniciar_bd.sh (con 064) y Vite + simulador.   Uso: node pruebas/prueba_064.cjs   · capturas en $SALIDA
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const fs = require('fs')
const { execSync } = require('child_process')
const SALIDA = process.env.SALIDA || '/tmp/capturas_064'
fs.mkdirSync(SALIDA, { recursive: true })
const BASE = 'http://localhost:5173/'
const ok = (c, t) => { if (!c) throw new Error('FALLÓ: ' + t); console.log('✓ ' + t) }
const sql = q => execSync('psql -h /tmp/pgtest -p 55432 -U postgres -d taller -Atq', { input: q }).toString().trim()
async function ingresar(p, usuario) {
  await p.evaluate(() => { localStorage.clear(); sessionStorage.clear() }).catch(() => undefined)
  await p.goto(BASE + '#/'); await p.reload(); await p.waitForSelector('#usuario')
  await p.fill('#usuario', usuario); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })
}

;(async () => {
  const nav = await chromium.launch(); const errores = []
  const p = await (await nav.newContext({ viewport: { width: 1366, height: 900 }, deviceScaleFactor: 1 })).newPage()
  p.on('pageerror', e => errores.push(e.message))
  await ingresar(p, 'supmc')
  await p.waitForSelector('[data-asignar-equipo="MC002"]')
  ok(p.url().includes('#/montacargas'), 'al entrar va directo a Montacargas')
  const menu = (await p.locator('nav a').allTextContents()).map(t => t.trim())
  ok(JSON.stringify(menu) === JSON.stringify(['Montacargas', 'Mensajes', 'Manual']), 'el menú solo tiene Montacargas, Mensajes y Manual: ' + menu.join(', '))
  ok(await p.locator('[data-pestana-mc]').count() === 1 && await p.locator('[data-pestana-mc="asignar"]').count() === 1, 'una sola pestaña: Operadores por equipo')
  await p.selectOption('select[aria-label="Operador de MC002"]', { label: 'Omar Operador' })
  await p.click('[data-guardar-asignacion="MC002"]'); await p.waitForSelector('text=Operador asignado')
  ok(sql(`select u.nombre_completo from mc_asignaciones a join usuarios u on u.id = a.operador_id where a.hasta is null`) === 'Omar Operador', 'asigna el operador')
  await p.waitForSelector('text=vigente'); await p.screenshot({ path: `${SALIDA}/01_supervisor_mc_solo_asigna.png`, fullPage: true })
  // Intentar entrar a otras pantallas por enlace: lo regresa a Montacargas
  for (const ruta of ['#/ot', '#/montacargas/tablero', '#/montacargas/revisiones', '#/flota', '#/']) {
    await p.goto(BASE + ruta); await p.waitForTimeout(600)
    ok(/#\/montacargas\/?$/.test(p.url()) && await p.locator('[data-asignar-equipo="MC002"]').count() === 1, `${ruta} lo regresa a Operadores por equipo`)
  }
  // El supervisor del taller sigue viendo todo el módulo
  await ingresar(p, 'jefe'); await p.goto(BASE + '#/montacargas'); await p.waitForSelector('[data-tablero-mc]')
  ok(await p.locator('[data-pestana-mc]').count() === 5, 'el supervisor del taller ve las 5 pestañas (tablero, operadores, revisiones, OT, checklist)')
  ok(!errores.length, 'sin errores en la página ' + errores.join(' | '))
  await nav.close(); console.log('Prueba 064 en pantalla: TODO OK')
})().catch(e => { console.error(e); process.exit(1) })
