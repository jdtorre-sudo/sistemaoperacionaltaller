// Ficha de un artículo: datos editables y su kardex (saldo inicial + movimientos con saldo corrido).
import { useEffect, useState } from 'react'
import { supabase, ok } from '../../lib/supabase'
import { useSesion } from '../../lib/sesion'
import { buscarMovimientos, fD, fM, fN, habilitarArticulo, inhabilitarArticulo, leerSaldoDe, pNum, type Movimiento, type SaldoArticulo } from '../../lib/inventario'
import { hoyISO } from '../../lib/formato'
import { Campo, Cargando, Modal, Pildora, useMensaje, useToast } from '../../components/ui'
import { PildoraTipo } from '../../components/TablaKardex'
import { exportarKardexArticuloExcel } from '../../lib/inventarioExcel'

export function FichaArticulo({ id, onCerrar, onGuardado }: { id: string | null; onCerrar: () => void; onGuardado: () => Promise<void> | void }) {
  const { tiene } = useSesion()
  const toast = useToast()
  const msg = useMensaje()
  const costos = tiene('ver_costos'), puede = tiene('bodega')
  const [art, setArt] = useState<SaldoArticulo | null>(null)
  const [f, setF] = useState({ tipo: 'EXTRACONTABLE', codigo: '', nombre: '', costo: '', maximo: '', minimo: '', ubicacion: '' })
  const [movs, setMovs] = useState<Movimiento[] | null>(id ? null : [])
  const [ocupado, setOcupado] = useState(false)
  const [xDesde, setXDesde] = useState('')
  const [xHasta, setXHasta] = useState('')

  useEffect(() => {
    if (!id) return
    (async () => {
      const a = await leerSaldoDe(id)
      setArt(a)
      if (a) setF({ tipo: a.tipo, codigo: a.codigo || '', nombre: a.nombre, costo: a.costo === null ? '' : String(a.costo), maximo: a.maximo === null ? '' : String(a.maximo), minimo: a.minimo === null ? '' : String(a.minimo), ubicacion: a.ubicacion || '' })
      const r = await buscarMovimientos({ articulo: id }, 5000)
      setMovs([...r.filas].reverse())
    })().catch(e => msg.mal((e as Error).message))
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [id])

  async function guardar() {
    msg.limpiar()
    if (!f.nombre.trim()) { msg.mal('Escriba el nombre del artículo.'); return }
    const num = (v: string, campo: string) => { if (!v.trim()) return null; const n = pNum(v); if (n === null) throw new Error(`${campo}: número no válido`); return n }
    setOcupado(true)
    try {
      const datos = { tipo: f.tipo, codigo: f.codigo.trim() || null, nombre: f.nombre, maximo: num(f.maximo, 'Máximo'), minimo: num(f.minimo, 'Mínimo'), ubicacion: f.ubicacion.trim() || null }
      let artId = id
      if (id) ok(await supabase.from('articulos').update(datos).eq('id', id))
      else {
        const r = ok(await supabase.from('articulos').insert({ ...datos, fecha_creacion: hoyISO(), origen: 'Creado en inventarios' }).select('id').single()) as { id: string }
        artId = r.id
      }
      if (costos && artId) {
        const c = num(f.costo, 'Costo') ?? 0
        if (c < 0) throw new Error('El costo no puede ser negativo.')
        ok(await supabase.from('articulos_costos').upsert({ articulo_id: artId, costo: f.tipo === 'CONTABLE' ? c : 0, costo_fuente: id && art?.costo === c ? art?.costo_fuente : 'Editado a mano', costo_revisar: null }))
      }
      toast(id ? 'Artículo actualizado' : 'Artículo creado', f.nombre.toUpperCase())
      await onGuardado(); onCerrar()
    } catch (e) { msg.mal((e as Error).message) } finally { setOcupado(false) }
  }

  async function cambiarHabilitado() {
    if (!art) return
    msg.limpiar()
    let motivo = ''
    if (!art.inhabilitado) {
      motivo = (window.prompt(`Inhabilitar el código ${art.codigo || ''} · ${art.nombre}\n\nNo se borra: queda en rojo y ya no recibe entradas, salidas ni pedidos de compra.\nEscriba el motivo:`) || '').trim()
      if (!motivo) return
    } else if (!window.confirm(`¿Volver a habilitar ${art.codigo || ''} · ${art.nombre}?`)) return
    setOcupado(true)
    try {
      if (art.inhabilitado) await habilitarArticulo(art.id); else await inhabilitarArticulo(art.id, motivo)
      toast(art.inhabilitado ? 'Código habilitado' : 'Código inhabilitado', art.nombre)
      setArt(await leerSaldoDe(art.id)); await onGuardado()
    } catch (e) { msg.mal((e as Error).message) } finally { setOcupado(false) }
  }

  let corrido = art?.saldo_inicial ?? 0
  return (
    <Modal titulo={id ? (art?.nombre || 'Artículo') : 'Nuevo artículo'} icono="fa-box" onCerrar={onCerrar} ancho="max-w-5xl"
      pie={<>
        <button type="button" className="btn-gris" onClick={onCerrar}>Cerrar</button>
        {puede && art && (art.inhabilitado
          ? <button type="button" className="btn-gris" disabled={ocupado} onClick={() => void cambiarHabilitado()} data-habilitar><i className="fa-solid fa-rotate-left" />Volver a habilitar</button>
          : <button type="button" className="btn-peligro" disabled={ocupado} onClick={() => void cambiarHabilitado()} data-inhabilitar><i className="fa-solid fa-ban" />Inhabilitar código</button>)}
        {puede && <button type="button" className="btn-rojo" disabled={ocupado} onClick={() => void guardar()}><i className="fa-solid fa-floppy-disk" />Guardar</button>}
      </>}>
      {id && !art && <Cargando />}
      {(!id || art) && (
        <>
          {art?.inhabilitado && (
            <div className="rounded-xl border border-red-300 bg-red-50 text-red-700 px-3 py-2 text-sm" data-inhabilitado>
              <i className="fa-solid fa-ban mr-2" /><b>Código inhabilitado</b>{art.inhabilitado_en ? ` desde el ${fD(art.inhabilitado_en.slice(0, 10))}` : ''}: {art.inhabilitado_motivo || 'sin motivo'}. No recibe entradas, salidas ni pedidos de compra; su historia queda guardada.
            </div>
          )}
          {art && (
            <div className="flex flex-wrap gap-2 items-center">
              <PildoraTipo tipo={art.tipo} />
              <span>Saldo actual: <b className={art.saldo < 0 ? 'text-industrial-red' : ''}>{fN(art.saldo)}</b></span>
              {art.id_kardex && <span className="text-slate-400">· {art.id_kardex}</span>}
              {art.costo_revisar && <Pildora tipo="alerta">{art.costo_revisar}</Pildora>}
            </div>
          )}
          <div className="grid grid-cols-2 md:grid-cols-4 gap-3">
            <Campo etiqueta="Tipo">
              <select className="campo-texto" value={f.tipo} disabled={!puede} onChange={e => setF({ ...f, tipo: e.target.value })}><option>CONTABLE</option><option>EXTRACONTABLE</option></select>
            </Campo>
            <Campo etiqueta="Código (sistema)"><input className="campo-texto" value={f.codigo} disabled={!puede} onChange={e => setF({ ...f, codigo: e.target.value.toUpperCase() })} /></Campo>
            <div className="col-span-2"><Campo etiqueta="Artículo"><input className="campo-texto" value={f.nombre} disabled={!puede} onChange={e => setF({ ...f, nombre: e.target.value.toUpperCase() })} /></Campo></div>
            {costos && <Campo etiqueta="Costo unitario (solo contables)" ayuda={art?.costo_fuente ? `Fuente: ${art.costo_fuente}` : undefined}>
              <input className="campo-texto" inputMode="decimal" value={f.tipo === 'CONTABLE' ? f.costo : ''} disabled={!puede || f.tipo !== 'CONTABLE'} onChange={e => setF({ ...f, costo: e.target.value })} />
            </Campo>}
            <Campo etiqueta="Máximo"><input className="campo-texto" inputMode="decimal" value={f.maximo} disabled={!puede} onChange={e => setF({ ...f, maximo: e.target.value })} /></Campo>
            <Campo etiqueta="Mínimo"><input className="campo-texto" inputMode="decimal" value={f.minimo} disabled={!puede} onChange={e => setF({ ...f, minimo: e.target.value })} /></Campo>
            <Campo etiqueta="Ubicación / percha"><input className="campo-texto" value={f.ubicacion} disabled={!puede} onChange={e => setF({ ...f, ubicacion: e.target.value })} /></Campo>
          </div>
          {msg.vista}
          {id && (
            <div>
              <div className="flex flex-wrap items-center gap-2 mb-2">
                <h4 className="font-extrabold text-industrial-navy text-sm mr-auto">Kardex del artículo</h4>
                <label className="text-[11px] text-slate-500">Desde <input type="date" data-kx-desde className="border border-slate-200 rounded-lg px-2 py-1" value={xDesde} onChange={e => setXDesde(e.target.value)} /></label>
                <label className="text-[11px] text-slate-500">Hasta <input type="date" data-kx-hasta className="border border-slate-200 rounded-lg px-2 py-1" value={xHasta} onChange={e => setXHasta(e.target.value)} /></label>
                <button type="button" className="btn-verde" data-kx-excel disabled={!art || !movs} onClick={() => {
                  if (!art || !movs) return
                  if (xDesde && xHasta && xDesde > xHasta) { msg.mal('La fecha «Desde» es mayor que «Hasta».'); return }
                  const n = exportarKardexArticuloExcel(art, movs, xDesde, xHasta, costos)
                  toast('Excel descargado', `${n} movimientos`)
                }}><i className="fa-solid fa-file-excel" />Descargar Excel</button>
              </div>
              {!movs ? <Cargando /> : (
                <div className="border border-slate-200 rounded-xl overflow-auto max-h-[45vh] custom-scrollbar">
                  <table className="w-full text-xs">
                    <thead className="bg-slate-50 text-[10px] uppercase text-slate-500 sticky top-0">
                      <tr><th className="p-2 text-left">Fecha</th><th className="p-2 text-left">Detalle</th><th className="p-2 text-left">OT / Doc.</th><th className="p-2 text-left">Móvil</th>
                        <th className="p-2 text-right">Entrada</th><th className="p-2 text-right">Salida</th><th className="p-2 text-right">Saldo</th>{costos && art?.tipo === 'CONTABLE' && <th className="p-2 text-right">Valor</th>}<th className="p-2 text-left">Registró</th></tr>
                    </thead>
                    <tbody className="divide-y divide-slate-100">
                      <tr className="bg-blue-50/40"><td className="p-2">{fD('2026-08-01')}</td><td className="p-2 font-bold" colSpan={5}>Saldo inicial (conteo 1-ago)</td><td className="p-2 text-right font-bold">{fN(corrido)}</td>{costos && art?.tipo === 'CONTABLE' && <td />}<td /></tr>
                      {movs.map(m => {
                        corrido = Math.round((corrido + Number(m.entrada) - Number(m.salida)) * 1000) / 1000
                        return (
                          <tr key={m.id}>
                            <td className="p-2 whitespace-nowrap">{fD(m.fecha)}</td>
                            <td className="p-2">{m.ajuste && <Pildora tipo="alerta">AJUSTE {m.ajuste}</Pildora>} {m.proveedor || m.observacion || ''}</td>
                            <td className="p-2">{[m.ot_numero || m.ot_referencia, m.factura, m.s3 && `S3 ${m.s3}`].filter(Boolean).join(' · ')}</td>
                            <td className="p-2">{m.movil}</td>
                            <td className="p-2 text-right text-emerald-600">{Number(m.entrada) ? fN(m.entrada) : ''}</td>
                            <td className="p-2 text-right text-industrial-red">{Number(m.salida) ? fN(m.salida) : ''}</td>
                            <td className={'p-2 text-right font-semibold ' + (corrido < 0 ? 'text-industrial-red' : '')}>{fN(corrido)}</td>
                            {costos && art?.tipo === 'CONTABLE' && <td className="p-2 text-right">{fM(m.valor)}</td>}
                            <td className="p-2 text-slate-400">{m.registro}</td>
                          </tr>
                        )
                      })}
                    </tbody>
                  </table>
                </div>
              )}
            </div>
          )}
        </>
      )}
    </Modal>
  )
}
