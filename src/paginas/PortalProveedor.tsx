/* eslint-disable @typescript-eslint/no-explicit-any */
// Portal de proveedores: lo que se le pidió cotizar, sus proformas, el avance de lo adjudicado y su factura.
import { useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import { fecha } from '../lib/formato'
import { fM, fN, pNum } from '../lib/inventario'
import { rpc } from '../lib/personal'
import { nombreTipoCompra } from '../lib/compras'
import { leerArchivoTexto, leerXmlFactura, type DatosFactura } from '../lib/xmlFactura'
import { Aviso, Campo, Cargando, Modal, Pildora, TituloSeccion, useMensaje, useToast } from '../components/ui'
import { ChipsFiltro, Tarjeta } from '../components/TablaKardex'
import { BotonesAdjuntos, leerAdjunto, type Adjunto } from '../components/AdjuntosFactura'
import { datosHtml, imprimirDocumento, seccionHtml, tablaHtml } from '../lib/imprimir'

type R = any

const totalesHtml = (sub: number, iva: number, total: number) =>
  `<table class="tot"><tr><td>Subtotal</td><td class="n">${fM(sub)}</td></tr><tr><td>IVA ${fN(iva, 0)}%</td><td class="n">${fM(total - sub)}</td></tr><tr class="g"><td>TOTAL</td><td class="n">${fM(total)}</td></tr></table>`

/** Proforma enviada por el portal, lista para imprimir o guardar en PDF. */
function imprimirProforma(f: R, prov: R) {
  const items = (f.items || []) as R[]
  const filas = items.map((x, k) => [k + 1, x.descripcion, fN(Number(x.cantidad || 0)), fM(Number(x.precio_unitario || 0)), fM(Math.round(Number(x.cantidad || 0) * Number(x.precio_unitario || 0) * 100) / 100)])
  imprimirDocumento('Proforma', f.referencia || fecha(f.fecha), seccionHtml('Datos', datosHtml([['Fecha', fecha(f.fecha)], ['Para', 'Distrilógico S.A.'], ['Detalle', f.descripcion], ['Unidad', f.unidad_texto], ['Estado', f.estado === 'recibida' ? 'En revisión' : f.estado === 'vinculada' ? `Aceptada${f.documento ? ' · ' + f.documento : ''}` : 'Rechazada']]))
    + seccionHtml('Detalle', tablaHtml(['#', 'Descripción', 'Cantidad', 'Precio unit.', 'Total'], filas, [2, 3, 4]) + totalesHtml(Number(f.subtotal), Number(f.iva_pct), Number(f.total))),
    { subtitulo: 'Enviada por el portal de proveedores', emisor: { nombre: prov?.nombre || 'Proveedor', ruc: prov?.ruc } })
}

/** Cotización enviada por el portal a una solicitud de Distrilógico. */
function imprimirCotizacion(i: R, prov: R) {
  const c = i.mi_cotizacion
  const lineas = ((i.lineas || []) as R[]).filter(l => l.precio != null)
  const cuerpo = lineas.length
    ? tablaHtml(['#', 'Descripción', 'Cantidad', 'Precio unit.', 'Total'], lineas.map((l, k) => [k + 1, l.descripcion, `${fN(l.cantidad)} ${l.unidad || ''}`, fM(Number(l.precio)), fM(Math.round(Number(l.precio) * Number(l.cantidad) * 100) / 100)]), [2, 3, 4])
    : `<p>${i.descripcion || ''}</p>`
  imprimirDocumento('Cotización', c.referencia || i.documento, seccionHtml('Datos', datosHtml([['Solicitud', i.documento], ['Para', 'Distrilógico S.A.'], ['Detalle', i.descripcion], ['Unidad', i.unidad], ['Plazo', c.plazo != null ? `${c.plazo} días` : null], ['Observación', c.observacion]]))
    + seccionHtml('Detalle', cuerpo + totalesHtml(Number(c.subtotal), Number(c.iva_pct), Number(c.total))),
    { subtitulo: 'Enviada por el portal de proveedores', emisor: { nombre: prov?.nombre || 'Proveedor', ruc: prov?.ruc } })
}
const CLASE: Record<string, string> = { tercero: 'Trabajo en su taller', reparacion: 'Reparación de repuesto', servicio: 'Servicio', repuesto: 'Repuestos', insumo: 'Insumos', herramienta: 'Herramientas', epp: 'EPP', otro: 'Otro' }

export default function PortalProveedor() {
  const toast = useToast()
  const [d, setD] = useState<R | null>(null)
  const [error, setError] = useState('')
  const [ver, setVer] = useState('pendientes')
  const [modal, setModal] = useState<null | { cotizar: R } | { factura: R } | { avance: R } | 'proforma'>(null)
  const [adjuntos, setAdjuntos] = useState<Adjunto[]>([])
  const cargar = () => { rpc('portal_mis_adjuntos', {}).then(r => setAdjuntos((r || []) as Adjunto[])).catch(() => setAdjuntos([])); return rpc('portal_actualizar', {}).catch(() => 0).then(() => rpc('portal_inicio', {})).then(setD).catch(e => setError((e as Error).message)) }
  useEffect(() => { void cargar() }, [])
  if (error) return <Aviso tipo="alerta">{error}</Aviso>
  if (!d) return <Cargando />
  const invs = d.invitaciones as R[]
  const pend = invs.filter(i => !i.adjudicada && !i.cerrada), adj = invs.filter(i => i.adjudicada), cerr = invs.filter(i => i.cerrada)
  const vis = ver === 'pendientes' ? pend : ver === 'adjudicadas' ? adj : ver === 'cerradas' ? cerr : []
  const porFacturar = adj.filter(i => i.factura_estado !== 'aceptada').reduce((a, i) => a + Number(i.mi_cotizacion?.total || 0), 0)
  return (
    <section className="space-y-5">
      <TituloSeccion icono="fa-handshake" titulo={`Portal de proveedores · ${d.proveedor?.nombre || ''}`} subtitulo="Aquí ve lo que Distrilógico le pidió cotizar, envía sus proformas, informa el avance y sube su factura.">
        <span className="flex flex-wrap gap-2"><Link to="/mensajes" className="btn-gris" data-escribir-compras><i className="fa-solid fa-comments" />Escribir a compras</Link>
        <button type="button" className="btn-rojo" onClick={() => setModal('proforma')}><i className="fa-solid fa-file-circle-plus" />Enviar una proforma</button></span>
      </TituloSeccion>
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-2">
        <Tarjeta k="Por cotizar" v={pend.filter(i => !i.mi_cotizacion).length} s={`${pend.length} solicitudes abiertas`} tono="alerta" />
        <Tarjeta k="Adjudicadas" v={adj.length} s={`${adj.filter(i => i.avance !== 'terminado').length} en trabajo`} tono="ok" />
        <Tarjeta k="Por facturar" v={fM(porFacturar)} s="adjudicado sin factura aceptada" tono="azul" />
        <Tarjeta k="Proformas enviadas" v={d.proformas.length} s={`${d.proformas.filter((f: R) => f.estado === 'recibida').length} por revisar`} />
      </div>
      {adj.filter(i => ['sin_factura', 'rechazada'].includes(i.factura_estado)).length > 0 && ver !== 'adjudicadas' && <Aviso tipo="info">Tiene <b>{adj.filter(i => ['sin_factura', 'rechazada'].includes(i.factura_estado)).length}</b> trabajo(s) adjudicado(s) por facturar. <button type="button" className="font-bold underline" onClick={() => setVer('adjudicadas')}>Ver y subir la factura</button></Aviso>}
      <ChipsFiltro opciones={[['pendientes', `Solicitudes (${pend.length})`], ['adjudicadas', `Adjudicadas (${adj.length})`], ['cerradas', 'No adjudicadas'], ['proformas', `Mis proformas (${d.proformas.length})`]]} valor={ver} onChange={setVer} />
      {ver !== 'proformas' ? <div className="space-y-3">
        {vis.map(i => (
          <div key={i.id} className="tarjeta p-4 space-y-2 text-xs" data-invitacion={i.documento}>
            <div className="flex flex-wrap items-center gap-2"><span className="font-mono font-bold text-industrial-navy">{i.documento}</span><Pildora tipo="info">{CLASE[i.clase] || i.clase}</Pildora>
              {i.unidad && <Pildora tipo="neutro">{i.unidad}</Pildora>}{i.fecha_limite && !i.adjudicada && <span className="text-industrial-red font-bold">Cotizar hasta {fecha(i.fecha_limite)}</span>}
              <span className="flex-1" />
              {i.adjudicada && <Pildora tipo="ok">ADJUDICADA</Pildora>}{i.cerrada && <Pildora tipo="neutro">NO ADJUDICADA</Pildora>}
              {i.adjudicada && <Pildora tipo={i.avance === 'terminado' ? 'ok' : i.avance === 'en_proceso' ? 'info' : 'neutro'}>{i.avance === 'terminado' ? 'TERMINADO' : i.avance === 'en_proceso' ? 'EN PROCESO' : 'POR EMPEZAR'}</Pildora>}
            </div>
            {i.descripcion && <p className="font-semibold text-slate-700">{i.descripcion}</p>}{i.mensaje && <p className="text-slate-500">{i.mensaje}</p>}
            {i.lineas && <table className="w-full"><thead className="text-[10px] uppercase text-slate-400"><tr><th className="text-left">Detalle</th><th className="text-right">Cantidad</th>{i.mi_cotizacion && <th className="text-right">Su precio</th>}</tr></thead>
              <tbody>{i.lineas.map((l: R) => <tr key={l.id} className="border-t border-slate-100"><td className="py-1">{l.descripcion}{l.observacion ? <span className="text-slate-400"> · {l.observacion}</span> : ''}{l.tipo && <span className="text-[10px] font-bold uppercase text-industrial-blue"> · {nombreTipoCompra(l.tipo)}</span>}</td><td className="text-right">{fN(l.cantidad)} {l.unidad}</td>{i.mi_cotizacion && <td className="text-right">{l.precio != null ? fM(l.precio) : '—'}</td>}</tr>)}</tbody></table>}
            {i.mi_cotizacion && <p>Su cotización: <b>{fM(i.mi_cotizacion.total)}</b> (subtotal {fM(i.mi_cotizacion.subtotal)} + IVA {fN(i.mi_cotizacion.iva_pct, 0)}%){i.mi_cotizacion.plazo != null ? ` · ${i.mi_cotizacion.plazo} días` : ''}</p>}
            {i.factura_estado !== 'sin_factura' && <p>Factura <b>{i.factura_numero}</b> · {fM(i.factura_valor)} · <Pildora tipo={i.factura_estado === 'aceptada' ? 'ok' : i.factura_estado === 'rechazada' ? 'mal' : 'alerta'}>{i.factura_estado === 'aceptada' ? 'ACEPTADA' : i.factura_estado === 'rechazada' ? 'RECHAZADA' : 'EN REVISIÓN'}</Pildora>{' '}<BotonesAdjuntos portal lista={adjuntos.filter(a => a.invitacion_id === i.id)} />{i.factura_comentario ? ` · ${i.factura_comentario}` : ''}</p>}
            <div className="flex flex-wrap gap-2">
              {!i.adjudicada && !i.cerrada && <button type="button" className="btn-rojo !py-1.5" onClick={() => setModal({ cotizar: i })}><i className="fa-solid fa-file-invoice" />{i.mi_cotizacion ? 'Corregir cotización' : 'Cotizar'}</button>}
              {i.mi_cotizacion && <button type="button" className="btn-gris !py-1.5" data-imprimir-cotizacion onClick={() => imprimirCotizacion(i, d.proveedor)}><i className="fa-solid fa-print" />Imprimir cotización</button>}
              {i.adjudicada && i.avance !== 'terminado' && <button type="button" className="btn-gris !py-1.5" onClick={() => setModal({ avance: i })}><i className="fa-solid fa-list-check" />Informar avance</button>}
              {i.adjudicada && ['sin_factura', 'rechazada'].includes(i.factura_estado) && <button type="button" className="btn-marino !py-1.5" onClick={() => setModal({ factura: i })}><i className="fa-solid fa-file-arrow-up" />Subir factura</button>}
            </div>
          </div>))}
        {!vis.length && <p className="text-xs text-slate-400">No hay nada en esta lista.</p>}
      </div> : <div className="space-y-2">
        {d.proformas.map((f: R) => (
          <div key={f.id} className="tarjeta p-3 text-xs flex flex-wrap items-center gap-2"><span className="text-slate-500">{fecha(f.fecha)}</span>{f.referencia && <b className="font-mono">{f.referencia}</b>}
            <span className="flex-1">{f.descripcion}{f.unidad_texto ? ` · ${f.unidad_texto}` : ''}</span><b>{fM(f.total)}</b>
            <Pildora tipo={f.estado === 'recibida' ? 'alerta' : f.estado === 'vinculada' ? 'ok' : 'mal'}>{f.estado === 'recibida' ? 'EN REVISIÓN' : f.estado === 'vinculada' ? `ACEPTADA${f.documento ? ' · ' + f.documento : ''}` : 'RECHAZADA'}</Pildora>
            <button type="button" className="btn-gris !py-1" data-imprimir-proforma onClick={() => imprimirProforma(f, d.proveedor)}><i className="fa-solid fa-print" />Imprimir</button>
            {f.comentario && <span className="w-full text-slate-500">{f.comentario}</span>}
            {f.estado === 'recibida' && <button type="button" className="btn-gris !py-1" onClick={async () => { try { await rpc('portal_anular_proforma', { p_id: f.id, p_motivo: 'Retirada por el proveedor' }); toast('Proforma retirada'); await cargar() } catch (e) { toast('No se pudo', (e as Error).message, 'alerta') } }}>Retirar</button>}
          </div>))}
        {!d.proformas.length && <p className="text-xs text-slate-400">No ha enviado proformas. Use “Enviar una proforma” cuando Distrilógico se lo pida.</p>}
      </div>}
      {modal && typeof modal === 'object' && 'cotizar' in modal && <ModalCotizar i={modal.cotizar} iva={d.iva_pct} onCerrar={() => setModal(null)} onGuardado={async () => { toast('Cotización enviada'); await cargar() }} />}
      {modal && typeof modal === 'object' && 'avance' in modal && <ModalAvance i={modal.avance} onCerrar={() => setModal(null)} onGuardado={async () => { toast('Avance informado'); await cargar() }} />}
      {modal && typeof modal === 'object' && 'factura' in modal && <ModalFacturaPortal i={modal.factura} ruc={d.proveedor?.ruc} onCerrar={() => setModal(null)} onGuardado={async () => { toast('Factura enviada', 'Compras la revisará.'); await cargar() }} />}
      <MisPagos />
      {modal === 'proforma' && <ModalProforma iva={d.iva_pct} onCerrar={() => setModal(null)} onGuardado={async () => { toast('Proforma enviada', 'Compras la revisará.'); setVer('proformas'); await cargar() }} />}
    </section>
  )
}

function ModalCotizar({ i, iva, onCerrar, onGuardado }: { i: R; iva: number; onCerrar: () => void; onGuardado: () => Promise<void> }) {
  const msg = useMensaje()
  const mc = i.mi_cotizacion
  const [v, setV] = useState({ referencia: mc?.referencia || '', plazo: mc?.plazo != null ? String(mc.plazo) : '', iva_pct: String(mc?.iva_pct ?? iva), observacion: mc?.observacion || '', subtotal: mc?.subtotal != null ? String(mc.subtotal) : '' })
  const [precios, setPrecios] = useState<Record<string, string>>(() => Object.fromEntries((i.lineas || []).map((l: R) => [l.id, l.precio != null ? String(l.precio) : ''])))
  const sub = i.lineas ? i.lineas.reduce((a: number, l: R) => a + (pNum(precios[l.id]) || 0) * Number(l.cantidad), 0) : pNum(v.subtotal) || 0
  async function enviar() {
    try {
      await rpc('portal_cotizar', { p_invitacion: i.id, p: { ...v, precios: (i.lineas || []).map((l: R) => ({ linea_id: l.id, precio_unitario: precios[l.id] ? String(pNum(precios[l.id])) : null })), subtotal: i.lineas ? null : String(pNum(v.subtotal) ?? '') } })
      await onGuardado(); onCerrar()
    } catch (e) { msg.mal((e as Error).message) }
  }
  return (
    <Modal titulo={`Cotizar ${i.documento}`} icono="fa-file-invoice" ancho="max-w-2xl" onCerrar={onCerrar} pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" onClick={() => void enviar()}>Enviar cotización</button></>}>
      {i.lineas ? <table className="w-full text-xs"><thead className="text-[10px] uppercase text-slate-500"><tr><th className="text-left">Detalle</th><th className="text-right">Cantidad</th><th className="text-right">Precio unitario (sin IVA)</th></tr></thead>
        <tbody>{i.lineas.map((l: R) => <tr key={l.id} className="border-t border-slate-100"><td className="py-1.5">{l.descripcion}{l.tipo && <span className="text-[10px] font-bold uppercase text-industrial-blue"> · {nombreTipoCompra(l.tipo)}</span>}</td><td className="text-right">{fN(l.cantidad)} {l.unidad}</td>
          <td className="text-right"><input aria-label={`Precio ${l.descripcion}`} className="campo-texto w-28 text-right !py-1 inline-block" inputMode="decimal" value={precios[l.id]} onChange={e => setPrecios({ ...precios, [l.id]: e.target.value })} /></td></tr>)}</tbody></table>
        : <Campo etiqueta="Valor del trabajo (subtotal sin IVA)"><input className="campo-texto" inputMode="decimal" value={v.subtotal} onChange={e => setV({ ...v, subtotal: e.target.value })} /></Campo>}
      <div className="grid grid-cols-3 gap-3">
        <Campo etiqueta="N.º de su proforma"><input className="campo-texto" value={v.referencia} onChange={e => setV({ ...v, referencia: e.target.value })} /></Campo>
        <Campo etiqueta="Plazo (días)"><input className="campo-texto" inputMode="numeric" value={v.plazo} onChange={e => setV({ ...v, plazo: e.target.value })} /></Campo>
        <Campo etiqueta="IVA %"><input className="campo-texto" inputMode="decimal" value={v.iva_pct} onChange={e => setV({ ...v, iva_pct: e.target.value })} /></Campo>
      </div>
      <p className="text-xs">Total con IVA: <b>{fM(sub * (1 + (pNum(v.iva_pct) || 0) / 100))}</b></p>
      <Campo etiqueta="Observación"><input className="campo-texto" value={v.observacion} onChange={e => setV({ ...v, observacion: e.target.value })} /></Campo>
      {msg.vista}
    </Modal>
  )
}

function ModalAvance({ i, onCerrar, onGuardado }: { i: R; onCerrar: () => void; onGuardado: () => Promise<void> }) {
  const msg = useMensaje()
  const [v, setV] = useState({ avance: i.avance === 'pendiente' ? 'en_proceso' : 'terminado', nota: '' })
  return (
    <Modal titulo={`Avance de ${i.documento}`} icono="fa-list-check" onCerrar={onCerrar} pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button>
      <button type="button" className="btn-rojo" onClick={async () => { try { await rpc('portal_avance', { p_invitacion: i.id, p_avance: v.avance, p_nota: v.nota }); await onGuardado(); onCerrar() } catch (e) { msg.mal((e as Error).message) } }}>Guardar</button></>}>
      <Campo etiqueta="Estado"><select className="campo-texto" value={v.avance} onChange={e => setV({ ...v, avance: e.target.value })}><option value="en_proceso">En proceso</option><option value="terminado">Terminado / listo para entregar</option></select></Campo>
      <Campo etiqueta="Nota (opcional)"><input className="campo-texto" value={v.nota} onChange={e => setV({ ...v, nota: e.target.value })} /></Campo>
      {msg.vista}
    </Modal>
  )
}

function ModalFacturaPortal({ i, ruc, onCerrar, onGuardado }: { i: R; ruc?: string; onCerrar: () => void; onGuardado: () => Promise<void> }) {
  const msg = useMensaje()
  const [v, setV] = useState({ numero: '', fecha: '', valor: i.mi_cotizacion?.total != null ? String(i.mi_cotizacion.total) : '' })
  const [xml, setXml] = useState<DatosFactura | null>(null)
  const [xmlArchivo, setXmlArchivo] = useState<{ nombre: string; datos: string; bytes: number } | null>(null)
  const [pdf, setPdf] = useState<{ nombre: string; datos: string; bytes: number } | null>(null)
  const [ocupado, setOcupado] = useState(false)
  async function cargarPdf(f?: File) {
    setPdf(null); if (!f) return
    msg.limpiar()
    try { setPdf(await leerAdjunto(f, 'pdf')) } catch (e) { msg.mal((e as Error).message) }
  }
  async function enviar() {
    msg.limpiar()
    if (!pdf && !xml) { msg.mal('Adjunte el PDF o el XML de la factura.'); return }
    setOcupado(true)
    try { await rpc('portal_factura', { p_invitacion: i.id, p: { ...v, valor: String(pNum(v.valor) ?? ''), xml: xml?.xml || null, ruc: xml?.ruc || null, clave_acceso: xml?.claveAcceso || null, pdf, xml_archivo: xmlArchivo } }); await onGuardado(); onCerrar() }
    catch (e) { msg.mal((e as Error).message) } finally { setOcupado(false) }
  }
  async function cargarXml(f?: File) {
    if (!f) return
    msg.limpiar()
    try { setXmlArchivo(await leerAdjunto(f, 'xml')); const x = leerXmlFactura(await leerArchivoTexto(f)); setXml(x); setV({ numero: x.numero, fecha: x.fecha, valor: String(x.total) }); if (ruc && x.ruc !== ruc) msg.mal(`El RUC del XML (${x.ruc}) no es el suyo (${ruc}).`) } catch (e) { msg.mal((e as Error).message) }
  }
  return (
    <Modal titulo={`Factura de ${i.documento}`} icono="fa-file-arrow-up" onCerrar={onCerrar} pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button>
      <button type="button" className="btn-rojo" disabled={ocupado} onClick={() => void enviar()}>{ocupado ? 'Enviando…' : 'Enviar factura'}</button></>}>
      <p className="text-xs text-slate-500">Adjunte el <b>PDF</b> de su factura y, si lo tiene, el <b>XML</b> de la factura electrónica (con el XML el número, la fecha y el valor se llenan solos).</p>
      <div className="grid sm:grid-cols-2 gap-3">
        <Campo etiqueta="PDF de la factura"><input type="file" accept=".pdf,application/pdf" aria-label="PDF de la factura" className="campo-texto" onChange={e => void cargarPdf(e.target.files?.[0])} /></Campo>
        <Campo etiqueta="XML de la factura electrónica"><input type="file" accept=".xml,text/xml,application/xml" aria-label="XML de la factura" className="campo-texto" onChange={e => void cargarXml(e.target.files?.[0])} /></Campo>
      </div>
      {pdf && <p className="text-xs bg-emerald-50 border border-emerald-200 rounded-xl p-2"><i className="fa-solid fa-file-pdf text-industrial-red mr-1" />PDF listo: {pdf.nombre} ({fN(Math.max(1, pdf.bytes / 1024), 0)} KB)</p>}
      {xml && <p className="text-xs bg-emerald-50 border border-emerald-200 rounded-xl p-2">XML leído: factura {xml.numero} · {fM(xml.total)}</p>}
      <div className="grid grid-cols-3 gap-3">
        <Campo etiqueta="N.º de factura"><input className="campo-texto" value={v.numero} onChange={e => setV({ ...v, numero: e.target.value })} /></Campo>
        <Campo etiqueta="Fecha"><input type="date" className="campo-texto" value={v.fecha} onChange={e => setV({ ...v, fecha: e.target.value })} /></Campo>
        <Campo etiqueta="Valor total"><input className="campo-texto" inputMode="decimal" value={v.valor} onChange={e => setV({ ...v, valor: e.target.value })} /></Campo>
      </div>
      {msg.vista}
    </Modal>
  )
}

function ModalProforma({ iva, onCerrar, onGuardado }: { iva: number; onCerrar: () => void; onGuardado: () => Promise<void> }) {
  const msg = useMensaje()
  const [v, setV] = useState({ referencia: '', descripcion: '', unidad_texto: '', plazo: '', iva_pct: String(iva) })
  const [items, setItems] = useState([{ descripcion: '', cantidad: '1', unidad: 'UND', precio_unitario: '' }])
  const sub = items.reduce((a, x) => a + (pNum(x.cantidad) || 0) * (pNum(x.precio_unitario) || 0), 0)
  const poner = (i: number, k: string, val: string) => setItems(l => l.map((x, j) => j === i ? { ...x, [k]: val } : x))
  async function enviar() {
    try {
      await rpc('portal_proforma', { p: { ...v, items: items.filter(x => x.descripcion.trim()).map(x => ({ ...x, cantidad: String(pNum(x.cantidad) ?? ''), precio_unitario: String(pNum(x.precio_unitario) ?? '') })) } })
      await onGuardado(); onCerrar()
    } catch (e) { msg.mal((e as Error).message) }
  }
  return (
    <Modal titulo="Enviar una proforma" icono="fa-file-circle-plus" ancho="max-w-3xl" onCerrar={onCerrar} pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" onClick={() => void enviar()}>Enviar proforma</button></>}>
      <p className="text-xs text-slate-500">Úsela cuando Distrilógico le pida una proforma por teléfono o en persona. Compras la revisa y la vincula a la compra o a la orden de trabajo.</p>
      <Campo etiqueta="Qué cotiza"><input className="campo-texto" value={v.descripcion} onChange={e => setV({ ...v, descripcion: e.target.value })} placeholder="Ej. Reparación de bomba de agua" /></Campo>
      <div className="grid grid-cols-2 md:grid-cols-4 gap-3">
        <Campo etiqueta="N.º de su proforma"><input className="campo-texto" value={v.referencia} onChange={e => setV({ ...v, referencia: e.target.value })} /></Campo>
        <Campo etiqueta="Unidad (si aplica)"><input className="campo-texto" value={v.unidad_texto} onChange={e => setV({ ...v, unidad_texto: e.target.value })} placeholder="DC001" /></Campo>
        <Campo etiqueta="Plazo (días)"><input className="campo-texto" inputMode="numeric" value={v.plazo} onChange={e => setV({ ...v, plazo: e.target.value })} /></Campo>
        <Campo etiqueta="IVA %"><input className="campo-texto" inputMode="decimal" value={v.iva_pct} onChange={e => setV({ ...v, iva_pct: e.target.value })} /></Campo>
      </div>
      <p className="etiqueta">Ítems</p>
      {items.map((x, i) => <div key={i} className="grid grid-cols-12 gap-2" data-item={i}>
        <input aria-label="Descripción" className="campo-texto col-span-12 md:col-span-6" placeholder="Descripción" value={x.descripcion} onChange={e => poner(i, 'descripcion', e.target.value)} />
        <input aria-label="Cantidad" className="campo-texto col-span-3 md:col-span-2 text-right" inputMode="decimal" value={x.cantidad} onChange={e => poner(i, 'cantidad', e.target.value)} />
        <input aria-label="Unidad" className="campo-texto col-span-3 md:col-span-1" value={x.unidad} onChange={e => poner(i, 'unidad', e.target.value.toUpperCase())} />
        <input aria-label="Precio unitario" className="campo-texto col-span-5 md:col-span-2 text-right" inputMode="decimal" placeholder="Precio" value={x.precio_unitario} onChange={e => poner(i, 'precio_unitario', e.target.value)} />
        <button type="button" className="col-span-1 text-slate-400" aria-label="Quitar" onClick={() => setItems(l => l.length > 1 ? l.filter((_, j) => j !== i) : l)}><i className="fa-solid fa-xmark" /></button></div>)}
      <button type="button" className="text-industrial-blue text-xs font-bold" onClick={() => setItems(l => [...l, { descripcion: '', cantidad: '1', unidad: 'UND', precio_unitario: '' }])}>+ Agregar ítem</button>
      <p className="text-xs">Subtotal {fM(sub)} · Total con IVA <b>{fM(sub * (1 + (pNum(v.iva_pct) || 0) / 100))}</b></p>
      {msg.vista}
    </Modal>
  )
}

// Estado de pago de las facturas del proveedor (cartera por pagar del taller).
function MisPagos() {
  const [l, setL] = useState<R[] | null>(null)
  useEffect(() => { rpc('portal_cartera', {}).then(x => setL(x as R[])).catch(() => setL([])) }, [])
  if (!l || !l.length) return null
  const EST: Record<string, [string, 'alerta' | 'info' | 'ok']> = { por_gestionar: ['En gestión', 'alerta'], pendiente: ['Por pagar', 'alerta'], programada: ['Pago programado', 'info'], pagada: ['Pagada', 'ok'] }
  return (
    <div className="tarjeta p-4 space-y-2" data-mis-pagos><h3 className="font-extrabold text-industrial-navy text-sm">Mis facturas y pagos</h3>
      <table className="w-full text-xs"><thead className="text-[10px] uppercase text-slate-500"><tr><th className="text-left">Factura</th><th className="text-left">Fecha</th><th className="text-right">Total</th><th className="text-right">Retención</th><th className="text-right">A pagar</th><th className="text-left">Vence</th><th className="text-left">Estado</th></tr></thead>
        <tbody className="divide-y divide-slate-100">{l.map(x => <tr key={x.numero}><td className="py-1 font-mono">{x.numero}</td><td>{fecha(x.fecha)}</td><td className="text-right">{fM(x.total)}</td><td className="text-right">{fM(x.retencion)}</td><td className="text-right font-bold">{fM(x.a_pagar)}</td><td>{fecha(x.vencimiento)}</td>
          <td><Pildora tipo={EST[x.estado][1]}>{EST[x.estado][0]}</Pildora>{x.estado === 'programada' && <span className="text-slate-500"> {fecha(x.fecha_programada)}</span>}{x.estado === 'pagada' && <span className="text-slate-500"> {fecha(x.pago_fecha)}</span>}</td></tr>)}</tbody></table></div>
  )
}
