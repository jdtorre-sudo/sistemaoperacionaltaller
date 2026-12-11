// Cargar la receta de mantenimiento preventivo en la OT: plan + intervalo (6K, 12K…) → tareas a la orden.
import { useEffect, useMemo, useState } from 'react'
import { supabase, ok, mensajeError } from '../../lib/supabase'
import { ACCIONES, cargarPlanes, claveK, intervaloSugerido, intervalos, type Plan, type TareaPlan } from '../../lib/recetas'
import { fN } from '../../lib/inventario'
import type { Tecnico } from '../../lib/tipos'
import { Aviso, Cargando, Campo, Modal, useToast } from '../ui'

const sinTilde = (x: string) => x.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/\s+/g, ' ').trim()

export default function ModalReceta({ ot, lectura, tecnicos, planInicial, kmInicial, onCerrar, onListo }: {
  ot: { id: string; numero: string }; lectura: number | null; tecnicos: Tecnico[]; onCerrar: () => void; onListo: () => void
  /** Desde la cápsula Lubricación / preventivo: el plan y el intervalo que se tocaron. */
  planInicial?: string; kmInicial?: number
}) {
  const toast = useToast()
  const [d, setD] = useState<{ planes: Plan[]; tareas: TareaPlan[] } | null>(null)
  const [nombres, setNombres] = useState<Record<string, string>>({})
  const [planId, setPlanId] = useState('')
  const [km, setKm] = useState(0)
  const [marcadas, setMarcadas] = useState<Set<string>>(new Set())
  const [tecs, setTecs] = useState<string[]>([])
  /** Técnico propio de cada tarea (id de la tarea → id del técnico). Vacío = igual que el general. */
  const [porTarea, setPorTarea] = useState<Record<string, string>>({})
  const [guardando, setGuardando] = useState(false)
  const [error, setError] = useState('')

  useEffect(() => {
    cargarPlanes().then(async r => {
      setD(r)
      const p0 = r.planes.find(p => p.id === planInicial) || r.planes[0]
      if (p0) { setPlanId(p0.id); setKm(kmInicial && p0.id === planInicial ? kmInicial : intervaloSugerido(p0, lectura)) }
      const ids = [...new Set(r.tareas.map(t => t.intervencion_id).filter(Boolean))] as string[]
      if (ids.length) {
        const l = ok(await supabase.from('intervenciones').select('id, nombre').in('id', ids)) as { id: string; nombre: string }[]
        setNombres(Object.fromEntries(l.map(x => [x.id, x.nombre])))
      }
    }).catch(e => setError(mensajeError(e)))
  }, [lectura])
  /** Nombre del trabajo del tempario, solo si es distinto al de la tarea (si es igual no hace falta mostrarlo). */
  const otroNombre = (t: TareaPlan) => { const n = t.intervencion_id ? nombres[t.intervencion_id] : ''; return n && sinTilde(n) !== sinTilde(t.descripcion) ? n : '' }

  const plan = d?.planes.find(p => p.id === planId)
  const lista = useMemo(() => (d?.tareas || []).filter(t => t.plan_id === planId && t.acciones[String(km)]), [d, planId, km])
  // Al cambiar de plan o intervalo: marcar todo menos lo "solo si la inspección lo indica"
  useEffect(() => { setMarcadas(new Set(lista.filter(t => t.acciones[String(km)] !== 'RCS').map(t => t.id))) }, [lista, km])

  const elegidas = lista.filter(t => marcadas.has(t.id))
  // Desde el 066 cada tarea entra como trabajo (si no tiene uno en el tempario, se crea con su mismo nombre).
  /** Tareas marcadas que usan el mismo trabajo del tempario: ese trabajo entra una sola vez en la OT. */
  const repetidos = Object.values(elegidas.filter(t => t.intervencion_id).reduce((m, t) => { const k = t.intervencion_id!; (m[k] = m[k] || []).push(t.descripcion); return m }, {} as Record<string, string[]>)).filter(l => l.length > 1)
  const sinTecnico = tecs.length ? 0 : elegidas.filter(t => !porTarea[t.id]).length
  const categorias = [...new Set(lista.map(t => t.categoria))]
  const mecanicos = tecnicos.filter(t => t.activo && t.especialidad !== 'soldadura' && t.especialidad !== 'friccion')

  async function cargar() {
    if (!plan || !elegidas.length) return
    if (sinTecnico) { toast('Faltan datos', `${sinTecnico} trabajo(s) sin técnico. Elija un técnico general o uno en cada tarea.`, 'alerta'); return }
    setGuardando(true)
    try {
      const r = ok(await supabase.rpc('cargar_receta_preventiva', { p: { orden_trabajo_id: ot.id, plan_id: plan.id, km_intervalo: km, tareas: elegidas.map(t => t.id), tecnicos: tecs.map(id => ({ tecnico_id: id })),
        tecnicos_por_tarea: Object.fromEntries(elegidas.filter(t => porTarea[t.id]).map(t => [t.id, [{ tecnico_id: porTarea[t.id] }]])) } })) as { trabajos: number; hallazgos: number; repetidas: number; intervalo: string }
      toast(`Receta ${r.intervalo} cargada`, `${r.trabajos} trabajo(s) con su técnico${r.hallazgos ? ` y ${r.hallazgos} hallazgo(s) por atender` : ''}${r.repetidas ? ` · ${r.repetidas} ya estaban en la OT` : ''}.`)
      onListo()
    } catch (e) { toast('No se pudo cargar la receta', mensajeError(e), 'alerta') } finally { setGuardando(false) }
  }

  return (
    <Modal titulo={`Receta preventiva · ${ot.numero}`} icono="fa-list-check" ancho="max-w-3xl" onCerrar={onCerrar}
      pie={<><button className="btn-gris" onClick={onCerrar}>Cancelar</button>
        <button className="btn-azul" data-cargar-receta disabled={!elegidas.length || guardando} onClick={cargar}><i className="fa-solid fa-download" />{guardando ? 'Cargando…' : `Cargar ${elegidas.length} tarea(s)`}</button></>}>
      {error ? <Aviso tipo="alerta">{error}</Aviso> : !d ? <Cargando /> : !d.planes.length ? <Aviso tipo="alerta">Todavía no hay planes preventivos. El maestro los crea en Maestros → Planes preventivos.</Aviso> : <div className="space-y-4 text-xs" data-receta>
        <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
          <Campo etiqueta="Plan">
            <select className="campo-texto" value={planId} onChange={e => { const p = d.planes.find(x => x.id === e.target.value); setPlanId(e.target.value); if (p) setKm(intervaloSugerido(p, lectura)) }}>
              {d.planes.map(p => <option key={p.id} value={p.id}>{p.nombre}</option>)}</select>
          </Campo>
          <Campo etiqueta="Intervalo" ayuda={lectura ? `Sugerido por el kilometraje de la OT (${fN(lectura, 0)} km).` : 'La OT no tiene kilometraje: elija el intervalo.'}>
            <select className="campo-texto" data-intervalo value={km} onChange={e => setKm(Number(e.target.value))}>
              {plan && intervalos(plan).map(k => <option key={k} value={k}>{claveK(k)} · {fN(k, 0)} km</option>)}</select>
          </Campo>
        </div>
        <div className="flex flex-wrap gap-2 text-[11px]">{Object.entries(ACCIONES).map(([k, a]) => <span key={k} className="flex items-center gap-1"><b className={`px-1.5 rounded ${a.clase}`}>{k}</b>{a.n}</span>)}</div>
        <div className="flex gap-2"><button className="btn-gris py-1 px-2" onClick={() => setMarcadas(new Set(lista.map(t => t.id)))}>Marcar todas</button>
          <button className="btn-gris py-1 px-2" onClick={() => setMarcadas(new Set())}>Quitar todas</button></div>
        <div className="space-y-3 max-h-[45vh] overflow-y-auto pr-1">
          {categorias.map(c => <div key={c}><p className="text-[10px] font-black uppercase tracking-widest text-slate-400 mb-1">{c}</p>
            {lista.filter(t => t.categoria === c).map(t => { const a = t.acciones[String(km)]
              const marcada = marcadas.has(t.id)
              const otro = otroNombre(t)
              return <div key={t.id} className="flex flex-wrap items-center gap-x-2 gap-y-1 py-1.5 border-b border-slate-100" data-tarea-receta={t.descripcion}>
                <label className="flex items-center gap-2 flex-1 min-w-[12rem] cursor-pointer">
                  <input type="checkbox" checked={marcada} onChange={e => { const s = new Set(marcadas); if (e.target.checked) s.add(t.id); else s.delete(t.id); setMarcadas(s) }} />
                  <b className={`px-1.5 rounded text-[10px] ${ACCIONES[a]?.clase || ''}`}>{a}</b>
                  <span className="flex-1">{t.descripcion}</span>
                  {otro && <span className="text-[10px] text-slate-500" title="Trabajo del tempario con el que entra">→ {otro}</span>}
                </label>
                {marcada && <select className={'campo-texto !py-0.5 !text-[11px] w-44 ' + (!porTarea[t.id] && !tecs.length ? 'border-amber-400' : '')}
                  data-tecnico-tarea={t.descripcion} aria-label={`Técnico de ${t.descripcion}`} value={porTarea[t.id] || ''}
                  onChange={e => setPorTarea({ ...porTarea, [t.id]: e.target.value })}>
                  <option value="">{tecs.length ? 'Igual que el general' : '— Técnico —'}</option>
                  {mecanicos.map(m => <option key={m.id} value={m.id}>{m.nombres}</option>)}</select>}
              </div> })}</div>)}
          {!lista.length && <p className="text-slate-400">Este intervalo no tiene tareas.</p>}
        </div>
        <Aviso tipo="info">Cada tarea marcada entra a la OT como un trabajo con su técnico (origen “Preventivo”, sin tiempo todavía). Elija un técnico general abajo, o uno distinto en la lista de cada tarea.</Aviso>
        {repetidos.length > 0 && <Aviso tipo="alerta"><span data-trabajo-repetido>{repetidos.map(l => `“${l.join('” y “')}”`).join('; ')} usan el mismo trabajo del tempario: entra una sola vez en la OT. Si son trabajos distintos, el maestro lo corrige en Maestros → Planes preventivos.</span></Aviso>}
        {elegidas.length > 0 && <Campo etiqueta="Técnico(s) general(es) de los trabajos" ayuda="Se usan en las tareas que dicen “Igual que el general”. Si una tarea la hace otro técnico, elíjalo en la lista de esa tarea.">
          <div className="flex flex-wrap gap-1">{mecanicos.map(t => { const on = tecs.includes(t.id)
            return <button key={t.id} type="button" data-tecnico-receta={t.nombres} onClick={() => setTecs(on ? tecs.filter(x => x !== t.id) : [...tecs, t.id])}
              className={'py-1 px-2 rounded-xl border text-[11px] font-bold ' + (on ? 'bg-industrial-blue text-white border-industrial-blue' : 'bg-slate-50 border-slate-200 text-slate-700')}>{t.nombres}</button> })}</div>
        </Campo>}
      </div>}
    </Modal>
  )
}
