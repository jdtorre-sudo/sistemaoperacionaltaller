// Tempario de consulta: las horas estándar de cada trabajo, por taller y sistema (cápsula). Solo lectura.
import { useEffect, useState } from 'react'
import { supabase } from '../lib/supabase'
import { cargarCatalogos, type Catalogos } from '../lib/catalogos'
import { hm } from '../lib/formato'
import { norm } from '../lib/inventario'
import { Cargando, TituloSeccion } from '../components/ui'
import { ChipsFiltro } from '../components/TablaKardex'

interface Fila { id: string; sistema_id: string; nombre: string; horas_estandar: number; orden: number }
interface Complejidad { id: string; codigo: string; nombre: string; multiplicador: number; orden: number }

export default function Tempario() {
  const [cat, setCat] = useState<Catalogos | null>(null)
  const [filas, setFilas] = useState<Fila[] | null>(null)
  const [comp, setComp] = useState<Complejidad[]>([])
  const [taller, setTaller] = useState('mecanica')
  const [q, setQ] = useState('')
  const [abierto, setAbierto] = useState<string | null>(null)
  useEffect(() => {
    void cargarCatalogos().then(setCat)
    void supabase.from('intervenciones').select('id, sistema_id, nombre, horas_estandar, orden').eq('activo', true).order('orden').order('nombre').then(r => setFilas((r.data || []) as Fila[]))
    void supabase.from('complejidades').select('id, codigo, nombre, multiplicador, orden').eq('activo', true).order('orden').then(r => setComp((r.data || []) as Complejidad[]))
  }, [])
  if (!cat || !filas) return <Cargando />
  const t = norm(q)
  const sistemas = cat.sistemas.filter(s => s.activo && s.taller === taller)
  const grupos = sistemas.map(s => ({ s, l: filas.filter(f => f.sistema_id === s.id && (!t || norm(`${s.nombre} ${f.nombre}`).includes(t))) })).filter(g => g.l.length)
  return (
    <section className="space-y-4" data-tempario>
      <TituloSeccion icono="fa-stopwatch" titulo="Tempario" subtitulo="Horas estándar de cada trabajo. Su producción se calcula con estas horas × la cantidad × la complejidad." />
      <div className="flex flex-wrap items-center gap-2">
        <ChipsFiltro opciones={[['mecanica', 'Mecánica'], ['soldadura', 'Soldadura']]} valor={taller} onChange={v => { setTaller(v); setAbierto(null) }} />
        <input className="campo-texto w-full sm:w-80" aria-label="Buscar en el tempario" placeholder="Buscar trabajo o sistema (ej. embrague, alternador)…" value={q} onChange={e => setQ(e.target.value)} />
      </div>
      {comp.length > 0 && <div className="flex flex-wrap gap-2 text-[11px] text-slate-600"><b className="uppercase text-slate-400">Complejidad:</b>
        {comp.map(c => <span key={c.id} className="bg-slate-100 border border-slate-200 rounded-full px-2 py-0.5">{c.nombre} × {Number(c.multiplicador).toLocaleString('es-EC')}</span>)}</div>}
      <div className="space-y-2">
        {grupos.map(({ s, l }) => {
          const ver = !!t || abierto === s.id
          return (
            <div key={s.id} className="tarjeta overflow-hidden" data-sistema={s.nombre}>
              <button type="button" className="w-full flex items-center gap-3 p-3 text-left hover:bg-slate-50" onClick={() => setAbierto(abierto === s.id ? null : s.id)}>
                <span className="w-9 h-9 rounded-xl bg-industrial-navy flex items-center justify-center shrink-0"><i className={`fa-solid ${s.icono || 'fa-gear'} text-white`} /></span>
                <b className="flex-1 text-sm text-slate-800">{s.nombre}</b>
                <span className="text-[11px] text-slate-500">{l.length} trabajo(s)</span>
                <i className={`fa-solid fa-chevron-${ver ? 'up' : 'down'} text-slate-400`} />
              </button>
              {ver && <table className="w-full text-xs border-t border-slate-100"><tbody className="divide-y divide-slate-100">
                {l.map(f => <tr key={f.id}><td className="px-3 py-2">{f.nombre}</td><td className="px-3 py-2 text-right font-bold font-mono whitespace-nowrap">{hm(f.horas_estandar)} h</td></tr>)}
              </tbody></table>}
            </div>
          )
        })}
        {!grupos.length && <p className="text-xs text-slate-400">Nada con “{q}”.</p>}
      </div>
      <p className="text-[11px] text-slate-500">Las horas se leen como horas:minutos (1:30 = una hora y media). Si un tiempo no le parece real, coménteselo al supervisor: el tempario lo ajusta el maestro.</p>
    </section>
  )
}
