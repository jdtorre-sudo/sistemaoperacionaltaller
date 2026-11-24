// Tabla de datos del kardex: encabezado fijo, orden por columna, números a la derecha
// y "ver más" para listas largas (como las grillas de kardex_bodega.html).
import { useMemo, useState, type ReactNode } from 'react'
import { fD, fM, fN } from '../lib/inventario'

export interface Col<T> {
  k: string; h: string
  /** valor para ordenar y mostrar (si no hay render) */
  v?: (r: T) => unknown
  render?: (r: T) => ReactNode
  num?: boolean; dinero?: boolean; fecha?: boolean; dec?: number
  cls?: string | ((r: T) => string)
  ancho?: string
}

export function TablaKardex<T extends { id: string }>({ cols, filas, onClic, limiteInicial = 300, vacio = 'Sin datos', alto = '70vh', claseFila }: {
  cols: Col<T>[]; filas: T[]; onClic?: (r: T) => void; limiteInicial?: number; vacio?: string; alto?: string; claseFila?: (r: T) => string
}) {
  const [orden, setOrden] = useState<{ k: string; asc: boolean } | null>(null)
  const [limite, setLimite] = useState(limiteInicial)
  const valor = (c: Col<T>, r: T) => (c.v ? c.v(r) : (r as Record<string, unknown>)[c.k])
  const ordenadas = useMemo(() => {
    if (!orden) return filas
    const c = cols.find(x => x.k === orden.k); if (!c) return filas
    return [...filas].sort((a, b) => {
      const x = valor(c, a), y = valor(c, b)
      if (x === y) return 0
      if (x === null || x === undefined || x === '') return 1
      if (y === null || y === undefined || y === '') return -1
      const r = typeof x === 'number' && typeof y === 'number' ? x - y : String(x).localeCompare(String(y), 'es', { numeric: true })
      return orden.asc ? r : -r
    })
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [filas, orden])
  const vis = ordenadas.slice(0, limite)
  const mostrar = (c: Col<T>, r: T): ReactNode => {
    if (c.render) return c.render(r)
    const v = valor(c, r)
    if (c.dinero) return fM(v as number)
    if (c.num) return fN(v as number, c.dec ?? 2)
    if (c.fecha) return fD(v as string)
    return v === null || v === undefined ? '' : String(v)
  }
  return (
    <div className="tarjeta overflow-hidden">
      <div className="overflow-auto custom-scrollbar" style={{ maxHeight: alto }}>
        <table className="w-full text-xs">
          <thead className="bg-slate-50 text-slate-500 uppercase text-[10px] font-bold tracking-wide sticky top-0 z-10 shadow-[0_1px_0_#e2e8f0]">
            <tr>
              {cols.map(c => (
                <th key={c.k} className={'py-2.5 px-3 whitespace-nowrap cursor-pointer select-none hover:text-industrial-navy ' + (c.num || c.dinero ? 'text-right' : 'text-left')}
                  style={c.ancho ? { minWidth: c.ancho } : undefined}
                  onClick={() => setOrden(o => o?.k === c.k ? (o.asc ? { k: c.k, asc: false } : null) : { k: c.k, asc: true })}>
                  {c.h}{orden?.k === c.k && <i className={`fa-solid ${orden.asc ? 'fa-arrow-up' : 'fa-arrow-down'} ml-1`} />}
                </th>
              ))}
            </tr>
          </thead>
          <tbody className="divide-y divide-slate-100">
            {vis.map(r => (
              <tr key={r.id} onClick={onClic ? () => onClic(r) : undefined}
                className={(onClic ? 'cursor-pointer hover:bg-blue-50/50 ' : 'hover:bg-slate-50/60 ') + (claseFila ? claseFila(r) : '')}>
                {cols.map(c => {
                  const extra = typeof c.cls === 'function' ? c.cls(r) : c.cls || ''
                  return <td key={c.k} className={'py-2 px-3 align-top ' + (c.num || c.dinero ? 'text-right tabular-nums whitespace-nowrap ' : '') + extra}>{mostrar(c, r)}</td>
                })}
              </tr>
            ))}
            {!vis.length && <tr><td colSpan={cols.length} className="py-8 text-center text-slate-400 font-semibold">{vacio}</td></tr>}
          </tbody>
        </table>
      </div>
      {ordenadas.length > limite && (
        <div className="p-2 text-center border-t border-slate-100">
          <button type="button" className="btn-gris" onClick={() => setLimite(l => l + 500)}>Ver más ({fN(ordenadas.length - limite, 0)} restantes)</button>
        </div>
      )}
    </div>
  )
}

/** Píldora de tipo CONTABLE / EXTRACONTABLE */
export function PildoraTipo({ tipo }: { tipo?: string | null }) {
  if (!tipo) return null
  return tipo === 'CONTABLE'
    ? <span className="inline-block px-2 py-0.5 rounded-full text-[10px] font-bold border bg-blue-50 text-industrial-blue border-blue-200">CONTABLE</span>
    : <span className="inline-block px-2 py-0.5 rounded-full text-[10px] font-bold border bg-violet-50 text-violet-700 border-violet-200">EXTRACONTABLE</span>
}

/** Botones tipo "chip" para filtros (Todos / Contables / Extracontables…). */
export function ChipsFiltro({ opciones, valor, onChange }: { opciones: [string, string][]; valor: string; onChange: (v: string) => void }) {
  return (
    <div className="flex flex-wrap gap-1">
      {opciones.map(([k, n]) => (
        <button key={k} type="button" onClick={() => onChange(k)}
          className={'py-1 px-2.5 border rounded-lg text-[11px] font-bold transition ' + (valor === k ? 'bg-industrial-navy text-white border-industrial-navy' : 'bg-white text-slate-600 border-slate-200 hover:bg-slate-50')}>{n}</button>
      ))}
    </div>
  )
}

/** Tarjeta de indicador compacta (como .card del kardex). */
export function Tarjeta({ k, v, s, tono }: { k: ReactNode; v: ReactNode; s?: ReactNode; tono?: 'ok' | 'mal' | 'alerta' | 'azul' }) {
  const borde = { ok: 'border-l-emerald-500', mal: 'border-l-industrial-red', alerta: 'border-l-amber-500', azul: 'border-l-industrial-blue' }[tono || 'azul'] || ''
  return (
    <div className={`tarjeta p-3.5 border-l-4 ${tono ? borde : 'border-l-slate-200'}`}>
      <p className="text-[10px] font-bold uppercase text-slate-400 tracking-wide">{k}</p>
      <p className="text-xl font-black text-slate-800 mt-0.5">{v}</p>
      {s && <p className="text-[11px] text-slate-500 mt-0.5">{s}</p>}
    </div>
  )
}
