/* eslint-disable @typescript-eslint/no-explicit-any */
// Ventas de servicios de mantenimiento: cotizaciones con repuestos del kardex y trabajos del catálogo,
// precios con margen sobre el precio de venta, descuentos hasta el mínimo rentable (aprueba maestro o gerente),
// formato para facturación (la factura se emite en Alpwin) y tablero.
import { useEffect, useMemo, useState } from 'react'
import { Navigate, useNavigate, useParams } from 'react-router-dom'
import { useSesion } from '../lib/sesion'
import { supabase } from '../lib/supabase'
import { cargarCatalogos, type Catalogos } from '../lib/catalogos'
import { fecha, nombreTaller } from '../lib/formato'
import { fM, fN, norm, pNum } from '../lib/inventario'
import { rpc } from '../lib/personal'
import { datosHtml, esc, imprimirDocumento, seccionHtml, tablaHtml } from '../lib/imprimir'
import { Aviso, Campo, Cargando, Modal, Pildora, TituloSeccion, useMensaje, useToast } from '../components/ui'
import { ChipsFiltro } from '../components/TablaKardex'
import BuscadorVehiculo from '../components/BuscadorVehiculo'
import { ReporteVentas, TarifasVenta, leerTarifas } from './VentasTarifas'

type R = any
const EST: Record<string, [string, 'neutro' | 'alerta' | 'info' | 'ok' | 'mal' | 'marino']> = {
  borrador: ['Borrador', 'neutro'], por_aprobar: ['Descuento por aprobar', 'alerta'], enviada: ['Enviada al cliente', 'info'], vencida: ['Vencida', 'mal'],
  aceptada: ['Aceptada: por finalizar', 'marino'], rechazada: ['Rechazada', 'mal'], facturada: ['Facturada: por finalizar', 'marino'], finalizada: ['Finalizada', 'ok']
}
const PEST = [{ k: 'cotizaciones', n: 'Cotizaciones', i: 'fa-file-invoice-dollar' }, { k: 'tablero', n: 'Reporte de ventas', i: 'fa-chart-line' }, { k: 'tarifas', n: 'Tarifas por tipo de cliente', i: 'fa-tags' }, { k: 'precios', n: 'Líneas y márgenes', i: 'fa-percent' }]

export default function Ventas() {
  const { pestana } = useParams()
  const nav = useNavigate()
  const { tiene, perfil } = useSesion()
  if (!tiene('ventas') && !(perfil && ['maestro', 'gerente', 'supervisor'].includes(perfil.rol))) return <Aviso tipo="alerta">Ventas es para el usuario de ventas, el maestro y el gerente.</Aviso>
  const p = pestana || 'cotizaciones'
  if (!PEST.some(x => x.k === p)) return <Navigate to="/ventas" replace />
  return (
    <section className="space-y-5">
      <TituloSeccion icono="fa-hand-holding-dollar" titulo="Ventas de servicios de mantenimiento" subtitulo="Cotizaciones a clientes externos con repuestos del kardex y trabajos del catálogo. Repuestos: costo ÷ (1 − margen de la línea). Mano de obra: horas × precio de la hora de la tarifa del cliente. Descuentos hasta el mínimo rentable, aprobados por el maestro o el gerente." />
      <div className="bg-slate-100 p-1.5 rounded-2xl border border-slate-200 flex gap-1 w-fit max-w-full overflow-x-auto">
        {PEST.map(x => <button key={x.k} onClick={() => nav(x.k === 'cotizaciones' ? '/ventas' : `/ventas/${x.k}`)} className={'py-2 px-3 rounded-xl text-xs font-bold flex items-center gap-1.5 whitespace-nowrap ' + (x.k === p ? 'bg-industrial-navy text-white shadow-md' : 'text-slate-600 hover:bg-white')}><i className={`fa-solid ${x.i}`} />{x.n}</button>)}
      </div>
      {p === 'cotizaciones' ? <Cotizaciones /> : p === 'tablero' ? <ReporteVentas /> : p === 'tarifas' ? <TarifasVenta /> : <Lineas />}
    </section>
  )
}

// ======================================================================= Cotizaciones
function Cotizaciones() {
  const toast = useToast()
  const { tiene, perfil } = useSesion()
  const gerencia = !!perfil && ['maestro', 'gerente'].includes(perfil.rol)
  const [lista, setLista] = useState<R[] | null>(null)
  const [ver, setVer] = useState('abiertas')
  const [buscar, setBuscar] = useState('')
  const [editar, setEditar] = useState<R | null>(null)
  const [abierta, setAbierta] = useState<R | null>(null)
  const cargar = async () => { const r = await supabase.from('v_ventas_cotizaciones').select('*').eq('anulado', false).order('creado_en', { ascending: false }).limit(500); setLista((r.data || []) as R[]) }
  useEffect(() => { void cargar() }, [])
  if (!lista) return <Cargando />
  const q = norm(buscar)
  const porFinalizar = (c: R) => ['aceptada', 'facturada'].includes(c.estado)
  const vis = lista.filter(c => (ver === 'todas' || (ver === 'abiertas' ? !['finalizada', 'rechazada'].includes(c.estado) : ver === 'por_finalizar' ? porFinalizar(c) : c.estado_vista === ver)) && (!q || norm(`${c.numero} ${c.cliente} ${c.vehiculo}`).includes(q)))
  const cont = (e: string) => lista.filter(c => c.estado_vista === e).length
  return (
    <div className="space-y-3">
      <div className="flex flex-wrap items-center gap-2">
        {tiene('ventas') && <button type="button" className="btn-rojo" onClick={() => setEditar({})}><i className="fa-solid fa-plus" />Nueva cotización</button>}
        <ChipsFiltro opciones={[['abiertas', 'Abiertas'], ['por_aprobar', `Por aprobar (${cont('por_aprobar')})`], ['enviada', 'Enviadas'], ['por_finalizar', `Por finalizar (${lista.filter(porFinalizar).length})`], ['finalizada', 'Finalizadas'], ['rechazada', 'Rechazadas'], ['todas', 'Todas']]} valor={ver} onChange={setVer} />
        <input className="campo-texto max-w-xs" placeholder="Buscar número, cliente o unidad…" value={buscar} onChange={e => setBuscar(e.target.value)} />
      </div>
      {gerencia && cont('por_aprobar') > 0 && <Aviso tipo="alerta">Hay {cont('por_aprobar')} cotización(es) con descuento esperando su aprobación.</Aviso>}
      <div className="grid md:grid-cols-2 xl:grid-cols-3 gap-3">
        {vis.map(c => <button key={c.id} type="button" data-cotizacion={c.numero} onClick={() => setAbierta(c)} className="tarjeta p-3 text-left text-xs space-y-1 hover:shadow-md">
          <div className="flex items-center gap-2"><b className="font-mono text-industrial-navy">{c.numero}</b><span className="text-slate-400">{fecha(c.fecha)}</span><span className="flex-1" /><Pildora tipo={EST[c.estado_vista][1]}>{EST[c.estado_vista][0]}</Pildora></div>
          <p className="font-bold text-sm">{c.cliente}</p><p className="text-slate-500">{c.vehiculo}</p>
          <div className="flex items-center gap-2"><b className="text-base">{fM(c.total)}</b>{Number(c.descuento) > 0 && <span className="text-amber-700">desc. {fM(c.descuento)}</span>}{c.margen_pct != null && <span className="text-slate-400 ml-auto">margen {fN(c.margen_pct, 1)} %</span>}</div>
        </button>)}
        {!vis.length && <p className="text-xs text-slate-400">No hay cotizaciones.</p>}
      </div>
      {editar && <EditorCotizacion inicial={editar} onCerrar={() => setEditar(null)} onGuardado={async (id, m) => { toast('Cotización guardada', m); setEditar(null); await cargar(); const r = await supabase.from('v_ventas_cotizaciones').select('*').eq('id', id).single(); setAbierta(r.data) }} />}
      {abierta && <FichaCotizacion c={abierta} onCerrar={() => setAbierta(null)} onEditar={async () => { const l = (await supabase.from('v_ventas_lineas').select('*').eq('cotizacion_id', abierta.id).order('orden')).data || []; setEditar({ ...abierta, lineas: l }); setAbierta(null) }}
        onCambio={async () => { await cargar(); const r = await supabase.from('v_ventas_cotizaciones').select('*').eq('id', abierta.id).single(); setAbierta(r.data) }} />}
    </div>
  )
}

interface Linea { tipo: 'articulo' | 'trabajo' | 'libre'; articulo_id?: string; intervencion_id?: string; descripcion: string; cantidad: string; descuento_pct: string; precio_lista: number; precio_minimo: number; precio?: string; costo?: string; linea_venta_id?: string; linea?: string; detalle?: string }

function EditorCotizacion({ inicial, onCerrar, onGuardado }: { inicial: R; onCerrar: () => void; onGuardado: (id: string, m: string) => Promise<void> }) {
  const msg = useMensaje()
  const [cat, setCat] = useState<Catalogos | null>(null)
  const [clientes, setClientes] = useState<R[]>([])
  const [v, setV] = useState({ cliente_id: inicial.cliente_id || '', vehiculo_texto: inicial.vehiculo_texto || '', contacto: inicial.contacto || '', condiciones: inicial.condiciones || 'Validez de la oferta: 15 días. Precios incluyen mano de obra indicada. Garantía según el fabricante del repuesto.', observacion: inicial.observacion || '' })
  const [veh, setVeh] = useState<R>(null)
  const [lineas, setLineas] = useState<Linea[]>((inicial.lineas || []).map((l: R) => ({ tipo: l.tipo, articulo_id: l.articulo_id, intervencion_id: l.intervencion_id, descripcion: l.descripcion, cantidad: String(l.cantidad), descuento_pct: String(l.descuento_pct || 0),
    precio_lista: Number(l.precio_lista), precio_minimo: Number(l.precio_minimo), precio: l.tipo === 'libre' ? String(l.precio_lista) : undefined, costo: l.costo_unitario != null && l.tipo === 'libre' ? String(l.costo_unitario) : undefined, linea_venta_id: l.linea_venta_id, linea: l.linea })))
  const [agregar, setAgregar] = useState<null | 'articulo' | 'trabajo'>(null)
  const [nuevoCli, setNuevoCli] = useState(false)
  const [ocupado, setOcupado] = useState(false)
  const [lineasVenta, setLineasVenta] = useState<R[]>([])
  const cargarClientes = () => supabase.from('clientes').select('id, nombre, ruc, tipo').eq('activo', true).order('nombre').then(r => setClientes((r.data || []) as R[]))
  useEffect(() => { cargarCatalogos().then(c => { setCat(c); if (inicial.vehiculo_id) setVeh(c.vehiculos.find(x => x.id === inicial.vehiculo_id) || null) }); void cargarClientes(); supabase.from('lineas_venta').select('id, nombre, tipo').eq('activo', true).order('orden').then(r => setLineasVenta((r.data || []) as R[])) }, [])
  // Los precios dependen de la tarifa del cliente: se recalculan al cambiar de cliente o agregar líneas
  const [tarifa, setTarifa] = useState<string>('')
  const claveItems = lineas.filter(l => l.tipo !== 'libre').map(l => `${l.tipo}:${l.articulo_id || l.intervencion_id}`).join(',')
  useEffect(() => {
    const items = lineas.filter(l => l.tipo !== 'libre').map(l => ({ tipo: l.tipo, id: l.articulo_id || l.intervencion_id }))
    rpc('precios_venta', { p_cliente: v.cliente_id || null, p_items: items }).then((r: R) => {
      setTarifa(r?.tarifa || '')
      const m = new Map<string, R>((r?.items || []).map((x: R) => [`${x.tipo}:${x.id}`, x]))
      setLineas(ls => ls.map(l => { const x = m.get(`${l.tipo}:${l.articulo_id || l.intervencion_id}`); return x && (Number(x.precio_lista) !== l.precio_lista || Number(x.precio_minimo) !== l.precio_minimo) ? { ...l, precio_lista: Number(x.precio_lista), precio_minimo: Number(x.precio_minimo) } : l }))
    }).catch(() => undefined)
  }, [v.cliente_id, claveItems])
  const pu = (l: Linea) => Math.round(l.precio_lista * (1 - (pNum(l.descuento_pct) || 0) / 100) * 100) / 100
  const subtotal = lineas.reduce((a, l) => a + pu(l) * (pNum(l.cantidad) || 0), 0)
  const lista = lineas.reduce((a, l) => a + l.precio_lista * (pNum(l.cantidad) || 0), 0)
  const malas = lineas.filter(l => pu(l) < l.precio_minimo - 0.001)
  const yaEnviada = !!inicial.id && !['borrador', 'por_aprobar'].includes(inicial.estado)
  const [motivo, setMotivo] = useState('')
  // Proforma sin IVA (063): se guarda con motivo y queda en el historial
  const [sinIva, setSinIva] = useState(!!inicial.sin_iva)
  const [motivoIva, setMotivoIva] = useState(inicial.sin_iva_motivo || '')
  const cambiaIva = sinIva !== !!inicial.sin_iva
  async function guardar() {
    if (!v.cliente_id) { msg.mal('Elija el cliente.'); return }
    if (yaEnviada && motivo.trim().length < 3) { msg.mal('Escriba por qué edita una cotización que ya se envió.'); return }
    if (!veh && !v.vehiculo_texto.trim()) { msg.mal('Elija la unidad de la flota o escriba la del cliente (placa, marca).'); return }
    if (!lineas.length) { msg.mal('Agregue al menos una línea.'); return }
    if (malas.length) { msg.mal(`${malas.length} línea(s) con descuento por debajo del mínimo rentable.`); return }
    if (cambiaIva && motivoIva.trim().length < 3) { msg.mal(sinIva ? 'Escriba por qué la proforma va sin IVA (ej. cliente exento).' : 'Escriba por qué se vuelve a poner el IVA.'); return }
    setOcupado(true)
    try {
      const r = await rpc('guardar_cotizacion_venta', { p: { id: inicial.id || null, ...v, motivo_edicion: yaEnviada ? motivo.trim() : null, vehiculo_id: veh?.id || null, lineas: lineas.map(l => ({ tipo: l.tipo, articulo_id: l.articulo_id, intervencion_id: l.intervencion_id, descripcion: l.descripcion,
        cantidad: pNum(l.cantidad), descuento_pct: pNum(l.descuento_pct) || 0, precio: l.tipo === 'libre' ? pNum(l.precio || '') : null, costo: l.tipo === 'libre' ? pNum(l.costo || '') : null, linea_venta_id: l.linea_venta_id })) } }) as R
      if (cambiaIva) { const x = await rpc('iva_cotizacion_venta', { p_id: r.id, p_sin_iva: sinIva, p_motivo: motivoIva.trim() }) as R; r.total = x.total }
      await onGuardado(r.id, `${r.numero} · ${fM(r.total)}${sinIva ? ' · sin IVA' : ''}${r.con_descuento ? ' · con descuento: al enviar la aprueba el maestro o el gerente' : ''}`)
    } catch (e) { msg.mal((e as Error).message) }
    setOcupado(false)
  }
  const set = (i: number, c: Partial<Linea>) => setLineas(lineas.map((l, j) => j === i ? { ...l, ...c } : l))
  if (!cat) return <Modal titulo="Cotización" onCerrar={onCerrar}><Cargando /></Modal>
  return (
    <Modal titulo={inicial.id ? `Editar ${inicial.numero}` : 'Nueva cotización'} icono="fa-file-invoice-dollar" ancho="max-w-5xl" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" disabled={ocupado} onClick={() => void guardar()}><i className="fa-solid fa-floppy-disk" />Guardar</button></>}>
      {yaEnviada && <div className="bg-amber-50 border border-amber-300 rounded-xl p-3 space-y-2" data-edicion-maestro>
        <p className="text-xs text-amber-900"><i className="fa-solid fa-triangle-exclamation mr-1" />Esta cotización ya está <b>{inicial.estado}</b>. Como maestro puede editarla: conserva su estado y queda en el historial quién la cambió, cuándo, por qué y el total anterior.{inicial.estado === 'facturada' && <b> Ojo: ya tiene factura en Alpwin; si cambia el valor, corrija también la factura.</b>}</p>
        <Campo etiqueta="Motivo del cambio"><input aria-label="Motivo del cambio" className="campo-texto" placeholder="Ej. el cliente pidió un trabajo más" value={motivo} onChange={e => setMotivo(e.target.value)} /></Campo>
      </div>}
      <div className="grid sm:grid-cols-3 gap-3">
        <Campo etiqueta="Cliente"><div className="flex gap-1"><select aria-label="Cliente" className="campo-texto" value={v.cliente_id} onChange={e => setV({ ...v, cliente_id: e.target.value })}><option value="">— Elija —</option>
          {clientes.map(c => <option key={c.id} value={c.id}>{c.nombre}{c.ruc ? ` · ${c.ruc}` : ''}</option>)}</select><button type="button" className="btn-gris !px-2" title="Cliente nuevo" onClick={() => setNuevoCli(true)}><i className="fa-solid fa-plus" /></button></div></Campo>
        {tarifa && <p className="sm:col-span-3 -mt-1 text-[11px] text-slate-500" data-tarifa-cliente>Precios con la tarifa <b>{tarifa}</b> (tipo de cliente).</p>}
        <Campo etiqueta="Unidad de la flota (rentada)"><BuscadorVehiculo cat={cat} valor={veh} onChange={setVeh} /></Campo>
        <Campo etiqueta="…o unidad del cliente (placa, marca, modelo)"><input aria-label="Unidad del cliente" className="campo-texto" value={v.vehiculo_texto} onChange={e => setV({ ...v, vehiculo_texto: e.target.value })} /></Campo>
      </div>
      <Campo etiqueta="Contacto"><input className="campo-texto" value={v.contacto} onChange={e => setV({ ...v, contacto: e.target.value })} /></Campo>
      <div className="flex flex-wrap gap-2">
        <button type="button" className="btn-gris" onClick={() => setAgregar('articulo')}><i className="fa-solid fa-box" />Repuesto del kardex</button>
        <button type="button" className="btn-gris" onClick={() => setAgregar('trabajo')}><i className="fa-solid fa-screwdriver-wrench" />Trabajo del catálogo</button>
        <button type="button" className="btn-gris" onClick={() => setLineas([...lineas, { tipo: 'libre', descripcion: '', cantidad: '1', descuento_pct: '0', precio_lista: 0, precio_minimo: 0, precio: '', costo: '', linea_venta_id: lineasVenta.find(l => l.tipo === 'otro')?.id }])}><i className="fa-solid fa-pen" />Línea libre</button>
      </div>
      <div className="overflow-x-auto border border-slate-200 rounded-xl"><table className="w-full text-xs" data-lineas-venta>
        <thead className="bg-slate-50 text-[10px] uppercase text-slate-500"><tr><th className="p-2 text-left">Descripción</th><th className="p-2 text-right w-20">Cant.</th><th className="p-2 text-right">Precio</th><th className="p-2 text-right w-20">Desc. %</th><th className="p-2 text-right">P. final</th><th className="p-2 text-right">Subtotal</th><th /></tr></thead>
        <tbody className="divide-y divide-slate-100">{lineas.map((l, i) => { const mal = pu(l) < l.precio_minimo - 0.001; const maxd = l.precio_lista > 0 ? Math.floor((1 - l.precio_minimo / l.precio_lista) * 1000) / 10 : 0; return <tr key={i} className={mal ? 'bg-red-50' : ''}>
          <td className="p-2">{l.tipo === 'libre' ? <div className="space-y-1"><input aria-label={`Descripción ${i + 1}`} className="campo-texto !py-1" placeholder="Descripción" value={l.descripcion} onChange={e => set(i, { descripcion: e.target.value })} />
            <div className="flex gap-1"><select className="campo-texto !py-1" value={l.linea_venta_id || ''} onChange={e => set(i, { linea_venta_id: e.target.value })}>{lineasVenta.map(x => <option key={x.id} value={x.id}>{x.nombre}</option>)}</select>
              <input className="campo-texto !py-1 w-28" placeholder="Costo (opcional)" inputMode="decimal" value={l.costo || ''} onChange={e => set(i, { costo: e.target.value })} /></div></div>
            : <><b>{l.descripcion}</b><div className="text-slate-400">{l.linea}{l.detalle ? ` · ${l.detalle}` : ''}</div></>}</td>
          <td className="p-2"><input aria-label={`Cantidad ${i + 1}`} className="campo-texto !py-1 text-right" inputMode="decimal" value={l.cantidad} onChange={e => set(i, { cantidad: e.target.value })} /></td>
          <td className="p-2 text-right">{l.tipo === 'libre' ? <input aria-label={`Precio ${i + 1}`} className="campo-texto !py-1 text-right w-24" inputMode="decimal" value={l.precio || ''} onChange={e => set(i, { precio: e.target.value, precio_lista: pNum(e.target.value) || 0, precio_minimo: pNum(e.target.value) || 0 })} /> : fM(l.precio_lista)}</td>
          <td className="p-2"><input aria-label={`Descuento ${i + 1}`} className="campo-texto !py-1 text-right" inputMode="decimal" value={l.descuento_pct} disabled={l.tipo === 'libre' && !pNum(l.costo || '')} onChange={e => set(i, { descuento_pct: e.target.value })} />
            {l.tipo !== 'libre' && <div className={'text-[10px] text-right ' + (mal ? 'text-industrial-red font-bold' : 'text-slate-400')}>máx. {fN(maxd, 1)} %</div>}</td>
          <td className="p-2 text-right font-bold">{fM(pu(l))}</td><td className="p-2 text-right font-bold">{fM(pu(l) * (pNum(l.cantidad) || 0))}</td>
          <td className="p-2"><button type="button" className="text-slate-400 hover:text-industrial-red" aria-label={`Quitar ${i + 1}`} onClick={() => setLineas(lineas.filter((_, j) => j !== i))}><i className="fa-solid fa-xmark" /></button></td></tr> })}
          {!lineas.length && <tr><td colSpan={7} className="p-4 text-center text-slate-400">Agregue repuestos, trabajos o líneas libres.</td></tr>}</tbody></table></div>
      <div className="flex flex-wrap justify-end gap-4 text-sm"><span>Precio de lista {fM(lista)}</span>{lista - subtotal > 0.004 && <span className="text-amber-700">Descuento {fM(lista - subtotal)}</span>}<b>Subtotal {fM(subtotal)}</b><span className="text-slate-500">{sinIva ? 'Sin IVA: total = subtotal' : '+ IVA al guardar'}</span></div>
      <div className={'flex flex-wrap items-center gap-2 rounded-xl border p-2 text-xs ' + (sinIva ? 'bg-amber-50 border-amber-300' : 'border-slate-200')} data-sin-iva>
        <label className="flex items-center gap-2 font-bold cursor-pointer"><input type="checkbox" aria-label="Proforma sin IVA" checked={sinIva} onChange={e => setSinIva(e.target.checked)} />Proforma sin IVA</label>
        {(sinIva || cambiaIva) && <input aria-label="Motivo del IVA" className="campo-texto !py-1 flex-1 min-w-[14rem]" placeholder={sinIva ? 'Motivo (ej. cliente exento de IVA, exportación)' : 'Por qué se vuelve a poner el IVA'} value={motivoIva} onChange={e => setMotivoIva(e.target.value)} />}
        {!sinIva && !cambiaIva && <span className="text-slate-400">Márquelo solo si el cliente no paga IVA (exento, exportación…). Queda en el historial.</span>}
      </div>
      {malas.length > 0 && <Aviso tipo="mal">Hay descuentos por debajo del precio mínimo rentable: bájelos hasta el máximo indicado.</Aviso>}
      <Campo etiqueta="Condiciones (salen en la cotización)"><textarea className="campo-texto" rows={2} value={v.condiciones} onChange={e => setV({ ...v, condiciones: e.target.value })} /></Campo>
      <Campo etiqueta="Observación interna"><input className="campo-texto" value={v.observacion} onChange={e => setV({ ...v, observacion: e.target.value })} /></Campo>
      {msg.vista}
      {agregar && <BuscarItem tipo={agregar} onCerrar={() => setAgregar(null)} onElegir={x => { setLineas([...lineas, x]); setAgregar(null) }} />}
      {nuevoCli && <NuevoCliente onCerrar={() => setNuevoCli(false)} onCreado={async id => { setNuevoCli(false); await cargarClientes(); setV(x => ({ ...x, cliente_id: id })) }} />}
    </Modal>
  )
}

function BuscarItem({ tipo, onCerrar, onElegir }: { tipo: 'articulo' | 'trabajo'; onCerrar: () => void; onElegir: (l: Linea) => void }) {
  const [lista, setLista] = useState<R[] | null>(null)
  const [q, setQ] = useState('')
  const [taller, setTaller] = useState('')
  useEffect(() => {
    (async () => {
      const todas: R[] = []
      for (let d = 0; ; d += 1000) { const r = await supabase.from(tipo === 'articulo' ? 'v_articulos_venta' : 'v_trabajos_venta').select('*').order(tipo === 'articulo' ? 'nombre' : 'sistema').range(d, d + 999); todas.push(...(r.data || [])); if ((r.data || []).length < 1000) break }
      setLista(todas)
    })()
  }, [tipo])
  const t = norm(q)
  const vis = useMemo(() => (lista || []).filter(x => (!taller || x.taller === taller) && (!t || norm(tipo === 'articulo' ? `${x.codigo} ${x.nombre} ${x.linea}` : `${x.sistema} ${x.nombre}`).includes(t))).slice(0, 60), [lista, t, taller])
  return (
    <Modal titulo={tipo === 'articulo' ? 'Repuesto o insumo del kardex' : 'Trabajo del catálogo'} icono="fa-magnifying-glass" ancho="max-w-3xl" onCerrar={onCerrar}>
      <div className="flex gap-2"><input aria-label="Buscar" autoFocus className="campo-texto" placeholder={tipo === 'articulo' ? 'Código o nombre…' : 'Sistema o trabajo…'} value={q} onChange={e => setQ(e.target.value)} />
        {tipo === 'trabajo' && <select className="campo-texto max-w-[10rem]" value={taller} onChange={e => setTaller(e.target.value)}><option value="">Ambos talleres</option><option value="mecanica">Mecánica</option><option value="soldadura">Soldadura</option></select>}</div>
      {!lista ? <Cargando /> : <div className="max-h-[55vh] overflow-auto divide-y divide-slate-100 border border-slate-200 rounded-xl">{vis.map(x => {
        const sinCosto = tipo === 'articulo' && !x.con_costo
        return <button key={x.id} type="button" disabled={sinCosto} className="w-full text-left px-3 py-2 hover:bg-blue-50 flex items-center gap-2 text-xs disabled:opacity-40" data-item={tipo === 'articulo' ? x.codigo : x.nombre}
          onClick={() => onElegir({ tipo, articulo_id: tipo === 'articulo' ? x.id : undefined, intervencion_id: tipo === 'trabajo' ? x.id : undefined, descripcion: tipo === 'articulo' ? `${x.codigo} · ${x.nombre}` : `${x.sistema} · ${x.nombre}`,
            cantidad: '1', descuento_pct: '0', precio_lista: Number(x.precio_lista), precio_minimo: Number(x.precio_minimo), linea: x.linea, detalle: tipo === 'trabajo' ? `${nombreTaller(x.taller)} · ${fN(x.horas_estandar, 2)} h` : `saldo ${fN(x.saldo || 0)}` })}>
          <span className="flex-1">{tipo === 'articulo' ? <><b>{x.nombre}</b> <span className="text-slate-400">{x.codigo} · {x.linea}</span></> : <><b>{x.nombre}</b> <span className="text-slate-400">{x.sistema} · {nombreTaller(x.taller)} · {fN(x.horas_estandar, 2)} h</span></>}</span>
          {sinCosto ? <span className="text-industrial-red">sin costo en el kardex</span> : <b>{fM(x.precio_lista)}</b>}</button> })}
        {!vis.length && <p className="p-4 text-center text-slate-400 text-xs">Sin resultados.</p>}</div>}
    </Modal>
  )
}

function NuevoCliente({ onCerrar, onCreado }: { onCerrar: () => void; onCreado: (id: string) => Promise<void> }) {
  const msg = useMensaje()
  const [v, setV] = useState({ nombre: '', ruc: '', tipo: 'particular', telefono: '', correo: '', direccion: '', contacto: '' })
  const [tarifas, setTarifas] = useState<R[]>([])
  const [tar, setTar] = useState('')
  useEffect(() => { leerTarifas().then(setTarifas).catch(() => undefined) }, [])
  const tarifaSugerida = (tipo: string) => tarifas.find(t => t.nombre === (tipo === 'particular' ? 'PARTICULARES' : 'EMPRESAS'))?.id || ''
  async function guardar() {
    if (!v.nombre.trim()) { msg.mal('Escriba el nombre.'); return }
    const r = await supabase.from('clientes').insert({ ...Object.fromEntries(Object.entries(v).map(([k, x]) => [k, x.trim() || null])), tipo: v.tipo, tarifa_id: (tar || tarifaSugerida(v.tipo)) || null }).select('id').single()
    if (r.error) { msg.mal(r.error.message); return }
    await onCreado((r.data as R).id)
  }
  return (
    <Modal titulo="Cliente nuevo" icono="fa-user-plus" onCerrar={onCerrar} pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" onClick={() => void guardar()}>Guardar</button></>}>
      <div className="grid grid-cols-2 gap-3">
        <Campo etiqueta="Tipo"><select className="campo-texto" value={v.tipo} onChange={e => setV({ ...v, tipo: e.target.value })}><option value="particular">Persona particular</option><option value="empresa">Empresa</option></select></Campo>
        <Campo etiqueta="Cédula o RUC"><input className="campo-texto" value={v.ruc} onChange={e => setV({ ...v, ruc: e.target.value })} /></Campo>
      </div>
      <Campo etiqueta="Nombre o razón social"><input aria-label="Nombre del cliente" className="campo-texto" value={v.nombre} onChange={e => setV({ ...v, nombre: e.target.value })} /></Campo>
      <div className="grid grid-cols-2 gap-3">
        <Campo etiqueta="Teléfono"><input className="campo-texto" value={v.telefono} onChange={e => setV({ ...v, telefono: e.target.value })} /></Campo>
        <Campo etiqueta="Correo"><input className="campo-texto" value={v.correo} onChange={e => setV({ ...v, correo: e.target.value })} /></Campo>
      </div>
      <Campo etiqueta="Dirección"><input className="campo-texto" value={v.direccion} onChange={e => setV({ ...v, direccion: e.target.value })} /></Campo>
      <Campo etiqueta="Tarifa (tipo de cliente)"><select className="campo-texto" aria-label="Tarifa del cliente" value={tar || tarifaSugerida(v.tipo)} onChange={e => setTar(e.target.value)}><option value="">Por defecto</option>{tarifas.map(t => <option key={t.id} value={t.id}>{t.nombre}</option>)}</select></Campo>
      {msg.vista}
    </Modal>
  )
}

function FichaCotizacion({ c, onCerrar, onEditar, onCambio }: { c: R; onCerrar: () => void; onEditar: () => void; onCambio: () => Promise<void> }) {
  const toast = useToast()
  const { tiene, perfil } = useSesion()
  const gerencia = !!perfil && ['maestro', 'gerente'].includes(perfil.rol)
  const [lineas, setLineas] = useState<R[]>([])
  const [fin, setFin] = useState(false)
  const [vendedores, setVendedores] = useState<R[] | null>(null)
  const cambiarVendedor = async (id: string) => {
    const m = prompt('¿Por qué cambia el vendedor? (ej. la venta la hizo la empresa, la gestionó Steven)')
    if (m) await hacer('cambiar_vendedor_venta', { p_id: c.id, p_vendedor: id || null, p_motivo: m }, 'Vendedor cambiado')
  }
  const [ediciones, setEdiciones] = useState<R[]>([])
  useEffect(() => { supabase.from('v_ventas_ediciones').select('*').eq('cotizacion_id', c.id).order('creado_en', { ascending: false }).then(r => setEdiciones((r.data || []) as R[])) }, [c.id, c.total])
  useEffect(() => { supabase.from('v_ventas_lineas').select('*').eq('cotizacion_id', c.id).order('orden').then(r => setLineas((r.data || []) as R[])) }, [c.id, c.estado])
  const hacer = async (fn: string, args: Record<string, unknown>, okm: string) => { try { const r = await rpc(fn, args); toast(okm, typeof r === 'string' && r === 'por_aprobar' ? 'Tiene descuento: queda por aprobar del maestro o el gerente.' : undefined); await onCambio() } catch (e) { toast('No se pudo', (e as Error).message, 'alerta') } }
  const filas = lineas.map((l, i) => [i + 1, esc(l.descripcion), fN(l.cantidad), fM(l.precio_lista), Number(l.descuento_pct) ? `${fN(l.descuento_pct, 1)} %` : '', fM(l.precio_unitario), fM(l.subtotal)])
  const totales = `<table class="tot"><tr><td>Subtotal</td><td class="n">${fM(c.subtotal)}</td></tr>${Number(c.descuento) > 0 ? `<tr><td>Incluye descuento</td><td class="n">${fM(c.descuento)}</td></tr>` : ''}<tr><td>${c.sin_iva ? 'Sin IVA' : `IVA ${fN(c.iva_pct, 0)} %`}</td><td class="n">${fM(c.iva)}</td></tr><tr class="g"><td>TOTAL</td><td class="n">${fM(c.total)}</td></tr></table>`
  const cliente = datosHtml([['Cliente', c.cliente], ['Cédula / RUC', c.cliente_ruc], ['Teléfono', c.cliente_telefono], ['Correo', c.cliente_correo], ['Dirección', c.cliente_direccion], ['Contacto', c.contacto], ['Unidad', c.vehiculo], ['Fecha', fecha(c.fecha)]])
  const imprimirCot = () => imprimirDocumento('Cotización de servicios de mantenimiento', c.numero, seccionHtml('Cliente', cliente) + seccionHtml('Detalle', tablaHtml(['#', 'Descripción', 'Cant.', 'Precio', 'Desc.', 'P. unitario', 'Subtotal'], filas, [2, 3, 4, 5, 6]) + totales)
    + (c.condiciones ? seccionHtml('Condiciones', `<p>${esc(c.condiciones)}</p><p class="mute">Válida hasta el ${esc(fecha(c.validez_hasta))}.</p>`) : ''), { subtitulo: `Válida hasta el ${fecha(c.validez_hasta)}`, pie: '<div class="firmas"><div>Elaborado por · ' + esc(c.elaborado_por || c.vendedor || '') + '</div><div></div><div>Aceptación del cliente</div></div>' })
  const imprimirFact = () => imprimirDocumento('Solicitud de facturación', c.numero, seccionHtml('Datos para la factura', cliente) + seccionHtml('Detalle a facturar', tablaHtml(['#', 'Descripción', 'Cant.', 'Precio', 'Desc.', 'P. unitario', 'Subtotal'], filas, [2, 3, 4, 5, 6]) + totales)
    + seccionHtml('Control', datosHtml([['Cotización', c.numero], ['Aceptada', c.respuesta_en ? fecha(c.respuesta_en) : ''], ['Descuento aprobado por', c.aprobado_por || (Number(c.descuento) > 0 ? '' : 'sin descuento')], ['OT', c.ot_numero], ['Vendedor', c.vendedor], ['Guía Syscompsa', c.guia_syscompsa], ['Correo del reporte', c.correo_referencia], ['Factura Alpwin', c.factura_numero], ['Fecha factura', c.factura_fecha ? fecha(c.factura_fecha) : ''], ['', '']])),
    { subtitulo: 'Para el área de facturación (emitir en Alpwin)', pie: '<div class="firmas"><div>Ventas</div><div>Aprobación</div><div>Facturación</div></div>' })
  return (
    <Modal titulo={`${c.numero} · ${c.cliente}`} icono="fa-file-invoice-dollar" ancho="max-w-4xl" onCerrar={onCerrar}>
      <div className="flex flex-wrap items-center gap-2 text-xs"><Pildora tipo={EST[c.estado_vista][1]}>{EST[c.estado_vista][0]}</Pildora><span>{c.vehiculo}</span><span className="text-slate-400">válida hasta {fecha(c.validez_hasta)}</span>
        <span data-vendedor-cot className={c.vendedor ? 'text-slate-600' : 'text-amber-700 font-bold'}>Vendedor: {c.vendedor || 'sin vendedor (venta de la empresa)'}</span>
        {gerencia && !c.anulado && (vendedores ? <select aria-label="Cambiar vendedor" className="border border-slate-300 rounded-md px-1 py-0.5 text-[11px]" value={c.vendedor_id || ''} onChange={e => void cambiarVendedor(e.target.value)}>
            {c.vendedor_id && !vendedores.some(u => u.id === c.vendedor_id) && <option value={c.vendedor_id} disabled>{c.vendedor} (no es vendedor)</option>}
            <option value="">Sin vendedor</option>{vendedores.map(u => <option key={u.id} value={u.id}>{u.nombre}</option>)}</select>
          : null)}
        {gerencia && !c.anulado && vendedores && !vendedores.length && <span className="text-red-700 font-bold text-[11px]" data-sin-vendedores>No hay ningún vendedor: en Usuarios dé a Steven el permiso «Ventas» (y vuelva a ejecutar el SQL 121 si es necesario).</span>}
        {gerencia && !c.anulado && !vendedores && (<button type="button" data-cambiar-vendedor className="text-industrial-blue underline text-[11px]" onClick={() => rpc('vendedores_ventas', {}).then(r => setVendedores((r as R[]) || []), e => toast('No se pudo abrir la lista de vendedores', /vendedores_ventas/.test(String((e as Error).message)) ? 'Falta ejecutar el SQL 121 en Supabase.' : (e as Error).message, 'alerta'))}>cambiar</button>)}
        {c.margen_pct != null && <span className="ml-auto font-bold">Costo {fM(c.costo)} · margen {fN(c.margen_pct, 1)} %</span>}</div>
      {c.comentario_aprobacion && <Aviso tipo="info">{c.estado === 'borrador' ? 'No aprobado: ' : 'Aprobación: '}{c.comentario_aprobacion}</Aviso>}
      {c.motivo_rechazo && <Aviso tipo="alerta">El cliente no aceptó: {c.motivo_rechazo}</Aviso>}
      {c.estado === 'finalizada' && <div className="tarjeta p-3 text-xs flex flex-wrap gap-x-6 gap-y-1 border-l-4 border-l-emerald-500" data-finalizada>
        <span><b>Guía Syscompsa:</b> <span className="font-mono">{c.guia_syscompsa}</span></span>{c.factura_numero && <span><b>Factura Alpwin:</b> {c.factura_numero}</span>}
        {c.correo_descuento && <span><b>Reportada para descuento a:</b> {c.correo_descuento}</span>}
        {c.correo_referencia && <span data-correo-ref><b>Correo:</b> {/^https?:\/\//i.test(c.correo_referencia) ? <a className="underline text-industrial-blue" href={c.correo_referencia} target="_blank" rel="noreferrer">abrir el correo</a> : c.correo_referencia}</span>}<span className="text-slate-500">Finalizada {c.finalizada_en ? fecha(c.finalizada_en) : ''} · {c.finalizada_por || ''}</span></div>}
      <div className="overflow-x-auto"><table className="w-full text-xs"><thead className="bg-slate-50 text-[10px] uppercase text-slate-500"><tr><th className="p-2 text-left">Descripción</th><th className="p-2 text-right">Cant.</th><th className="p-2 text-right">Precio</th><th className="p-2 text-right">Desc.</th><th className="p-2 text-right">P. final</th><th className="p-2 text-right">Subtotal</th>{c.margen_pct != null && <th className="p-2 text-right">Costo</th>}</tr></thead>
        <tbody className="divide-y divide-slate-100">{lineas.map(l => <tr key={l.id}><td className="p-2"><b>{l.descripcion}</b><div className="text-slate-400">{l.linea}{l.horas ? ` · ${fN(l.horas, 2)} h` : ''}</div></td><td className="p-2 text-right">{fN(l.cantidad)}</td><td className="p-2 text-right">{fM(l.precio_lista)}</td>
          <td className="p-2 text-right">{Number(l.descuento_pct) ? `${fN(l.descuento_pct, 1)} %` : ''}</td><td className="p-2 text-right">{fM(l.precio_unitario)}</td><td className="p-2 text-right font-bold">{fM(l.subtotal)}</td>{c.margen_pct != null && <td className="p-2 text-right text-slate-500">{fM(Number(l.costo_unitario) * Number(l.cantidad))}</td>}</tr>)}</tbody></table></div>
      <div className="flex justify-end gap-4 text-sm"><span>Subtotal {fM(c.subtotal)}</span>{Number(c.descuento) > 0 && <span className="text-amber-700">desc. {fM(c.descuento)}</span>}{c.sin_iva ? <span className="text-amber-700 font-bold" data-pildora-sin-iva title={c.sin_iva_motivo || ''}>SIN IVA · {c.sin_iva_motivo}</span> : <span>IVA {fM(c.iva)}</span>}<b className="text-industrial-navy">Total {fM(c.total)}</b></div>
      <div className="flex flex-wrap gap-2 border-t border-slate-100 pt-3">
        <button type="button" className="btn-gris" onClick={imprimirCot}><i className="fa-solid fa-print" />Cotización (PDF)</button>
        {tiene('ventas') && (['borrador', 'por_aprobar'].includes(c.estado) || (perfil?.rol === 'maestro' && ['enviada', 'aceptada'].includes(c.estado))) && <button type="button" className="btn-gris" data-cambiar-iva
          onClick={() => { const m = prompt(c.sin_iva ? '¿Por qué se vuelve a poner el IVA?' : '¿Por qué esta proforma va sin IVA? (ej. cliente exento, exportación)'); if (m) void hacer('iva_cotizacion_venta', { p_id: c.id, p_sin_iva: !c.sin_iva, p_motivo: m }, c.sin_iva ? 'IVA puesto otra vez' : 'Proforma sin IVA') }}>
          <i className="fa-solid fa-percent" />{c.sin_iva ? 'Poner IVA' : 'Quitar IVA'}</button>}
        {perfil?.rol === 'maestro' && !['borrador', 'por_aprobar', 'finalizada'].includes(c.estado) && <button type="button" className="btn-gris" data-editar-maestro onClick={onEditar}><i className="fa-solid fa-pen" />Editar (maestro)</button>}
        {tiene('ventas') && c.estado === 'borrador' && <><button type="button" className="btn-gris" onClick={onEditar}><i className="fa-solid fa-pen" />Editar</button>
          <button type="button" className="btn-rojo" onClick={() => void hacer('enviar_cotizacion_venta', { p_id: c.id }, 'Cotización lista')}><i className="fa-solid fa-paper-plane" />Enviar al cliente</button></>}
        {gerencia && c.estado === 'por_aprobar' && <><button type="button" className="btn-rojo" onClick={() => { const m = prompt('Comentario (opcional):') ?? null; if (m !== null) void hacer('aprobar_descuento_venta', { p_id: c.id, p_aprobar: true, p_comentario: m }, 'Descuento aprobado') }}>Aprobar descuento</button>
          <button type="button" className="btn-gris" onClick={() => { const m = prompt('¿Por qué no se aprueba?'); if (m) void hacer('aprobar_descuento_venta', { p_id: c.id, p_aprobar: false, p_comentario: m }, 'Descuento no aprobado') }}>No aprobar</button></>}
        {tiene('ventas') && c.estado === 'enviada' && <><button type="button" className="btn-rojo" onClick={() => void hacer('responder_cotizacion_venta', { p_id: c.id, p_acepta: true }, 'Aceptada por el cliente')}><i className="fa-solid fa-check" />El cliente aceptó</button>
          <button type="button" className="btn-gris" onClick={() => { const m = prompt('¿Por qué no aceptó? (precio, tiempo, otro proveedor…)'); if (m) void hacer('responder_cotizacion_venta', { p_id: c.id, p_acepta: false, p_motivo: m }, 'Rechazada') }}>No aceptó</button></>}
        {['aceptada', 'facturada', 'finalizada'].includes(c.estado) && <button type="button" className="btn-gris" onClick={imprimirFact}><i className="fa-solid fa-file-export" />Formato para facturación</button>}
        {tiene('ventas') && c.estado === 'aceptada' && <button type="button" className="btn-rojo" onClick={() => { const n = prompt('Número de la factura emitida en Alpwin:'); if (n) void hacer('registrar_factura_venta', { p_id: c.id, p_numero: n, p_fecha: null, p_ot: null }, 'Factura registrada') }}><i className="fa-solid fa-receipt" />Registrar factura</button>}
        {tiene('ventas') && ['aceptada', 'facturada'].includes(c.estado) && <button type="button" className="btn-rojo" data-finalizar onClick={() => setFin(true)}><i className="fa-solid fa-flag-checkered" />Finalizar (guía Syscompsa)</button>}
        {c.estado === 'finalizada' && c.correo_descuento && <a className="btn-gris" href={correoDescuento(c, c.correo_descuento)}><i className="fa-solid fa-envelope" />Reenviar correo de descuento</a>}
        {tiene('ventas') && !['facturada', 'finalizada'].includes(c.estado) && <button type="button" className="btn-gris ml-auto" onClick={() => { const m = prompt('Motivo para anular:'); if (m) void hacer('anular_cotizacion_venta', { p_id: c.id, p_motivo: m }, 'Anulada').then(onCerrar) }}>Anular</button>}
      </div>
      {ediciones.length > 0 && <div className="text-xs space-y-1 border-t border-slate-100 pt-2" data-ediciones><p className="text-[10px] font-black uppercase text-slate-400">Historial de cambios (ediciones después de enviada y cambios de IVA)</p>
        {ediciones.map(e => <p key={e.id}><b>{fecha(e.creado_en)}</b> · {e.editado_por} · <span className="text-slate-600">{e.motivo}</span> · total {fM(e.total_antes)} → <b>{fM(e.total_despues)}</b> <span className="text-slate-400">({e.estado})</span></p>)}</div>}
      {fin && <ModalFinalizar c={c} onCerrar={() => setFin(false)} onListo={async aviso => { setFin(false); toast('Venta finalizada', aviso); await onCambio() }} />}
    </Modal>
  )
}

/** Enlace de correo con el resumen de la venta para que se aplique el descuento. */
const asuntoVenta = (c: R) => `Venta ${c.numero} · ${c.cliente} · guía ${c.guia_syscompsa || ''}`
function correoDescuento(c: R, para: string) {
  const asunto = asuntoVenta(c)
  const cuerpo = [`Buen día,`, ``, `Se reporta la siguiente venta para su descuento:`, ``, `Cotización: ${c.numero}`, `Cliente: ${c.cliente}${c.cliente_ruc ? ` (${c.cliente_ruc})` : ''}`, `Unidad: ${c.vehiculo || ''}`,
    `Guía Syscompsa: ${c.guia_syscompsa || ''}`, ...(c.factura_numero ? [`Factura Alpwin: ${c.factura_numero}`] : []), `Subtotal: ${fM(c.subtotal)}`, c.sin_iva ? `Sin IVA (${c.sin_iva_motivo || ''})` : `IVA: ${fM(c.iva)}`, `Total: ${fM(c.total)}`, ``, `Saludos,`, c.vendedor || ''].join('\n')
  return `mailto:${encodeURIComponent(para)}?subject=${encodeURIComponent(asunto)}&body=${encodeURIComponent(cuerpo)}`
}

function ModalFinalizar({ c, onCerrar, onListo }: { c: R; onCerrar: () => void; onListo: (aviso?: string) => Promise<void> }) {
  const msg = useMensaje()
  const [v, setV] = useState({ guia: '', ref: '' })
  const [ocupado, setOcupado] = useState(false)
  async function finalizar() {
    msg.limpiar()
    if (!v.guia.trim()) { msg.mal('Escriba el número de guía del Syscompsa.'); return }
    if (v.ref.trim().length < 3) { msg.mal('Escriba el asunto del correo con que reportó la venta (o pegue el enlace del correo).'); return }
    setOcupado(true)
    try {
      const r = await rpc('finalizar_venta', { p_id: c.id, p_guia: v.guia, p_correo: null, p_correo_ref: v.ref.trim() }) as R
      await onListo(r?.otras_con_la_guia ? `La guía ${v.guia.trim()} también está en: ${r.otras_con_la_guia}.` : undefined)
    } catch (e) { msg.mal((e as Error).message) } finally { setOcupado(false) }
  }
  return (
    <Modal titulo={`Finalizar ${c.numero}`} icono="fa-flag-checkered" ancho="max-w-md" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" disabled={ocupado} onClick={() => void finalizar()}>Finalizar venta</button></>}>
      <p className="text-xs text-slate-500">Con la guía del Syscompsa la venta queda <b>finalizada</b> (cerrada: ya no se edita ni se anula).</p>
      <Campo etiqueta="Número de guía del Syscompsa"><input className="campo-texto" aria-label="Guía Syscompsa" value={v.guia} onChange={e => setV({ ...v, guia: e.target.value })} autoFocus /></Campo>
      <p className="text-[11px] text-slate-500 -mt-2">La misma guía puede ir en varias ventas.</p>
      <Campo etiqueta="Asunto del correo con que reportó la venta (o enlace al correo)"><input className="campo-texto" aria-label="Asunto o enlace del correo" value={v.ref} onChange={e => setV({ ...v, ref: e.target.value })} placeholder="Ej. Venta CV-2026-00005 cliente X, o pegue el enlace del correo" /></Campo>
      {msg.vista}
    </Modal>
  )
}


// ======================================================================= Líneas y márgenes (edita el maestro)
function Lineas() {
  const toast = useToast()
  const { esMaestro } = useSesion()
  const [l, setL] = useState<R[] | null>(null)
  const [ed, setEd] = useState<Record<string, R>>({})
  const cargar = () => supabase.from('lineas_venta').select('*').order('orden').then(r => setL((r.data || []) as R[]))
  useEffect(() => { void cargar() }, [])
  if (!l) return <Cargando />
  const ejemplo = (m: number) => 100 / (1 - m / 100)
  return (
    <div className="space-y-3">
      <Aviso tipo="info"><b>Cómo se calcula el precio:</b> con margen sobre el precio de venta, precio = costo ÷ (1 − margen). Con 30 %, un repuesto de $100 se vende a $142,86 y de cada venta queda 30 % de ganancia.
        Si solo se sumara 30 % al costo ($130), la ganancia real sería 23 %: por eso no se usa. <b>Mano de obra:</b> horas estándar × el precio de la hora de la tarifa del cliente (pestaña Tarifas; ya trae la ganancia). En sus líneas solo cuenta el margen mínimo, que limita el descuento. Cada tarifa puede tener márgenes propios.</Aviso>
      <div className="tarjeta overflow-x-auto"><table className="w-full text-xs" data-lineas>
        <thead className="bg-slate-50 text-[10px] uppercase text-slate-500"><tr><th className="p-2 text-left">Línea</th><th className="p-2 text-right">Margen objetivo %</th><th className="p-2 text-right">Margen mínimo %</th><th className="p-2 text-right">Costo $100 se vende a</th><th className="p-2 text-right">Descuento máximo</th><th className="p-2 text-left">Palabras para asignar artículos</th><th /></tr></thead>
        <tbody className="divide-y divide-slate-100">{l.map(x => { const e = ed[x.id]; const v = e || x; return <tr key={x.id}>
          <td className="p-2 font-bold">{x.nombre}<div className="text-slate-400 font-normal">{x.tipo === 'articulo' ? 'Artículos del kardex' : x.tipo === 'mano_obra' ? 'Mano de obra' : x.tipo === 'externo' ? 'Servicios de terceros' : 'Otros'}</div></td>
          <td className="p-2 text-right">{e ? <input className="campo-texto !py-1 w-20 text-right" value={e.margen_objetivo} onChange={z => setEd({ ...ed, [x.id]: { ...e, margen_objetivo: z.target.value } })} /> : fN(x.margen_objetivo, 1)}</td>
          <td className="p-2 text-right">{e ? <input className="campo-texto !py-1 w-20 text-right" value={e.margen_minimo} onChange={z => setEd({ ...ed, [x.id]: { ...e, margen_minimo: z.target.value } })} /> : fN(x.margen_minimo, 1)}</td>
          <td className="p-2 text-right">{fM(ejemplo(Number(pNum(String(v.margen_objetivo)) || 0)))}</td>
          <td className="p-2 text-right">{fN((1 - (1 - (pNum(String(v.margen_objetivo)) || 0) / 100) / (1 - (pNum(String(v.margen_minimo)) || 0) / 100)) * 100, 1)} %</td>
          <td className="p-2">{e && x.tipo === 'articulo' ? <input className="campo-texto !py-1" value={e.palabras || ''} onChange={z => setEd({ ...ed, [x.id]: { ...e, palabras: z.target.value } })} /> : <span className="text-slate-500">{x.palabras || ''}</span>}</td>
          <td className="p-2 whitespace-nowrap">{esMaestro && (e ? <button type="button" className="btn-rojo !py-1" onClick={async () => {
            const r = await supabase.from('lineas_venta').update({ margen_objetivo: pNum(String(e.margen_objetivo)), margen_minimo: pNum(String(e.margen_minimo)), palabras: e.palabras || null }).eq('id', x.id)
            if (r.error) toast('No se pudo', r.error.message, 'alerta'); else { toast('Línea guardada'); const n = { ...ed }; delete n[x.id]; setEd(n); await cargar() } }}>Guardar</button>
            : <button type="button" className="btn-gris !py-1" onClick={() => setEd({ ...ed, [x.id]: { ...x } })}><i className="fa-solid fa-pen" /></button>)}</td></tr> })}</tbody></table></div>
      {esMaestro && <button type="button" className="btn-gris" onClick={async () => { const n = await rpc('asignar_lineas_venta', {}); toast('Artículos asignados', `${n} artículo(s) sin línea recibieron una según sus palabras.`) }}><i className="fa-solid fa-wand-magic-sparkles" />Asignar líneas a los artículos que no tienen</button>}
      {!esMaestro && <p className="text-xs text-slate-500">Los márgenes los cambia el maestro.</p>}
    </div>
  )
}
