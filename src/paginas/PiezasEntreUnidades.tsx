/* eslint-disable @typescript-eslint/no-explicit-any */
// Piezas que se sacan de una unidad (normalmente parada) para reparar otra.
// Cada registro queda "por reponer" hasta que la unidad de origen recibe su pieza (o se decide no reponerla).
import { useEffect, useState } from 'react'
import { useSesion } from '../lib/sesion'
import { supabase } from '../lib/supabase'
import { rpc } from '../lib/personal'
import { cargarCatalogos, type Catalogos } from '../lib/catalogos'
import { fecha, hoyISO } from '../lib/formato'
import { fN, norm } from '../lib/inventario'
import { exportarExcel } from '../lib/tableros'
import { Campo, Cargando, Modal, Pildora, useMensaje, useToast } from '../components/ui'
import { ChipsFiltro, Tarjeta } from '../components/TablaKardex'
import BuscadorVehiculo from '../components/BuscadorVehiculo'

type R = any
const EST: Record<string, [string, 'alerta' | 'ok' | 'neutro']> = { por_reponer: ['Por reponer', 'alerta'], repuesta: ['Repuesta', 'ok'], no_se_repone: ['No se repone', 'neutro'] }

export function usePuedePiezas() {
  const { perfil, tiene } = useSesion()
  return !!perfil && (['maestro', 'gerente', 'supervisor'].includes(perfil.rol) || tiene('operar_ot') || tiene('bodega'))
}

export default function PiezasEntreUnidades({ vehiculoId }: { vehiculoId?: string }) {
  const toast = useToast()
  const puede = usePuedePiezas()
  const [lista, setLista] = useState<R[] | null>(null)
  const [cat, setCat] = useState<Catalogos | null>(null)
  const [f, setF] = useState('por_reponer')
  const [q, setQ] = useState('')
  const [nuevo, setNuevo] = useState(false)
  const cargar = async () => {
    let c = supabase.from('v_piezas_entre_unidades').select('*').eq('anulado', false).order('fecha', { ascending: false }).limit(1000)
    if (vehiculoId) c = c.or(`vehiculo_origen_id.eq.${vehiculoId},vehiculo_destino_id.eq.${vehiculoId}`)
    const r = await c; setLista((r.data || []) as R[])
  }
  useEffect(() => { void cargar(); cargarCatalogos().then(setCat) }, [vehiculoId])
  if (!lista || !cat) return <Cargando />
  const t = norm(q)
  const vis = lista.filter(x => (f === 'todos' || x.estado === f) && (!t || norm(`${x.origen} ${x.destino} ${x.pieza} ${x.ot_numero || ''} ${x.motivo || ''}`).includes(t)))
  const porReponer = lista.filter(x => x.estado === 'por_reponer')
  const cerrar = async (x: R, estado: string) => {
    const como = estado === 'por_reponer' ? '' : prompt(estado === 'repuesta' ? `¿Cómo se repuso ${x.pieza} en ${x.origen}? (ej. compra SC-…, de bodega, de otra unidad)` : '¿Por qué no se repone?')
    if (estado !== 'por_reponer' && !como) return
    try { await rpc('cerrar_pieza_entre_unidades', { p_id: x.id, p_estado: estado, p_como: como }); toast('Listo'); await cargar() } catch (e) { toast('No se pudo', (e as Error).message, 'alerta') }
  }
  const anular = async (x: R) => { const m = prompt('¿Por qué se anula este registro?'); if (!m) return; try { await rpc('anular_pieza_entre_unidades', { p_id: x.id, p_motivo: m }); await cargar() } catch (e) { toast('No se pudo', (e as Error).message, 'alerta') } }
  return (
    <div className="space-y-3" data-piezas-unidades>
      {!vehiculoId && <>
        <p className="text-xs text-slate-500">Cuando se saca una pieza de una unidad (por ejemplo, una que está parada) para que otra salga a trabajar. Queda <b>por reponer</b> hasta que la unidad de origen recibe su pieza.</p>
        <div className="grid grid-cols-2 lg:grid-cols-4 gap-2">
          <Tarjeta k="Piezas por reponer" v={porReponer.length} tono={porReponer.length ? 'alerta' : 'ok'} />
          <Tarjeta k="Unidades a las que les falta una pieza" v={new Set(porReponer.map(x => x.vehiculo_origen_id)).size} />
          <Tarjeta k="Más antigua por reponer" v={porReponer.length ? `${Math.max(...porReponer.map(x => Number(x.dias)))} días` : '—'} />
          <Tarjeta k="Repuestas" v={lista.filter(x => x.estado === 'repuesta').length} tono="ok" />
        </div>
      </>}
      <div className="flex flex-wrap items-center gap-2">
        <ChipsFiltro opciones={[['por_reponer', 'Por reponer'], ['repuesta', 'Repuestas'], ['no_se_repone', 'No se reponen'], ['todos', 'Todas']]} valor={f} onChange={setF} />
        {!vehiculoId && <input className="campo-texto w-auto !py-1.5" placeholder="Buscar unidad, pieza u OT…" value={q} onChange={e => setQ(e.target.value)} />}
        <span className="flex-1" />
        {!vehiculoId && <button type="button" className="btn-gris" onClick={() => exportarExcel(`piezas_entre_unidades_${hoyISO()}`, 'PIEZAS ENTRE UNIDADES', hoyISO(), [['Por reponer', porReponer.length]], [{ titulo: 'Piezas', cab: ['Fecha', 'Pieza', 'Cantidad', 'Sale de', 'Va a', 'OT', 'Motivo', 'Estado', 'Días', 'Cómo se repuso', 'Técnico', 'Registró'], num: [2, 8],
          filas: vis.map(x => [fecha(x.fecha), x.pieza, Number(x.cantidad), x.origen, x.destino, x.ot_numero || '', x.motivo || '', EST[x.estado][0], Number(x.dias), x.repuesta_como || '', x.tecnico || '', x.registrado_por || '']) }])}><i className="fa-solid fa-file-excel" />Excel</button>}
        {puede && <button type="button" className="btn-rojo" onClick={() => setNuevo(true)}><i className="fa-solid fa-right-left" />Pasar una pieza</button>}
      </div>
      <div className="space-y-2">{vis.map(x => <div key={x.id} className="tarjeta p-3 text-xs flex flex-wrap items-center gap-x-3 gap-y-1" data-pieza={x.pieza}>
        <Pildora tipo={EST[x.estado][1]}>{EST[x.estado][0]}</Pildora>
        <b className="text-slate-800">{fN(x.cantidad, 0)} × {x.pieza}</b>{x.articulo_codigo && <span className="font-mono text-[10px] bg-emerald-50 text-emerald-700 border border-emerald-200 rounded px-1">{x.articulo_codigo}</span>}
        <span><b className="font-mono">{x.origen}</b> <i className="fa-solid fa-arrow-right text-industrial-red mx-1" /> <b className="font-mono">{x.destino}</b></span>
        {x.ot_numero && <span className="text-slate-500">{x.ot_numero}</span>}
        <span className="text-slate-500 flex-1 truncate">{x.motivo}{x.repuesta_como ? ` · ${x.repuesta_como}` : ''}</span>
        <span className="text-slate-400">{fecha(x.fecha)}{x.estado === 'por_reponer' ? ` · ${x.dias} d` : ''}</span>
        {puede && <span className="flex gap-1">{x.estado === 'por_reponer' ? <><button type="button" className="btn-gris !py-0.5 !px-2" onClick={() => void cerrar(x, 'repuesta')}>Repuesta</button><button type="button" className="btn-gris !py-0.5 !px-2" onClick={() => void cerrar(x, 'no_se_repone')}>No se repone</button></>
          : <button type="button" className="btn-gris !py-0.5 !px-2" onClick={() => void cerrar(x, 'por_reponer')}>Reabrir</button>}
          <button type="button" className="btn-gris !py-0.5 !px-2" title="Anular" onClick={() => void anular(x)}><i className="fa-solid fa-ban" /></button></span>}
      </div>)}
        {!vis.length && <p className="text-xs text-slate-400">Nada con ese filtro.</p>}</div>
      {nuevo && <ModalPieza cat={cat} vehiculoId={vehiculoId} onCerrar={() => setNuevo(false)} onListo={async () => { setNuevo(false); toast('Pieza registrada', 'Queda por reponer en la unidad de origen.'); await cargar() }} />}
    </div>
  )
}

function ModalPieza({ cat, vehiculoId, onCerrar, onListo }: { cat: Catalogos; vehiculoId?: string; onCerrar: () => void; onListo: () => Promise<void> }) {
  const msg = useMensaje()
  const [origen, setOrigen] = useState<R>(null)
  const [destino, setDestino] = useState<R>(vehiculoId ? cat.vehiculos.find(v => v.id === vehiculoId) || null : null)
  const [v, setV] = useState({ pieza: '', cantidad: '1', motivo: '', tecnico_id: '', observacion: '', fecha: hoyISO() })
  const [ocupado, setOcupado] = useState(false)
  const [arts, setArts] = useState<{ id: string; codigo: string | null; nombre: string }[]>([])
  useEffect(() => { void supabase.from('articulos').select('id, codigo, nombre').eq('anulado', false).order('nombre').limit(10000).then(r => setArts((r.data || []) as typeof arts)) }, [])
  const etiqueta = (a: { codigo: string | null; nombre: string }) => a.codigo ? `${a.codigo} · ${a.nombre}` : a.nombre
  const art = arts.find(a => etiqueta(a) === v.pieza.trim()) || null
  async function guardar() {
    msg.limpiar()
    if (!origen || !destino) { msg.mal('Elija de qué unidad sale la pieza y a qué unidad va.'); return }
    if (!v.pieza.trim()) { msg.mal('Escriba qué pieza se pasó.'); return }
    setOcupado(true)
    try { await rpc('guardar_pieza_entre_unidades', { p: { ...v, pieza: art ? art.nombre : v.pieza, articulo_id: art?.id || null, vehiculo_origen_id: origen.id, vehiculo_destino_id: destino.id, tecnico_id: v.tecnico_id || null } }); await onListo() }
    catch (e) { msg.mal((e as Error).message) } finally { setOcupado(false) }
  }
  return (
    <Modal titulo="Pasar una pieza de una unidad a otra" icono="fa-right-left" ancho="max-w-2xl" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" disabled={ocupado} onClick={() => void guardar()}>Registrar</button></>}>
      <div className="grid sm:grid-cols-2 gap-3">
        <Campo etiqueta="Sale de la unidad (le falta la pieza)"><BuscadorVehiculo cat={cat} valor={origen} onChange={setOrigen} /></Campo>
        <Campo etiqueta="Va a la unidad (la que se repara)"><BuscadorVehiculo cat={cat} valor={destino} onChange={setDestino} /></Campo>
      </div>
      <div className="grid grid-cols-3 gap-3">
        <div className="col-span-2"><Campo etiqueta="Pieza (busque en el kardex o escriba una línea libre)">
          <input aria-label="Pieza" className="campo-texto" list="dl-piezas-kardex" autoComplete="off" placeholder="Código o nombre del kardex… o escriba la pieza" value={v.pieza} onChange={e => setV({ ...v, pieza: e.target.value })} />
          <datalist id="dl-piezas-kardex">{arts.map(a => <option key={a.id} value={etiqueta(a)} />)}</datalist>
          {v.pieza.trim() && <p className="text-[11px] mt-1" data-tipo-pieza>{art ? <span className="text-emerald-700"><i className="fa-solid fa-box mr-1" />Del kardex: <b>{art.codigo || art.nombre}</b></span> : <span className="text-slate-500"><i className="fa-solid fa-pen mr-1" />Línea libre (no está en el kardex)</span>}</p>}
        </Campo></div>
        <Campo etiqueta="Cantidad"><input className="campo-texto" inputMode="decimal" value={v.cantidad} onChange={e => setV({ ...v, cantidad: e.target.value })} /></Campo>
      </div>
      <Campo etiqueta="Por qué"><input aria-label="Motivo" className="campo-texto" placeholder="Ej. la otra está parada esperando repuesto; esta tiene viaje" value={v.motivo} onChange={e => setV({ ...v, motivo: e.target.value })} /></Campo>
      <div className="grid sm:grid-cols-2 gap-3">
        <Campo etiqueta="Técnico que la pasó (opcional)"><select className="campo-texto" value={v.tecnico_id} onChange={e => setV({ ...v, tecnico_id: e.target.value })}><option value="">—</option>{cat.tecnicos.filter(t => t.activo).map(t => <option key={t.id} value={t.id}>{t.codigo} · {t.nombres}</option>)}</select></Campo>
        <Campo etiqueta="Fecha"><input type="date" className="campo-texto" max={hoyISO()} value={v.fecha} onChange={e => setV({ ...v, fecha: e.target.value })} /></Campo>
      </div>
      <p className="text-[11px] text-slate-500">Si la unidad que se repara tiene una OT abierta, se liga sola. La pieza queda “por reponer” en la unidad de origen.</p>
      {msg.vista}
    </Modal>
  )
}
