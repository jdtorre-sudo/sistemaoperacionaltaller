// 077: "Agregar trabajo" desde la misma ventana de la OT (como las líneas del Innova).
// Se elige el taller, el sistema, el elemento y el trabajo del tempario, y se asignan los técnicos.
// Guarda con guardar_trabajo, igual que el ambiente de Mecánica o Soldadura (que queda solo para seguir).
import { useEffect, useState } from 'react'
import { supabase, ok, mensajeError } from '../../lib/supabase'
import type { Elemento, Intervencion, Sistema, Taller } from '../../lib/tipos'
import { Aviso, Cargando, Modal, useToast } from '../ui'
import ListaIntervenciones from '../ListaIntervenciones'
import { FormTrabajo, datosIniciales, paraGuardar, useBloqueTrabajo, type ContextoOT, type DatosTrabajo } from './Trabajos'

interface Catalogo { sistemas: Sistema[]; elementos: Elemento[]; intervenciones: Intervencion[] }
let memoria: Catalogo | null = null

async function leerCatalogo(): Promise<Catalogo> {
  if (memoria) return memoria
  const sistemas = ok(await supabase.from('sistemas').select('*').eq('activo', true).order('orden').order('nombre')) as Sistema[]
  const ids = sistemas.map(s => s.id)
  const [el, iv] = await Promise.all([
    supabase.from('elementos').select('*').in('sistema_id', ids).eq('activo', true).order('orden').order('nombre'),
    supabase.from('intervenciones').select('*').in('sistema_id', ids).eq('activo', true).order('orden').order('nombre')
  ])
  memoria = { sistemas, elementos: ok(el) as Elemento[], intervenciones: ok(iv) as Intervencion[] }
  return memoria
}

/** Para qué línea del chofer o hallazgo se abre (botón "Atender" / "Registrar trabajo"). */
export interface Origen { taller: Taller; solicitud_id?: string; hallazgo_id?: string; texto?: string }

const norm = (t: string) => t.toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '')

export function ModalAgregarTrabajo({ ot, ctx, origen, onCerrar, onListo }: {
  ot: { id: string; numero: string; es_montacargas?: boolean | null }; ctx: ContextoOT; origen?: Origen
  onCerrar: () => void; onListo: () => void
}) {
  const toast = useToast()
  const bloque = useBloqueTrabajo()
  const [cat, setCat] = useState<Catalogo | null>(null)
  const [error, setError] = useState('')
  const [taller, setTaller] = useState<Taller>(origen?.taller || 'mecanica')
  const [sis, setSis] = useState<Sistema | null>(null)
  const [elem, setElem] = useState<Elemento | null>(null)
  const [paso, setPaso] = useState<'sistema' | 'elemento' | 'intervencion' | 'datos'>('sistema')
  const [inv, setInv] = useState<Intervencion | null>(null)
  const [d, setD] = useState<DatosTrabajo | null>(null)
  const [q, setQ] = useState('')
  const [ocupado, setOcupado] = useState(false)
  useEffect(() => { leerCatalogo().then(setCat).catch(e => setError(mensajeError(e))) }, [])

  const equipo = ot.es_montacargas ? 'montacargas' : 'camion'
  const sistemas = (cat?.sistemas || []).filter(s => s.taller === taller && (s.equipo || 'camion') === equipo)
  const iniciales = (tl: Taller): DatosTrabajo => {
    const base = datosIniciales(ctx, tl)
    if (origen?.solicitud_id) return { ...base, origen: 'chofer', solicitud_id: origen.solicitud_id }
    if (origen?.hallazgo_id) return { ...base, origen: 'hallazgo', hallazgo_id: origen.hallazgo_id, solicitud_id: '' }
    return base
  }
  const elegirSistema = (s: Sistema) => {
    setSis(s); setElem(null); setInv(null)
    setPaso(cat!.elementos.some(e => e.sistema_id === s.id) ? 'elemento' : 'intervencion')
  }
  const elegirTrabajo = (i: Intervencion, s?: Sistema, e?: Elemento | null) => {
    if (s) { setSis(s); setElem(e ?? null) }
    setInv(i); setD(iniciales(taller)); setPaso('datos')
  }
  const cambiarTaller = (tl: Taller) => { setTaller(tl); setSis(null); setElem(null); setInv(null); setPaso('sistema'); setQ('') }

  // Búsqueda directa en todo el tempario del taller (ej. "bomba agua")
  const palabras = norm(q).split(/\s+/).filter(Boolean)
  const encontrados = palabras.length && cat ? cat.intervenciones.filter(i => {
    const s = sistemas.find(x => x.id === i.sistema_id); if (!s) return false
    return palabras.every(p => norm(`${s.nombre} ${i.nombre} ${i.grupo || ''} ${i.codigo || ''}`).includes(p))
  }).slice(0, 60) : []

  async function guardar() {
    if (!d || !inv) return
    const r = paraGuardar(d, taller)
    if (r.error) { toast('Faltan datos', r.error, 'alerta'); return }
    setOcupado(true)
    try {
      ok(await supabase.rpc('guardar_trabajo', { p: { ...r.p, cantidad: 0, orden_trabajo_id: ot.id, intervencion_id: inv.id, elemento_id: elem?.id || null } }))
      toast('Trabajo agregado', `“${inv.nombre}” quedó asignado en la ${ot.numero}.`)
      onListo()
    } catch (e) { toast('No se pudo agregar', mensajeError(e), 'alerta') } finally { setOcupado(false) }
  }

  const ruta = [sis?.nombre, elem?.nombre, inv?.nombre].filter(Boolean).join(' › ')
  const btn = (on: boolean) => 'py-2 px-3 rounded-xl border text-xs font-bold ' + (on ? 'bg-industrial-navy text-white border-industrial-navy' : 'bg-slate-50 border-slate-200 text-slate-700 hover:border-industrial-blue')
  return (
    <Modal titulo={`Agregar trabajo · ${ot.numero}`} icono="fa-plus" ancho="max-w-3xl" onCerrar={onCerrar}
      pie={paso === 'datos' ? <><button type="button" className="btn-gris" onClick={() => setPaso('intervencion')}>← Volver</button>
        <button type="button" className="btn-rojo" data-guardar-trabajo disabled={ocupado} onClick={() => void guardar()}><i className="fa-solid fa-plus" />Agregar a la OT</button></>
        : <button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button>}>
      <div className="space-y-3" data-modal-agregar-trabajo>
        {origen?.texto && <Aviso tipo="info">Para: <b>{origen.texto}</b></Aviso>}
        <div className="flex flex-wrap gap-1.5 items-center">
          <span className="text-[11px] font-bold text-slate-500 uppercase mr-1">Taller</span>
          {(['mecanica', 'soldadura'] as Taller[]).map(tl => <button key={tl} type="button" data-taller-trabajo={tl} className={btn(taller === tl)} onClick={() => cambiarTaller(tl)}>
            <i className={`fa-solid ${tl === 'mecanica' ? 'fa-screwdriver-wrench' : 'fa-fire-flame-curved'} mr-1`} />{tl === 'mecanica' ? 'Mecánica' : 'Soldadura'}</button>)}
          {ruta && <span className="text-[11px] text-industrial-blue font-bold ml-auto truncate">{ruta}</span>}
        </div>
        {error ? <Aviso tipo="mal">{error}</Aviso> : !cat ? <Cargando /> : paso === 'datos' && d && inv && sis ? (
          <FormTrabajo d={d} set={setD} ctx={ctx} taller={taller} aplicaComplejidad={sis.aplica_complejidad} horasUnitarias={Number(inv.horas_estandar)}
            bloque={bloque} horasTempario={Number(inv.horas_estandar)} sinTiempo />
        ) : <>
          {paso === 'sistema' && <>
            <div className="relative">
              <i className="fa-solid fa-magnifying-glass absolute left-3 top-2.5 text-slate-400 text-xs" />
              <input aria-label="Buscar trabajo en el tempario" className="w-full border border-slate-300 rounded-xl pl-8 pr-3 py-2 text-xs focus:outline-none focus:border-industrial-blue"
                placeholder="Buscar el trabajo (ej. bomba de agua, zapatas, soldar guardachoque)…" value={q} onChange={e => setQ(e.target.value)} />
            </div>
            {palabras.length ? (
              <div className="max-h-80 overflow-y-auto custom-scrollbar divide-y divide-slate-100 border border-slate-200 rounded-xl" data-resultados-trabajo>
                {!encontrados.length && <p className="p-3 text-slate-400 italic">No hay trabajos con esas palabras en {taller === 'mecanica' ? 'mecánica' : 'soldadura'}.</p>}
                {encontrados.map(i => { const s = sistemas.find(x => x.id === i.sistema_id)!
                  return <button key={i.id} type="button" className="w-full text-left px-3 py-2 hover:bg-blue-50 flex justify-between gap-2" onClick={() => elegirTrabajo(i, s, null)}>
                    <span><span className="text-[10px] font-bold uppercase text-slate-400 mr-1">{s.nombre}</span><b className="text-slate-800">{i.nombre}</b></span>
                    <span className="text-slate-500 whitespace-nowrap">{Number(i.horas_estandar).toLocaleString('es-EC')} h</span></button> })}
              </div>
            ) : (
              <div className="grid grid-cols-2 sm:grid-cols-3 gap-2" data-sistemas-trabajo>
                {!sistemas.length && <p className="col-span-full text-slate-400 italic">No hay sistemas de {taller === 'mecanica' ? 'mecánica' : 'soldadura'} en el catálogo{ot.es_montacargas ? ' de montacargas' : ''}.</p>}
                {sistemas.map(s => <button key={s.id} type="button" className="p-2.5 text-left bg-slate-50 hover:bg-blue-50 border border-slate-200 hover:border-industrial-blue rounded-xl font-semibold text-slate-700 flex items-center gap-2" onClick={() => elegirSistema(s)}>
                  <i className={`fa-solid ${s.icono || 'fa-cube'} text-industrial-blue`} /><span className="uppercase text-[11px]">{s.nombre}</span></button>)}
              </div>
            )}
          </>}
          {paso === 'elemento' && sis && <>
            <div className="flex justify-between items-center"><button type="button" className="text-industrial-blue hover:underline font-bold" onClick={() => setPaso('sistema')}>[ ← Sistemas ]</button>
              <span className="text-[11px] font-bold text-industrial-blue uppercase">¿Qué elemento?</span></div>
            <div className="grid grid-cols-2 sm:grid-cols-3 gap-2">
              {cat.elementos.filter(e => e.sistema_id === sis.id).map(e => <button key={e.id} type="button" className="p-2.5 text-left bg-slate-50 hover:bg-blue-50 border border-slate-200 hover:border-industrial-blue rounded-xl font-semibold text-slate-700" onClick={() => { setElem(e); setPaso('intervencion') }}>{e.nombre}</button>)}
              <button type="button" className="p-2.5 text-left bg-white border border-dashed border-slate-300 rounded-xl text-slate-500" onClick={() => { setElem(null); setPaso('intervencion') }}>Sin elemento</button>
            </div>
          </>}
          {paso === 'intervencion' && sis && <>
            <div className="flex justify-between items-center"><button type="button" className="text-industrial-blue hover:underline font-bold" onClick={() => setPaso(cat.elementos.some(e => e.sistema_id === sis.id) ? 'elemento' : 'sistema')}>[ ← Volver ]</button>
              <span className="text-[11px] font-bold text-industrial-blue uppercase">¿Qué trabajo?</span></div>
            <ListaIntervenciones invs={cat.intervenciones.filter(i => i.sistema_id === sis.id)} onElegir={i => elegirTrabajo(i)} />
          </>}
        </>}
      </div>
    </Modal>
  )
}
