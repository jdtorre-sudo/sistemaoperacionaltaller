import { useMemo, useState } from 'react'
import type { Conductor } from '../lib/tipos'

/** Quita tildes y pasa a mayúsculas para comparar ("Pérez" = "PEREZ"). */
const normal = (t: string) => t.normalize('NFD').replace(/[̀-ͯ]/g, '').toUpperCase()

/**
 * Elegir un chofer escribiendo parte del apellido, del nombre o de la cédula (en cualquier orden:
 * "perez juan" encuentra a PEREZ ... JUAN ...). Muestra APELLIDOS NOMBRES · cédula.
 */
export default function BuscadorChofer({ conductores, valor, onChange, etiqueta = 'Chofer', vacio, inactivos = false }: {
  conductores: Conductor[]; valor?: string | null; onChange: (id: string) => void
  etiqueta?: string; vacio?: string; inactivos?: boolean
}) {
  const [texto, setTexto] = useState('')
  const [abierto, setAbierto] = useState(false)
  const lista = useMemo(() => (inactivos ? conductores : conductores.filter(c => c.activo))
    .slice().sort((a, b) => `${a.apellidos} ${a.nombres}`.localeCompare(`${b.apellidos} ${b.nombres}`, 'es')), [conductores, inactivos])
  const hallados = useMemo(() => {
    const palabras = normal(texto).split(/\s+/).filter(Boolean)
    return lista.filter(c => { const t = normal(`${c.apellidos} ${c.nombres} ${c.cedula}`); return palabras.every(p => t.includes(p)) }).slice(0, 40)
  }, [texto, lista])
  const elegido = conductores.find(c => c.id === valor)
  const elegir = (id: string) => { onChange(id); setTexto(''); setAbierto(false) }

  if (elegido) return (
    <div className="campo-texto flex items-center justify-between gap-2" data-chofer-elegido>
      <span className="truncate"><b>{elegido.apellidos} {elegido.nombres}</b> <span className="text-slate-500">· {elegido.cedula}{elegido.activo ? '' : ' (inactivo)'}</span></span>
      <button type="button" className="text-industrial-blue text-xs font-bold shrink-0" onClick={() => { onChange(''); setAbierto(true) }}>Cambiar</button>
    </div>
  )
  return (
    <div className="relative">
      <i className="fa-solid fa-magnifying-glass absolute left-3 top-3 text-slate-400 text-xs" />
      <input className="campo-texto pl-8" inputMode="search" aria-label={etiqueta} placeholder="Escriba apellido, nombre o cédula" value={texto}
        onChange={e => { setTexto(e.target.value); setAbierto(true) }} onFocus={() => setAbierto(true)} onBlur={() => setTimeout(() => setAbierto(false), 200)} />
      {abierto && (
        <div className="absolute z-30 mt-1 w-full max-h-64 overflow-y-auto bg-white border border-slate-200 rounded-2xl shadow-xl divide-y divide-slate-100" data-lista-choferes>
          {vacio && <button type="button" className="w-full text-left p-2.5 text-xs text-slate-500 hover:bg-blue-50" onMouseDown={e => e.preventDefault()} onClick={() => elegir('')}>{vacio}</button>}
          {hallados.map(c => (
            <button type="button" key={c.id} data-chofer-opcion className="w-full text-left p-2.5 text-xs hover:bg-blue-50" onMouseDown={e => e.preventDefault()} onClick={() => elegir(c.id)}>
              <b>{c.apellidos} {c.nombres}</b> <span className="text-slate-500">· {c.cedula}{c.activo ? '' : ' (inactivo)'}</span>
            </button>
          ))}
          {hallados.length === 0 && <p className="p-2.5 text-[11px] text-slate-500">No hay chofer con “{texto}”.</p>}
        </div>
      )}
    </div>
  )
}
