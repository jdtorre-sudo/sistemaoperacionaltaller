/* eslint-disable @typescript-eslint/no-explicit-any */
// Tableros y reportes: períodos, lectura de indicadores y exportación genérica a Excel y PDF.
import * as XLSX from 'xlsx'
import { hm, hoyISO } from './formato'
import { inicioSemana, periodoProduccion, rpc, sumar } from './personal'
import { hoja, printDoc } from './reportesKardex'

export type ModoPeriodo = 'dia' | 'semana' | 'periodo' | 'mes' | 'rango'
export interface Periodo { desde: string; hasta: string; label: string }
const MESES = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre']
export const fCorta = (f: string) => `${Number(f.slice(8))} ${MESES[Number(f.slice(5, 7)) - 1].slice(0, 3)}`
export const fLarga = (f: string) => `${Number(f.slice(8))} de ${MESES[Number(f.slice(5, 7)) - 1]} de ${f.slice(0, 4)}`

export function calcularPeriodo(modo: ModoPeriodo, ref = hoyISO(), corte = 24, hasta?: string): Periodo {
  if (modo === 'dia') return { desde: ref, hasta: ref, label: fLarga(ref) }
  if (modo === 'semana') { const d = inicioSemana(ref), h = sumar(d, 6); return { desde: d, hasta: h, label: `Semana del ${fCorta(d)} al ${fCorta(h)} ${h.slice(0, 4)}` } }
  if (modo === 'mes') {
    const d = ref.slice(0, 8) + '01', [y, m] = ref.split('-').map(Number), h = `${ref.slice(0, 8)}${String(new Date(y, m, 0).getDate()).padStart(2, '0')}`
    return { desde: d, hasta: h, label: `${MESES[m - 1][0].toUpperCase() + MESES[m - 1].slice(1)} ${y}` }
  }
  if (modo === 'rango') { const h = hasta && hasta >= ref ? hasta : ref; return { desde: ref, hasta: h, label: `Del ${fCorta(ref)} al ${fCorta(h)} ${h.slice(0, 4)}` } }
  const [d, h] = periodoProduccion(ref, corte)
  return { desde: d, hasta: h, label: `Período ${fCorta(d)} – ${fCorta(h)} ${h.slice(0, 4)}` }
}

export const leer = <T = any>(fn: string, args: Record<string, unknown>) => rpc(fn, args) as Promise<T>

// ------------------------------------------------------------------ exportación genérica
export interface Seccion { titulo: string; cab: string[]; filas: unknown[][]; num?: number[] }
export type Kpi = [string, string | number]

/** Libro de Excel: hoja RESUMEN con los indicadores y una hoja por sección. */
export function exportarExcel(archivo: string, titulo: string, periodo: string, kpis: Kpi[], secciones: Seccion[]) {
  const wb = XLSX.utils.book_new()
  const res = [[titulo, periodo], ['Generado', new Date().toLocaleString('es-EC')], [], ['INDICADOR', 'VALOR'], ...kpis]
  const ws = XLSX.utils.aoa_to_sheet(res); ws['!cols'] = [{ wch: 44 }, { wch: 26 }]; XLSX.utils.book_append_sheet(wb, ws, 'RESUMEN')
  const usados = new Set<string>(['RESUMEN'])
  for (const s of secciones) {
    let n = s.titulo.toUpperCase().replace(/[\\/?*[\]:]/g, ' ').slice(0, 28).trim(), i = 2
    while (usados.has(n)) n = n.slice(0, 26) + ' ' + i++
    usados.add(n); XLSX.utils.book_append_sheet(wb, hoja(s.cab, s.filas), n)
  }
  XLSX.writeFile(wb, archivo.replace(/[^\w.-]+/g, '_') + '.xlsx')
}

const esc = (v: unknown) => v == null ? '' : String(v).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' } as Record<string, string>)[c])
const celda = (v: unknown) => typeof v === 'number' ? v.toLocaleString('es-EC', { maximumFractionDigits: 2 }) : esc(v)

/** PDF por la ventana de impresión (mismo formato que los reportes del kardex). */
export function exportarPDF(titulo: string, periodo: string, kpis: Kpi[], secciones: Seccion[], usuario = '') {
  const kp = kpis.length ? `<div class="kp">${kpis.map(([k, v]) => `<div><span class="mute">${esc(k)}</span><b>${typeof v === 'number' && /hora/i.test(k) ? hm(v) : celda(v)}</b></div>`).join('')}</div>` : ''
  const tablas = secciones.map(s => `<h2>${esc(s.titulo)}</h2><table><thead><tr>${s.cab.map((h, i) => `<th class="${s.num?.includes(i) ? 'n' : ''}">${esc(h)}</th>`).join('')}</tr></thead><tbody>${
    s.filas.map(f => `<tr>${f.map((c, i) => `<td class="${s.num?.includes(i) ? 'n' : ''}">${typeof c === 'number' && /hora|\(h\)/i.test(s.cab[i]) ? hm(c) : celda(c)}</td>`).join('')}</tr>`).join('') || `<tr><td colspan="${s.cab.length}" class="mute">Sin datos</td></tr>`}</tbody></table>`).join('')
  printDoc(titulo, `<p class="mute"><b>${esc(periodo)}</b></p>${kp}${tablas}`, usuario, 'Tableros y reportes del taller')
}
