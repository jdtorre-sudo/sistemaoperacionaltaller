// Prueba 081 en pantalla: Fichas técnicas → vista «Por carro» (fichas llenadas carro por carro, por ejemplo desde el kardex).
// Antes: reiniciar_bd.sh y Vite + simulador.   Uso: node pruebas/prueba_081.cjs   · capturas en $SALIDA
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const fs = require('fs')
const { execSync } = require('child_process')
const SALIDA = process.env.SALIDA || '/tmp/capturas_081'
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
  // Fichas por carro inventadas para DP151 (como las del script del kardex) y una a mano para DP176
  sql(`insert into fichas_mantenimiento_items (vehiculo_id, componente_id, cantidad, especificacion)
       select v.id, c.id, x.q, x.e from (values ('DP151', 'ACEITE DE MOTOR', 13, 'ACEITE MOTOR · Del kardex: 4 despacho(s), último 23/11/2026'),
         ('DP151', 'FILTRO DE ACEITE', 1, 'FILTRO ACEITE-C1522 · Del kardex: 3 despacho(s), último 23/11/2026'),
         ('DP151', 'FILTRO DE COMBUSTIBLE PRIMARIO', 1, 'FILTRO COMBUSTIBLE 1509 · Del kardex: 4 despacho(s), último 23/11/2026'),
         ('DP176', 'ACEITE DE MOTOR', 9, '15W40')) x(cod, comp, q, e)
       join vehiculos v on v.codigo = x.cod join componentes_ficha c on c.nombre = x.comp;`)
  const nav = await chromium.launch(); const errores = []
  const p = await (await nav.newContext({ viewport: { width: 1440, height: 950 }, deviceScaleFactor: 1 })).newPage()
  p.on('pageerror', e => errores.push(e.message))
  await ingresar(p, 'bodega')
  await p.goto(BASE + '#/flota/v/fichas'); await p.waitForSelector('button:has-text("Por carro")')
  await p.click('button:has-text("Por carro")'); await p.waitForSelector('[data-ficha-carro="DP151"]')
  const fila = await p.locator('[data-ficha-carro="DP151"]').innerText()
  ok(/13\s*L/.test(fila) && fila.includes('C1522') && fila.includes('1509'), 'DP151 muestra 13 L de aceite, filtro C1522 y combustible 1509')
  ok(await p.locator('[data-ficha-carro="DP176"]').count() === 1, 'también sale la ficha llenada a mano (DP176)')
  ok(/llenadas desde el kardex/i.test(await p.locator('[data-fichas-carros]').innerText()), 'contador de las llenadas desde el kardex')
  await p.fill('input[aria-label="Buscar carro o filtro"]', '1509')
  ok(await p.locator('[data-ficha-carro]').count() === 1, 'buscar por filtro (1509) deja solo los carros que lo usan')
  await foto(p, 'por_carro')
  await p.click('[data-ficha-carro="DP151"] a'); await p.waitForURL(/flota\//)
  ok(true, 'el código lleva a la ficha del carro')
  ok(!errores.length, 'sin errores en la página' + (errores.length ? ': ' + errores.join(' | ') : ''))
  await nav.close(); console.log('OK prueba 081 en pantalla')
})().catch(e => { console.error(e); process.exit(1) })
