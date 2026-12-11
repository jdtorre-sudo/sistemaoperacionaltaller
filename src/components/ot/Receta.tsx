// Cargar la receta de mantenimiento preventivo en la OT: plan + intervalo (6K, 12K…) → tareas a la orden.
import { useEffect, useMemo, useState } from 'react'
import { supabase, ok, mensajeError } from '../../lib/supabase'
import { ACCIONES, cargarPlanes, claveK, intervaloSugerido, intervalos, type Plan, type TareaPlan } from '../../lib/recetas'
import { fN } from '../../lib/inventario'
import type { Tecnico } from '../../lib/tipos'
import { useSesion } from '../../lib/sesion'
import { Aviso, Cargando, Campo, Modal, useToast } from '../ui'

type Trabajo = { id: string; nombre: string; sistema: string }
const sinTilde = (x: string) => x.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase()
const GENERICAS = new Set(['cambio', 'revision', 'inspeccion', 'ajuste', 'limpieza', 'reajuste', 'calibracion', 'lubricacion', 'motor', 'sistema', 'puntos'])
/** Trabajos del tempario que más se parecen a la tarea del plan (por palabras en común). */
function sugeridos(desc: string, trabajos: Trabajo[]): Trabajo[] {
  const pal = sinTilde(desc).split(/[^a-z0-9]+/).filter(w => w.length >= 4)
  if (!pal.length) return []
  return trabajos.map(t => { const n = sinTilde(t.nombre); const pts = pal.reduce((a, w) => a + (n.includes(w) ? (GENERICAS.has(w) ? 0.3 : 1) : 0), 0) + (n.startsWith('cambio') && pal.includes('cambio') ? 0.2 : 0); return { t, pts } })
    .filter(x => x.pts >= 1).sort((a, b) => b.pts - a.pts || a.t.nombre.length - b.t.nombre.length).slice(0, 6).map(x => x.t)
}

export default function ModalReceta({ ot, lectura, tecnicos, planInicial, kmInicial, onCerrar, onListo }: {
  ot: { id: string; numero: string }; lectura: number | null; tecnicos: Tecnico[]; onCerrar: () => void; onListo: () => void
  /** Desde la cápsula Lubricación / preventivo: el plan y el intervalo que se tocaron. */
  planInicial?: string; kmInicial?: number
}) {
  const toast = useToast()
  const { tiene } = useSesion()
  const [d, setD] = useState<{ planes: Plan[]; tareas: TareaPlan[] } | null>(null)
  const [nombres, setNombres] = useState<Record<string, string>>({})
  const [planId, setPlanId] = useState('')
  const [km, setKm] = useState(0)
  const [marcadas, setMarcadas] = useState<Set<string>>(new Set())
  const [tecs, setTecs] = useState<string[]>([])
  /** Técnico propio de cada tarea (id de la tarea → id del técnico). Vacío = igual que el general. */
  const [porTarea, setPorTarea] = useState<Record<string, string>>({})
  /** Trabajo del tempario elegido aquí para las tareas que aún no están enlazadas (id de la tarea → id del trabajo). */
  const [trabajoPor, setTrabajoPor] = useState<Record<string, string>>({})
  const [trabajos, setTrabajos] = useState<Trabajo[]>([])
  const [recordar, setRecordar] = useState(true)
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
    supabase.from('intervenciones').select('id, nombre, sistemas!inner(nombre, taller)').eq('activo', true).eq('sistemas.taller', 'mecanica').order('nombre')
      .then(r => setTrabajos(((r.data || []) as unknown as { id: string; nombre: string; sistemas: { nombre: string } }[]).map(x => ({ id: x.id, nombre: x.nombre, sistema: x.sistemas?.nombre || '' }))))
  }, [lectura])
  const porSistema = useMemo(() => { const m = new Map<string, Trabajo[]>(); for (const t of trabajos) m.set(t.sistema, [...(m.get(t.sistema) || []), t]); return [...m.entries()].sort((a, b) => a[0].localeCompare(b[0])) }, [trabajos])
  const nombreTrabajo = (id: string) => nombres[id] || trabajos.find(x => x.id === id)?.nombre || 'trabajo del tempario'

  const plan = d?.planes.find(p => p.id === planId)
  const lista = useMemo(() => (d?.tareas || []).filter(t => t.plan_id === planId && t.acciones[String(km)]), [d, planId, km])
  // Al cambiar de plan o intervalo: marcar todo menos lo "solo si la inspección lo indica"
  useEffect(() => { setMarcadas(new Set(lista.filter(t => t.acciones[String(km)] !== 'RCS').map(t => t.id))) }, [lista, km])

  const elegidas = lista.filter(t => marcadas.has(t.id))
  /** Trabajo con el que entra la tarea: el elegido aquí o el enlazado en el plan. */
  const trabajoDe = (t: TareaPlan) => trabajoPor[t.id] || t.intervencion_id || ''
  const conTrabajo = elegidas.filter(trabajoDe).length
  const enlacesNuevos = elegidas.filter(t => trabajoPor[t.id] && trabajoPor[t.id] !== t.intervencion_id).length
  const sinEnlace = lista.filter(t => !t.intervencion_id).length
  /** Tareas marcadas que usan el mismo trabajo del tempario: ese trabajo entra una sola vez en la OT. */
  const repetidos = Object.values(elegidas.filter(trabajoDe).reduce((m, t) => { const k = trabajoDe(t); (m[k] = m[k] || []).push(t.descripcion); return m }, {} as Record<string, string[]>)).filter(l => l.length > 1)
  const sinTecnico = tecs.length ? 0 : elegidas.filter(t => trabajoDe(t) && !porTarea[t.id]).length
  const categorias = [...new Set(lista.map(t => t.categoria))]
  const mecanicos = tecnicos.filter(t => t.activo && t.especialidad !== 'soldadura' && t.especialidad !== 'friccion')

  async function cargar() {
    if (!plan || !elegidas.length) return
    if (sinTecnico) { toast('Faltan datos', `${sinTecnico} trabajo(s) sin técnico. Elija un técnico general o uno en cada tarea.`, 'alerta'); return }
    setGuardando(true)
    try {
      const r = ok(await supabase.rpc('cargar_receta_preventiva', { p: { orden_trabajo_id: ot.id, plan_id: plan.id, km_intervalo: km, tareas: elegidas.map(t => t.id), tecnicos: tecs.map(id => ({ tecnico_id: id })),
        tecnicos_por_tarea: Object.fromEntries(elegidas.filter(t => trabajoDe(t) && porTarea[t.id]).map(t => [t.id, [{ tecnico_id: porTarea[t.id] }]])),
        intervencion_por_tarea: Object.fromEntries(elegidas.filter(t => trabajoPor[t.id]).map(t => [t.id, trabajoPor[t.id]])),
        recordar_enlaces: recordar && tiene('editar_catalogos') } })) as { trabajos: number; hallazgos: number; repetidas: number; intervalo: string; enlaces?: number }
      toast(`Receta ${r.intervalo} cargada`, `${r.trabajos} trabajo(s) y ${r.hallazgos} hallazgo(s) por atender${r.repetidas ? ` · ${r.repetidas} ya estaban en la OT` : ''}${r.enlaces ? ` · ${r.enlaces} enlace(s) guardados en el plan` : ''}.`)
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
              const int = trabajoDe(t), sug = !t.intervencion_id && marcada ? sugeridos(t.descripcion, trabajos) : []
              return <div key={t.id} className={'flex flex-wrap items-center gap-x-2 gap-y-1 py-1.5 border-b border-slate-100 ' + (marcada && !int ? 'bg-amber-50/60' : '')} data-tarea-receta={t.descripcion}>
                <label className="flex items-center gap-2 flex-1 min-w-[12rem] cursor-pointer">
                  <input type="checkbox" checked={marcada} onChange={e => { const s = new Set(marcadas); if (e.target.checked) s.add(t.id); else s.delete(t.id); setMarcadas(s) }} />
                  <b className={`px-1.5 rounded text-[10px] ${ACCIONES[a]?.clase || ''}`}>{a}</b>
                  <span className="flex-1">{t.descripcion}</span>
                  {t.intervencion_id && <span className="text-[10px] text-slate-500">→ {nombreTrabajo(t.intervencion_id)}</span>}
                </label>
                {marcada && !t.intervencion_id && <select className={'campo-texto !py-0.5 !text-[11px] w-56 ' + (int ? '' : 'border-amber-400 text-amber-700 font-bold')}
                  data-trabajo-tarea={t.descripcion} aria-label={`Trabajo del tempario de ${t.descripcion}`} value={trabajoPor[t.id] || ''}
                  onChange={e => setTrabajoPor({ ...trabajoPor, [t.id]: e.target.value })}>
                  <option value="">Sin trabajo: queda como hallazgo</option>
                  {sug.length > 0 && <optgroup label="Sugeridos">{sug.map(x => <option key={'s' + x.id} value={x.id}>★ {x.nombre}</option>)}</optgroup>}
                  {porSistema.map(([sis, l]) => <optgroup key={sis} label={sis}>{l.map(x => <option key={x.id} value={x.id}>{x.nombre}</option>)}</optgroup>)}</select>}
                {int && marcada && <select className={'campo-texto !py-0.5 !text-[11px] w-44 ' + (!porTarea[t.id] && !tecs.length ? 'border-amber-400' : '')}
                  data-tecnico-tarea={t.descripcion} aria-label={`Técnico de ${t.descripcion}`} value={porTarea[t.id] || ''}
                  onChange={e => setPorTarea({ ...porTarea, [t.id]: e.target.value })}>
                  <option value="">{tecs.length ? 'Igual que el general' : '— Técnico —'}</option>
                  {mecanicos.map(m => <option key={m.id} value={m.id}>{m.nombres}</option>)}</select>}
              </div> })}</div>)}
          {!lista.length && <p className="text-slate-400">Este intervalo no tiene tareas.</p>}
        </div>
        <Aviso tipo="info"><b>{conTrabajo}</b> se cargan como trabajos con su técnico (origen “Preventivo”, sin tiempo todavía). <b>{elegidas.length - conTrabajo}</b> quedan como hallazgos por atender.
          {sinEnlace > 0 && <> Para ponerle técnico a una tarea en amarillo, elija en su lista el trabajo del tempario que le corresponde (los ★ son los más parecidos).</>}</Aviso>
        {repetidos.length > 0 && <Aviso tipo="alerta"><span data-trabajo-repetido>{repetidos.map(l => `“${l.join('” y “')}”`).join('; ')} usan el mismo trabajo del tempario: entra una sola vez en la OT. Si son trabajos distintos, elija otro en una de ellas.</span></Aviso>}
        {enlacesNuevos > 0 && tiene('editar_catalogos') && <label className="flex items-center gap-2 font-bold text-slate-700 cursor-pointer" data-recordar-enlaces>
          <input type="checkbox" checked={recordar} onChange={e => setRecordar(e.target.checked)} />Guardar estos {enlacesNuevos} enlace(s) en el plan, para que la próxima vez ya salgan con su trabajo</label>}
        {conTrabajo > 0 && <Campo etiqueta="Técnico(s) general(es) de los trabajos" ayuda="Se usan en las tareas que dicen “Igual que el general”. Si una tarea la hace otro técnico, elíjalo en la lista de esa tarea.">
          <div className="flex flex-wrap gap-1">{mecanicos.map(t => { const on = tecs.includes(t.id)
            return <button key={t.id} type="button" data-tecnico-receta={t.nombres} onClick={() => setTecs(on ? tecs.filter(x => x !== t.id) : [...tecs, t.id])}
              className={'py-1 px-2 rounded-xl border text-[11px] font-bold ' + (on ? 'bg-industrial-blue text-white border-industrial-blue' : 'bg-slate-50 border-slate-200 text-slate-700')}>{t.nombres}</button> })}</div>
        </Campo>}
      </div>}
    </Modal>
  )
}
