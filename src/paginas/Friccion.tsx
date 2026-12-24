/* eslint-disable @typescript-eslint/no-explicit-any */
// Taller de fricción: reconstrucción de zapatas, tambores, discos y embragues.
// Orden FR: recibida → en proceso → terminada → entregada (a la OT o a bodega) · o no reparable.
import { useEffect, useMemo, useState } from 'react'
import { Link, Navigate, useNavigate, useParams } from 'react-router-dom'
import { useSesion } from '../lib/sesion'
import { supabase, ok } from '../lib/supabase'
import { rpc } from '../lib/personal'
import { fD, fM, fN, leerSaldos, norm, sumarDias, type SaldoArticulo } from '../lib/inventario'
import { hoyISO } from '../lib/formato'
import { exportarExcel, type Seccion } from '../lib/tableros'
import { Aviso, Campo, Cargando, Modal, Pildora, TituloSeccion, useMensaje, useToast } from '../components/ui'
import { ChipsFiltro, Tarjeta } from '../components/TablaKardex'
import { BarraH } from '../components/Tableros'
import Autocompletar, { opcionesPersonas } from '../components/Autocompletar'

type R = any
export const ESTADOS_FR: Record<string, { n: string; tono: 'alerta' | 'info' | 'ok' | 'mal' | 'neutro' }> = {
  recibido: { n: 'Recibida', tono: 'alerta' }, en_proceso: { n: 'En proceso', tono: 'info' }, terminado: { n: 'Terminada · por entregar', tono: 'ok' },
  entregado: { n: 'Entregada', tono: 'neutro' }, no_reparable: { n: 'No reparable', tono: 'mal' }
}
const PEST = [{ k: 'ordenes', n: 'Piezas', i: 'fa-gears' }, { k: 'indicadores', n: 'Indicadores', i: 'fa-chart-pie' }, { k: 'catalogo', n: 'Trabajos y precios', i: 'fa-list' }]

export function usePermisosFriccion() {
  const { perfil, tiene } = useSesion()
  const jefe = !!perfil && ['maestro', 'gerente', 'supervisor'].includes(perfil.rol)
  const tecnico = !!perfil?.friccion
  return { jefe, tecnico, bodega: tiene('bodega'), opera: jefe || tiene('bodega') || tecnico, entrega: jefe || tiene('bodega'), ve: jefe || tiene('bodega') || tiene('compras') || tecnico, costos: tiene('ver_costos') }
}

export default function Friccion() {
  const { pestana } = useParams()
  const nav = useNavigate()
  const P = usePermisosFriccion()
  if (!P.ve) return <Aviso tipo="alerta">El taller de fricción es para el técnico de fricción, bodega, compras y los jefes.</Aviso>
  const p = pestana || 'ordenes'
  if (!PEST.some(x => x.k === p)) return <Navigate to="/friccion" replace />
  return (
    <section className="space-y-5">
      <TituloSeccion icono="fa-compact-disc" titulo="Taller de fricción" subtitulo="Reconstrucción de zapatas, tambores, discos y embragues. Los insumos salen de bodega; lo reconstruido vuelve a la OT o entra a bodega." />
      <div className="bg-slate-100 p-1.5 rounded-2xl border border-slate-200 flex gap-1 w-fit max-w-full overflow-x-auto">
        {PEST.map(x => <button key={x.k} onClick={() => nav(x.k === 'ordenes' ? '/friccion' : `/friccion/${x.k}`)} className={'py-2 px-3 rounded-xl text-xs font-bold flex items-center gap-1.5 whitespace-nowrap ' + (x.k === p ? 'bg-industrial-navy text-white' : 'text-slate-600 hover:bg-white')}><i className={`fa-solid ${x.i}`} />{x.n}</button>)}
      </div>
      {p === 'ordenes' ? <Ordenes /> : p === 'indicadores' ? <Indicadores /> : <Catalogo />}
    </section>
  )
}

export const leerTrabajosFriccion = async (todos = false) => {
  let q = supabase.from('friccion_trabajos').select('*').order('orden').order('pieza')
  if (!todos) q = q.eq('activo', true)
  return ok(await q) as R[]
}

// ======================================================================= Piezas (órdenes FR)
function Ordenes() {
  const P = usePermisosFriccion()
  const toast = useToast()
  const [lista, setLista] = useState<R[] | null>(null)
  const [f, setF] = useState('abiertas')
  const [q, setQ] = useState('')
  const [nueva, setNueva] = useState(false)
  const [ver, setVer] = useState<R | null>(null)
  const cargar = () => supabase.from('v_friccion_ordenes').select('*').eq('anulado', false).order('fecha_recibido', { ascending: false }).order('numero', { ascending: false }).limit(1000)
    .then(r => { if (r.error) toast('No se pudo leer', r.error.message, 'alerta'); setLista((r.data || []) as R[]) })
  useEffect(() => { void cargar() }, [])
  const filtro = (o: R, k: string) => k === 'todas' ? true : k === 'abiertas' ? ['recibido', 'en_proceso', 'terminado'].includes(o.estado) : o.estado === k
  const t = norm(q)
  const vis = (lista || []).filter(o => filtro(o, f) && (!t || norm(`${o.numero} ${o.pieza} ${o.trabajo} ${o.ot_numero} ${o.vehiculo} ${o.descripcion}`).includes(t)))
  const cuenta = (k: string) => (lista || []).filter(o => filtro(o, k)).reduce((s, o) => s + Number(o.cantidad), 0)
  const sec = (): Seccion[] => [{ titulo: 'Taller de fricción', cab: ['FR', 'Recibida', 'Pieza', 'Trabajo', 'Cantidad', 'Estado', 'OT', 'Unidad', 'Técnico', 'Días', 'Horas reales', 'Destino', ...(P.costos ? ['Costo insumos', 'Valor nueva', 'Ahorro'] : []), 'Detalle'],
    num: [4, 9, 10, ...(P.costos ? [12, 13, 14] : [])],
    filas: vis.map(o => [o.numero, fD(o.fecha_recibido), o.pieza, o.trabajo, o.cantidad, ESTADOS_FR[o.estado]?.n, o.ot_numero || '', o.vehiculo || '', o.tecnico || '', o.dias, o.horas_reales ?? '',
      o.destino === 'bodega' ? `Bodega (${o.articulo_destino_codigo || ''})` : o.destino === 'ot' ? 'OT' : '', ...(P.costos ? [o.costo_insumos ?? '', o.valor_nuevo ?? '', o.ahorro ?? ''] : []), [o.descripcion, o.motivo_no_reparable].filter(Boolean).join(' · ')]) }]
  return (
    <div className="space-y-3">
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-2">
        <Tarjeta k="Recibidas (piezas)" v={cuenta('recibido')} tono="alerta" />
        <Tarjeta k="En proceso" v={cuenta('en_proceso')} />
        <Tarjeta k="Terminadas por entregar" v={cuenta('terminado')} tono={cuenta('terminado') ? 'ok' : undefined} />
        <Tarjeta k="Más antigua abierta" v={(() => { const a = (lista || []).filter(o => ['recibido', 'en_proceso'].includes(o.estado)); return a.length ? `${Math.max(...a.map(o => o.dias))} días` : '—' })()} />
      </div>
      <div className="flex flex-wrap items-center gap-2">
        <ChipsFiltro opciones={[['abiertas', 'Abiertas'], ['recibido', 'Recibidas'], ['en_proceso', 'En proceso'], ['terminado', 'Por entregar'], ['entregado', 'Entregadas'], ['no_reparable', 'No reparables'], ['todas', 'Todas']]} valor={f} onChange={setF} />
        <input className="campo-texto w-auto !py-1.5" placeholder="Buscar FR, pieza, OT, unidad…" value={q} onChange={e => setQ(e.target.value)} />
        <span className="flex-1" />
        <button type="button" className="btn-gris" disabled={!lista} onClick={() => exportarExcel('taller_friccion', 'TALLER DE FRICCIÓN', fD(hoyISO()), [['Piezas', vis.reduce((s, o) => s + Number(o.cantidad), 0)]], sec())}><i className="fa-solid fa-file-excel" />Excel</button>
        {P.opera && <button type="button" className="btn-rojo" onClick={() => setNueva(true)}><i className="fa-solid fa-plus" />Recibir pieza</button>}
      </div>
      {!lista ? <Cargando /> : <div className="space-y-2" data-friccion>
        {vis.map(o => <button key={o.id} type="button" data-fr={o.numero} onClick={() => setVer(o)} className="tarjeta w-full text-left p-3 flex flex-wrap items-center gap-x-3 gap-y-1 text-xs hover:shadow-md transition">
          <span className="font-mono font-bold text-industrial-navy">{o.numero}</span><Pildora tipo={ESTADOS_FR[o.estado].tono}>{ESTADOS_FR[o.estado].n}</Pildora>
          <b className="text-slate-800">{o.cantidad} × {o.pieza}</b><span className="text-slate-500">{o.trabajo}</span>
          {o.ot_numero ? <span className="text-slate-600"><i className="fa-solid fa-clipboard-list mr-1" />{o.ot_numero} · {o.vehiculo}</span> : <span className="text-slate-400">para stock</span>}
          <span className="flex-1 truncate text-slate-500">{o.descripcion}</span>
          {o.tecnico && <span className="text-slate-500"><i className="fa-solid fa-user-gear mr-1" />{o.tecnico}</span>}
          <span className={o.dias > 3 && ['recibido', 'en_proceso'].includes(o.estado) ? 'text-industrial-red font-bold' : 'text-slate-400'}>{o.dias} d</span>
        </button>)}
        {!vis.length && <p className="text-xs text-slate-400 font-semibold">No hay piezas con ese filtro.</p>}
      </div>}
      {nueva && <ModalPieza onCerrar={() => setNueva(false)} onGuardado={() => { setNueva(false); toast('Pieza recibida'); void cargar() }} />}
      {ver && <DetalleFR id={ver.id} onCerrar={() => setVer(null)} onCambio={() => void cargar()} />}
    </div>
  )
}

export function ModalPieza({ ot, inicial, onCerrar, onGuardado }: { ot?: { id: string; numero: string }; inicial?: R; onCerrar: () => void; onGuardado: () => void }) {
  const msg = useMensaje()
  const [trab, setTrab] = useState<R[]>([])
  const [tecs, setTecs] = useState<R[]>([])
  const [v, setV] = useState({ trabajo_id: inicial?.trabajo_id || '', cantidad: String(inicial?.cantidad || 1), descripcion: inicial?.descripcion || '', ot: inicial?.ot_numero || '', tecnico_id: inicial?.tecnico_id || '', observacion: inicial?.observacion || '' })
  const [ocupado, setOcupado] = useState(false)
  useEffect(() => {
    leerTrabajosFriccion().then(setTrab).catch(() => setTrab([]))
    supabase.from('tecnicos').select('id, codigo, nombres, especialidad').eq('activo', true).eq('especialidad', 'friccion').order('codigo').then(r => setTecs((r.data || []) as R[]))
  }, [])
  async function guardar() {
    msg.limpiar()
    if (!v.trabajo_id) { msg.mal('Elija la pieza y el trabajo.'); return }
    setOcupado(true)
    try {
      let otId = ot?.id || null
      if (!ot && v.ot.trim()) {
        const r = await supabase.from('ordenes_trabajo').select('id').ilike('numero', `%${v.ot.trim()}`).eq('anulado', false).limit(2)
        if (!r.data?.length) throw new Error(`No hay una OT con el número “${v.ot}”.`)
        if (r.data.length > 1) throw new Error('Escriba el número completo de la OT (ej. OT-2026-00012).')
        otId = r.data[0].id
      }
      await rpc('guardar_orden_friccion', { p: { id: inicial?.id || null, trabajo_id: v.trabajo_id, cantidad: v.cantidad, descripcion: v.descripcion, orden_trabajo_id: otId, tecnico_id: v.tecnico_id || null, observacion: v.observacion } })
      onGuardado()
    } catch (e) { msg.mal((e as Error).message) } finally { setOcupado(false) }
  }
  return (
    <Modal titulo={inicial ? `Editar ${inicial.numero}` : ot ? `Mandar pieza de la ${ot.numero} a fricción` : 'Recibir pieza en el taller de fricción'} icono="fa-compact-disc" ancho="max-w-lg" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" disabled={ocupado} onClick={() => void guardar()}>{inicial ? 'Guardar' : 'Registrar'}</button></>}>
      <Campo etiqueta="Pieza y trabajo"><select className="campo-texto" aria-label="Pieza y trabajo" value={v.trabajo_id} onChange={e => setV({ ...v, trabajo_id: e.target.value })}><option value="">— elija —</option>
        {trab.map(t => <option key={t.id} value={t.id}>{t.pieza} · {t.nombre}</option>)}</select></Campo>
      <div className="grid grid-cols-3 gap-3">
        <Campo etiqueta="Cantidad"><input className="campo-texto" aria-label="Cantidad" inputMode="numeric" value={v.cantidad} onChange={e => setV({ ...v, cantidad: e.target.value.replace(/\D/g, '') })} /></Campo>
        {!ot && <Campo etiqueta="OT (si viene de una)"><input className="campo-texto" aria-label="OT" placeholder="Vacío = para stock" value={v.ot} onChange={e => setV({ ...v, ot: e.target.value })} /></Campo>}
        <Campo etiqueta="Técnico"><Autocompletar etiqueta="Técnico" vacio="El de fricción" placeholder="Vacío = el de fricción" valor={v.tecnico_id} onChange={x => setV({ ...v, tecnico_id: x })} opciones={opcionesPersonas(tecs)} /></Campo>
      </div>
      <Campo etiqueta="Detalle"><input className="campo-texto" aria-label="Detalle" placeholder="Ej. zapatas traseras, medida, estado en que llega" value={v.descripcion} onChange={e => setV({ ...v, descripcion: e.target.value })} /></Campo>
      {!tecs.length && <p className="text-[11px] text-amber-700">No hay técnico con especialidad “Fricción”: póngala en Maestros → Técnicos.</p>}
      {msg.vista}
    </Modal>
  )
}

function DetalleFR({ id, onCerrar, onCambio }: { id: string; onCerrar: () => void; onCambio: () => void }) {
  const P = usePermisosFriccion()
  const msg = useMensaje()
  const toast = useToast()
  const [o, setO] = useState<R | null>(null)
  const [ins, setIns] = useState<R[]>([])
  const [arts, setArts] = useState<SaldoArticulo[]>([])
  const [ni, setNi] = useState({ art: '', cantidad: '' })
  const [modo, setModo] = useState<'' | 'terminar' | 'no_reparable' | 'entregar' | 'editar'>('')
  const [x, setX] = useState({ horas: '', motivo: '', destino: '', art: '' })
  const etiqueta = (a: SaldoArticulo) => `${a.codigo || ''} · ${a.nombre}`
  const porEtiqueta = useMemo(() => new Map(arts.map(a => [etiqueta(a), a])), [arts])
  const cargar = async () => {
    const [a, b] = await Promise.all([supabase.from('v_friccion_ordenes').select('*').eq('id', id).single(), supabase.from('v_friccion_insumos').select('*').eq('orden_id', id).eq('anulado', false).order('creado_en')])
    setO(a.data as R); setIns((b.data || []) as R[])
  }
  useEffect(() => { void cargar(); if (P.bodega || P.entrega) leerSaldos().then(s => setArts(s.filter(z => !z.anulado))).catch(() => undefined) }, [id])
  const hacer = async (accion: string, p: R = {}) => {
    msg.limpiar()
    try { await rpc('avanzar_friccion', { p_id: id, p_accion: accion, p }); setModo(''); await cargar(); onCambio(); toast('Listo') } catch (e) { msg.mal((e as Error).message) }
  }
  async function insumo() {
    msg.limpiar(); const a = porEtiqueta.get(ni.art)
    if (!a) { msg.mal('Elija el insumo del kardex de la lista.'); return }
    try { await rpc('registrar_insumo_friccion', { p: { orden_id: id, articulo_id: a.id, cantidad: ni.cantidad.replace(',', '.') } }); setNi({ art: '', cantidad: '' }); await cargar(); onCambio() } catch (e) { msg.mal((e as Error).message) }
  }
  async function quitar(i: R) {
    const m = window.prompt(`¿Por qué se anula ${i.codigo}? (vuelve al kardex)`); if (!m) return
    try { await rpc('anular_insumo_friccion', { p_id: i.id, p_motivo: m }); await cargar(); onCambio() } catch (e) { msg.mal((e as Error).message) }
  }
  async function anular() {
    const m = window.prompt('¿Por qué se anula esta orden? (los insumos vuelven al kardex)'); if (!m) return
    try { await rpc('anular_orden_friccion', { p_id: id, p_motivo: m }); onCambio(); onCerrar() } catch (e) { msg.mal((e as Error).message) }
  }
  if (!o) return <Modal titulo="Orden de fricción" onCerrar={onCerrar}><Cargando /></Modal>
  if (modo === 'editar') return <ModalPieza inicial={o} onCerrar={() => setModo('')} onGuardado={() => { setModo(''); void cargar(); onCambio() }} />
  const abierta = ['recibido', 'en_proceso'].includes(o.estado)
  const dato = (k: string, v: unknown) => <div><p className="text-[10px] uppercase text-slate-400 font-bold">{k}</p><p className="font-bold text-sm">{v == null || v === '' ? '—' : String(v)}</p></div>
  return (
    <Modal titulo={`${o.numero} · ${o.cantidad} × ${o.pieza}`} icono="fa-compact-disc" ancho="max-w-3xl" onCerrar={onCerrar}
      pie={<>{P.entrega && o.estado !== 'entregado' && <button type="button" className="btn-gris mr-auto" onClick={() => void anular()}>Anular orden</button>}<button type="button" className="btn-gris" onClick={onCerrar}>Cerrar</button></>}>
      <div className="flex flex-wrap items-center gap-2"><Pildora tipo={ESTADOS_FR[o.estado].tono}>{ESTADOS_FR[o.estado].n}</Pildora><span className="text-xs text-slate-500">{o.trabajo}</span>
        {o.ot_numero && <Link to={`/ot/${o.orden_trabajo_id}`} className="text-xs text-industrial-blue font-bold">{o.ot_numero} · {o.vehiculo}</Link>}</div>
      <div className="grid grid-cols-2 md:grid-cols-4 gap-3">
        {dato('Recibida', fD(o.fecha_recibido))}{dato('Técnico', o.tecnico)}{dato('Días', o.dias)}{dato('Horas estándar', o.horas_estandar != null ? fN(o.horas_estandar * o.cantidad, 2) : '')}
        {dato('Horas reales', o.horas_reales != null ? fN(o.horas_reales, 2) : '')}{dato('Destino', o.destino === 'bodega' ? `Bodega · ${o.articulo_destino_codigo}` : o.destino === 'ot' ? 'OT' : '')}
        {P.costos && <>{dato('Costo insumos', fM(o.costo_insumos))}{dato('Ahorro vs. nueva', o.ahorro != null ? fM(o.ahorro) : o.valor_nuevo != null ? `nueva ${fM(o.valor_nuevo)}` : 'sin precio de nueva')}</>}
      </div>
      {o.descripcion && <p className="text-xs"><b>Detalle:</b> {o.descripcion}</p>}
      {o.motivo_no_reparable && <Aviso tipo="mal">No reparable: {o.motivo_no_reparable}</Aviso>}

      <div className="space-y-1">
        <p className="etiqueta">Insumos de bodega</p>
        {ins.map(i => <div key={i.id} className="flex items-center gap-2 text-xs border-t border-slate-100 pt-1" data-insumo={i.codigo}><b className="font-mono">{i.codigo}</b><span className="flex-1">{i.nombre}</span><b>{fN(i.cantidad, 2)}</b>
          {P.costos && <span className="w-20 text-right">{fM(i.costo)}</span>}{P.bodega && abierta && <button type="button" className="text-slate-400 hover:text-industrial-red" title="Anular" onClick={() => void quitar(i)}><i className="fa-solid fa-xmark" /></button>}</div>)}
        {!ins.length && <p className="text-xs text-slate-400">Sin insumos.</p>}
        {P.bodega && abierta && <div className="flex gap-2 pt-1"><datalist id="dl-art-fr">{arts.map(a => <option key={a.id} value={etiqueta(a)} />)}</datalist>
          <input className="campo-texto flex-1" aria-label="Insumo" list="dl-art-fr" placeholder="Insumo del kardex (banda, remaches…)" value={ni.art} onChange={e => setNi({ ...ni, art: e.target.value })} />
          <input className="campo-texto w-24 text-right" aria-label="Cantidad insumo" inputMode="decimal" placeholder="Cant." value={ni.cantidad} onChange={e => setNi({ ...ni, cantidad: e.target.value })} />
          <button type="button" className="btn-gris" onClick={() => void insumo()}>Despachar</button></div>}
        {!P.bodega && abierta && <p className="text-[11px] text-slate-500">Los insumos los despacha bodega principal (salen del kardex).</p>}
      </div>

      {modo === 'terminar' && <div className="tarjeta p-3 flex flex-wrap items-end gap-2"><Campo etiqueta="Horas que tomó (opcional)"><input className="campo-texto w-32" aria-label="Horas reales" inputMode="decimal" value={x.horas} onChange={e => setX({ ...x, horas: e.target.value })} /></Campo>
        <button type="button" className="btn-rojo" onClick={() => void hacer('terminar', { horas_reales: x.horas.replace(',', '.') })}>Confirmar terminada</button></div>}
      {modo === 'no_reparable' && <div className="tarjeta p-3 flex flex-wrap items-end gap-2"><Campo etiqueta="¿Por qué no se puede reparar?"><input className="campo-texto w-72" aria-label="Motivo" value={x.motivo} onChange={e => setX({ ...x, motivo: e.target.value })} placeholder="Ej. tambor fuera de medida, fisura" /></Campo>
        <button type="button" className="btn-rojo" onClick={() => void hacer('no_reparable', { motivo: x.motivo })}>Confirmar</button></div>}
      {modo === 'entregar' && <div className="tarjeta p-3 space-y-2">
        <div className="flex gap-3 text-xs">{o.orden_trabajo_id && <label className="flex items-center gap-1"><input type="radio" name="dest" checked={x.destino === 'ot'} onChange={() => setX({ ...x, destino: 'ot' })} />A la {o.ot_numero}</label>}
          <label className="flex items-center gap-1"><input type="radio" name="dest" checked={x.destino === 'bodega'} onChange={() => setX({ ...x, destino: 'bodega' })} />A bodega (entra al kardex)</label></div>
        {x.destino === 'bodega' && <><datalist id="dl-art-fr2">{arts.map(a => <option key={a.id} value={etiqueta(a)} />)}</datalist>
          <input className="campo-texto" aria-label="Artículo destino" list="dl-art-fr2" placeholder="Artículo de la pieza reconstruida (vacío = el del catálogo)" value={x.art} onChange={e => setX({ ...x, art: e.target.value })} /></>}
        <button type="button" className="btn-rojo" disabled={!x.destino} onClick={() => void hacer('entregar', { destino: x.destino, articulo_id: x.art ? porEtiqueta.get(x.art)?.id || null : null })}>Confirmar entrega</button></div>}

      <div className="flex flex-wrap gap-2">
        {P.opera && o.estado === 'recibido' && <button type="button" className="btn-gris" onClick={() => void hacer('iniciar')}><i className="fa-solid fa-play" />Iniciar</button>}
        {P.opera && abierta && <button type="button" className="btn-rojo" onClick={() => setModo('terminar')}><i className="fa-solid fa-check" />Terminada</button>}
        {P.opera && abierta && <button type="button" className="btn-gris" onClick={() => setModo('no_reparable')}><i className="fa-solid fa-ban" />No se puede reparar</button>}
        {P.entrega && o.estado === 'terminado' && <button type="button" className="btn-rojo" onClick={() => { setX({ ...x, destino: o.orden_trabajo_id ? 'ot' : 'bodega' }); setModo('entregar') }}><i className="fa-solid fa-hand-holding" />Entregar</button>}
        {P.opera && abierta && <button type="button" className="btn-gris" onClick={() => setModo('editar')}><i className="fa-solid fa-pen" />Editar</button>}
        {P.jefe && ['terminado', 'no_reparable'].includes(o.estado) && <button type="button" className="btn-gris" onClick={() => void hacer('reabrir')}>Reabrir</button>}
      </div>
      {msg.vista}
    </Modal>
  )
}

// ======================================================================= Indicadores
function Indicadores() {
  const P = usePermisosFriccion()
  const [desde, setDesde] = useState(() => sumarDias(hoyISO(), -90))
  const [hasta, setHasta] = useState(hoyISO())
  const [d, setD] = useState<R | null>(null)
  const [error, setError] = useState('')
  useEffect(() => { setD(null); rpc('tablero_friccion', { p_desde: desde, p_hasta: hasta }).then(setD).catch(e => setError((e as Error).message)) }, [desde, hasta])
  if (error) return <Aviso tipo="mal">{error}</Aviso>
  const max = (l: R[], k: string) => Math.max(1, ...l.map(x => Number(x[k]) || 0))
  return (
    <div className="space-y-4" data-indicadores-friccion>
      <div className="flex flex-wrap items-center gap-2 text-xs"><span>Del</span><input type="date" className="campo-texto w-auto !py-1" value={desde} onChange={e => setDesde(e.target.value)} /><span>al</span><input type="date" className="campo-texto w-auto !py-1" value={hasta} onChange={e => setHasta(e.target.value)} /></div>
      {!d ? <Cargando /> : <>
        <div className="grid grid-cols-2 lg:grid-cols-5 gap-2">
          <Tarjeta k="Piezas recibidas" v={d.recibidas} />
          <Tarjeta k="Piezas reconstruidas" v={d.terminadas} tono="ok" />
          <Tarjeta k="No reparables" v={d.no_reparables} tono={d.no_reparables ? 'mal' : undefined} s={Number(d.terminadas) + Number(d.no_reparables) ? `${fN(Number(d.no_reparables) / (Number(d.terminadas) + Number(d.no_reparables)) * 100, 0)} %` : ''} />
          <Tarjeta k="Días promedio por pieza" v={d.dias_promedio == null ? '—' : fN(d.dias_promedio, 1)} s="de recibida a terminada" />
          <Tarjeta k="Pendientes hoy" v={`${d.pendientes} + ${d.por_entregar}`} s="en taller + por entregar" />
        </div>
        <div className="grid grid-cols-2 lg:grid-cols-4 gap-2">
          <Tarjeta k="Horas estándar producidas" v={fN(d.horas_estandar, 1)} s={d.horas_reales != null ? `reales anotadas: ${fN(d.horas_reales, 1)}` : ''} />
          {P.costos && <><Tarjeta k="Costo en insumos" v={fM(d.costo_insumos)} />
            <Tarjeta k="Valor de las piezas nuevas" v={fM(d.valor_nuevo)} s={d.sin_precio ? `${d.sin_precio} trabajo(s) sin precio de nueva` : ''} />
            <Tarjeta k="Ahorro por reconstruir" v={fM(d.ahorro)} tono="ok" s="precio de nueva − insumos" /></>}
        </div>
        <div className="grid md:grid-cols-3 gap-4">
          <div className="tarjeta p-4 space-y-1.5"><p className="etiqueta">Por pieza</p>{d.por_pieza.map((x: R) => <BarraH key={x.pieza + x.trabajo} k={`${x.pieza} · ${x.trabajo}`} v={Number(x.piezas)} max={max(d.por_pieza, 'piezas')} texto={`${x.piezas} · ${fN(x.dias, 1)} d${P.costos && x.ahorro != null ? ` · ahorro ${fM(x.ahorro)}` : ''}`} />)}{!d.por_pieza.length && <p className="text-xs text-slate-400">Sin piezas terminadas.</p>}</div>
          <div className="tarjeta p-4 space-y-1.5"><p className="etiqueta">Por mes</p>{d.por_mes.map((x: R) => <BarraH key={x.mes} k={x.mes} v={Number(x.piezas)} max={max(d.por_mes, 'piezas')} texto={`${x.piezas} piezas`} />)}</div>
          <div className="tarjeta p-4 space-y-1.5"><p className="etiqueta">No reparables · motivos</p>{d.no_reparables_motivos.map((x: R, i: number) => <BarraH key={i} k={x.motivo} v={Number(x.piezas)} max={max(d.no_reparables_motivos, 'piezas')} texto={String(x.piezas)} />)}{!d.no_reparables_motivos.length && <p className="text-xs text-slate-400">Ninguna.</p>}</div>
        </div>
        <p className="text-[11px] text-slate-500">El técnico de fricción tiene sueldo fijo: estas horas estándar son para medir su producción, no para pagar pisos. El ahorro usa el “precio de nueva” de cada trabajo (pestaña Trabajos y precios).</p>
      </>}
    </div>
  )
}

// ======================================================================= Catálogo
function Catalogo() {
  const P = usePermisosFriccion()
  const toast = useToast()
  const [l, setL] = useState<R[] | null>(null)
  const [arts, setArts] = useState<SaldoArticulo[]>([])
  const [ed, setEd] = useState<R | null>(null)
  const cargar = () => leerTrabajosFriccion(true).then(setL).catch(e => toast('No se pudo leer', (e as Error).message, 'alerta'))
  useEffect(() => { void cargar(); leerSaldos().then(s => setArts(s.filter(z => !z.anulado))).catch(() => undefined) }, [])
  const etiqueta = (a: { codigo: string | null; nombre: string }) => `${a.codigo || ''} · ${a.nombre}`
  async function guardar() {
    const a = ed.art ? arts.find(z => etiqueta(z) === ed.art) : null
    if (ed.art && !a) { toast('Artículo no encontrado', 'Elíjalo de la lista.', 'alerta'); return }
    const fila = { pieza: ed.pieza, nombre: ed.nombre, horas_estandar: ed.horas_estandar === '' ? null : Number(String(ed.horas_estandar).replace(',', '.')), precio_nuevo: ed.precio_nuevo === '' ? null : Number(String(ed.precio_nuevo).replace(',', '.')),
      articulo_reconstruido_id: a?.id || null, orden: Number(ed.orden) || 0, activo: ed.activo }
    try { ok(ed.id ? await supabase.from('friccion_trabajos').update(fila).eq('id', ed.id) : await supabase.from('friccion_trabajos').insert(fila)); setEd(null); toast('Guardado'); void cargar() }
    catch (e) { toast('No se pudo', (e as Error).message, 'alerta') }
  }
  if (!l) return <Cargando />
  const artDe = (id: string | null) => arts.find(a => a.id === id)
  return (
    <div className="space-y-3">
      <p className="text-xs text-slate-500"><b>Precio de nueva</b>: cuánto cuesta comprar la pieza nueva; con él se calcula el ahorro. <b>Artículo del kardex</b>: dónde entra la pieza reconstruida cuando se entrega a bodega.</p>
      {P.jefe && <button type="button" className="btn-rojo" onClick={() => setEd({ pieza: '', nombre: '', horas_estandar: '', precio_nuevo: '', art: '', orden: l.length + 1, activo: true })}><i className="fa-solid fa-plus" />Nuevo trabajo</button>}
      <div className="tarjeta overflow-x-auto"><table className="w-full text-xs" data-catalogo-friccion>
        <thead className="bg-slate-50 text-[10px] uppercase text-slate-500"><tr><th className="p-2 text-left">Pieza</th><th className="p-2 text-left">Trabajo</th><th className="p-2 text-right">Horas estándar</th><th className="p-2 text-right">Precio de nueva</th><th className="p-2 text-left">Entra a bodega como</th><th className="p-2" /><th className="p-2" /></tr></thead>
        <tbody className="divide-y divide-slate-100">{l.map(t => <tr key={t.id} className={t.activo ? '' : 'opacity-50'} data-trabajo={`${t.pieza} · ${t.nombre}`}><td className="p-2 font-bold">{t.pieza}</td><td className="p-2">{t.nombre}</td>
          <td className="p-2 text-right">{t.horas_estandar != null ? fN(t.horas_estandar, 2) : '—'}</td><td className="p-2 text-right">{t.precio_nuevo != null ? fM(t.precio_nuevo) : '—'}</td>
          <td className="p-2">{artDe(t.articulo_reconstruido_id) ? etiqueta(artDe(t.articulo_reconstruido_id)!) : <span className="text-slate-400">—</span>}</td><td className="p-2">{!t.activo && <Pildora tipo="neutro">Inactivo</Pildora>}</td>
          <td className="p-2 text-right">{P.jefe && <button type="button" className="text-industrial-blue font-bold" onClick={() => setEd({ ...t, horas_estandar: t.horas_estandar ?? '', precio_nuevo: t.precio_nuevo ?? '', art: artDe(t.articulo_reconstruido_id) ? etiqueta(artDe(t.articulo_reconstruido_id)!) : '' })}>Editar</button>}</td></tr>)}</tbody></table></div>
      {ed && <Modal titulo={ed.id ? 'Editar trabajo de fricción' : 'Nuevo trabajo de fricción'} icono="fa-compact-disc" onCerrar={() => setEd(null)}
        pie={<><button type="button" className="btn-gris" onClick={() => setEd(null)}>Cancelar</button><button type="button" className="btn-rojo" onClick={() => void guardar()}>Guardar</button></>}>
        <Campo etiqueta="Pieza"><input className="campo-texto" aria-label="Pieza" value={ed.pieza} onChange={e => setEd({ ...ed, pieza: e.target.value })} placeholder="Ej. ZAPATA DE FRENO" /></Campo>
        <Campo etiqueta="Trabajo"><input className="campo-texto" aria-label="Trabajo" value={ed.nombre} onChange={e => setEd({ ...ed, nombre: e.target.value })} placeholder="Ej. REMACHADO DE BANDA" /></Campo>
        <div className="grid grid-cols-2 gap-3"><Campo etiqueta="Horas estándar por pieza"><input className="campo-texto" aria-label="Horas estándar" inputMode="decimal" value={ed.horas_estandar} onChange={e => setEd({ ...ed, horas_estandar: e.target.value })} /></Campo>
          <Campo etiqueta="Precio de la pieza nueva ($)"><input className="campo-texto" aria-label="Precio de nueva" inputMode="decimal" value={ed.precio_nuevo} onChange={e => setEd({ ...ed, precio_nuevo: e.target.value })} /></Campo></div>
        <datalist id="dl-art-ft">{arts.map(a => <option key={a.id} value={etiqueta(a)} />)}</datalist>
        <Campo etiqueta="Artículo del kardex de la pieza reconstruida"><input className="campo-texto" aria-label="Artículo reconstruido" list="dl-art-ft" value={ed.art} onChange={e => setEd({ ...ed, art: e.target.value })} /></Campo>
        <label className="flex items-center gap-2 text-xs"><input type="checkbox" checked={ed.activo} onChange={e => setEd({ ...ed, activo: e.target.checked })} />Activo</label>
      </Modal>}
    </div>
  )
}

// ======================================================================= En la OT
export function FriccionEnOT({ ot, puedeMandar }: { ot: { id: string; numero: string }; puedeMandar: boolean }) {
  const [l, setL] = useState<R[] | null>(null)
  const [nueva, setNueva] = useState(false)
  const cargar = () => supabase.from('v_friccion_ordenes').select('*').eq('orden_trabajo_id', ot.id).eq('anulado', false).order('numero').then(r => setL((r.data || []) as R[]))
  useEffect(() => { void cargar() }, [ot.id])
  return (
    <div className="space-y-2" data-friccion-ot>
      {!l ? <Cargando /> : l.map(o => <div key={o.id} className="flex flex-wrap items-center gap-2 text-xs border-t border-slate-100 pt-1"><b className="font-mono">{o.numero}</b><Pildora tipo={ESTADOS_FR[o.estado].tono}>{ESTADOS_FR[o.estado].n}</Pildora>
        <span>{o.cantidad} × {o.pieza} · {o.trabajo}</span><span className="text-slate-500 flex-1">{o.descripcion}</span>{o.costo_insumos != null && <b>{fM(o.costo_insumos)}</b>}</div>)}
      {l && !l.length && <p className="text-xs text-slate-400">No se ha mandado ninguna pieza al taller de fricción.</p>}
      {puedeMandar && <button type="button" className="btn-gris !py-1 text-[11px]" onClick={() => setNueva(true)}><i className="fa-solid fa-compact-disc" />Mandar pieza a fricción</button>}
      {nueva && <ModalPieza ot={ot} onCerrar={() => setNueva(false)} onGuardado={() => { setNueva(false); void cargar() }} />}
    </div>
  )
}
