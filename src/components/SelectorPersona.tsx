// Elegir a una persona del personal (técnicos y personal de apoyo) filtrando primero por grupo:
// Técnicos de mecánica, de soldadura, Compras, Bodega, Controlistas… y con buscador por nombre o código.
import { useMemo, useState } from 'react'
import { grupoPersona, todoElPersonal, type Catalogos } from '../lib/catalogos'
import { norm } from '../lib/inventario'

export const gruposPersonal = (cat: Catalogos) => [...new Set(todoElPersonal(cat).filter(t => t.activo).map(t => grupoPersona(cat, t)))].sort()

export default function SelectorPersona({ cat, valor, onChange, etiqueta = 'Persona' }: { cat: Catalogos; valor: string; onChange: (id: string) => void; etiqueta?: string }) {
  const [grupo, setGrupo] = useState('')
  const [q, setQ] = useState('')
  const grupos = useMemo(() => gruposPersonal(cat), [cat])
  const t = norm(q)
  const lista = todoElPersonal(cat).filter(p => p.activo && (!grupo || grupoPersona(cat, p) === grupo) && (!t || norm(`${p.codigo} ${p.nombres}`).includes(t)))
  return (
    <div className="space-y-1.5" data-selector-persona>
      <div className="flex flex-wrap gap-1">
        <button type="button" onClick={() => setGrupo('')} className={'px-2 py-1 rounded-lg text-[11px] font-bold border ' + (!grupo ? 'bg-industrial-navy text-white border-industrial-navy' : 'bg-white text-slate-600 border-slate-200')}>Todos</button>
        {grupos.map(g => <button key={g} type="button" onClick={() => setGrupo(g)} className={'px-2 py-1 rounded-lg text-[11px] font-bold border ' + (grupo === g ? 'bg-industrial-navy text-white border-industrial-navy' : 'bg-white text-slate-600 border-slate-200')}>{g}</button>)}
      </div>
      <div className="flex gap-2">
        <input className="campo-texto !w-40" placeholder="Buscar…" aria-label="Buscar persona" value={q} onChange={e => setQ(e.target.value)} />
        <select className="campo-texto flex-1" aria-label={etiqueta} value={valor} onChange={e => onChange(e.target.value)}>
          <option value="">— Elija ({lista.length}) —</option>
          {lista.map(p => <option key={p.id} value={p.id}>{p.codigo} · {p.nombres}{grupo ? '' : ` · ${grupoPersona(cat, p)}`}</option>)}
        </select>
      </div>
    </div>
  )
}
