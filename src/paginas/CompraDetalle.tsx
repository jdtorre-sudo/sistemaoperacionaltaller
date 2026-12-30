/* eslint-disable @typescript-eslint/no-explicit-any */
// Ficha de una solicitud de compra: líneas, cuadro comparativo, aprobación, OC de Alpwin, recepciones y factura.
import Fotos from '../components/Fotos'
import SelectorProveedor, { nombreProveedor, type ProveedorCorto } from '../components/SelectorProveedor'
import { useEffect, useState } from 'react'
import { Link, useParams } from 'react-router-dom'
import { supabase } from '../lib/supabase'
import { useVolver } from '../lib/navegacion'
import { useSesion } from '../lib/sesion'
import { fecha, fechaHora, hoyISO, nombreTaller } from '../lib/formato'
import { fM, fN, pNum } from '../lib/inventario'
import { ORIGENES, accion, estadoCompra, leerCompra, leerProveedores, nombreTipoCompra, type LineaCompra, type ProveedorInvitable } from '../lib/compras'
import { exportarPDF, type Seccion } from '../lib/tableros'
import { leerArchivoTexto, leerXmlFactura, type DatosFactura } from '../lib/xmlFactura'
import { Aviso, BotonAnular, Campo, Cargando, Modal, Pildora, useMensaje, useToast } from '../components/ui'
import { ModalSolicitud, usePermisosCompra } from './Compras'
import AdjuntosFactura from '../components/AdjuntosFactura'

type R = any
// 128: documento con el que llega cada artículo
const TIPOS_DOC: [string, string][] = [['nota_entrega', 'Nota de entrega'], ['guia_remision', 'Guía de remisión'], ['factura', 'Factura'], ['liquidacion', 'Liquidación de compra'], ['otro', 'Otro']]
const nombreDoc = (t?: string | null) => TIPOS_DOC.find(x => x[0] === t)?.[1] || 'Doc.'
function SelectorDoc({ tipo, numero, onTipo, onNumero, placeholder, etiqueta }: { tipo: string; numero: string; onTipo: (v: string) => void; onNumero: (v: string) => void; placeholder?: string; etiqueta: string }) {
  return <span className="flex gap-1">
    <select aria-label={`Tipo de documento ${etiqueta}`} className="campo-texto !py-1 !w-auto text-xs" value={tipo} onChange={e => onTipo(e.target.value)}>{TIPOS_DOC.map(([k, n]) => <option key={k} value={k}>{n}</option>)}</select>
    <input aria-label={`Número de documento ${etiqueta}`} className="campo-texto !py-1 w-28 text-xs" placeholder={placeholder || 'N.º'} value={numero} onChange={e => onNumero(e.target.value)} />
  </span>
}
type Datos = Awaited<ReturnType<typeof leerCompra>>

export default function CompraDetalle() {
  const { id } = useParams()
  const P = usePermisosCompra()
  const volver = useVolver('/compras')
  const { perfil } = useSesion()
  const toast = useToast()
  const [d, setD] = useState<Datos | null>(null)
  const [error, setError] = useState('')
  const [modal, setModal] = useState<null | 'editar' | 'cotizacion' | 'recepcion' | 'envio' | 'factura' | 'invitar' | { cot: R } | { devolver: true } | 'devolucion'>(null)
  // Proveedor de cada línea: id de cotización, o 'pendiente' (pasa a otra SC que sigue en cotización) o 'rechazar' (no se compra)
  const [porLinea, setPorLinea] = useState<Record<string, string> | null>(null)
  const [motivoRechazo, setMotivoRechazo] = useState('')
  const [ocProv, setOcProv] = useState('')
  const cargar = () => leerCompra(id!).then(setD).catch(e => setError((e as Error).message))
  useEffect(() => { void cargar() }, [id])
  if (error) return <Aviso tipo="mal">{error}</Aviso>
  if (!d) return <Cargando />
  const { c, lineas, cots, items, recs, ritems, invs, devs, hijas } = d
  const e = estadoCompra(c.estado)
  // 101: bodega matriz recibe lo suyo; el bodeguero de soldadura, lo de su bodega
  const recibe = P.compras || P.bodega || (c.bodega_destino === 'soldadura' && P.bodegaSoldadura)
  const precio = (cot: string, linea: string) => items.find(i => i.cotizacion_id === cot && i.linea_id === linea)?.precio_unitario
  const minimo = cots.length ? Math.min(...cots.map(x => Number(x.total))) : null
  const hacer = async (fn: string, args: Record<string, unknown>, ok: string, det?: string) => {
    try { const r = await accion(fn, args) as R; toast(ok, det || (r?.estado === 'por_aprobar' ? `Supera $${fN(r.limite, 0)}: queda esperando la aprobación del maestro.` : undefined)); if (r?.aviso) toast('Atención', r.aviso, 'alerta'); await cargar(); return true }
    catch (x) { toast('No se pudo', (x as Error).message, 'alerta'); return false }
  }
  const editable = ['solicitado', 'cotizando'].includes(c.estado)
  // con cotizaciones, solo compras o el maestro cambian las líneas
  const puedeEditar = editable && (P.compras || P.maestro || (!cots.length && (P.jefe || c.creado_por === perfil?.id)))
  const pdf = () => {
    const sec: Seccion[] = [{ titulo: 'Líneas', cab: ['#', 'Código', 'Descripción', 'Cantidad', 'Unidad', ...cots.map(x => x.proveedores?.nombre || 'Proveedor')], num: [3, ...cots.map((_, i) => 5 + i)],
      filas: lineas.map(l => [l.numero_linea, l.articulo_codigo || '', l.descripcion, Number(l.cantidad), l.unidad, ...cots.map(x => { const p = precio(x.id, l.id); return p == null ? '—' : `${fN(p)} → ${fN(Number(p) * Number(l.cantidad))}` })]) },
      { titulo: 'Totales', cab: ['Proveedor', 'Subtotal', 'IVA %', 'Total', 'Plazo (días)', 'Referencia'], num: [1, 2, 3, 4], filas: cots.map(x => [x.proveedores?.nombre, Number(x.subtotal), Number(x.iva_pct), Number(x.total), x.plazo_entrega_dias ?? '', x.referencia || '']) }]
    exportarPDF(`Cuadro comparativo ${c.numero}`, `${nombreTipoCompra(c.tipo)} · ${c.justificacion || ''}${c.ot_numero ? ` · ${c.ot_numero} ${c.vehiculo}` : ''}`,
      [['Estado', e.n], ['Cotizaciones', cots.length], ['Más barata', minimo == null ? '—' : fM(minimo)], ...(c.monto_aprobado != null ? [['Aprobado', fM(c.monto_aprobado)]] as [string, string][] : [])], sec, perfil?.nombre_completo)
  }
  return (
    <section className="space-y-5">
      {/* CABECERA */}
      <div className="bg-industrial-navy text-white rounded-2xl p-4 border-b-4 border-industrial-red space-y-2">
        <div className="flex flex-wrap items-center gap-2">
          <button type="button" onClick={volver} className="text-slate-300 hover:text-white text-xs"><i className="fa-solid fa-arrow-left mr-1" />Compras</button>
          <span className="font-mono text-xs bg-slate-800 border border-slate-700 px-2 py-0.5 rounded-lg">{c.numero}</span>
          <Pildora tipo={e.tono}>{e.n.toUpperCase()}</Pildora>{c.bodega_destino === 'soldadura' && <Pildora tipo="alerta"><i className="fa-solid fa-fire-burner mr-1" />PARA BODEGA DE SOLDADURA</Pildora>}
          {c.prioridad === 'alta' && <span className="text-[10px] font-bold px-2 py-0.5 rounded-full bg-red-600">PRIORIDAD ALTA</span>}
          {c.vehiculo_parado && <span className="text-[10px] font-bold px-2 py-0.5 rounded-full bg-red-600">UNIDAD PARADA</span>}
          <span className="flex-1" />
          {P.precios && cots.length > 0 && <button type="button" className="bg-slate-700 hover:bg-slate-600 px-3 py-1.5 rounded-xl text-xs font-bold" onClick={pdf}><i className="fa-solid fa-file-pdf mr-1" />Cuadro comparativo</button>}
        </div>
        <h2 className="text-lg font-bold">{nombreTipoCompra(c.tipo)} · {c.detalle}</h2>
        <p className="text-xs text-slate-300">{ORIGENES[c.origen]} · pedido por {c.solicitante || '—'} el {fechaHora(c.creado_en)}{c.taller ? ` · ${nombreTaller(c.taller)}` : ''}
          {c.ot_numero && <> · <Link className="underline" to={`/ot/${c.orden_trabajo_id}`}>{c.ot_numero}</Link> {c.vehiculo}</>}{!c.ot_numero && c.vehiculo ? ` · ${c.vehiculo}` : ''}</p>
        {c.justificacion && <p className="text-xs text-slate-200"><b>Para:</b> {c.justificacion}</p>}
        {(c.solicitud_origen_id || hijas.length > 0) && <p className="text-xs text-amber-200" data-division><i className="fa-solid fa-code-branch mr-1" />
          {c.solicitud_origen_id && <>Salió de <Link className="underline font-bold" to={`/compras/sc/${c.solicitud_origen_id}`}>{c.numero_origen}</Link> al elegir proveedores por línea. </>}
          {hijas.length > 0 && <>Se dividió por proveedor: {hijas.map((h, i) => <span key={h.id}>{i ? ', ' : ''}<Link className="underline font-bold" to={`/compras/sc/${h.id}`}>{h.numero}</Link></span>)}.</>}</p>}
      </div>

      {/* LÍNEAS */}
      <Bloque n={1} titulo="Qué se compra" extra={puedeEditar && <button type="button" className="btn-gris !py-1 text-xs" onClick={() => setModal('editar')}><i className="fa-solid fa-pen" />Editar</button>}>
        <Tabla cab={['#', 'Artículo / descripción', 'Cantidad', 'Recibido', 'Pendiente', ...(lineas.some(l => Number(l.devuelto) || Number(l.cancelado)) ? ['Devuelto', 'No llegará'] : [])]} num={[2, 3, 4, 5, 6]} filas={lineas.map(l => [l.numero_linea,
          <span key="d">{l.articulo_codigo && <Pildora tipo="ok">{l.articulo_codigo}</Pildora>} {l.descripcion}{l.observacion && <span className="text-slate-400"> · {l.observacion}</span>} {l.tipo && <span data-tipo-linea={l.tipo} className="text-[10px] font-bold uppercase text-industrial-blue">· {nombreTipoCompra(l.tipo)}</span>}{l.vehiculo_codigo && <span data-unidad-linea={l.vehiculo_codigo} className="text-[10px] font-bold text-slate-600"> · <i className="fa-solid fa-truck" /> {l.vehiculo_codigo}</span>}</span>,
          `${fN(l.cantidad)} ${l.unidad}`, fN(l.recibido), <b key="p" className={Number(l.pendiente) > 0 ? 'text-amber-600' : 'text-emerald-600'}>{fN(l.pendiente)}</b>,
          ...(lineas.some(x => Number(x.devuelto) || Number(x.cancelado)) ? [Number(l.devuelto) ? fN(l.devuelto) : '—', Number(l.cancelado) ? <span key="c" title={l.cancelado_motivo || ''}>{fN(l.cancelado)}</span> : '—'] : [])])} />
      </Bloque>

      {/* COTIZACIONES */}
      {P.precios && <Bloque n={2} titulo="Cotizaciones · cuadro comparativo" extra={P.compras && ['solicitado', 'cotizando', 'por_aprobar'].includes(c.estado) && <button type="button" className="btn-rojo !py-1 text-xs" onClick={() => setModal('cotizacion')}><i className="fa-solid fa-plus" />Agregar cotización</button>}>
        {!cots.length ? <p className="text-xs text-slate-400 italic">Todavía no hay cotizaciones.</p> : (
          <div className="overflow-x-auto"><table className="w-full text-xs" data-cuadro>
            <thead><tr className="bg-slate-50 text-[10px] uppercase text-slate-500"><th className="p-2 text-left">Línea</th><th className="p-2 text-right">Cant.</th>
              {cots.map(x => <th key={x.id} className={'p-2 text-right ' + (Number(x.total) === minimo ? 'bg-emerald-50' : '')}>{x.proveedores?.nombre}{x.id === c.cotizacion_id && <span className="block text-industrial-navy">✔ ELEGIDA</span>}</th>)}{porLinea && <th className="p-2 text-left">Sin proveedor</th>}</tr></thead>
            <tbody className="divide-y divide-slate-100">
              {lineas.map(l => { const ps = cots.map(x => precio(x.id, l.id)).filter(p => p != null).map(Number), mn = ps.length ? Math.min(...ps) : null
                return <tr key={l.id}><td className="p-2">{l.descripcion}</td><td className="p-2 text-right">{fN(l.cantidad)}</td>
                  {cots.map(x => { const p = precio(x.id, l.id); return <td key={x.id} className={'p-2 text-right ' + (p != null && Number(p) === mn && ps.length > 1 ? 'font-bold text-emerald-700' : '') + (porLinea?.[l.id] === x.id ? ' bg-blue-50 ring-2 ring-inset ring-industrial-blue' : '')}>{p == null ? <span className="text-slate-300">—</span> : <>{porLinea && <input type="radio" className="mr-1 align-middle" name={`pl-${l.id}`} aria-label={`${l.descripcion} con ${x.proveedores?.nombre}`} checked={porLinea[l.id] === x.id} onChange={() => setPorLinea({ ...porLinea, [l.id]: x.id })} />}{fM(p)}<span className="block text-[10px] text-slate-400">{fM(Number(p) * Number(l.cantidad))}</span></>}</td> })}
                  {porLinea && <td className={'p-2 whitespace-nowrap ' + (porLinea[l.id] === 'rechazar' ? 'bg-red-50' : porLinea[l.id] === 'pendiente' ? 'bg-amber-50' : '')} data-sin-proveedor={l.descripcion}>
                    <label className="mr-2"><input type="radio" className="mr-1 align-middle" name={`pl-${l.id}`} aria-label={`${l.descripcion} pendiente por cotizar`} checked={porLinea[l.id] === 'pendiente'} onChange={() => setPorLinea({ ...porLinea, [l.id]: 'pendiente' })} />Pendiente</label>
                    <label><input type="radio" className="mr-1 align-middle" name={`pl-${l.id}`} aria-label={`${l.descripcion} rechazar`} checked={porLinea[l.id] === 'rechazar'} onChange={() => setPorLinea({ ...porLinea, [l.id]: 'rechazar' })} />Rechazar</label></td>}</tr> })}
              <tr className="bg-slate-50"><td className="p-2 font-bold" colSpan={2}>Subtotal · IVA</td>{cots.map(x => <td key={x.id} className="p-2 text-right">{fM(x.subtotal)} <span className="text-slate-400">+{fN(x.iva_pct, 0)}%</span></td>)}{porLinea && <td />}</tr>
              <tr className="bg-slate-50"><td className="p-2 font-black" colSpan={2}>TOTAL</td>{cots.map(x => <td key={x.id} className={'p-2 text-right font-black ' + (Number(x.total) === minimo ? 'text-emerald-700' : '')}>{fM(x.total)}{Number(x.total) === minimo && cots.length > 1 && <span className="block text-[9px]">MÁS BARATA</span>}{x.origen === 'proveedor' && <span className="block text-[9px] text-industrial-blue">DESDE EL PORTAL</span>}</td>)}{porLinea && <td />}</tr>
              <tr><td className="p-2 text-slate-500" colSpan={2}>Plazo · referencia</td>{cots.map(x => <td key={x.id} className="p-2 text-right text-slate-500">{x.plazo_entrega_dias != null ? `${x.plazo_entrega_dias} días` : '—'}{x.referencia ? ` · ${x.referencia}` : ''}</td>)}{porLinea && <td />}</tr>
              {['solicitado', 'cotizando', 'por_aprobar'].includes(c.estado) && (P.compras || P.maestro) && <tr><td colSpan={2} />{cots.map(x => <td key={x.id} className="p-2 text-right space-x-1 whitespace-nowrap">
                {!porLinea && x.id !== c.cotizacion_id && <button type="button" className="btn-verde !py-1 !px-2 text-[11px]" onClick={() => {
                  // si a esta cotización le faltan precios, se elige igual: lo que no tiene precio queda pendiente (o se rechaza)
                  if (lineas.some(l => precio(x.id, l.id) == null)) { setMotivoRechazo(''); setPorLinea(Object.fromEntries(lineas.map(l => [l.id, precio(x.id, l.id) != null ? x.id : 'pendiente']))); return }
                  void hacer('elegir_cotizacion_compra', { p_cotizacion: x.id, p_comentario: null }, P.maestro ? 'Compra aprobada' : 'Cotización elegida') }}>Elegir</button>}
                {P.compras && x.id !== c.cotizacion_id && <button type="button" className="btn-gris !py-1 !px-2 text-[11px]" onClick={() => setModal({ cot: x })}>Editar</button>}
              </td>)}</tr>}
            </tbody>
          </table></div>
        )}
        <div className="flex flex-wrap items-center gap-2 text-xs border-t border-slate-100 pt-2" data-invitaciones>
          <span className="font-bold text-slate-600">Portal de proveedores:</span>
          {!invs.length && <span className="text-slate-400">nadie invitado a cotizar.</span>}
          {invs.map(i => <Pildora key={i.id} tipo={i.cotizacion_compra_id ? 'ok' : 'neutro'}>{i.proveedores?.nombre}{i.lineas?.length ? ` (${i.lineas.length} línea${i.lineas.length === 1 ? '' : 's'})` : i.tipos?.length ? ` (${i.tipos.map(nombreTipoCompra).join(', ')})` : ''}{i.cotizacion_compra_id ? ' · cotizó' : ' · invitado'}{i.avance !== 'pendiente' ? ` · ${i.avance === 'terminado' ? 'TERMINADO' : 'en proceso'}` : ''}</Pildora>)}
          {P.compras && ['solicitado', 'cotizando'].includes(c.estado) && <button type="button" className="btn-gris !py-1 text-xs" onClick={() => setModal('invitar')}><i className="fa-solid fa-paper-plane" />Invitar proveedores</button>}
        </div>
        {cots.length > 0 && ['solicitado', 'cotizando', 'por_aprobar'].includes(c.estado) && (P.compras || P.maestro) && (cots.length > 1 || porLinea) && <div className="border-t border-slate-100 pt-2 space-y-2" data-por-linea>
          {!porLinea ? <button type="button" className="btn-gris !py-1 text-xs" onClick={() => { setPorLinea(Object.fromEntries(lineas.map(l => { const op = cots.map(x => ({ x, p: precio(x.id, l.id) })).filter(o => o.p != null).sort((a, b) => Number(a.p) - Number(b.p)); return [l.id, op[0]?.x.id || 'pendiente'] }))); setMotivoRechazo('') }}>
            <i className="fa-solid fa-code-branch" />Elegir proveedor por línea (lo más barato de cada uno)</button>
            : <div className="bg-blue-50 border border-blue-200 rounded-xl p-3 text-xs space-y-2">
              <p>Marque en el cuadro el proveedor de cada línea (ya viene marcado el más barato). <b>Cada proveedor queda con su propia solicitud</b> (su OC, recepción, factura y pago). La aprobación se calcula con el total de todo.</p>
              <p>Lo que todavía no tiene precio (o no quiere adjudicar aún) márquelo <b>Pendiente</b>: pasa a una solicitud nueva que sigue en cotización, con los proveedores invitados. <b>Rechazar</b>: esa línea no se compra (queda anulada con el motivo).</p>
              {Object.values(porLinea).some(x => x === 'pendiente' || x === 'rechazar') && <p className="font-bold">{Object.values(porLinea).filter(x => x === 'pendiente').length} pendiente(s) por cotizar · {Object.values(porLinea).filter(x => x === 'rechazar').length} rechazada(s)</p>}
              {Object.values(porLinea).includes('rechazar') && <input className="campo-texto" aria-label="Motivo del rechazo" placeholder="Motivo del rechazo (ej. ya no hace falta, nadie lo tiene)" value={motivoRechazo} onChange={e => setMotivoRechazo(e.target.value)} />}
              <div className="flex flex-wrap gap-3">{cots.filter(x => Object.values(porLinea).includes(x.id)).map(x => { const ls = lineas.filter(l => porLinea[l.id] === x.id); const sub = ls.reduce((a, l) => a + Number(precio(x.id, l.id) || 0) * Number(l.cantidad), 0)
                return <span key={x.id}><b>{x.proveedores?.nombre}</b>: {ls.length} línea(s) · {fM(sub * (1 + Number(x.iva_pct) / 100))}</span> })}
                <b>Total: {fM(cots.reduce((a, x) => a + lineas.filter(l => porLinea[l.id] === x.id).reduce((b, l) => b + Number(precio(x.id, l.id) || 0) * Number(l.cantidad), 0) * (1 + Number(x.iva_pct) / 100), 0))}</b></div>
              <div className="flex gap-2"><button type="button" className="btn-verde !py-1" onClick={async () => {
                if (lineas.some(l => !porLinea[l.id])) { toast('Falta elegir', 'Hay líneas sin proveedor.', 'alerta'); return }
                if (!lineas.some(l => !['pendiente', 'rechazar'].includes(porLinea[l.id]))) { toast('Falta elegir', 'Elija proveedor para al menos una línea.', 'alerta'); return }
                if (Object.values(porLinea).includes('rechazar') && motivoRechazo.trim().length < 3) { toast('Falta el motivo', 'Escriba por qué se rechaza.', 'alerta'); return }
                try { const r = await accion('adjudicar_parcial', { p_solicitud: c.id, p_asignacion: lineas.map(l => ['pendiente', 'rechazar'].includes(porLinea[l.id]) ? { linea_id: l.id, accion: porLinea[l.id], motivo: motivoRechazo } : { linea_id: l.id, cotizacion_id: porLinea[l.id] }), p_comentario: null }) as R
                  toast(r.estado === 'por_aprobar' ? 'Enviado a aprobación del maestro' : 'Compras aprobadas', [...(r.solicitudes || []).map((x: R) => `${x.numero}: ${x.proveedor} ${fM(x.total)}`), ...(r.pendiente ? [`Pendiente por cotizar: ${r.pendiente} (${r.lineas_pendientes} línea(s))`] : []), ...(r.lineas_rechazadas ? [`${r.lineas_rechazadas} rechazada(s)`] : [])].join(' · ') || undefined)
                  setPorLinea(null); await cargar() } catch (x) { toast('No se pudo', (x as Error).message, 'alerta') } }}>Adjudicar</button>
                <button type="button" className="btn-gris !py-1" onClick={() => setPorLinea(null)}>Cancelar</button></div>
            </div>}
        </div>}
        {P.compras && cots.length > 0 && editable && <p className="text-[11px] text-slate-500">Al elegir: hasta <b>$500</b> queda aprobada por usted; por encima, pasa al maestro para su aprobación.</p>}
      </Bloque>}

      {/* APROBACIÓN */}
      <Bloque n={3} titulo="Aprobación">
        {c.estado === 'por_aprobar' ? <div className="space-y-2">
          <Aviso tipo="alerta">Supera el límite de compras: <b>{P.precios && c.total_propuesto != null ? fM(c.total_propuesto) : ''}</b> con <b>{c.proveedor}</b>. La debe aprobar el maestro.{c.comentario_aprobacion && <> Nota de compras: {c.comentario_aprobacion}</>}</Aviso>
          {P.maestro && <div className="flex gap-2"><button type="button" className="btn-verde" onClick={() => void hacer('resolver_aprobacion_compra', { p_id: c.id, p_aprobar: true, p_comentario: null }, 'Compra aprobada')}>Aprobar</button>
            <button type="button" className="btn-peligro" onClick={() => setModal({ devolver: true })}>Devolver a compras</button></div>}
        </div> : c.aprobado_en ? <p className="text-xs"><Pildora tipo="ok">APROBADA</Pildora> por <b>{c.aprobado_por_nombre}</b> ({c.aprobado_nivel === 'compras' ? 'compras, dentro del límite' : 'maestro'}) el {fechaHora(c.aprobado_en)}{P.precios && c.monto_aprobado != null && <> · <b>{fM(c.monto_aprobado)}</b> con {c.proveedor}</>}{c.comentario_aprobacion && <> · {c.comentario_aprobacion}</>}</p>
          : <p className="text-xs text-slate-400 italic">{c.comentario_aprobacion ? <span className="text-industrial-red not-italic font-semibold">{c.comentario_aprobacion}</span> : 'Pendiente: compras cotiza y elige.'}</p>}
      </Bloque>

      {/* OC ALPWIN */}
      {/* ENVÍO (reparación) */}
      {c.tipo === 'reparacion' && <Bloque n={4} titulo="Envío al proveedor" extra={recibe && c.estado !== 'facturado' && <button type="button" className="btn-gris !py-1 text-xs" onClick={() => setModal('envio')}><i className="fa-solid fa-truck-arrow-right" />{c.envio_fecha ? 'Corregir envío' : 'Registrar envío'}</button>}>
        {c.envio_fecha ? <p className="text-xs">Salió el <b>{fecha(c.envio_fecha)}</b>{c.envio_guia ? <> · guía <b>{c.envio_guia}</b></> : ''}. Al volver reparado se registra en Recepción y entra al kardex.</p>
          : <p className="text-xs text-slate-400 italic">El repuesto dañado todavía no sale hacia el proveedor. No sale del kardex: entra cuando vuelve reparado.</p>}
      </Bloque>}

      {/* FOTOS */}
      <div className="tarjeta p-4 grid sm:grid-cols-2 gap-4" data-fotos-compra>
        {c.tipo === 'reparacion' ? <>
          <Fotos titulo="Repuesto que se envía a reparar" tabla="compras_solicitudes" registro={c.id} categoria="envio" carpeta={c.numero} modulo="compras" puedeSubir={P.compras || P.bodega} />
          <Fotos titulo="Cómo vuelve reparado" tabla="compras_solicitudes" registro={c.id} categoria="retorno" carpeta={c.numero} modulo="compras" puedeSubir={P.compras || P.bodega} />
        </> : <Fotos titulo="Fotos de lo comprado (recepción, guía, factura)" tabla="compras_solicitudes" registro={c.id} categoria="compra" carpeta={c.numero} modulo="compras" puedeSubir={P.compras || P.bodega} />}
      </div>

      {/* RECEPCIONES */}
      <Bloque n={5} titulo="Recepción" extra={<span className="flex flex-wrap gap-1">
        {recibe && ['aprobado', 'ordenado', 'recibido_parcial'].includes(c.estado) && <button type="button" className="btn-rojo !py-1 text-xs" onClick={() => setModal('recepcion')}><i className="fa-solid fa-truck-ramp-box" />Registrar recepción</button>}
        {P.compras && c.estado === 'recibido_parcial' && <button type="button" className="btn-gris !py-1 text-xs" onClick={() => { const m = prompt('¿Por qué no va a llegar lo pendiente? (ej. el proveedor no tiene más stock)'); if (m) void hacer('cerrar_pendiente_compra', { p_id: c.id, p_motivo: m }, 'Pendiente cerrado', 'La compra queda recibida con lo que llegó y el monto baja a eso.') }}><i className="fa-solid fa-ban" />Cerrar lo pendiente</button>}
        {(P.compras || P.maestro) && ['aprobado', 'ordenado', 'recibido_parcial'].includes(c.estado) && <button type="button" data-ingreso-manual className="btn-gris !py-1 text-xs" onClick={() => { const m = prompt('Bodega ya ingresó esto a mano al kardex (Movimientos). Se cierra la SC como recibida SIN volver a sumar al kardex.\n\nEscriba el motivo o referencia (ej. ingreso manual del 10/12):'); if (m) void hacer('cerrar_compra_ingreso_manual', { p_id: c.id, p_motivo: m }, 'Compra cerrada', 'Quedó recibida. El kardex no se tocó (ya estaba ingresado a mano).') }}><i className="fa-solid fa-box-archive" />Ya ingresó a mano en bodega</button>}
        {recibe && ['recibido_parcial', 'recibido', 'facturado'].includes(c.estado) && <button type="button" className="btn-gris !py-1 text-xs" onClick={() => setModal('devolucion')}><i className="fa-solid fa-rotate-left" />Devolver al proveedor</button>}
      </span>}>
        {!recs.length ? <p className="text-xs text-slate-400 italic">{['solicitado', 'cotizando', 'por_aprobar'].includes(c.estado) ? 'Se recibe después de aprobar.' : 'Nada recibido todavía.'}</p> : recs.map(r => (
          <div key={r.id} className={'border border-slate-200 rounded-xl p-3 text-xs space-y-1 ' + (r.anulado ? 'opacity-50' : '')}>
            <div className="flex flex-wrap items-center gap-2"><b>{fecha(r.fecha)}</b>{r.documento && <span>Doc. {r.documento}</span>}{r.e2 && <span>E2 {r.e2}</span>}{r.ingreso_manual && <Pildora tipo="alerta">INGRESO MANUAL EN BODEGA · no movió el kardex</Pildora>}{r.anulado && <Pildora tipo="mal">ANULADA · {r.anulado_motivo}</Pildora>}
              <span className="flex-1" />{!r.anulado && recibe && <BotonAnular texto="Anular recepción" onAnular={async m => { await hacer('anular_recepcion_compra', { p_id: r.id, p_motivo: m }, 'Recepción anulada', 'Las entradas del kardex de esa recepción quedaron anuladas.') }} />}</div>
            {ritems.filter(i => i.recepcion_id === r.id).map(i => { const l = lineas.find(x => x.id === i.linea_id); return <p key={i.id} data-item-recibido={l?.descripcion}>{fN(i.cantidad)} {l?.unidad} · {l?.descripcion}{i.movimiento_id && <span className="text-emerald-700"> · entrada en el kardex</span>}{i.soldadura_movimiento_id && <span className="text-orange-600"> · entrada en la bodega de soldadura</span>}
              {(i.documento || r.documento) && <span className="ml-1 inline-block px-1.5 rounded bg-slate-100 text-slate-700 font-bold" data-doc-item>{i.documento ? `${nombreDoc(i.documento_tipo)} ${i.documento}` : `Doc. ${r.documento}`}</span>}
              {!r.anulado && recibe && <button type="button" className="ml-1 text-industrial-blue hover:underline text-[11px]" data-cambiar-doc onClick={() => {
                const t = prompt('Tipo de documento: escriba 1 = Nota de entrega, 2 = Guía de remisión, 3 = Factura, 4 = Liquidación, 5 = Otro', String(Math.max(1, TIPOS_DOC.findIndex(x => x[0] === i.documento_tipo) + 1)))
                const tipo = TIPOS_DOC[Number(t) - 1]?.[0]; if (!tipo) return
                const n = prompt(`Número de la ${nombreDoc(tipo).toLowerCase()}:`, i.documento || ''); if (!n) return
                void hacer('documento_item_recepcion', { p_id: i.id, p_tipo: tipo, p_numero: n }, 'Documento guardado', `${nombreDoc(tipo)} ${n}`)
              }}><i className="fa-solid fa-pen" /> documento</button>}</p> })}
            {r.observacion && <p className="text-slate-500">{r.observacion}</p>}
          </div>))}
        {c.estado === 'recibido_parcial' && <p className="text-[11px] text-amber-700">Falta llegar una parte: queda <b>pendiente</b> hasta que llegue. Si el proveedor ya no lo va a entregar, compras toca <b>Cerrar lo pendiente</b>.</p>}
        {devs.length > 0 && <div className="space-y-1" data-devoluciones><p className="text-[11px] font-bold uppercase text-slate-500">Devoluciones al proveedor</p>
          {devs.map(x => { const l = lineas.find(y => y.id === x.linea_id); return <div key={x.id} className={'border border-amber-200 bg-amber-50 rounded-xl p-2 text-xs flex flex-wrap items-center gap-2 ' + (x.anulado ? 'opacity-50' : '')}>
            <b>{fecha(x.fecha)}</b><span>{fN(x.cantidad)} {l?.unidad} · {l?.descripcion}</span><span className="text-slate-500">{x.motivo}</span>
            <Pildora tipo={x.tipo === 'reposicion' ? 'info' : 'alerta'}>{x.tipo === 'reposicion' ? 'Lo repone' : `Nota de crédito${P.precios ? ` · ${fM(x.valor)}` : ''}`}</Pildora>
            {x.movimiento_id && <span className="text-emerald-700">salió del kardex</span>}{x.documento && <span>Doc. {x.documento}</span>}
            {x.tipo === 'nota_credito' && (x.nota_credito_numero ? <span>NC <b>{x.nota_credito_numero}</b></span> : P.compras && <button type="button" className="btn-gris !py-0.5 !px-2" onClick={() => { const n = prompt('Número de la nota de crédito del proveedor:'); if (n) void hacer('nota_credito_devolucion', { p_id: x.id, p_numero: n, p_fecha: hoyISO() }, 'Nota de crédito registrada') }}>Registrar NC</button>)}
          </div> })}</div>}
      </Bloque>

      {/* FACTURA */}
      <Bloque n={6} titulo="Factura y OC de Alpwin" extra={P.compras && ['aprobado', 'ordenado', 'recibido_parcial', 'recibido', 'facturado'].includes(c.estado) && <button type="button" className="btn-rojo !py-1 text-xs" onClick={() => setModal('factura')}><i className="fa-solid fa-file-invoice-dollar" />{c.factura_numero ? 'Corregir factura' : 'Registrar factura'}</button>}>
        {invs.filter(i => i.factura_estado === 'por_revisar').map(i => (
          <div key={i.id} className="border-2 border-amber-300 bg-amber-50 rounded-xl p-3 text-xs space-y-2" data-factura-proveedor>
            <p><b>{i.proveedores?.nombre}</b> subió su factura <b>{i.factura_numero}</b>{i.factura_fecha ? ` del ${fecha(i.factura_fecha)}` : ''} por <b>{fM(i.factura_valor)}</b>{i.factura_xml ? ' (con XML)' : ''}. <AdjuntosFactura invitacion={i.id} /></p>
            {P.compras && <div className="flex flex-wrap gap-2 items-center"><input className="campo-texto w-48 !py-1" placeholder="N.º de OC de Alpwin" value={ocProv} onChange={e => setOcProv(e.target.value)} />
              <button type="button" className="btn-verde !py-1" onClick={() => void hacer('resolver_factura_proveedor', { p_invitacion: i.id, p_aceptar: true, p_comentario: null, p_oc: ocProv || null }, 'Factura aceptada')}>Aceptar factura</button>
              <button type="button" className="btn-gris !py-1" onClick={() => { const m = prompt('¿Por qué se rechaza? (lo verá el proveedor)'); if (m) void hacer('resolver_factura_proveedor', { p_invitacion: i.id, p_aceptar: false, p_comentario: m, p_oc: null }, 'Factura rechazada') }}>Rechazar</button></div>}
          </div>))}
        {c.oc_numero && <p className="text-xs">OC de Alpwin <b className="font-mono">{c.oc_numero}</b></p>}
        {invs.filter(i => i.factura_estado === 'aceptada').map(i => <p key={i.id} className="text-xs"><AdjuntosFactura invitacion={i.id} antes={`Factura que subió ${i.proveedores?.nombre || 'el proveedor'}:`} /></p>)}
        {c.factura_numero ? <p className="text-xs">Factura <b>{c.factura_numero}</b> del {fecha(c.factura_fecha)}{P.precios && c.factura_valor != null && <> · <b>{fM(c.factura_valor)}</b>{c.monto_aprobado != null && Number(c.factura_valor) > Number(c.monto_aprobado) && <> <Pildora tipo="alerta">+{fM(Number(c.factura_valor) - Number(c.monto_aprobado))} sobre lo aprobado</Pildora></>}</>}</p>
          : <p className="text-xs text-slate-400 italic">Sin factura registrada. Se puede cargar el XML de la factura electrónica y escribir aquí la OC de Alpwin.</p>}
        {c.factura_clave_acceso && <p className="text-[11px] text-slate-500">Clave de acceso {c.factura_clave_acceso}{c.factura_ruc ? ` · RUC ${c.factura_ruc}` : ''}</p>}
      </Bloque>

      {['solicitado', 'cotizando', 'por_aprobar', 'aprobado', 'ordenado'].includes(c.estado) && (P.compras || P.jefe || c.creado_por === perfil?.id) && !recs.some(r => !r.anulado) &&
        <div className="flex justify-end"><BotonAnular texto="Anular solicitud" onAnular={async m => { if (await hacer('anular_solicitud_compra', { p_id: c.id, p_motivo: m }, 'Solicitud anulada')) history.back() }} /></div>}

      {modal === 'devolucion' && <ModalDevolucion c={c} lineas={lineas} onCerrar={() => setModal(null)} onListo={async (r: R) => { setModal(null); toast('Devolución registrada', r.estado === 'recibido_parcial' ? 'Queda pendiente hasta que el proveedor lo reponga.' : 'Se descontará con la nota de crédito.'); await cargar() }} />}
      {modal === 'editar' && <ModalSolicitud inicial={{ c, lineas }} onCerrar={() => setModal(null)} onGuardado={() => { toast('Solicitud actualizada'); void cargar() }} />}
      {(modal === 'cotizacion' || (modal && typeof modal === 'object' && 'cot' in modal)) && <ModalCotizacion sol={c.id} lineas={lineas} cot={modal !== 'cotizacion' ? (modal as R).cot : null} items={items} onCerrar={() => setModal(null)} onGuardado={async () => { toast('Cotización guardada'); await cargar() }} />}
      {modal === 'envio' && <ModalSimple titulo="Envío del repuesto al proveedor" campos={[['fecha', 'Fecha de envío', 'date', c.envio_fecha || hoyISO()], ['guia', 'Guía o documento de salida', 'text', c.envio_guia || '']]}
        onCerrar={() => setModal(null)} onGuardar={v => hacer('registrar_envio_compra', { p_id: c.id, p_fecha: v.fecha || null, p_guia: v.guia, p_proveedor: null }, 'Envío registrado')} />}
      {modal === 'factura' && <ModalFactura c={c} onCerrar={() => setModal(null)} onGuardar={p => hacer('registrar_factura_compra', { p_id: c.id, p }, 'Factura registrada')} />}
      {modal === 'invitar' && <ModalInvitar sol={c.id} lineas={lineas} ya={[]} yaInv={Object.fromEntries(invs.map(i => [i.proveedor_id, { tipos: i.tipos ?? null, lineas: i.lineas ?? null }]))} onCerrar={() => setModal(null)} onGuardado={async n => { toast('Invitaciones enviadas', `${n} proveedor(es) la verán en su portal.`); await cargar() }} />}
      {modal && typeof modal === 'object' && 'devolver' in modal && <ModalSimple titulo="Devolver a compras" campos={[['motivo', 'Por qué la devuelve (otra cotización, no se compra, etc.)', 'text', '']]}
        onCerrar={() => setModal(null)} onGuardar={v => hacer('resolver_aprobacion_compra', { p_id: c.id, p_aprobar: false, p_comentario: v.motivo }, 'Devuelta a compras')} />}
      {modal === 'recepcion' && <ModalRecepcion sol={c.id} lineas={lineas} onCerrar={() => setModal(null)} onGuardado={async r => { toast('Recepción registrada', `${r.entradas_kardex} entrada(s) en el kardex.`); await cargar() }} />}
    </section>
  )
}

function Bloque({ n, titulo, extra, children }: { n: number; titulo: string; extra?: React.ReactNode; children: React.ReactNode }) {
  return (
    <div className="tarjeta p-4 space-y-3" data-bloque={n}>
      <div className="flex items-center gap-2"><span className="w-6 h-6 rounded-full bg-industrial-navy text-white text-[11px] font-black flex items-center justify-center">{n}</span><h3 className="font-extrabold text-industrial-navy text-sm">{titulo}</h3><span className="flex-1" />{extra}</div>
      {children}
    </div>
  )
}
function Tabla({ cab, filas, num = [] }: { cab: string[]; filas: React.ReactNode[][]; num?: number[] }) {
  return (
    <div className="overflow-x-auto"><table className="w-full text-xs">
      <thead className="bg-slate-50 text-[10px] uppercase text-slate-500"><tr>{cab.map((h, i) => <th key={i} className={'p-2 ' + (num.includes(i) ? 'text-right' : 'text-left')}>{h}</th>)}</tr></thead>
      <tbody className="divide-y divide-slate-100">{filas.map((f, j) => <tr key={j}>{f.map((c, i) => <td key={i} className={'p-2 ' + (num.includes(i) ? 'text-right' : '')}>{c}</td>)}</tr>)}</tbody>
    </table></div>
  )
}

function ModalSimple({ titulo, campos, onCerrar, onGuardar }: { titulo: string; campos: [string, string, 'text' | 'date' | 'num', string][]; onCerrar: () => void; onGuardar: (v: Record<string, string>) => Promise<boolean> }) {
  const [v, setV] = useState<Record<string, string>>(Object.fromEntries(campos.map(c => [c[0], c[3]])))
  const [ocupado, setOcupado] = useState(false)
  return (
    <Modal titulo={titulo} icono="fa-pen" onCerrar={onCerrar} pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button>
      <button type="button" className="btn-rojo" disabled={ocupado} onClick={async () => { setOcupado(true); if (await onGuardar(v)) onCerrar(); setOcupado(false) }}>Guardar</button></>}>
      {campos.map(([k, n, t]) => <Campo key={k} etiqueta={n}><input className="campo-texto" type={t === 'date' ? 'date' : 'text'} inputMode={t === 'num' ? 'decimal' : undefined} value={v[k]} onChange={e => setV({ ...v, [k]: e.target.value })} /></Campo>)}
    </Modal>
  )
}

function ModalCotizacion({ sol, lineas, cot, items, onCerrar, onGuardado }: { sol: string; lineas: LineaCompra[]; cot: R | null; items: R[]; onCerrar: () => void; onGuardado: () => Promise<void> }) {
  const msg = useMensaje()
  const [v, setV] = useState({ proveedor_id: cot?.proveedor_id || '', referencia: cot?.referencia || '', plazo: cot?.plazo_entrega_dias != null ? String(cot.plazo_entrega_dias) : '', iva: cot ? String(cot.iva_pct) : '15', observacion: cot?.observacion || '' })
  const [precios, setPrecios] = useState<Record<string, string>>(() => Object.fromEntries(lineas.map(l => [l.id, cot ? String(items.find(i => i.cotizacion_id === cot.id && i.linea_id === l.id)?.precio_unitario ?? '') : ''])))
  // Si al pedir se eligió proveedor (ej. reparaciones), se propone
  useEffect(() => { if (!cot) supabase.from('compras_solicitudes').select('proveedor_id').eq('id', sol).single().then(r => { const pid = (r.data as R)?.proveedor_id; if (pid) setV(x => x.proveedor_id ? x : { ...x, proveedor_id: pid }) }) }, [])
  const sub = lineas.reduce((a, l) => a + (pNum(precios[l.id]) || 0) * Number(l.cantidad), 0), tot = sub * (1 + (pNum(v.iva) || 0) / 100)
  async function guardar() {
    msg.limpiar()
    try {
      await accion('guardar_cotizacion_compra', { p: { id: cot?.id || null, solicitud_id: sol, proveedor_id: v.proveedor_id, referencia: v.referencia, plazo_entrega_dias: v.plazo || null, iva_pct: v.iva, observacion: v.observacion,
        precios: lineas.map(l => ({ linea_id: l.id, precio_unitario: precios[l.id] ? String(pNum(precios[l.id])) : null })) } })
      await onGuardado(); onCerrar()
    } catch (e) { msg.mal((e as Error).message) }
  }
  return (
    <Modal titulo={cot ? 'Editar cotización' : 'Agregar cotización'} icono="fa-file-invoice" ancho="max-w-2xl" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" onClick={() => void guardar()}>Guardar</button></>}>
      <div className="grid grid-cols-2 gap-3">
        <Campo etiqueta="Proveedor"><SelectorProveedor valor={v.proveedor_id} onChange={id => setV({ ...v, proveedor_id: id })} /></Campo>
        <Campo etiqueta="N.º de cotización / referencia"><input className="campo-texto" value={v.referencia} onChange={e => setV({ ...v, referencia: e.target.value })} /></Campo>
        <Campo etiqueta="Plazo de entrega (días)"><input className="campo-texto" inputMode="numeric" value={v.plazo} onChange={e => setV({ ...v, plazo: e.target.value })} /></Campo>
        <Campo etiqueta="IVA %"><input className="campo-texto" inputMode="decimal" value={v.iva} onChange={e => setV({ ...v, iva: e.target.value })} /></Campo>
      </div>
      <p className="text-[11px] text-slate-500">Los proveedores se agregan en Maestros → Proveedores.</p>
      <table className="w-full text-xs"><thead className="text-[10px] uppercase text-slate-500"><tr><th className="text-left py-1">Línea</th><th className="text-right">Cantidad</th><th className="text-right">Precio unitario (sin IVA)</th><th className="text-right">Total</th></tr></thead>
        <tbody>{lineas.map(l => <tr key={l.id} className="border-t border-slate-100"><td className="py-1.5">{l.descripcion}</td><td className="text-right">{fN(l.cantidad)} {l.unidad}</td>
          <td className="text-right"><input aria-label={`Precio ${l.descripcion}`} className="campo-texto w-28 text-right !py-1 inline-block" inputMode="decimal" value={precios[l.id]} onChange={e => setPrecios({ ...precios, [l.id]: e.target.value })} /></td>
          <td className="text-right">{fM((pNum(precios[l.id]) || 0) * Number(l.cantidad))}</td></tr>)}</tbody>
        <tfoot><tr className="font-bold"><td colSpan={3} className="text-right py-1">Subtotal {fM(sub)} · Total con IVA</td><td className="text-right">{fM(tot)}</td></tr></tfoot></table>
      <Campo etiqueta="Observación"><input className="campo-texto" value={v.observacion} onChange={e => setV({ ...v, observacion: e.target.value })} /></Campo>
      {msg.vista}
    </Modal>
  )
}

function ModalRecepcion({ sol, lineas, onCerrar, onGuardado }: { sol: string; lineas: LineaCompra[]; onCerrar: () => void; onGuardado: (r: R) => Promise<void> }) {
  const msg = useMensaje()
  const { tiene } = useSesion()
  const pend = lineas.filter(l => Number(l.pendiente) > 0)
  const [v, setV] = useState({ fecha: hoyISO(), documento_tipo: 'factura', documento: '', e2: '', observacion: '', costo: false })
  // 128: documento por ítem (si queda vacío, va el general de arriba)
  const [docs, setDocs] = useState<Record<string, { tipo: string; numero: string }>>({})
  const docDe = (id: string) => docs[id] || { tipo: v.documento_tipo, numero: '' }
  const [cant, setCant] = useState<Record<string, string>>(() => Object.fromEntries(pend.map(l => [l.id, String(l.pendiente)])))
  // Visto "Llegó" por ítem: lo que no se marca no se recibe ahora (queda pendiente)
  const [llego, setLlego] = useState<Record<string, boolean>>(() => Object.fromEntries(pend.map(l => [l.id, true])))
  const [ocupado, setOcupado] = useState(false)
  const marcarTodo = (si: boolean) => setLlego(Object.fromEntries(pend.map(l => [l.id, si])))
  const nLlego = pend.filter(l => llego[l.id] && (pNum(cant[l.id]) || 0) > 0).length
  async function guardar() {
    msg.limpiar()
    if (!nLlego) { msg.mal('Marque con visto al menos un ítem que llegó (con su cantidad).'); return }
    setOcupado(true)
    try {
      const items = pend.filter(l => llego[l.id] && (pNum(cant[l.id]) || 0) > 0)
      const r = await accion('recibir_compra', { p: { solicitud_id: sol, fecha: v.fecha, documento_tipo: v.documento_tipo, documento: v.documento, e2: v.e2, observacion: v.observacion, actualizar_costo: v.costo,
        items: items.map(l => ({ linea_id: l.id, cantidad: String(pNum(cant[l.id])), ...(docDe(l.id).numero.trim() ? { documento_tipo: docDe(l.id).tipo, documento: docDe(l.id).numero.trim() } : { documento_tipo: v.documento_tipo }) })) } })
      await onGuardado(r); onCerrar()
    } catch (e) { msg.mal((e as Error).message) } finally { setOcupado(false) }
  }
  return (
    <Modal titulo="Registrar recepción" icono="fa-truck-ramp-box" ancho="max-w-4xl" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" disabled={ocupado} onClick={() => void guardar()}>Recibir</button></>}>
      <div className="grid grid-cols-3 gap-3">
        <Campo etiqueta="Fecha"><input type="date" className="campo-texto" max={hoyISO()} value={v.fecha} onChange={e => setV({ ...v, fecha: e.target.value })} /></Campo>
        <Campo etiqueta="Documento general (si todo llega con el mismo)"><SelectorDoc etiqueta="general" tipo={v.documento_tipo} numero={v.documento} onTipo={t => setV({ ...v, documento_tipo: t })} onNumero={n => setV({ ...v, documento: n })} /></Campo>
        <Campo etiqueta="E2 (Alpwin)"><input className="campo-texto" value={v.e2} onChange={e => setV({ ...v, e2: e.target.value })} /></Campo>
      </div>
      <div className="flex items-center gap-2 text-xs"><span className="font-bold text-slate-600">¿Qué llegó?</span>
        <button type="button" className="btn-gris !py-0.5 !px-2 text-[11px]" onClick={() => marcarTodo(true)}>Todo</button>
        <button type="button" className="btn-gris !py-0.5 !px-2 text-[11px]" onClick={() => marcarTodo(false)}>Nada</button>
        <span className="text-slate-500">{nLlego} de {pend.length} ítem(s) llegan ahora</span></div>
      <table className="w-full text-xs"><thead className="text-[10px] uppercase text-slate-500"><tr><th className="w-14 text-left py-1">Llegó</th><th className="text-left py-1">Línea</th><th className="text-right">Pendiente</th><th className="text-right">Llega ahora</th><th className="text-left pl-2">Documento de este artículo</th></tr></thead>
        <tbody>{pend.map(l => <tr key={l.id} data-recibir={l.descripcion} className={'border-t border-slate-100 ' + (llego[l.id] ? '' : 'opacity-60')}>
          <td><input type="checkbox" className="w-5 h-5 accent-industrial-blue" aria-label={`Llegó ${l.descripcion}`} checked={!!llego[l.id]} onChange={e => setLlego({ ...llego, [l.id]: e.target.checked })} /></td>
          <td className="py-1.5">{l.descripcion}{l.soldadura_articulo_id ? <span className="text-orange-600 text-[10px] block">entra a la bodega de soldadura</span> : l.articulo_id && <span className="text-emerald-700 text-[10px] block">entra al kardex</span>}</td><td className="text-right">{fN(l.pendiente)} {l.unidad}</td>
          <td className="text-right">{llego[l.id] ? <input aria-label={`Cantidad ${l.descripcion}`} className="campo-texto w-24 text-right !py-1 inline-block" inputMode="decimal" value={cant[l.id]} onChange={e => setCant({ ...cant, [l.id]: e.target.value })} /> : <span className="text-amber-700 font-bold">No llegó · sigue pendiente</span>}</td>
          <td className="pl-2">{llego[l.id] && <SelectorDoc etiqueta={l.descripcion} tipo={docDe(l.id).tipo} numero={docDe(l.id).numero} placeholder={v.documento ? `igual: ${v.documento}` : 'N.º'}
            onTipo={t => setDocs({ ...docs, [l.id]: { ...docDe(l.id), tipo: t } })} onNumero={n => setDocs({ ...docs, [l.id]: { ...docDe(l.id), numero: n } })} />}</td></tr>)}</tbody></table>
      <p className="text-[11px] text-slate-500">Cada artículo puede llegar con un documento distinto (nota de entrega, guía de remisión, factura…): escríbalo en su fila. Si lo deja vacío, va el documento general de arriba. Quite el visto a lo que no llegó. Si de un ítem llega solo una parte, ponga esa cantidad. Lo que falta queda pendiente y la compra queda “Recibido parcial” hasta completar.</p>
      {tiene('ver_costos') && <label className="flex items-center gap-2 text-xs"><input type="checkbox" checked={v.costo} onChange={e => setV({ ...v, costo: e.target.checked })} />Actualizar el costo del kardex con el precio de esta compra</label>}
      <Campo etiqueta="Observación"><input className="campo-texto" value={v.observacion} onChange={e => setV({ ...v, observacion: e.target.value })} /></Campo>
      {msg.vista}
    </Modal>
  )
}

function ModalFactura({ c, onCerrar, onGuardar }: { c: R; onCerrar: () => void; onGuardar: (p: R) => Promise<boolean> }) {
  const msg = useMensaje()
  const [v, setV] = useState({ numero: c.factura_numero || '', fecha: c.factura_fecha || hoyISO(), valor: c.factura_valor != null ? String(c.factura_valor) : '', oc_numero: c.oc_numero || '' })
  const [xml, setXml] = useState<DatosFactura | null>(null)
  const [ocupado, setOcupado] = useState(false)
  async function cargarXml(f?: File) {
    if (!f) return
    msg.limpiar()
    try { const d = leerXmlFactura(await leerArchivoTexto(f)); setXml(d); setV({ ...v, numero: d.numero, fecha: d.fecha || v.fecha, valor: String(d.total) }) } catch (e) { msg.mal((e as Error).message) }
  }
  return (
    <Modal titulo="Factura del proveedor y OC de Alpwin" icono="fa-file-invoice-dollar" onCerrar={onCerrar} pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button>
      <button type="button" className="btn-rojo" disabled={ocupado} onClick={async () => { setOcupado(true); if (await onGuardar({ ...v, valor: String(pNum(v.valor) ?? ''), xml: xml?.xml || null, ruc: xml?.ruc || null, clave_acceso: xml?.claveAcceso || null })) onCerrar(); setOcupado(false) }}>Guardar</button></>}>
      <Campo etiqueta="XML de la factura electrónica (opcional)" ayuda="Lee solo el número, la fecha, el total, el RUC y la clave de acceso.">
        <input type="file" accept=".xml,text/xml,application/xml" aria-label="XML de la factura" className="campo-texto" onChange={e => void cargarXml(e.target.files?.[0])} /></Campo>
      {xml && <p className="text-xs bg-emerald-50 border border-emerald-200 rounded-xl p-2" data-xml-leido>XML leído: <b>{xml.razonSocial}</b> · RUC {xml.ruc} · factura {xml.numero} · {fM(xml.total)}</p>}
      <div className="grid grid-cols-2 gap-3">
        <Campo etiqueta="N.º de factura"><input className="campo-texto" value={v.numero} onChange={e => setV({ ...v, numero: e.target.value })} /></Campo>
        <Campo etiqueta="Fecha"><input type="date" className="campo-texto" value={v.fecha} onChange={e => setV({ ...v, fecha: e.target.value })} /></Campo>
        <Campo etiqueta="Valor total (con IVA)"><input className="campo-texto" inputMode="decimal" value={v.valor} onChange={e => setV({ ...v, valor: e.target.value })} /></Campo>
        <Campo etiqueta="N.º de OC de Alpwin"><input className="campo-texto" value={v.oc_numero} onChange={e => setV({ ...v, oc_numero: e.target.value })} /></Campo>
      </div>
      {msg.vista}
    </Modal>
  )
}

type InvitacionPrev = { tipos: string[] | null; lineas: string[] | null }
function ModalInvitar({ sol, tercero, lineas, ya, yaInv, onCerrar, onGuardado }: { sol?: string; tercero?: string; lineas?: LineaCompra[]; ya: string[]; yaInv?: Record<string, InvitacionPrev>; onCerrar: () => void; onGuardado: (n: number) => Promise<void> }) {
  const msg = useMensaje()
  const [provs, setProvs] = useState<ProveedorInvitable[]>([])
  const [sel, setSel] = useState<Set<string>>(new Set())
  const [v, setV] = useState({ mensaje: '', limite: '' })
  const [q, setQ] = useState('')
  // Líneas de la SC: compras marca con visto cuáles va a cotizar este proveedor (los tipos sirven para marcar de a grupos)
  const ls = lineas || []
  const tiposSC = [...new Set(ls.map(l => l.tipo || '').filter(Boolean))]
  const [selL, setSelL] = useState<Set<string>>(() => new Set(ls.filter(l => !tiposSC.length || l.tipo === tiposSC[0]).map(l => l.id)))
  const tipos = [...new Set(ls.filter(l => selL.has(l.id)).map(l => l.tipo || ''))].filter(Boolean)
  const [todos, setTodos] = useState(false)
  const porTipo = ls.length > 0
  const vendeAlgo = (p: ProveedorInvitable) => !p.vende?.length || p.vende.some(t => tipos.includes(t))
  const yaInvitado = (id: string) => {
    if (ya.includes(id)) return true
    const i = yaInv?.[id]; if (!i) return false
    return ls.filter(l => selL.has(l.id)).every(l => (!i.tipos || i.tipos.includes(l.tipo || '')) && (!i.lineas || i.lineas.includes(l.id)))
  }
  // Buscador: por nombre, nombre comercial, RUC o tipo (sin importar tildes, mayúsculas ni puntos)
  const limpio = (x: unknown) => String(x ?? '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toUpperCase().replace(/[^A-Z0-9 ]/g, '')
  const palabras = limpio(q).split(/\s+/).filter(Boolean)
  const vis = provs.filter(p => (!porTipo || todos || vendeAlgo(p)) && (!palabras.length || palabras.every(w => limpio(`${p.nombre} ${p.nombre_comercial || ''} ${p.ruc || ''} ${p.tipo || ''} ${(p.vende || []).map(nombreTipoCompra).join(' ')}`).includes(w))))
  const marcar = (id: string, si: boolean) => { const s = new Set(sel); if (si) s.add(id); else s.delete(id); setSel(s) }
  const delTipo = (t: string) => ls.filter(l => l.tipo === t)
  const tipoCompleto = (t: string) => delTipo(t).every(l => selL.has(l.id))
  const marcarTipo = (t: string) => { const s = new Set(selL), todo = tipoCompleto(t); for (const l of delTipo(t)) { if (todo) s.delete(l.id); else s.add(l.id) } setSelL(s) }
  const marcarLinea = (id: string, si: boolean) => { const s = new Set(selL); if (si) s.add(id); else s.delete(id); setSelL(s) }
  useEffect(() => { leerProveedores().then(setProvs).catch(() => setProvs([])) }, [])
  async function enviar() {
    if (porTipo && !selL.size) { msg.mal('Marque con visto las líneas que va a cotizar el proveedor.'); return }
    if (!sel.size) { msg.mal('Elija al menos un proveedor.'); return }
    const pLineas = porTipo && selL.size < ls.length ? [...selL] : null
    const r = await accion('invitar_proveedores', { p_solicitud: sol || null, p_tercero: tercero || null, p_proveedores: [...sel], p_mensaje: v.mensaje, p_fecha_limite: v.limite || null, p_lineas: pLineas }).catch(e => { msg.mal((e as Error).message); return null })
    if (r != null) { await onGuardado(Number(r)); onCerrar() }
  }
  return (
    <Modal titulo="Invitar proveedores a cotizar" icono="fa-paper-plane" onCerrar={onCerrar} pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" onClick={() => void enviar()}>Invitar</button></>}>
      <p className="text-xs text-slate-500">Los proveedores con usuario en el portal la verán y enviarán su proforma, que entra sola al cuadro comparativo.</p>
      {porTipo && <div className="space-y-1" data-tipos-invitar>
        <p className="etiqueta !mb-0">¿Qué líneas va a cotizar? (marque con visto)</p>
        {tiposSC.length > 1 && <div className="flex flex-wrap gap-1">{tiposSC.map(t => { const n = delTipo(t).length, c = tipoCompleto(t); return (
          <button key={t} type="button" data-tipo-invitar={t} aria-pressed={c} onClick={() => marcarTipo(t)} title={c ? 'Quitar todas' : 'Marcar todas'}
            className={'text-[11px] font-bold rounded-full px-2.5 py-1 border ' + (c ? 'bg-industrial-blue text-white border-industrial-blue' : 'bg-white text-slate-600 border-slate-300')}>
            {c && <i className="fa-solid fa-check mr-1" />}Todos los de {nombreTipoCompra(t).toLowerCase()} ({n})</button>) })}</div>}
        <div className="max-h-44 overflow-auto custom-scrollbar border border-slate-200 rounded-lg divide-y divide-slate-100">{ls.map(l => (
          <label key={l.id} data-linea-invitar={l.descripcion} className={'flex items-center gap-2 text-xs px-2 py-1.5 cursor-pointer ' + (selL.has(l.id) ? 'bg-blue-50' : '')}>
            <input type="checkbox" checked={selL.has(l.id)} onChange={e => marcarLinea(l.id, e.target.checked)} />
            <span className="flex-1">{l.descripcion}{l.vehiculo_codigo && <span className="text-slate-400"> · {l.vehiculo_codigo}</span>}</span><span className="text-slate-500 whitespace-nowrap">{fN(l.cantidad)} {l.unidad}</span>
            {l.tipo && <span className="text-[10px] font-bold uppercase text-industrial-blue whitespace-nowrap">{nombreTipoCompra(l.tipo)}</span>}</label>))}</div>
        <p className="text-[11px] text-slate-500">{selL.size} de {ls.length} línea(s). El proveedor verá y cotizará solo esas. Abajo salen los proveedores que venden eso y los que aún no tienen marcado qué venden.
          <label className="ml-2 inline-flex items-center gap-1"><input type="checkbox" checked={todos} onChange={e => setTodos(e.target.checked)} />Ver todos</label></p>
      </div>}
      <input className="campo-texto" autoFocus placeholder="Buscar proveedor por nombre, nombre comercial o RUC…" aria-label="Buscar proveedor a invitar" value={q} onChange={e => setQ(e.target.value)} />
      {sel.size > 0 && <div className="flex flex-wrap gap-1" data-invitados>{provs.filter(p => sel.has(p.id)).map(p => (
        <button key={p.id} type="button" onClick={() => marcar(p.id, false)} title="Quitar" className="bg-industrial-navy text-white text-[11px] font-bold rounded-full px-2.5 py-1">{nombreProveedor(p as ProveedorCorto)} <i className="fa-solid fa-xmark ml-1" /></button>))}</div>}
      <div className="max-h-60 overflow-auto custom-scrollbar space-y-1">{vis.map(p => { const y = yaInvitado(p.id); return (
        <label key={p.id} data-proveedor-invitar={p.nombre} className={'flex items-center gap-2 text-xs p-2 rounded-lg border ' + (y ? 'opacity-50' : 'border-slate-200')}>
          <input type="checkbox" disabled={y} checked={sel.has(p.id)} onChange={e => marcar(p.id, e.target.checked)} />
          <span className="flex-1">{nombreProveedor(p as ProveedorCorto)}{y && ' (ya invitado)'}
            {porTipo && <span className="block text-[10px] text-slate-400">{p.vende?.length ? `Vende: ${p.vende.map(nombreTipoCompra).join(', ')}` : 'Sin clasificar (no tiene marcado qué vende)'}</span>}</span>
          {p.ruc && <span className="text-[10px] text-slate-400 font-mono">{p.ruc}</span>}</label>) })}
        {!vis.length && <p className="text-xs text-slate-400 italic p-2">{q ? `Ningún proveedor coincide con “${q}”.` : 'Ningún proveedor vende eso. Marque “Ver todos” o indique qué vende cada uno en Maestros → Proveedores.'}</p>}</div>
      <p className="text-[11px] text-slate-400">{vis.length} de {provs.length} proveedores{sel.size ? ` · ${sel.size} elegido(s)` : ''}</p>
      <Campo etiqueta="Mensaje (opcional)"><input className="campo-texto" value={v.mensaje} onChange={e => setV({ ...v, mensaje: e.target.value })} /></Campo>
      <Campo etiqueta="Fecha límite (opcional)"><input type="date" className="campo-texto" value={v.limite} onChange={e => setV({ ...v, limite: e.target.value })} /></Campo>
      {msg.vista}
    </Modal>
  )
}
export { ModalInvitar }

function ModalDevolucion({ c, lineas, onCerrar, onListo }: { c: R; lineas: LineaCompra[]; onCerrar: () => void; onListo: (r: R) => Promise<void> }) {
  const msg = useMensaje()
  const [v, setV] = useState({ tipo: 'reposicion', motivo: '', documento: '', fecha: hoyISO() })
  const [cant, setCant] = useState<Record<string, string>>({})
  const [ocupado, setOcupado] = useState(false)
  const neto = (l: LineaCompra) => Number(l.recibido) - Number(l.devuelto || 0)
  async function guardar() {
    msg.limpiar(); setOcupado(true)
    try { const r = await accion('devolver_a_proveedor', { p: { ...v, solicitud_id: c.id, items: lineas.filter(l => pNum(cant[l.id] || '')).map(l => ({ linea_id: l.id, cantidad: pNum(cant[l.id]) })) } }); await onListo(r) }
    catch (e) { msg.mal((e as Error).message) } finally { setOcupado(false) }
  }
  return (
    <Modal titulo={`Devolver al proveedor · ${c.numero}`} icono="fa-rotate-left" ancho="max-w-2xl" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" disabled={ocupado} onClick={() => void guardar()}>Registrar devolución</button></>}>
      <p className="text-xs text-slate-500">Lo que se devuelve <b>sale del kardex</b> (si había entrado). Elija qué hace el proveedor:</p>
      <div className="grid sm:grid-cols-2 gap-2">
        {[['reposicion', 'Lo repone', 'Manda otro: la compra vuelve a quedar pendiente por recibir.'], ['nota_credito', 'Nota de crédito', 'No lo repone: se descuenta del pago (registre luego el número de la NC).']].map(([k, n, d]) =>
          <label key={k} className={'border rounded-xl p-3 text-xs cursor-pointer ' + (v.tipo === k ? 'border-industrial-blue bg-blue-50' : 'border-slate-200')}><input type="radio" className="mr-1" checked={v.tipo === k} onChange={() => setV({ ...v, tipo: k })} /><b>{n}</b><span className="block text-slate-500">{d}</span></label>)}
      </div>
      <table className="w-full text-xs"><thead className="text-[10px] uppercase text-slate-400"><tr><th className="text-left">Línea</th><th className="text-right">Recibido</th><th className="text-right">Devuelve</th></tr></thead>
        <tbody>{lineas.filter(l => neto(l) > 0).map(l => <tr key={l.id} className="border-t border-slate-100"><td className="py-1">{l.descripcion}</td><td className="text-right">{fN(neto(l))} {l.unidad}</td>
          <td className="text-right"><input aria-label={`Devuelve ${l.descripcion}`} className="campo-texto w-20 text-right !py-1 inline-block" inputMode="decimal" value={cant[l.id] || ''} onChange={e => setCant({ ...cant, [l.id]: e.target.value })} /></td></tr>)}</tbody></table>
      <div className="grid sm:grid-cols-3 gap-3">
        <div className="sm:col-span-2"><Campo etiqueta="Motivo"><input aria-label="Motivo de la devolución" className="campo-texto" placeholder="Ej. vino roto, no es la medida, sobró" value={v.motivo} onChange={e => setV({ ...v, motivo: e.target.value })} /></Campo></div>
        <Campo etiqueta="Fecha"><input type="date" className="campo-texto" max={hoyISO()} value={v.fecha} onChange={e => setV({ ...v, fecha: e.target.value })} /></Campo>
      </div>
      <Campo etiqueta="Guía o documento (opcional)"><input className="campo-texto" value={v.documento} onChange={e => setV({ ...v, documento: e.target.value })} /></Campo>
      {msg.vista}
    </Modal>
  )
}
