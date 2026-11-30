/* eslint-disable @typescript-eslint/no-explicit-any */
// Bodega de controlistas: bodega principal transfiere repuestos e insumos (salen del kardex), los controlistas
// registran lo que usan en cada unidad que atienden fuera del taller (y en su OT si tiene una abierta)
// y devuelven lo que no usaron (vuelve al kardex). Igual que la bodega de soldadura.
import { useEffect, useMemo, useState } from 'react'
import { useSesion } from '../lib/sesion'
import { supabase } from '../lib/supabase'
import { cargarCatalogos, type Catalogos } from '../lib/catalogos'
import { fecha, hoyISO } from '../lib/formato'
import { fM, fN, leerSaldos, norm, pNum, type SaldoArticulo } from '../lib/inventario'
import { rpc } from '../lib/personal'
import { exportarExcel } from '../lib/tableros'
import { Aviso, Campo, Cargando, Modal, Pildora, TituloSeccion, useMensaje, useToast } from '../components/ui'
import { ChipsFiltro, Tarjeta } from '../components/TablaKardex'
import BuscadorVehiculo from '../components/BuscadorVehiculo'

type R = any
const TIPOS: Record<string, [string, 'info' | 'alerta' | 'ok']> = { transferencia: ['Recibido de bodega', 'info'], consumo: ['Usado en unidad', 'alerta'], devolucion: ['Devuelto', 'ok'] }

export default function BodegaControlistas() {
  const { perfil, tiene } = useSesion()
  const toast = useToast()
  const jefe = !!perfil && ['maestro', 'gerente', 'supervisor'].includes(perfil.rol)
  const controlista = tiene('actas')
  const bodega = tiene('bodega')
  const [saldos, setSaldos] = useState<R[] | null>(null)
  const [movs, setMovs] = useState<R[]>([])
  const [cat, setCat] = useState<Catalogos | null>(null)
  const [ver, setVer] = useState('saldos')
  const [buscar, setBuscar] = useState('')
  const [modal, setModal] = useState<null | { t: 'transferencia' | 'consumo' | 'devolucion'; art?: R }>(null)
  const cargar = async () => {
    const [s, m] = await Promise.all([supabase.from('v_saldos_controlistas').select('*').order('nombre'), supabase.from('v_bodega_controlistas').select('*').order('creado_en', { ascending: false }).limit(1000)])
    setSaldos((s.data || []) as R[]); setMovs((m.data || []) as R[])
  }
  useEffect(() => { void cargar(); cargarCatalogos().then(setCat) }, [])
  if (!jefe && !controlista && !bodega) return <Aviso tipo="alerta">La bodega de controlistas es para bodega, los controlistas y los jefes.</Aviso>
  if (!saldos || !cat) return <Cargando />
  const q = norm(buscar)
  const visS = saldos.filter(s => (ver === 'saldos' ? Number(s.saldo) > 0 : true) && (!q || norm(`${s.codigo} ${s.nombre}`).includes(q)))
  const visM = movs.filter(m => !q || norm(`${m.codigo} ${m.articulo} ${m.vehiculo || ''} ${m.ot_numero || ''} ${m.lugar || ''} ${m.observacion || ''}`).includes(q))
  const mes = hoyISO().slice(0, 7)
  const usadoMes = movs.filter(m => !m.anulado && m.tipo === 'consumo' && String(m.fecha).startsWith(mes))
  const valorMes = usadoMes.reduce((a, m) => a + Number(m.cantidad) * Number(m.costo_unitario || 0), 0)
  const hacer = async (fn: string, args: Record<string, unknown>, okm: string) => { try { await rpc(fn, args); toast(okm); await cargar() } catch (e) { toast('No se pudo', (e as Error).message, 'alerta') } }
  const usa = controlista || jefe
  return (
    <section className="space-y-5" data-bodega-controlistas>
      <TituloSeccion icono="fa-toolbox" titulo="Bodega de controlistas" subtitulo="Lo que se llevan los controlistas para atender unidades fuera del taller: bodega principal transfiere (sale del kardex) → se registra en qué unidad se usó (y su OT si tiene) → lo que sobra se devuelve (vuelve al kardex)." />
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-2">
        <Tarjeta k="Artículos con saldo" v={saldos.filter(s => Number(s.saldo) > 0).length} s="en manos de los controlistas" tono="azul" />
        <Tarjeta k="Usado este mes" v={usadoMes.length} s="registros de uso" tono="alerta" />
        <Tarjeta k="Unidades atendidas este mes" v={new Set(usadoMes.map(m => m.vehiculo_id)).size} s={`${usadoMes.filter(m => m.orden_trabajo_id).length} con OT`} />
        <Tarjeta k="Valor usado este mes" v={jefe || tiene('ver_costos') ? fM(valorMes) : '—'} s="al costo del kardex" />
      </div>
      <div className="flex flex-wrap gap-2">
        {bodega && <button type="button" className="btn-rojo" onClick={() => setModal({ t: 'transferencia' })}><i className="fa-solid fa-right-left" />Entregar desde bodega principal</button>}
        {usa && <button type="button" className={bodega ? 'btn-gris' : 'btn-rojo'} onClick={() => setModal({ t: 'consumo' })}><i className="fa-solid fa-truck" />Registrar lo usado en una unidad</button>}
        <button type="button" className="btn-gris" onClick={() => setModal({ t: 'devolucion' })}><i className="fa-solid fa-rotate-left" />Devolver lo que no se usó</button>
        <button type="button" className="btn-gris" onClick={() => exportarExcel(`bodega_controlistas_${hoyISO()}`, 'BODEGA DE CONTROLISTAS', hoyISO(), [], [
          { titulo: 'Saldos', cab: ['Código', 'Artículo', 'Recibido', 'Usado', 'Devuelto', 'Saldo'], num: [2, 3, 4, 5], filas: saldos.map(s => [s.codigo, s.nombre, Number(s.transferido), Number(s.consumido), Number(s.devuelto), Number(s.saldo)]) },
          { titulo: 'Movimientos', cab: ['Fecha', 'Tipo', 'Código', 'Artículo', 'Cantidad', 'Unidad', 'OT', 'Lugar', 'Observación', 'Registró', 'Anulado'], num: [4],
            filas: movs.map(m => [fecha(m.fecha), TIPOS[m.tipo][0], m.codigo, m.articulo, Number(m.cantidad), m.vehiculo || '', m.ot_numero || '', m.lugar || '', m.observacion || '', m.registrado_por || '', m.anulado ? 'SÍ' : '']) }])}><i className="fa-solid fa-file-excel" />Excel</button>
      </div>
      <div className="flex flex-wrap items-center gap-2">
        <ChipsFiltro opciones={[['saldos', 'Con saldo'], ['todos_art', 'Todos los artículos'], ['movimientos', 'Movimientos']]} valor={ver} onChange={setVer} />
        <input className="campo-texto max-w-xs" placeholder="Buscar artículo, unidad u OT…" value={buscar} onChange={e => setBuscar(e.target.value)} />
      </div>
      {ver !== 'movimientos' ? (
        <div className="tarjeta overflow-x-auto"><table className="w-full text-xs" data-saldos-controlistas>
          <thead className="bg-slate-50 text-[10px] uppercase text-slate-500"><tr><th className="p-2 text-left">Código</th><th className="p-2 text-left">Artículo</th><th className="p-2 text-right">Recibido</th><th className="p-2 text-right">Usado</th><th className="p-2 text-right">Devuelto</th><th className="p-2 text-right">Saldo</th><th className="p-2" /></tr></thead>
          <tbody className="divide-y divide-slate-100">{visS.map(s => <tr key={s.articulo_id} data-articulo={s.codigo}>
            <td className="p-2 font-mono">{s.codigo}</td><td className="p-2 font-bold">{s.nombre}</td><td className="p-2 text-right">{fN(s.transferido)}</td><td className="p-2 text-right">{fN(s.consumido)}</td>
            <td className="p-2 text-right">{fN(s.devuelto)}</td><td className="p-2 text-right font-extrabold text-industrial-navy">{fN(s.saldo)}</td>
            <td className="p-2 whitespace-nowrap">{Number(s.saldo) > 0 && usa && <button type="button" className="btn-gris !py-0.5 !px-2" onClick={() => setModal({ t: 'consumo', art: s })}>Usar</button>}</td></tr>)}
            {!visS.length && <tr><td colSpan={7} className="p-4 text-center text-slate-400">Sin artículos en la bodega de controlistas.</td></tr>}</tbody></table></div>
      ) : (
        <div className="tarjeta overflow-x-auto"><table className="w-full text-xs">
          <thead className="bg-slate-50 text-[10px] uppercase text-slate-500"><tr><th className="p-2 text-left">Fecha</th><th className="p-2 text-left">Tipo</th><th className="p-2 text-left">Artículo</th><th className="p-2 text-right">Cantidad</th><th className="p-2 text-left">Unidad / OT / lugar</th><th className="p-2 text-left">Registró</th><th className="p-2" /></tr></thead>
          <tbody className="divide-y divide-slate-100">{visM.map(m => <tr key={m.id} className={m.anulado ? 'text-slate-400 line-through' : ''}>
            <td className="p-2">{fecha(m.fecha)}</td><td className="p-2"><Pildora tipo={TIPOS[m.tipo][1]}>{TIPOS[m.tipo][0]}</Pildora></td>
            <td className="p-2"><b>{m.articulo}</b> <span className="text-slate-400">{m.codigo}</span></td><td className="p-2 text-right font-bold">{fN(m.cantidad)}</td>
            <td className="p-2">{m.vehiculo ? <b>{m.vehiculo}</b> : ''}{m.ot_numero ? ` · ${m.ot_numero}` : ''}{m.lugar ? ` · ${m.lugar}` : ''}{m.observacion && <div className="text-slate-500">{m.observacion}</div>}{m.anulado && <div>Anulado: {m.anulado_motivo}</div>}</td>
            <td className="p-2 text-slate-500">{m.registrado_por}</td>
            <td className="p-2">{!m.anulado && (m.tipo === 'transferencia' ? bodega : true) && <button type="button" className="btn-gris !py-0.5 !px-2" title="Anular" onClick={() => { const x = prompt('Motivo para anular:'); if (x) void hacer('anular_mov_controlistas', { p_id: m.id, p_motivo: x }, 'Movimiento anulado') }}><i className="fa-solid fa-ban" /></button>}</td></tr>)}
            {!visM.length && <tr><td colSpan={7} className="p-4 text-center text-slate-400">Sin movimientos.</td></tr>}</tbody></table></div>
      )}
      {modal && <ModalMov tipo={modal.t} inicial={modal.art} saldos={saldos} cat={cat} onCerrar={() => setModal(null)} onListo={async m => { toast(m); setModal(null); await cargar() }} />}
    </section>
  )
}

function ModalMov({ tipo, inicial, saldos, cat, onCerrar, onListo }: { tipo: 'transferencia' | 'consumo' | 'devolucion'; inicial?: R; saldos: R[]; cat: Catalogos; onCerrar: () => void; onListo: (m: string) => Promise<void> }) {
  const msg = useMensaje()
  const [principal, setPrincipal] = useState<SaldoArticulo[] | null>(null)
  const [buscar, setBuscar] = useState('')
  const [art, setArt] = useState<{ id: string; codigo: string; nombre: string; saldo: number } | null>(inicial ? { id: inicial.articulo_id, codigo: inicial.codigo, nombre: inicial.nombre, saldo: Number(inicial.saldo) } : null)
  const [v, setV] = useState({ cantidad: '1', lugar: '', observacion: '', fecha: hoyISO() })
  const [veh, setVeh] = useState<R>(null)
  const [ot, setOt] = useState<R>(null)
  const [ocupado, setOcupado] = useState(false)
  useEffect(() => { if (tipo === 'transferencia') leerSaldos().then(setPrincipal).catch(() => setPrincipal([])) }, [tipo])
  useEffect(() => { setOt(null); if (veh) supabase.from('ordenes_trabajo').select('id, numero').eq('vehiculo_id', veh.id).eq('anulado', false).neq('estado', 'entregado').order('fecha_apertura', { ascending: false }).limit(1).then(r => setOt((r.data || [])[0] || null)) }, [veh?.id])
  const fuente = tipo === 'transferencia' ? (principal || []).map(a => ({ id: a.id, codigo: a.codigo || '', nombre: a.nombre, saldo: a.saldo })) : saldos.filter(s => Number(s.saldo) > 0).map(s => ({ id: s.articulo_id, codigo: s.codigo, nombre: s.nombre, saldo: Number(s.saldo) }))
  const res = useMemo(() => { const q = norm(buscar); return q ? fuente.filter(a => norm(`${a.codigo} ${a.nombre}`).includes(q)).slice(0, 12) : fuente.slice(0, tipo === 'transferencia' ? 0 : 12) }, [buscar, fuente.length])
  const titulo = tipo === 'transferencia' ? 'Entregar de bodega principal a controlistas' : tipo === 'consumo' ? 'Registrar lo usado en una unidad' : 'Devolver a bodega principal lo que no se usó'
  const fn = tipo === 'transferencia' ? 'transferir_a_controlistas' : tipo === 'consumo' ? 'consumir_controlistas' : 'devolver_de_controlistas'
  async function guardar() {
    if (!art) { msg.mal('Elija el artículo.'); return }
    const c = pNum(v.cantidad); if (!c || c <= 0) { msg.mal('La cantidad debe ser mayor a 0.'); return }
    if (c > art.saldo) { msg.mal(`No hay saldo suficiente: hay ${fN(art.saldo)}.`); return }
    if (tipo === 'consumo' && !veh) { msg.mal('Elija la unidad que se atendió.'); return }
    setOcupado(true)
    try {
      await rpc(fn, { p: { articulo_id: art.id, cantidad: c, vehiculo_id: veh?.id || null, orden_trabajo_id: ot?.id || null, lugar: v.lugar, observacion: v.observacion, fecha: v.fecha } })
      await onListo(`${art.nombre}: ${tipo === 'transferencia' ? 'entregado a controlistas' : tipo === 'consumo' ? `usado en ${veh.codigo}${ot ? ` (${ot.numero})` : ''}` : 'devuelto a bodega principal'}`)
    } catch (e) { msg.mal((e as Error).message) }
    setOcupado(false)
  }
  return (
    <Modal titulo={titulo} icono="fa-toolbox" ancho="max-w-2xl" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" disabled={ocupado} onClick={() => void guardar()}>Guardar</button></>}>
      {art ? <div className="flex items-center gap-2 bg-slate-50 border border-slate-200 rounded-xl p-3 text-xs"><b className="flex-1">{art.nombre} <span className="text-slate-400">{art.codigo}</span></b>{tipo === 'transferencia' ? 'Saldo bodega principal' : 'Saldo controlistas'} <b>{fN(art.saldo)}</b>
        <button type="button" className="btn-gris !py-1" onClick={() => setArt(null)}>Cambiar</button></div> : (
        <Campo etiqueta={tipo === 'transferencia' ? 'Artículo del kardex' : 'Artículo de la bodega de controlistas'}>
          <input aria-label="Buscar artículo" className="campo-texto" autoFocus placeholder={tipo === 'transferencia' && !principal ? 'Cargando…' : 'Código o nombre…'} value={buscar} onChange={e => setBuscar(e.target.value)} />
          {res.length > 0 && <div className="border border-slate-200 rounded-xl mt-1 max-h-56 overflow-auto divide-y divide-slate-100">{res.map(a => (
            <button key={a.id} type="button" disabled={a.saldo <= 0} className="w-full text-left px-3 py-2 hover:bg-blue-50 flex gap-2 text-xs disabled:opacity-40" onClick={() => setArt(a)}>
              <span className="flex-1"><b>{a.nombre}</b> <span className="text-slate-400">{a.codigo}</span></span><b>{fN(a.saldo)}{a.saldo <= 0 ? ' · sin saldo' : ''}</b></button>))}</div>}
          {tipo !== 'transferencia' && !fuente.length && <p className="text-xs text-slate-400 mt-1">La bodega de controlistas está vacía: pida a bodega principal que les entregue.</p>}
        </Campo>)}
      <div className="grid grid-cols-2 gap-3">
        <Campo etiqueta="Cantidad"><input aria-label="Cantidad" className="campo-texto" inputMode="decimal" value={v.cantidad} onChange={e => setV({ ...v, cantidad: e.target.value })} /></Campo>
        <Campo etiqueta="Fecha"><input type="date" className="campo-texto" max={hoyISO()} value={v.fecha} onChange={e => setV({ ...v, fecha: e.target.value })} /></Campo>
      </div>
      {tipo === 'consumo' && <>
        <Campo etiqueta="Unidad que se atendió"><BuscadorVehiculo cat={cat} valor={veh} onChange={setVeh} /></Campo>
        {veh && <p className="text-xs" data-ot-controlista>{ot ? <>Tiene la <b>{ot.numero}</b> abierta: el uso se carga también a esa OT.</> : 'No tiene OT abierta: el uso queda registrado en la unidad.'}</p>}
        <Campo etiqueta="Dónde se atendió"><input aria-label="Lugar" className="campo-texto" placeholder="Ej. patio norte, en ruta km 40, cliente…" value={v.lugar} onChange={e => setV({ ...v, lugar: e.target.value })} /></Campo>
      </>}
      <Campo etiqueta="Observación"><input className="campo-texto" value={v.observacion} onChange={e => setV({ ...v, observacion: e.target.value })} /></Campo>
      {msg.vista}
    </Modal>
  )
}
