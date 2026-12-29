// Exportación del kardex a Excel con los mismos nombres de hoja y de columna que kardex_bodega.html.
import * as XLSX from 'xlsx'
import { supabase, ok } from './supabase'
import { leerTodosMovimientos, type Movimiento, type SaldoArticulo } from './inventario'
import { hoyISO } from './formato'

const xd = (s?: string | null) => (s ? new Date(s + 'T00:00:00') : null)
const r2 = (v: number) => Math.round((v + Number.EPSILON) * 100) / 100

function hoja(cab: string[], filas: unknown[][]) {
  const ws = XLSX.utils.aoa_to_sheet([cab, ...filas], { cellDates: true })
  ws['!cols'] = cab.map(h => ({ wch: Math.min(45, Math.max(10, h.length + 2)) }))
  ws['!autofilter'] = { ref: XLSX.utils.encode_range({ s: { r: 0, c: 0 }, e: { r: filas.length, c: cab.length - 1 } }) }
  return ws
}

export async function exportarKardexExcel(saldos: SaldoArticulo[], costos: boolean) {
  const libro = XLSX.utils.book_new()
  const inicial: Record<string, unknown>[] = []
  for (let d = 0; ; d += 1000) {
    const r = ok(await supabase.from('v_saldo_inicial').select('*').order('nombre').range(d, d + 999)) as Record<string, unknown>[]
    inicial.push(...r); if (r.length < 1000) break
  }
  XLSX.utils.book_append_sheet(libro, hoja(
    ['CÓDIGO', 'ARTÍCULO', 'TIPO', 'SALDO SIST AL CORTE', 'CONTEO INICIAL FISICO', 'DIFERENCIA', 'OBSERVACIONES', 'FECHA CREACION', ...(costos ? ['COSTO', 'VALOR A AJUSTAR'] : []), 'CRITERIO A TOMAR', 'NOTA 1', 'CONTEO STEVEN'],
    inicial.map(r => [r.codigo, r.nombre, r.tipo, num(r.saldo_sistema), num(r.conteo_fisico), num(r.diferencia), r.observacion, xd(r.fecha_creacion as string),
      ...(costos ? [num(r.costo), num(r.valor_ajustar)] : []), r.criterio, r.nota, num(r.conteo_steven)])), 'SALDO INICIAL 1-AGO')

  const movs = await leerTodosMovimientos()
  const saldoDe = new Map(saldos.map(s => [s.id, s.saldo]))
  XLSX.utils.book_append_sheet(libro, hoja(
    ['E2', 'S3', '# FACT/G REM/ETC', 'PROVEEDOR', 'FECHA', 'TIPO', 'CÓDIGO / NOMBRE', 'ARTÍCULO', 'ENTRADA', 'SALIDA', 'SALDO ACTUAL DE ARTICULO', 'OT / REFERENCIA', 'MOVIL',
      'DESCRIPCION LLANTA', 'KILOMETRAJE MOVIL', 'MOTIVO CAMBIO LLANTA', 'CAMBIO KIT DE EMBRAGUE', 'CAMBIO DE FRENOS', 'CAMBIO DE ACEITE', 'TRABAJO INYECCION', 'OBSERVACIONES', 'REGISTRÓ'],
    movs.map(m => [m.e2, m.s3, m.factura, m.proveedor, xd(m.fecha), m.tipo, m.codigo || m.articulo, m.articulo, num(m.entrada) || null, num(m.salida) || null,
      saldoDe.get(m.articulo_id) ?? null, m.ot_numero || m.ot_referencia, m.movil, m.llanta, num(m.km), m.motivo_llanta, m.kit_embrague, m.frenos, m.aceite, m.inyeccion, m.observacion, m.registro])), 'MOVIMIENTOS')

  XLSX.utils.book_append_sheet(libro, hoja(
    ['STATUS COD', 'CÓDIGO', 'ARTÍCULO', 'TIPO', 'SALDO INICIAL', 'ENTRADAS', 'SALIDAS', 'SALDO ACTUAL', 'ESTADO', 'MAXIMO', 'MINIMO', ...(costos ? ['COSTO', 'VALOR'] : [])],
    saldos.map(s => [s.status_codigo, s.codigo, s.nombre, s.tipo, s.saldo_inicial, s.entradas, s.salidas, s.saldo, s.estado === 'NEGATIVO' ? '⚠ NEGATIVO' : s.estado === 'SIN STOCK' ? 'SIN STOCK' : 'OK',
      num(s.maximo), num(s.minimo), ...(costos ? [s.costo, s.costo !== null ? r2(s.saldo * (s.costo || 0)) : null] : [])])), 'SALDO ACTUAL')

  XLSX.writeFile(libro, `KARDEX_INVENTARIO_${hoyISO()}.xlsx`, { cellDates: true })
}

function num(v: unknown): number | null {
  if (v === null || v === undefined || v === '') return null
  const n = Number(v); return isNaN(n) ? null : n
}

/** Kardex de UN artículo en Excel (entradas, salidas y saldo corrido), entre dos fechas opcionales. */
export function exportarKardexArticuloExcel(art: SaldoArticulo, movs: Movimiento[], desde: string, hasta: string, costos: boolean) {
  const conValor = costos && art.tipo === 'CONTABLE'
  let saldo = Number(art.saldo_inicial) || 0
  let anterior = saldo, ent = 0, sal = 0, val = 0
  const filas: unknown[][] = []
  for (const m of movs) {   // movs en orden del más viejo al más nuevo
    saldo = Math.round((saldo + Number(m.entrada) - Number(m.salida)) * 1000) / 1000
    if (desde && m.fecha < desde) { anterior = saldo; continue }
    if (hasta && m.fecha > hasta) continue
    ent += Number(m.entrada) || 0; sal += Number(m.salida) || 0; val += Number(m.valor) || 0
    filas.push([xd(m.fecha), m.ajuste ? `AJUSTE ${m.ajuste}` : '', m.proveedor || m.observacion || '', m.ot_numero || m.ot_referencia, m.factura, m.s3, m.movil,
      num(m.entrada) || null, num(m.salida) || null, saldo, ...(conValor ? [num(m.valor)] : []), m.registro])
  }
  const r3 = (v: number) => Math.round(v * 1000) / 1000
  const cab = ['FECHA', 'AJUSTE', 'DETALLE / PROVEEDOR', 'OT / REFERENCIA', '# FACT/G REM', 'S3', 'MÓVIL', 'ENTRADA', 'SALIDA', 'SALDO', ...(conValor ? ['VALOR'] : []), 'REGISTRÓ']
  const periodo = desde || hasta ? `Del ${desde || '1-ago-2026'} al ${hasta || hoyISO()}` : 'Desde el conteo inicial (1-ago-2026)'
  const datos: unknown[][] = [
    [`KARDEX DEL ARTÍCULO ${art.codigo || ''} · ${art.nombre}`], [`Tipo: ${art.tipo}`, '', periodo], [],
    ['Saldo al inicio del período', r3(anterior)], ['Entradas', r3(ent)], ['Salidas', r3(sal)], ['Saldo al final del período', filas.length ? (filas[filas.length - 1][9] as number) : r3(anterior)],
    ...(conValor ? [['Valor de las salidas', Math.round(val * 100) / 100]] : []), [],
    cab, ...filas,
  ]
  const ws = XLSX.utils.aoa_to_sheet(datos, { cellDates: true })
  ws['!cols'] = cab.map((h, i) => ({ wch: i === 2 ? 40 : Math.max(11, h.length + 2) }))
  const fila0 = datos.length - filas.length - 1
  ws['!autofilter'] = { ref: XLSX.utils.encode_range({ s: { r: fila0, c: 0 }, e: { r: fila0 + filas.length, c: cab.length - 1 } }) }
  const libro = XLSX.utils.book_new()
  XLSX.utils.book_append_sheet(libro, ws, 'KARDEX')
  const nombre = `KARDEX_${(art.codigo || art.nombre).replace(/[^A-Za-z0-9_-]+/g, '_').slice(0, 40)}_${hoyISO()}.xlsx`
  XLSX.writeFile(libro, nombre, { cellDates: true })
  return filas.length
}
