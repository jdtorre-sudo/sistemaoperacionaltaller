// Prueba del 047 en el navegador: campanita de avisos. Antes: reiniciar_bd.sh y prueba_047.sql (deja avisos sin leer).
// Uso: node pruebas/prueba_047.cjs   · capturas en $SALIDA
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const fs = require('fs')
const { execSync } = require('child_process')
const SALIDA = process.env.SALIDA || '/tmp/capturas_047'
fs.mkdirSync(SALIDA, { recursive: true })
const BASE = 'http://localhost:5173/'
let n = 0
const foto = async (p, nombre) => { n++; await p.screenshot({ path: `${SALIDA}/${String(n).padStart(2, '0')}_${nombre}.png` }) }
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
  // Ana (compras) tiene avisos sin leer: "cotizó" y "aprobada"
  sql("update notificaciones set leida_en = null where usuario_id = '44444444-4444-4444-4444-444444444444'")
  const pc = await (await nav.newContext({ viewport: { width: 1440, height: 950 }, deviceScaleFactor: 1, permissions: ['notifications'] })).newPage()
  pc.on('pageerror', e => errores.push(String(e)))
  // el navegador sin pantalla siempre bloquea los avisos: se simula un navegador al que aún no se le ha preguntado
  await pc.addInitScript(() => Object.defineProperty(Notification, 'permission', { get: () => 'default' }))
  await ingresar(pc, 'compras')
  await pc.waitForSelector('[data-avisos-sin-leer]')
  ok(await pc.textContent('[data-avisos-sin-leer]') === '2', 'la campanita muestra 2 avisos sin leer')
  await pc.click('[data-campanita]')
  await pc.waitForSelector('[data-aviso="compra_aprobada"]')
  await pc.waitForFunction(() => document.querySelector('[data-avisos-celular]')?.getAttribute('data-avisos-celular'), null, { timeout: 8000 }).catch(() => undefined)
  console.log('estado celular:', await pc.getAttribute('[data-avisos-celular]', 'data-avisos-celular'))
  await pc.waitForSelector('[data-avisos-celular="inactivo"]')
  ok(await pc.isVisible('button:has-text("Recibir avisos en este equipo")'), 'ofrece activar los avisos en este equipo')
  await foto(pc, 'campanita')
  await pc.click('[data-aviso="compra_aprobada"]')
  await pc.waitForURL(/#\/compras\/sc\//)
  ok(true, 'tocar el aviso abre la SC')
  // al entrar a la SC, los dos avisos de esa SC quedan leídos
  await pc.waitForFunction(() => !document.querySelector('[data-avisos-sin-leer]'), null, { timeout: 10000 })
  ok(sql("select count(*) from notificaciones where usuario_id = '44444444-4444-4444-4444-444444444444' and leida_en is null") === '0', 'los avisos de esa SC quedaron leídos')

  // Celular: el técnico ve el aviso del chat
  const cel = await (await nav.newContext({ ...require('playwright').devices?.['Pixel 7'] || { viewport: { width: 412, height: 915 } } })).newPage()
  cel.on('pageerror', e => errores.push(String(e)))
  sql("update notificaciones set leida_en = null where usuario_id = '22222222-2222-2222-2222-222222222222' and tipo = 'chat'")
  await ingresar(cel, 'tecnico')
  await cel.waitForSelector('[data-avisos-sin-leer]')
  await cel.click('[data-campanita]'); await cel.waitForSelector('[data-aviso="chat"]')
  await foto(cel, 'campanita_celular')
  await cel.click('[data-aviso="chat"]'); await cel.waitForURL(/#\/mensajes/)
  ok(true, 'el aviso del chat abre Mensajes')

  // Maestro: genera las claves para Cloudflare
  const pm = await (await nav.newContext({ viewport: { width: 1440, height: 950 } })).newPage()
  pm.on('pageerror', e => errores.push(String(e)))
  await ingresar(pm, 'admin')
  await pm.goto(BASE + '#/maestros/parametros'); await pm.waitForSelector('[data-claves-avisos]')
  await pm.click('button:has-text("Generar claves")')
  const pub = await pm.inputValue('input[aria-label="VAPID_PUBLICA"]'), priv = await pm.inputValue('input[aria-label="VAPID_PRIVADA"]')
  ok(pub.length === 87 && priv.length === 43, 'genera la clave pública (87) y la privada (43)')
  await foto(pm, 'claves')
  ok(!errores.length, 'sin errores en la página ' + errores.join(' | '))
  await nav.close()
  console.log('PRUEBA 047 NAVEGADOR OK')
})().catch(e => { console.error(e); process.exit(1) })
