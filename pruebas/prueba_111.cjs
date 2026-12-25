// Prueba 111: importar OT cerradas del Innova (datos inventados). Antes: reiniciar_bd.sh. Arma un Excel con el mismo formato del Innova.
let chromium
try { ({ chromium } = require('playwright')) } catch { ({ chromium } = require('/opt/node-tools/node_modules/playwright')) }
const XLSX = require('xlsx'); const fs = require('fs'); const os = require('os'); const path = require('path'); const { execSync } = require('child_process')
const BASE = 'http://localhost:5173/'
const ok = (cond, texto) => { if (!cond) throw new Error('FALLÓ: ' + texto); console.log('✓ ' + texto) }
const sql = q => execSync(`psql -h /tmp/pgtest -p 55432 -U postgres -d taller -Atq -c "${q}"`).toString().trim()
const dia = (d, h) => (Date.UTC(2026, 11, d, h, 0, 0) / 86400000) + 25569   // fecha de Excel, hora local
const hm = (h, m) => (h * 60 + m) / 1440
// Encabezados como los trae el Innova (con saltos de línea dentro)
const cab = ['ORDEN', 'ASE_x000a_SOR', 'FECHA _x000a_OT', 'FECHA CIERRE', 'DISCO', 'COD CHOFER', 'COD _x000a_BAHIA', 'PAR_x000a_ADO', 'HORA_x000a_ENTREG', 'CODIGO', 'DESCRIPCION', 'CANT', 'PRECIO', 'TOTAL',
  'TEC', 'TECNICO', 'FECHA_x000a_EMPIEZA', 'THORA NOMINAL', 'HORA_x000a_INICIO', 'HORA_x000a_FINAL', 'HORA_x000a_REAL', '%_x000a_PORC', 'EST_x000a_ADO', 'STA_x000a_TUS']
const l = (o, ap, ci, disco, cod, desc, total, tec, nom, h, est = 'C') => [o, 'ZZ', ap, ci, disco, '9999', 'B1', 'N', null, cod, desc, 1, total, total, tec, nom, ap, h, null, null, 0, 100, est, '']
const filas = [cab,
  ['TIPO ORDEN :', 'N', 'NORMAL'],
  l(9001, dia(3, 8), dia(3, 12), 'DC001', '01141', 'REVISION DE MOTOR POR NO ENCENDIDO', 0, 'ZTEC1', 'TECNICO INVENTADO UNO', hm(1, 30)),
  l(9001, dia(3, 8), dia(3, 12), 'DC001', '77777', 'TRABAJO RARO DEL INNOVA', 12.5, 'ZTEC2', 'OTRO INVENTADO', hm(0, 45)),
  l(9002, dia(4, 9), dia(5, 10), 'DC-0003', '', 'REVISION DE TESTIGO DE TABLERO ENCENDIDO', 0, 'ZTEC1', 'TECNICO INVENTADO UNO', hm(0, 20), 'A'),
  l(9003, dia(6, 9), dia(6, 11), 'NOEXISTE9', '00059', 'X', 0, 'ZTEC1', 'TECNICO INVENTADO UNO', hm(1, 0)),
  l(9004, dia(6, 9), null, 'DC007', '00059', 'X', 0, 'ZTEC1', 'TECNICO INVENTADO UNO', hm(1, 0)),
  ['TIPO ORDEN :', '1', 'SOLDADURA'],
  l(9005, dia(7, 8), dia(7, 15), 'DC014', '55555', 'SOLDAR BASE DE GUARDACHOQUE', 30, 'ZTEC2', 'OTRO INVENTADO', hm(2, 0)),
  [null, 99999.9], ['TOTAL', null]]
const carpeta = fs.mkdtempSync(path.join(os.tmpdir(), 'inn-')); const archivo = path.join(carpeta, 'trabajos_innova.xlsx')
const wb = XLSX.utils.book_new(); XLSX.utils.book_append_sheet(wb, XLSX.utils.aoa_to_sheet(filas), 'Sheet1'); XLSX.writeFile(wb, archivo)
;(async () => {
  const tec = sql("select id from tecnicos where activo and tipo_personal is distinct from 'administrativo' order by codigo limit 1")
  const nav = await chromium.launch(); const errores = []
  const p = await (await nav.newContext({ viewport: { width: 1400, height: 900 } })).newPage()
  p.on('pageerror', e => errores.push(String(e)))
  await p.goto(BASE); await p.waitForSelector('#usuario'); await p.fill('#usuario', 'admin'); await p.fill('#clave', 'prueba123'); await p.click('button:has-text("Ingresar")')
  await p.waitForSelector('text=Cápsulas de navegación', { state: 'attached' })
  await p.goto(BASE + '#/maestros/innova'); await p.waitForSelector('[data-importar-innova]')
  await p.setInputFiles('[data-archivo-innova]', archivo)
  await p.waitForSelector('[data-previa-innova]', { timeout: 30000 })
  ok(await p.locator('[data-a-importar]').innerText() === '3', 'vista previa: 3 OT listas (una sin carro y una abierta quedan fuera)')
  ok((await p.locator('[data-sin-carro]').innerText()).includes('NOEXISTE9'), 'avisa la unidad que no existe')
  ok(await p.locator('[data-tec-innova]').count() === 2, 'muestra los 2 códigos de técnico del Innova')
  ok(sql("select count(*) from ordenes_trabajo where numero like 'INN-%'") === '0', 'la vista previa no guarda nada')
  await p.selectOption('[data-tec-innova="ZTEC1"] select', tec)
  await p.click('[data-importar]'); await p.waitForSelector('[data-resultado-innova]', { timeout: 60000 })
  ok(sql("select count(*) from ordenes_trabajo where numero like 'INN-%' and estado='entregado'") === '3', 'entran 3 OT entregadas con número INN-')
  ok(sql("select to_char(fecha_cierre at time zone 'America/Guayaquil','YYYY-MM-DD HH24:MI') from ordenes_trabajo where numero='INN-9001'") === '2026-12-03 12:00', 'respeta la fecha de cierre del Innova')
  ok(sql("select string_agg(t.horas_estandar::text||'/'||t.estado, ',' order by o.numero, t.numero_linea) from ot_trabajos t join ordenes_trabajo o on o.id=t.orden_trabajo_id where o.numero in ('INN-9001','INN-9002')") === '1.50/terminado,0.75/terminado,0.33/no_realizado', 'horas nominales del Innova y línea abierta (A) como no realizada')
  ok(sql("select count(*) from ot_trabajos t join ordenes_trabajo o on o.id=t.orden_trabajo_id join intervenciones i on i.id=t.intervencion_id join sistemas s on s.id=i.sistema_id where o.numero like 'INN-%' and s.nombre='Histórico Innova' and not s.activo") === '2', 'los 2 trabajos sin igual van al Histórico Innova oculto')
  ok(sql("select count(*) from ot_trabajos t join ordenes_trabajo o on o.id=t.orden_trabajo_id where o.numero='INN-9001' and to_char(t.terminado_en at time zone 'America/Guayaquil','DD HH24')='03 12'") === '2', 'los trabajos quedan terminados en la fecha de cierre')
  ok(sql("select count(*) from ot_trabajo_tecnicos x join ot_trabajos t on t.id=x.trabajo_id join ordenes_trabajo o on o.id=t.orden_trabajo_id where o.numero like 'INN-%' and x.tecnico_id='" + tec + "'") === '2', 'las líneas de ZTEC1 quedan con el técnico elegido')
  ok(sql("select tecnico_id from innova_tecnicos where codigo='ZTEC1'") === tec, 'el sistema recuerda la equivalencia del técnico')
  ok(sql("select observacion from ot_trabajos t join ordenes_trabajo o on o.id=t.orden_trabajo_id where o.numero='INN-9005'").includes('precio de referencia $30.00'), 'el precio queda solo como referencia')
  // otra vez el mismo archivo: no duplica
  await p.setInputFiles('[data-archivo-innova]', archivo); await p.waitForSelector('[data-previa-innova]', { timeout: 30000 })
  ok(await p.locator('[data-a-importar]').innerText() === '0', 'al subirlo otra vez no hay nada nuevo que importar')
  ok(await p.locator('[data-tec-innova="ZTEC1"] select').inputValue() === tec, 'propone el técnico elegido antes')
  ok(sql("select count(*) from ordenes_trabajo where numero like 'INN-%'") === '3', 'no se duplican OT')
  ok(errores.length === 0, 'sin errores en la página ' + errores.join(' | '))
  await nav.close(); fs.rmSync(carpeta, { recursive: true }); console.log('PRUEBA 111 OK')
})().catch(e => { console.error(e.message); process.exit(1) })
