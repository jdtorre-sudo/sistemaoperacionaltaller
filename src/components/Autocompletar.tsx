// Autocompletar (102): se escribe y aparecen las coincidencias (por código o nombre); con Enter o un toque
// se elige. Ya no hay que buscar en una lista larga. Debajo queda la lista de siempre (oculta) para
// que todo lo demás siga funcionando igual.
import { useEffect, useMemo, useRef, useState } from 'react'

/** Para comparar sin tildes ni mayúsculas. */
const norm = (s: unknown) => String(s ?? '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toUpperCase().replace(/\s+/g, ' ').trim()

export interface OpcionAuto { id: string; texto: string; sub?: string; buscar?: string }

/** Opciones de técnicos o personal: «M01 · Carlos Mora». */
export const opcionesPersonas = (l: { id: string; codigo?: string | null; nombres: string; activo?: boolean }[], extra?: (p: { id: string }) => string) =>
  l.filter(p => p.activo !== false).map(p => ({ id: p.id, texto: `${p.codigo ? p.codigo + ' · ' : ''}${p.nombres}`, sub: extra?.(p) }))

export default function Autocompletar({ opciones, valor, onChange, etiqueta, placeholder, vacio = '—', disabled, className, datos }: {
  opciones: OpcionAuto[]; valor: string; onChange: (id: string) => void; etiqueta: string; placeholder?: string; vacio?: string
  disabled?: boolean; className?: string; datos?: Record<string, string>
}) {
  const elegido = opciones.find(o => o.id === valor)
  const [q, setQ] = useState(elegido?.texto || '')
  const [abierto, setAbierto] = useState(false)
  const [i, setI] = useState(0)
  const caja = useRef<HTMLInputElement>(null)
  // Si el valor cambia desde afuera (o se elige en la lista oculta), el texto lo sigue
  useEffect(() => { if (!abierto) setQ(elegido?.texto || '') }, [valor, elegido?.texto])
  const vis = useMemo(() => {
    const t = norm(q)
    if (!t || (elegido && q === elegido.texto)) return opciones.slice(0, 50)
    const pal = t.split(/\s+/).filter(Boolean)
    const l = opciones.filter(o => { const h = norm(`${o.texto} ${o.sub || ''} ${o.buscar || ''}`); return pal.every(p => h.includes(p)) })
    return l.sort((a, b) => Number(norm(b.texto).startsWith(t)) - Number(norm(a.texto).startsWith(t))).slice(0, 50)
  }, [q, opciones, elegido])
  const elegir = (o: OpcionAuto | null) => { onChange(o ? o.id : ''); setQ(o ? o.texto : ''); setAbierto(false) }
  return <>
    {/* Lista de siempre, oculta: la usa el autocompletar por dentro */}
    <select aria-label={etiqueta} tabIndex={-1} className="sr-only" value={valor} disabled={disabled} onChange={e => onChange(e.target.value)} {...datos}>
      <option value="">{vacio}</option>
      {opciones.map(o => <option key={o.id} value={o.id}>{o.texto}{o.sub ? ` (${o.sub})` : ''}</option>)}
    </select>
    <div className={'relative ' + (className || '')} data-autocompletar={etiqueta}>
      <input ref={caja} aria-label={`Escribir ${etiqueta.toLowerCase()}`} className="campo-texto pr-7" autoComplete="off" disabled={disabled}
        placeholder={placeholder || 'Código o nombre…'} value={q}
        onFocus={e => { setAbierto(true); setI(0); e.target.select() }}
        onBlur={() => setTimeout(() => {
          setAbierto(false)
          if (!q.trim()) { if (valor) onChange(''); return }
          // Si lo escrito coincide con una sola opción, queda elegida; si no, vuelve a lo que estaba
          const t = norm(q); const exacta = opciones.filter(o => norm(o.texto) === t || norm(o.texto).startsWith(t + ' '))
          if (exacta.length === 1) elegir(exacta[0]); else if (vis.length === 1) elegir(vis[0]); else setQ(elegido?.texto || '')
        }, 180)}
        onChange={e => { setQ(e.target.value); setAbierto(true); setI(0) }}
        onKeyDown={e => {
          if (e.key === 'ArrowDown') { e.preventDefault(); setAbierto(true); setI(x => Math.min(x + 1, vis.length - 1)) }
          else if (e.key === 'ArrowUp') { e.preventDefault(); setI(x => Math.max(x - 1, 0)) }
          else if (e.key === 'Enter' && abierto && vis[i]) { e.preventDefault(); elegir(vis[i]); caja.current?.blur() }
          else if (e.key === 'Escape') { setAbierto(false); setQ(elegido?.texto || '') }
        }} />
      {valor && !disabled && <button type="button" tabIndex={-1} aria-label="Quitar" className="absolute right-2 top-1/2 -translate-y-1/2 text-slate-400 hover:text-industrial-red text-xs" onMouseDown={e => { e.preventDefault(); elegir(null) }}><i className="fa-solid fa-xmark" /></button>}
      {abierto && !disabled && <div className="absolute z-50 left-0 right-0 mt-1 bg-white border border-slate-300 rounded-xl shadow-xl max-h-64 overflow-y-auto divide-y divide-slate-100" role="listbox">
        {vis.map((o, k) => <button key={o.id} type="button" role="option" aria-selected={k === i} data-opcion-auto={o.texto}
          className={'w-full text-left px-3 py-2 text-xs flex gap-2 ' + (k === i ? 'bg-blue-50' : 'hover:bg-slate-50') + (o.id === valor ? ' font-black' : '')}
          onMouseDown={e => { e.preventDefault(); elegir(o) }}><span className="flex-1">{o.texto}</span>{o.sub && <span className="text-slate-400">{o.sub}</span>}</button>)}
        {!vis.length && <p className="px-3 py-2 text-xs text-slate-400">Nada coincide con «{q}».</p>}
      </div>}
    </div>
  </>
}
