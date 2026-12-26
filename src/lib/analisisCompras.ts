/* eslint-disable @typescript-eslint/no-explicit-any */
// Análisis de compras: cuánto y cuándo comprar con el consumo real, el tiempo de entrega,
// lo ya pedido y lo que piden los mantenimientos próximos (ficha técnica × pronóstico preventivo).
import { rpc } from './personal'
import { hoyISO } from './formato'
import { norm } from './inventario'
import { addDays, diffDays, prevData, SIS, type Foto } from './motor'
import type { ItemFicha } from './fichaTecnica'

export interface ParamAnalisis { meses: number; cobertura_dias: number; seguridad_dias: number; dias_entrega: number; dias_entrega_promedio: number | null; horizonte_preventivo: number; meses_frecuente?: number; costos: boolean; precios: boolean }
export interface ArticuloAnalisis {
  id: string; codigo: string | null; nombre: string; tipo: string; linea: string | null; saldo: number; minimo: number | null; maximo: number | null
  c3: number; c6: number; c12: number; c3_ant: number; mensual: number; diario: number; tendencia: number | null; meses_con_consumo: number; ultima_salida: string | null; meses_12?: number; en_ficha?: boolean; frecuente?: boolean
  dias_entrega: number; dias_entrega_fuente: 'articulo' | 'promedio' | 'parametro'; compras_12m: number; en_camino: number; solicitudes: string | null
  abc: 'A' | 'B' | 'C' | null; costo: number | null; valor_12m: number | null; precio: number | null; proveedor: string | null; precio_fecha: string | null
}
export interface Calculo { disponible: number; cobertura: number | null; punto: number; necesidad: number; pedir: boolean; sugerido: number; minSug: number; maxSug: number; prev: number; motivo: string }

export async function leerAnalisis(meses?: number): Promise<{ parametros: ParamAnalisis; articulos: ArticuloAnalisis[] }> {
  const r = await rpc('analisis_compras', { p: meses ? { meses } : {} }) as any
  r.articulos = (r.articulos || []).map((a: any) => { for (const k of ['saldo', 'minimo', 'maximo', 'c3', 'c6', 'c12', 'c3_ant', 'mensual', 'diario', 'tendencia', 'dias_entrega', 'en_camino', 'costo', 'valor_12m', 'precio']) if (a[k] != null) a[k] = Number(a[k]); return a })
  for (const k of ['meses', 'cobertura_dias', 'seguridad_dias', 'dias_entrega', 'horizonte_preventivo']) r.parametros[k] = Number(r.parametros[k])
  return r
}
export const historialPrecios = (id: string) => rpc('historial_precios_articulo', { p_articulo: id }) as Promise<any[]>
export const gastoCompras = (desde: string, hasta: string) => rpc('gasto_compras', { p_desde: desde, p_hasta: hasta }) as Promise<any>
export const aplicarMinMax = (items: { articulo_id: string; minimo: number; maximo: number }[]) => rpc('aplicar_minmax', { p: { items } }) as Promise<number>

const arriba = (x: number) => Math.ceil(Math.round(x * 1000) / 1000)

/**
 * Regla (la misma que se explica en pantalla y en el manual):
 *   punto de pedido = consumo diario × (días de entrega + días de seguridad)
 *   necesidad       = el mayor entre consumo diario × (entrega + cobertura) y lo que piden los mantenimientos próximos, más la seguridad
 *   se pide cuando  lo disponible (saldo + ya pedido) llega al punto de pedido o no alcanza para los mantenimientos próximos
 *   cantidad        = necesidad − disponible
 */
export function calcular(a: ArticuloAnalisis, p: ParamAnalisis, prev = 0): Calculo {
  const d = a.diario || 0, seg = d * p.seguridad_dias
  const disponible = Math.round((a.saldo + a.en_camino) * 1000) / 1000
  let punto = arriba(d * (a.dias_entrega + p.seguridad_dias))
  if (!d && a.minimo != null) punto = Number(a.minimo)
  const historica = d * (a.dias_entrega + p.cobertura_dias)
  let necesidad = Math.max(historica, prev) + seg
  if (!d && !prev && a.minimo != null) necesidad = Number(a.maximo ?? a.minimo)
  const faltaPrev = prev > 0 && disponible < prev + seg
  const pedir = (punto > 0 && disponible <= punto) || faltaPrev
  const sugerido = pedir ? Math.max(0, arriba(necesidad - disponible)) : 0
  const motivo = !pedir ? '' : faltaPrev && !(punto > 0 && disponible <= punto) ? 'No alcanza para los mantenimientos próximos'
    : disponible <= 0 ? 'Sin stock' : 'Llegó al punto de pedido'
  return { disponible, cobertura: d > 0 ? Math.floor(Math.max(a.saldo, 0) / d) : null, punto, necesidad, pedir: pedir && sugerido > 0, sugerido, minSug: punto, maxSug: arriba(punto + d * p.cobertura_dias), prev, motivo }
}

export interface Demanda {
  porArticulo: Map<string, { cantidad: number; unidades: Set<string>; cambios: number; codigo: string | null; nombre: string | null; componente: string; tipo?: string }>
  sinArticulo: { componente: string; especificacion: string | null; unidad: string; cantidad: number; unidades: string[] }[]
  servicios: { codigo: string; sistema: string; fecha: string | null; estado: string; items: string[]; veces: number }[]
  sinFicha: string[]
}

/**
 * Cuántas veces le toca el cambio a una unidad dentro del horizonte: el primero (vencido = hoy, o en su fecha
 * proyectada) y los que siguen cada «intervalo ÷ km por día» (o cada tantos días si va por tiempo).
 */
export function vecesEnHorizonte(r: any, modo: string, hoy: string, hasta: string): number {
  const primero = r.estado === 'VENCIDO' ? hoy : r.fechaProy
  if (!primero || primero > hasta) return 0
  const periodo = modo === 'km' ? (r.prom >= 1 && r.intv > 0 ? r.intv / r.prom : 0)
    : r.fechaUlt && r.fechaProy ? diffDays(r.fechaUlt, r.fechaProy) : 0
  if (periodo < 7) return 1
  return Math.min(12, 1 + Math.floor(diffDays(primero < hoy ? hoy : primero, hasta) / periodo))
}

/** Lo que piden los mantenimientos vencidos o que se proyectan dentro del horizonte (días).
 *  112: con «desde» (posterior a hoy) cuenta solo los cambios entre esa fecha y el fin del horizonte (los vencidos quedan antes). */
export function demandaPreventiva(F: Foto, fichas: ItemFicha[], horizonte: number, desde?: string): Demanda {
  const D = prevData(F), hoy = hoyISO(), hasta = addDays(hoy, horizonte)
  const corte = desde && desde > hoy ? addDays(desde, -1) : null
  const porVeh = new Map<string, ItemFicha[]>()
  for (const f of fichas) { if (f.fuera_cuadrilla) continue; const k = norm(f.codigo); const a = porVeh.get(k) || []; a.push(f); porVeh.set(k, a) }
  const fuera = new Set(fichas.filter(f => f.fuera_cuadrilla).map(f => norm(f.codigo)))
  const out: Demanda = { porArticulo: new Map(), sinArticulo: [], servicios: [], sinFicha: [] }
  const sinArt = new Map<string, Demanda['sinArticulo'][number] & { set: Set<string> }>()
  const sinFicha = new Set<string>()
  const sistemas = new Set(fichas.map(f => f.sistema).filter(Boolean) as string[])
  for (const s of SIS) {
    if (s.modo === 'falla') continue
    for (const r of D.mat[s.id] || []) {
      if (r.estadoVeh !== 'Activo' || fuera.has(norm(r.codigo))) continue
      const veces = vecesEnHorizonte(r, s.modo, hoy, hasta) - (corte ? vecesEnHorizonte(r, s.modo, hoy, corte) : 0)
      if (veces <= 0) continue
      const items = (porVeh.get(norm(r.codigo)) || []).filter(i => i.sistema === s.id && Number(i.cantidad) !== 0)
      if (!items.length) { if (sistemas.has(s.id) || s.id === 'aceite') sinFicha.add(r.codigo); continue }
      out.servicios.push({ codigo: r.codigo, sistema: s.n, fecha: r.estado === 'VENCIDO' ? null : r.fechaProy || null, estado: r.estado, items: items.map(i => i.componente), veces })
      for (const i of items) {
        if (i.articulo_id) {
          const q = Number(i.cantidad_articulo ?? i.cantidad ?? 0) * veces
          const e = out.porArticulo.get(i.articulo_id) || { cantidad: 0, unidades: new Set<string>(), cambios: 0, codigo: i.articulo_codigo, nombre: i.articulo_nombre, componente: i.componente, tipo: i.tipo }
          e.cantidad += q; e.cambios += veces; e.unidades.add(r.codigo); out.porArticulo.set(i.articulo_id, e)
        } else {
          const k = i.componente + '|' + (i.especificacion || ''), e = sinArt.get(k) || { componente: i.componente, especificacion: i.especificacion, unidad: i.unidad, cantidad: 0, unidades: [], set: new Set<string>() }
          e.cantidad += Number(i.cantidad || 0) * veces; e.set.add(r.codigo); sinArt.set(k, e)
        }
      }
    }
  }
  out.sinArticulo = [...sinArt.values()].map(({ set, ...x }) => ({ ...x, unidades: [...set].sort() })).sort((a, b) => a.componente.localeCompare(b.componente))
  out.servicios.sort((a, b) => (a.fecha || '').localeCompare(b.fecha || '') || a.codigo.localeCompare(b.codigo))
  out.sinFicha = [...sinFicha].sort()
  return out
}
