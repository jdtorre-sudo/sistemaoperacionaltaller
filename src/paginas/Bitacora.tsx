// Bitácora de cambios del sistema (solo el maestro): qué se añadió, qué se quitó y qué se arregló, por fecha.
import { useMemo, useState } from 'react'
import { BITACORA, type CambioBitacora } from '../lib/bitacora'
import { exportarExcel } from '../lib/tableros'
import { TituloSeccion } from '../components/ui'

type Filtro = 'todo' | 'anadido' | 'quitado' | 'arreglo'
const FILTROS: { k: Filtro; n: string }[] = [
  { k: 'todo', n: 'Todo' }, { k: 'anadido', n: 'Se añadió' }, { k: 'quitado', n: 'Se quitó' }, { k: 'arreglo', n: 'Arreglos' },
]
const TIPOS = [
  { k: 'anadido', n: 'Se añadió', icono: 'fa-circle-plus', color: 'text-emerald-600' },
  { k: 'quitado', n: 'Se quitó', icono: 'fa-circle-minus', color: 'text-red-600' },
  { k: 'arreglo', n: 'Se arregló', icono: 'fa-wrench', color: 'text-amber-600' },
] as const
const MESES = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre']
const DIAS = ['domingo', 'lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado']
const fechaLarga = (f: string) => { const [a, m, d] = f.split('-').map(Number); const dt = new Date(a, m - 1, d); return `${DIAS[dt.getDay()]} ${d} de ${MESES[m - 1]} de ${a}` }
const sinTildes = (t: string) => t.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase()

export default function Bitacora() {
  const [q, setQ] = useState('')
  const [filtro, setFiltro] = useState<Filtro>('todo')

  const lista = useMemo(() => {
    const b = sinTildes(q.trim())
    return BITACORA.filter(c => (filtro === 'todo' || (c[filtro]?.length ?? 0) > 0) &&
      (!b || sinTildes([c.titulo, c.sql || '', c.fecha, ...(c.anadido || []), ...(c.quitado || []), ...(c.arreglo || [])].join(' ')).includes(b)))
  }, [q, filtro])

  const porFecha = useMemo(() => {
    const m = new Map<string, CambioBitacora[]>()
    for (const c of lista) m.set(c.fecha, [...(m.get(c.fecha) || []), c])
    return [...m.entries()].sort((a, b) => b[0].localeCompare(a[0]))
  }, [lista])

  const cuenta = (k: 'anadido' | 'quitado' | 'arreglo') => BITACORA.reduce((s, c) => s + (c[k]?.length || 0), 0)

  function excel() {
    const filas: unknown[][] = []
    for (const c of lista) for (const t of TIPOS) for (const x of c[t.k] || []) filas.push([c.fecha, c.sql || '', c.titulo, t.n, x])
    exportarExcel('bitacora_cambios', 'Bitácora de cambios del sistema', `${BITACORA[BITACORA.length - 1].fecha} a ${BITACORA[0].fecha}`,
      [['Entregas', BITACORA.length], ['Se añadió', cuenta('anadido')], ['Se quitó', cuenta('quitado')], ['Arreglos', cuenta('arreglo')]],
      [{ titulo: 'CAMBIOS', cab: ['FECHA', 'SQL', 'ENTREGA', 'TIPO', 'DETALLE'], filas }])
  }

  return (
    <div className="space-y-5">
      <TituloSeccion icono="fa-clock-rotate-left" titulo="Bitácora de cambios" subtitulo="Todo lo que se ha añadido, quitado o arreglado en el sistema, del más nuevo al más antiguo.">
        <button className="btn-gris" onClick={excel} data-excel-bitacora><i className="fa-solid fa-file-excel mr-1.5" />Excel</button>
      </TituloSeccion>

      <div className="grid grid-cols-2 md:grid-cols-4 gap-3">
        {[['Entregas', BITACORA.length, 'text-industrial-navy'], ['Se añadió', cuenta('anadido'), 'text-emerald-600'], ['Se quitó', cuenta('quitado'), 'text-red-600'], ['Arreglos', cuenta('arreglo'), 'text-amber-600']].map(([n, v, c]) => (
          <div key={n as string} className="bg-white rounded-2xl border border-slate-200 p-4">
            <p className="text-[11px] font-bold uppercase text-slate-400">{n}</p>
            <p className={`text-2xl font-black ${c}`}>{v}</p>
          </div>
        ))}
      </div>

      <div className="flex flex-col sm:flex-row gap-3">
        <input className="campo-texto flex-1" placeholder="Buscar (ej. actas, montacargas, 089)…" value={q} onChange={e => setQ(e.target.value)} data-buscar-bitacora />
        <div className="flex gap-1 flex-wrap">
          {FILTROS.map(f => (
            <button key={f.k} onClick={() => setFiltro(f.k)} data-filtro-bitacora={f.k}
              className={'px-3 py-2 rounded-xl text-xs font-bold border ' + (filtro === f.k ? 'bg-industrial-navy text-white border-industrial-navy' : 'bg-white text-slate-600 border-slate-200')}>{f.n}</button>
          ))}
        </div>
      </div>

      {!porFecha.length && <p className="text-sm text-slate-400">No hay cambios con esa búsqueda.</p>}

      {porFecha.map(([f, cambios]) => (
        <section key={f} className="space-y-2" data-dia-bitacora={f}>
          <h3 className="text-xs font-black uppercase tracking-widest text-slate-500"><i className="fa-solid fa-calendar-day mr-1.5 text-industrial-red" />{fechaLarga(f)}</h3>
          {cambios.map((c, i) => (
            <div key={i} className="bg-white rounded-2xl border border-slate-200 p-4 space-y-2" data-cambio-bitacora>
              <div className="flex items-center gap-2 flex-wrap">
                {c.sql && <span className="bg-slate-100 text-slate-600 text-[10px] font-black px-2 py-0.5 rounded-full">SQL {c.sql}</span>}
                <p className="font-extrabold text-industrial-navy">{c.titulo}</p>
              </div>
              {TIPOS.map(t => (c[t.k]?.length ? (
                <div key={t.k}>
                  <p className={`text-[11px] font-black uppercase ${t.color}`}><i className={`fa-solid ${t.icono} mr-1`} />{t.n}</p>
                  <ul className="list-disc ml-5 text-sm text-slate-700 space-y-0.5">{c[t.k]!.map((x, j) => <li key={j}>{x}</li>)}</ul>
                </div>
              ) : null))}
            </div>
          ))}
        </section>
      ))}
    </div>
  )
}
