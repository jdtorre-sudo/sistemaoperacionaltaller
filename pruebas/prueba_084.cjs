// Prueba 084 en pantalla: Compras → Análisis muestra solo los artículos de uso frecuente.
// Antes: reiniciar_bd.sh, preparar_fase13.sql, 083, 084 y Vite + simulador.   Uso: node pruebas/prueba_084.cjs
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const { execSync } = require('child_process')
const BASE = 'http://localhost:5173/'
const ok = (c, t) => { if (!c) throw new Error('FALLÓ: ' + t); console.log('✓ ' + t) }
const sql = q => execSync('psql -h /tmp/pgtest -p 55432 -U postgres -d taller -Atq', { input: q }).toString().trim()
async function ingresar(p, usuario) {
  await p.goto(BASE + '#/'); await p.waitForSelector('#usuario')
  await p.fill('#usuario', usuario); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })
}

;(async () => {
  // Inventados: un codo reparado que salió una sola vez (ocasional) y un filtro de aire que sale todos los meses (frecuente)
  sql(`insert into articulos (id, codigo, nombre, tipo) values ('aaaaaaaa-0840-0000-0000-000000000001', 'CODO-REP', 'CODO DE TURBO REPARADO', 'EXTRACONTABLE'),
         ('aaaaaaaa-0840-0000-0000-000000000002', 'FAIRE-01', 'FILTRO DE AIRE PRUEBA', 'EXTRACONTABLE') on conflict do nothing;
       insert into movimientos_inventario (fecha, articulo_id, salida, movil, observacion)
       select (now() at time zone 'America/Guayaquil')::date - x.d, x.a::uuid, 1, 'DP151', 'prueba 084'
         from (values ('aaaaaaaa-0840-0000-0000-000000000001', 10), ('aaaaaaaa-0840-0000-0000-000000000002', 5),
                      ('aaaaaaaa-0840-0000-0000-000000000002', 40), ('aaaaaaaa-0840-0000-0000-000000000002', 75)) x(a, d);`)
  const b = await chromium.launch()
  const pc = await b.newPage({ viewport: { width: 1400, height: 900 } })
  const errores = []; pc.on('pageerror', e => errores.push(e.message))
  await ingresar(pc, 'compras')
  await pc.goto(BASE + '#/compras/analisis'); await pc.waitForSelector('[data-tabla-analisis]')
  await pc.click('button:has-text("Todos (")')
  ok(await pc.locator('[data-art="FAIRE-01"]').count() === 1, 'el filtro que sale todos los meses se ve (uso frecuente)')
  ok(await pc.locator('[data-art="CODO-REP"]').count() === 0, 'el codo reparado que salió una vez no se ve')
  ok(/1 de uso ocasional/.test(await pc.locator('[data-ocasionales]').innerText()), 'avisa cuántos ocasionales hay')
  await pc.click('[data-ver-ocasionales]')
  await pc.click('button:has-text("Todos (")')
  ok(await pc.locator('[data-art="CODO-REP"]').count() === 1, 'con «Ver también los ocasionales» aparece el codo')
  await pc.click('[data-ver-ocasionales]')
  ok(await pc.locator('[data-art="CODO-REP"]').count() === 0, 'y se vuelve a ocultar')
  await pc.screenshot({ path: '/tmp/capturas_084.png', fullPage: true })
  ok(!errores.length, 'sin errores de JavaScript ' + errores.join(' | '))
  await b.close()
  console.log('PRUEBA 084 (navegador) OK')
})().catch(e => { console.error(e); process.exit(1) })
