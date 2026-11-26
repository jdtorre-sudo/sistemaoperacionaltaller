/* eslint-disable @typescript-eslint/no-explicit-any */
// Reportes del kardex en Excel y PDF, con las mismas hojas, columnas y secciones de kardex_bodega.html.
import * as XLSX from 'xlsx'
import { cierreStats, curMonth, despachosMes, monthEnd, prevData, repCompData, repInvData, repetidos, r2, saldos, sal0, SIS, SISN, tomaStats, valTxt, vehInfo, type Foto } from './motor'
import { fD, fM, fN, nombreMes } from './inventario'
import { hoyISO } from './formato'
import { supabase, ok } from './supabase'

type R = any
const xd = (s?: string | null) => (s ? new Date(s + 'T00:00:00') : null)
const esc = (v: unknown) => v == null ? '' : String(v).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' } as Record<string, string>)[c])

export function hoja(cab: string[], filas: unknown[][]) {
  const ws = XLSX.utils.aoa_to_sheet([cab, ...filas], { cellDates: true })
  ws['!cols'] = cab.map(h => ({ wch: Math.min(45, Math.max(10, String(h).length + 2)) }))
  ws['!autofilter'] = { ref: XLSX.utils.encode_range({ s: { r: 0, c: 0 }, e: { r: filas.length, c: cab.length - 1 } }) }
  return ws
}

// ------------------------------------------------------------------ PDF (ventana de impresión, como el kardex)
export function printDoc(titulo: string, html: string, usuario = '', origen = 'Kardex de bodega') {
  const w = window.open('', '_blank')
  if (!w) { alert('El navegador bloqueó la ventana. Permita ventanas emergentes para esta página.'); return }
  w.document.write(`<!doctype html><html lang="es"><head><meta charset="utf-8"><title>${esc(titulo)}</title><style>
   @page{size:A4 landscape;margin:12mm}body{font:10.5px/1.35 Inter,"Segoe UI",Arial,sans-serif;color:#1d2433;margin:0}
   h1{font-size:18px;margin:0;color:#0f172a}h2{font-size:13.5px;margin:16px 0 6px;border-bottom:2px solid #e01e4b;padding-bottom:3px;color:#0f172a;break-after:avoid}
   .hd{display:flex;justify-content:space-between;align-items:flex-end;border-bottom:1px solid #ccc;padding-bottom:6px;margin-bottom:8px}.mute{color:#5d6678}
   table{border-collapse:collapse;width:100%;margin-bottom:6px}th,td{border:1px solid #d9dde4;padding:3px 5px;text-align:left;vertical-align:top}th{background:#eef2f5;font-size:9.5px;text-transform:uppercase}
   td.n,th.n{text-align:right;font-variant-numeric:tabular-nums}tr{break-inside:avoid}.kp{display:grid;grid-template-columns:repeat(6,1fr);gap:6px;margin:6px 0}.kp div{border:1px solid #d9dde4;border-radius:6px;padding:6px}.kp b{display:block;font-size:15px}.neg{color:#b42318}
   .np{margin:10px 0}@media print{.np{display:none}}</style></head><body>
   <div class="np"><button onclick="print()" style="padding:6px 14px;font-size:13px">🖨 Imprimir / Guardar como PDF</button> <span class="mute">En el diálogo elija “Guardar como PDF”.</span></div>
   <div class="hd"><div><h1>${esc(titulo)}</h1><div class="mute">Distrilógico · ${esc(origen)} · generado el ${new Date().toLocaleString('es-EC')}${usuario ? ' por ' + esc(usuario) : ''}</div></div><img src="${location.origin}/logo.png" alt="Distrilógico" style="height:38px"></div>${html}
   <script>setTimeout(()=>print(),400)<\/script></body></html>`)
  w.document.close()
}
const tH = (heads: string[], rows: unknown[][], num: number[] = []) => `<table><thead><tr>${heads.map((h, i) => `<th class="${num.includes(i) ? 'n' : ''}">${esc(h)}</th>`).join('')}</tr></thead><tbody>${rows.map(r => `<tr>${r.map((c, i) => `<td class="${num.includes(i) ? 'n' : ''}">${c ?? ''}</td>`).join('')}</tr>`).join('') || `<tr><td colspan="${heads.length}" class="mute">Sin datos</td></tr>`}</tbody></table>`
const kpH = (arr: [string, string][]) => `<div class="kp">${arr.map(([k, v]) => `<div><span class="mute">${esc(k)}</span><b>${v}</b></div>`).join('')}</div>`

export interface Periodo { desde: string; hasta: string; label: string; sis?: string[]; movil?: string }

// ------------------------------------------------------------------ Reporte de gestión de inventario
export function repInvExcel(F: Foto, p: Periodo) {
  const R = repInvData(F, p), k = R.k, wb = XLSX.utils.book_new(), I = F.items
  const res = [['REPORTE DE GESTIÓN DE INVENTARIO', p.label], ['Generado', new Date().toLocaleString('es-EC')], [], ['INDICADOR', 'VALOR'],
    ['Valor inventario contable al ' + fD(p.hasta), r2(R.valor)], ['Artículos (contables / extracontables)', R.items.filter((i: R) => i.tipo === 'CONTABLE').length + ' / ' + R.items.filter((i: R) => i.tipo !== 'CONTABLE').length],
    ['Entradas: líneas', k.entL], ['Entradas: unidades', k.entU], ['Entradas: valor contable', r2(k.entV)], ['Salidas: líneas', k.salL], ['Salidas: unidades', k.salU], ['Salidas: valor contable', r2(k.salV)],
    ['Despachos (OT/móvil por día)', k.desp], ['Móviles atendidos', k.mov], ['Salidas contables sin S3: líneas', k.sinS3.length], ['Salidas contables sin S3: valor', r2(k.sinS3V)],
    ['Ajustes de saldo: líneas', k.ajN], ['Ajustes de saldo: valor neto', r2(k.ajV)], ['Artículos en negativo', R.neg.length], ['Artículos bajo mínimo', R.bajo.length], ['Contables sin movimiento 60+ días', R.sm.length], ['Valor inmovilizado 60+ días', r2(R.sm.reduce((a: number, o: R) => a + o.valor, 0))]]
  const ws = XLSX.utils.aoa_to_sheet(res); ws['!cols'] = [{ wch: 42 }, { wch: 22 }]; XLSX.utils.book_append_sheet(wb, ws, 'RESUMEN')
  XLSX.utils.book_append_sheet(wb, hoja(['CÓDIGO', 'ARTÍCULO', 'SALDO AL ' + fD(p.hasta), 'COSTO', 'VALOR'], R.saldoV.map((o: R) => [o.it.cod, o.it.art, o.s, o.it.costo, r2(o.v)])), 'SALDO VALORIZADO')
  XLSX.utils.book_append_sheet(wb, hoja(['CÓDIGO', 'ARTÍCULO', 'TIPO', 'CANTIDAD', 'DESPACHOS', 'MÓVILES', 'VALOR'], R.top.sort((a: R, b: R) => b.v - a.v || b.q - a.q).map((o: R) => [o.it.cod, o.it.art, o.it.tipo, o.q, o.d, o.mov, r2(o.v)])), 'CONSUMO POR ARTICULO')
  XLSX.utils.book_append_sheet(wb, hoja(['MÓVIL', 'DESPACHOS', 'LÍNEAS', 'VALOR'], R.porMovil.map((o: R) => [o.m, o.d, o.l, r2(o.v)])), 'CONSUMO POR MOVIL')
  XLSX.utils.book_append_sheet(wb, hoja(['FECHA', 'TIPO', 'CÓDIGO', 'ARTÍCULO', 'ENTRADA', 'SALIDA', 'COSTO', 'VALOR', 'OT', 'MÓVIL', 'S3', 'E2', 'PROVEEDOR', 'AJUSTE', 'OBSERVACIONES', 'REGISTRÓ'],
    [...R.movs].sort((a: R, b: R) => a.fecha.localeCompare(b.fecha)).map((m: R) => { const it = I.get(m.itemId) || {}; const c = it.tipo === 'CONTABLE' ? (it.costo || 0) : 0; return [xd(m.fecha), it.tipo, it.cod, it.art, m.ent || null, m.sal || null, c || null, r2(((m.ent || 0) + (m.sal || 0)) * c) || null, m.ot, m.movil, m.s3, m.e2, m.prov, m.ajuste || (m.ajusteMes ? 'CIERRE' : ''), m.obs, m.by] })), 'MOVIMIENTOS DEL PERIODO')
  XLSX.utils.book_append_sheet(wb, hoja(['CÓDIGO', 'ARTÍCULO', 'TIPO', 'SALDO'], R.neg.map((o: R) => [o.it.cod, o.it.art, o.it.tipo, o.s])), 'NEGATIVOS')
  XLSX.utils.book_append_sheet(wb, hoja(['CÓDIGO', 'ARTÍCULO', 'SALDO', 'VALOR', 'ÚLTIMO MOVIMIENTO'], R.sm.map((o: R) => [o.it.cod, o.it.art, o.saldo, r2(o.valor), xd(o.ult)])), 'SIN MOVIMIENTO 60 DIAS')
  XLSX.utils.book_append_sheet(wb, hoja(['MES', 'ESTADO', 'CONTABLES CONTADOS', 'CUADRAN', '% EXACTITUD', 'FALTANTES', 'SOBRANTES', 'VALOR NETO'], R.cierres.map((x: R) => [nombreMes(x.m), x.c?.estado || 'ABIERTO', x.st.C.contados, x.st.C.cuadra, x.st.C.contados ? x.st.C.cuadra / x.st.C.contados : null, x.st.C.falta, x.st.C.sobra, r2(x.st.C.valor)])), 'CUADRE MENSUAL')
  XLSX.utils.book_append_sheet(wb, hoja(['FECHA', 'CONTEO', 'ESTADO', 'RESPONSABLE', 'ARTÍCULOS', 'CONTADOS', 'CON DIFERENCIA', 'VALOR DIFERENCIA', 'APROBÓ'], R.tomas.map(({ t, s }: R) => [xd(t.fecha), t.nombre, t.estado, t.responsable, s.n, s.cont, s.dif, r2(s.val), t.aprobado_por])), 'CONTEOS')
  XLSX.writeFile(wb, 'REPORTE_GESTION_INVENTARIO_' + p.label.replace(/[^A-Za-z0-9]+/g, '_') + '.xlsx', { cellDates: true })
}
export function repInvPDF(F: Foto, p: Periodo, usuario?: string) {
  const R = repInvData(F, p), k = R.k
  let h = kpH([['Valor inventario contable', fM(R.valor)], ['Salidas (valor contable)', fM(k.salV)], ['Entradas (valor contable)', fM(k.entV)], ['Despachos', fN(k.desp)], ['Móviles atendidos', fN(k.mov)], ['Sin S3 (valor)', fM(k.sinS3V)]]) +
    kpH([['Líneas de salida', fN(k.salL)], ['Líneas de entrada', fN(k.entL)], ['Ajustes de saldo', fN(k.ajN) + ' · ' + fM(k.ajV)], ['En negativo', fN(R.neg.length)], ['Bajo mínimo', fN(R.bajo.length)], ['Sin movimiento 60+ días', fN(R.sm.length) + ' · ' + fM(R.sm.reduce((a: number, o: R) => a + o.valor, 0))]])
  const tv = R.top.filter((o: R) => o.it.tipo === 'CONTABLE').sort((a: R, b: R) => b.v - a.v).slice(0, 20)
  h += '<h2>Insumos contables de mayor valor</h2>' + tH(['Código', 'Artículo', 'Cantidad', 'Despachos', 'Móviles', 'Valor'], tv.map((o: R) => [esc(o.it.cod || ''), esc(o.it.art), fN(o.q), o.d, o.mov, fM(o.v)]), [2, 3, 4, 5])
  h += '<h2>Móviles con mayor consumo</h2>' + tH(['Móvil', 'Despachos', 'Líneas', 'Valor'], R.porMovil.slice(0, 20).map((o: R) => [`<b>${esc(o.m)}</b>`, o.d, o.l, fM(o.v)]), [1, 2, 3])
  h += '<h2>Cuadre mensual (físico vs sistema)</h2>' + tH(['Mes', 'Estado', 'Contados', 'Cuadran', '% exactitud', 'Faltantes', 'Sobrantes', 'Valor neto'], R.cierres.map((x: R) => [nombreMes(x.m), x.c?.estado || 'ABIERTO', x.st.C.contados, x.st.C.cuadra, x.st.C.contados ? fN(x.st.C.cuadra / x.st.C.contados * 100, 1) + '%' : '', x.st.C.falta, x.st.C.sobra, fM(x.st.C.valor)]), [2, 3, 4, 5, 6, 7])
  if (R.tomas.length) h += '<h2>Conteos del período</h2>' + tH(['Fecha', 'Conteo', 'Estado', 'Responsable', 'Artículos', 'Contados', 'Con diferencia', 'Valor dif.', 'Aprobó'], R.tomas.map(({ t, s }: R) => [fD(t.fecha), esc(t.nombre), t.estado, esc(t.responsable || ''), s.n, s.cont, s.dif, fM(s.val), esc(t.aprobado_por || '')]), [4, 5, 6, 7])
  h += '<h2>Artículos contables con saldo negativo</h2>' + tH(['Código', 'Artículo', 'Saldo'], R.neg.filter((o: R) => o.it.tipo === 'CONTABLE').slice(0, 40).map((o: R) => [esc(o.it.cod || ''), esc(o.it.art), `<span class="neg">${fN(o.s)}</span>`]), [2])
  h += '<h2>Inventario inmovilizado (contables sin movimiento 60+ días)</h2>' + tH(['Código', 'Artículo', 'Saldo', 'Valor', 'Último movimiento'], R.sm.slice(0, 30).map((o: R) => [esc(o.it.cod || ''), esc(o.it.art), fN(o.saldo), fM(o.valor), o.ult ? fD(o.ult) : 'sin movimientos']), [2, 3])
  h += '<p class="mute">El detalle completo (saldo valorizado de todos los artículos, movimientos del período, consumo por artículo y por móvil) está en el reporte en Excel.</p>'
  printDoc('Reporte de gestión de inventario — ' + p.label, h, usuario)
}

// ------------------------------------------------------------------ Reporte de componentes
export function repCompExcel(F: Foto, p: Periodo) {
  const R = repCompData(F, p), wb = XLSX.utils.book_new()
  XLSX.utils.book_append_sheet(wb, hoja(['SISTEMA', 'CAMBIOS', 'MOVILES', 'UNIDADES', 'COSTO', 'DIAS PROM ENTRE CAMBIOS', 'KM PROM ENTRE CAMBIOS', 'PREMATUROS', 'FALLAS'], R.res.map((x: R) => [x.s.n, x.n, x.mov, x.uds, r2(x.costo), x.avgD != null ? Math.round(x.avgD) : null, x.avgK != null ? Math.round(x.avgK) : null, x.prem, x.falla])), 'RESUMEN')
  XLSX.utils.book_append_sheet(wb, hoja(['FECHA', 'MOVIL', 'SISTEMA', 'DETALLE', 'KM', 'KM ESTIMADO', 'DIAS DESDE ANTERIOR', 'KM DESDE ANTERIOR', '% INTERVALO', 'VALIDACION', 'DESPACHADO', 'OT', 'COSTO', 'ORIGEN', 'NOTA'], R.evs.map((e: R) => [xd(e.fecha), e.movil, SISN(e.sis), e.det, e.km || null, e.kmEst || null, e.dDias, e.dKm, e.pct != null ? Math.round(e.pct) : null, valTxt(e), e.items.map((i: R) => i.q + ' x ' + i.art).join(' | '), e.ots.join(', '), r2(e.costo), e.origen, e.nota])), 'CAMBIOS')
  XLSX.utils.book_append_sheet(wb, hoja(['MOVIL', 'PLACA', ...R.sisL.map(s => s.n.toUpperCase()), 'TOTAL CAMBIOS', 'COSTO'], R.pivL.map((o: R) => [o.codigo, o.placa, ...R.sisL.map(s => o.c[s.id] || 0), o.n, r2(o.costo)])), 'POR MOVIL')
  XLSX.utils.book_append_sheet(wb, hoja(['SISTEMA', 'MOVIL', 'PLACA', 'TIPO', 'FECHA ULTIMO', 'KM ULTIMO', 'RECORRIDO', 'KM FALTANTES', 'PROM KM/DIA', 'FECHA PROYECTADA', 'DIAS RESTANTES', 'ESTADO', '# CAMBIOS', 'COSTO TOTAL'], R.estado.map(({ s, r }: R) => [s.n, r.codigo, r.placa, r.tipo, xd(r.fechaUlt), r.kmUlt, r.recorrido, r.faltan, r.prom != null ? r2(r.prom) : null, xd(r.fechaProy), r.bajo ? 'Bajo uso' : r.dias, r.estado, r.n, r2(r.costo)])), 'ESTADO ACTUAL')
  XLSX.writeFile(wb, 'REPORTE_COMPONENTES_' + (p.movil ? p.movil + '_' : '') + p.label.replace(/[^A-Za-z0-9]+/g, '_') + '.xlsx', { cellDates: true })
}
export function repCompPDF(F: Foto, p: Periodo, usuario?: string) {
  const R = repCompData(F, p); const tit = 'Registro de componentes — ' + p.label + (p.movil ? ' — ' + (vehInfo(p.movil, prevData(F).F).codigo || p.movil) : '')
  const tot = R.res.reduce((a: number, x: R) => a + x.n, 0), cos = R.res.reduce((a: number, x: R) => a + x.costo, 0)
  let h = kpH([['Cambios', fN(tot)], ['Móviles', fN(R.pivL.length)], ['Costo (contables)', fM(cos)], ['Prematuros', fN(R.res.reduce((a: number, x: R) => a + x.prem, 0))], ['Fallas llantas', fN(R.res.reduce((a: number, x: R) => a + x.falla, 0))], ['Período', esc(p.label)]])
  h += '<h2>Resumen por sistema</h2>' + tH(['Sistema', 'Cambios', 'Móviles', 'Unidades', 'Días prom.', 'Km prom.', 'Prematuros', 'Fallas', 'Costo'], R.res.map((x: R) => [esc(x.s.n), fN(x.n), fN(x.mov), fN(x.uds), fN(x.avgD, 0), fN(x.avgK, 0), fN(x.prem), fN(x.falla), fM(x.costo)]), [1, 2, 3, 4, 5, 6, 7, 8])
  if (!p.movil) h += '<h2>Cambios por móvil</h2>' + tH(['Móvil', 'Placa', ...R.sisL.map(s => s.n), 'Total', 'Costo'], R.pivL.map((o: R) => [`<b>${esc(o.codigo)}</b>`, esc(o.placa || ''), ...R.sisL.map(s => o.c[s.id] || ''), o.n, fM(o.costo)]), [...R.sisL.map((_, i) => i + 2), R.sisL.length + 2, R.sisL.length + 3])
  h += '<h2>Detalle de cambios</h2>' + tH(['Fecha', 'Móvil', 'Sistema', 'Detalle', 'Km', 'Días desde ant.', 'Km desde ant.', 'Validación', 'Despachado', 'OT', 'Costo'], R.evs.map((e: R) => [fD(e.fecha), esc(e.movil), esc(SISN(e.sis)), esc(e.det), e.km ? fN(e.km, 0) : e.kmEst ? fN(e.kmEst, 0) + ' est.' : '', fN(e.dDias, 0), fN(e.dKm, 0), e.prem || e.falla || e.kmErr ? `<span class="neg">${valTxt(e)}</span>` : valTxt(e), esc(e.items.map((i: R) => fN(i.q) + ' × ' + i.art).join(' | ')), esc(e.ots.join(', ')), fM(e.costo)]), [4, 5, 6, 10])
  const est = R.estado.filter((x: R) => p.movil || ['VENCIDO', 'PRÓXIMO'].includes(x.r.estado))
  h += `<h2>${p.movil ? 'Estado actual y próximo cambio' : 'Vencidos y próximos (estado actual)'}</h2>` + tH(['Sistema', 'Móvil', 'Último cambio', 'Km último', 'Km faltantes', 'Prom. km/día', 'Fecha proyectada', 'Estado'], est.map(({ s, r }: R) => [esc(s.n), esc(r.codigo), fD(r.fechaUlt), fN(r.kmUlt, 0), fN(r.faltan, 0), fN(r.prom, 1), r.bajo ? 'Bajo uso' : fD(r.fechaProy), r.estado === 'VENCIDO' ? `<span class="neg">${r.estado}</span>` : r.estado]), [3, 4, 5])
  printDoc(tit, h, usuario)
}

// ------------------------------------------------------------------ Cuadre mensual (Exportar cuadre)
function hojaCierre(rows: R[]) {
  return hoja(['CÓDIGO', 'ARTÍCULO', 'TIPO', 'SALDO CALCULADO (KARDEX)', 'SALDO SISTEMA', 'CONTEO FÍSICO', 'DIFERENCIA', '% DIF.', 'ESTADO', 'DIF. VS KARDEX', 'COSTO', 'VALOR A AJUSTAR', 'CRITERIO A TOMAR', 'NOTA 1', 'DIAGNÓSTICO', 'OBSERVACIÓN'],
    rows.map(r => [r.cod, r.art, r.tipo, r.calc, r.sist, r.fis, r.dif, r.pct, r.estado, r.difCalc, r.costo, r.valor != null ? r2(r.valor) : null, r.crit, r.nota, r.diag, r.obs]))
}
export function exportCierre(F: Foto, mes: string) {
  const { rows, C, E } = cierreStats(F, mes), wb = XLSX.utils.book_new()
  const res = [['CUADRE MENSUAL', nombreMes(mes)], ['Estado', F.cierres.get(mes)?.estado || 'ABIERTO'], [], ['', 'CONTABLES (físico vs sistema)', 'EXTRACONTABLES (físico vs kardex)'], ['Artículos', C.total, E.total], ['Contados', C.contados, E.contados], ['Cuadran', C.cuadra, E.cuadra], ['Faltantes', C.falta, E.falta], ['Sobrantes', C.sobra, E.sobra], ['% exactitud', C.contados ? C.cuadra / C.contados : null, E.contados ? E.cuadra / E.contados : null], ['Valor faltante', r2(C.vFalta), r2(E.vFalta)], ['Valor sobrante', r2(C.vSobra), r2(E.vSobra)], ['Valor neto', r2(C.valor), r2(E.valor)]]
  const ws = XLSX.utils.aoa_to_sheet(res); ws['!cols'] = [{ wch: 22 }, { wch: 32 }, { wch: 34 }]
  XLSX.utils.book_append_sheet(wb, ws, 'RESUMEN')
  XLSX.utils.book_append_sheet(wb, hojaCierre(rows.filter(r => r.tipo === 'CONTABLE' && r.fis != null && r.dif)), 'AJUSTES EN SISTEMA')
  XLSX.utils.book_append_sheet(wb, hojaCierre(rows.filter(r => r.fis != null && r.difCalc)), 'AJUSTES EN KARDEX')
  XLSX.utils.book_append_sheet(wb, hojaCierre(rows.filter(r => r.tipo === 'CONTABLE')), 'CONTABLES')
  XLSX.utils.book_append_sheet(wb, hojaCierre(rows.filter(r => r.tipo !== 'CONTABLE')), 'EXTRACONTABLES')
  XLSX.writeFile(wb, 'CUADRE_' + mes + '.xlsx')
}

// ------------------------------------------------------------------ Exportación general (todas las hojas del kardex)
export async function exportarTodo(F: Foto, mesCierre = curMonth(), mesResumen = curMonth(), costos = true) {
  const I = F.items, S = saldos(F), wb = XLSX.utils.book_new()
  const inicial: R[] = []
  for (let d = 0; ; d += 1000) { const r = ok(await supabase.from('v_saldo_inicial').select('*').order('nombre').range(d, d + 999)) as R[]; inicial.push(...r); if (r.length < 1000) break }
  XLSX.utils.book_append_sheet(wb, hoja(['CÓDIGO', 'ARTÍCULO', 'TIPO', 'SALDO SIST AL CORTE', 'CONTEO INICIAL FISICO', 'DIFERENCIA', 'OBSERVACIONES', 'FECHA CREACION', ...(costos ? ['COSTO', 'VALOR A AJUSTAR'] : []), 'CRITERIO A TOMAR', 'NOTA 1', 'CONTEO STEVEN'],
    inicial.map(r => [r.codigo, r.nombre, r.tipo, num(r.saldo_sistema), num(r.conteo_fisico), num(r.diferencia), r.observacion, xd(r.fecha_creacion), ...(costos ? [num(r.costo), num(r.valor_ajustar)] : []), r.criterio, r.nota, num(r.conteo_steven)])), 'SALDO INICIAL 1-AGO')
  const mv = [...F.movs].sort((a, b) => (a.fecha || '').localeCompare(b.fecha || ''))
  XLSX.utils.book_append_sheet(wb, hoja(['E2', 'S3', '# FACT/G REM/ETC', 'PROVEEDOR', 'FECHA', 'TIPO', 'CÓDIGO / NOMBRE', 'ARTÍCULO', 'ENTRADA', 'SALIDA', 'SALDO ACTUAL DE ARTICULO', 'OT / REFERENCIA', 'MOVIL', 'DESCRIPCION LLANTA', 'KILOMETRAJE MOVIL', 'MOTIVO CAMBIO LLANTA', 'CAMBIO KIT DE EMBRAGUE', 'CAMBIO DE FRENOS', 'CAMBIO DE ACEITE', 'TRABAJO INYECCION', 'OBSERVACIONES', 'REGISTRÓ'],
    mv.map(m => { const it = I.get(m.itemId) || {}; return [m.e2, m.s3, m.fact, m.prov, xd(m.fecha), it.tipo, it.cod || it.art, it.art, m.ent || null, m.sal || null, (S.get(m.itemId) || sal0).saldo, m.ot, m.movil, m.llanta, m.km, m.motivo, m.kit, m.frenos, m.aceite, m.inyeccion, m.obs, m.by] })), 'MOVIMIENTOS')
  XLSX.utils.book_append_sheet(wb, hoja(['STATUS COD', 'CÓDIGO', 'ARTÍCULO', 'TIPO', 'SALDO INICIAL', 'ENTRADAS', 'SALIDAS', 'SALDO ACTUAL', 'ESTADO', 'MAXIMO', 'MINIMO', 'COSTO', 'VALOR'],
    [...I.values()].map(it => { const s = S.get(it.id) || sal0; return [F.iniStatus.get(it.id) || '', it.cod, it.art, it.tipo, s.ini, s.ent, s.sal, s.saldo, s.saldo < 0 ? '⚠ NEGATIVO' : s.saldo === 0 ? 'SIN STOCK' : 'OK', it.max, it.min, it.costo, r2(s.saldo * (it.costo || 0))] })), 'SALDO ACTUAL')
  XLSX.utils.book_append_sheet(wb, hojaCierre(cierreStats(F, mesCierre).rows), 'COMPARACIÓN MENSUAL')
  const dias = (r: R) => { if (!r.fecha_solicitud) return null; const a = new Date(r.fecha_solicitud), b = r.fecha_recibido ? new Date(r.fecha_recibido) : new Date(); return Math.round((b.getTime() - a.getTime()) / 864e5) }
  XLSX.utils.book_append_sheet(wb, hoja(['FECHA SOLICITUD', 'RUBRO', 'CANTIDAD', 'DP', 'SOLICITANTE', 'OBSERVACION BODEGA', 'PROV 1', 'PRECIO PROV 1', 'PROV 2', 'PRECIO PROV 2', 'PROV 3', 'PRECIO PROV 3', 'STATUS', 'FECHA RECIBIDO', 'OBSERVACIONES', 'DIAS DESDE SOLICITUD', 'COSTO APROX', 'GASTO APROX'],
    F.compras.map(r => [xd(r.fecha_solicitud), r.rubro, num(r.cantidad), r.destino, r.solicitante, r.obs_bodega, r.proveedor1, num(r.precio1), r.proveedor2, num(r.precio2), r.proveedor3, num(r.precio3), r.estado, xd(r.fecha_recibido), r.observacion, dias(r), num(r.costo_aprox), num(r.gasto_aprox)])), 'COMPRAS')
  XLSX.utils.book_append_sheet(wb, hoja(['FECHA', 'HERRAMIENTA PRESTADA', 'TECNICO', 'ESTADO', 'COMENTARIO'], F.herr.map(r => [xd(r.fecha), r.herramienta, r.tecnico, r.estado, r.comentario])), 'HERRAMIENTAS')
  XLSX.utils.book_append_sheet(wb, hoja(['FECHA', 'UNIDAD', 'SOLICITANTE', 'CHOFER', 'ACTA', 'CORREO DSCTO', 'INSUMO', 'NOMBRE COORDINADOR'], F.perdidas.map(r => [xd(r.fecha), r.unidad, r.solicitante, r.chofer, r.acta, r.correo, r.insumo, r.coordinador])), 'PERDIDA DE INSUMOS')
  const D = prevData(F)
  XLSX.utils.book_append_sheet(wb, hoja(['MOVIL', 'SISTEMA', 'FECHA DEL CAMBIO', 'KM DEL CAMBIO', 'KM ESTIMADO', 'DETALLE', 'DIAS DESDE ANTERIOR', 'KM DESDE ANTERIOR', '% INTERVALO', 'VALIDACION', 'DESPACHADO', 'COSTO', 'ORIGEN', 'NOTA'],
    [...D.allEv].sort((x: R, y: R) => x.fecha.localeCompare(y.fecha)).map((e: R) => [e.movil, SISN(e.sis), xd(e.fecha), e.km || null, e.kmEst || null, e.det, e.dDias, e.dKm, e.pct != null ? Math.round(e.pct) : null, e.prem ? 'PREMATURO' : e.kmErr ? 'KM MENOR AL ANTERIOR' : e.falla ? 'FALLA' : e.dDias == null ? 'Primer registro' : 'OK', e.items.map((i: R) => i.q + ' x ' + i.art).join(' | '), r2(e.costo), e.origen, e.nota])), 'PREVENTIVOS HISTORIAL')
  const m: unknown[][] = []; for (const sd of SIS) for (const r of D.mat[sd.id]) m.push([sd.n, r.codigo, r.placa, r.tipo, xd(r.fechaUlt), r.kmUlt, r.recorrido, r.kmProx, r.kmAct, r.faltan, r.prom != null ? r2(r.prom) : null, r.bajo ? 'Bajo uso' : r.dias, xd(r.fechaProy), r.estado, r.n, r.prem, r2(r.costo)])
  XLSX.utils.book_append_sheet(wb, hoja(['SISTEMA', 'MOVIL', 'PLACA', 'TIPO', 'FECHA ULTIMO', 'KM ULTIMO', 'RECORRIDO', 'KM PROX', 'KM ACTUAL', 'KM FALTANTES', 'PROM KM/DIA', 'DIAS RESTANTES', 'FECHA PROYECTADA', 'ESTADO', '# CAMBIOS', 'PREMATUROS', 'COSTO'], m), 'PREVENTIVOS MATRIZ')
  XLSX.utils.book_append_sheet(wb, hoja(['MOVIL', 'CODIGO', 'ARTICULO', 'TIPO', 'VECES', 'CANTIDAD', 'MIN DIAS ENTRE DESPACHOS', 'FECHAS', 'OTS', 'VALOR'],
    repetidos(F, mesResumen + '-01', monthEnd(mesResumen), 2).map(r => [r.movil, r.cod, r.art, r.tipo, r.veces, r.cant, r.gap, r.fechasL.join(' · '), r.ots.join(', '), r2(r.val)])), 'DESPACHOS REPETIDOS ' + mesResumen)
  const Dm = despachosMes(F, mesResumen)
  XLSX.utils.book_append_sheet(wb, hoja(['FECHA', 'DESPACHOS', 'LINEAS', 'MOVILES', 'VALOR'], Dm.days.map((o: R) => [xd(o.d), o.desp.size, o.lin, o.mov.size, r2(o.val)])), 'DESPACHOS POR DIA ' + mesResumen)
  XLSX.utils.book_append_sheet(wb, hoja(['FECHA', 'CONTEO', 'ESTADO', 'RESPONSABLE', 'ARTÍCULOS', 'CONTADOS', 'CON DIFERENCIA', 'APROBÓ'], F.tomas.map(t => { const s = tomaStats(F, t); return [xd(t.fecha), t.nombre, t.estado, t.responsable, s.n, s.cont, s.dif, t.aprobado_por] })), 'CONTEOS')
  XLSX.writeFile(wb, 'KARDEX_INVENTARIO_' + hoyISO() + '.xlsx', { cellDates: true })
}
const num = (v: unknown) => (v === null || v === undefined || v === '' ? null : Number(v))
