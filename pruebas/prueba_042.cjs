// Prueba del 042 en el navegador: asistencia con todo el personal y filtro por grupo, ausencia filtrando por área,
// tope de bloques sin novedad, foto del técnico en su trabajo, acta de entrega solo con checklist y una firma,
// chat interno (y con proveedores, 043) y descarga de usuarios actuales (cambio de contraseñas). Antes: reiniciar_bd.sh.   Uso: node pruebas/prueba_042.cjs
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
let XLSX
try { XLSX = require('xlsx') } catch { XLSX = require(require('path').join(__dirname, '..', 'node_modules', 'xlsx')) }
const { execSync } = require('child_process')
const fs = require('fs')
const BASE = 'http://localhost:5173/'
const SALIDA = '/tmp/capturas_042'; fs.mkdirSync(SALIDA, { recursive: true })
const ok = (cond, texto) => { if (!cond) throw new Error('FALLÓ: ' + texto); console.log('✓ ' + texto) }
const sql = q => execSync(`psql -h /tmp/pgtest -p 55432 -U postgres -d taller -tAq -c "${q}"`).toString().trim()
const dlg = p => p.locator('[role=dialog]').last()
async function ingresar(p, u) { await p.goto(BASE); await p.waitForSelector('#usuario'); await p.fill('#usuario', u); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")'); await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' }) }
async function salir(p) { await p.evaluate(() => { localStorage.clear(); sessionStorage.clear() }); await p.goto(BASE + '#/'); await p.reload(); await p.waitForSelector('#usuario') }
async function firmar(p, lienzo) { await lienzo.scrollIntoViewIfNeeded(); const b = await lienzo.boundingBox(); await p.mouse.move(b.x + 20, b.y + 20); await p.mouse.down(); await p.mouse.move(b.x + 120, b.y + 50, { steps: 5 }); await p.mouse.move(b.x + 200, b.y + 30, { steps: 5 }); await p.mouse.up() }
;(async () => {
  const nav = await chromium.launch(); const errores = []
  const ctx = await nav.newContext({ viewport: { width: 1366, height: 900 }, acceptDownloads: true })
  const pc = await ctx.newPage(); globalThis.pc = pc
  pc.on('pageerror', e => errores.push(String(e)))

  // 1. Asistencia con todo el personal (compras, bodega, controlistas…) y filtro por grupo
  await ingresar(pc, 'jefe'); await pc.goto(BASE + '#/personal'); await pc.click('button:has-text("Ver como tabla")'); await pc.waitForSelector('tr[data-tec]')
  const compras = sql("select codigo from tecnicos t join usuarios u on u.id = t.usuario_id where u.correo = 'compras@taller.local'")
  ok(await pc.locator(`tr[data-tec="${compras}"]`).count() === 1 && await pc.locator('tr[data-tec="M01"]').count() === 1, 'la asistencia trae técnicos y personal de apoyo (Ana Compras)')
  await pc.locator('button', { hasText: /^Bodega$/ }).first().click(); await pc.waitForTimeout(300)
  const filasBodega = await pc.locator('tr[data-tec]').allInnerTexts()
  ok(filasBodega.length === 1 && filasBodega[0].includes('Luis Bodega'), 'el filtro “Bodega” deja solo al personal de bodega')
  await pc.screenshot({ path: `${SALIDA}/01_asistencia.png`, fullPage: true })

  // 2. Ausencia: elegir primero el área (Compras) y aparece solo su gente
  await pc.click('button:has-text("Vacaciones y libres"), button:has-text("Solicitudes")').catch(() => undefined)
  await pc.goto(BASE + '#/personal/solicitudes'); await pc.click('button:has-text("Registrar (ya aprobada)")')
  await dlg(pc).locator('[data-selector-persona] button', { hasText: /^Compras$/ }).click()
  const ops = await dlg(pc).locator('select[aria-label="Persona"] option').allInnerTexts()
  ok(ops.length === 2 && ops[1].includes('Ana Compras'), 'en la ausencia, “Compras” muestra solo a Ana Compras: ' + ops.join(' | '))
  await dlg(pc).locator('select[aria-label="Persona"]').selectOption({ index: 1 })
  await dlg(pc).locator('.etiqueta:has-text("Tipo") + select').selectOption('dia_libre').catch(() => undefined)
  await dlg(pc).locator('button:has-text("Registrar")').click(); await pc.waitForSelector('text=Registrada y aprobada'); ok(true, 'ausencia registrada para personal de compras')

  // 3. Tope: tempario 2:00, registra 18 veces de 0:10 (3:00) sin novedad → se reconoce 2:00 y se avisa
  sql(`set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111'; set role authenticated; select abrir_ot(jsonb_build_object('id_local','42420000-0000-0000-0000-0000000000c1','vehiculo_id',(select id from vehiculos where codigo='DP176'),'lectura',99999,'motivo_ingreso','correctivo','solicitudes','[{\\"descripcion\\":\\"Caja\\",\\"taller_sugerido\\":\\"mecanica\\"}]'::jsonb))`)
  const ot = sql("select id from ordenes_trabajo where id_local = '42420000-0000-0000-0000-0000000000c1'")
  const tec = sql("select id from tecnicos where usuario_id = '22222222-2222-2222-2222-222222222222'")
  sql(`set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111'; set role authenticated; select guardar_trabajo(jsonb_build_object('orden_trabajo_id', '${ot}', 'intervencion_id', (select i.id from intervenciones i join sistemas s on s.id = i.sistema_id where s.taller = 'mecanica' and i.horas_estandar = 2 limit 1), 'cantidad', 18, 'origen', 'chofer', 'solicitud_id', (select id from ot_solicitudes where orden_trabajo_id = '${ot}' limit 1), 'tecnicos', jsonb_build_array(jsonb_build_object('tecnico_id', '${tec}'))))`)
  await pc.goto(BASE + '#/ot/' + ot + '?pestana=MO'); await pc.waitForSelector('[data-excede]')
  ok((await pc.locator('[data-excede]').innerText()).includes('se reconoce 2:00'), 'la OT avisa que pasó el estándar sin novedad y reconoce solo 2:00')
  await pc.screenshot({ path: `${SALIDA}/02_tope.png`, fullPage: true })

  // 4. Acta de entrega: sin chofer ni km, solo checklist y la firma de quien entrega → pasa a control de calidad
  await pc.click('[data-tab="AE"]'); await pc.waitForSelector('[data-segmento="AE"]'); const ae = pc.locator('[data-segmento="AE"]')
  await ae.locator('button:has-text("Registrar acta de entrega")').click()
  await dlg(pc).locator('button:has-text("Marcar todo OK")').click()
  await dlg(pc).locator('button:has-text("Firmar y guardar")').click(); await pc.waitForSelector('text=Falta la firma'); ok(true, 'sin firma no se guarda')
  await firmar(pc, dlg(pc).locator('canvas').nth(1))
  await dlg(pc).locator('button:has-text("Firmar y guardar")').click(); await pc.waitForSelector('text=Acta de entrega registrada')
  ok(sql(`select estado from ordenes_trabajo where id = '${ot}'`) === 'control_calidad', 'con solo checklist y una firma, la OT pasa a control de calidad')
  await pc.screenshot({ path: `${SALIDA}/03_acta.png`, fullPage: true })

  // 5. El técnico sube la foto de su trabajo
  await pc.goto(BASE); await pc.screenshot({ path: `${SALIDA}/foto.png` })
  await salir(pc); await ingresar(pc, 'tecnico'); await pc.goto(BASE + '#/mis-trabajos'); await pc.waitForSelector('[data-foto-trabajo]')
  await pc.locator('[data-foto-trabajo] input[type=file]').first().setInputFiles(`${SALIDA}/foto.png`)
  await pc.waitForSelector('[data-foto-trabajo] img'); ok(sql("select count(*) from archivos where tabla_origen = 'ot_trabajos' and categoria = 'despues'") === '1', 'el técnico sube la foto de su trabajo (queda en la OT como “Después”)')
  await pc.screenshot({ path: `${SALIDA}/04_foto_tecnico.png`, fullPage: true })

  // 6. Chat: compras escribe en General y a Luis Bodega; bodega ve el globito y lee
  await salir(pc); await ingresar(pc, 'compras'); await pc.goto(BASE + '#/mensajes'); await pc.waitForSelector('[data-conversacion="general"]')
  await pc.fill('textarea[aria-label="Mensaje"]', 'Buenos días a todos'); await pc.click('button:has-text("Enviar")'); await pc.waitForSelector('[data-mensajes] >> text=Buenos días a todos')
  await pc.click('[data-conversacion="Luis Bodega"]'); await pc.fill('textarea[aria-label="Mensaje"]', 'Luis, ¿llegaron los filtros?'); await pc.keyboard.press('Enter')
  await pc.waitForSelector('[data-mensajes] >> text=llegaron los filtros'); ok(true, 'compras escribe en General y en privado a bodega')
  await salir(pc); await ingresar(pc, 'bodega'); await pc.waitForSelector('[data-sin-leer-menu]', { state: 'attached' })
  ok((await pc.locator('[data-sin-leer-menu]').first().textContent()).trim() === '2', 'bodega ve 2 mensajes sin leer en el menú')
  await pc.goto(BASE + '#/mensajes'); await pc.click('[data-conversacion="Ana Compras"]'); await pc.waitForSelector('[data-mensajes] >> text=llegaron los filtros')
  await pc.fill('textarea[aria-label="Mensaje"]', 'Sí, ya están en percha'); await pc.click('button:has-text("Enviar")'); await pc.waitForSelector('[data-mensajes] >> text=ya están en percha')
  await pc.screenshot({ path: `${SALIDA}/05_chat.png`, fullPage: true }); ok(true, 'bodega lee y responde')
  // 6b. Chat con proveedores (043): el proveedor escribe a compras desde su portal; no ve General ni a bodega
  await salir(pc); await ingresar(pc, 'proveedor'); await pc.goto(BASE + '#/proveedor'); await pc.click('[data-escribir-compras]')
  await pc.waitForSelector('[data-conversacion="Ana Compras"]')
  ok(await pc.locator('[data-conversacion="general"]').count() === 0 && await pc.locator('[data-conversacion="Luis Bodega"]').count() === 0, 'el proveedor solo ve a compras, gerente y maestro')
  await pc.click('[data-conversacion="Ana Compras"]'); await pc.fill('textarea[aria-label="Mensaje"]', 'Buenas, ya subí la factura'); await pc.click('button:has-text("Enviar")')
  await pc.waitForSelector('[data-mensajes] >> text=ya subí la factura'); await pc.screenshot({ path: `${SALIDA}/05b_chat_proveedor.png`, fullPage: true })
  await salir(pc); await ingresar(pc, 'compras'); await pc.goto(BASE + '#/mensajes')
  const conv = pc.locator('[data-conversacion="Taller Externo Pruebas"]'); await conv.waitFor()
  ok((await conv.innerText()).includes('1') && await conv.locator('.fa-handshake').count() === 1, 'compras ve al proveedor con su empresa y 1 sin leer')
  await conv.click(); await pc.waitForSelector('[data-mensajes] >> text=ya subí la factura')
  await pc.fill('textarea[aria-label="Mensaje"]', 'Recibida, gracias'); await pc.click('button:has-text("Enviar")'); await pc.waitForSelector('[data-mensajes] >> text=Recibida, gracias')
  ok(true, 'compras responde al proveedor')

  // 7. Usuarios actuales (solo el maestro): se descarga y, escribiendo una contraseña nueva, se cambia al cargarlo
  await salir(pc); await ingresar(pc, 'jefe'); await pc.goto(BASE + '#/maestros/usuarios'); await pc.waitForTimeout(1500)
  ok(await pc.locator('[data-descargar-usuarios]').count() === 0, 'el supervisor no ve “Descargar usuarios actuales”')
  await salir(pc); await ingresar(pc, 'admin'); await pc.goto(BASE + '#/maestros/usuarios'); await pc.waitForSelector('[data-descargar-usuarios]')
  const [d] = await Promise.all([pc.waitForEvent('download'), pc.click('[data-descargar-usuarios]')])
  const ruta = `${SALIDA}/usuarios_actuales.xlsx`; await d.saveAs(ruta)
  const filas = XLSX.utils.sheet_to_json(XLSX.readFile(ruta).Sheets.Plantilla, { header: 1 })
  const cab = filas[0], fb = filas.find(f => f[0] === 'bodega')
  ok(cab.includes('Contraseña nueva') && fb && fb[1] === 'Luis Bodega' && !fb[3], 'el Excel trae los usuarios actuales con la columna “Contraseña nueva” vacía')
  fb[3] = 'nueva12345'
  const lb = XLSX.utils.book_new(); XLSX.utils.book_append_sheet(lb, XLSX.utils.aoa_to_sheet(filas), 'Plantilla'); XLSX.writeFile(lb, `${SALIDA}/usuarios_cambio.xlsx`)
  await pc.locator('input[aria-label="Cargar plantilla de usuarios"]').setInputFiles(`${SALIDA}/usuarios_cambio.xlsx`)
  const r = await dlg(pc).locator('[data-resumen-carga]').innerText()
  ok(r.includes('1 contraseña(s) por cambiar') && !r.includes('con error') && !r.includes('nuevo'), 'al cargarlo: 1 contraseña por cambiar, el resto sin cambios: ' + r.replace(/\n/g, ' '))
  await dlg(pc).locator('button:has-text("Cambiar 1 contraseña")').click(); await dlg(pc).locator('text=Contraseña cambiada').waitFor()
  await pc.screenshot({ path: `${SALIDA}/06_usuarios.png`, fullPage: true })
  await dlg(pc).locator('button:has-text("Cerrar")').click()
  await salir(pc); await pc.fill('#usuario', 'bodega'); await pc.fill('#clave', 'nueva12345'); await pc.click('button:has-text("Ingresar")'); await pc.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })
  ok(true, 'bodega entra con la contraseña nueva')
  // Deja la contraseña de prueba como estaba (el simulador la recuerda para las otras pruebas)
  await salir(pc); await ingresar(pc, 'admin'); await pc.goto(BASE + '#/maestros/usuarios')
  await pc.fill('input[aria-label="Buscar usuario"]', 'Luis Bodega'); await pc.waitForFunction(() => document.querySelectorAll('tbody tr').length === 1)
  await pc.click('tbody tr button[title="Cambiar contraseña"]'); await dlg(pc).locator('input').fill('prueba123'); await dlg(pc).locator('button:has-text("Guardar")').click()
  await pc.waitForSelector('text=Contraseña cambiada')

  ok(!errores.length, 'sin errores en la página: ' + errores.join(' | '))
  await nav.close(); console.log('PRUEBA 042 (navegador) OK')
})().catch(async e => { console.error(e); try { await globalThis.pc.screenshot({ path: '/tmp/capturas_042/error.png', fullPage: true }) } catch { /* */ } process.exit(1) })
