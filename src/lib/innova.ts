// 111: lee el Excel "trabajos" que sale del Innova y lo convierte en líneas para importar.
// El archivo trae filas separadoras "TIPO ORDEN : 1 SOLDADURA" / "N NORMAL" y debajo una fila por trabajo y técnico.
import * as XLSX from 'xlsx'

export interface LineaInnova {
  orden: string; tipo: 'NORMAL' | 'SOLDADURA'; fecha_ot: string | null; fecha_cierre: string | null; disco: string; chofer: string; asesor: string
  codigo: string; descripcion: string; cant: number; precio: number; total: number; tec: string; tecnico: string; horas: number; estado: string
}

/** Nombre de columna comparable: sin saltos de línea, espacios ni tildes. */
const clave = (t: unknown) => String(t ?? '').replace(/_x000a_/gi, '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/[^A-Za-z%]/g, '').toUpperCase()

/** Fecha de Excel (número de días) → texto con la hora de Ecuador. */
function fechaExcel(v: unknown): string | null {
  if (typeof v !== 'number' || !isFinite(v) || v < 2) return null
  const ms = Math.round((v - 25569) * 86400000) // días desde 1970, sin zona horaria
  const d = new Date(ms)
  const p = (n: number) => String(n).padStart(2, '0')
  return `${d.getUTCFullYear()}-${p(d.getUTCMonth() + 1)}-${p(d.getUTCDate())}T${p(d.getUTCHours())}:${p(d.getUTCMinutes())}:${p(d.getUTCSeconds())}-05:00`
}
/** Hora de Excel (fracción de día, o texto "1:30") → horas con decimales. */
function horasExcel(v: unknown): number {
  if (typeof v === 'number' && isFinite(v)) return Math.round((v % 1) * 24 * 1000) / 1000
  const m = String(v ?? '').match(/^(\d+):(\d{2})/)
  return m ? Math.round((Number(m[1]) + Number(m[2]) / 60) * 1000) / 1000 : 0
}
const num = (v: unknown) => { const n = Number(v); return isFinite(n) ? n : 0 }
const txt = (v: unknown) => String(v ?? '').trim()

export async function leerExcelInnova(archivo: File): Promise<LineaInnova[]> {
  const wb = XLSX.read(await archivo.arrayBuffer(), { type: 'array' })
  const ws = wb.Sheets[wb.SheetNames[0]]
  const filas = XLSX.utils.sheet_to_json<unknown[]>(ws, { header: 1, raw: true, defval: null })
  const iCab = filas.findIndex(f => clave(f?.[0]) === 'ORDEN')
  if (iCab < 0) throw new Error('No parece el listado de trabajos del Innova: falta la columna ORDEN en la primera columna.')
  const cab = (filas[iCab] || []).map(clave)
  const col = (...n: string[]) => { const i = cab.findIndex(c => n.includes(c)); return i }
  const C = {
    asesor: col('ASESOR'), fot: col('FECHAOT'), fcierre: col('FECHACIERRE'), disco: col('DISCO'), chofer: col('CODCHOFER'),
    codigo: col('CODIGO'), desc: col('DESCRIPCION'), cant: col('CANT'), precio: col('PRECIO'), total: col('TOTAL'),
    tec: col('TEC'), tecnico: col('TECNICO'), horas: col('THORANOMINAL', 'HORANOMINAL'), estado: col('ESTADO')
  }
  const falta = Object.entries(C).filter(([, i]) => i < 0).map(([k]) => k)
  if (falta.some(k => ['fcierre', 'disco', 'desc', 'tec', 'horas'].includes(k)))
    throw new Error('Al archivo le faltan columnas del Innova: ' + falta.join(', ') + '.')
  const out: LineaInnova[] = []
  let tipo: LineaInnova['tipo'] = 'NORMAL'
  for (const f of filas.slice(iCab + 1)) {
    if (!f || f[0] == null || f[0] === '') continue
    if (/TIPO\s*ORDEN/i.test(String(f[0]))) { tipo = /SOLD/i.test(String(f[2] ?? f[1] ?? '')) ? 'SOLDADURA' : 'NORMAL'; continue }
    const orden = typeof f[0] === 'number' ? String(Math.trunc(f[0])) : txt(f[0])
    if (!/^\d+$/.test(orden)) continue // filas de totales u otras que no son trabajos
    const g = (i: number) => (i >= 0 ? f[i] : null)
    out.push({
      orden, tipo, fecha_ot: fechaExcel(g(C.fot)), fecha_cierre: fechaExcel(g(C.fcierre)), disco: txt(g(C.disco)), chofer: txt(g(C.chofer)), asesor: txt(g(C.asesor)),
      codigo: txt(g(C.codigo)), descripcion: txt(g(C.desc)), cant: num(g(C.cant)) || 1, precio: num(g(C.precio)), total: num(g(C.total)),
      tec: txt(g(C.tec)), tecnico: txt(g(C.tecnico)), horas: horasExcel(g(C.horas)), estado: txt(g(C.estado)).toUpperCase()
    })
  }
  if (!out.length) throw new Error('El archivo no tiene líneas de trabajo.')
  return out
}

/** Parte las líneas en lotes de pocas OT, para no pasar el tiempo límite de la base. */
export function lotesPorOT(lineas: LineaInnova[], otPorLote = 40): LineaInnova[][] {
  const ords = [...new Set(lineas.map(l => l.orden))]
  const out: LineaInnova[][] = []
  for (let i = 0; i < ords.length; i += otPorLote) { const s = new Set(ords.slice(i, i + otPorLote)); out.push(lineas.filter(l => s.has(l.orden))) }
  return out
}
