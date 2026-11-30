/* eslint-disable @typescript-eslint/no-explicit-any */
// Ventas: tarifas por tipo de cliente (precio de la hora y márgenes propios) y reporte de ventas con costo y utilidad.
import { useEffect, useState } from 'react'
import { useSesion } from '../lib/sesion'
import { supabase, ok } from '../lib/supabase'
import { rpc } from '../lib/personal'
import { fecha } from '../lib/formato'
import { fM, fN, norm, pNum } from '../lib/inventario'
import { exportarExcel, exportarPDF, type Kpi, type Seccion } from '../lib/tableros'
import { Aviso, Campo, Cargando, Modal, Pildora, useToast } from '../components/ui'
import { Tarjeta } from '../components/TablaKardex'
import { BarraH, BotonesExportar, usePeriodo } from '../components/Tableros'

type R = any
export const leerTarifas = async () => ok(await supabase.from('ventas_tarifas').select('*').eq('activo', true).order('orden').order('nombre')) as R[]

// ======================================================================= Tarifas por tipo de cliente
export function TarifasVenta() {
  const toast = useToast()
  const { esMaestro } = useSesion()
  const [tarifas, setTarifas] = useState<R[] | null>(null)
  const [lineas, setLineas] = useState<R[]>([])
  const [margenes, setMargenes] = useState<R[]>([])
  const [clientes, setClientes] = useState<R[]>([])
  const [ed, setEd] = useState<R | null>(null)
  const [q, setQ] = useState('')
  const cargar = async () => {
    const [t, l, m, c] = await Promise.all([supabase.from('ventas_tarifas').select('*').order('orden').order('nombre'), supabase.from('lineas_venta').select('*').eq('activo', true).order('orden'),
      supabase.from('ventas_tarifa_margenes').select('*'), supabase.from('clientes').select('id, nombre, ruc, tipo, tarifa_id').eq('activo', true).order('nombre')])
    setTarifas((t.data || []) as R[]); setLineas((l.data || []) as R[]); setMargenes((m.data || []) as R[]); setClientes((c.data || []) as R[])
  }
  useEffect(() => { void cargar() }, [])
  if (!tarifas) return <Cargando />
  const defecto = tarifas.find(t => t.por_defecto)
  const tarifaDe = (c: R) => tarifas.find(t => t.id === c.tarifa_id) || defecto
  const margen = (t: R, l: R) => margenes.find(m => m.tarifa_id === t.id && m.linea_venta_id === l.id)
  async function cambiarCliente(c: R, id: string) {
    const r = await supabase.from('clientes').update({ tarifa_id: id || null }).eq('id', c.id)
    if (r.error) toast('No se pudo', r.error.message, 'alerta'); else { toast('Tarifa del cliente cambiada', `${c.nombre} → ${tarifas!.find(t => t.id === id)?.nombre || defecto?.nombre}`); await cargar() }
  }
  const t = norm(q)
  const vis = clientes.filter(c => !t || norm(`${c.nombre} ${c.ruc} ${tarifaDe(c)?.nombre}`).includes(t))
  return (
    <div className="space-y-4" data-tarifas-venta>
      <Aviso tipo="info"><b>Tarifa = tipo de cliente.</b> Cada tarifa tiene su <b>precio de la hora</b> de mecánica y de soldadura (ya incluye la ganancia: la mano de obra se cobra horas estándar × ese precio, sin sumarle margen)
        y, si quiere, <b>márgenes propios por línea</b> para repuestos, llantas, etc. Donde no ponga margen propio se usa el general de “Líneas y márgenes”. Cada cliente lleva su tarifa; los que no tienen, usan la marcada “por defecto”.</Aviso>
      <div className="grid md:grid-cols-2 xl:grid-cols-3 gap-3">
        {tarifas.map(x => <div key={x.id} className={'tarjeta p-4 space-y-2 ' + (x.activo ? '' : 'opacity-50')} data-tarifa={x.nombre}>
          <div className="flex items-center gap-2"><h3 className="font-extrabold text-industrial-navy text-sm flex-1">{x.nombre}</h3>{x.por_defecto && <Pildora tipo="info">Por defecto</Pildora>}{!x.activo && <Pildora tipo="neutro">Inactiva</Pildora>}
            {esMaestro && <button type="button" className="btn-gris !py-1 text-[11px]" onClick={() => setEd({ ...x, margenes: Object.fromEntries(lineas.map(l => [l.id, { objetivo: margen(x, l)?.margen_objetivo ?? '', minimo: margen(x, l)?.margen_minimo ?? '' }])) })}><i className="fa-solid fa-pen" />Editar</button>}</div>
          <div className="grid grid-cols-2 gap-2 text-xs"><div><p className="text-[10px] uppercase text-slate-400 font-bold">Hora mecánica</p><b className="text-base">{fM(x.precio_hora_mecanica)}</b></div>
            <div><p className="text-[10px] uppercase text-slate-400 font-bold">Hora soldadura</p><b className="text-base">{fM(x.precio_hora_soldadura)}</b></div></div>
          <div className="text-[11px] text-slate-500">{lineas.filter(l => margen(x, l)).map(l => { const m = margen(x, l); return <span key={l.id} className="mr-2 inline-block">{l.nombre}: {m.margen_objetivo ?? l.margen_objetivo} % / mín. {m.margen_minimo ?? l.margen_minimo} %</span> })}
            {!lineas.some(l => margen(x, l)) && 'Márgenes: los generales.'}</div>
          <p className="text-[11px] text-slate-500">{clientes.filter(c => tarifaDe(c)?.id === x.id).length} cliente(s)</p>
        </div>)}
      </div>
      {esMaestro && <button type="button" className="btn-rojo" onClick={() => setEd({ nombre: '', precio_hora_mecanica: 15, precio_hora_soldadura: 15, por_defecto: false, activo: true, orden: tarifas.length + 1, margenes: Object.fromEntries(lineas.map(l => [l.id, { objetivo: '', minimo: '' }])) })}><i className="fa-solid fa-plus" />Nueva tarifa (tipo de cliente)</button>}

      <div className="tarjeta p-4 space-y-2">
        <div className="flex flex-wrap items-center gap-2"><h3 className="font-extrabold text-industrial-navy text-sm flex-1">Tarifa de cada cliente</h3>
          <input className="campo-texto w-auto !py-1" aria-label="Buscar cliente" placeholder="Buscar cliente…" value={q} onChange={e => setQ(e.target.value)} /></div>
        <div className="max-h-96 overflow-y-auto divide-y divide-slate-100">{vis.map(c => <div key={c.id} className="flex flex-wrap items-center gap-2 py-1.5 text-xs" data-cliente={c.nombre}>
          <span className="flex-1 font-semibold">{c.nombre} <span className="text-slate-400 font-normal">{c.ruc || ''} · {c.tipo === 'particular' ? 'Particular' : 'Empresa'}</span></span>
          {esMaestro ? <select className="campo-texto w-auto !py-1" aria-label={`Tarifa de ${c.nombre}`} value={c.tarifa_id || ''} onChange={e => void cambiarCliente(c, e.target.value)}>
            <option value="">{defecto ? `Por defecto (${defecto.nombre})` : '—'}</option>{tarifas.filter(t2 => t2.activo).map(t2 => <option key={t2.id} value={t2.id}>{t2.nombre}</option>)}</select>
            : <Pildora tipo="info">{tarifaDe(c)?.nombre || '—'}</Pildora>}</div>)}
          {!vis.length && <p className="text-xs text-slate-400 py-2">Sin clientes.</p>}</div>
      </div>
      {ed && <EditarTarifa t={ed} lineas={lineas} onCerrar={() => setEd(null)} onListo={async () => { setEd(null); await cargar() }} />}
    </div>
  )
}

function EditarTarifa({ t, lineas, onCerrar, onListo }: { t: R; lineas: R[]; onCerrar: () => void; onListo: () => Promise<void> }) {
  const toast = useToast()
  const [v, setV] = useState<R>(t)
  const [error, setError] = useState('')
  const [ocupado, setOcupado] = useState(false)
  const setM = (id: string, k: 'objetivo' | 'minimo', x: string) => setV({ ...v, margenes: { ...v.margenes, [id]: { ...v.margenes[id], [k]: x } } })
  async function guardar() {
    setError('')
    if (!String(v.nombre).trim()) { setError('Escriba el nombre (ej. Empresas, Particulares, Empleados).'); return }
    setOcupado(true)
    try {
      if (v.por_defecto) ok(await supabase.from('ventas_tarifas').update({ por_defecto: false }).eq('por_defecto', true).neq('id', v.id || '00000000-0000-0000-0000-000000000000'))
      const fila = { nombre: v.nombre, precio_hora_mecanica: pNum(String(v.precio_hora_mecanica)) ?? 0, precio_hora_soldadura: pNum(String(v.precio_hora_soldadura)) ?? 0, por_defecto: !!v.por_defecto, activo: !!v.activo, observacion: v.observacion || null }
      const r = v.id ? ok(await supabase.from('ventas_tarifas').update(fila).eq('id', v.id).select('id').single()) as R : ok(await supabase.from('ventas_tarifas').insert(fila).select('id').single()) as R
      const id = v.id || r.id
      const filas = lineas.map(l => ({ tarifa_id: id, linea_venta_id: l.id, margen_objetivo: pNum(String(v.margenes[l.id]?.objetivo ?? '')), margen_minimo: pNum(String(v.margenes[l.id]?.minimo ?? '')) }))
      ok(await supabase.from('ventas_tarifa_margenes').upsert(filas, { onConflict: 'tarifa_id,linea_venta_id' }))
      toast('Tarifa guardada', v.nombre); await onListo()
    } catch (e) { setError((e as Error).message) } finally { setOcupado(false) }
  }
  return (
    <Modal titulo={t.id ? `Tarifa ${t.nombre}` : 'Nueva tarifa'} icono="fa-tags" ancho="max-w-2xl" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" disabled={ocupado} onClick={() => void guardar()}>Guardar</button></>}>
      <div className="grid grid-cols-3 gap-3">
        <Campo etiqueta="Nombre (tipo de cliente)"><input className="campo-texto" aria-label="Nombre de la tarifa" value={v.nombre} onChange={e => setV({ ...v, nombre: e.target.value })} /></Campo>
        <Campo etiqueta="Hora de mecánica ($)"><input className="campo-texto text-right" aria-label="Hora mecánica" inputMode="decimal" value={v.precio_hora_mecanica} onChange={e => setV({ ...v, precio_hora_mecanica: e.target.value })} /></Campo>
        <Campo etiqueta="Hora de soldadura ($)"><input className="campo-texto text-right" aria-label="Hora soldadura" inputMode="decimal" value={v.precio_hora_soldadura} onChange={e => setV({ ...v, precio_hora_soldadura: e.target.value })} /></Campo>
      </div>
      <div className="flex gap-4 text-xs"><label className="flex items-center gap-1"><input type="checkbox" checked={!!v.por_defecto} onChange={e => setV({ ...v, por_defecto: e.target.checked })} />Por defecto (clientes sin tarifa)</label>
        <label className="flex items-center gap-1"><input type="checkbox" checked={!!v.activo} onChange={e => setV({ ...v, activo: e.target.checked })} />Activa</label></div>
      <p className="etiqueta !mb-0">Márgenes propios (vacío = el general)</p>
      <table className="w-full text-xs"><thead className="text-[10px] uppercase text-slate-500"><tr><th className="text-left p-1">Línea</th><th className="text-right p-1">General</th><th className="text-right p-1">Objetivo %</th><th className="text-right p-1">Mínimo %</th></tr></thead>
        <tbody className="divide-y divide-slate-100">{lineas.map(l => <tr key={l.id}><td className="p-1 font-semibold">{l.nombre}{l.tipo === 'mano_obra' && <span className="block text-[10px] text-slate-400 font-normal">el precio es la hora; solo cuenta el mínimo (descuentos)</span>}</td>
          <td className="p-1 text-right text-slate-400">{fN(l.margen_objetivo, 0)} / {fN(l.margen_minimo, 0)}</td>
          <td className="p-1"><input className="campo-texto !py-1 text-right w-20 ml-auto block" aria-label={`Objetivo ${l.nombre}`} disabled={l.tipo === 'mano_obra'} value={v.margenes[l.id]?.objetivo ?? ''} onChange={e => setM(l.id, 'objetivo', e.target.value)} /></td>
          <td className="p-1"><input className="campo-texto !py-1 text-right w-20 ml-auto block" aria-label={`Mínimo ${l.nombre}`} value={v.margenes[l.id]?.minimo ?? ''} onChange={e => setM(l.id, 'minimo', e.target.value)} /></td></tr>)}</tbody></table>
      {error && <Aviso tipo="mal">{error}</Aviso>}
    </Modal>
  )
}

// ======================================================================= Reporte de ventas
export function ReporteVentas() {
  const per = usePeriodo('mes')
  const { perfil } = useSesion()
  const [d, setD] = useState<R | null>(null)
  const [error, setError] = useState('')
  useEffect(() => { setD(null); rpc('reporte_ventas', { p_desde: per.desde, p_hasta: per.hasta }).then(setD).catch(e => setError((e as Error).message)) }, [per.desde, per.hasta])
  if (error) return <Aviso tipo="mal">{error}</Aviso>
  const c = !!d?.costos
  const kpis = (): Kpi[] => !d ? [] : [['Ventas (sin IVA)', Number(d.venta)], ['Número de ventas', d.ventas], ['Ticket promedio', Number(d.ticket_promedio || 0)],
    ...(c ? [['Costo de venta', Number(d.costo)], ['Utilidad bruta', Number(d.utilidad)], ['Margen bruto %', Number(d.margen_pct || 0)], ['Recargo sobre costo %', Number(d.markup_pct || 0)]] as Kpi[] : []),
    ['Descuentos dados', Number(d.descuento)], ['Descuento % sobre lista', Number(d.descuento_pct || 0)], ['Horas de mano de obra vendidas', Number(d.horas_mo)], ['Precio promedio por hora', Number(d.precio_hora_promedio || 0)],
    ['Cotizaciones del período', d.cotizaciones], ['Tasa de cierre %', Number(d.tasa_cierre || 0)], ['Días promedio para aceptar', Number(d.dias_para_aceptar || 0)], ['Días de aceptada a finalizada', Number(d.dias_para_finalizar || 0)],
    ['Por finalizar (valor)', Number(d.por_finalizar_valor)], ['En negociación (vigentes)', Number(d.en_negociacion)], ['IVA', Number(d.iva)], ['Total con IVA', Number(d.total_con_iva)]]
  const secs = (): Seccion[] => !d ? [] : [
    { titulo: 'Por mes', cab: ['Mes', 'Ventas', 'Venta', ...(c ? ['Costo', 'Utilidad'] : [])], num: c ? [1, 2, 3, 4] : [1, 2], filas: d.por_mes.map((x: R) => [x.mes, x.ventas, Number(x.venta), ...(c ? [Number(x.costo), Number(x.utilidad)] : [])]) },
    { titulo: 'Por línea', cab: ['Línea', 'Venta', '% del total', 'Descuento', ...(c ? ['Costo', 'Utilidad', 'Margen %'] : [])], num: c ? [1, 2, 3, 4, 5, 6] : [1, 2, 3], filas: d.por_linea.map((x: R) => [x.linea, Number(x.venta), Number(x.participacion || 0), Number(x.descuento), ...(c ? [Number(x.costo), Number(x.utilidad), Number(x.margen_pct || 0)] : [])]) },
    { titulo: 'Por tipo de cliente (tarifa)', cab: ['Tarifa', 'Ventas', 'Venta', ...(c ? ['Utilidad', 'Margen %'] : [])], num: c ? [1, 2, 3, 4] : [1, 2], filas: d.por_tarifa.map((x: R) => [x.tarifa, x.ventas, Number(x.venta), ...(c ? [Number(x.utilidad), Number(x.margen_pct || 0)] : [])]) },
    { titulo: 'Por cliente', cab: ['Cliente', 'Ventas', 'Venta', ...(c ? ['Utilidad', 'Margen %'] : [])], num: c ? [1, 2, 3, 4] : [1, 2], filas: d.por_cliente.map((x: R) => [x.cliente, x.ventas, Number(x.venta), ...(c ? [Number(x.utilidad), Number(x.margen_pct || 0)] : [])]) },
    { titulo: 'Por vendedor', cab: ['Vendedor', 'Ventas', 'Venta', 'Descuento', ...(c ? ['Utilidad'] : [])], num: c ? [1, 2, 3, 4] : [1, 2, 3], filas: d.por_vendedor.map((x: R) => [x.vendedor, x.ventas, Number(x.venta), Number(x.descuento), ...(c ? [Number(x.utilidad)] : [])]) },
    { titulo: 'Lo más vendido', cab: ['Repuesto o trabajo', 'Tipo', 'Cantidad', 'Venta', ...(c ? ['Utilidad'] : [])], num: c ? [2, 3, 4] : [2, 3], filas: d.top_items.map((x: R) => [x.descripcion, x.tipo === 'trabajo' ? 'Mano de obra' : x.tipo === 'articulo' ? 'Repuesto' : 'Otro', Number(x.cantidad), Number(x.venta), ...(c ? [Number(x.utilidad)] : [])]) },
    { titulo: 'Detalle de ventas', cab: ['Cotización', 'Fecha', 'Cliente', 'Tarifa', 'Estado', 'Guía Syscompsa', 'Factura', 'Vendedor', 'Venta', 'Descuento', ...(c ? ['Costo', 'Utilidad', 'Margen %'] : [])], num: c ? [8, 9, 10, 11, 12] : [8, 9],
      filas: d.detalle.map((x: R) => [x.numero, fecha(x.fecha_venta), x.cliente, x.tarifa || '', x.estado, x.guia_syscompsa || '', x.factura_numero || '', x.vendedor || '', Number(x.subtotal), Number(x.descuento), ...(c ? [Number(x.costo), Number(x.utilidad), Number(x.margen_pct || 0)] : [])]) },
    { titulo: 'Rechazos', cab: ['Cotización', 'Motivo'], filas: d.motivos_rechazo.map((x: R) => [x.numero, x.motivo_rechazo]) }]
  const max = (l: R[], k: string) => Math.max(1, ...l.map(x => Number(x[k]) || 0))
  return (
    <div className="space-y-4" data-reporte-ventas>
      <div className="flex flex-wrap items-center justify-between gap-2">{per.vista}
        <BotonesExportar deshabilitado={!d} excel={() => exportarExcel(`reporte_ventas_${per.desde}`, 'REPORTE DE VENTAS DE SERVICIOS', per.label, kpis(), secs())} pdf={() => exportarPDF('Reporte de ventas de servicios', per.label, kpis(), secs(), perfil?.nombre_completo)} /></div>
      {!d ? <Cargando /> : <>
        <p className="text-[11px] text-slate-500">Venta = cotización aceptada por el cliente (aceptada, facturada o finalizada), contada en la fecha en que aceptó. Valores sin IVA.{!c && ' El costo y la utilidad los ven el maestro y el gerente.'}</p>
        <div className="grid grid-cols-2 lg:grid-cols-4 gap-2">
          <Tarjeta k="Ventas (sin IVA)" v={fM(d.venta)} s={`${d.ventas} venta(s) · ticket ${fM(d.ticket_promedio || 0)}`} tono="azul" />
          {c ? <>
            <Tarjeta k="Costo de venta" v={fM(d.costo)} s="repuestos al costo del kardex + mano de obra al costo interno" />
            <Tarjeta k="Utilidad bruta" v={fM(d.utilidad)} tono={Number(d.utilidad) >= 0 ? 'ok' : 'mal'} s={`recargo sobre costo ${d.markup_pct != null ? fN(d.markup_pct, 1) : '—'} %`} />
            <Tarjeta k="Margen bruto" v={d.margen_pct != null ? `${fN(d.margen_pct, 1)} %` : '—'} tono={Number(d.margen_pct) >= 25 ? 'ok' : 'alerta'} s="utilidad ÷ venta" />
          </> : <>
            <Tarjeta k="Descuentos dados" v={fM(d.descuento)} s={`${fN(d.descuento_pct || 0, 1)} % del precio de lista`} />
            <Tarjeta k="Tasa de cierre" v={d.tasa_cierre != null ? `${fN(d.tasa_cierre, 1)} %` : '—'} />
            <Tarjeta k="Por finalizar" v={fM(d.por_finalizar_valor)} s={`${d.por_finalizar} venta(s)`} tono="alerta" />
          </>}
        </div>
        <div className="grid grid-cols-2 lg:grid-cols-6 gap-2">
          {c && <Tarjeta k="Descuentos dados" v={fM(d.descuento)} s={`${fN(d.descuento_pct || 0, 1)} % de la lista`} />}
          <Tarjeta k="Mano de obra vendida" v={`${fN(d.horas_mo, 1)} h`} s={`${fM(d.venta_mo)} · ${d.precio_hora_promedio != null ? fM(d.precio_hora_promedio) + '/h' : ''}`} />
          {c && <Tarjeta k="Tasa de cierre" v={d.tasa_cierre != null ? `${fN(d.tasa_cierre, 1)} %` : '—'} s={`${d.cerradas} de ${Number(d.cerradas) + Number(d.rechazadas)} respondidas`} />}
          <Tarjeta k="Días para aceptar" v={d.dias_para_aceptar != null ? fN(d.dias_para_aceptar, 1) : '—'} s="de cotización a aceptada" />
          <Tarjeta k="Días para finalizar" v={d.dias_para_finalizar != null ? fN(d.dias_para_finalizar, 1) : '—'} s="de aceptada a guía Syscompsa" />
          {c && <Tarjeta k="Por finalizar" v={fM(d.por_finalizar_valor)} s={`${d.por_finalizar} venta(s)`} tono="alerta" />}
          <Tarjeta k="En negociación" v={fM(d.en_negociacion)} s="enviadas vigentes" />
        </div>
        <div className="grid lg:grid-cols-2 gap-4">
          <div className="tarjeta p-4 space-y-2"><h3 className="font-extrabold text-industrial-navy text-sm">Por mes</h3>
            {d.por_mes.map((x: R) => <BarraH key={x.mes} k={x.mes} v={Number(x.venta)} max={max(d.por_mes, 'venta')} texto={`${fM(x.venta)}${c ? ` · utilidad ${fM(x.utilidad)}` : ''}`} />)}
            {!d.por_mes.length && <p className="text-xs text-slate-400">Sin ventas en el período.</p>}</div>
          <div className="tarjeta p-4 space-y-2"><h3 className="font-extrabold text-industrial-navy text-sm">Por tipo de cliente (tarifa)</h3>
            {d.por_tarifa.map((x: R) => <BarraH key={x.tarifa} k={`${x.tarifa} · ${x.ventas} venta(s)`} v={Number(x.venta)} max={max(d.por_tarifa, 'venta')} texto={`${fM(x.venta)}${c ? ` · ${fN(x.margen_pct || 0, 1)} %` : ''}`} />)}</div>
        </div>
        <Tabla titulo="Por línea" cab={['Línea', 'Venta', '% del total', 'Descuento', ...(c ? ['Costo', 'Utilidad', 'Margen %'] : [])]}
          filas={d.por_linea.map((x: R) => [x.linea, fM(x.venta), `${fN(x.participacion || 0, 1)} %`, fM(x.descuento), ...(c ? [fM(x.costo), fM(x.utilidad), `${fN(x.margen_pct || 0, 1)} %`] : [])])} />
        <div className="grid lg:grid-cols-2 gap-4">
          <Tabla titulo="Por cliente (top 20)" cab={['Cliente', 'Ventas', 'Venta', ...(c ? ['Utilidad', 'Margen'] : [])]} filas={d.por_cliente.map((x: R) => [x.cliente, x.ventas, fM(x.venta), ...(c ? [fM(x.utilidad), `${fN(x.margen_pct || 0, 1)} %`] : [])])} />
          <Tabla titulo="Por vendedor" cab={['Vendedor', 'Ventas', 'Venta', 'Descuento', ...(c ? ['Utilidad'] : [])]} filas={d.por_vendedor.map((x: R) => [x.vendedor, x.ventas, fM(x.venta), fM(x.descuento), ...(c ? [fM(x.utilidad)] : [])])} />
        </div>
        <Tabla titulo="Lo más vendido" cab={['Repuesto o trabajo', 'Cantidad', 'Venta', ...(c ? ['Utilidad'] : [])]} filas={d.top_items.map((x: R) => [x.descripcion, fN(x.cantidad, 2), fM(x.venta), ...(c ? [fM(x.utilidad)] : [])])} />
        <Tabla titulo="Detalle de ventas" cab={['Cotización', 'Fecha', 'Cliente', 'Tarifa', 'Estado', 'Guía', 'Venta', ...(c ? ['Costo', 'Utilidad', 'Margen'] : [])]}
          filas={d.detalle.map((x: R) => [x.numero, fecha(x.fecha_venta), x.cliente, x.tarifa || '', x.estado, x.guia_syscompsa || '', fM(x.subtotal), ...(c ? [fM(x.costo), fM(x.utilidad), `${fN(x.margen_pct || 0, 1)} %`] : [])])} />
        {d.motivos_rechazo.length > 0 && <Tabla titulo="Por qué no se cerraron (rechazos)" cab={['Cotización', 'Motivo']} filas={d.motivos_rechazo.map((x: R) => [x.numero, x.motivo_rechazo])} />}
      </>}
    </div>
  )
}

function Tabla({ titulo, cab, filas }: { titulo: string; cab: string[]; filas: unknown[][] }) {
  return (
    <div className="tarjeta p-4 space-y-2 overflow-x-auto"><h3 className="font-extrabold text-industrial-navy text-sm">{titulo}</h3>
      <table className="w-full text-xs"><thead className="text-[10px] uppercase text-slate-500"><tr>{cab.map((h, i) => <th key={h} className={'p-1.5 ' + (i ? 'text-right' : 'text-left')}>{h}</th>)}</tr></thead>
        <tbody className="divide-y divide-slate-100">{filas.map((f, i) => <tr key={i}>{f.map((x, j) => <td key={j} className={'p-1.5 ' + (j ? 'text-right' : 'font-semibold')}>{String(x ?? '')}</td>)}</tr>)}</tbody></table>
      {!filas.length && <p className="text-xs text-slate-400">Sin datos en el período.</p>}</div>
  )
}
