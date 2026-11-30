// Buscador de proveedores: encuentra por razón social, nombre comercial (ej. TRUCKING) o RUC.
// Muestra su propia lista (funciona igual en computadora y celular).
import { useEffect, useMemo, useState } from 'react'
import { supabase } from '../lib/supabase'

export interface ProveedorCorto { id: string; nombre: string; nombre_comercial?: string | null; ruc?: string | null; tipo?: string | null }
let cache: ProveedorCorto[] | null = null
export async function leerProveedoresBusqueda(forzar = false): Promise<ProveedorCorto[]> {
  if (cache && !forzar) return cache
  const r = await supabase.from('proveedores').select('id, nombre, nombre_comercial, ruc, tipo').eq('activo', true).order('nombre')
  cache = (r.data || []) as ProveedorCorto[]
  return cache
}
/** Nombre para mostrar: “TRUCKING (VERGARA OTTO LUGO)”. */
export const nombreProveedor = (p?: ProveedorCorto | null) => !p ? '' : p.nombre_comercial ? `${p.nombre_comercial} (${p.nombre})` : p.nombre
const norm = (s: unknown) => String(s ?? '').normalize('NFD').replace(/[̀-ͯ]/g, '').toUpperCase().replace(/[^A-Z0-9]/g, '')

export default function SelectorProveedor({ valor, onChange, filtro, placeholder, etiqueta = 'Proveedor' }: {
  valor: string; onChange: (id: string) => void; filtro?: (p: ProveedorCorto) => boolean; placeholder?: string; etiqueta?: string
}) {
  const [lista, setLista] = useState<ProveedorCorto[]>(cache || [])
  const [q, setQ] = useState('')
  const [abierto, setAbierto] = useState(false)
  useEffect(() => { void leerProveedoresBusqueda().then(setLista) }, [])
  const elegido = lista.find(p => p.id === valor)
  const vis = useMemo(() => {
    const t = norm(q)
    return lista.filter(p => (!filtro || filtro(p)) && (!t || norm(`${p.nombre} ${p.nombre_comercial || ''} ${p.ruc || ''}`).includes(t))).slice(0, 40)
  }, [lista, q, filtro])
  if (elegido && !abierto) return (
    <div className="flex items-center gap-2 campo-texto !py-1.5" data-proveedor-elegido>
      <span className="flex-1 truncate"><b>{elegido.nombre_comercial || elegido.nombre}</b>{elegido.nombre_comercial && <span className="text-slate-500 text-xs"> · {elegido.nombre}</span>}</span>
      <button type="button" className="text-industrial-blue text-xs font-bold" onClick={() => { setQ(''); setAbierto(true) }}>Cambiar</button>
    </div>
  )
  return (
    <div className="relative">
      <input aria-label={etiqueta} className="campo-texto" autoComplete="off" placeholder={placeholder || 'Buscar por nombre, nombre comercial o RUC…'} value={q}
        onFocus={() => setAbierto(true)} onBlur={() => setTimeout(() => setAbierto(false), 200)} onChange={e => { setQ(e.target.value); setAbierto(true) }} />
      {abierto && <div className="absolute z-50 left-0 right-0 mt-1 bg-white border border-slate-300 rounded-xl shadow-xl max-h-64 overflow-y-auto divide-y divide-slate-100" data-lista-proveedores>
        {vis.map(p => <button key={p.id} type="button" className="w-full text-left px-3 py-2 text-xs hover:bg-blue-50" onPointerDown={e => e.preventDefault()} onClick={() => { onChange(p.id); setAbierto(false); setQ('') }}>
          <b>{p.nombre_comercial || p.nombre}</b>{p.nombre_comercial && <span className="text-slate-500"> · {p.nombre}</span>}{p.ruc && <span className="text-slate-400"> · {p.ruc}</span>}</button>)}
        {!vis.length && <p className="px-3 py-2 text-xs text-slate-400">Sin resultados. Créelo en Maestros → Proveedores.</p>}
      </div>}
    </div>
  )
}
