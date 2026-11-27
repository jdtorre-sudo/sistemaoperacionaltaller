/* eslint-disable @typescript-eslint/no-explicit-any */
// Caja chica (pestaña de Compras): fondo fijo, gastos con comprobante, vales con rendición y reposición aprobada por el maestro.
// Los repuestos e insumos comprados con caja chica entran al kardex y después bodega los despacha.
import Fotos from '../components/Fotos'
import { useEffect, useMemo, useState } from 'react'
import { useSesion } from '../lib/sesion'
import { supabase } from '../lib/supabase'
import { cargarCatalogos, nombreConductor, type Catalogos } from '../lib/catalogos'
import { fecha, hoyISO } from '../lib/formato'
import { fM, fN, leerSaldos, norm, pNum, type SaldoArticulo } from '../lib/inventario'
import { rpc } from '../lib/personal'
import { leerArchivoTexto, leerXmlFactura } from '../lib/xmlFactura'
import { exportarExcel, exportarPDF, type Kpi, type Seccion } from '../lib/tableros'
import { Aviso, Campo, Cargando, Modal, Pildora, useMensaje, useToast } from '../components/ui'
import { ChipsFiltro, Tarjeta } from '../components/TablaKardex'
import BuscadorVehiculo from '../components/BuscadorVehiculo'

type R = any
const COMPROBANTES = [{ k: 'factura', n: 'Factura' }, { k: 'nota_venta', n: 'Nota de venta' }, { k: 'recibo', n: 'Recibo' }, { k: 'otro', n: 'Otro' }]
const EST: Record<string, [string, 'ok' | 'alerta' | 'mal' | 'neutro' | 'info']> = { registrado: ['Registrado', 'neutro'], por_aprobar: ['Por aprobar (pasa el tope)', 'alerta'], aprobado: ['Aprobado', 'ok'], rechazado: ['Rechazado', 'mal'] }
const EST_REP: Record<string, [string, 'ok' | 'alerta' | 'info']> = { por_aprobar: ['Por aprobar', 'alerta'], aprobada: ['Aprobada: esperando el dinero', 'info'], repuesta: ['Repuesta', 'ok'] }

export default function CajaChica() {
  const { perfil } = useSesion()
  const maestro = perfil?.rol === 'maestro'
  const toast = useToast()
  const [caja, setCaja] = useState<R | null>(null)
  const [saldo, setSaldo] = useState<R | null>(null)
  const [gastos, setGastos] = useState<R[] | null>(null)
  const [vales, setVales] = useState<R[]>([])
  const [reps, setReps] = useState<R[]>([])
  const [cat, setCat] = useState<Catalogos | null>(null)
  const [ver, setVer] = useState('sin_reponer')
  const [modal, setModal] = useState<null | { t: 'gasto'; vale?: R } | { t: 'vale' } | { t: 'liquidar'; vale: R } | { t: 'config' }>(null)
  const [error, setError] = useState('')
  const [fotoGasto, setFotoGasto] = useState<R | null>(null)

  async function cargar() {
    try {
      const c = (await supabase.from('cajas_chicas').select('*').eq('activo', true).order('creado_en').limit(1)).data?.[0]
      if (!c) { setError('No hay caja chica configurada.'); return }
      setCaja(c)
      const [s, g, v, r] = await Promise.all([rpc('saldo_caja', { p_caja: c.id }), supabase.from('v_caja_gastos').select('*').eq('caja_id', c.id).eq('anulado', false).order('creado_en', { ascending: false }).limit(1000),
        supabase.from('caja_vales').select('*').eq('caja_id', c.id).eq('anulado', false).order('creado_en', { ascending: false }).limit(300),
        supabase.from('caja_reposiciones').select('*').eq('caja_id', c.id).eq('anulado', false).order('creado_en', { ascending: false }).limit(100)])
      setSaldo(s); setGastos((g.data || []) as R[]); setVales((v.data || []) as R[]); setReps((r.data || []) as R[])
    } catch (e) { setError((e as Error).message) }
  }
  useEffect(() => { void cargar(); cargarCatalogos().then(setCat) }, [])
  const hacer = async (fn: string, args: Record<string, unknown>, okm: string) => { try { await rpc(fn, args); toast(okm); await cargar(); return true } catch (e) { toast('No se pudo', (e as Error).message, 'alerta'); return false } }

  const vis = useMemo(() => (gastos || []).filter(g => ver === 'todos' ? true : ver === 'por_aprobar' ? g.estado === 'por_aprobar' : ver === 'en_reposicion' ? !!g.reposicion_id : g.reposicion_estado !== 'repuesta' && !g.reposicion_id), [gastos, ver])
  const pend = vales.filter(v => v.estado === 'pendiente')

  if (error) return <Aviso tipo="alerta">{error}</Aviso>
  if (!caja || !saldo || !gastos) return <Cargando />
  const bajo = Number(saldo.efectivo) < Number(saldo.fondo) * 0.25
  return (
    <div className="space-y-4" data-caja-chica>
      <div className="grid grid-cols-2 lg:grid-cols-5 gap-2">
        <Tarjeta k="Efectivo en caja" v={<span data-efectivo>{fM(saldo.efectivo)}</span>} s={`fondo ${fM(saldo.fondo)}`} tono={bajo ? 'mal' : 'ok'} />
        <Tarjeta k="Gastado por reponer" v={fM(saldo.por_reponer)} s="comprobantes justificados" tono="alerta" />
        <Tarjeta k="En vales" v={fM(saldo.en_vales)} s={`${saldo.vales_pendientes} vale(s) sin rendir`} />
        <Tarjeta k="Por aprobar" v={saldo.por_aprobar} s={`gastos de más de ${fM(saldo.tope)} (maestro)`} tono={saldo.por_aprobar ? 'alerta' : undefined} />
        <Tarjeta k="Tope por gasto" v={fM(saldo.tope)} s="más que eso lo aprueba el maestro" tono="azul" />
      </div>
      {bajo && <Aviso tipo="alerta">Queda poco efectivo: pida la reposición.</Aviso>}
      <div className="flex flex-wrap gap-2">
        <button type="button" className="btn-rojo" onClick={() => setModal({ t: 'gasto' })}><i className="fa-solid fa-receipt" />Registrar gasto</button>
        <button type="button" className="btn-gris" onClick={() => setModal({ t: 'vale' })}><i className="fa-solid fa-hand-holding-dollar" />Entregar vale</button>
        <button type="button" className="btn-gris" onClick={() => { const o = prompt('Observación de la reposición (opcional):'); if (o !== null) void hacer('generar_reposicion_caja', { p_caja: caja.id, p_observacion: o }, 'Reposición pedida: el maestro la aprueba') }}><i className="fa-solid fa-rotate" />Pedir reposición</button>
        {maestro && <button type="button" className="btn-gris" onClick={() => setModal({ t: 'config' })}><i className="fa-solid fa-gear" />Fondo y tope</button>}
      </div>

      {pend.length > 0 && <div className="tarjeta p-4 space-y-2"><h3 className="font-extrabold text-industrial-navy text-sm">Vales sin rendir</h3>
        {pend.map(v => { const usado = gastos.filter(g => g.vale_id === v.id).reduce((a, g) => a + Number(g.total), 0); return (
          <div key={v.id} data-vale={v.numero} className="flex flex-wrap items-center gap-2 text-xs border-t border-slate-100 pt-2">
            <b className="font-mono">{v.numero}</b><span>{fecha(v.fecha)}</span><b>{v.entregado_a}</b><span className="flex-1 text-slate-500">{v.motivo}</span>
            <span>Entregado <b>{fM(v.monto)}</b> · comprobantes {fM(usado)}</span>
            <button type="button" className="btn-gris !py-1" onClick={() => setModal({ t: 'gasto', vale: v })}>+ Comprobante</button>
            <button type="button" className="btn-rojo !py-1" onClick={() => setModal({ t: 'liquidar', vale: v })}>Rendir</button>
            {!usado && <button type="button" className="btn-gris !py-1" onClick={() => { const m = prompt('Motivo (por ejemplo, devolvió todo el efectivo):'); if (m) void hacer('anular_vale_caja', { p_id: v.id, p_motivo: m }, 'Vale anulado') }}>Anular</button>}
          </div>) })}</div>}

      {reps.filter(r => r.estado !== 'repuesta').map(r => (
        <div key={r.id} data-reposicion={r.numero} className="tarjeta p-3 flex flex-wrap items-center gap-2 text-xs">
          <i className="fa-solid fa-rotate text-industrial-navy" /><b className="font-mono">{r.numero}</b><span>{fecha(r.fecha)}</span><b>{fM(r.total)}</b>
          <Pildora tipo={EST_REP[r.estado][1]}>{EST_REP[r.estado][0]}</Pildora><span className="flex-1 text-slate-500">{r.observacion}</span>
          <button type="button" className="btn-gris !py-1" onClick={() => liquidacion(r, gastos.filter(g => g.reposicion_id === r.id), perfil?.nombre_completo, 'pdf')}><i className="fa-solid fa-file-pdf" />Liquidación</button>
          <button type="button" className="btn-gris !py-1" onClick={() => liquidacion(r, gastos.filter(g => g.reposicion_id === r.id), perfil?.nombre_completo, 'excel')}><i className="fa-solid fa-file-excel" />Excel</button>
          {r.estado === 'por_aprobar' && maestro && <button type="button" className="btn-rojo !py-1" onClick={() => void hacer('aprobar_reposicion_caja', { p_id: r.id }, 'Reposición aprobada')}>Aprobar</button>}
          {r.estado === 'aprobada' && <button type="button" className="btn-rojo !py-1" onClick={() => { const c = prompt('Número del comprobante con que se repuso el dinero (egreso / transferencia):'); if (c) void hacer('registrar_reposicion_caja', { p_id: r.id, p_comprobante: c }, 'Caja repuesta') }}>Registrar dinero recibido</button>}
          <button type="button" className="btn-gris !py-1" onClick={() => { const m = prompt('Motivo para anular la reposición (los gastos quedan por reponer):'); if (m) void hacer('anular_reposicion_caja', { p_id: r.id, p_motivo: m }, 'Reposición anulada') }}>Anular</button>
        </div>))}

      <div className="tarjeta p-4 space-y-2">
        <div className="flex flex-wrap items-center justify-between gap-2"><h3 className="font-extrabold text-industrial-navy text-sm">Gastos</h3>
          <ChipsFiltro opciones={[['sin_reponer', 'Por reponer'], ['por_aprobar', 'Por aprobar'], ['en_reposicion', 'En reposición'], ['todos', 'Todos']]} valor={ver} onChange={setVer} /></div>
        {!vis.length ? <p className="text-xs text-slate-400">No hay gastos.</p> : <div className="overflow-x-auto"><table className="w-full text-xs">
          <thead><tr className="text-left text-slate-500"><th className="py-1">Número</th><th>Fecha</th><th>Categoría</th><th>Detalle</th><th>Comprobante</th><th>Para</th><th className="text-right">Total</th><th>Estado</th><th></th></tr></thead>
          <tbody>{vis.map(g => <tr key={g.id} data-gasto={g.numero} className="border-t border-slate-100 align-top">
            <td className="py-1.5 font-mono">{g.numero}</td><td>{fecha(g.fecha)}</td><td>{g.categoria}</td>
            <td>{g.descripcion}{g.articulo && <div className="text-emerald-700"><i className="fa-solid fa-box" /> {fN(g.cantidad)} × {g.articulo} entró a bodega</div>}{g.vale_numero && <div className="text-slate-400">Vale {g.vale_numero} · {g.vale_de}</div>}</td>
            <td>{COMPROBANTES.find(c => c.k === g.comprobante_tipo)?.n} {g.comprobante_numero}{g.proveedor && <div className="text-slate-400">{g.proveedor}</div>}</td>
            <td>{[g.vehiculo, g.ot_numero, g.rescate_numero].filter(Boolean).join(' · ')}</td>
            <td className="text-right font-bold">{fM(g.total)}</td>
            <td><Pildora tipo={EST[g.estado][1]}>{EST[g.estado][0]}</Pildora>{g.reposicion_numero && <div className="text-slate-400 mt-0.5">{g.reposicion_numero}</div>}{g.comentario_aprobacion && <div className="text-slate-500">{g.comentario_aprobacion}</div>}</td>
            <td className="whitespace-nowrap space-x-1">
              {g.estado === 'por_aprobar' && maestro && <><button type="button" className="btn-rojo !py-0.5 !px-2" onClick={() => void hacer('resolver_gasto_caja', { p_id: g.id, p_aprobar: true, p_comentario: null }, 'Gasto aprobado')}>Aprobar</button>
                <button type="button" className="btn-gris !py-0.5 !px-2" onClick={() => { const m = prompt('Motivo del rechazo (el responsable lo devuelve o justifica):'); if (m) void hacer('resolver_gasto_caja', { p_id: g.id, p_aprobar: false, p_comentario: m }, 'Gasto rechazado') }}>Rechazar</button></>}
              <button type="button" className="btn-gris !py-0.5 !px-2" title="Foto del comprobante" aria-label={`Foto ${g.numero}`} onClick={() => setFotoGasto(g)}><i className="fa-solid fa-camera" /></button>
              {!g.reposicion_id && <button type="button" className="btn-gris !py-0.5 !px-2" title="Anular" onClick={() => { const m = prompt('Motivo para anular el gasto:'); if (m) void hacer('anular_gasto_caja', { p_id: g.id, p_motivo: m }, 'Gasto anulado') }}><i className="fa-solid fa-ban" /></button>}
            </td></tr>)}</tbody></table></div>}
      </div>

      {reps.some(r => r.estado === 'repuesta') && <div className="tarjeta p-4 space-y-1"><h3 className="font-extrabold text-industrial-navy text-sm">Reposiciones anteriores</h3>
        {reps.filter(r => r.estado === 'repuesta').map(r => <div key={r.id} className="flex flex-wrap items-center gap-2 text-xs border-t border-slate-100 pt-1">
          <b className="font-mono">{r.numero}</b><span>{fecha(r.fecha)}</span><b>{fM(r.total)}</b><span className="flex-1 text-slate-500">Comprobante {r.comprobante}</span>
          <button type="button" className="btn-gris !py-0.5" onClick={() => liquidacion(r, gastos.filter(g => g.reposicion_id === r.id), perfil?.nombre_completo, 'pdf')}><i className="fa-solid fa-file-pdf" /></button></div>)}</div>}

      {fotoGasto && <Modal titulo={`Comprobante ${fotoGasto.numero}`} icono="fa-camera" onCerrar={() => setFotoGasto(null)}>
        <p className="text-xs text-slate-500">{fotoGasto.descripcion} · {fM(fotoGasto.total)}</p>
        <Fotos titulo="Foto del comprobante (recibo, nota de venta, factura)" tabla="caja_gastos" registro={fotoGasto.id} categoria="comprobante" carpeta={fotoGasto.numero} modulo="caja" puedeSubir={true} /></Modal>}
      {modal?.t === 'gasto' && cat && <ModalGasto caja={caja} saldo={saldo} vale={modal.vale} cat={cat} onCerrar={() => setModal(null)} onGuardado={async m => { toast('Gasto registrado', m); await cargar() }} />}
      {modal?.t === 'vale' && cat && <ModalVale caja={caja} saldo={saldo} cat={cat} onCerrar={() => setModal(null)} onGuardado={async m => { toast('Vale entregado', m); await cargar() }} />}
      {modal?.t === 'liquidar' && <ModalRendir vale={modal.vale} gastos={gastos.filter(g => g.vale_id === modal.vale.id)} onCerrar={() => setModal(null)}
        onRendir={async vuelto => { if (await hacer('liquidar_vale_caja', { p_id: modal.vale.id, p_vuelto: vuelto }, 'Vale rendido')) setModal(null) }} />}
      {modal?.t === 'config' && cat && <ModalConfig caja={caja} onCerrar={() => setModal(null)} onGuardar={async (m, t) => { if (await hacer('configurar_caja', { p_id: caja.id, p_monto: m, p_tope: t, p_custodio: caja.custodio_id }, 'Caja actualizada')) setModal(null) }} />}
    </div>
  )
}

function liquidacion(r: R, gs: R[], usuario: string | undefined, tipo: 'pdf' | 'excel') {
  const porCat = new Map<string, number>(); gs.forEach(g => porCat.set(g.categoria, (porCat.get(g.categoria) || 0) + Number(g.total)))
  const secs: Seccion[] = [
    { titulo: 'Resumen por categoría', cab: ['Categoría', 'Total'], num: [1], filas: [...porCat].map(([k, v]) => [k, v]) },
    { titulo: 'Detalle de comprobantes', cab: ['Número', 'Fecha', 'Categoría', 'Detalle', 'Comprobante', 'Proveedor', 'Unidad / OT', 'Subtotal', 'IVA', 'Total'], num: [7, 8, 9],
      filas: gs.map(g => [g.numero, fecha(g.fecha), g.categoria, g.descripcion + (g.articulo ? ` (${fN(g.cantidad)} a bodega)` : ''), `${COMPROBANTES.find(c => c.k === g.comprobante_tipo)?.n || ''} ${g.comprobante_numero || ''}`,
        g.proveedor || '', [g.vehiculo, g.ot_numero, g.rescate_numero].filter(Boolean).join(' · '), Number(g.subtotal ?? g.total), Number(g.iva || 0), Number(g.total)]) }]
  const kpis: Kpi[] = [['Total a reponer', Number(r.total)], ['Comprobantes', gs.length]]
  const per = `${r.numero} · ${fecha(r.fecha)}${r.comprobante ? ' · repuesta con ' + r.comprobante : ''}`
  if (tipo === 'pdf') exportarPDF('Liquidación de caja chica', per, kpis, secs, usuario); else exportarExcel(`liquidacion_${r.numero}`, 'LIQUIDACIÓN DE CAJA CHICA', per, kpis, secs)
}

function ModalGasto({ caja, saldo, vale, cat, onCerrar, onGuardado }: { caja: R; saldo: R; vale?: R; cat: Catalogos; onCerrar: () => void; onGuardado: (m: string) => Promise<void> }) {
  const msg = useMensaje()
  const [cats, setCats] = useState<string[]>([])
  const [v, setV] = useState({ fecha: hoyISO(), categoria: '', descripcion: '', proveedor: '', ruc: '', comprobante_tipo: 'factura', comprobante_numero: '', subtotal: '', iva: '', total: '', orden_trabajo_id: '', rescate_id: '', cantidad: '1' })
  const [veh, setVeh] = useState<R>(null)
  const [xml, setXml] = useState<R>(null)
  const [bodega, setBodega] = useState(false)
  const [arts, setArts] = useState<SaldoArticulo[] | null>(null)
  const [buscar, setBuscar] = useState('')
  const [art, setArt] = useState<SaldoArticulo | null>(null)
  const [ots, setOts] = useState<R[]>([])
  const [rescs, setRescs] = useState<R[]>([])
  const [ocupado, setOcupado] = useState(false)
  useEffect(() => {
    supabase.from('listas_valores').select('valor').eq('lista', 'categoria_caja_chica').eq('activo', true).order('orden').then(r => setCats((r.data || []).map((x: R) => x.valor)))
    supabase.from('ordenes_trabajo').select('id, numero, vehiculo_id').eq('anulado', false).neq('estado', 'entregado').order('creado_en', { ascending: false }).limit(300).then(r => setOts((r.data || []) as R[]))
    supabase.from('v_rescates').select('id, numero, vehiculo, estado').eq('anulado', false).neq('estado', 'cerrado').limit(100).then(r => setRescs((r.data || []) as R[]))
  }, [])
  useEffect(() => { if (bodega && !arts) leerSaldos().then(setArts).catch(() => setArts([])) }, [bodega, arts])
  const res = useMemo(() => { const q = norm(buscar); return q ? (arts || []).filter(a => norm(`${a.codigo} ${a.nombre}`).includes(q)).slice(0, 12) : [] }, [buscar, arts])
  const total = pNum(v.total) || 0
  const pasa = total > Number(caja.tope_gasto)
  const disponible = vale ? Number(vale.monto) : Number(saldo.efectivo)

  async function cargarXml(f?: File) {
    if (!f) return
    try { const d = leerXmlFactura(await leerArchivoTexto(f)); setXml(d); setV(x => ({ ...x, comprobante_tipo: 'factura', comprobante_numero: d.numero, fecha: d.fecha || x.fecha, total: String(d.total), subtotal: d.subtotal != null ? String(d.subtotal) : '', iva: d.subtotal != null ? String(Math.round((d.total - d.subtotal) * 100) / 100) : '', proveedor: d.razonSocial, ruc: d.ruc })) } catch (e) { msg.mal((e as Error).message) }
  }
  async function guardar() {
    if (!v.categoria || !v.descripcion.trim()) { msg.mal('Elija la categoría y escriba en qué se gastó.'); return }
    if (!total || total <= 0) { msg.mal('Escriba el valor.'); return }
    if (bodega && !art) { msg.mal('Elija el artículo que entra a bodega.'); return }
    setOcupado(true)
    try {
      const r = await rpc('registrar_gasto_caja', { p: { caja_id: caja.id, ...v, total, subtotal: pNum(v.subtotal), iva: pNum(v.iva) || 0, vale_id: vale?.id || null, vehiculo_id: veh?.id || null,
        orden_trabajo_id: v.orden_trabajo_id || null, rescate_id: v.rescate_id || null, articulo_id: bodega ? art!.id : null, cantidad: bodega ? pNum(v.cantidad) : null, xml: xml?.xml || null, clave_acceso: xml?.claveAcceso || null } }) as R
      await onGuardado(`${r.numero}${r.estado === 'por_aprobar' ? ' · espera la aprobación del maestro' : ''}${r.entrada_kardex ? ' · entró a bodega' : ''}`); onCerrar()
    } catch (e) { msg.mal((e as Error).message) }
    setOcupado(false)
  }
  return (
    <Modal titulo={vale ? `Comprobante del vale ${vale.numero} (${vale.entregado_a})` : 'Registrar gasto de caja chica'} icono="fa-receipt" ancho="max-w-2xl" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" disabled={ocupado} onClick={() => void guardar()}>Guardar</button></>}>
      <p className="text-xs text-slate-500">{vale ? `Entregado en el vale: ${fM(vale.monto)}.` : `Efectivo disponible: ${fM(disponible)}.`} Tope por gasto {fM(caja.tope_gasto)}.</p>
      <Campo etiqueta="XML de la factura electrónica (opcional)" ayuda="Llena solo el número, la fecha, los valores y el proveedor."><input type="file" accept=".xml,text/xml,application/xml" aria-label="XML de la factura" className="campo-texto" onChange={e => void cargarXml(e.target.files?.[0])} /></Campo>
      <div className="grid grid-cols-2 gap-3">
        <Campo etiqueta="Categoría"><select aria-label="Categoría" className="campo-texto" value={v.categoria} onChange={e => { setV({ ...v, categoria: e.target.value }); if (/repuesto|insumo/i.test(e.target.value)) setBodega(true) }}><option value="">— Elija —</option>{cats.map(c => <option key={c}>{c}</option>)}</select></Campo>
        <Campo etiqueta="Fecha"><input type="date" className="campo-texto" value={v.fecha} max={hoyISO()} onChange={e => setV({ ...v, fecha: e.target.value })} /></Campo>
      </div>
      <Campo etiqueta="¿En qué se gastó?"><input aria-label="Detalle del gasto" className="campo-texto" value={v.descripcion} onChange={e => setV({ ...v, descripcion: e.target.value })} /></Campo>
      <div className="grid grid-cols-2 sm:grid-cols-4 gap-3">
        <Campo etiqueta="Comprobante"><select className="campo-texto" value={v.comprobante_tipo} onChange={e => setV({ ...v, comprobante_tipo: e.target.value })}>{COMPROBANTES.map(c => <option key={c.k} value={c.k}>{c.n}</option>)}</select></Campo>
        <Campo etiqueta="Número"><input className="campo-texto" value={v.comprobante_numero} onChange={e => setV({ ...v, comprobante_numero: e.target.value })} /></Campo>
        <Campo etiqueta="Proveedor"><input className="campo-texto" value={v.proveedor} onChange={e => setV({ ...v, proveedor: e.target.value })} /></Campo>
        <Campo etiqueta="RUC"><input className="campo-texto" value={v.ruc} onChange={e => setV({ ...v, ruc: e.target.value })} /></Campo>
        <Campo etiqueta="Subtotal"><input className="campo-texto" inputMode="decimal" value={v.subtotal} onChange={e => setV({ ...v, subtotal: e.target.value })} /></Campo>
        <Campo etiqueta="IVA"><input className="campo-texto" inputMode="decimal" value={v.iva} onChange={e => setV({ ...v, iva: e.target.value })} /></Campo>
        <Campo etiqueta="Total pagado"><input aria-label="Total pagado" className="campo-texto font-bold" inputMode="decimal" value={v.total} onChange={e => setV({ ...v, total: e.target.value })} /></Campo>
      </div>
      {pasa && <Aviso tipo="alerta">Pasa el tope de {fM(caja.tope_gasto)}: queda por aprobar del maestro.</Aviso>}
      {total > disponible && <Aviso tipo="alerta">Es más de lo disponible ({fM(disponible)}).</Aviso>}
      <div className="border-t border-slate-100 pt-2 space-y-2"><p className="text-xs font-bold text-industrial-navy">¿Para qué unidad? (es costo de la unidad)</p>
        <div className="grid sm:grid-cols-3 gap-3">
          <Campo etiqueta="Unidad"><BuscadorVehiculo cat={cat} valor={veh} onChange={setVeh} /></Campo>
          <Campo etiqueta="OT abierta"><select aria-label="OT" className="campo-texto" value={v.orden_trabajo_id} onChange={e => setV({ ...v, orden_trabajo_id: e.target.value })}><option value="">—</option>{ots.filter(o => !veh || o.vehiculo_id === veh.id).map(o => <option key={o.id} value={o.id}>{o.numero}</option>)}</select></Campo>
          <Campo etiqueta="Rescate"><select aria-label="Rescate" className="campo-texto" value={v.rescate_id} onChange={e => setV({ ...v, rescate_id: e.target.value })}><option value="">—</option>{rescs.map(o => <option key={o.id} value={o.id}>{o.numero} · {o.vehiculo}</option>)}</select></Campo>
        </div></div>
      <label className="flex items-center gap-2 text-xs font-bold text-industrial-navy"><input type="checkbox" checked={bodega} onChange={e => setBodega(e.target.checked)} />Es repuesto o insumo: entra a bodega (después bodega lo despacha a la OT o al rescate)</label>
      {bodega && <div className="grid sm:grid-cols-[1fr_8rem] gap-3">
        {art ? <div className="flex items-center gap-2 bg-slate-50 border border-slate-200 rounded-xl p-3 text-xs"><b className="flex-1">{art.nombre} <span className="text-slate-400">{art.codigo}</span></b><button type="button" className="btn-gris !py-1" onClick={() => setArt(null)}>Cambiar</button></div> : (
          <Campo etiqueta="Artículo del kardex"><input aria-label="Buscar artículo" className="campo-texto" placeholder={arts ? 'Código o nombre…' : 'Cargando…'} value={buscar} onChange={e => setBuscar(e.target.value)} />
            {res.length > 0 && <div className="border border-slate-200 rounded-xl mt-1 max-h-48 overflow-auto divide-y divide-slate-100">{res.map(a => <button key={a.id} type="button" className="w-full text-left px-3 py-2 hover:bg-blue-50 text-xs" onClick={() => setArt(a)}><b>{a.nombre}</b> <span className="text-slate-400">{a.codigo}</span> · saldo {fN(a.saldo)}</button>)}</div>}</Campo>)}
        <Campo etiqueta="Cantidad"><input aria-label="Cantidad" className="campo-texto" inputMode="decimal" value={v.cantidad} onChange={e => setV({ ...v, cantidad: e.target.value })} /></Campo>
      </div>}
      {msg.vista}
    </Modal>
  )
}

function ModalVale({ caja, saldo, cat, onCerrar, onGuardado }: { caja: R; saldo: R; cat: Catalogos; onCerrar: () => void; onGuardado: (m: string) => Promise<void> }) {
  const msg = useMensaje()
  const [v, setV] = useState({ quien: 'tecnico', tecnico_id: '', conductor_id: '', entregado_a: '', monto: '', motivo: '' })
  const [veh, setVeh] = useState<R>(null)
  async function guardar() {
    try {
      const r = await rpc('entregar_vale_caja', { p: { caja_id: caja.id, tecnico_id: v.quien === 'tecnico' ? v.tecnico_id || null : null, conductor_id: v.quien === 'conductor' ? v.conductor_id || null : null,
        entregado_a: v.quien === 'otro' ? v.entregado_a : null, monto: pNum(v.monto), motivo: v.motivo, vehiculo_id: veh?.id || null } }) as R
      await onGuardado(r.numero); onCerrar()
    } catch (e) { msg.mal((e as Error).message) }
  }
  return (
    <Modal titulo="Entregar vale (efectivo por rendir)" icono="fa-hand-holding-dollar" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" onClick={() => void guardar()}>Entregar</button></>}>
      <p className="text-xs text-slate-500">Efectivo disponible: {fM(saldo.efectivo)}. Quien recibe el vale trae los comprobantes y el vuelto.</p>
      <Campo etiqueta="¿A quién?"><select className="campo-texto" value={v.quien} onChange={e => setV({ ...v, quien: e.target.value })}><option value="tecnico">Técnico</option><option value="conductor">Chofer</option><option value="otro">Otra persona</option></select></Campo>
      {v.quien === 'tecnico' ? <Campo etiqueta="Técnico"><select aria-label="Técnico" className="campo-texto" value={v.tecnico_id} onChange={e => setV({ ...v, tecnico_id: e.target.value })}><option value="">— Elija —</option>{cat.tecnicos.filter(t => t.activo !== false).map(t => <option key={t.id} value={t.id}>{t.codigo} · {t.nombres}</option>)}</select></Campo>
        : v.quien === 'conductor' ? <Campo etiqueta="Chofer"><select className="campo-texto" value={v.conductor_id} onChange={e => setV({ ...v, conductor_id: e.target.value })}><option value="">— Elija —</option>{cat.conductores.map(c => <option key={c.id} value={c.id}>{nombreConductor(c)}</option>)}</select></Campo>
        : <Campo etiqueta="Nombre"><input className="campo-texto" value={v.entregado_a} onChange={e => setV({ ...v, entregado_a: e.target.value })} /></Campo>}
      <div className="grid grid-cols-2 gap-3">
        <Campo etiqueta="Monto"><input aria-label="Monto del vale" className="campo-texto" inputMode="decimal" value={v.monto} onChange={e => setV({ ...v, monto: e.target.value })} /></Campo>
        <Campo etiqueta="Unidad (opcional)"><BuscadorVehiculo cat={cat} valor={veh} onChange={setVeh} /></Campo>
      </div>
      <Campo etiqueta="¿Para qué?"><input aria-label="Motivo del vale" className="campo-texto" value={v.motivo} onChange={e => setV({ ...v, motivo: e.target.value })} /></Campo>
      {msg.vista}
    </Modal>
  )
}

function ModalRendir({ vale, gastos, onCerrar, onRendir }: { vale: R; gastos: R[]; onCerrar: () => void; onRendir: (vuelto: number) => Promise<void> }) {
  const usado = gastos.reduce((a, g) => a + Number(g.total), 0)
  const [vuelto, setVuelto] = useState(String(Math.round((Number(vale.monto) - usado) * 100) / 100))
  const cuadra = Math.abs(usado + (pNum(vuelto) || 0) - Number(vale.monto)) < 0.005
  return (
    <Modal titulo={`Rendir el vale ${vale.numero}`} icono="fa-scale-balanced" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" disabled={!cuadra} onClick={() => void onRendir(pNum(vuelto) || 0)}>Rendir</button></>}>
      <table className="w-full text-xs"><tbody>
        <tr><td>Entregado a {vale.entregado_a}</td><td className="text-right font-bold">{fM(vale.monto)}</td></tr>
        {gastos.map(g => <tr key={g.id} className="border-t border-slate-100"><td className="py-1">{g.numero} · {g.descripcion}</td><td className="text-right">− {fM(g.total)}</td></tr>)}
      </tbody></table>
      <Campo etiqueta="Vuelto que devuelve en efectivo"><input aria-label="Vuelto" className="campo-texto" inputMode="decimal" value={vuelto} onChange={e => setVuelto(e.target.value)} /></Campo>
      {!cuadra && <Aviso tipo="alerta">No cuadra: comprobantes {fM(usado)} + vuelto {fM(pNum(vuelto) || 0)} debe ser {fM(vale.monto)}. Si falta un comprobante, regístrelo primero.</Aviso>}
    </Modal>
  )
}

function ModalConfig({ caja, onCerrar, onGuardar }: { caja: R; onCerrar: () => void; onGuardar: (monto: number, tope: number) => Promise<void> }) {
  const [m, setM] = useState(String(caja.monto_fondo)), [t, setT] = useState(String(caja.tope_gasto))
  return (
    <Modal titulo="Fondo y tope de la caja chica" icono="fa-gear" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" onClick={() => void onGuardar(pNum(m) || 0, pNum(t) || 0)}>Guardar</button></>}>
      <Campo etiqueta="Monto del fondo"><input className="campo-texto" inputMode="decimal" value={m} onChange={e => setM(e.target.value)} /></Campo>
      <Campo etiqueta="Tope por gasto (más lo aprueba el maestro)"><input className="campo-texto" inputMode="decimal" value={t} onChange={e => setT(e.target.value)} /></Campo>
    </Modal>
  )
}
