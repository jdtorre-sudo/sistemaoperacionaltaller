// Líneas libres de ventas dentro de la OT (060): las agregan y anulan quienes tienen el permiso lineas_ot (067: ventas, gerente, maestro y a quien el maestro se lo dé).
import { useEffect, useState } from 'react'
import { supabase, ok, mensajeError } from '../../lib/supabase'
import { fechaHora } from '../../lib/formato'
import { fM } from '../../lib/inventario'
import { BotonAnular, Campo, Cargando, Modal, useToast } from '../ui'

interface Linea { id: string; linea_venta_id: string | null; lineas_venta?: { nombre: string } | null; descripcion: string; cantidad: number; precio_unitario: number; total: number; observacion: string | null; anulado: boolean; anulado_motivo: string | null; creado_en: string }
interface Nueva { descripcion: string; cantidad: string; precio: string; observacion: string; costo: string; linea: string; precioManual: boolean }
interface Sugerencia { linea_id: string; linea: string; margen_objetivo: number; margen_minimo: number; sugerida: boolean; precio_lista: number | null; precio_minimo: number | null }
const pNum = (s: string) => { const n = Number(String(s).replace(',', '.')); return Number.isFinite(n) ? n : NaN }

export default function LineasVentas({ ot, esVentas }: { ot: { id: string; numero: string; anulado: boolean }; esVentas: boolean }) {
  const toast = useToast()
  const [l, setL] = useState<Linea[] | null>(null)
  const [nueva, setNueva] = useState<Nueva | null>(null)
  const [lineas, setLineas] = useState<{ id: string; nombre: string; margen_objetivo: number }[]>([])
  const [sug, setSug] = useState<Sugerencia | null>(null)
  // El costo no se lee aquí (solo ventas y quien ve costos lo conocen): columnas explícitas.
  const cargar = () => supabase.from('ot_lineas_ventas').select('id, linea_venta_id, lineas_venta(nombre), descripcion, cantidad, precio_unitario, total, observacion, anulado, anulado_motivo, creado_en').eq('orden_trabajo_id', ot.id).order('creado_en').then(r => setL(ok(r) as unknown as Linea[]), () => setL([]))
  useEffect(() => { void cargar() }, [ot.id])
  useEffect(() => { if (esVentas) supabase.from('lineas_venta').select('id, nombre, margen_objetivo').eq('activo', true).order('orden').then(r => setLineas((r.data || []) as never)) }, [esVentas])
  // Busca la línea de venta por las palabras de la descripción y calcula el precio con su margen.
  useEffect(() => {
    if (!nueva || nueva.descripcion.trim().length < 3) { setSug(null); return }
    const c = pNum(nueva.costo)
    const h = setTimeout(() => {
      supabase.rpc('precio_linea_libre', { p_descripcion: nueva.descripcion, p_linea: nueva.linea || null, p_costo: c > 0 ? c : null }).then(r => {
        if (r.error) return
        const s = r.data as Sugerencia; setSug(s)
        if (!nueva.precioManual && s.precio_lista != null) setNueva(n => n && !n.precioManual ? { ...n, precio: String(s.precio_lista) } : n)
      })
    }, 350)
    return () => clearTimeout(h)
  }, [nueva?.descripcion, nueva?.linea, nueva?.costo])
  if (!l) return <Cargando />
  const activas = l.filter(x => !x.anulado)
  const total = activas.reduce((a, x) => a + Number(x.total), 0)

  async function guardar() {
    if (!nueva) return
    try {
      ok(await supabase.rpc('guardar_linea_venta_ot', { p: { orden_trabajo_id: ot.id, descripcion: nueva.descripcion, cantidad: pNum(nueva.cantidad), precio_unitario: pNum(nueva.precio), observacion: nueva.observacion,
        linea_venta_id: nueva.linea || sug?.linea_id || null, costo_unitario: pNum(nueva.costo) > 0 ? pNum(nueva.costo) : null } }))
      toast('Línea agregada', nueva.descripcion); setNueva(null); await cargar()
    } catch (e) { toast('No se pudo agregar', mensajeError(e), 'alerta') }
  }
  async function anular(x: Linea, motivo: string) {
    try { ok(await supabase.rpc('anular_linea_venta_ot', { p_id: x.id, p_motivo: motivo })); toast('Línea anulada', x.descripcion); await cargar() }
    catch (e) { toast('No se pudo anular', mensajeError(e), 'alerta') }
  }

  return (
    <div className="space-y-3 text-xs" data-lineas-ventas>
      <p className="text-[11px] text-slate-500">Lo que ventas cobra al cliente y no está en el tempario (precios sin IVA). Las agregan o anulan ventas y quienes tienen el permiso “Líneas libres en la OT”; no se borran.</p>
      {!l.length ? <p className="text-slate-400 italic">Sin líneas de ventas.</p> : (
        <div className="overflow-x-auto"><table className="w-full">
          <thead><tr className="text-left text-slate-500 bg-slate-50"><th className="p-2">Descripción</th><th className="p-2 text-right">Cant.</th><th className="p-2 text-right">Precio</th><th className="p-2 text-right">Total</th><th className="p-2" /></tr></thead>
          <tbody>{l.map(x => <tr key={x.id} className={'border-t border-slate-100 ' + (x.anulado ? 'opacity-50 line-through' : '')} data-linea-venta={x.descripcion}>
            <td className="p-2"><b>{x.descripcion}</b>{x.lineas_venta?.nombre && <span className="ml-1 text-[10px] text-slate-500">· {x.lineas_venta.nombre}</span>}{x.observacion && <span className="block text-slate-500">{x.observacion}</span>}
              <span className="block text-[10px] text-slate-400 no-underline">{fechaHora(x.creado_en)}{x.anulado ? ` · Anulada: ${x.anulado_motivo}` : ''}</span></td>
            <td className="p-2 text-right">{Number(x.cantidad)}</td><td className="p-2 text-right">{fM(x.precio_unitario)}</td><td className="p-2 text-right font-bold">{fM(x.total)}</td>
            <td className="p-2 text-right">{esVentas && !x.anulado && <BotonAnular onAnular={m => anular(x, m)} />}</td>
          </tr>)}</tbody>
          <tfoot><tr className="border-t-2 border-slate-200"><td className="p-2 font-bold" colSpan={3}>Total (sin IVA)</td><td className="p-2 text-right font-black text-industrial-navy" data-total-ventas>{fM(total)}</td><td /></tr></tfoot>
        </table></div>)}
      {esVentas && !ot.anulado && <button className="btn-azul" data-agregar-linea-venta onClick={() => { setSug(null); setNueva({ descripcion: '', cantidad: '1', precio: '', observacion: '', costo: '', linea: '', precioManual: false }) }}><i className="fa-solid fa-pen" />Agregar línea libre</button>}
      {nueva && <Modal titulo={`Línea libre · ${ot.numero}`} icono="fa-pen" onCerrar={() => setNueva(null)}
        pie={<><button className="btn-gris" onClick={() => setNueva(null)}>Cancelar</button>
          <button className="btn-azul" data-guardar-linea-venta disabled={nueva.descripcion.trim().length < 3 || !(pNum(nueva.cantidad) > 0) || !(pNum(nueva.precio) >= 0) || nueva.precio === '' || (sug?.precio_minimo != null && pNum(nueva.precio) < Number(sug.precio_minimo))} onClick={guardar}>Guardar</button></>}>
        <div className="space-y-3">
          <Campo etiqueta="Descripción"><input className="campo-texto" aria-label="Descripción de la línea" placeholder="Ej. Llanta 9.5 / Lavado y engrase" value={nueva.descripcion} onChange={e => setNueva({ ...nueva, descripcion: e.target.value })} /></Campo>
          <Campo etiqueta="Línea de venta (define el margen)" ayuda={sug ? <span data-linea-sugerida={sug.linea}>{sug.sugerida ? 'Encontrada por la descripción: ' : ''}<b>{sug.linea}</b> · margen {Number(sug.margen_objetivo)} % (mínimo {Number(sug.margen_minimo)} %)</span> : 'Escriba la descripción y se busca sola.'}>
            <select className="campo-texto" aria-label="Línea de venta" value={nueva.linea} onChange={e => setNueva({ ...nueva, linea: e.target.value, precioManual: false })}>
              <option value="">{sug?.sugerida ? `Automática: ${sug.linea}` : 'Automática (por la descripción)'}</option>
              {lineas.map(l => <option key={l.id} value={l.id}>{l.nombre} ({Number(l.margen_objetivo)} %)</option>)}</select></Campo>
          <div className="grid grid-cols-3 gap-3">
            <Campo etiqueta="Cantidad"><input className="campo-texto" aria-label="Cantidad" inputMode="decimal" value={nueva.cantidad} onChange={e => setNueva({ ...nueva, cantidad: e.target.value })} /></Campo>
            <Campo etiqueta="Costo unitario"><input className="campo-texto" aria-label="Costo unitario" inputMode="decimal" placeholder="Lo que costó" value={nueva.costo} onChange={e => setNueva({ ...nueva, costo: e.target.value, precioManual: false })} /></Campo>
            <Campo etiqueta="Precio (sin IVA)"><input className="campo-texto" aria-label="Precio unitario" inputMode="decimal" value={nueva.precio} onChange={e => setNueva({ ...nueva, precio: e.target.value, precioManual: true })} /></Campo>
          </div>
          {sug?.precio_lista != null && <p className="text-[11px]" data-precio-sugerido>Precio con margen: <b>{fM(sug.precio_lista)}</b> · mínimo permitido: <b>{fM(sug.precio_minimo)}</b>
            {pNum(nueva.precio) < Number(sug.precio_minimo) && <span className="text-industrial-red font-bold"> — por debajo del mínimo, no se puede guardar</span>}</p>}
          <Campo etiqueta="Observación (opcional)"><input className="campo-texto" value={nueva.observacion} onChange={e => setNueva({ ...nueva, observacion: e.target.value })} /></Campo>
          {pNum(nueva.cantidad) > 0 && pNum(nueva.precio) >= 0 && <p className="text-xs">Total: <b>{fM(pNum(nueva.cantidad) * pNum(nueva.precio))}</b></p>}
        </div>
      </Modal>}
    </div>
  )
}
