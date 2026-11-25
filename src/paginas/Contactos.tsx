/* eslint-disable @typescript-eslint/no-explicit-any */
// Directorio interno del taller: técnicos de Maestros con teléfono y disponibilidad de hoy.
import { useEffect, useState } from 'react'
import { nombreTaller } from '../lib/formato'
import { leer } from '../lib/tableros'
import { Aviso, Cargando, TituloSeccion } from '../components/ui'
import { ChipsFiltro } from '../components/TablaKardex'

export default function Contactos() {
  const [lista, setLista] = useState<any[] | null>(null)
  const [error, setError] = useState('')
  const [taller, setTaller] = useState('')
  const [q, setQ] = useState('')
  useEffect(() => { leer<any[]>('contactos_taller', {}).then(setLista).catch(e => setError((e as Error).message)) }, [])
  const vis = (lista || []).filter(c => (!taller || c.especialidad === taller || c.especialidad === 'ambas') && (!q || `${c.codigo} ${c.nombres} ${c.cargo || ''}`.toLowerCase().includes(q.toLowerCase())))
  return (
    <section className="space-y-5">
      <TituloSeccion icono="fa-address-book" titulo="Directorio interno del taller" subtitulo="Teléfonos del personal técnico y quién está disponible hoy." />
      <div className="flex flex-wrap items-center gap-2">
        <ChipsFiltro opciones={[['', 'Todos'], ['mecanica', 'Mecánica'], ['soldadura', 'Soldadura']]} valor={taller} onChange={setTaller} />
        <input className="campo-texto w-auto !py-1.5" placeholder="Buscar nombre o código" value={q} onChange={e => setQ(e.target.value)} />
      </div>
      {error ? <Aviso tipo="alerta">{error}</Aviso> : !lista ? <Cargando /> : (
        <div className="grid grid-cols-1 sm:grid-cols-2 xl:grid-cols-4 gap-4">
          {vis.map(c => (
            <div key={c.codigo} data-contacto={c.codigo} className="bg-slate-50 p-4 rounded-3xl border border-slate-200 space-y-2 text-xs flex flex-col justify-between">
              <div>
                <div className="flex justify-between items-start gap-2">
                  <h4 className="font-black text-slate-800 text-sm">{c.nombres}</h4>
                  {c.ausente ? <span className="bg-rose-100 text-rose-700 text-[9px] font-extrabold px-2 py-0.5 rounded-full whitespace-nowrap">{c.ausente}</span>
                    : <span className="bg-emerald-100 text-emerald-700 text-[9px] font-extrabold px-2 py-0.5 rounded-full">Disponible</span>}
                </div>
                <p className="text-industrial-blue font-semibold mt-0.5">{c.cargo || nombreTaller(c.especialidad)}</p>
                <p className="text-slate-500">{c.codigo} · {nombreTaller(c.especialidad)}{c.turno ? ` · ${c.turno}` : ''}</p>
              </div>
              <div className="space-y-1.5 pt-2 border-t border-slate-200">
                {c.telefono ? <a href={`tel:${c.telefono}`} className="flex items-center gap-2 font-bold text-slate-700 hover:text-industrial-blue"><i className="fa-solid fa-phone text-industrial-red" />{c.telefono}</a>
                  : <span className="text-slate-400">Sin teléfono registrado</span>}
                {c.telefono && <a href={`https://wa.me/${String(c.telefono).replace(/\D/g, '').replace(/^0/, '593')}`} target="_blank" rel="noreferrer" className="flex items-center gap-2 text-emerald-700 font-bold hover:underline"><i className="fa-brands fa-whatsapp" />WhatsApp</a>}
                {c.contacto_emergencia && <p className="text-slate-500"><i className="fa-solid fa-kit-medical mr-1 text-amber-600" />Emergencia: {c.contacto_emergencia}</p>}
              </div>
            </div>
          ))}
          {!vis.length && <p className="text-xs text-slate-400">No hay contactos con ese filtro.</p>}
        </div>
      )}
    </section>
  )
}
