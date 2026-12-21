/* eslint-disable @typescript-eslint/no-explicit-any */
// Rescates de unidades en ruta: orden de rescate, técnicos, bitácora, repuestos (despacho y liquidación) y cierre.
import Fotos from '../components/Fotos'
import BuscadorChofer from '../components/BuscadorChofer'
import { useEffect, useMemo, useState } from 'react'
import { Link, useNavigate, useParams } from 'react-router-dom'
import { useFiltroUrl, useVolver } from '../lib/navegacion'
import { useSesion } from '../lib/sesion'
import { supabase, ok } from '../lib/supabase'
import { cargarCatalogos, type Catalogos } from '../lib/catalogos'
import { fechaHora, hm } from '../lib/formato'
import { fM, fN, leerSaldos, norm, pNum, type SaldoArticulo } from '../lib/inventario'
import { rpc } from '../lib/personal'
import { Aviso, Campo, Cargando, Modal, Pildora, TituloSeccion, useMensaje, useToast } from '../components/ui'
import { ChipsFiltro } from '../components/TablaKardex'
import BuscadorVehiculo from '../components/BuscadorVehiculo'

type R = any
const ESTADOS: Record<string, [string, 'alerta' | 'info' | 'ok' | 'mal' | 'neutro' | 'marino']> = {
  asignado: ['Asignado', 'alerta'], en_curso: ['En curso', 'info'], resuelto_en_ruta: ['Resuelto en ruta', 'ok'], requiere_taller: ['Requiere taller', 'mal'], cerrado: ['Cerrado', 'neutro']
}
const TIPOS_BITACORA = [{ k: 'salida', n: 'Salida' }, { k: 'llegada', n: 'Llegada al sitio' }, { k: 'diagnostico', n: 'Diagnóstico' }, { k: 'trabajo', n: 'Trabajo realizado' },
  { k: 'solucion', n: 'Solucionado: sigue en ruta' }, { k: 'remolque', n: 'Va remolcada / al taller' }, { k: 'regreso', n: 'Regreso' }, { k: 'nota', n: 'Nota' }]
const nombreTipo = (k: string) => TIPOS_BITACORA.find(t => t.k === k)?.n || k

function usePermisos(cat: Catalogos | null) {
  const { tiene, perfil } = useSesion()
  const miTecnico = cat?.tecnicos.find(t => t.usuario_id === perfil?.id)?.id || null
  return { supervisor: tiene('operar_ot'), bodega: tiene('bodega'), costos: tiene('ver_costos'), miTecnico, tecnico: perfil?.rol === 'tecnico' }
}

export default function Rescates() {
  const { id } = useParams()
  const [cat, setCat] = useState<Catalogos | null>(null)
  useEffect(() => { cargarCatalogos().then(setCat).catch(() => undefined) }, [])
  if (!cat) return <Cargando />
  return id ? <FichaRescate id={id} cat={cat} /> : <Lista cat={cat} />
}

// ======================================================================= Lista
function Lista({ cat }: { cat: Catalogos }) {
  const P = usePermisos(cat)
  const nav = useNavigate()
  const toast = useToast()
  const [lista, setLista] = useState<R[] | null>(null)
  const [f, setF] = useFiltroUrl('ver', P.tecnico ? 'mios' : 'abiertos')
  const [nuevo, setNuevo] = useState(false)
  useEffect(() => { supabase.from('v_rescates').select('*').eq('anulado', false).order('fecha_reporte', { ascending: false }).limit(500).then(r => setLista((r.data || []) as R[])) }, [])
  const vis = (lista || []).filter(r => f === 'todos' ? true : f === 'mios' ? (r.tecnico_ids || []).includes(P.miTecnico) : f === 'liquidar' ? Number(r.por_liquidar) > 0 : r.estado !== 'cerrado')
  return (
    <section className="space-y-5">
      <TituloSeccion icono="fa-truck-medical" titulo={P.tecnico ? 'Mis rescates' : 'Rescates en ruta'} subtitulo="Unidad varada en ruta: el supervisor asigna técnicos, el técnico lleva la bitácora, bodega despacha y liquida los repuestos, y si hace falta se abre la OT.">
        {P.supervisor && <button type="button" className="btn-rojo" onClick={() => setNuevo(true)}><i className="fa-solid fa-plus" />Nuevo rescate</button>}
      </TituloSeccion>
      <ChipsFiltro opciones={[...(P.miTecnico ? [['mios', 'Asignados a mí'] as [string, string]] : []), ['abiertos', 'Abiertos'], ['liquidar', 'Por liquidar repuestos'], ['todos', 'Todos']]} valor={f} onChange={setF} />
      {!lista ? <Cargando /> : <div className="space-y-2">
        {vis.map(r => { const [n, t] = ESTADOS[r.estado] || [r.estado, 'neutro']; return (
          <Link key={r.id} to={`/rescates/${r.id}`} data-rescate={r.numero} className="tarjeta p-3 flex flex-wrap items-center gap-x-3 gap-y-1 text-xs hover:shadow-md">
            <span className="font-mono font-bold text-industrial-navy">{r.numero}</span><Pildora tipo={t}>{n}</Pildora>
            {r.prioridad === 'alta' && r.estado !== 'cerrado' && <Pildora tipo="mal">URGENTE</Pildora>}
            <b>{r.vehiculo}{r.placa ? ` · ${r.placa}` : ''}</b><span className="text-slate-500">{fechaHora(r.fecha_reporte)}</span>
            <span className="flex-1 min-w-[200px]"><i className="fa-solid fa-location-dot mr-1 text-industrial-red" />{r.ubicacion} · {r.falla_reportada}</span>
            <span>{r.tecnicos}</span>
            {Number(r.por_liquidar) > 0 && <Pildora tipo="alerta">{r.por_liquidar} repuesto(s) por liquidar</Pildora>}
            {r.ot_numero && <span className="text-slate-500">→ {r.ot_numero}</span>}
          </Link>) })}
        {!vis.length && <p className="text-xs text-slate-400">No hay rescates con ese filtro.</p>}
      </div>}
      {nuevo && <ModalRescate cat={cat} onCerrar={() => setNuevo(false)} onGuardado={r => { toast('Rescate asignado', `${r.numero}: los técnicos lo ven en “Mis rescates”.`); nav(`/rescates/${r.id}`) }} />}
    </section>
  )
}

export function ModalRescate({ cat, inicial, onCerrar, onGuardado }: { cat: Catalogos; inicial?: R; onCerrar: () => void; onGuardado: (r: R) => void }) {
  const msg = useMensaje()
  const [veh, setVeh] = useState(inicial ? cat.vehiculos.find(v => v.id === inicial.vehiculo_id) || null : null)
  const [v, setV] = useState({ conductor_id: inicial?.conductor_id || '', ubicacion: inicial?.ubicacion || '', falla_reportada: inicial?.falla_reportada || '', prioridad: inicial?.prioridad || 'alta', vehiculo_apoyo: inicial?.vehiculo_apoyo || '' })
  const [tecs, setTecs] = useState<Set<string>>(new Set(inicial?.tecnico_ids || []))
  async function guardar() {
    try { const r = await rpc('guardar_rescate', { p: { id: inicial?.id || null, vehiculo_id: veh?.id, ...v, tecnicos: [...tecs] } }); onGuardado(r); onCerrar() } catch (e) { msg.mal((e as Error).message) }
  }
  return (
    <Modal titulo={inicial?.id ? `Editar ${inicial.numero}` : 'Nuevo rescate'} icono="fa-truck-medical" ancho="max-w-2xl" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" onClick={() => void guardar()}>{inicial?.id ? 'Guardar' : 'Asignar rescate'}</button></>}>
      {!inicial?.vehiculo_id && <Campo etiqueta="Unidad varada"><BuscadorVehiculo cat={cat} valor={veh} onChange={x => { setVeh(x); if (x?.conductor_asignado_id) setV(y => ({ ...y, conductor_id: x.conductor_asignado_id! })) }} /></Campo>}
      <div className="grid sm:grid-cols-2 gap-3">
        <Campo etiqueta="Chofer"><BuscadorChofer conductores={cat.conductores} valor={v.conductor_id} onChange={id => setV({ ...v, conductor_id: id })} vacio="— Sin chofer —" /></Campo>
        <Campo etiqueta="Prioridad"><select className="campo-texto" value={v.prioridad} onChange={e => setV({ ...v, prioridad: e.target.value })}><option value="alta">Urgente</option><option value="media">Media</option><option value="baja">Baja</option></select></Campo>
      </div>
      <Campo etiqueta="Dónde está (ruta, referencia, km)"><input className="campo-texto" value={v.ubicacion} onChange={e => setV({ ...v, ubicacion: e.target.value })} /></Campo>
      <Campo etiqueta="Qué reporta el chofer"><input className="campo-texto" value={v.falla_reportada} onChange={e => setV({ ...v, falla_reportada: e.target.value })} /></Campo>
      <Campo etiqueta="Vehículo de apoyo (opcional)"><input className="campo-texto" placeholder="Camioneta, grúa…" value={v.vehiculo_apoyo} onChange={e => setV({ ...v, vehiculo_apoyo: e.target.value })} /></Campo>
      <Campo etiqueta="Técnicos que van al rescate">
        <div className="flex flex-wrap gap-1">{cat.tecnicos.filter(t => t.activo).map(t => (
          <button key={t.id} type="button" onClick={() => { const s = new Set(tecs); if (s.has(t.id)) s.delete(t.id); else s.add(t.id); setTecs(s) }}
            className={'px-2.5 py-1.5 rounded-lg border text-xs font-bold ' + (tecs.has(t.id) ? 'bg-industrial-navy text-white border-industrial-navy' : 'bg-white border-slate-200 text-slate-600')}>{t.codigo} · {t.nombres}</button>))}</div></Campo>
      {msg.vista}
    </Modal>
  )
}

// ======================================================================= Ficha
/** Ficha del rescate. enOT = se muestra dentro de la OT de rescate (089): sin botón de volver ni opción de abrir otra OT. */
export function FichaRescate({ id, cat, enOT }: { id: string; cat: Catalogos; enOT?: boolean }) {
  const P = usePermisos(cat)
  const toast = useToast()
  const [d, setD] = useState<{ r: R; bit: R[]; rep: R[] } | null>(null)
  const [modal, setModal] = useState<'' | 'editar' | 'despachar' | 'liquidar' | 'cerrar'>('')
  const volver = useVolver('/rescates')
  const [b, setB] = useState({ tipo: 'salida', texto: '' })
  const cargar = async () => {
    const [r, bit, rep] = await Promise.all([
      supabase.from('v_rescates').select('*').eq('id', id).single().then(x => ok(x) as R),
      supabase.from('rescate_bitacora').select('*, tecnicos(codigo, nombres)').eq('rescate_id', id).eq('anulado', false).order('fecha_hora').then(x => ok(x) as R[]),
      supabase.from('v_rescate_repuestos').select('*').eq('rescate_id', id).eq('anulado', false).order('creado_en').then(x => ok(x) as R[])
    ])
    setD({ r, bit, rep })
  }
  useEffect(() => { void cargar() }, [id])
  if (!d) return <Cargando />
  const { r, bit, rep } = d
  const asignado = P.miTecnico && (r.tecnico_ids || []).includes(P.miTecnico)
  const abierto = r.estado !== 'cerrado'
  const [n, t] = ESTADOS[r.estado] || [r.estado, 'neutro']
  async function escribir() {
    try { await rpc('registrar_bitacora_rescate', { p_rescate: id, p_tipo: b.tipo, p_texto: b.texto }); setB({ tipo: 'trabajo', texto: '' }); toast('Bitácora guardada'); await cargar() } catch (e) { toast('No se pudo', (e as Error).message, 'alerta') }
  }
  const porLiquidar = rep.filter(x => !x.liquidado_en)
  return (
    <section className="space-y-5 max-w-5xl">
      <div className="bg-industrial-navy text-white rounded-2xl p-4 border-b-4 border-industrial-red space-y-1">
        <div className="flex flex-wrap items-center gap-2">{!enOT && <button type="button" onClick={volver} className="text-slate-300 hover:text-white text-xs"><i className="fa-solid fa-arrow-left mr-1" />Rescates</button>}
          <span className="font-mono text-xs bg-slate-800 border border-slate-700 px-2 py-0.5 rounded-lg">{r.numero}</span><Pildora tipo={t}>{n.toUpperCase()}</Pildora>
          {r.prioridad === 'alta' && abierto && <span className="text-[10px] font-bold px-2 py-0.5 rounded-full bg-red-600">URGENTE</span>}
          <span className="flex-1" />{P.supervisor && abierto && <button type="button" className="bg-slate-700 hover:bg-slate-600 px-3 py-1.5 rounded-xl text-xs font-bold" onClick={() => setModal('editar')}><i className="fa-solid fa-pen mr-1" />Editar</button>}</div>
        <h2 className="text-lg font-bold"><i className="fa-solid fa-truck-front mr-2 text-slate-400" />{r.vehiculo}{r.placa ? ` · ${r.placa}` : ''} · {r.falla_reportada}</h2>
        <p className="text-xs text-slate-300"><i className="fa-solid fa-location-dot mr-1" />{r.ubicacion} · reportado {fechaHora(r.fecha_reporte)}{r.conductor ? ` · chofer ${r.conductor}` : ''}{r.vehiculo_apoyo ? ` · apoyo: ${r.vehiculo_apoyo}` : ''}</p>
        <p className="text-xs text-slate-300">Técnicos: <b className="text-white">{r.tecnicos}</b>{Number(r.horas) > 0 && ` · ${hm(r.horas)} h reales`}{r.ot_numero && !enOT && <> · <Link className="underline" to={`/ot/${r.orden_trabajo_id}`}>{r.ot_numero}</Link></>}</p>
        {r.resultado && <p className="text-xs"><b>Resultado:</b> {r.resultado.replace('resuelto_en_ruta', 'Resuelto en ruta').replace('requiere_taller', 'Requiere taller')}</p>}
      </div>

      <div className="tarjeta p-4 space-y-3" data-bitacora>
        <h3 className="font-extrabold text-industrial-navy text-sm"><i className="fa-solid fa-book mr-1 text-industrial-red" />Bitácora del rescate</h3>
        {!bit.length ? <p className="text-xs text-slate-400 italic">Todavía no hay entradas.</p> : <ol className="relative border-l-2 border-slate-200 ml-2 space-y-3">
          {bit.map(x => <li key={x.id} className="ml-4 text-xs"><span className="absolute -left-[7px] w-3 h-3 rounded-full bg-industrial-red mt-1" />
            <p className="text-slate-500">{fechaHora(x.fecha_hora)} · <b className="text-industrial-navy">{nombreTipo(x.tipo)}</b>{x.tecnicos ? ` · ${x.tecnicos.codigo}` : ''}</p><p className="text-slate-800">{x.texto}</p></li>)}</ol>}
        {abierto && (asignado || P.supervisor) && <div className="border-t border-slate-100 pt-3 space-y-2">
          <div className="flex flex-wrap gap-1">{TIPOS_BITACORA.map(x => <button key={x.k} type="button" onClick={() => setB({ ...b, tipo: x.k })}
            className={'px-2.5 py-1.5 rounded-lg border text-[11px] font-bold ' + (b.tipo === x.k ? 'bg-industrial-navy text-white border-industrial-navy' : 'bg-white border-slate-200 text-slate-600')}>{x.n}</button>)}</div>
          <textarea aria-label="Qué pasó" className="campo-texto" rows={3} placeholder="Qué pasó, qué se encontró, qué se hizo…" value={b.texto} onChange={e => setB({ ...b, texto: e.target.value })} />
          <div className="flex justify-end"><button type="button" className="btn-rojo" disabled={!b.texto.trim()} onClick={() => void escribir()}><i className="fa-solid fa-plus" />Agregar a la bitácora</button></div>
        </div>}
      </div>

      <div className="tarjeta p-4"><Fotos titulo="Fotos del rescate (falla, repuesto retirado, solución)" tabla="rescates" registro={r.id} categoria="rescate" carpeta={r.numero} modulo="rescates" puedeSubir={abierto && (asignado || P.supervisor || P.bodega)} /></div>

      <div className="tarjeta p-4 space-y-3" data-repuestos-rescate>
        <div className="flex flex-wrap items-center gap-2"><h3 className="font-extrabold text-industrial-navy text-sm flex-1"><i className="fa-solid fa-boxes-stacked mr-1 text-industrial-red" />Repuestos llevados</h3>
          {P.bodega && abierto && <button type="button" className="btn-rojo !py-1 text-xs" onClick={() => setModal('despachar')}><i className="fa-solid fa-plus" />Despachar</button>}
          {P.bodega && porLiquidar.length > 0 && <button type="button" className="btn-marino !py-1 text-xs" onClick={() => setModal('liquidar')}><i className="fa-solid fa-scale-balanced" />Usado / devolver lo que no se usó ({porLiquidar.length})</button>}</div>
        {!rep.length ? <p className="text-xs text-slate-400 italic">No se despacharon repuestos.</p> : (
          <table className="w-full text-xs"><thead className="text-[10px] uppercase text-slate-400"><tr><th className="text-left py-1">Artículo</th><th className="text-right">Llevado</th><th className="text-right">Usado</th><th className="text-right">Devuelto</th><th className="text-left pl-3">Retira</th>{P.costos && <th className="text-right">Costo usado</th>}<th /></tr></thead>
            <tbody>{rep.map(x => <tr key={x.id} className="border-t border-slate-100"><td className="py-1.5"><b>{x.articulo}</b> <span className="text-slate-400">{x.codigo}</span></td><td className="text-right">{fN(x.cantidad)}</td>
              <td className="text-right">{x.usado == null ? '—' : fN(x.usado)}</td><td className="text-right">{x.liquidado_en ? fN(x.devuelto) : '—'}</td><td className="pl-3">{x.tecnico_codigo}</td>
              {P.costos && <td className="text-right">{x.costo_unitario != null ? fM(Number(x.costo_unitario) * Number(x.usado ?? x.cantidad)) : ''}</td>}
              <td className="text-right">{x.liquidado_en ? <Pildora tipo="ok">LIQUIDADO</Pildora> : <Pildora tipo="alerta">POR LIQUIDAR</Pildora>}</td></tr>)}</tbody></table>)}
        <p className="text-[11px] text-slate-500">Al volver, bodega liquida: lo usado queda como costo de la unidad y lo que no se usó vuelve al kardex.</p>
      </div>

      {P.supervisor && abierto && <div className="flex justify-end"><button type="button" className="btn-marino" onClick={() => setModal('cerrar')}><i className="fa-solid fa-flag-checkered" />Cerrar rescate</button></div>}
      {modal === 'editar' && <ModalRescate cat={cat} inicial={r} onCerrar={() => setModal('')} onGuardado={() => { toast('Rescate actualizado'); void cargar() }} />}
      {modal === 'despachar' && <ModalDespachar rescate={r} cat={cat} onCerrar={() => setModal('')} onGuardado={async m => { toast('Repuesto despachado', m); await cargar() }} />}
      {modal === 'liquidar' && <ModalLiquidar rescate={r} lineas={porLiquidar} onCerrar={() => setModal('')} onGuardado={async () => { toast('Registrado', 'Lo que no se usó volvió a bodega (kardex).'); await cargar() }} />}
      {modal === 'cerrar' && <ModalCerrar rescate={r} cat={cat} porLiquidar={porLiquidar.length} onCerrar={() => setModal('')} onGuardado={async x => { toast('Rescate cerrado', x.ot_numero && !enOT ? `Se abrió la ${x.ot_numero}.` : enOT ? 'La OT sigue abierta para los trabajos que falten.' : undefined); await cargar() }} />}
    </section>
  )
}

function ModalDespachar({ rescate, cat, onCerrar, onGuardado }: { rescate: R; cat: Catalogos; onCerrar: () => void; onGuardado: (m: string) => Promise<void> }) {
  const msg = useMensaje()
  const [arts, setArts] = useState<SaldoArticulo[] | null>(null)
  const [buscar, setBuscar] = useState('')
  const [art, setArt] = useState<SaldoArticulo | null>(null)
  const [v, setV] = useState({ cantidad: '1', tecnico_id: (rescate.tecnico_ids || [])[0] || '', observacion: '' })
  useEffect(() => { leerSaldos().then(setArts).catch(() => setArts([])) }, [])
  const res = useMemo(() => { const q = norm(buscar); return q ? (arts || []).filter(a => norm(`${a.codigo} ${a.nombre}`).includes(q)).slice(0, 12) : [] }, [buscar, arts])
  async function guardar() {
    if (!art) { msg.mal('Elija el artículo.'); return }
    const c = pNum(v.cantidad); if (!c || c <= 0) { msg.mal('La cantidad debe ser mayor a 0.'); return }
    if (c > art.saldo) { msg.mal(`No hay saldo suficiente: hay ${fN(art.saldo)}.`); return }
    try { const r = await rpc('despachar_rescate', { p: { rescate_id: rescate.id, articulo_id: art.id, cantidad: c, tecnico_id: v.tecnico_id || null, observacion: v.observacion } }) as R; await onGuardado(`${art.nombre} · saldo ${fN(r.saldo)}`); onCerrar() } catch (e) { msg.mal((e as Error).message) }
  }
  return (
    <Modal titulo={`Despachar al rescate ${rescate.numero}`} icono="fa-boxes-stacked" ancho="max-w-2xl" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" onClick={() => void guardar()}>Despachar</button></>}>
      {art ? <div className="flex items-center gap-2 bg-slate-50 border border-slate-200 rounded-xl p-3 text-xs"><b className="flex-1">{art.nombre} <span className="text-slate-400">{art.codigo}</span></b>Saldo <b>{fN(art.saldo)}</b><button type="button" className="btn-gris !py-1" onClick={() => setArt(null)}>Cambiar</button></div> : (
        <Campo etiqueta="Artículo (código o nombre)"><input className="campo-texto" autoFocus placeholder={arts ? 'Escriba…' : 'Cargando…'} value={buscar} onChange={e => setBuscar(e.target.value)} />
          {res.length > 0 && <div className="border border-slate-200 rounded-xl mt-1 max-h-56 overflow-auto divide-y divide-slate-100">{res.map(a => (
            <button key={a.id} type="button" disabled={a.saldo <= 0} className="w-full text-left px-3 py-2 hover:bg-blue-50 flex gap-2 text-xs disabled:opacity-40" onClick={() => setArt(a)}>
              <span className="flex-1"><b>{a.nombre}</b> <span className="text-slate-400">{a.codigo}</span></span><span className={a.saldo <= 0 ? 'text-industrial-red font-bold' : 'font-bold'}>{fN(a.saldo)}{a.saldo <= 0 ? ' · sin saldo' : ''}</span></button>))}</div>}</Campo>)}
      <div className="grid grid-cols-2 gap-3">
        <Campo etiqueta="Cantidad"><input className="campo-texto" inputMode="decimal" value={v.cantidad} onChange={e => setV({ ...v, cantidad: e.target.value })} /></Campo>
        <Campo etiqueta="Técnico que lo lleva"><select className="campo-texto" value={v.tecnico_id} onChange={e => setV({ ...v, tecnico_id: e.target.value })}><option value="">—</option>
          {cat.tecnicos.filter(t => (rescate.tecnico_ids || []).includes(t.id)).map(t => <option key={t.id} value={t.id}>{t.codigo} · {t.nombres}</option>)}</select></Campo>
      </div>
      <Campo etiqueta="Observación"><input className="campo-texto" value={v.observacion} onChange={e => setV({ ...v, observacion: e.target.value })} /></Campo>
      {msg.vista}
    </Modal>
  )
}

function ModalLiquidar({ rescate, lineas, onCerrar, onGuardado }: { rescate: R; lineas: R[]; onCerrar: () => void; onGuardado: () => Promise<void> }) {
  const msg = useMensaje()
  // Por cada repuesto llevado: cuánto se usó y cuánto vuelve a bodega (siempre suman lo llevado)
  const [usado, setUsado] = useState<Record<string, string>>(() => Object.fromEntries(lineas.map(l => [l.id, String(l.cantidad)])))
  const vuelve = (l: R) => Math.max(0, Number(l.cantidad) - (pNum(usado[l.id]) || 0))
  const ponerVuelve = (l: R, x: string) => { const d = pNum(x); setUsado({ ...usado, [l.id]: x === '' ? String(l.cantidad) : String(Math.max(0, Number(l.cantidad) - (d || 0))) }) }
  async function guardar() {
    for (const l of lineas) { const u = pNum(usado[l.id]); if (u == null || u < 0 || u > Number(l.cantidad)) { msg.mal(`${l.articulo}: lo usado debe estar entre 0 y ${fN(l.cantidad)}.`); return } }
    try { await rpc('liquidar_rescate', { p_rescate: rescate.id, p_items: lineas.map(l => ({ id: l.id, usado: String(pNum(usado[l.id]) ?? '') })) }); await onGuardado(); onCerrar() } catch (e) { msg.mal((e as Error).message) }
  }
  const totalVuelve = lineas.reduce((a, l) => a + vuelve(l), 0)
  return (
    <Modal titulo={`Lo usado y lo que vuelve a bodega · ${rescate.numero}`} icono="fa-scale-balanced" ancho="max-w-2xl" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" onClick={() => void guardar()}>Guardar{totalVuelve > 0 ? ' y devolver a bodega' : ''}</button></>}>
      <Aviso tipo="info">Cuando el técnico regresa: por cada repuesto escriba <b>cuánto se usó</b> en la unidad o <b>cuánto devuelve</b> (lo que no se usó). Lo usado queda como costo de la unidad; lo que vuelve <b>entra otra vez al kardex</b> en ese momento.</Aviso>
      <table className="w-full text-xs" data-liquidar><thead className="text-[10px] uppercase text-slate-400"><tr><th className="text-left">Repuesto</th><th className="text-right">Se llevó</th><th className="text-right">Se usó</th><th className="text-right">Vuelve a bodega</th></tr></thead>
        <tbody>{lineas.map(l => <tr key={l.id} className="border-t border-slate-100"><td className="py-1.5">{l.articulo}</td><td className="text-right">{fN(l.cantidad)}</td>
          <td className="text-right"><input aria-label={`Usado ${l.articulo}`} className="campo-texto w-20 text-right !py-1 inline-block" inputMode="decimal" value={usado[l.id]} onChange={e => setUsado({ ...usado, [l.id]: e.target.value })} /></td>
          <td className="text-right"><input aria-label={`Devuelve ${l.articulo}`} className="campo-texto w-20 text-right !py-1 inline-block font-bold" inputMode="decimal" value={String(vuelve(l))} onChange={e => ponerVuelve(l, e.target.value)} /></td></tr>)}</tbody></table>
      {totalVuelve > 0 && <p className="text-xs font-bold text-emerald-700">Vuelven a bodega {fN(totalVuelve)} unidad(es) en total.</p>}
      {msg.vista}
    </Modal>
  )
}

function ModalCerrar({ rescate, cat, porLiquidar, onCerrar, onGuardado }: { rescate: R; cat: Catalogos; porLiquidar: number; onCerrar: () => void; onGuardado: (r: R) => Promise<void> }) {
  const msg = useMensaje()
  const conOT = !!rescate.orden_trabajo_id
  const [v, setV] = useState({ resultado: rescate.estado === 'requiere_taller' ? 'requiere_taller' : 'resuelto_en_ruta', comentario: '', abrir_ot: !conOT && rescate.estado === 'requiere_taller', lectura: '' })
  const [horas, setHoras] = useState<Record<string, string>>({})
  const tecs = cat.tecnicos.filter(t => (rescate.tecnico_ids || []).includes(t.id))
  const veh = cat.vehiculos.find(x => x.id === rescate.vehiculo_id)
  async function guardar() {
    try { const r = await rpc('cerrar_rescate', { p_id: rescate.id, p: { ...v, horas: tecs.map(t => ({ tecnico_id: t.id, horas: horas[t.id] ? String(pNum(horas[t.id])) : null })) } }); await onGuardado(r); onCerrar() } catch (e) { msg.mal((e as Error).message) }
  }
  return (
    <Modal titulo={`Cerrar ${rescate.numero}`} icono="fa-flag-checkered" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" onClick={() => void guardar()}>Cerrar rescate</button></>}>
      <Campo etiqueta="¿Cómo terminó?"><select className="campo-texto" value={v.resultado} onChange={e => setV({ ...v, resultado: e.target.value, abrir_ot: !conOT && e.target.value === 'requiere_taller' })}>
        <option value="resuelto_en_ruta">Resuelto en ruta: la unidad siguió operando</option><option value="requiere_taller">Requiere taller</option></select></Campo>
      {v.resultado === 'requiere_taller' && conOT && <p className="text-xs text-slate-600">La unidad ya tiene su OT ({rescate.ot_numero}): los trabajos del taller siguen en esa OT.</p>}
      {v.resultado === 'requiere_taller' && !conOT && <>
        <label className="flex items-center gap-2 text-xs"><input type="checkbox" checked={v.abrir_ot} onChange={e => setV({ ...v, abrir_ot: e.target.checked })} />Abrir la OT de la unidad con la bitácora como antecedente</label>
        {v.abrir_ot && <Campo etiqueta="Kilometraje (opcional)" ayuda={veh ? `Último: ${fN(veh.lectura_actual, 0)}` : undefined}><input className="campo-texto" inputMode="decimal" value={v.lectura} onChange={e => setV({ ...v, lectura: e.target.value })} /></Campo>}
      </>}
      <Campo etiqueta="Comentario"><input className="campo-texto" value={v.comentario} onChange={e => setV({ ...v, comentario: e.target.value })} /></Campo>
      <p className="etiqueta">Horas reales de cada técnico (no suman a la producción estándar)</p>
      <div className="grid grid-cols-2 gap-2">{tecs.map(t => <label key={t.id} className="text-xs space-y-1"><span>{t.codigo} · {t.nombres}</span><input aria-label={`Horas ${t.codigo}`} className="campo-texto !py-1.5" inputMode="decimal" value={horas[t.id] || ''} onChange={e => setHoras({ ...horas, [t.id]: e.target.value })} /></label>)}</div>
      {porLiquidar > 0 && <Aviso tipo="alerta">Hay {porLiquidar} repuesto(s) sin liquidar: bodega puede hacerlo después del cierre.</Aviso>}
      {msg.vista}
    </Modal>
  )
}
