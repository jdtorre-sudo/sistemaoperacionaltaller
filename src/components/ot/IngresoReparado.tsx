// 100: OT de reparación (o fabricación) para stock, sin unidad: el bodeguero registra aquí lo que entra a bodega.
// Cada ingreso es una entrada del kardex ligada a la OT (se anula como cualquier movimiento del kardex).
import { useEffect, useMemo, useState } from 'react'
import { supabase, ok, mensajeError } from '../../lib/supabase'
import { useSesion } from '../../lib/sesion'
import { fN, leerSaldos, norm, pNum, type SaldoArticulo } from '../../lib/inventario'
import { fecha } from '../../lib/formato'
import { Aviso, BotonAnular, Campo, Modal, useToast } from '../ui'

type R = Record<string, any>

export function IngresoReparado({ ot }: { ot: R }) {
  const { tiene } = useSesion()
  const toast = useToast()
  const bodega = tiene('bodega')
  const [filas, setFilas] = useState<R[] | null>(null)
  const [abrir, setAbrir] = useState(false)
  async function cargar() {
    const r = await supabase.from('movimientos_inventario').select('id, fecha, entrada, observacion, anulado, articulos(codigo, nombre)')
      .eq('orden_trabajo_id', ot.id).gt('entrada', 0).eq('anulado', false).order('fecha')
    setFilas((r.data || []) as R[])
  }
  useEffect(() => { void cargar() }, [ot.id])
  const total = (filas || []).reduce((a, f) => a + Number(f.entrada), 0)
  return (
    <div className="border-2 border-emerald-300 bg-emerald-50/50 rounded-2xl p-3 space-y-2" data-ingreso-reparado>
      <div className="flex flex-wrap items-center gap-2">
        <p className="font-black text-emerald-800 text-sm"><i className="fa-solid fa-warehouse mr-1" />Lo reparado que entra a bodega</p>
        <span className="text-xs text-slate-600">{ot.fabricacion_descripcion}{ot.fabricacion_cantidad ? ` · se planificaron ${ot.fabricacion_cantidad}` : ''}</span>
        <span className="flex-1" />
        {bodega && !ot.anulado && <button type="button" className="btn-rojo !py-1 text-xs" data-nuevo-ingreso onClick={() => setAbrir(true)}><i className="fa-solid fa-plus" />Registrar ingreso a bodega</button>}
      </div>
      <p className="text-[11px] text-slate-500">Lo registra el bodeguero cuando recibe lo reparado: suma al saldo del kardex del artículo, con esta OT como referencia.</p>
      {!filas ? <p className="text-xs text-slate-400">Cargando…</p> : !filas.length ? <p className="text-xs text-slate-400 italic">Todavía no entra nada a bodega.</p> : (
        <table className="w-full text-xs bg-white rounded-xl overflow-hidden">
          <thead><tr className="text-left text-slate-500 border-b"><th className="p-2">Fecha</th><th className="p-2">Artículo</th><th className="p-2 text-right">Cantidad</th><th className="p-2">Observación</th>{bodega && <th className="p-2" />}</tr></thead>
          <tbody>{filas.map(f => (
            <tr key={f.id} className="border-b border-slate-100" data-fila-ingreso>
              <td className="p-2 whitespace-nowrap">{fecha(f.fecha + 'T12:00:00')}</td>
              <td className="p-2"><b>{f.articulos?.nombre}</b> <span className="text-slate-400">{f.articulos?.codigo}</span></td>
              <td className="p-2 text-right font-bold">{fN(f.entrada)}</td>
              <td className="p-2 text-slate-500">{f.observacion}</td>
              {bodega && <td className="p-2 text-right"><BotonAnular onAnular={async m => {
                try { ok(await supabase.from('movimientos_inventario').update({ anulado: true, anulado_motivo: m }).eq('id', f.id)); toast('Ingreso anulado'); await cargar() }
                catch (e) { toast('No se pudo anular', mensajeError(e), 'alerta') }
              }} /></td>}
            </tr>))}
            <tr className="bg-emerald-50"><td className="p-2 font-black" colSpan={2}>Total ingresado</td><td className="p-2 text-right font-black">{fN(total)}</td><td colSpan={bodega ? 2 : 1} /></tr>
          </tbody>
        </table>
      )}
      {abrir && <ModalIngreso ot={ot} onCerrar={() => setAbrir(false)} onListo={async (msg) => { toast('Ingreso registrado', msg); setAbrir(false); await cargar() }} />}
    </div>
  )
}

function ModalIngreso({ ot, onCerrar, onListo }: { ot: R; onCerrar: () => void; onListo: (msg: string) => Promise<void> }) {
  const [articulos, setArticulos] = useState<SaldoArticulo[] | null>(null)
  const [buscar, setBuscar] = useState('')
  const [art, setArt] = useState<SaldoArticulo | null>(null)
  const [cant, setCant] = useState(String(ot.fabricacion_cantidad || ''))
  const [obs, setObs] = useState('')
  const [error, setError] = useState(''), [ocupado, setOcupado] = useState(false)
  useEffect(() => { void leerSaldos().then(setArticulos).catch(e => setError(mensajeError(e))) }, [])
  const resultados = useMemo(() => {
    const q = norm(buscar.trim()); if (!q || !articulos) return []
    return articulos.filter(a => norm(`${a.codigo || ''} ${a.nombre}`).includes(q)).slice(0, 30)
  }, [buscar, articulos])
  async function guardar() {
    setError('')
    const c = pNum(cant)
    if (!art) return setError('Elija el artículo que entra a bodega.')
    if (!c || c <= 0) return setError('La cantidad debe ser mayor a 0.')
    setOcupado(true)
    try {
      ok(await supabase.rpc('ingresar_reparado_ot', { p: { orden_trabajo_id: ot.id, articulo_id: art.id, cantidad: c, observacion: obs } }))
      await onListo(`${fN(c)} × ${art.nombre} entran a bodega.`)
    } catch (e) { setError(mensajeError(e)) } finally { setOcupado(false) }
  }
  return (
    <Modal titulo="Ingreso a bodega de lo reparado" icono="fa-warehouse" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" data-guardar-ingreso disabled={ocupado} onClick={() => void guardar()}>Registrar ingreso</button></>}>
      {art ? (
        <div className="flex items-center gap-2 bg-slate-50 border border-slate-200 rounded-xl p-2 text-xs">
          <div className="flex-1"><b>{art.nombre}</b> <span className="text-slate-400">{art.codigo}</span><div>Saldo actual <b>{fN(art.saldo)}</b></div></div>
          <button type="button" className="btn-gris" onClick={() => setArt(null)}>Cambiar</button>
        </div>
      ) : (
        <Campo etiqueta="Artículo (código o nombre)">
          <input className="campo-texto" autoFocus aria-label="Buscar artículo" placeholder={articulos ? 'Escriba el código o parte del nombre…' : 'Cargando artículos…'} value={buscar} onChange={e => setBuscar(e.target.value)} />
          {resultados.length > 0 && <div className="border border-slate-200 rounded-xl mt-1 max-h-56 overflow-auto divide-y divide-slate-100">
            {resultados.map(a => <button key={a.id} type="button" className="w-full text-left px-3 py-2 text-xs hover:bg-blue-50 flex gap-2" onClick={() => setArt(a)}>
              <span className="flex-1"><b>{a.nombre}</b> <span className="text-slate-400">{a.codigo}</span></span><span className="font-bold">{fN(a.saldo)}</span></button>)}</div>}
          {articulos && buscar.trim() && !resultados.length && <p className="text-[11px] text-industrial-red mt-1">No hay artículos con ese código o nombre. Créelo en Inventarios → Saldo actual.</p>}
        </Campo>
      )}
      <div className="grid grid-cols-2 gap-3">
        <Campo etiqueta="Cantidad que entra"><input className="campo-texto" inputMode="decimal" aria-label="Cantidad" value={cant} onChange={e => setCant(e.target.value)} /></Campo>
        <Campo etiqueta="Observación (opcional)"><input className="campo-texto" value={obs} onChange={e => setObs(e.target.value)} /></Campo>
      </div>
      {error && <Aviso tipo="mal">{error}</Aviso>}
    </Modal>
  )
}
