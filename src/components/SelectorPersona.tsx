// Elegir a una persona del personal (técnicos y personal de apoyo) filtrando primero por grupo:
// Técnicos de mecánica, de soldadura, Compras, Bodega, Controlistas… y se escribe el nombre o el código (autocompletar).
import { useMemo, useState } from 'react'
import { grupoPersona, todoElPersonal, type Catalogos } from '../lib/catalogos'
import Autocompletar from './Autocompletar'

export const gruposPersonal = (cat: Catalogos) => [...new Set(todoElPersonal(cat).filter(t => t.activo).map(t => grupoPersona(cat, t)))].sort()

export default function SelectorPersona({ cat, valor, onChange, etiqueta = 'Persona' }: { cat: Catalogos; valor: string; onChange: (id: string) => void; etiqueta?: string }) {
  const [grupo, setGrupo] = useState('')
  const grupos = useMemo(() => gruposPersonal(cat), [cat])
  const lista = todoElPersonal(cat).filter(p => p.activo && (!grupo || grupoPersona(cat, p) === grupo))
  return (
    <div className="space-y-1.5" data-selector-persona>
      <div className="flex flex-wrap gap-1">
        <button type="button" onClick={() => setGrupo('')} className={'px-2 py-1 rounded-lg text-[11px] font-bold border ' + (!grupo ? 'bg-industrial-navy text-white border-industrial-navy' : 'bg-white text-slate-600 border-slate-200')}>Todos</button>
        {grupos.map(g => <button key={g} type="button" onClick={() => setGrupo(g)} className={'px-2 py-1 rounded-lg text-[11px] font-bold border ' + (grupo === g ? 'bg-industrial-navy text-white border-industrial-navy' : 'bg-white text-slate-600 border-slate-200')}>{g}</button>)}
      </div>
      <Autocompletar etiqueta={etiqueta} vacio={`— Elija (${lista.length}) —`} valor={valor} onChange={onChange}
        opciones={lista.map(p => ({ id: p.id, texto: `${p.codigo} · ${p.nombres}`, sub: grupo ? undefined : grupoPersona(cat, p) }))} />
    </div>
  )
}
