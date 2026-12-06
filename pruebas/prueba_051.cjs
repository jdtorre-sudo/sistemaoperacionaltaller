// Prueba del 051 en el navegador: inhabilitar un código (rojo, con motivo) y ver el conteo formal cargado.
// Antes: reiniciar_bd.sh y preparar_051.sql. Uso: node pruebas/prueba_051.cjs
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const fs = require('fs')
const SALIDA = process.env.SALIDA || '/tmp/capturas_051'
fs.mkdirSync(SALIDA, { recursive: true })
const BASE = 'http://localhost:5173/'
const ok = (cond, texto) => { if (!cond) throw new Error('FALLÓ: ' + texto); console.log('✓ ' + texto) }
const dlg = p => p.locator('[role=dialog]').last()
const pestana = async (p, nombre, espera) => { await p.locator('button').filter({ hasText: new RegExp('^\\s*' + nombre + '\\s*$') }).first().click(); await p.waitForSelector(espera, { timeout: 60000 }) }
;(async () => {
  const nav = await chromium.launch()
  const errores = []
  const p = await (await nav.newContext({ viewport: { width: 1500, height: 950 } })).newPage()
  p.on('pageerror', e => errores.push(String(e)))
  await p.goto(BASE); await p.waitForSelector('#usuario')
  await p.fill('#usuario', 'bodega'); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })
  await p.goto(BASE + '#/inventarios/resumen'); await p.waitForSelector('text=Inventarios · Kardex de bodega', { timeout: 60000 })
  await pestana(p, 'Saldo actual', 'text=Saldo actual — saldo inicial + movimientos')
  // El que vino del conteo como "Inhabilitar" ya está en rojo
  await p.fill('input[placeholder="Buscar código o artículo…"]', '051')
  const fila = p.locator('tr:has-text("ABRAZADERA 051")')
  ok(await fila.locator('text=INHABILITADO').count() === 1 && /bg-red-50/.test(await fila.getAttribute('class')), 'el código marcado en el conteo se ve en rojo e INHABILITADO')
  // Inhabilitar otro con el botón
  await p.click('tr:has-text("FILTRO 051")')
  p.once('dialog', d => d.accept('Código repetido con FLT-0510'))
  await dlg(p).locator('[data-inhabilitar]').click()
  await dlg(p).locator('[data-inhabilitado]').waitFor()
  ok((await dlg(p).locator('[data-inhabilitado]').innerText()).includes('Código repetido'), 'la ficha muestra el aviso rojo con el motivo')
  await p.screenshot({ path: `${SALIDA}/01_ficha_inhabilitada.png` })
  await dlg(p).locator('button:has-text("Cerrar")').click()
  await p.locator('button:has-text("Inhabilitados")').click(); await p.waitForTimeout(300)
  ok(await p.locator('tr:has-text("051")').count() === 2, 'filtro Inhabilitados')
  await p.screenshot({ path: `${SALIDA}/02_saldo_inhabilitados.png` })
  // Volver a habilitar
  await p.click('tr:has-text("FILTRO 051")')
  p.once('dialog', d => d.accept())
  await dlg(p).locator('[data-habilitar]').click(); await dlg(p).locator('[data-inhabilitar]').waitFor()
  ok(true, 'se puede volver a habilitar')
  await dlg(p).locator('button:has-text("Cerrar")').click()
  // El conteo formal quedó por aprobar
  await pestana(p, 'Conteos', 'text=Hoja de conteo')
  await p.waitForSelector('text=Conteo formal prueba')
  ok(true, 'el conteo formal aparece en Conteos')
  await p.screenshot({ path: `${SALIDA}/03_conteos.png` })
  ok(!errores.length, 'sin errores ' + errores.join(' | '))
  await nav.close(); console.log('PRUEBA 051 NAVEGADOR OK')
})().catch(e => { console.error(e); process.exit(1) })
