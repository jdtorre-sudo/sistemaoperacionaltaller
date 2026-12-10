// Líneas libres de ventas dentro de la OT (060): solo el usuario de ventas las agrega y las anula.
import { useEffect, useState } from 'react'
import { supabase, ok, mensajeError } from '../../lib/supabase'
import { fechaHora } from '../../lib/formato'
import { fM } from '../../lib/inventario'
import { BotonAnular, Campo, Cargando, Modal, useToast } from '../ui'

interface Linea { id: string; descripcion: string; cantidad: number; precio_unitario: number; total: number; observacion: string | null; anulado: boolean; anulado_motivo: string | null; creado_en: string }
const pNum = (s: string) => { const n = Number(String(s).replace(',', '.')); return Number.isFinite(n) ? n : NaN }

export default function LineasVentas({ ot, esVentas }: { ot: { id: string; numero: string; anulado: boolean }; esVentas: boolean }) {
  const toast = useToast()
  const [l, setL] = useState<Linea[] | null>(null)
  const [nueva, setNueva] = useState<{ descripcion: string; cantidad: string; precio: string; observacion: string } | null>(null)
  const cargar = () => supabase.from('ot_lineas_ventas').select('*').eq('orden_trabajo_id', ot.id).order('creado_en').then(r => setL(ok(r) as Linea[]), () => setL([]))
  useEffect(() => { void cargar() }, [ot.id])
  if (!l) return <Cargando />
  const activas = l.filter(x => !x.anulado)
  const total = activas.reduce((a, x) => a + Number(x.total), 0)

  async function guardar() {
    if (!nueva) return
    try {
      ok(await supabase.rpc('guardar_linea_venta_ot', { p: { orden_trabajo_id: ot.id, descripcion: nueva.descripcion, cantidad: pNum(nueva.cantidad), precio_unitario: pNum(nueva.precio), observacion: nueva.observacion } }))
      toast('Línea agregada', nueva.descripcion); setNueva(null); await cargar()
    } catch (e) { toast('No se pudo agregar', mensajeError(e), 'alerta') }
  }
  async function anular(x: Linea, motivo: string) {
    try { ok(await supabase.rpc('anular_linea_venta_ot', { p_id: x.id, p_motivo: motivo })); toast('Línea anulada', x.descripcion); await cargar() }
    catch (e) { toast('No se pudo anular', mensajeError(e), 'alerta') }
  }

  return (
    <div className="space-y-3 text-xs" data-lineas-ventas>
      <p className="text-[11px] text-slate-500">Lo que ventas cobra al cliente y no está en el tempario (precios sin IVA). Solo el usuario de ventas agrega o anula estas líneas; no se borran.</p>
      {!l.length ? <p className="text-slate-400 italic">Sin líneas de ventas.</p> : (
        <div className="overflow-x-auto"><table className="w-full">
          <thead><tr className="text-left text-slate-500 bg-slate-50"><th className="p-2">Descripción</th><th className="p-2 text-right">Cant.</th><th className="p-2 text-right">Precio</th><th className="p-2 text-right">Total</th><th className="p-2" /></tr></thead>
          <tbody>{l.map(x => <tr key={x.id} className={'border-t border-slate-100 ' + (x.anulado ? 'opacity-50 line-through' : '')} data-linea-venta={x.descripcion}>
            <td className="p-2"><b>{x.descripcion}</b>{x.observacion && <span className="block text-slate-500">{x.observacion}</span>}
              <span className="block text-[10px] text-slate-400 no-underline">{fechaHora(x.creado_en)}{x.anulado ? ` · Anulada: ${x.anulado_motivo}` : ''}</span></td>
            <td className="p-2 text-right">{Number(x.cantidad)}</td><td className="p-2 text-right">{fM(x.precio_unitario)}</td><td className="p-2 text-right font-bold">{fM(x.total)}</td>
            <td className="p-2 text-right">{esVentas && !x.anulado && <BotonAnular onAnular={m => anular(x, m)} />}</td>
          </tr>)}</tbody>
          <tfoot><tr className="border-t-2 border-slate-200"><td className="p-2 font-bold" colSpan={3}>Total (sin IVA)</td><td className="p-2 text-right font-black text-industrial-navy" data-total-ventas>{fM(total)}</td><td /></tr></tfoot>
        </table></div>)}
      {esVentas && !ot.anulado && <button className="btn-azul" data-agregar-linea-venta onClick={() => setNueva({ descripcion: '', cantidad: '1', precio: '', observacion: '' })}><i className="fa-solid fa-pen" />Agregar línea libre</button>}
      {nueva && <Modal titulo={`Línea libre · ${ot.numero}`} icono="fa-pen" onCerrar={() => setNueva(null)}
        pie={<><button className="btn-gris" onClick={() => setNueva(null)}>Cancelar</button>
          <button className="btn-azul" data-guardar-linea-venta disabled={nueva.descripcion.trim().length < 3 || !(pNum(nueva.cantidad) > 0) || !(pNum(nueva.precio) >= 0) || nueva.precio === ''} onClick={guardar}>Guardar</button></>}>
        <div className="space-y-3">
          <Campo etiqueta="Descripción"><input className="campo-texto" aria-label="Descripción de la línea" placeholder="Ej. Lavado y engrase de la unidad" value={nueva.descripcion} onChange={e => setNueva({ ...nueva, descripcion: e.target.value })} /></Campo>
          <div className="grid grid-cols-2 gap-3">
            <Campo etiqueta="Cantidad"><input className="campo-texto" aria-label="Cantidad" inputMode="decimal" value={nueva.cantidad} onChange={e => setNueva({ ...nueva, cantidad: e.target.value })} /></Campo>
            <Campo etiqueta="Precio unitario (sin IVA)"><input className="campo-texto" aria-label="Precio unitario" inputMode="decimal" value={nueva.precio} onChange={e => setNueva({ ...nueva, precio: e.target.value })} /></Campo>
          </div>
          <Campo etiqueta="Observación (opcional)"><input className="campo-texto" value={nueva.observacion} onChange={e => setNueva({ ...nueva, observacion: e.target.value })} /></Campo>
          {pNum(nueva.cantidad) > 0 && pNum(nueva.precio) >= 0 && <p className="text-xs">Total: <b>{fM(pNum(nueva.cantidad) * pNum(nueva.precio))}</b></p>}
        </div>
      </Modal>}
    </div>
  )
}
