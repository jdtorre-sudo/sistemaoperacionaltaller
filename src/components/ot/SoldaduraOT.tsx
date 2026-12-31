/* eslint-disable @typescript-eslint/no-explicit-any */
// Bodega de soldadura (101): ventana para despachar a una OT (o de uso general) y el espacio
// «Bodega de soldadura» dentro de la pestaña de repuestos de la OT.
import { useEffect, useMemo, useState } from 'react'
import { supabase } from '../../lib/supabase'
import { useSesion } from '../../lib/sesion'
import { fecha, hoyISO } from '../../lib/formato'
import { fM, fN, norm, pNum } from '../../lib/inventario'
import { rpc } from '../../lib/personal'
import { Campo, Modal, Pildora, useMensaje, useToast } from '../ui'
import Autocompletar, { opcionesPersonas } from '../Autocompletar'
import { CierresArea } from './Cierre'

type R = any

/** ¿Quién despacha de la bodega de soldadura? El bodeguero de soldadura, el líder de soldadura y los jefes. */
export function usePuedeSoldadura() {
  const { perfil, tiene } = useSesion()
  const jefe = !!perfil && ['maestro', 'gerente', 'supervisor'].includes(perfil.rol)
  const lider = perfil?.rol === 'lider_taller' && perfil.taller === 'soldadura'
  const opera = tiene('bodega_soldadura')
  return { jefe, lider, opera, despacha: jefe || lider || opera, bodegaMatriz: tiene('bodega'), verCostos: jefe || opera || tiene('ver_costos') }
}

/** Ventana para sacar un artículo de la bodega de soldadura hacia una OT (con trabajo y técnico) o de uso general. */
export function ModalDespachoSoldadura({ otFija, inicial, onCerrar, onListo }: { otFija?: { id: string; numero: string }; inicial?: R; onCerrar: () => void; onListo: (m: string) => Promise<void> | void }) {
  const msg = useMensaje()
  const [saldos, setSaldos] = useState<R[] | null>(null)
  const [ots, setOts] = useState<R[]>([])
  const [trabajos, setTrabajos] = useState<R[]>([])
  const [tecnicos, setTecnicos] = useState<R[]>([])
  const [buscar, setBuscar] = useState('')
  const [art, setArt] = useState<R | null>(inicial || null)
  const [v, setV] = useState({ cantidad: '1', orden_trabajo_id: otFija?.id || '', trabajo_id: '', tecnico_id: '', observacion: '', fecha: hoyISO() })
  const [ocupado, setOcupado] = useState(false)
  useEffect(() => {
    supabase.from('v_soldadura_saldos').select('id, codigo, nombre, unidad, saldo').eq('inhabilitado', false).gt('saldo', 0).order('nombre').then(r => setSaldos((r.data || []) as R[]))
    supabase.from('tecnicos').select('id, codigo, nombres, especialidad, activo').order('codigo').then(r => setTecnicos(((r.data || []) as R[]).filter(t => t.activo !== false && t.especialidad !== 'mecanica')))
    if (!otFija) supabase.from('ordenes_trabajo').select('id, numero, vehiculos(codigo)').eq('anulado', false).neq('estado', 'entregado').order('creado_en', { ascending: false }).limit(300).then(r => setOts((r.data || []) as R[]))
  }, [otFija])
  useEffect(() => {
    setTrabajos([])
    if (v.orden_trabajo_id) supabase.from('ot_trabajos').select('id, numero_linea, intervencion_nombre, sistema_nombre, taller').eq('orden_trabajo_id', v.orden_trabajo_id).eq('anulado', false).order('numero_linea').then(r => setTrabajos((r.data || []) as R[]))
  }, [v.orden_trabajo_id])
  const res = useMemo(() => { const q = norm(buscar); return (saldos || []).filter(a => !q || norm(`${a.codigo} ${a.nombre}`).includes(q)).slice(0, 15) }, [buscar, saldos])
  async function guardar() {
    if (!art) { msg.mal('Elija el artículo.'); return }
    const c = pNum(v.cantidad); if (!c || c <= 0) { msg.mal('La cantidad debe ser mayor a 0.'); return }
    if (c > Number(art.saldo)) { msg.mal(`No hay saldo suficiente: hay ${fN(art.saldo)}.`); return }
    setOcupado(true)
    try {
      await rpc('despachar_soldadura', { p: { articulo_id: art.id, cantidad: c, orden_trabajo_id: v.orden_trabajo_id || null, trabajo_id: v.trabajo_id || null, tecnico_id: v.tecnico_id || null, observacion: v.observacion, fecha: v.fecha } })
      await onListo(`${art.nombre}: despachado${v.orden_trabajo_id ? ' a la OT' : ' (uso general)'}`)
    } catch (e) { msg.mal((e as Error).message) }
    setOcupado(false)
  }
  return (
    <Modal titulo={otFija ? `Despachar de la bodega de soldadura a la OT ${otFija.numero}` : 'Despachar de la bodega de soldadura'} icono="fa-fire-burner" ancho="max-w-2xl" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" data-guardar-despacho-sold disabled={ocupado} onClick={() => void guardar()}>Despachar</button></>}>
      {art ? <div className="flex items-center gap-2 bg-slate-50 border border-slate-200 rounded-xl p-3 text-xs"><b className="flex-1">{art.nombre} <span className="text-slate-400">{art.codigo}</span></b>Saldo en soldadura <b>{fN(art.saldo)}</b>
        <button type="button" className="btn-gris !py-1" onClick={() => setArt(null)}>Cambiar</button></div> : (
        <Campo etiqueta="Artículo de la bodega de soldadura">
          <input aria-label="Buscar artículo de soldadura" className="campo-texto" autoFocus placeholder={saldos ? 'Escriba código o nombre…' : 'Cargando…'} value={buscar} onChange={e => setBuscar(e.target.value)} />
          {res.length > 0 && <div className="border border-slate-200 rounded-xl mt-1 max-h-56 overflow-auto divide-y divide-slate-100">{res.map(a => (
            <button key={a.id} type="button" data-art-sold={a.codigo} className="w-full text-left px-3 py-2 hover:bg-blue-50 flex gap-2 text-xs" onClick={() => setArt(a)}>
              <span className="flex-1"><b>{a.nombre}</b> <span className="text-slate-400">{a.codigo}</span></span><b>{fN(a.saldo)} {a.unidad}</b></button>))}</div>}
          {saldos && !saldos.length && <p className="text-xs text-slate-400 mt-1">La bodega de soldadura no tiene saldo: registre un ingreso o pida una transferencia a bodega matriz.</p>}
        </Campo>)}
      <div className="grid grid-cols-2 gap-3">
        <Campo etiqueta="Cantidad"><input aria-label="Cantidad" className="campo-texto" inputMode="decimal" value={v.cantidad} onChange={e => setV({ ...v, cantidad: e.target.value })} /></Campo>
        <Campo etiqueta="Fecha"><input type="date" className="campo-texto" max={hoyISO()} value={v.fecha} onChange={e => setV({ ...v, fecha: e.target.value })} /></Campo>
      </div>
      <div className="grid sm:grid-cols-2 gap-3">
        {!otFija && <Campo etiqueta="OT (vacío = uso general del taller)"><Autocompletar etiqueta="OT" vacio="— Uso general —" placeholder="Número de OT o unidad (vacío = uso general)" valor={v.orden_trabajo_id} onChange={x => setV({ ...v, orden_trabajo_id: x, trabajo_id: '' })}
          opciones={ots.map(o => ({ id: o.id, texto: `${o.numero} · ${o.vehiculos?.codigo || 'sin unidad'}` }))} /></Campo>}
        <Campo etiqueta="Trabajo (opcional)"><select aria-label="Trabajo" className="campo-texto" value={v.trabajo_id} disabled={!v.orden_trabajo_id} onChange={e => setV({ ...v, trabajo_id: e.target.value })}><option value="">—</option>
          {trabajos.map(t => <option key={t.id} value={t.id}>#{t.numero_linea} · {t.taller === 'soldadura' ? 'Soldadura' : 'Mecánica'} · {t.intervencion_nombre}</option>)}</select></Campo>
        <Campo etiqueta="Técnico que lo recibe (opcional)"><Autocompletar etiqueta="Técnico" valor={v.tecnico_id} onChange={x => setV({ ...v, tecnico_id: x })} opciones={opcionesPersonas(tecnicos)} /></Campo>
      </div>
      <Campo etiqueta="Observación"><input className="campo-texto" value={v.observacion} onChange={e => setV({ ...v, observacion: e.target.value })} /></Campo>
      {msg.vista}
    </Modal>
  )
}

/** Ventana pequeña para devolver a la bodega de soldadura lo que no se usó de un despacho a OT. */
export function ModalDevolverSoldadura({ desp, onCerrar, onListo }: { desp: R; onCerrar: () => void; onListo: (m: string) => Promise<void> | void }) {
  const msg = useMensaje()
  const queda = Number(desp.salida) - Number(desp.devuelto || 0)
  const [c, setC] = useState(String(queda))
  const [obs, setObs] = useState('')
  const [ocupado, setOcupado] = useState(false)
  return (
    <Modal titulo={`Devolver «${desp.articulo}» a la bodega de soldadura`} icono="fa-rotate-left" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" data-guardar-devolucion-sold disabled={ocupado} onClick={async () => {
        const n = pNum(c); if (!n || n <= 0 || n > queda) { msg.mal(`Puede devolver de 0 a ${fN(queda)}.`); return }
        setOcupado(true)
        try { await rpc('devolver_soldadura_ot', { p: { despacho_id: desp.id, cantidad: n, observacion: obs } }); await onListo('Devuelto a la bodega de soldadura') } catch (e) { msg.mal((e as Error).message) }
        setOcupado(false)
      }}>Devolver</button></>}>
      <p>Se despacharon <b>{fN(desp.salida)}</b>{Number(desp.devuelto) > 0 && <> y ya volvieron <b>{fN(desp.devuelto)}</b></>}{desp.ot_numero && <> a la OT <b>{desp.ot_numero}</b></>}.</p>
      <Campo etiqueta="Cantidad que vuelve"><input aria-label="Cantidad que vuelve" className="campo-texto" inputMode="decimal" value={c} onChange={e => setC(e.target.value)} /></Campo>
      <Campo etiqueta="Observación"><input className="campo-texto" value={obs} onChange={e => setObs(e.target.value)} /></Campo>
      {msg.vista}
    </Modal>
  )
}

/** Espacio «Bodega de soldadura» en la pestaña de repuestos de la OT. */
export function SoldaduraOT({ ot, abierta }: { ot: { id: string; numero: string }; abierta: boolean }) {
  const toast = useToast()
  const p = usePuedeSoldadura()
  const [movs, setMovs] = useState<R[] | null>(null)
  const [nuevo, setNuevo] = useState(false)
  const [devolver, setDevolver] = useState<R | null>(null)
  const cargar = async () => {
    const r = await supabase.from('v_soldadura_movimientos').select('*').eq('orden_trabajo_id', ot.id).order('creado_en')
    setMovs((r.data || []) as R[])
  }
  useEffect(() => { void cargar() }, [ot.id])
  const desp = (movs || []).filter(m => m.origen === 'despacho_ot')
  const total = desp.filter(m => !m.anulado).reduce((a, m) => a + (Number(m.salida) - Number(m.devuelto || 0)) * Number(m.costo_unitario || 0), 0)
  const listo = async (m: string) => { toast(m); setNuevo(false); setDevolver(null); await cargar() }
  return (
    <div className="tarjeta p-4 space-y-3 border-l-4 border-l-orange-400" data-repuestos-soldadura>
      <div className="flex flex-wrap items-center gap-2">
        <h4 className="font-extrabold text-sm text-industrial-navy flex-1"><i className="fa-solid fa-fire-burner text-orange-500 mr-1" />Bodega de soldadura</h4>
        {p.verCostos && desp.length > 0 && <span className="text-xs text-slate-500">Costo: <b>{fM(total)}</b></span>}
        {abierta && p.despacha && <button type="button" className="btn-rojo !py-1" data-despachar-soldadura onClick={() => setNuevo(true)}><i className="fa-solid fa-plus" />Despachar de soldadura</button>}
      </div>
      {!movs ? <p className="text-xs text-slate-400">Cargando…</p> : !desp.length ? <p className="text-xs text-slate-400">Sin despachos de la bodega de soldadura a esta OT.</p> : (
        <div className="overflow-x-auto"><table className="w-full text-xs">
          <thead className="bg-slate-50 text-[10px] uppercase text-slate-500"><tr><th className="p-2 text-left">Fecha</th><th className="p-2 text-left">Artículo</th><th className="p-2 text-right">Despachado</th><th className="p-2 text-right">Devuelto</th><th className="p-2 text-left">Trabajo / técnico</th>{p.verCostos && <th className="p-2 text-right">Costo</th>}<th /></tr></thead>
          <tbody className="divide-y divide-slate-100">{desp.map(m => <tr key={m.id} data-fila-sold-ot={m.codigo} className={m.anulado ? 'text-slate-400 line-through' : ''}>
            <td className="p-2">{fecha(m.fecha)}</td><td className="p-2"><b>{m.articulo}</b> <span className="text-slate-400">{m.codigo}</span></td>
            <td className="p-2 text-right font-bold">{fN(m.salida)}</td><td className="p-2 text-right">{Number(m.devuelto) > 0 ? fN(m.devuelto) : ''}</td>
            <td className="p-2">{m.trabajo ? `#${m.trabajo_linea} ${m.trabajo}` : ''}{m.tecnico && <div className="text-slate-500">{m.tecnico}</div>}</td>
            {p.verCostos && <td className="p-2 text-right">{fM((Number(m.salida) - Number(m.devuelto || 0)) * Number(m.costo_unitario || 0))}</td>}
            <td className="p-2">{abierta && p.despacha && !m.anulado && Number(m.salida) > Number(m.devuelto || 0) && <button type="button" className="btn-gris !py-0.5 !px-2" data-devolver-sold onClick={() => setDevolver(m)}>Devolver</button>}</td></tr>)}</tbody></table></div>)}
      {!p.despacha && abierta && <p className="text-[11px] text-slate-400">Lo despacha el bodeguero de soldadura o el líder de soldadura.</p>}
      {desp.some(m => !m.anulado) && <CierresArea otId={ot.id} cerrada={!abierta} soloArea="bodega_soldadura" refresco={movs} />}
      {nuevo && <ModalDespachoSoldadura otFija={ot} onCerrar={() => setNuevo(false)} onListo={listo} />}
      {devolver && <ModalDevolverSoldadura desp={devolver} onCerrar={() => setDevolver(null)} onListo={listo} />}
    </div>
  )
}

export const ORIGEN_SOLD: Record<string, [string, 'info' | 'alerta' | 'ok' | 'mal']> = {
  saldo_inicial: ['Saldo inicial', 'info'], transferencia: ['De bodega matriz', 'info'], compra: ['Compra', 'ok'], ingreso: ['Ingreso', 'ok'], ajuste: ['Ajuste', 'alerta'],
  despacho_ot: ['A la OT', 'alerta'], consumo: ['Uso general', 'alerta'], devolucion_ot: ['Devuelto de OT', 'ok'], devolucion_matriz: ['A bodega matriz', 'info'], devolucion_proveedor: ['Al proveedor', 'mal'],
}
export const PildoraOrigenSold = ({ o }: { o: string }) => { const x = ORIGEN_SOLD[o] || [o, 'info']; return <Pildora tipo={x[1]}>{x[0]}</Pildora> }
