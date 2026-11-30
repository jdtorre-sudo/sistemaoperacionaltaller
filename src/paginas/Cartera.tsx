/* eslint-disable @typescript-eslint/no-explicit-any */
// Cartera por pagar del taller: facturas de proveedores (de compras y terceros con XML, o manuales), retenciones automáticas,
// criticidad A/B/C, calendario, plan de pagos semanal (aprueba maestro o gerente) y registro del pago hecho por otro departamento.
import { useEffect, useMemo, useState } from 'react'
import SelectorProveedor from '../components/SelectorProveedor'
import { Navigate, useNavigate, useParams } from 'react-router-dom'
import { useSesion } from '../lib/sesion'
import { supabase } from '../lib/supabase'
import { fecha, hoyISO } from '../lib/formato'
import { fM, fN, norm, pNum } from '../lib/inventario'
import { rpc } from '../lib/personal'
import { leerArchivoTexto, leerXmlFactura } from '../lib/xmlFactura'
import { exportarExcel, exportarPDF, type Kpi, type Seccion } from '../lib/tableros'
import { Aviso, Campo, Cargando, Modal, Pildora, TituloSeccion, useMensaje, useToast } from '../components/ui'
import { ChipsFiltro, Tarjeta } from '../components/TablaKardex'
import { BarraH } from '../components/Tableros'
import AdjuntosFactura from '../components/AdjuntosFactura'

type R = any
const PEST = [{ k: 'resumen', n: 'Resumen', i: 'fa-chart-pie' }, { k: 'documentos', n: 'Facturas', i: 'fa-file-invoice' }, { k: 'calendario', n: 'Calendario', i: 'fa-calendar-days' }, { k: 'planes', n: 'Planes de pago', i: 'fa-list-check' }, { k: 'retenciones', n: 'Retenciones', i: 'fa-percent' }]
const CRIT: Record<string, string> = { A: 'bg-industrial-red text-white', B: 'bg-amber-400 text-slate-900', C: 'bg-slate-300 text-slate-800' }
const SIT: Record<string, [string, 'mal' | 'alerta' | 'ok' | 'neutro' | 'info']> = { vencida: ['Vencida', 'mal'], por_vencer: ['Vence en 7 días', 'alerta'], al_dia: ['Al día', 'neutro'], pagada: ['Pagada', 'ok'] }
export const TIPOS_CONTRIBUYENTE = [{ k: 'sociedad', n: 'Sociedad' }, { k: 'contribuyente_especial', n: 'Contribuyente especial' }, { k: 'persona_natural_obligada', n: 'Persona natural obligada a llevar contabilidad' },
  { k: 'persona_natural_no_obligada', n: 'Persona natural no obligada' }, { k: 'rimpe_emprendedor', n: 'RIMPE emprendedor' }, { k: 'rimpe_negocio_popular', n: 'RIMPE negocio popular' }]
const Crit = ({ c }: { c: string }) => <span className={'inline-flex w-5 h-5 rounded-md items-center justify-center text-[10px] font-black ' + CRIT[c]}>{c}</span>

export default function Cartera() {
  const { pestana } = useParams()
  const nav = useNavigate()
  const { tiene } = useSesion()
  const toast = useToast()
  const [docs, setDocs] = useState<R[] | null>(null)
  const [t, setT] = useState<R | null>(null)
  const p = pestana || 'resumen'
  const cargar = async () => {
    try { const n = await rpc('sincronizar_cartera', {}) as number; if (n) toast('Cartera actualizada', `${n} factura(s) nuevas de compras y terceros.`) } catch { /* sin permiso */ }
    const [d, k] = await Promise.all([supabase.from('v_cartera').select('*').eq('anulado', false).order('vencimiento'), rpc('tablero_cartera', {})])
    setDocs((d.data || []) as R[]); setT(k)
  }
  useEffect(() => { if (tiene('cartera')) void cargar() }, [])
  if (!tiene('cartera')) return <Aviso tipo="alerta">La cartera por pagar es para el maestro y el gerente de mantenimiento.</Aviso>
  if (!PEST.some(x => x.k === p)) return <Navigate to="/cartera" replace />
  return (
    <section className="space-y-5">
      <TituloSeccion icono="fa-wallet" titulo="Cartera por pagar" subtitulo="Facturas de proveedores del taller (llegan solas desde compras y terceros con su XML), retenciones calculadas, criticidad A/B/C y plan de pagos. El pago lo hace otro departamento: aquí se planifica y se registra." />
      <div className="bg-slate-100 p-1.5 rounded-2xl border border-slate-200 flex gap-1 w-fit max-w-full overflow-x-auto">
        {PEST.map(x => <button key={x.k} onClick={() => nav(x.k === 'resumen' ? '/cartera' : `/cartera/${x.k}`)} className={'py-2 px-3 rounded-xl text-xs font-bold flex items-center gap-1.5 whitespace-nowrap ' + (x.k === p ? 'bg-industrial-navy text-white shadow-md' : 'text-slate-600 hover:bg-white')}><i className={`fa-solid ${x.i}`} />{x.n}</button>)}
      </div>
      {!docs || !t ? <Cargando /> : p === 'resumen' ? <Resumen t={t} docs={docs.filter(d => d.estado !== 'por_gestionar')} /> : p === 'documentos' ? <Documentos docs={docs} onCambio={cargar} /> : p === 'calendario' ? <Calendario docs={docs.filter(d => d.estado !== 'por_gestionar')} /> : p === 'planes' ? <Planes docs={docs.filter(d => d.estado !== 'por_gestionar')} onCambio={cargar} /> : <Retenciones />}
    </section>
  )
}

function Resumen({ t, docs }: { t: R; docs: R[] }) {
  const { perfil } = useSesion()
  const max = Math.max(0, ...t.por_proveedor.map((x: R) => Number(x.saldo)))
  const a = t.antiguedad, maxA = Math.max(1, ...Object.values(a).map(Number))
  const kpis = (): Kpi[] => [['Por pagar', Number(t.por_pagar)], ['Vencido', Number(t.vencido)], ['Vence en 7 días', Number(t.por_vencer_7)], ['Programado', Number(t.programado)], ['Pagado este mes', Number(t.pagado_mes)], ['Por facturar (compromisos)', Number(t.por_facturar)], ['Retenciones de lo pendiente', Number(t.retenciones_pendientes)]]
  const secs = (): Seccion[] => [{ titulo: 'Por proveedor', cab: ['Proveedor', 'Facturas', 'Saldo', 'Vencido'], num: [1, 2, 3], filas: t.por_proveedor.map((x: R) => [x.proveedor, x.n, Number(x.saldo), Number(x.vencido || 0)]) },
    { titulo: 'Facturas pendientes', cab: ['Criticidad', 'Proveedor', 'Factura', 'Emisión', 'Vence', 'Total', 'Retención', 'A pagar', 'Estado', 'Programada'], num: [5, 6, 7],
      filas: docs.filter(d => d.estado !== 'pagada').map(d => [d.criticidad, d.proveedor, d.numero_factura, fecha(d.fecha_emision), fecha(d.vencimiento), Number(d.total), Number(d.ret_renta) + Number(d.ret_iva), Number(d.valor_pagar), SIT[d.situacion][0], d.fecha_programada ? fecha(d.fecha_programada) : '']) }]
  return (
    <div className="space-y-4">
      <div className="flex justify-end gap-2"><button type="button" className="btn-gris" onClick={() => exportarExcel(`cartera_${hoyISO()}`, 'CARTERA POR PAGAR', fecha(hoyISO()), kpis(), secs())}><i className="fa-solid fa-file-excel" />Excel</button>
        <button type="button" className="btn-gris" onClick={() => exportarPDF('Cartera por pagar', fecha(hoyISO()), kpis(), secs(), perfil?.nombre_completo)}><i className="fa-solid fa-file-pdf" />PDF</button></div>
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-2" data-resumen-cartera>
        <Tarjeta k="Por pagar" v={fM(t.por_pagar)} s={`${t.documentos} factura(s) · ya con retenciones`} tono="azul" />
        <Tarjeta k="Vencido" v={fM(t.vencido)} s="pasó la fecha de crédito" tono="mal" />
        <Tarjeta k="Vence en 7 días" v={fM(t.por_vencer_7)} tono="alerta" />
        <Tarjeta k="Programado para pagar" v={fM(t.programado)} s="en planes de pago" />
        <Tarjeta k="Pagado este mes" v={fM(t.pagado_mes)} tono="ok" />
        <Tarjeta k="Por facturar" v={fM(t.por_facturar)} s="trabajos y compras aprobados sin factura" />
        <Tarjeta k="Pendiente de gestión" v={fM(t.por_gestionar)} s={`${t.documentos_gestion} factura(s) sin OC o en revisión de compras: no se pagan todavía`} tono={Number(t.documentos_gestion) ? 'alerta' : undefined} />
        <Tarjeta k="Retenciones" v={fM(t.retenciones_pendientes)} s="de lo pendiente (se descuentan al pagar)" />
        <Tarjeta k="Días promedio de pago" v={t.dias_promedio_pago == null ? '—' : fN(t.dias_promedio_pago, 1)} s="emisión → pago, últimos 6 meses" />
      </div>
      <div className="grid lg:grid-cols-3 gap-4">
        <div className="tarjeta p-4 space-y-2"><h3 className="font-extrabold text-industrial-navy text-sm">Antigüedad de lo vencido</h3>
          {[['al_dia', 'Al día'], ['1_30', '1 a 30 días'], ['31_60', '31 a 60 días'], ['61_90', '61 a 90 días'], ['mas_90', 'Más de 90 días']].map(([k, n]) => <BarraH key={k} k={n} v={Number(a[k])} max={maxA} texto={fM(a[k])} />)}</div>
        <div className="tarjeta p-4 space-y-2"><h3 className="font-extrabold text-industrial-navy text-sm">Por criticidad</h3>
          {['A', 'B', 'C'].map(c => <div key={c} className="flex items-center gap-2 text-sm"><Crit c={c} /><span className="flex-1">{c === 'A' ? 'Crítico: pagar primero' : c === 'B' ? 'Normal' : 'Puede esperar'}</span><b>{fM(t.por_criticidad[c] || 0)}</b></div>)}</div>
        <div className="tarjeta p-4 space-y-2"><h3 className="font-extrabold text-industrial-navy text-sm">Por proveedor</h3>
          {t.por_proveedor.slice(0, 10).map((x: R) => <BarraH key={x.proveedor} k={x.proveedor} v={Number(x.saldo)} max={max} texto={`${fM(x.saldo)}${Number(x.vencido) ? ` · vencido ${fM(x.vencido)}` : ''}`} />)}
          {!t.por_proveedor.length && <p className="text-xs text-slate-400">Nada pendiente.</p>}</div>
      </div>
    </div>
  )
}

function Documentos({ docs, onCambio }: { docs: R[]; onCambio: () => Promise<void> }) {
  const toast = useToast()
  const [ver, setVer] = useState('pendientes')
  const [crit, setCrit] = useState('')
  const [q, setQ] = useState('')
  const [sel, setSel] = useState<string[]>([])
  const [nuevo, setNuevo] = useState(false)
  const [ed, setEd] = useState<R | null>(null)
  const vis = docs.filter(d => (ver === 'todas' || (ver === 'pendientes' ? ['pendiente', 'programada'].includes(d.estado) : ver === 'gestion' ? d.estado === 'por_gestionar' : ver === 'vencidas' ? d.situacion === 'vencida' && d.estado !== 'por_gestionar' : d.estado === ver)) && (!crit || d.criticidad === crit) && (!q || norm(`${d.proveedor} ${d.numero_factura} ${d.referencia}`).includes(norm(q))))
  const total = vis.filter(d => sel.includes(d.id)).reduce((a, d) => a + Number(d.valor_pagar), 0)
  const hacer = async (fn: string, args: Record<string, unknown>, okm: string) => { try { await rpc(fn, args); toast(okm); setSel([]); await onCambio() } catch (e) { toast('No se pudo', (e as Error).message, 'alerta') } }
  return (
    <div className="space-y-3">
      <div className="flex flex-wrap items-center gap-2">
        <button type="button" className="btn-rojo" onClick={() => setNuevo(true)}><i className="fa-solid fa-plus" />Factura manual (XML)</button>
        <ChipsFiltro opciones={[['pendientes', 'Por pagar'], ['gestion', `Pendiente de gestión (${docs.filter(d => d.estado === 'por_gestionar').length})`], ['vencidas', 'Vencidas'], ['programada', 'Programadas'], ['pagada', 'Pagadas'], ['todas', 'Todas']]} valor={ver} onChange={setVer} />
        <ChipsFiltro opciones={[['', 'A·B·C'], ['A', 'A'], ['B', 'B'], ['C', 'C']]} valor={crit} onChange={setCrit} />
        <input className="campo-texto max-w-xs" placeholder="Proveedor o factura…" value={q} onChange={e => setQ(e.target.value)} />
      </div>
      {sel.length > 0 && <div className="tarjeta p-3 flex flex-wrap items-center gap-2 text-xs border-industrial-blue"><b>{sel.length} seleccionada(s) · {fM(total)}</b>
        <button type="button" className="btn-rojo !py-1" onClick={() => { const f = prompt('Fecha de pago (dd/mm/aaaa):', fecha(hoyISO())); if (!f) return; const m = f.match(/^(\d{1,2})\/(\d{1,2})\/(\d{4})$/); if (!m) { toast('Fecha no válida', 'Use dd/mm/aaaa', 'alerta'); return }
          void hacer('programar_pagos', { p_ids: sel, p_fecha: `${m[3]}-${m[2].padStart(2, '0')}-${m[1].padStart(2, '0')}` }, 'Facturas programadas en el plan de la semana') }}><i className="fa-solid fa-calendar-plus" />Programar pago</button>
        <button type="button" className="btn-gris !py-1" onClick={() => { const r = prompt('Referencia del pago hecho (transferencia, cheque…):'); if (r) void hacer('registrar_pago_cartera', { p_ids: sel, p_fecha: hoyISO(), p_referencia: r }, 'Pago registrado') }}><i className="fa-solid fa-check-double" />Registrar como pagadas</button>
        <button type="button" className="btn-gris !py-1" onClick={() => setSel([])}>Quitar selección</button></div>}
      <div className="tarjeta overflow-x-auto"><table className="w-full text-xs" data-cartera>
        <thead className="bg-slate-50 text-[10px] uppercase text-slate-500"><tr><th className="p-2 w-6" /><th className="p-2" /><th className="p-2 text-left">Proveedor</th><th className="p-2 text-left">Factura</th><th className="p-2 text-left">Emisión</th><th className="p-2 text-left">Vence</th><th className="p-2 text-right">Total</th><th className="p-2 text-right">Retención</th><th className="p-2 text-right">A pagar</th><th className="p-2 text-left">Estado</th><th /></tr></thead>
        <tbody className="divide-y divide-slate-100">{vis.map(d => <tr key={d.id} data-factura={d.numero_factura} className={d.situacion === 'vencida' ? 'bg-red-50/60' : ''}>
          <td className="p-2">{['pendiente', 'programada'].includes(d.estado) && <input type="checkbox" aria-label={`Elegir ${d.numero_factura}`} checked={sel.includes(d.id)} onChange={e => setSel(e.target.checked ? [...sel, d.id] : sel.filter(x => x !== d.id))} />}</td>
          <td className="p-2"><Crit c={d.criticidad} /></td>
          <td className="p-2"><b>{d.proveedor}</b><div className="text-slate-400">{d.origen === 'compra' ? 'Compra' : d.origen === 'tercero' ? 'Tercero de OT' : 'Manual'} · {d.referencia}{d.oc_numero ? ` · OC ${d.oc_numero}` : ''}</div></td>
          <td className="p-2 font-mono">{d.numero_factura}</td><td className="p-2">{fecha(d.fecha_emision)}</td>
          <td className="p-2">{fecha(d.vencimiento)}{d.estado !== 'pagada' && <div className={d.dias_para_vencer < 0 ? 'text-industrial-red font-bold' : 'text-slate-400'}>{d.dias_para_vencer < 0 ? `hace ${-d.dias_para_vencer} días` : `en ${d.dias_para_vencer} días`}</div>}</td>
          <td className="p-2 text-right">{fM(d.total)}</td><td className="p-2 text-right text-slate-500" title={`Renta ${fN(d.ret_renta_pct, 2)} % · IVA ${fN(d.ret_iva_pct, 0)} %`}>{fM(Number(d.ret_renta) + Number(d.ret_iva))}</td>
          <td className="p-2 text-right font-bold">{fM(d.valor_pagar)}</td>
          <td className="p-2">{d.estado === 'por_gestionar' ? <Pildora tipo="alerta">{d.falta === 'revision' ? 'En revisión de compras' : 'Falta OC'}</Pildora> : d.estado === 'pagada' ? <><Pildora tipo="ok">Pagada</Pildora><div className="text-slate-400">{fecha(d.pago_fecha)} · {d.pago_referencia}</div></>
            : d.estado === 'programada' ? <><Pildora tipo="info">Programada {fecha(d.fecha_programada)}</Pildora><div className="text-slate-400">{d.plan_numero} · {d.plan_estado === 'aprobado' ? 'aprobado' : 'por aprobar'}</div></> : <Pildora tipo={SIT[d.situacion][1]}>{SIT[d.situacion][0]}</Pildora>}</td>
          <td className="p-2 whitespace-nowrap">{d.estado === 'por_gestionar' && <button type="button" className="btn-rojo !py-0.5 !px-2 mr-1" onClick={() => { const oc = prompt(`N.º de OC de Alpwin para la factura ${d.numero_factura}:`, d.oc_numero || ''); if (oc) void hacer('poner_oc_cartera', { p_id: d.id, p_oc: oc }, d.falta === 'revision' ? 'OC guardada: pasará a por pagar cuando compras acepte la factura' : 'OC guardada: la factura pasó a por pagar') }}>Poner OC</button>}
            {d.invitacion_id && <span className="mr-1"><AdjuntosFactura invitacion={d.invitacion_id} /></span>}{d.estado !== 'pagada' && <button type="button" className="btn-gris !py-0.5 !px-2" aria-label={`Editar ${d.numero_factura}`} onClick={() => setEd(d)}><i className="fa-solid fa-pen" /></button>}
            {d.estado === 'programada' && <button type="button" className="btn-gris !py-0.5 !px-2 ml-1" title="Quitar del plan" onClick={() => void hacer('desprogramar_pago', { p_id: d.id }, 'Quitada del plan')}><i className="fa-solid fa-calendar-xmark" /></button>}</td></tr>)}
          {!vis.length && <tr><td colSpan={11} className="p-4 text-center text-slate-400">Sin facturas.</td></tr>}</tbody></table></div>
      <p className="text-[11px] text-slate-500">Las facturas registradas en Compras, en los terceros de las OT y las que suben los proveedores entran solas. <b>Solo pasan a por pagar las que tienen OC</b> (y, si la subió el proveedor, cuando compras ya la aceptó); las demás quedan en <b>pendiente de gestión</b>. La retención sale del tipo de proveedor (Maestros → Proveedores) y de la tabla de Retenciones; el vencimiento, de sus días de crédito.</p>
      {nuevo && <ModalFactura onCerrar={() => setNuevo(false)} onListo={async () => { setNuevo(false); toast('Factura agregada'); await onCambio() }} />}
      {ed && <ModalEditar d={ed} onCerrar={() => setEd(null)} onListo={async () => { setEd(null); toast('Factura actualizada'); await onCambio() }} />}
    </div>
  )
}

function ModalFactura({ onCerrar, onListo }: { onCerrar: () => void; onListo: () => Promise<void> }) {
  const msg = useMensaje()
  const [provs, setProvs] = useState<R[]>([])
  const [v, setV] = useState({ proveedor_id: '', numero: '', fecha: hoyISO(), total: '', concepto: '', referencia: '', observacion: '', xml: '', oc_numero: '' })
  useEffect(() => { supabase.from('proveedores').select('id, nombre, ruc').eq('activo', true).order('nombre').then(r => setProvs((r.data || []) as R[])) }, [])
  async function cargarXml(f?: File) {
    if (!f) return
    try { const d = leerXmlFactura(await leerArchivoTexto(f)); const p = provs.find(x => x.ruc && x.ruc === d.ruc); setV(x => ({ ...x, numero: d.numero, fecha: d.fecha || x.fecha, total: String(d.total), xml: d.xml, proveedor_id: p?.id || x.proveedor_id }))
      if (!p) msg.mal(`El RUC ${d.ruc} (${d.razonSocial}) no está en Maestros → Proveedores: elíjalo o créelo.`) } catch (e) { msg.mal((e as Error).message) }
  }
  return (
    <Modal titulo="Factura de proveedor" icono="fa-file-invoice" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" onClick={async () => { try { await rpc('registrar_documento_cartera', { p: { ...v, total: pNum(v.total), concepto: v.concepto || null } }); await onListo() } catch (e) { msg.mal((e as Error).message) } }}>Guardar</button></>}>
      <Campo etiqueta="XML de la factura electrónica"><input type="file" accept=".xml" aria-label="XML" className="campo-texto" onChange={e => void cargarXml(e.target.files?.[0])} /></Campo>
      <Campo etiqueta="Proveedor"><SelectorProveedor valor={v.proveedor_id} onChange={id => setV({ ...v, proveedor_id: id })} /></Campo>
      <div className="grid grid-cols-3 gap-3"><Campo etiqueta="Número"><input aria-label="Número de factura" className="campo-texto" value={v.numero} onChange={e => setV({ ...v, numero: e.target.value })} /></Campo>
        <Campo etiqueta="Fecha"><input type="date" className="campo-texto" value={v.fecha} onChange={e => setV({ ...v, fecha: e.target.value })} /></Campo>
        <Campo etiqueta="Total con IVA"><input aria-label="Total" className="campo-texto" inputMode="decimal" value={v.total} onChange={e => setV({ ...v, total: e.target.value })} /></Campo></div>
      <div className="grid grid-cols-2 gap-3"><Campo etiqueta="Concepto"><select className="campo-texto" value={v.concepto} onChange={e => setV({ ...v, concepto: e.target.value })}><option value="">El del proveedor</option><option value="bienes">Bienes</option><option value="servicios">Servicios</option></select></Campo>
        <Campo etiqueta="Referencia"><input className="campo-texto" placeholder="OT, compra…" value={v.referencia} onChange={e => setV({ ...v, referencia: e.target.value })} /></Campo></div>
      <Campo etiqueta="OC de Alpwin (sin OC queda en pendiente de gestión)"><input aria-label="OC" className="campo-texto" value={v.oc_numero} onChange={e => setV({ ...v, oc_numero: e.target.value })} /></Campo>
      {msg.vista}
    </Modal>
  )
}

function ModalEditar({ d, onCerrar, onListo }: { d: R; onCerrar: () => void; onListo: () => Promise<void> }) {
  const msg = useMensaje()
  const [v, setV] = useState({ criticidad: d.criticidad, vencimiento: d.vencimiento, concepto: d.concepto, ret_renta_pct: String(d.ret_renta_pct), ret_iva_pct: String(d.ret_iva_pct), observacion: d.observacion || '' })
  return (
    <Modal titulo={`${d.proveedor} · ${d.numero_factura}`} icono="fa-pen" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris mr-auto" onClick={async () => { const m = prompt('Motivo para anular (ej. factura duplicada):'); if (m) { try { await rpc('anular_documento_cartera', { p_id: d.id, p_motivo: m }); await onListo() } catch (e) { msg.mal((e as Error).message) } } }}>Anular</button>
        <button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" onClick={async () => { try { await rpc('editar_documento_cartera', { p_id: d.id, p: { ...v, ret_renta_pct: pNum(v.ret_renta_pct), ret_iva_pct: pNum(v.ret_iva_pct) } }); await onListo() } catch (e) { msg.mal((e as Error).message) } }}>Guardar</button></>}>
      <p className="text-xs">Base {fM(d.subtotal)} · IVA {fM(d.iva)} · total {fM(d.total)} · {TIPOS_CONTRIBUYENTE.find(x => x.k === d.tipo_contribuyente)?.n}</p>
      <div className="grid grid-cols-3 gap-3">
        <Campo etiqueta="Criticidad"><select className="campo-texto" value={v.criticidad} onChange={e => setV({ ...v, criticidad: e.target.value })}><option value="A">A · crítico</option><option value="B">B · normal</option><option value="C">C · puede esperar</option></select></Campo>
        <Campo etiqueta="Vence"><input type="date" className="campo-texto" value={v.vencimiento} onChange={e => setV({ ...v, vencimiento: e.target.value })} /></Campo>
        <Campo etiqueta="Concepto"><select className="campo-texto" value={v.concepto} onChange={e => setV({ ...v, concepto: e.target.value })}><option value="bienes">Bienes</option><option value="servicios">Servicios</option></select></Campo>
        <Campo etiqueta="Retención renta %"><input className="campo-texto" inputMode="decimal" value={v.ret_renta_pct} onChange={e => setV({ ...v, ret_renta_pct: e.target.value })} /></Campo>
        <Campo etiqueta="Retención IVA %"><input className="campo-texto" inputMode="decimal" value={v.ret_iva_pct} onChange={e => setV({ ...v, ret_iva_pct: e.target.value })} /></Campo>
      </div>
      <Campo etiqueta="Observación"><input className="campo-texto" value={v.observacion} onChange={e => setV({ ...v, observacion: e.target.value })} /></Campo>
      {msg.vista}
    </Modal>
  )
}

// Calendario del mes: cada factura en su fecha programada (o de vencimiento), coloreada por criticidad.
function Calendario({ docs }: { docs: R[] }) {
  const [mes, setMes] = useState(hoyISO().slice(0, 7))
  const [modo, setModo] = useState('pago')
  const [y, m] = mes.split('-').map(Number)
  const inicio = new Date(y, m - 1, 1), dias = new Date(y, m, 0).getDate(), off = (inicio.getDay() + 6) % 7
  const porDia = useMemo(() => { const r: Record<string, R[]> = {}; docs.filter(d => modo === 'pago' ? d.estado !== 'pagada' || d.pago_fecha : d.estado !== 'pagada').forEach(d => { const f = modo === 'pago' ? (d.estado === 'pagada' ? d.pago_fecha : d.fecha_programada || d.vencimiento) : d.vencimiento; (r[f] = r[f] || []).push(d) }); return r }, [docs, modo])
  const mover = (n: number) => { const d = new Date(y, m - 1 + n, 1); setMes(`${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}`) }
  const totalMes = Object.entries(porDia).filter(([f]) => f.startsWith(mes)).reduce((a, [, l]) => a + l.reduce((b, d) => b + Number(d.valor_pagar), 0), 0)
  return (
    <div className="space-y-3">
      <div className="flex flex-wrap items-center gap-2"><button type="button" className="btn-gris !py-1" onClick={() => mover(-1)}><i className="fa-solid fa-chevron-left" /></button>
        <b className="text-industrial-navy capitalize w-40 text-center">{inicio.toLocaleDateString('es-EC', { month: 'long', year: 'numeric' })}</b><button type="button" className="btn-gris !py-1" onClick={() => mover(1)}><i className="fa-solid fa-chevron-right" /></button>
        <ChipsFiltro opciones={[['pago', 'Fecha de pago (programada o vencimiento)'], ['vence', 'Fecha de vencimiento']]} valor={modo} onChange={setModo} />
        <span className="ml-auto text-sm">Total del mes <b>{fM(totalMes)}</b></span>
        <span className="flex gap-1 text-xs items-center"><Crit c="A" />crítico <Crit c="B" />normal <Crit c="C" />puede esperar</span></div>
      <div className="grid grid-cols-7 gap-1" data-calendario>
        {['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom'].map(d => <div key={d} className="text-center text-[10px] font-bold uppercase text-slate-500">{d}</div>)}
        {Array.from({ length: off }).map((_, i) => <div key={'v' + i} />)}
        {Array.from({ length: dias }).map((_, i) => { const f = `${mes}-${String(i + 1).padStart(2, '0')}`; const l = porDia[f] || []; const hoy = f === hoyISO(); return (
          <div key={f} className={'min-h-[86px] rounded-xl border p-1 text-[10px] space-y-0.5 ' + (hoy ? 'border-industrial-blue bg-blue-50' : 'border-slate-200 bg-white')}>
            <div className="flex justify-between"><b>{i + 1}</b>{l.length > 0 && <b>{fM(l.reduce((a, d) => a + Number(d.valor_pagar), 0))}</b>}</div>
            {l.slice(0, 4).map(d => <div key={d.id} title={`${d.proveedor} · ${d.numero_factura} · ${fM(d.valor_pagar)}`} className={'rounded px-1 truncate ' + CRIT[d.criticidad] + (d.estado === 'pagada' ? ' opacity-40 line-through' : '')}>{d.proveedor}</div>)}
            {l.length > 4 && <div className="text-slate-500">+{l.length - 4} más</div>}
          </div>) })}
      </div>
    </div>
  )
}

function Planes({ docs, onCambio }: { docs: R[]; onCambio: () => Promise<void> }) {
  const toast = useToast()
  const { perfil } = useSesion()
  const gerencia = !!perfil && ['maestro', 'gerente'].includes(perfil.rol)
  const [planes, setPlanes] = useState<R[] | null>(null)
  const cargar = () => supabase.from('cartera_planes').select('*').eq('anulado', false).order('semana_desde', { ascending: false }).limit(30).then(r => setPlanes((r.data || []) as R[]))
  useEffect(() => { void cargar() }, [docs])
  if (!planes) return <Cargando />
  return (
    <div className="space-y-3">
      <p className="text-xs text-slate-500">En <b>Facturas</b> elija las que se pagarán y pulse <b>Programar pago</b>: entran al plan de esa semana. El maestro o el gerente aprueba el plan; cuando el otro departamento paga, registre la referencia.</p>
      {planes.map(pl => { const l = docs.filter(d => d.plan_id === pl.id); const pend = l.filter(d => d.estado !== 'pagada'); return (
        <div key={pl.id} className="tarjeta p-3 space-y-2" data-plan={pl.numero}>
          <div className="flex flex-wrap items-center gap-2 text-xs"><b className="font-mono">{pl.numero}</b><span>Semana {fecha(pl.semana_desde)} – {fecha(pl.semana_hasta)}</span><b>{fM(l.reduce((a, d) => a + Number(d.valor_pagar), 0))}</b>
            <Pildora tipo={pl.estado === 'aprobado' ? 'ok' : 'alerta'}>{pl.estado === 'aprobado' ? 'APROBADO' : 'POR APROBAR'}</Pildora><span className="flex-1" />
            {gerencia && pl.estado === 'borrador' && <button type="button" className="btn-rojo !py-1" onClick={async () => { try { await rpc('aprobar_plan_pagos', { p_id: pl.id }); toast('Plan aprobado'); await onCambio(); await cargar() } catch (e) { toast('No se pudo', (e as Error).message, 'alerta') } }}>Aprobar plan</button>}
            {pend.length > 0 && <button type="button" className="btn-gris !py-1" onClick={async () => { const r = prompt('Referencia del pago (transferencia, lote…):'); if (r) { await rpc('registrar_pago_cartera', { p_ids: pend.map(d => d.id), p_fecha: hoyISO(), p_referencia: r }); toast('Pagos registrados'); await onCambio() } }}>Registrar todo como pagado</button>}</div>
          <table className="w-full text-xs"><tbody className="divide-y divide-slate-100">{l.map(d => <tr key={d.id}><td className="py-1 w-6"><Crit c={d.criticidad} /></td><td>{fecha(d.fecha_programada)}</td><td className="font-bold">{d.proveedor}</td><td className="font-mono">{d.numero_factura}</td><td>vence {fecha(d.vencimiento)}</td><td className="text-right font-bold">{fM(d.valor_pagar)}</td>
            <td className="text-right">{d.estado === 'pagada' ? <Pildora tipo="ok">Pagada</Pildora> : ''}</td></tr>)}</tbody></table>
        </div>) })}
      {!planes.length && <Aviso tipo="info">No hay planes de pago todavía.</Aviso>}
    </div>
  )
}

function Retenciones() {
  const toast = useToast()
  const { esMaestro } = useSesion()
  const [l, setL] = useState<R[] | null>(null)
  const cargar = () => supabase.from('retenciones_config').select('*').order('tipo_contribuyente').order('concepto').then(r => setL((r.data || []) as R[]))
  useEffect(() => { void cargar() }, [])
  if (!l) return <Cargando />
  return (
    <div className="space-y-3">
      <Aviso tipo="alerta">Porcentajes de referencia: <b>valídelos con contabilidad</b>. La retención de renta se calcula sobre la base (sin IVA) y la de IVA sobre el IVA de la factura. El tipo de cada proveedor se pone en Maestros → Proveedores.</Aviso>
      <div className="tarjeta overflow-x-auto"><table className="w-full text-xs"><thead className="bg-slate-50 text-[10px] uppercase text-slate-500"><tr><th className="p-2 text-left">Tipo de proveedor</th><th className="p-2 text-left">Concepto</th><th className="p-2 text-right">Renta %</th><th className="p-2 text-right">IVA %</th></tr></thead>
        <tbody className="divide-y divide-slate-100">{l.map(x => <tr key={x.id}><td className="p-2 font-bold">{TIPOS_CONTRIBUYENTE.find(t => t.k === x.tipo_contribuyente)?.n}</td><td className="p-2">{x.concepto === 'bienes' ? 'Bienes' : 'Servicios'}</td>
          {(['renta_pct', 'iva_pct'] as const).map(k => <td key={k} className="p-2 text-right">{esMaestro ? <input aria-label={`${k} ${x.tipo_contribuyente} ${x.concepto}`} className="campo-texto !py-1 w-20 text-right inline-block" defaultValue={x[k]} onBlur={async e => { const n = pNum(e.target.value); if (n == null || n === Number(x[k])) return; const r = await supabase.from('retenciones_config').update({ [k]: n }).eq('id', x.id); if (r.error) toast('No se pudo', r.error.message, 'alerta'); else { toast('Retención actualizada', 'Se aplica a las facturas nuevas.'); await cargar() } }} /> : fN(x[k], 2)}</td>)}</tr>)}</tbody></table></div>
    </div>
  )
}
