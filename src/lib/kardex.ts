// Importación de inventario_datos.json (kardex de bodega anterior).
// No depende de React ni de Supabase directamente: recibe la función que llama
// a la base (rpc), para poder probarla también fuera del navegador.

export const COLECCIONES = ['items', 'inicial', 'movs', 'compras', 'herr', 'perdidas', 'cierres', 'conteos',
  'cambios', 'flota', 'recorrido', 'planes', 'tomas', 'tomaLineas'] as const

export const NOMBRE_COLECCION: Record<string, string> = {
  items: 'Artículos', inicial: 'Saldo inicial 1-ago', movs: 'Movimientos', compras: 'Compras', herr: 'Herramientas',
  perdidas: 'Pérdida de insumos', cierres: 'Cierres de mes', conteos: 'Saldos del sistema / conteos mensuales',
  cambios: 'Cambios de componentes', flota: 'Flota', recorrido: 'Km diarios (Hunter)', planes: 'Planes',
  tomas: 'Hojas de conteo', tomaLineas: 'Líneas de conteo', listas: 'Listas'
}

type Fila = Record<string, unknown> & { id?: string; del?: boolean }
export interface ArchivoKardex { meta?: Record<string, unknown>; listas?: Record<string, unknown>; [c: string]: unknown }

/** Mismo redondeo que el kardex: 3 decimales. */
const r3 = (v: number) => Math.round((v + Number.EPSILON) * 1000) / 1000
const vivo = (r: Fila) => !r.del

export function validarArchivo(d: unknown): string | null {
  if (!d || typeof d !== 'object') return 'El archivo no es un JSON válido.'
  const o = d as ArchivoKardex
  if (!Array.isArray(o.items) || !Array.isArray(o.movs) || !Array.isArray(o.inicial)) {
    return 'Este archivo no parece ser inventario_datos.json del kardex (no trae artículos, saldo inicial y movimientos).'
  }
  return null
}

const lista = (d: ArchivoKardex, c: string) => (Array.isArray(d[c]) ? (d[c] as Fila[]) : [])

/**
 * Saldo de cada artículo calculado igual que el kardex:
 * conteo inicial + entradas − salidas, redondeado a 3 decimales.
 * Incluye todos los artículos vivos (los que no tienen movimientos quedan en 0).
 */
export function saldosKardex(d: ArchivoKardex): Record<string, number> {
  const s: Record<string, number> = {}
  for (const it of lista(d, 'items')) if (vivo(it) && it.id) s[it.id] = 0
  const sum = (id: unknown, v: number) => { const k = String(id); if (k in s) s[k] += v }
  for (const x of lista(d, 'inicial')) if (vivo(x)) sum(x.itemId, Number(x.fis) || 0)
  for (const m of lista(d, 'movs')) if (vivo(m)) sum(m.itemId, (Number(m.ent) || 0) - (Number(m.sal) || 0))
  for (const k of Object.keys(s)) s[k] = r3(s[k])
  return s
}

/** Cuántos registros vivos trae cada colección (para mostrar antes de importar). */
export function resumenArchivo(d: ArchivoKardex) {
  const c: Record<string, number> = {}
  for (const k of COLECCIONES) c[k] = lista(d, k).filter(vivo).length
  const items = lista(d, 'items').filter(vivo)
  return {
    colecciones: c,
    contables: items.filter(i => i.tipo === 'CONTABLE').length,
    extracontables: items.filter(i => i.tipo !== 'CONTABLE').length,
    guardado: (d.meta?.guardado as string) || null,
    guardadoPor: (d.meta?.guardadoPor as string) || null
  }
}

export interface Verificacion {
  articulos: number; coinciden: number
  diferencias: { id: string; codigo: string | null; nombre: string | null; tipo: string | null; antes: number | null; despues: number | null }[]
  conteos: Record<string, unknown>
}

type Rpc = (fn: string, args: Record<string, unknown>) => Promise<unknown>

// Tamaño de lote: el recorrido de Hunter trae ~250 vehículos por día.
const LOTE: Record<string, number> = { recorrido: 40, movs: 800, tomaLineas: 800 }

/**
 * Importa el archivo por lotes. Orden: artículos → saldo inicial → movimientos →
 * flota → el resto. Al final compara saldos antes (archivo) y después (base).
 */
export async function importarKardex(d: ArchivoKardex, archivo: string, rpc: Rpc,
  avance: (texto: string, pct: number) => void = () => undefined): Promise<{ importacion: string; verificacion: Verificacion }> {
  const err = validarArchivo(d); if (err) throw new Error(err)
  const antes = saldosKardex(d)
  const importacion = await rpc('importar_kardex_iniciar', { p: { archivo, meta: d.meta || {} } }) as string
  const orden = ['items', 'inicial', 'movs', 'flota', ...COLECCIONES.filter(c => !['items', 'inicial', 'movs', 'flota'].includes(c))]
  const total = orden.reduce((a, c) => a + lista(d, c).length, 0) + 1
  let hechos = 0
  for (const c of orden) {
    const filas = lista(d, c), tam = LOTE[c] || 1000
    for (let i = 0; i < filas.length; i += tam) {
      const lote = filas.slice(i, i + tam)
      avance(`${NOMBRE_COLECCION[c] || c}: ${Math.min(i + tam, filas.length).toLocaleString('es-EC')} de ${filas.length.toLocaleString('es-EC')}`, hechos / total)
      await rpc('importar_kardex_lote', { p_importacion: importacion, p_coleccion: c, p_filas: lote })
      hechos += lote.length
    }
  }
  avance('Listas', hechos / total)
  await rpc('importar_kardex_lote', { p_importacion: importacion, p_coleccion: 'listas', p_filas: [d.listas || {}] })
  avance('Verificando saldos…', 0.99)
  const verificacion = await rpc('importar_kardex_finalizar', { p_importacion: importacion, p_antes: antes }) as Verificacion
  avance('Listo', 1)
  return { importacion, verificacion }
}
