/* eslint-disable @typescript-eslint/no-explicit-any */
// Módulo de compras: lista de solicitudes, nueva solicitud e indicadores.
import { useEffect, useMemo, useState } from 'react'
import { Link, Navigate, useNavigate, useParams } from 'react-router-dom'
import { useSesion } from '../lib/sesion'
import { cargarCatalogos } from '../lib/catalogos'
import { fecha, nombreTaller } from '../lib/formato'
import { fM, fN, leerSaldos, type SaldoArticulo } from '../lib/inventario'
import { PRIORIDADES, useUnidadesMedida, TIPOS_COMPRA, medidaCompra, accion, estadoCompra, leerCompras, nombreTipoCompra, type Compra } from '../lib/compras'
import { exportarExcel, exportarPDF, leer, type Kpi, type Seccion } from '../lib/tableros'
import { Aviso, Campo, Cargando, Modal, Pildora, TituloSeccion, useMensaje, useToast } from '../components/ui'
import { supabase } from '../lib/supabase'
import { useFiltroUrl } from '../lib/navegacion'
import CajaChica from './CajaChica'
import AnalisisCompras from './AnalisisCompras'
import PlanCompra from './PlanCompra'
import SelectorProveedor from '../components/SelectorProveedor'
import { ChipsFiltro, Tarjeta } from '../components/TablaKardex'
import { BarraH, BotonesExportar, usePeriodo } from '../components/Tableros'

type R = any
const PESTANAS = [{ k: 'solicitudes', n: 'Solicitudes', icono: 'fa-cart-shopping' }, { k: 'analisis', n: 'Análisis: cuánto comprar', icono: 'fa-chart-line' }, { k: 'plan', n: 'Plan de compra del mes', icono: 'fa-calendar-check' }, { k: 'proformas', n: 'Proformas de proveedores', icono: 'fa-file-invoice' },
  { k: 'por_facturar', n: 'Pendiente por facturar', icono: 'fa-file-invoice-dollar' }, { k: 'caja', n: 'Caja chica', icono: 'fa-cash-register' }, { k: 'indicadores', n: 'Indicadores', icono: 'fa-chart-pie' }]
const FILTROS: [string, string][] = [['abiertas', 'Abiertas'], ['por_aprobar', 'Por aprobar'], ['cotizar', 'Por cotizar'], ['recibir', 'Por recibir'], ['facturar', 'Falta factura'], ['cerradas', 'Cerradas'], ['todas', 'Todas']]
const filtrar = (c: Compra, f: string) => f === 'todas' ? true : f === 'cerradas' ? ['recibido', 'facturado'].includes(c.estado)
  : f === 'por_aprobar' ? c.estado === 'por_aprobar' : f === 'cotizar' ? ['solicitado', 'cotizando'].includes(c.estado) : f === 'facturar' ? c.estado === 'recibido'
  : f === 'recibir' ? ['aprobado', 'ordenado', 'recibido_parcial'].includes(c.estado) : !['recibido', 'facturado'].includes(c.estado)

export function usePermisosCompra() {
  const { perfil, tiene } = useSesion()
  const jefe = !!perfil && ['maestro', 'gerente', 'supervisor'].includes(perfil.rol)
  const bodegaSoldadura = tiene('bodega_soldadura')
  // 101: el bodeguero de soldadura solo pide y recibe para su bodega (no ve bodega matriz)
  const soloSoldadura = bodegaSoldadura && !tiene('compras') && !tiene('bodega') && !tiene('operar_ot') && !jefe
  return { compras: tiene('compras'), jefe, maestro: perfil?.rol === 'maestro', facturacion: perfil?.rol === 'maestro' || tiene('compras'), bodega: tiene('bodega'), bodegaSoldadura, soloSoldadura,
    pide: tiene('compras') || tiene('operar_ot') || tiene('bodega') || bodegaSoldadura, precios: tiene('compras') || jefe || tiene('ver_costos') }
}

export default function Compras() {
  const { pestana } = useParams()
  const nav = useNavigate()
  const P = usePermisosCompra()
  if (!P.compras && !P.jefe && !P.bodega && !P.bodegaSoldadura) return <Aviso tipo="alerta">Compras es para la persona de compras, los jefes y bodega.</Aviso>
  const actual = PESTANAS.find(p => p.k === (pestana || 'solicitudes'))
  if (!actual || (actual.k === 'indicadores' && !P.compras && !P.jefe) || (P.soloSoldadura && actual.k !== 'solicitudes') || (!['solicitudes', 'indicadores', 'analisis', 'plan'].includes(actual.k) && !P.facturacion)) return <Navigate to="/compras" replace />
  return (
    <section className="space-y-5">
      <TituloSeccion icono="fa-cart-shopping" titulo="Compras" subtitulo={`Solicitud → cotizaciones → aprobación (hasta $500 compras; más, el maestro) → OC de Alpwin → recepción (entra sola al kardex) → factura.`} />
      {(P.compras || P.jefe || P.bodega) && !P.soloSoldadura && <div className="bg-slate-100 p-1.5 rounded-2xl border border-slate-200 flex flex-nowrap sm:flex-wrap gap-1 w-fit max-w-full overflow-x-auto custom-scrollbar">
        {PESTANAS.filter(p => P.facturacion || ['solicitudes', 'analisis', 'plan'].includes(p.k) || (p.k === 'indicadores' && (P.compras || P.jefe))).map(p => <button key={p.k} onClick={() => nav(p.k === 'solicitudes' ? '/compras' : `/compras/${p.k}`)} className={'py-2 px-3 rounded-xl text-xs font-bold flex items-center gap-1.5 ' + (p.k === actual.k ? 'bg-industrial-navy text-white shadow-md' : 'text-slate-600 hover:bg-white')}><i className={`fa-solid ${p.icono}`} />{p.n}</button>)}
      </div>}
      {actual.k === 'solicitudes' ? <Lista /> : actual.k === 'analisis' ? <AnalisisCompras /> : actual.k === 'plan' ? <PlanCompra /> : actual.k === 'proformas' ? <Proformas /> : actual.k === 'por_facturar' ? <PorFacturar /> : actual.k === 'caja' ? <CajaChica /> : <Indicadores />}
    </section>
  )
}

// ======================================================================= Lista
function Lista() {
  const P = usePermisosCompra()
  const { perfil } = useSesion()
  const toast = useToast()
  const nav = useNavigate()
  const [lista, setLista] = useState<Compra[] | null>(null)
  const [f, setF] = useFiltroUrl('ver', P.maestro ? 'por_aprobar' : (P.bodega || P.soloSoldadura) && !P.compras ? 'recibir' : 'abiertas')
  const [q, setQ] = useFiltroUrl('buscar', '')
  // ?nueva=soldadura (desde la bodega de soldadura) abre la solicitud una vez, para esa bodega
  const [nuevaUrl, setNuevaUrl] = useFiltroUrl('nueva', '')
  const [destinoNueva] = useState(nuevaUrl === 'soldadura' ? 'soldadura' as const : undefined)
  const [nueva, setNueva] = useState(!!nuevaUrl)
  useEffect(() => { if (nuevaUrl) setNuevaUrl('') }, [])
  const cargar = () => leerCompras().then(setLista).catch(e => toast('No se pudo leer', (e as Error).message, 'alerta'))
  useEffect(() => { void cargar() }, [])
  const vis = (lista || []).filter(c => filtrar(c, f) && (!q || `${c.numero} ${c.detalle} ${c.ot_numero || ''} ${c.vehiculo || ''} ${c.proveedor || ''} ${c.oc_numero || ''}`.toLowerCase().includes(q.toLowerCase())))
  const cuenta = (k: string) => (lista || []).filter(c => filtrar(c, k)).length
  const sec = (): Seccion[] => [{ titulo: 'Solicitudes de compra', cab: ['SC', 'Fecha', 'Estado', 'Tipo', 'Prioridad', 'Detalle', 'OT', 'Unidad', 'Proveedor', 'OC Alpwin', 'Entrega estimada', ...(P.precios ? ['Monto aprobado', 'Factura', 'Valor factura'] : []), 'Solicitante', 'Días'],
    num: P.precios ? [11, 13, 15] : [12],
    filas: vis.map(c => [c.numero, fecha(c.fecha), estadoCompra(c.estado).n, nombreTipoCompra(c.tipo), c.prioridad, c.detalle || '', c.ot_numero || '', c.vehiculo || '', c.proveedor || '', c.oc_numero || '',
      c.fecha_entrega_estimada ? fecha(c.fecha_entrega_estimada) : '', ...(P.precios ? [c.monto_aprobado == null ? '' : Number(c.monto_aprobado), c.factura_numero || '', c.factura_valor == null ? '' : Number(c.factura_valor)] : []), c.solicitante || '', c.dias_abierta]) }]
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center gap-2">
        <ChipsFiltro opciones={FILTROS.map(([k, n]) => [k, `${n}${lista && k !== 'todas' && k !== 'cerradas' ? ` (${cuenta(k)})` : ''}`])} valor={f} onChange={setF} />
        <input className="campo-texto w-auto !py-1.5" placeholder="Buscar SC, OT, unidad, proveedor, OC…" value={q} onChange={e => setQ(e.target.value)} />
        <span className="flex-1" />
        <BotonesExportar deshabilitado={!lista} excel={() => exportarExcel('compras', 'SOLICITUDES DE COMPRA', FILTROS.find(x => x[0] === f)![1], [['Solicitudes', vis.length]], sec())}
          pdf={() => exportarPDF('Solicitudes de compra', FILTROS.find(x => x[0] === f)![1], [['Solicitudes', vis.length]], sec(), perfil?.nombre_completo)} />
        {P.pide && <button type="button" className="btn-rojo" onClick={() => setNueva(true)}><i className="fa-solid fa-plus" />Nueva solicitud</button>}
      </div>
      {!lista ? <Cargando /> : (
        <div className="space-y-2">
          {vis.map(c => { const e = estadoCompra(c.estado); return (
            <Link key={c.id} to={`/compras/sc/${c.id}`} data-compra={c.numero} className="tarjeta p-3 flex flex-wrap items-center gap-x-3 gap-y-1 text-xs hover:shadow-md transition">
              <span className="font-mono font-bold text-industrial-navy">{c.numero}</span>
              <Pildora tipo={e.tono}>{e.n}</Pildora>
              {c.bodega_destino === 'soldadura' && <Pildora tipo="alerta"><i className="fa-solid fa-fire-burner mr-1" />BODEGA SOLDADURA</Pildora>}
              {c.prioridad === 'alta' && <Pildora tipo="mal">PRIORIDAD ALTA</Pildora>}
              {c.vehiculo_parado && <Pildora tipo="mal"><i className="fa-solid fa-truck-ramp-box mr-1" />UNIDAD PARADA</Pildora>}
              <span className="text-slate-500">{fecha(c.fecha)} · {nombreTipoCompra(c.tipo)}</span>
              <b className="flex-1 min-w-[200px] truncate text-slate-800">{c.detalle}</b>
              {c.ot_numero && <span className="text-slate-600"><i className="fa-solid fa-clipboard-list mr-1" />{c.ot_numero} · {c.vehiculo}</span>}
              {c.proveedor && <span className="text-slate-600"><i className="fa-solid fa-store mr-1" />{c.proveedor}</span>}
              {c.oc_numero && <span className="text-slate-600">OC {c.oc_numero}</span>}
              {P.precios && (c.monto_aprobado ?? c.total_propuesto) != null && <b className="text-industrial-navy">{fM(c.monto_aprobado ?? c.total_propuesto)}</b>}
              <span className="text-slate-400">{c.dias_abierta} d</span>
            </Link>) })}
          {!vis.length && <p className="text-xs text-slate-400 font-semibold">No hay solicitudes con ese filtro.</p>}
        </div>
      )}
      {nueva && <ModalSolicitud destinoInicial={destinoNueva} onCerrar={() => setNueva(false)} onGuardado={id => { toast('Solicitud registrada'); nav(`/compras/sc/${id}`) }} />}
    </div>
  )
}

// ======================================================================= Nueva / editar solicitud
// veh = código de la unidad (vehículo) para la que es la línea
interface LineaForm { id?: string; articulo_id: string; texto: string; cantidad: string; unidad: string; observacion: string; tipo: string; veh: string }
const lineaVacia = (tipo = 'repuesto', veh = ''): LineaForm => ({ articulo_id: '', texto: '', cantidad: '1', unidad: 'UND', observacion: '', tipo, veh })
/** La SC no tiene tipo propio: reparación si alguna línea lo es; si no, el tipo que más se repite. */
export function tipoDeLineas(ls: { tipo: string }[]): string {
  if (ls.some(l => l.tipo === 'reparacion')) return 'reparacion'
  const n = new Map<string, number>(); for (const l of ls) if (l.tipo) n.set(l.tipo, (n.get(l.tipo) || 0) + 1)
  return [...n.entries()].sort((a, b) => b[1] - a[1])[0]?.[0] || 'repuesto'
}

export function ModalSolicitud({ ot, inicial, sugeridas, destinoInicial, onCerrar, onGuardado }: { destinoInicial?: 'matriz' | 'soldadura'; ot?: { id: string; numero: string; inmovilizado?: boolean; estado?: string }; inicial?: { c: Compra; lineas: R[] }; sugeridas?: { articulo_id: string; texto: string; cantidad: number; observacion?: string }[]; onCerrar: () => void; onGuardado: (id: string) => void }) {
  const msg = useMensaje()
  const { tiene } = useSesion()
  const P = usePermisosCompra()
  const medidas = useUnidadesMedida()
  // 101: bodega que recibe la compra. El bodeguero de soldadura siempre pide para su bodega; los demás eligen.
  const [destino, setDestino] = useState<'matriz' | 'soldadura'>(P.soloSoldadura ? 'soldadura' : inicial?.c.bodega_destino || destinoInicial || 'matriz')
  const [arts, setArts] = useState<SaldoArticulo[]>([])
  const [vehs, setVehs] = useState<{ id: string; codigo: string }[]>([])
  const [ocupado, setOcupado] = useState(false)
  const [proveedor, setProveedor] = useState('')
  useEffect(() => { if (inicial?.c.id) supabase.from('compras_solicitudes').select('proveedor_id').eq('id', inicial.c.id).single().then(r => setProveedor((r.data as R)?.proveedor_id || '')) }, [])
  const [v, setV] = useState({ tipo: inicial?.c.tipo || (sugeridas?.length ? 'insumo' : 'repuesto'), prioridad: inicial?.c.prioridad || (ot?.inmovilizado ? 'alta' : 'media'), taller: inicial?.c.taller || '',
    vehiculo_id: inicial?.c.vehiculo_id || '', justificacion: inicial?.c.justificacion || (sugeridas?.length ? 'Reposición sugerida por el análisis de compras (consumo, tiempo de entrega y mantenimientos próximos)' : ''), esperando: !!ot && ot.estado !== 'esperando_repuestos' })
  const [lineas, setLineas] = useState<LineaForm[]>(() => inicial ? inicial.lineas.map(l => inicial.c.bodega_destino === 'soldadura' ? { id: l.id, articulo_id: l.soldadura_articulo_id || '', texto: l.soldadura_articulo_id ? `${l.soldadura_codigo || ''} · ${l.descripcion}` : l.descripcion, cantidad: String(l.cantidad), unidad: medidaCompra(l.unidad), observacion: l.observacion || '', tipo: l.tipo || inicial.c.tipo, veh: l.vehiculo_codigo || '' } : ({ id: l.id, articulo_id: l.articulo_id || '', texto: l.articulo_id ? `${l.articulo_codigo || ''} · ${l.descripcion}` : l.descripcion, cantidad: String(l.cantidad), unidad: medidaCompra(l.unidad), observacion: l.observacion || '', tipo: l.tipo || inicial.c.tipo, veh: l.vehiculo_codigo || '' })) : sugeridas?.length ? sugeridas.map(x => ({ ...lineaVacia('insumo'), articulo_id: x.articulo_id, texto: x.texto, cantidad: String(x.cantidad), observacion: x.observacion || '' })) : [lineaVacia()])
  useEffect(() => {
    if (destino === 'soldadura') supabase.from('v_soldadura_saldos').select('id, codigo, nombre, saldo, minimo').eq('inhabilitado', false).order('nombre')
      .then(r => setArts(((r.data || []) as R[]).map(a => ({ ...a, maximo: null, minimo: Number(a.minimo) > 0 ? a.minimo : null }) as SaldoArticulo)))
    else if (P.soloSoldadura) setArts([])
    else leerSaldos().then(setArts).catch(() => setArts([]))
  }, [destino])
  useEffect(() => {
    cargarCatalogos().then(c => setVehs((c as any).vehiculos?.map((x: R) => ({ id: x.id, codigo: x.codigo })) || [])).catch(() => undefined)
  }, [])
  // En compras de una OT todas las líneas son de la unidad de la OT
  const conUnidad = !ot && !inicial?.c.orden_trabajo_id
  const etiqueta = (a: SaldoArticulo) => `${a.codigo || ''} · ${a.nombre}`
  const porEtiqueta = useMemo(() => new Map(arts.map(a => [etiqueta(a), a])), [arts])
  const poner = (i: number, k: keyof LineaForm, x: string) => setLineas(ls => ls.map((l, j) => {
    if (j !== i) return l
    if (k === 'texto') { const a = porEtiqueta.get(x); return { ...l, texto: x, articulo_id: a ? a.id : '' } }
    return { ...l, [k]: x }
  }))
  const bajoMinimo = arts.filter(a => a.minimo != null && Number(a.saldo) < Number(a.minimo))
  function agregarBajoMinimo() {
    const ya = new Set(lineas.map(l => l.articulo_id))
    const nuevas = bajoMinimo.filter(a => !ya.has(a.id)).map(a => ({ ...lineaVacia('insumo'), articulo_id: a.id, texto: etiqueta(a), cantidad: String(Math.max(1, Number(a.maximo ?? a.minimo) - Number(a.saldo))) }))
    setLineas(ls => [...ls.filter(l => l.texto.trim()), ...nuevas])
  }
  async function guardar() {
    msg.limpiar()
    const ls = lineas.filter(l => l.texto.trim())
    if (!ls.length) { msg.mal('Agregue al menos una línea: qué se compra y cuánto.'); return }
    const idVeh = (c: string) => vehs.find(x => x.codigo.toUpperCase() === c.trim().toUpperCase())?.id || ''
    const malaUnidad = ot ? null : ls.find(l => l.veh.trim() && !idVeh(l.veh))
    if (malaUnidad) { msg.mal(`La unidad “${malaUnidad.veh}” no existe. Elíjala de la lista.`); return }
    const unidades = [...new Set(ls.map(l => idVeh(l.veh)).filter(Boolean))]
    setOcupado(true)
    try {
      const r = await accion('guardar_solicitud_compra', { p: { id: inicial?.c.id || null, orden_trabajo_id: ot?.id || inicial?.c.orden_trabajo_id || null, tipo: tipoDeLineas(ls), prioridad: v.prioridad,
        taller: v.taller || (destino === 'soldadura' ? 'soldadura' : null), vehiculo_id: unidades.length === 1 ? unidades[0] : null, justificacion: v.justificacion, esperando_repuestos: v.esperando, bodega_destino: destino,
        lineas: ls.map(l => ({ id: l.id || null, [destino === 'soldadura' ? 'soldadura_articulo_id' : 'articulo_id']: l.articulo_id || null, descripcion: l.articulo_id ? null : l.texto.trim(), cantidad: l.cantidad.replace(',', '.'), unidad: l.unidad, observacion: l.observacion, tipo: l.tipo, vehiculo_id: ot ? null : idVeh(l.veh) || null })) } }) as R
      if (proveedor || inicial) await accion('asignar_proveedor_solicitud', { p_id: r.id, p_proveedor: proveedor || null }).catch(() => undefined)
      onGuardado(r.id); onCerrar()
    } catch (e) { msg.mal((e as Error).message) } finally { setOcupado(false) }
  }
  return (
    <Modal titulo={inicial ? `Editar ${inicial.c.numero}` : ot ? `Pedir compra para la ${ot.numero}` : 'Nueva solicitud de compra'} icono="fa-cart-plus" ancho="max-w-4xl" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" disabled={ocupado} onClick={() => void guardar()}>{inicial ? 'Guardar cambios' : 'Enviar a compras'}</button></>}>
      <div className="grid grid-cols-2 md:grid-cols-4 gap-3">
        <Campo etiqueta="Prioridad"><select className="campo-texto" value={v.prioridad} onChange={e => setV({ ...v, prioridad: e.target.value })}>{PRIORIDADES.map(t => <option key={t.k} value={t.k}>{t.n}</option>)}</select></Campo>
        <Campo etiqueta="Taller"><select className="campo-texto" value={v.taller} onChange={e => setV({ ...v, taller: e.target.value })}><option value="">—</option><option value="mecanica">Mecánica</option><option value="soldadura">Soldadura</option></select></Campo>
        {ot && <Campo etiqueta="Unidad"><p className="campo-texto bg-slate-50">De la {ot.numero}</p></Campo>}
        <Campo etiqueta="Entra a la bodega">{P.soloSoldadura ? <p className="campo-texto bg-slate-50" data-destino-compra="soldadura">Bodega de soldadura</p> :
          <select aria-label="Entra a la bodega" className="campo-texto" data-destino-compra={destino} value={destino} onChange={e => { setDestino(e.target.value as 'matriz' | 'soldadura'); setLineas(ls => ls.map(l => ({ ...l, articulo_id: '', texto: l.articulo_id ? '' : l.texto }))) }}>
            <option value="matriz">Bodega matriz (repuestos)</option><option value="soldadura">Bodega de soldadura</option></select>}</Campo>
      </div>
      <datalist id="dl-veh-compra">{vehs.map(x => <option key={x.id} value={x.codigo} />)}</datalist>
      {tipoDeLineas(lineas) === 'reparacion' && <Campo etiqueta="Proveedor que hace la reparación"><SelectorProveedor valor={proveedor} onChange={setProveedor} /></Campo>}
      <Campo etiqueta="Para qué / justificación"><input className="campo-texto" value={v.justificacion} onChange={e => setV({ ...v, justificacion: e.target.value })} placeholder="Ej. No hay en bodega; la unidad está parada" /></Campo>
      <div className="space-y-2">
        <div className="flex items-center gap-2"><p className="etiqueta !mb-0">Qué se compra</p><span className="text-[10px] text-slate-500">Cada línea con su tipo (repuesto, insumo…){conUnidad ? ' y para qué unidad es' : ''}.</span><span className="flex-1" />
          {(destino === 'soldadura' ? P.bodegaSoldadura || P.jefe : tiene('bodega')) && !ot && bajoMinimo.length > 0 && <button type="button" className="btn-gris !py-1 text-[11px]" onClick={agregarBajoMinimo}><i className="fa-solid fa-arrow-trend-down" />Agregar {bajoMinimo.length} bajo mínimo</button>}
        </div>
        <datalist id="dl-art-compra">{arts.map(a => <option key={a.id} value={etiqueta(a)} />)}</datalist>
        <div className="hidden md:grid grid-cols-12 gap-2 text-[10px] font-bold uppercase text-slate-400">
          <span className={conUnidad ? 'col-span-3' : 'col-span-5'}>Artículo / descripción</span><span>Cant.</span><span>Medida</span><span className="col-span-2">Tipo</span>
          {conUnidad && <span className="col-span-2">Para qué unidad</span>}<span className="col-span-2">Nota</span></div>
        {lineas.map((l, i) => (
          <div key={i} className="grid grid-cols-12 gap-2 items-center" data-linea={i}>
            <input aria-label="Artículo o descripción" className={"campo-texto col-span-12 " + (conUnidad ? "md:col-span-3" : "md:col-span-5")} list="dl-art-compra" placeholder="Artículo del kardex o descripción libre (servicio, herramienta…)" value={l.texto} onChange={e => poner(i, 'texto', e.target.value)} />
            <input aria-label="Cantidad" className="campo-texto col-span-3 md:col-span-1 text-right" inputMode="decimal" value={l.cantidad} onChange={e => poner(i, 'cantidad', e.target.value)} />
            <select aria-label="Medida" className="campo-texto col-span-2 md:col-span-1 !px-1" value={l.unidad} onChange={e => poner(i, 'unidad', e.target.value)}>
              {medidas.map(m => <option key={m.k} value={m.k}>{m.n}</option>)}
              {!medidas.some(m => m.k === l.unidad) && <option value={l.unidad}>{l.unidad} (antes)</option>}
            </select>
            <select aria-label="Tipo de la línea" className="campo-texto col-span-3 md:col-span-2 !px-1" value={l.tipo} onChange={e => poner(i, 'tipo', e.target.value)}>{TIPOS_COMPRA.map(t => <option key={t.k} value={t.k}>{t.n}</option>)}</select>
            {conUnidad && <input aria-label="Para qué unidad" className="campo-texto col-span-4 md:col-span-2" list="dl-veh-compra" placeholder="Unidad (ej. DP176)" value={l.veh} onChange={e => poner(i, 'veh', e.target.value.toUpperCase())} />}
            <input aria-label="Observación" className={"campo-texto md:col-span-2 " + (conUnidad ? "col-span-7" : "col-span-3")} placeholder="Marca, medida, nota…" value={l.observacion} onChange={e => poner(i, 'observacion', e.target.value)} />
            <button type="button" className="col-span-1 text-slate-400 hover:text-industrial-red" aria-label="Quitar línea" onClick={() => setLineas(ls => ls.length > 1 ? ls.filter((_, j) => j !== i) : [lineaVacia(l.tipo, l.veh)])}><i className="fa-solid fa-xmark" /></button>
            {l.texto && <p className="col-span-12 -mt-1 text-[10px] text-slate-500">{l.articulo_id ? <><i className="fa-solid fa-boxes-stacked text-emerald-600 mr-1" />{destino === 'soldadura' ? 'Artículo de la bodega de soldadura: al recibir entra solo a su kardex.' : 'Artículo del kardex: al recibir entra solo a bodega.'}</> : 'Descripción libre (no entra al kardex).'}</p>}
          </div>
        ))}
        <button type="button" className="text-industrial-blue text-xs font-bold hover:underline" onClick={() => setLineas(ls => [...ls, lineaVacia(ls[ls.length - 1]?.tipo, ls[ls.length - 1]?.veh)])}>+ Agregar línea</button>
      </div>
      {ot && tiene('operar_ot') && ot.estado !== 'esperando_repuestos' && <label className="flex items-center gap-2 text-xs"><input type="checkbox" checked={v.esperando} onChange={e => setV({ ...v, esperando: e.target.checked })} />Pasar la OT a “Esperando repuestos”</label>}
      {msg.vista}
    </Modal>
  )
}

// ======================================================================= Compras de una OT (segmento 6)
export function ComprasDeOT({ ot, cerrada, onCambio }: { ot: { id: string; numero: string; inmovilizado?: boolean; estado?: string }; cerrada: boolean; onCambio?: () => void }) {
  const P = usePermisosCompra()
  const toast = useToast()
  const [lista, setLista] = useState<Compra[] | null>(null)
  const [nueva, setNueva] = useState(false)
  const cargar = () => leerCompras({ ot: ot.id }).then(setLista).catch(() => setLista([]))
  useEffect(() => { if (P.compras || P.jefe || P.bodega) void cargar(); else setLista([]) }, [ot.id])
  if (!P.compras && !P.jefe && !P.bodega) return null
  return (
    <div className="border-t border-slate-200 pt-3 space-y-2" data-compras-ot>
      <div className="flex items-center gap-2"><p className="text-xs font-bold text-slate-600 uppercase"><i className="fa-solid fa-cart-shopping mr-1" />Compras para esta OT</p><span className="flex-1" />
        {P.pide && !cerrada && <button type="button" className="btn-gris !py-1 text-xs" onClick={() => setNueva(true)}><i className="fa-solid fa-cart-plus" />Pedir compra</button>}</div>
      {!lista ? <Cargando /> : !lista.length ? <p className="text-xs text-slate-400 italic">Sin compras pedidas.</p> : lista.map(c => { const e = estadoCompra(c.estado); return (
        <Link key={c.id} to={`/compras/sc/${c.id}`} className="flex flex-wrap items-center gap-2 text-xs bg-slate-50 border border-slate-200 rounded-xl p-2 hover:bg-white">
          <span className="font-mono font-bold">{c.numero}</span><Pildora tipo={e.tono}>{e.n}</Pildora><span className="flex-1 truncate">{c.detalle}</span>
          {c.proveedor && <span className="text-slate-500">{c.proveedor}</span>}{c.fecha_entrega_estimada && <span className="text-slate-500">llega {fecha(c.fecha_entrega_estimada)}</span>}
        </Link>) })}
      {nueva && <ModalSolicitud ot={ot} onCerrar={() => setNueva(false)} onGuardado={() => { toast('Compra pedida', 'Compras ya la ve en su lista.'); void cargar(); onCambio?.() }} />}
    </div>
  )
}

// ======================================================================= Indicadores
function Indicadores() {
  const per = usePeriodo('mes')
  const { perfil } = useSesion()
  const [d, setD] = useState<R | null>(null)
  const [error, setError] = useState('')
  useEffect(() => { setD(null); leer('tablero_compras', { p_desde: per.desde, p_hasta: per.hasta }).then(setD).catch(e => setError((e as Error).message)) }, [per.desde, per.hasta])
  if (error) return <Aviso tipo="alerta">{error}</Aviso>
  const p = d?.ver_precios
  const secs = (): Seccion[] => d ? [
    { titulo: 'Con unidad parada', cab: ['SC', 'Estado', 'OT', 'Unidad', 'Proveedor', 'Días'], num: [5], filas: d.con_vehiculo_parado.map((x: R) => [x.numero, estadoCompra(x.estado).n, x.ot, x.vehiculo, x.proveedor || '', x.dias]) },
    { titulo: 'Entregas atrasadas', cab: ['SC', 'Proveedor', 'OC', 'Entrega estimada', 'Días de atraso'], num: [4], filas: d.atrasadas.map((x: R) => [x.numero, x.proveedor || '', x.oc || '', fecha(x.entrega), x.dias]) },
    { titulo: 'Por proveedor', cab: ['Proveedor', 'Compras', ...(p ? ['Gasto'] : []), 'Días de entrega (promedio)', 'A tiempo'], num: p ? [1, 2, 3] : [1, 2],
      filas: d.por_proveedor.map((x: R) => [x.k, x.compras, ...(p ? [Number(x.gasto)] : []), x.dias_entrega == null ? '' : Number(x.dias_entrega), x.con_fecha ? `${x.a_tiempo} de ${x.con_fecha}` : '']) },
    { titulo: 'Por tipo', cab: ['Tipo', 'Compras', ...(p ? ['Gasto'] : [])], num: [1, 2], filas: d.por_tipo.map((x: R) => [nombreTipoCompra(x.k), x.compras, ...(p ? [Number(x.gasto)] : [])]) }
  ] : []
  const kpis = (): Kpi[] => [['Compras abiertas', d.abiertas], ['Por aprobar', d.por_aprobar], ['Con unidad parada', d.con_vehiculo_parado.length], ['Entregas atrasadas', d.atrasadas.length],
    ['Aprobadas en el período', d.aprobadas], ['Aprobadas por compras / por el maestro', `${d.aprobadas_compras} / ${d.aprobadas_maestro}`], ...(p ? [['Gasto', Number(d.gasto)], ['Ahorro frente a la cotización más cara', Number(d.ahorro)]] as Kpi[] : []),
    ['Días para aprobar (promedio)', d.dias_aprobacion == null ? '—' : Number(d.dias_aprobacion)], ['Días de entrega desde la OC (promedio)', d.dias_entrega == null ? '—' : Number(d.dias_entrega)]]
  const maxG = Math.max(0, ...(d?.por_proveedor || []).map((x: R) => p ? Number(x.gasto) : x.compras))
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-2">{per.vista}
        <BotonesExportar deshabilitado={!d} excel={() => exportarExcel(`indicadores_compras_${per.desde}`, 'INDICADORES DE COMPRAS', per.label, kpis(), secs())} pdf={() => exportarPDF('Indicadores de compras', per.label, kpis(), secs(), perfil?.nombre_completo)} /></div>
      {!d ? <Cargando /> : <>
        <div className="grid grid-cols-2 md:grid-cols-3 xl:grid-cols-6 gap-2">
          <Tarjeta k="Compras abiertas" v={d.abiertas} s={Object.entries(d.por_estado).map(([k, n]) => `${estadoCompra(k).n}: ${n}`).join(' · ')} tono="azul" />
          <Tarjeta k="Por aprobar" v={d.por_aprobar} s="esperan al maestro" tono={d.por_aprobar ? 'alerta' : 'ok'} />
          <Tarjeta k="Con unidad parada" v={d.con_vehiculo_parado.length} s="compras de OT inmovilizadas" tono={d.con_vehiculo_parado.length ? 'mal' : 'ok'} />
          <Tarjeta k="Entregas atrasadas" v={d.atrasadas.length} s="pasó la fecha estimada" tono={d.atrasadas.length ? 'mal' : 'ok'} />
          <Tarjeta k="Gasto del período" v={p ? fM(d.gasto) : '—'} s={`${d.aprobadas} aprobadas (${d.aprobadas_compras} compras · ${d.aprobadas_maestro} maestro)`} />
          <Tarjeta k="Ahorro" v={p ? fM(d.ahorro) : '—'} s={`aprobar ${d.dias_aprobacion == null ? '—' : fN(d.dias_aprobacion, 1)} d · entrega ${d.dias_entrega == null ? '—' : fN(d.dias_entrega, 1)} d`} tono="ok" />
        </div>
        <div className="grid lg:grid-cols-2 gap-4">
          <div className="tarjeta p-4 space-y-2"><h3 className="font-extrabold text-industrial-navy text-sm">Con unidad parada</h3><TablaS s={secs()[0]} /></div>
          <div className="tarjeta p-4 space-y-2"><h3 className="font-extrabold text-industrial-navy text-sm">Entregas atrasadas</h3><TablaS s={secs()[1]} /></div>
          <div className="tarjeta p-4 space-y-2"><h3 className="font-extrabold text-industrial-navy text-sm">Por proveedor</h3>
            <div className="space-y-2">{d.por_proveedor.map((x: R) => <BarraH key={x.k} k={x.k} v={p ? Number(x.gasto) : x.compras} max={maxG} texto={`${p ? fM(x.gasto) + ' · ' : ''}${x.compras} compras${x.dias_entrega != null ? ` · ${fN(x.dias_entrega, 1)} d` : ''}`} />)}
              {!d.por_proveedor.length && <p className="text-xs text-slate-400">Sin compras aprobadas en el período.</p>}</div></div>
          <div className="tarjeta p-4 space-y-2"><h3 className="font-extrabold text-industrial-navy text-sm">Por tipo</h3><TablaS s={secs()[3]} money={p ? [2] : []} /></div>
        </div>
      </>}
    </div>
  )
}
function TablaS({ s, money = [] }: { s: Seccion; money?: number[] }) {
  return (
    <div className="overflow-x-auto"><table className="w-full text-xs">
      <thead className="bg-slate-50 text-[10px] uppercase text-slate-500"><tr>{s.cab.map((h, i) => <th key={i} className={'p-2 ' + (s.num?.includes(i) ? 'text-right' : 'text-left')}>{h}</th>)}</tr></thead>
      <tbody className="divide-y divide-slate-100">{s.filas.map((f, j) => <tr key={j}>{f.map((c, i) => <td key={i} className={'p-2 ' + (s.num?.includes(i) ? 'text-right' : '')}>{money.includes(i) ? fM(c as number) : typeof c === 'number' ? fN(c) : String(c ?? '')}</td>)}</tr>)}
        {!s.filas.length && <tr><td colSpan={s.cab.length} className="p-3 text-center text-slate-400">Sin datos.</td></tr>}</tbody>
    </table></div>
  )
}
export { nombreTaller }

// ======================================================================= Proformas enviadas por los proveedores
function Proformas() {
  const toast = useToast()
  const nav = useNavigate()
  const [lista, setLista] = useState<R[] | null>(null)
  const [ver, setVer] = useState('recibida')
  const [terceros, setTerceros] = useState<R[]>([])
  const [vinc, setVinc] = useState<R | null>(null)
  const cargar = () => supabase.from('proveedor_proformas').select('*, proveedores(nombre, ruc)').eq('anulado', false).order('creado_en', { ascending: false }).then(r => setLista((r.data || []) as R[]))
  useEffect(() => { void cargar(); supabase.from('ot_terceros').select('id, descripcion, ordenes_trabajo(numero, vehiculos(codigo))').eq('estado', 'cotizando').eq('anulado', false).then(r => setTerceros((r.data || []) as R[])) }, [])
  const vis = (lista || []).filter(f => !ver || f.estado === ver)
  const hacer = async (fn: string, args: Record<string, unknown>, ok: string) => { try { const r = await accion(fn, args) as R; toast(ok, r?.numero ? `Se creó la ${r.numero}` : r?.ot_numero ? `Agregada a la ${r.ot_numero}` : undefined); await cargar(); if (r?.solicitud_id) nav(`/compras/sc/${r.solicitud_id}`) } catch (e) { toast('No se pudo', (e as Error).message, 'alerta') } }
  return (
    <div className="space-y-3">
      <ChipsFiltro opciones={[['recibida', 'Por revisar'], ['vinculada', 'Vinculadas'], ['rechazada', 'Rechazadas'], ['', 'Todas']]} valor={ver} onChange={setVer} />
      <p className="text-xs text-slate-500">Proformas que los proveedores envían por su cuenta desde el portal (cuando se les pide por teléfono, por ejemplo). Conviértala en una solicitud de compra o agréguela a un trabajo de tercero de una OT.</p>
      {!lista ? <Cargando /> : !vis.length ? <p className="text-xs text-slate-400">No hay proformas.</p> : vis.map(f => (
        <div key={f.id} className="tarjeta p-3 space-y-2 text-xs" data-proforma={f.referencia || f.id}>
          <div className="flex flex-wrap items-center gap-2"><b className="text-industrial-navy">{f.proveedores?.nombre}</b>{f.referencia && <span className="font-mono">{f.referencia}</span>}<span className="text-slate-500">{fecha(f.fecha)}</span>
            {f.unidad_texto && <Pildora tipo="neutro">{f.unidad_texto}</Pildora>}<span className="flex-1 font-semibold">{f.descripcion}</span><b>{fM(f.total)}</b>
            <Pildora tipo={f.estado === 'recibida' ? 'alerta' : f.estado === 'vinculada' ? 'ok' : 'neutro'}>{f.estado === 'recibida' ? 'POR REVISAR' : f.estado.toUpperCase()}</Pildora></div>
          <table className="w-full"><tbody>{(f.items || []).map((x: R, i: number) => <tr key={i} className="border-t border-slate-100"><td className="py-1">{x.descripcion}</td><td className="text-right">{fN(x.cantidad)} {x.unidad || ''}</td><td className="text-right w-24">{fM(x.precio_unitario)}</td><td className="text-right w-24">{fM(Number(x.cantidad) * Number(x.precio_unitario))}</td></tr>)}</tbody></table>
          {f.comentario && <p className="text-slate-500">{f.comentario}</p>}
          {f.estado === 'recibida' && <div className="flex flex-wrap gap-2">
            <button type="button" className="btn-rojo !py-1" onClick={() => setVinc(f)}><i className="fa-solid fa-link" />Vincular</button>
            <button type="button" className="btn-gris !py-1" onClick={() => { const m = prompt('Motivo del rechazo (lo verá el proveedor):'); if (m) void hacer('rechazar_proforma', { p_id: f.id, p_comentario: m }, 'Proforma rechazada') }}>Rechazar</button></div>}
        </div>))}
      {vinc && <ModalVincular f={vinc} terceros={terceros} onCerrar={() => setVinc(null)} onVincular={async (tipo, ter, tipoCompra) => { await hacer('vincular_proforma', { p_id: vinc.id, p_tipo: tipo, p_tercero: ter, p_tipo_compra: tipoCompra }, 'Proforma vinculada'); setVinc(null) }} />}
    </div>
  )
}
function ModalVincular({ f, terceros, onCerrar, onVincular }: { f: R; terceros: R[]; onCerrar: () => void; onVincular: (tipo: string, tercero: string | null, tipoCompra: string) => Promise<void> }) {
  const [tipo, setTipo] = useState('nueva_solicitud'), [ter, setTer] = useState(''), [tc, setTc] = useState('servicio')
  return (
    <Modal titulo={`Vincular la proforma de ${f.proveedores?.nombre}`} icono="fa-link" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" disabled={tipo === 'tercero' && !ter} onClick={() => void onVincular(tipo, tipo === 'tercero' ? ter : null, tc)}>Vincular</button></>}>
      <Campo etiqueta="¿A qué va?"><select className="campo-texto" value={tipo} onChange={e => setTipo(e.target.value)}>
        <option value="nueva_solicitud">Crear una solicitud de compra con esta proforma como cotización</option><option value="tercero">Agregarla como cotización de un trabajo de tercero de una OT</option></select></Campo>
      {tipo === 'nueva_solicitud' ? <Campo etiqueta="Tipo de solicitud"><select className="campo-texto" value={tc} onChange={e => setTc(e.target.value)}>{TIPOS_COMPRA.map(t => <option key={t.k} value={t.k}>{t.n}</option>)}</select></Campo>
        : <Campo etiqueta="Trabajo de tercero (en cotización)"><select className="campo-texto" value={ter} onChange={e => setTer(e.target.value)}><option value="">— Elija —</option>
          {terceros.map(t => <option key={t.id} value={t.id}>{t.ordenes_trabajo?.numero} · {t.ordenes_trabajo?.vehiculos?.codigo} · {t.descripcion}</option>)}</select></Campo>}
    </Modal>
  )
}

// ======================================================================= Pendiente por facturar (maestro y compras)
function PorFacturar() {
  const per = usePeriodo('mes')
  const { perfil } = useSesion()
  const [d, setD] = useState<R | null>(null)
  const [error, setError] = useState('')
  useEffect(() => { setD(null); leer('pendiente_por_facturar', { p_desde: per.desde, p_hasta: per.hasta }).then(setD).catch(e => setError((e as Error).message)) }, [per.desde, per.hasta])
  if (error) return <Aviso tipo="alerta">{error}</Aviso>
  const AV: Record<string, string> = { terminado: 'Terminado / recibido', en_proceso: 'En proceso', pendiente: 'Por empezar' }
  const secs = (): Seccion[] => d ? [
    { titulo: 'Pendiente por proveedor', cab: ['Proveedor', 'Trabajos', 'Terminado', 'En proceso', 'Total pendiente'], num: [1, 2, 3, 4], filas: d.por_proveedor.map((x: R) => [x.proveedor, x.items, Number(x.terminado), Number(x.en_proceso), Number(x.monto)]) },
    { titulo: 'Detalle pendiente', cab: ['Origen', 'Documento', 'Unidad', 'Proveedor', 'Aprobado', 'Días', 'Avance', 'Monto aprobado'], num: [5, 7],
      filas: d.detalle.map((x: R) => [x.origen === 'compra' ? nombreTipoCompra(x.clase) : 'Tercero de OT', x.documento, x.unidad || '', x.proveedor, fecha(x.aprobado), x.dias, AV[x.avance] || x.avance, Number(x.monto)]) },
    { titulo: 'Facturado en el período', cab: ['Documento', 'Proveedor', 'Factura', 'Fecha', 'Valor'], num: [4], filas: d.facturado.map((x: R) => [x.documento, x.proveedor, x.factura_numero, fecha(x.factura_fecha), Number(x.factura_valor)]) }] : []
  const kpis = (): Kpi[] => [['Pendiente por facturar al cierre', Number(d.pendiente)], ['Terminado (listo para facturar)', Number(d.pendiente_terminado)], ['En proceso', Number(d.pendiente_en_proceso)], ['Facturado en el período', Number(d.facturado_periodo)]]
  const max = Math.max(0, ...(d?.por_proveedor || []).map((x: R) => Number(x.monto)))
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-2">{per.vista}
        <BotonesExportar deshabilitado={!d} excel={() => exportarExcel(`pendiente_por_facturar_${per.desde}`, 'PENDIENTE POR FACTURAR', per.label, kpis(), secs())} pdf={() => exportarPDF('Pendiente por facturar de proveedores', per.label, kpis(), secs(), perfil?.nombre_completo)} /></div>
      {!d ? <Cargando /> : <>
        <div className="grid grid-cols-2 lg:grid-cols-4 gap-2" data-por-facturar>
          <Tarjeta k="Pendiente por facturar" v={fM(d.pendiente)} s="adjudicado sin factura al cierre del período" tono="mal" />
          <Tarjeta k="Listo para facturar" v={fM(d.pendiente_terminado)} s="terminado o recibido" tono="alerta" />
          <Tarjeta k="En proceso" v={fM(d.pendiente_en_proceso)} s="todavía trabajando" />
          <Tarjeta k="Facturado en el período" v={fM(d.facturado_periodo)} s={`${d.facturas_por_revisar} factura(s) del portal por revisar · ${d.proformas_recibidas} proforma(s) nuevas`} tono="ok" />
        </div>
        <div className="grid lg:grid-cols-2 gap-4">
          <div className="tarjeta p-4 space-y-2"><h3 className="font-extrabold text-industrial-navy text-sm">Por proveedor</h3>
            {d.por_proveedor.map((x: R) => <BarraH key={x.proveedor} k={x.proveedor} v={Number(x.monto)} max={max} texto={`${fM(x.monto)} · ${x.items} trabajo(s)`} />)}
            {!d.por_proveedor.length && <p className="text-xs text-slate-400">Nada pendiente.</p>}</div>
          <div className="tarjeta p-4 space-y-2"><h3 className="font-extrabold text-industrial-navy text-sm">Facturado en el período</h3><TablaS s={secs()[2]} money={[4]} /></div>
        </div>
        <div className="tarjeta p-4 space-y-2"><h3 className="font-extrabold text-industrial-navy text-sm">Detalle de lo pendiente</h3>
          <TablaS s={secs()[1]} money={[7]} />
          <p className="text-[11px] text-slate-500">Incluye compras y servicios aprobados (también reparaciones y compras para stock) y trabajos de terceros de las OT aprobados, sin factura registrada. Las facturas que suben los proveedores en el portal se aceptan en la ficha de cada compra.</p></div>
      </>}
    </div>
  )
}
