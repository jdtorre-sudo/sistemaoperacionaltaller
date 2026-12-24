// Prueba de pantalla del 101: bodega de soldadura con kardex propio, rol bodeguero de soldadura,
// transferencia de bodega matriz, despacho a la OT con su espacio aparte y compra para soldadura.
// Antes: sh pruebas/reiniciar_bd.sh (sin correr prueba_101.sql); Vite (5173) + simulador.
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const { execSync } = require('child_process')
const BASE = 'http://localhost:5173/'
const SALIDA = process.env.SALIDA || '/tmp/capturas_101'
const ok = (c, t) => { if (!c) throw new Error('FALLÓ: ' + t); console.log('✓ ' + t) }
const sql = q => execSync('psql -h /tmp/pgtest -p 55432 -U postgres -d taller -Atq -v ON_ERROR_STOP=1', { input: q, stdio: ['pipe', 'pipe', 'pipe'] }).toString().trim()
async function ingresar(p, usuario) {
  await p.evaluate(() => { localStorage.clear(); sessionStorage.clear() }).catch(() => undefined)
  await p.goto(BASE + '#/'); await p.reload(); await p.waitForSelector('#usuario')
  await p.fill('#usuario', usuario); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })
}
;(async () => {
  require('fs').mkdirSync(SALIDA, { recursive: true })
  sql(`insert into articulos (id, codigo, nombre, tipo) values ('aaaaaaaa-0101-0000-0000-000000000001', 'ELE-T101', 'ELECTRODO 6011 PRUEBA', 'CONTABLE');
       insert into articulos_costos (articulo_id, costo) values ('aaaaaaaa-0101-0000-0000-000000000001', 4);
       insert into saldo_inicial (articulo_id, conteo_fisico) values ('aaaaaaaa-0101-0000-0000-000000000001', 20);`)
  const nav = await chromium.launch(); const errores = []
  const p = await nav.newPage({ viewport: { width: 1440, height: 1000 }, timezoneId: 'America/Guayaquil' })
  p.on('pageerror', e => errores.push(String(e)))

  // 1) Bodega matriz transfiere a soldadura
  await ingresar(p, 'bodega')
  await p.goto(BASE + '#/bodega-soldadura'); await p.waitForSelector('[data-transferir-sold]')
  await p.click('[data-transferir-sold]')
  await p.fill('input[aria-label="Artículo de bodega matriz"]', 'ELE-T101'); await p.click('[data-opcion-art="ELE-T101"]')
  await p.fill('input[aria-label="Cantidad"]', '8'); await p.click('[data-guardar-transferencia-sold]')
  await p.click('text=Todos los artículos'); await p.waitForSelector('[data-articulo="ELE-T101"]')
  ok((await p.locator('[data-articulo="ELE-T101"] [data-saldo-sold]').innerText()).startsWith('8'), 'la transferencia entra como ingreso al kardex de soldadura (saldo 8)')
  ok(sql("select sum(salida) from movimientos_inventario where articulo_id = 'aaaaaaaa-0101-0000-0000-000000000001' and origen = 'transferencia' and not anulado") === '8.000', 'y sale del kardex de bodega matriz')

  // 2) El bodeguero de soldadura: menú sin bodega matriz, crea artículo propio y registra ingreso
  await ingresar(p, 'bodsold')
  ok(await p.locator('a[href="#/inventarios"]').count() === 0 && await p.locator('a[href="#/bodega"]').count() === 0, 'el bodeguero de soldadura no ve Bodega matriz ni Inventarios')
  await p.goto(BASE + '#/inventarios'); await p.waitForTimeout(400)
  ok(p.url().includes('/bodega-soldadura'), 'si entra a Inventarios lo lleva a su bodega')
  await p.waitForSelector('[data-nuevo-articulo-sold]')
  await p.click('[data-nuevo-articulo-sold]')
  await p.fill('input[aria-label="Código"]', 'sg-001'); await p.fill('input[aria-label="Nombre"]', 'Gas argón cilindro'); await p.fill('input[aria-label="Mínimo"]', '3')
  await p.click('[data-guardar-articulo-sold]'); await p.click('text=Todos los artículos'); await p.waitForSelector('[data-articulo="SG-001"]')
  ok(true, 'crea un artículo con código propio (SG-001)')
  await p.click('[data-ingreso-sold]')
  await p.fill('input[aria-label="Artículo de soldadura"]', 'SG-001'); await p.click('[data-opcion-art="SG-001"]')
  await p.fill('input[aria-label="Cantidad"]', '2'); await p.fill('input[aria-label="Costo unitario"]', '50'); await p.fill('input[aria-label="Observación"]', 'Cilindros que ya estaban')
  await p.click('[data-guardar-ingreso-sold]'); await p.waitForTimeout(500)
  await p.click('text=Bajo el mínimo'); await p.waitForSelector('[data-articulo="SG-001"]')
  ok(true, 'el ingreso queda y el artículo sale «bajo el mínimo» (2 de 3)')
  await p.screenshot({ path: SALIDA + '/bodega_soldadura.png' })

  // 3) Despacho a la OT desde la pestaña Repuestos: dos espacios separados
  const ot = sql(`set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
    select abrir_ot(jsonb_build_object('id_local','dddddddd-0101-0000-0000-000000000009','vehiculo_id',(select id from vehiculos where codigo='DP176'),'lectura',999999,'motivo_ingreso','correctivo'))->>'ot_id'`).split('\n').pop()
  await p.goto(BASE + `#/ot/${ot}?pestana=6`); await p.waitForSelector('[data-repuestos-soldadura]')
  ok(await p.locator('[data-repuestos-matriz]').count() === 1, 'la OT muestra el espacio «Bodega de repuestos (matriz)» y aparte «Bodega de soldadura»')
  await p.click('[data-despachar-soldadura]')
  await p.fill('input[aria-label="Buscar artículo de soldadura"]', 'ELE'); await p.click('[data-art-sold="ELE-T101"]')
  await p.fill('input[aria-label="Cantidad"]', '3'); await p.click('[data-guardar-despacho-sold]')
  await p.waitForSelector('[data-fila-sold-ot="ELE-T101"]')
  ok(true, 'el despacho de soldadura sale en su espacio dentro de la OT')
  await p.click('[data-devolver-sold]'); await p.fill('input[aria-label="Cantidad que vuelve"]', '1'); await p.click('[data-guardar-devolucion-sold]'); await p.waitForTimeout(500)
  ok(sql(`select sum(salida) - sum(entrada) from soldadura_movimientos where orden_trabajo_id = '${ot}' and not anulado`) === '2.000', 'la devolución desde la OT deja 2 netos en la OT')
  await p.screenshot({ path: SALIDA + '/ot_dos_bodegas.png', fullPage: true })

  // 4) Compra para su bodega
  await p.goto(BASE + '#/bodega-soldadura'); await p.waitForSelector('text=Pedir compra'); await p.click('text=Pedir compra')
  await p.waitForSelector('[data-destino-compra="soldadura"]')
  await p.fill('[data-linea="0"] input[aria-label="Artículo o descripción"]', 'SG-001 · GAS ARGÓN CILINDRO')
  await p.fill('[data-linea="0"] input[aria-label="Cantidad"]', '3')
  await p.fill('input[placeholder^="Ej. No hay en bodega"]', 'Reponer gas')
  await p.click('button:has-text("Enviar a compras")'); await p.waitForSelector('text=PARA BODEGA DE SOLDADURA')
  ok(sql("select count(*) from compras_lineas l join compras_solicitudes s on s.id = l.solicitud_id where s.bodega_destino = 'soldadura' and l.soldadura_articulo_id is not null and l.articulo_id is null") === '1', 'la solicitud queda para la bodega de soldadura con su artículo')
  await p.screenshot({ path: SALIDA + '/compra_soldadura.png' })
  ok(!errores.length, 'sin errores en la página ' + errores.join(' | '))
  await nav.close()
  console.log('OK prueba 101 de pantalla')
})().catch(e => { console.error(e); process.exit(1) })
