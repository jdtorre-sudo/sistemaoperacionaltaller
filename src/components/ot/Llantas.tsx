/* eslint-disable @typescript-eslint/no-explicit-any */
// Llantas en la OT: estado de cada posición al ingreso y novedades del trabajo (con su acción y el despacho de bodega).
import Fotos from '../Fotos'
import { useEffect, useState } from 'react'
import { supabase, ok } from '../../lib/supabase'
import { useSesion } from '../../lib/sesion'
import type { Catalogos } from '../../lib/catalogos'
import { fecha } from '../../lib/formato'
import { aMapa, llantasActuales } from '../../lib/actas'
import { ACCIONES_LLANTA, ESTADOS_LLANTA, ejesDe, nombreAccionLlanta, nombreEstadoLlanta, nombrePosicion, todasLasPosiciones, type FilaLlanta } from '../../lib/llantas'
import { Aviso, BotonAnular, Campo, Cargando, Modal, Pildora, useMensaje, useToast } from '../ui'
import DiagramaLlantas from '../Llantas'

type R = any
export function SegmentoLlantas({ ot, cerrada, cat }: { ot: R; cerrada: boolean; cat: Catalogos }) {
  const { tiene } = useSesion()
  const toast = useToast()
  const puede = tiene('operar_ot') && !cerrada
  const [d, setD] = useState<{ filas: R[]; actuales: Record<string, FilaLlanta>; despachos: R[] } | null>(null)
  const [modal, setModal] = useState<'' | 'ingreso' | 'novedad'>('')
  const veh = cat.vehiculos.find(v => v.id === ot.vehiculo_id)
  const conf = cat.ejes.find(e => e.id === veh?.configuracion_ejes_id)
  const ejes = ejesDe(conf?.numero_ejes || 2, conf?.numero_llantas || 6)
  const cargar = async () => {
    if (!ot.vehiculo_id) { setD({ filas: [], actuales: {}, despachos: [] }); return }
    const [filas, actuales, despachos] = await Promise.all([
      supabase.from('llantas_registro').select('*').eq('orden_trabajo_id', ot.id).eq('anulado', false).order('creado_en').then(r => ok(r) as R[]),
      llantasActuales(ot.vehiculo_id),
      supabase.from('v_ot_repuestos').select('id, numero_linea, articulo, llanta, llanta_marca, llanta_serie, motivo_llanta, fecha').eq('orden_trabajo_id', ot.id).eq('anulado', false).then(r => (r.data || []) as R[])
    ])
    setD({ filas, actuales, despachos })
  }
  useEffect(() => { void cargar() }, [ot.id])
  if (!ot.vehiculo_id) return <p className="text-xs text-slate-400">La OT no tiene unidad.</p>
  if (!d) return <Cargando />
  const ingreso = d.filas.filter(f => f.momento === 'ot_ingreso'), novedades = d.filas.filter(f => f.momento === 'ot_novedad')
  // Estado actual: el del ingreso, actualizado con cada novedad (cambio, reparación o calibración dejan la llanta OK)
  const ahora: Record<string, FilaLlanta> = { ...(ingreso.length ? aMapa(ingreso) : d.actuales) }
  for (const n of novedades) ahora[n.posicion] = { ...(ahora[n.posicion] || {}), posicion: n.posicion, estado: ['cambio', 'reparacion', 'calibracion'].includes(n.accion) ? 'ok' : n.estado,
    serie: n.serie || ahora[n.posicion]?.serie, marca: n.marca || ahora[n.posicion]?.marca, labrado_mm: n.labrado_mm ?? ahora[n.posicion]?.labrado_mm }
  return (
    <div className="space-y-4" data-llantas-ot>
      <div className="flex flex-wrap items-center gap-2">
        <p className="text-xs text-slate-500 flex-1">{ingreso.length ? `Estado al ingreso registrado el ${fecha(ingreso[0].creado_en)}.` : 'Se muestra el último estado conocido (actas u OT anteriores). Registre el estado al ingreso.'}</p>
        {puede && <button type="button" className="btn-gris !py-1 text-xs" onClick={() => setModal('ingreso')}><i className="fa-solid fa-clipboard-check" />{ingreso.length ? 'Corregir estado al ingreso' : 'Registrar estado al ingreso'}</button>}
        {puede && <button type="button" className="btn-rojo !py-1 text-xs" onClick={() => setModal('novedad')}><i className="fa-solid fa-plus" />Novedad de llanta</button>}
      </div>
      <DiagramaLlantas ejes={ejes} valores={ahora} titulo={novedades.some(n => n.accion !== 'ninguna') ? 'Estado actual (después de los trabajos)' : undefined} />
      <div className="space-y-1">
        <p className="text-xs font-bold text-slate-600 uppercase">Novedades y trabajos en llantas</p>
        {!novedades.length ? <p className="text-xs text-slate-400 italic">Sin novedades.</p> : novedades.map(n => (
          <div key={n.id} className="flex flex-wrap items-center gap-2 text-xs bg-slate-50 border border-slate-200 rounded-xl p-2" data-novedad-llanta={n.posicion}>
            <b>{nombrePosicion(n.posicion)}</b><Pildora tipo={n.estado === 'ok' ? 'ok' : 'alerta'}>{nombreEstadoLlanta(n.estado)}</Pildora>
            {n.accion !== 'ninguna' && <Pildora tipo="marino">{nombreAccionLlanta(n.accion)}</Pildora>}
            {n.serie && <span>serie {n.serie}</span>}{n.marca && <span>{n.marca}</span>}{n.labrado_mm != null && <span>{n.labrado_mm} mm</span>}
            {n.ot_repuesto_id && <span className="text-emerald-700">despacho #{d.despachos.find(x => x.id === n.ot_repuesto_id)?.numero_linea}</span>}
            <span className="flex-1 text-slate-500">{n.observacion}</span><span className="text-slate-400">{fecha(n.creado_en)}</span>
            {puede && <BotonAnular onAnular={async m => { const r = await supabase.rpc('anular_llanta', { p_id: n.id, p_motivo: m }); if (r.error) toast('No se pudo', r.error.message, 'alerta'); else { toast('Novedad anulada'); await cargar() } }} />}
          </div>))}
      </div>
      <Fotos titulo="Fotos de las llantas" tabla="ordenes_trabajo" registro={ot.id} categoria="llantas" carpeta={ot.numero} modulo="ot" puedeSubir={!cerrada} />
      {modal === 'ingreso' && <ModalIngreso ot={ot.id} ejes={ejes} inicial={ingreso.length ? aMapa(ingreso) : d.actuales} previos={d.actuales} onCerrar={() => setModal('')} onGuardado={async () => { toast('Estado al ingreso guardado'); await cargar() }} />}
      {modal === 'novedad' && <ModalNovedad ot={ot.id} posiciones={todasLasPosiciones(ejes)} actuales={ingreso.length ? aMapa(ingreso) : d.actuales} despachos={d.despachos} onCerrar={() => setModal('')} onGuardado={async () => { toast('Novedad de llanta registrada'); await cargar() }} />}
    </div>
  )
}

function ModalIngreso({ ot, ejes, inicial, previos, onCerrar, onGuardado }: { ot: string; ejes: ReturnType<typeof ejesDe>; inicial: Record<string, FilaLlanta>; previos: Record<string, FilaLlanta>; onCerrar: () => void; onGuardado: () => Promise<void> }) {
  const msg = useMensaje()
  const [v, setV] = useState<Record<string, FilaLlanta>>(inicial)
  const faltan = todasLasPosiciones(ejes).filter(p => !v[p])
  async function guardar() {
    if (faltan.length) { msg.mal(`Faltan ${faltan.length} llantas por revisar.`); return }
    const r = await supabase.rpc('guardar_llantas_ot', { p_ot: ot, p_momento: 'ot_ingreso', p_filas: Object.values(v) })
    if (r.error) msg.mal(r.error.message); else { await onGuardado(); onCerrar() }
  }
  return (
    <Modal titulo="Llantas al ingreso" icono="fa-circle-dot" ancho="max-w-4xl" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" onClick={() => void guardar()}>Guardar</button></>}>
      <DiagramaLlantas ejes={ejes} valores={v} previos={Object.keys(previos).length ? previos : undefined} onChange={setV} />
      {msg.vista}
    </Modal>
  )
}

function ModalNovedad({ ot, posiciones, actuales, despachos, onCerrar, onGuardado }: { ot: string; posiciones: string[]; actuales: Record<string, FilaLlanta>; despachos: R[]; onCerrar: () => void; onGuardado: () => Promise<void> }) {
  const msg = useMensaje()
  const [v, setV] = useState({ posicion: '', estado: 'desgaste', accion: 'cambio', labrado_mm: '', marca: '', serie: '', ot_repuesto_id: '', observacion: '' })
  async function guardar() {
    if (!v.posicion) { msg.mal('Elija la posición.'); return }
    const r = await supabase.rpc('guardar_llantas_ot', { p_ot: ot, p_momento: 'ot_novedad', p_filas: [v] })
    if (r.error) msg.mal(r.error.message); else { await onGuardado(); onCerrar() }
  }
  const antes = actuales[v.posicion]
  return (
    <Modal titulo="Novedad de llanta" icono="fa-circle-dot" ancho="max-w-xl" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" onClick={() => void guardar()}>Registrar</button></>}>
      <Campo etiqueta="Posición"><select className="campo-texto" value={v.posicion} onChange={e => setV({ ...v, posicion: e.target.value })}><option value="">— Elija —</option>{posiciones.map(p => <option key={p} value={p}>{nombrePosicion(p)}</option>)}</select></Campo>
      {antes && <p className="text-xs text-slate-500">Estado anterior: <b>{nombreEstadoLlanta(antes.estado)}</b>{antes.serie ? ` · serie ${antes.serie}` : ''}</p>}
      <div className="grid grid-cols-2 gap-3">
        <Campo etiqueta="Novedad (estado encontrado)"><select className="campo-texto" value={v.estado} onChange={e => setV({ ...v, estado: e.target.value })}>{ESTADOS_LLANTA.map(x => <option key={x.k} value={x.k}>{x.n}</option>)}</select></Campo>
        <Campo etiqueta="Acción"><select className="campo-texto" value={v.accion} onChange={e => setV({ ...v, accion: e.target.value })}>{ACCIONES_LLANTA.map(x => <option key={x.k} value={x.k}>{x.n}</option>)}</select></Campo>
      </div>
      {v.accion === 'cambio' && <>
        <div className="grid grid-cols-3 gap-3">
          <Campo etiqueta="Serie nueva"><input className="campo-texto" value={v.serie} onChange={e => setV({ ...v, serie: e.target.value.toUpperCase() })} /></Campo>
          <Campo etiqueta="Marca"><input className="campo-texto" value={v.marca} onChange={e => setV({ ...v, marca: e.target.value })} /></Campo>
          <Campo etiqueta="Labrado (mm)"><input className="campo-texto" inputMode="decimal" value={v.labrado_mm} onChange={e => setV({ ...v, labrado_mm: e.target.value })} /></Campo>
        </div>
        <Campo etiqueta="Llanta despachada por bodega (segmento 6)"><select className="campo-texto" value={v.ot_repuesto_id} onChange={e => { const d = despachos.find(x => x.id === e.target.value); setV({ ...v, ot_repuesto_id: e.target.value, marca: v.marca || d?.llanta_marca || '', serie: v.serie || d?.llanta_serie || '' }) }}>
          <option value="">— Sin despacho todavía —</option>{despachos.map(x => <option key={x.id} value={x.id}>#{x.numero_linea} · {x.articulo}{x.llanta ? ` · ${x.llanta}` : ''}{x.motivo_llanta ? ` · ${x.motivo_llanta}` : ''}</option>)}</select></Campo>
        {!despachos.length && <Aviso tipo="info">Si la llanta sale de bodega, pídala en el segmento 6 y después vincúlela aquí.</Aviso>}
      </>}
      <Campo etiqueta="Observación"><input className="campo-texto" value={v.observacion} onChange={e => setV({ ...v, observacion: e.target.value })} /></Campo>
      {msg.vista}
    </Modal>
  )
}
