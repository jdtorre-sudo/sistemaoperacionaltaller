// Datos del módulo Inventarios (kardex de bodega).
import { supabase, ok, mensajeError, leerPaginas } from './supabase'

export interface SaldoArticulo {
  id: string; id_kardex: string | null; codigo: string | null; nombre: string; tipo: 'CONTABLE' | 'EXTRACONTABLE'
  maximo: number | null; minimo: number | null; ubicacion: string | null; subcentro: string | null; origen: string | null
  fecha_creacion: string | null; anulado: boolean
  inhabilitado?: boolean; inhabilitado_motivo?: string | null; inhabilitado_en?: string | null
  saldo_inicial: number; entradas: number; salidas: number; saldo: number; ultimo_movimiento: string | null
  status_codigo: string | null; estado: 'OK' | 'SIN STOCK' | 'NEGATIVO' | 'BAJO MÍNIMO'
  costo: number | null; valor: number | null; costo_fuente: string | null; costo_revisar: string | null
}

export interface Movimiento {
  id: string; id_kardex: string | null; fecha: string; articulo_id: string; codigo: string | null; articulo: string; tipo: string
  entrada: number; salida: number; ot_referencia: string | null; orden_trabajo_id: string | null; ot_numero: string | null
  movil: string | null; vehiculo_id: string | null; proveedor: string | null; factura: string | null; e2: string | null; s3: string | null
  km: number | null; llanta: string | null; motivo_llanta: string | null; kit_embrague: string | null; frenos: string | null
  aceite: string | null; inyeccion: string | null; observacion: string | null; ajuste: string | null; ajuste_toma: string | null
  ajuste_mes: string | null; origen: string; registro: string | null; modificado_en: string | null; kardex_modificado: string | null
  anulado: boolean; anulado_motivo: string | null; saldo_articulo: number; saldo_despues?: number | null; costo: number | null; valor: number | null
}

export interface ResultadoBusqueda { total: number; entradas: number; salidas: number; valor_salidas: number | null; filas: Movimiento[] }
export interface Opciones { moviles: string[]; proveedores: string[]; registros: string[]; llantas: string[] }

/** Número con separador local, sin ceros sobrantes (como el kardex). */
export function fN(v: number | string | null | undefined, d = 2): string {
  if (v === null || v === undefined || v === '' || isNaN(Number(v))) return ''
  return Number(v).toLocaleString('es-EC', { maximumFractionDigits: d })
}
/** Dinero: $1.234,56 */
export function fM(v: number | string | null | undefined): string {
  if (v === null || v === undefined || v === '' || isNaN(Number(v))) return ''
  const n = Number(v)
  return (n < 0 ? '-$' : '$') + Math.abs(n).toLocaleString('es-EC', { minimumFractionDigits: 2, maximumFractionDigits: 2 })
}
/** dd/mm/aaaa desde 'aaaa-mm-dd' */
export function fD(s?: string | null): string {
  if (!s) return ''
  const [y, m, d] = String(s).slice(0, 10).split('-')
  return d ? `${d}/${m}/${y}` : s
}
/** Número escrito como en Excel: "1.234,5", "1,5", "12" */
export function pNum(v: unknown): number | null {
  if (v === null || v === undefined) return null
  let s = String(v).trim(); if (s === '') return null
  s = s.replace(/\s|\$/g, '')
  if (s.includes(',') && s.includes('.')) { s = s.lastIndexOf(',') > s.lastIndexOf('.') ? s.replace(/\./g, '').replace(',', '.') : s.replace(/,/g, '') }
  else if (s.includes(',')) s = s.replace(',', '.')
  const n = Number(s)
  return isNaN(n) ? null : n
}
/** Fecha escrita o pegada desde Excel → aaaa-mm-dd */
export function pDate(v: unknown): string {
  const s = String(v || '').trim(); if (!s) return ''
  let m = s.match(/^(\d{4})-(\d{1,2})-(\d{1,2})/)
  if (m) return `${m[1]}-${m[2].padStart(2, '0')}-${m[3].padStart(2, '0')}`
  m = s.match(/^(\d{1,2})[/\-.](\d{1,2})[/\-.](\d{2,4})$/)
  if (m) return `${m[3].length === 2 ? '20' + m[3] : m[3]}-${m[2].padStart(2, '0')}-${m[1].padStart(2, '0')}`
  if (/^\d{5}$/.test(s)) return new Date(Date.UTC(1899, 11, 30) + Number(s) * 864e5).toISOString().slice(0, 10)
  return ''
}
export const norm = (s: unknown) => String(s ?? '').trim().replace(/\s+/g, ' ').toUpperCase()

const MESES = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre']
export const nombreMes = (m: string) => { const [y, mm] = m.split('-'); return `${MESES[+mm - 1]} ${y}` }
export function finMes(m: string) { const [y, mm] = m.split('-').map(Number); return `${m}-${String(new Date(y, mm, 0).getDate()).padStart(2, '0')}` }
/** Meses desde agosto 2026 (inicio del control) hasta hoy, el más reciente primero. */
export function mesesDesdeInicio(hoy: string): string[] {
  const out: string[] = []; let [y, m] = [2026, 8]; const [cy, cm] = hoy.split('-').map(Number)
  while (y < cy || (y === cy && m <= cm)) { out.push(`${y}-${String(m).padStart(2, '0')}`); m++; if (m > 12) { m = 1; y++ } }
  return out.reverse()
}
export function sumarDias(f: string, n: number) { const d = new Date(f + 'T12:00:00'); d.setDate(d.getDate() + n); return d.toISOString().slice(0, 10) }
export function inicioSemana(f: string) { const d = new Date(f + 'T12:00:00'); const w = (d.getDay() + 6) % 7; d.setDate(d.getDate() - w); return d.toISOString().slice(0, 10) }

/** Todos los artículos con su saldo (en páginas de 1000). Los códigos inhabilitados (051) solo con conInhabilitados. */
// 104: si dos pantallas piden los saldos al mismo tiempo (lista y kardex completo), se bajan una sola vez
let saldosEnCurso: Promise<SaldoArticulo[]> | null = null
export async function leerSaldos(conInhabilitados = false): Promise<SaldoArticulo[]> {
  if (!saldosEnCurso) saldosEnCurso = bajarSaldos().finally(() => { saldosEnCurso = null })
  const filas = await saldosEnCurso
  return conInhabilitados ? filas : filas.filter(r => !r.inhabilitado)
}
async function bajarSaldos(): Promise<SaldoArticulo[]> {
  const datos = await leerPaginas<SaldoArticulo>(c => supabase.from('v_saldos_articulo').select('*', c).eq('anulado', false).order('nombre').order('id'))
  const filas: SaldoArticulo[] = datos.map(r => ({ ...r, saldo: Number(r.saldo), saldo_inicial: Number(r.saldo_inicial), entradas: Number(r.entradas), salidas: Number(r.salidas), costo: r.costo === null ? null : Number(r.costo), valor: r.valor === null ? null : Number(r.valor) }))
  return filas
}

/** Inhabilita un código (queda en rojo, con motivo; no se borra) o lo vuelve a habilitar (051). */
export async function inhabilitarArticulo(id: string, motivo: string) {
  const { error } = await supabase.rpc('inhabilitar_articulo', { p_id: id, p_motivo: motivo })
  if (error) throw new Error(mensajeError(error))
}
export async function habilitarArticulo(id: string) {
  const { error } = await supabase.rpc('habilitar_articulo', { p_id: id })
  if (error) throw new Error(mensajeError(error))
}

export async function leerSaldoDe(id: string): Promise<SaldoArticulo | null> {
  const r = ok(await supabase.from('v_saldos_articulo').select('*').eq('id', id).maybeSingle()) as SaldoArticulo | null
  return r ? { ...r, saldo: Number(r.saldo) } : null
}

export async function buscarMovimientos(f: Record<string, string>, limite = 300): Promise<ResultadoBusqueda> {
  const r = await supabase.rpc('buscar_movimientos', { p: f, p_limite: limite })
  if (r.error) throw new Error(mensajeError(r.error))
  return r.data as ResultadoBusqueda
}

export async function leerOpciones(): Promise<Opciones> {
  const r = await supabase.rpc('opciones_inventario')
  if (r.error) throw new Error(mensajeError(r.error))
  return (r.data || { moviles: [], proveedores: [], registros: [], llantas: [] }) as Opciones
}

/** Todos los movimientos (para exportar), en páginas de 1000. */
export async function leerTodosMovimientos(): Promise<Movimiento[]> {
  // 098: la vista liviana (sin los saldos, que el Excel no usa) es mucho más rápida; sin el 098 se usa la de siempre
  const prueba = await supabase.from('v_movimientos_base').select('id').limit(1)
  const vista = prueba.error ? 'v_movimientos_inventario' : 'v_movimientos_base'
  return leerPaginas<Movimiento>(c => supabase.from(vista).select('*', c).eq('anulado', false).order('fecha').order('id'))
}

/** Campos que se guardan en movimientos_inventario. */
export const CAMPOS_MOV = ['fecha', 'articulo_id', 'entrada', 'salida', 'ot_referencia', 'movil', 'proveedor', 'factura', 'e2', 's3', 'km',
  'llanta', 'motivo_llanta', 'kit_embrague', 'frenos', 'aceite', 'inyeccion', 'observacion'] as const

export async function guardarMovimiento(id: string | null, datos: Record<string, unknown>): Promise<string> {
  const limpio: Record<string, unknown> = {}
  for (const k of CAMPOS_MOV) if (k in datos) { const v = datos[k]; limpio[k] = v === '' || v === undefined ? null : v }
  if (id) { ok(await supabase.from('movimientos_inventario').update(limpio).eq('id', id)); return id }
  const r = ok(await supabase.from('movimientos_inventario').insert(limpio).select('id').single()) as { id: string }
  return r.id
}

export async function anularMovimiento(id: string, motivo: string) {
  ok(await supabase.from('movimientos_inventario').update({ anulado: true, anulado_motivo: motivo }).eq('id', id))
}

export async function verificarClave(clave: string): Promise<boolean> {
  const r = await supabase.rpc('verificar_clave_aprobacion', { p_clave: clave })
  if (r.error) throw new Error(mensajeError(r.error))
  return Boolean(r.data)
}

/** Listas desplegables del kardex (Maestros → Listas). */
export async function leerListasKardex(): Promise<Record<string, string[]>> {
  const filas = ok(await supabase.from('listas_valores').select('lista, valor, orden').in('lista', ['motivo_llanta', 'kit_embrague', 'frenos', 'aceite', 'inyeccion', 'criterio'])
    .eq('activo', true).order('orden')) as { lista: string; valor: string }[]
  const o: Record<string, string[]> = { motivo_llanta: [], kit_embrague: [], frenos: [], aceite: [], inyeccion: [], criterio: [] }
  for (const f of filas) (o[f.lista] ||= []).push(f.valor)
  return o
}
