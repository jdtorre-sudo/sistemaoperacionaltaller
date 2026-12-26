/* eslint-disable @typescript-eslint/no-explicit-any */
// Ficha técnica de mantenimiento: litros de aceite y filtros por modelo, con excepción por vehículo.
import * as XLSX from 'xlsx'
import { supabase, ok } from './supabase'
import { rpc } from './personal'

export interface Componente { id: string; nombre: string; tipo: 'liquido' | 'filtro' | 'otro'; unidad: string; sistema: string | null; orden: number; activo: boolean }
export interface ItemFicha {
  vehiculo_id: string; codigo: string; placa: string | null; marca: string | null; modelo: string | null; ficha_id: string | null
  componente_id: string; componente: string; tipo: string; unidad: string; sistema: string | null; orden: number; origen: 'modelo' | 'vehiculo'
  cantidad: number | null; especificacion: string | null; articulo_id: string | null; articulo_codigo: string | null; articulo_nombre: string | null; cantidad_articulo: number | null
  /** 116: la ficha trae de verdad la cantidad en unidad del kardex (si no, cantidad_articulo repite los litros) */
  cantidad_articulo_llena?: boolean
  fuera_cuadrilla?: boolean
}
export interface ModeloFicha { marca: string; modelo: string; ficha_id: string | null; observacion: string | null; unidades: number; codigos: string | null; componentes: number; con_excepcion: number }

export const SISTEMAS_FICHA: { k: string; n: string }[] = [
  { k: 'aceite', n: 'Cambio de aceite' }, { k: 'caja', n: 'Caja y corona' }, { k: 'embrague', n: 'Kit de embrague' }, { k: 'frenos', n: 'Frenos' },
  { k: 'radiador', n: 'Radiador' }, { k: 'inyeccion', n: 'Inyección' }, { k: 'baterias', n: 'Baterías' }]
export const nombreSistemaFicha = (k: string | null) => k ? SISTEMAS_FICHA.find(s => s.k === k)?.n || k : 'Solo cuando se necesite'
export const TIPOS_COMPONENTE = [{ k: 'liquido', n: 'Líquido' }, { k: 'filtro', n: 'Filtro' }, { k: 'otro', n: 'Otro' }]

export async function leerComponentes(todos = false): Promise<Componente[]> {
  let q = supabase.from('componentes_ficha').select('*').order('orden').order('nombre')
  if (!todos) q = q.eq('activo', true)
  return ok(await q) as Componente[]
}
export async function leerModelos(): Promise<ModeloFicha[]> { return ok(await supabase.from('v_fichas_modelos').select('*').order('marca').order('modelo')) as ModeloFicha[] }
export async function leerFichaVehiculo(vehiculoId: string): Promise<ItemFicha[]> { return ok(await supabase.from('v_ficha_tecnica').select('*').eq('vehiculo_id', vehiculoId).order('orden')) as ItemFicha[] }
export async function leerFichasTodas(): Promise<ItemFicha[]> {
  const out: ItemFicha[] = []
  for (let i = 0; ; i += 1000) {
    const r = ok(await supabase.from('v_ficha_tecnica').select('*').order('codigo').order('orden').range(i, i + 999)) as ItemFicha[]
    out.push(...r); if (r.length < 1000) break
  }
  return out
}
export async function leerItemsModelo(fichaId: string): Promise<any[]> {
  return ok(await supabase.from('fichas_mantenimiento_items').select('*, articulos(codigo, nombre)').eq('ficha_id', fichaId).eq('anulado', false)) as any[]
}
export const guardarFichaModelo = (p: Record<string, unknown>) => rpc('guardar_ficha_mantenimiento', { p })
export const guardarFichaVehiculo = (p: Record<string, unknown>) => rpc('guardar_ficha_vehiculo', { p })
export const anularFichaModelo = (id: string, motivo: string) => rpc('anular_ficha_mantenimiento', { p_id: id, p_motivo: motivo })
export const cargarFichas = (filas: Record<string, unknown>[]) => rpc('cargar_fichas_mantenimiento', { p: { filas } }) as Promise<{ fichas: number; items: number; errores: { fila: number; error: string }[] }>

/** Texto corto de una línea: “18 L · 15W40 · AC1540 (4,75)”. */
export function textoItem(i: { cantidad: number | null; unidad: string; especificacion: string | null; articulo_codigo?: string | null; cantidad_articulo?: number | null }) {
  if (i.cantidad === 0) return 'No lleva'
  const n = (x: number) => x.toLocaleString('es-EC', { maximumFractionDigits: 3 })
  return [i.cantidad != null ? `${n(Number(i.cantidad))} ${i.unidad}` : '', i.especificacion || '',
    i.articulo_codigo ? `kardex ${i.articulo_codigo}${i.cantidad_articulo != null && Number(i.cantidad_articulo) !== Number(i.cantidad) ? ` (${n(Number(i.cantidad_articulo))})` : ''}` : ''].filter(Boolean).join(' · ')
}

// ---------------------------------------------------------------- plantilla de Excel
const CAB = ['MARCA *', 'MODELO *', 'COMPONENTE *', 'CANTIDAD', 'UNIDAD (informativa)', 'ESPECIFICACIÓN', 'CÓDIGO DEL KARDEX', 'CANTIDAD EN UNIDAD DEL KARDEX']

/** Plantilla con una fila por modelo de la flota y por componente (ya con lo que esté guardado). */
export async function descargarPlantillaFichas() {
  const [modelos, comps, todos] = await Promise.all([leerModelos(), leerComponentes(), supabase.from('fichas_mantenimiento_items').select('ficha_id, componente_id, cantidad, especificacion, cantidad_articulo, articulos(codigo)').eq('anulado', false).not('ficha_id', 'is', null)])
  const items = (ok(todos) as any[]) || []
  const filas: unknown[][] = [CAB]
  for (const m of modelos) for (const c of comps) {
    const it = items.find(x => x.ficha_id === m.ficha_id && x.componente_id === c.id)
    filas.push([m.marca, m.modelo, c.nombre, it?.cantidad ?? '', c.unidad, it?.especificacion ?? '', it?.articulos?.codigo ?? '', it?.cantidad_articulo ?? ''])
  }
  const libro = XLSX.utils.book_new()
  const ws = XLSX.utils.aoa_to_sheet(filas)
  ws['!cols'] = [{ wch: 14 }, { wch: 16 }, { wch: 34 }, { wch: 10 }, { wch: 10 }, { wch: 20 }, { wch: 18 }, { wch: 18 }]
  XLSX.utils.book_append_sheet(libro, ws, 'Plantilla')
  const ins = XLSX.utils.aoa_to_sheet([
    ['PLANTILLA DE FICHAS TÉCNICAS DE MANTENIMIENTO'], [],
    ['Viene una fila por cada modelo de la flota y por cada componente. Llene solo lo que corresponde; las filas sin cantidad, especificación ni código se ignoran.'],
    ['La ficha es por MARCA + MODELO (escritos igual que en la ficha del vehículo). Todos los carros de ese modelo la heredan; si un carro es distinto, se cambia en su ficha.'],
    ['CANTIDAD: litros para los líquidos y unidades para los filtros. Escriba 0 si ese modelo NO lleva ese componente.'],
    ['CÓDIGO DEL KARDEX: el código del artículo que se despacha (ej. el filtro o el aceite). Sirve para que Compras calcule lo que piden los mantenimientos próximos.'],
    ['CANTIDAD EN UNIDAD DEL KARDEX: si el kardex maneja el aceite en galones o canecas, cuánto se saca (ej. 18 L = 4,75 galones). Vacío = igual que CANTIDAD.'],
    ['Puede agregar filas de modelos nuevos. Los nombres de los componentes deben ser los de la lista:'], [],
    ['COMPONENTE', 'TIPO', 'UNIDAD', 'SE CAMBIA CON'], ...comps.map(c => [c.nombre, c.tipo, c.unidad, nombreSistemaFicha(c.sistema)])])
  ins['!cols'] = [{ wch: 36 }, { wch: 12 }, { wch: 10 }, { wch: 28 }]
  XLSX.utils.book_append_sheet(libro, ins, 'Instrucciones')
  XLSX.writeFile(libro, 'plantilla_fichas_tecnicas.xlsx')
}

/** Lee la plantilla y devuelve las filas listas para cargar_fichas_mantenimiento. */
export async function leerPlantillaFichas(f: File): Promise<{ filas: Record<string, unknown>[]; avisos: string[] }> {
  const libro = XLSX.read(await f.arrayBuffer())
  const ws = libro.Sheets['Plantilla'] || libro.Sheets[libro.SheetNames[0]]
  const datos = XLSX.utils.sheet_to_json<unknown[]>(ws, { header: 1, blankrows: false, defval: '' })
  const cab = (datos[0] || []).map(x => String(x).toUpperCase().replace(/\*/g, '').trim())
  const col = (t: string) => cab.findIndex(c => c.startsWith(t))
  const ix = { marca: col('MARCA'), modelo: col('MODELO'), componente: col('COMPONENTE'), cantidad: cab.findIndex(c => c === 'CANTIDAD'), espec: col('ESPECIFICACI'), codigo: col('CÓDIGO DEL KARDEX') >= 0 ? col('CÓDIGO DEL KARDEX') : col('CODIGO DEL KARDEX'), cart: col('CANTIDAD EN UNIDAD') }
  const avisos: string[] = []
  if (ix.marca < 0 || ix.modelo < 0 || ix.componente < 0 || ix.cantidad < 0) return { filas: [], avisos: ['El archivo no tiene las columnas de la plantilla (MARCA, MODELO, COMPONENTE, CANTIDAD). Descargue la plantilla y úsela sin cambiar los títulos.'] }
  const txt = (r: unknown[], i: number) => i < 0 ? '' : String(r[i] ?? '').trim()
  const filas: Record<string, unknown>[] = []
  datos.slice(1).forEach((r, k) => {
    const fila = { fila: k + 2, marca: txt(r, ix.marca), modelo: txt(r, ix.modelo), componente: txt(r, ix.componente), cantidad: txt(r, ix.cantidad).replace(',', '.'),
      especificacion: txt(r, ix.espec), articulo_codigo: txt(r, ix.codigo), cantidad_articulo: txt(r, ix.cart).replace(',', '.') }
    if (!fila.cantidad && !fila.especificacion && !fila.articulo_codigo) return
    if (fila.cantidad && isNaN(Number(fila.cantidad))) { avisos.push(`Fila ${fila.fila}: la cantidad “${fila.cantidad}” no es un número.`); return }
    filas.push(fila)
  })
  return { filas, avisos }
}
