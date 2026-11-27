/* eslint-disable @typescript-eslint/no-explicit-any */
// Bodega de soldadura: bodega principal transfiere insumos (salen del kardex), soldadura registra
// lo que usa (por OT o consumo general) y devuelve lo que no usó (vuelve al kardex).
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

type R = any
const TIPOS: Record<string, [string, 'info' | 'alerta' | 'ok']> = { transferencia: ['Transferencia', 'info'], consumo: ['Usado', 'alerta'], devolucion: ['Devuelto', 'ok'] }

export default function BodegaSoldadura() {
  const { perfil, tiene } = useSesion()
  const toast = useToast()
  const jefe = !!perfil && ['maestro', 'gerente', 'supervisor'].includes(perfil.rol)
  const lider = perfil?.rol === 'lider_taller' && perfil.taller === 'soldadura'
  const bodega = tiene('bodega')
  const [saldos, setSaldos] = useState<R[] | null>(null)
  const [movs, setMovs] = useState<R[]>([])
  const [cat, setCat] = useState<Catalogos | null>(null)
  const [ver, setVer] = useState('saldos')
  const [buscar, setBuscar] = useState('')
  const [modal, setModal] = useState<null | { t: 'transferencia' | 'consumo' | 'devolucion'; art?: R }>(null)
  const cargar = async () => {
    const [s, m] = await Promise.all([supabase.from('v_saldos_soldadura').select('*').order('nombre'), supabase.from('v_bodega_soldadura').select('*').order('creado_en', { ascending: false }).limit(1000)])
    setSaldos((s.data || []) as R[]); setMovs((m.data || []) as R[])
  }
  useEffect(() => { void cargar(); cargarCatalogos().then(setCat) }, [])
  if (!jefe && !lider && !bodega) return <Aviso tipo="alerta">La bodega de soldadura es para bodega, el líder de soldadura y los jefes.</Aviso>
  if (!saldos || !cat) return <Cargando />
  const q = norm(buscar)
  const visS = saldos.filter(s => (ver === 'saldos' ? Number(s.saldo) > 0 : true) && (!q || norm(`${s.codigo} ${s.nombre}`).includes(q)))
  const visM = movs.filter(m => !q || norm(`${m.codigo} ${m.articulo} ${m.ot_numero || ''} ${m.observacion || ''}`).includes(q))
  const mes = hoyISO().slice(0, 7)
  const usadoMes = movs.filter(m => !m.anulado && m.tipo === 'consumo' && String(m.fecha).startsWith(mes))
  const valorMes = usadoMes.reduce((a, m) => a + Number(m.cantidad) * Number(m.costo_unitario || 0), 0)
  const hacer = async (fn: string, args: Record<string, unknown>, okm: string) => { try { await rpc(fn, args); toast(okm); await cargar() } catch (e) { toast('No se pudo', (e as Error).message, 'alerta') } }
  return (
    <section className="space-y-5">
      <TituloSeccion icono="fa-fire-burner" titulo="Bodega de soldadura" subtitulo="Bodega principal transfiere (sale del kardex) → soldadura registra lo que usa, por OT o general → lo que sobra se devuelve (vuelve al kardex)." />
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-2">
        <Tarjeta k="Artículos con saldo" v={saldos.filter(s => Number(s.saldo) > 0).length} s="en la bodega de soldadura" tono="azul" />
        <Tarjeta k="Usado este mes" v={usadoMes.length} s="registros de uso" tono="alerta" />
        <Tarjeta k="Para OT este mes" v={usadoMes.filter(m => m.orden_trabajo_id).length} s={`${usadoMes.filter(m => !m.orden_trabajo_id).length} de uso general`} />
        <Tarjeta k="Valor usado este mes" v={jefe || tiene('ver_costos') ? fM(valorMes) : '—'} s="al costo del kardex" />
      </div>
      <div className="flex flex-wrap gap-2">
        {bodega && <button type="button" className="btn-rojo" onClick={() => setModal({ t: 'transferencia' })}><i className="fa-solid fa-right-left" />Transferir desde bodega principal</button>}
        {(lider || jefe) && <button type="button" className={bodega ? 'btn-gris' : 'btn-rojo'} onClick={() => setModal({ t: 'consumo' })}><i className="fa-solid fa-fire-flame-curved" />Registrar lo usado</button>}
        <button type="button" className="btn-gris" onClick={() => setModal({ t: 'devolucion' })}><i className="fa-solid fa-rotate-left" />Devolver a bodega principal</button>
        <button type="button" className="btn-gris" onClick={() => exportarExcel(`bodega_soldadura_${hoyISO()}`, 'BODEGA DE SOLDADURA', hoyISO(), [], [
          { titulo: 'Saldos', cab: ['Código', 'Artículo', 'Transferido', 'Usado', 'Devuelto', 'Saldo'], num: [2, 3, 4, 5], filas: saldos.map(s => [s.codigo, s.nombre, Number(s.transferido), Number(s.consumido), Number(s.devuelto), Number(s.saldo)]) },
          { titulo: 'Movimientos', cab: ['Fecha', 'Tipo', 'Código', 'Artículo', 'Cantidad', 'OT', 'Unidad', 'Técnico', 'Observación', 'Anulado'], num: [4],
            filas: movs.map(m => [fecha(m.fecha), TIPOS[m.tipo][0], m.codigo, m.articulo, Number(m.cantidad), m.ot_numero || '', m.vehiculo || '', m.tecnico || '', m.observacion || '', m.anulado ? 'SÍ' : '']) }])}><i className="fa-solid fa-file-excel" />Excel</button>
      </div>
      <div className="flex flex-wrap items-center gap-2">
        <ChipsFiltro opciones={[['saldos', 'Con saldo'], ['todos_art', 'Todos los artículos'], ['movimientos', 'Movimientos']]} valor={ver} onChange={setVer} />
        <input className="campo-texto max-w-xs" placeholder="Buscar artículo u OT…" value={buscar} onChange={e => setBuscar(e.target.value)} />
      </div>
      {ver !== 'movimientos' ? (
        <div className="tarjeta overflow-x-auto"><table className="w-full text-xs" data-saldos-soldadura>
          <thead className="bg-slate-50 text-[10px] uppercase text-slate-500"><tr><th className="p-2 text-left">Código</th><th className="p-2 text-left">Artículo</th><th className="p-2 text-right">Transferido</th><th className="p-2 text-right">Usado</th><th className="p-2 text-right">Devuelto</th><th className="p-2 text-right">Saldo</th><th /></tr></thead>
          <tbody className="divide-y divide-slate-100">{visS.map(s => <tr key={s.articulo_id} data-articulo={s.codigo}>
            <td className="p-2 font-mono">{s.codigo}</td><td className="p-2 font-bold">{s.nombre}</td><td className="p-2 text-right">{fN(s.transferido)}</td><td className="p-2 text-right">{fN(s.consumido)}</td>
            <td className="p-2 text-right">{fN(s.devuelto)}</td><td className="p-2 text-right font-extrabold text-industrial-navy">{fN(s.saldo)}</td>
            <td className="p-2 whitespace-nowrap">{Number(s.saldo) > 0 && (lider || jefe) && <button type="button" className="btn-gris !py-0.5 !px-2" onClick={() => setModal({ t: 'consumo', art: s })}>Usar</button>}</td></tr>)}
            {!visS.length && <tr><td colSpan={7} className="p-4 text-center text-slate-400">Sin artículos en la bodega de soldadura.</td></tr>}</tbody></table></div>
      ) : (
        <div className="tarjeta overflow-x-auto"><table className="w-full text-xs">
          <thead className="bg-slate-50 text-[10px] uppercase text-slate-500"><tr><th className="p-2 text-left">Fecha</th><th className="p-2 text-left">Tipo</th><th className="p-2 text-left">Artículo</th><th className="p-2 text-right">Cantidad</th><th className="p-2 text-left">OT / uso</th><th className="p-2 text-left">Técnico</th><th className="p-2 text-left">Registró</th><th /></tr></thead>
          <tbody className="divide-y divide-slate-100">{visM.map(m => <tr key={m.id} className={m.anulado ? 'text-slate-400 line-through' : ''}>
            <td className="p-2">{fecha(m.fecha)}</td><td className="p-2"><Pildora tipo={TIPOS[m.tipo][1]}>{TIPOS[m.tipo][0]}</Pildora></td>
            <td className="p-2"><b>{m.articulo}</b> <span className="text-slate-400">{m.codigo}</span></td><td className="p-2 text-right font-bold">{fN(m.cantidad)}</td>
            <td className="p-2">{m.ot_numero ? `${m.ot_numero} · ${m.vehiculo || ''}${m.trabajo ? ' · ' + m.trabajo : ''}` : m.tipo === 'consumo' ? 'Uso general' : ''}{m.observacion && <div className="text-slate-500">{m.observacion}</div>}{m.anulado && <div>Anulado: {m.anulado_motivo}</div>}</td>
            <td className="p-2">{m.tecnico}</td><td className="p-2 text-slate-500">{m.registrado_por}</td>
            <td className="p-2">{!m.anulado && (m.tipo === 'transferencia' ? bodega : true) && <button type="button" className="btn-gris !py-0.5 !px-2" title="Anular" onClick={() => { const x = prompt('Motivo para anular:'); if (x) void hacer('anular_mov_soldadura', { p_id: m.id, p_motivo: x }, 'Movimiento anulado') }}><i className="fa-solid fa-ban" /></button>}</td></tr>)}
            {!visM.length && <tr><td colSpan={8} className="p-4 text-center text-slate-400">Sin movimientos.</td></tr>}</tbody></table></div>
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
  const [v, setV] = useState({ cantidad: '1', orden_trabajo_id: '', trabajo_id: '', tecnico_id: '', observacion: '', fecha: hoyISO() })
  const [ots, setOts] = useState<R[]>([])
  const [trabajos, setTrabajos] = useState<R[]>([])
  const [ocupado, setOcupado] = useState(false)
  useEffect(() => {
    if (tipo === 'transferencia') leerSaldos().then(setPrincipal).catch(() => setPrincipal([]))
    if (tipo === 'consumo') supabase.from('ordenes_trabajo').select('id, numero, vehiculos(codigo)').eq('anulado', false).neq('estado', 'entregado').order('creado_en', { ascending: false }).limit(300).then(r => setOts((r.data || []) as R[]))
  }, [tipo])
  useEffect(() => { setTrabajos([]); if (v.orden_trabajo_id) supabase.from('ot_trabajos').select('id, numero_linea, intervencion_nombre, sistema_nombre').eq('orden_trabajo_id', v.orden_trabajo_id).eq('taller', 'soldadura').eq('anulado', false).order('numero_linea').then(r => setTrabajos((r.data || []) as R[])) }, [v.orden_trabajo_id])
  const fuente = tipo === 'transferencia' ? (principal || []).map(a => ({ id: a.id, codigo: a.codigo, nombre: a.nombre, saldo: a.saldo })) : saldos.filter(s => Number(s.saldo) > 0).map(s => ({ id: s.articulo_id, codigo: s.codigo, nombre: s.nombre, saldo: Number(s.saldo) }))
  const res = useMemo(() => { const q = norm(buscar); return q ? fuente.filter(a => norm(`${a.codigo} ${a.nombre}`).includes(q)).slice(0, 12) : fuente.slice(0, tipo === 'transferencia' ? 0 : 12) }, [buscar, fuente.length])
  const titulo = tipo === 'transferencia' ? 'Transferir de bodega principal a soldadura' : tipo === 'consumo' ? 'Registrar lo usado en soldadura' : 'Devolver a bodega principal'
  const fn = tipo === 'transferencia' ? 'transferir_a_soldadura' : tipo === 'consumo' ? 'consumir_soldadura' : 'devolver_de_soldadura'
  async function guardar() {
    if (!art) { msg.mal('Elija el artículo.'); return }
    const c = pNum(v.cantidad); if (!c || c <= 0) { msg.mal('La cantidad debe ser mayor a 0.'); return }
    if (c > art.saldo) { msg.mal(`No hay saldo suficiente: hay ${fN(art.saldo)}.`); return }
    setOcupado(true)
    try { await rpc(fn, { p: { articulo_id: art.id, cantidad: c, orden_trabajo_id: v.orden_trabajo_id || null, trabajo_id: v.trabajo_id || null, tecnico_id: v.tecnico_id || null, observacion: v.observacion, fecha: v.fecha } }); await onListo(`${art.nombre}: ${tipo === 'transferencia' ? 'transferido' : tipo === 'consumo' ? 'registrado como usado' : 'devuelto'}`) }
    catch (e) { msg.mal((e as Error).message) }
    setOcupado(false)
  }
  return (
    <Modal titulo={titulo} icono="fa-fire-burner" ancho="max-w-2xl" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" disabled={ocupado} onClick={() => void guardar()}>Guardar</button></>}>
      {art ? <div className="flex items-center gap-2 bg-slate-50 border border-slate-200 rounded-xl p-3 text-xs"><b className="flex-1">{art.nombre} <span className="text-slate-400">{art.codigo}</span></b>{tipo === 'transferencia' ? 'Saldo bodega principal' : 'Saldo soldadura'} <b>{fN(art.saldo)}</b>
        <button type="button" className="btn-gris !py-1" onClick={() => setArt(null)}>Cambiar</button></div> : (
        <Campo etiqueta={tipo === 'transferencia' ? 'Artículo del kardex' : 'Artículo de la bodega de soldadura'}>
          <input aria-label="Buscar artículo" className="campo-texto" autoFocus placeholder={tipo === 'transferencia' && !principal ? 'Cargando…' : 'Código o nombre…'} value={buscar} onChange={e => setBuscar(e.target.value)} />
          {res.length > 0 && <div className="border border-slate-200 rounded-xl mt-1 max-h-56 overflow-auto divide-y divide-slate-100">{res.map(a => (
            <button key={a.id} type="button" disabled={a.saldo <= 0} className="w-full text-left px-3 py-2 hover:bg-blue-50 flex gap-2 text-xs disabled:opacity-40" onClick={() => setArt(a)}>
              <span className="flex-1"><b>{a.nombre}</b> <span className="text-slate-400">{a.codigo}</span></span><b>{fN(a.saldo)}{a.saldo <= 0 ? ' · sin saldo' : ''}</b></button>))}</div>}
          {tipo !== 'transferencia' && !fuente.length && <p className="text-xs text-slate-400 mt-1">La bodega de soldadura está vacía: pida una transferencia a bodega principal.</p>}
        </Campo>)}
      <div className="grid grid-cols-2 gap-3">
        <Campo etiqueta="Cantidad"><input aria-label="Cantidad" className="campo-texto" inputMode="decimal" value={v.cantidad} onChange={e => setV({ ...v, cantidad: e.target.value })} /></Campo>
        <Campo etiqueta="Fecha"><input type="date" className="campo-texto" max={hoyISO()} value={v.fecha} onChange={e => setV({ ...v, fecha: e.target.value })} /></Campo>
      </div>
      {tipo === 'consumo' && <>
        <div className="grid sm:grid-cols-2 gap-3">
          <Campo etiqueta="OT (vacío = uso general del taller)"><select aria-label="OT" className="campo-texto" value={v.orden_trabajo_id} onChange={e => setV({ ...v, orden_trabajo_id: e.target.value, trabajo_id: '' })}><option value="">— Uso general —</option>
            {ots.map(o => <option key={o.id} value={o.id}>{o.numero} · {o.vehiculos?.codigo}</option>)}</select></Campo>
          <Campo etiqueta="Trabajo de soldadura (opcional)"><select className="campo-texto" value={v.trabajo_id} disabled={!v.orden_trabajo_id} onChange={e => setV({ ...v, trabajo_id: e.target.value })}><option value="">—</option>
            {trabajos.map(t => <option key={t.id} value={t.id}>#{t.numero_linea} · {t.sistema_nombre} · {t.intervencion_nombre}</option>)}</select></Campo>
        </div>
        <Campo etiqueta="Técnico que lo usó (opcional)"><select className="campo-texto" value={v.tecnico_id} onChange={e => setV({ ...v, tecnico_id: e.target.value })}><option value="">—</option>
          {cat.tecnicos.filter(t => t.activo !== false && t.especialidad !== 'mecanica').map(t => <option key={t.id} value={t.id}>{t.codigo} · {t.nombres}</option>)}</select></Campo>
      </>}
      <Campo etiqueta="Observación"><input className="campo-texto" value={v.observacion} onChange={e => setV({ ...v, observacion: e.target.value })} /></Campo>
      {msg.vista}
    </Modal>
  )
}
