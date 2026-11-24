// Exportación del kardex a Excel con los mismos nombres de hoja y de columna que kardex_bodega.html.
import * as XLSX from 'xlsx'
import { supabase, ok } from './supabase'
import { leerTodosMovimientos, type SaldoArticulo } from './inventario'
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
