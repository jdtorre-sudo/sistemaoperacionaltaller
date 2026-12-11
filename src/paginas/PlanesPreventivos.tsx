// Maestros → Planes preventivos: la receta de cada intervalo (6K, 12K…), enlace de cada tarea con el tempario e importación del Excel.
import { useEffect, useState } from 'react'
import { supabase, ok, mensajeError } from '../lib/supabase'
import { cargarCatalogos, type Catalogos } from '../lib/catalogos'
import { useSesion } from '../lib/sesion'
import { ACCIONES, cargarPlanes, claveK, intervalos, leerExcelPlan, type Plan, type TareaPlan } from '../lib/recetas'
import { fN } from '../lib/inventario'
import { Aviso, Cargando, Campo, Modal, useToast } from '../components/ui'

interface Interv { id: string; sistema_id: string; nombre: string }
type Importado = Awaited<ReturnType<typeof leerExcelPlan>> & { nombre: string }

export default function PlanesPreventivos() {
  const { tiene } = useSesion()
  const toast = useToast()
  const edita = tiene('editar_catalogos')
  const [cat, setCat] = useState<Catalogos | null>(null)
  const [d, setD] = useState<{ planes: Plan[]; tareas: TareaPlan[] } | null>(null)
  const [interv, setInterv] = useState<Interv[]>([])
  const [planId, setPlanId] = useState('')
  const [q, setQ] = useState('')
  const [soloSin, setSoloSin] = useState(false)
  const [imp, setImp] = useState<Importado | null>(null)

  async function cargar() {
    const r = await cargarPlanes(); setD(r)
    setPlanId(p => p && r.planes.some(x => x.id === p) ? p : r.planes[0]?.id || '')
  }
  useEffect(() => {
    void cargarCatalogos().then(setCat)
    void supabase.from('intervenciones').select('id, sistema_id, nombre').eq('activo', true).order('nombre').then(r => setInterv((r.data || []) as Interv[]))
    cargar().catch(e => toast('No se pudo cargar', mensajeError(e), 'alerta'))
  }, [])
  if (!d || !cat) return <Cargando />

  const plan = d.planes.find(p => p.id === planId)
  const kms = plan ? intervalos(plan) : []
  const sinTilde = (s: string) => s.normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase()
  const tareas = d.tareas.filter(t => t.plan_id === planId && (!soloSin || !t.intervencion_id) && (!q || sinTilde(`${t.categoria} ${t.descripcion}`).includes(sinTilde(q))))
  const todas = d.tareas.filter(t => t.plan_id === planId)
  const enlazadas = todas.filter(t => t.intervencion_id).length
  const sistemas = cat.sistemas.filter(s => s.activo && s.taller === 'mecanica' && (s.equipo || 'camion') === 'camion')

  async function enlazar(t: TareaPlan, intervencion: string) {
    try {
      ok(await supabase.rpc('enlazar_tarea_plan', { p_tarea: t.id, p_intervencion: intervencion || null }))
      setD(x => x && { ...x, tareas: x.tareas.map(y => y.id === t.id ? { ...y, intervencion_id: intervencion || null } : y) })
      toast(intervencion ? 'Tarea enlazada' : 'Enlace quitado', t.descripcion)
    } catch (e) { toast('No se pudo', mensajeError(e), 'alerta') }
  }
  async function elegirExcel(f: File | undefined) {
    if (!f) return
    try { const r = await leerExcelPlan(f); setImp({ ...r, nombre: plan?.nombre || f.name.replace(/\.[^.]+$/, '').replace(/_/g, ' ') }) }
    catch (e) { toast('No se pudo leer el Excel', (e as Error).message, 'alerta') }
  }
  async function guardarImportado() {
    if (!imp) return
    try {
      const r = ok(await supabase.rpc('guardar_plan_mantenimiento', { p: { nombre: imp.nombre, intervalo_km: imp.intervalo, ciclo_km: imp.ciclo, tareas: imp.tareas } })) as { plan_id: string; tareas: number }
      toast('Plan guardado', `${r.tareas} tareas. Los enlaces con el tempario que ya tenían se mantienen.`)
      setImp(null); setPlanId(r.plan_id); await cargar()
    } catch (e) { toast('No se pudo guardar', mensajeError(e), 'alerta') }
  }

  return (
    <div className="space-y-4" data-planes-preventivos>
      <Aviso tipo="info">La receta dice qué se hace en cada mantenimiento (6K, 12K, …). En la OT, el supervisor elige el plan y el intervalo y las tareas se cargan solas.
        Cada tarea tiene su trabajo del tempario: si no tiene uno, el sistema crea uno con el mismo nombre (0,5 h, en Lubricación / preventivo). Aquí lo puede cambiar por otro trabajo.</Aviso>
      <div className="flex flex-wrap items-center gap-2">
        {d.planes.length > 0 && <select className="campo-texto w-auto" value={planId} onChange={e => setPlanId(e.target.value)}>{d.planes.map(p => <option key={p.id} value={p.id}>{p.nombre}</option>)}</select>}
        <input className="campo-texto w-auto !py-1.5" placeholder="Buscar tarea…" value={q} onChange={e => setQ(e.target.value)} />
        <label className="text-xs flex items-center gap-1"><input type="checkbox" checked={soloSin} onChange={e => setSoloSin(e.target.checked)} />Solo sin enlazar</label>
        <span className="flex-1" />
        {edita && <label className="btn-gris cursor-pointer"><i className="fa-solid fa-file-excel" />Importar Excel<input type="file" accept=".xlsx,.xls" className="hidden" data-importar-plan onChange={e => { void elegirExcel(e.target.files?.[0]); e.target.value = '' }} /></label>}
      </div>
      {!plan ? <p className="text-xs text-slate-400">No hay planes. Importe el Excel del plan preventivo.</p> : <>
        <p className="text-xs text-slate-600">{plan.descripcion} · Cada <b>{fN(plan.intervalo_km, 0)} km</b>, ciclo de <b>{fN(plan.ciclo_km, 0)} km</b> · {todas.length} tareas · <b data-enlazadas>{enlazadas}</b> enlazadas con el tempario.</p>
        <div className="flex flex-wrap gap-2 text-[11px]">{Object.entries(ACCIONES).map(([k, a]) => <span key={k} className="flex items-center gap-1"><b className={`px-1.5 rounded ${a.clase}`}>{k}</b>{a.n}</span>)}</div>
        <div className="tarjeta overflow-x-auto">
          <table className="text-[11px] w-full">
            <thead><tr className="bg-slate-50 text-slate-500"><th className="text-left p-2 min-w-[240px]">Tarea</th><th className="text-left p-2 min-w-[220px]">Trabajo del tempario</th>
              {kms.map(k => <th key={k} className="p-1 font-mono">{claveK(k)}</th>)}</tr></thead>
            <tbody>{tareas.map(t => <tr key={t.id} className="border-t border-slate-100" data-tarea-plan={t.descripcion}>
              <td className="p-2"><span className="text-[9px] font-black text-slate-400 block">{t.categoria}</span>{t.descripcion}</td>
              <td className="p-2">{edita
                ? <select className={'campo-texto !py-1 text-[11px] ' + (t.intervencion_id ? '' : 'border-amber-400')} value={t.intervencion_id || ''} onChange={e => void enlazar(t, e.target.value)}>
                    <option value="">— sin enlazar (se crea uno con su nombre) —</option>
                    {sistemas.map(s => <optgroup key={s.id} label={s.nombre}>{interv.filter(i => i.sistema_id === s.id).map(i => <option key={i.id} value={i.id}>{i.nombre}</option>)}</optgroup>)}
                  </select>
                : <span className={t.intervencion_id ? '' : 'text-amber-600'}>{interv.find(i => i.id === t.intervencion_id)?.nombre || 'sin enlazar'}</span>}</td>
              {kms.map(k => { const a = t.acciones[String(k)]; return <td key={k} className="p-1 text-center">{a && <b className={`px-1 rounded ${ACCIONES[a]?.clase || ''}`}>{a}</b>}</td> })}
            </tr>)}</tbody>
          </table>
          {!tareas.length && <p className="text-xs text-slate-400 p-3">Sin tareas con ese filtro.</p>}
        </div>
      </>}
      {imp && <Modal titulo="Importar plan preventivo" icono="fa-file-excel" onCerrar={() => setImp(null)}
        pie={<><button className="btn-gris" onClick={() => setImp(null)}>Cancelar</button><button className="btn-azul" data-guardar-plan disabled={!imp.nombre.trim()} onClick={guardarImportado}>Guardar plan</button></>}>
        <div className="space-y-3 text-xs">
          <Campo etiqueta="Nombre del plan" ayuda="Si ya existe un plan con este nombre, se actualiza (las tareas que ya no vienen en el Excel se desactivan; los enlaces se mantienen).">
            <input className="campo-texto" value={imp.nombre} onChange={e => setImp({ ...imp, nombre: e.target.value })} /></Campo>
          <p><b>{imp.tareas.length}</b> tareas · cada <b>{fN(imp.intervalo, 0)} km</b> · ciclo de <b>{fN(imp.ciclo, 0)} km</b></p>
          <ul className="max-h-48 overflow-y-auto list-disc pl-4 text-slate-600">{imp.tareas.map(t => <li key={t.descripcion}>{t.descripcion}</li>)}</ul>
        </div>
      </Modal>}
    </div>
  )
}
