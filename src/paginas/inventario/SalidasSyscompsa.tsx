/* eslint-disable @typescript-eslint/no-explicit-any */
// Salidas masivas para el S3 del Syscompsa: toma las salidas de artículos CONTABLES del kardex que aún no tienen S3,
// las agrupa como el formato del Syscompsa (NO_PARTE · CENTRO DE CONSUMO · Sub-Centro · Cantidad) y arma el Excel.
// Después de cargarlo en el Syscompsa, se les pone a todas el número de S3 para que no se vuelvan a incluir.
import { useEffect, useState } from 'react'
import * as XLSX from 'xlsx'
import { rpc } from '../../lib/personal'
import { hoyISO } from '../../lib/formato'
import { fD, fN, sumarDias } from '../../lib/inventario'
import { Aviso, Campo, Cargando, Modal, useMensaje } from '../../components/ui'

type R = any

export default function SalidasSyscompsa({ onCerrar, onListo }: { onCerrar: () => void; onListo: () => void }) {
  const msg = useMensaje()
  const [desde, setDesde] = useState(() => sumarDias(hoyISO(), -30))
  const [hasta, setHasta] = useState(hoyISO())
  const [d, setD] = useState<R | null>(null)
  const [s3, setS3] = useState('')
  const [bajado, setBajado] = useState(false)
  const [ocupado, setOcupado] = useState(false)
  const cargar = () => { setD(null); setBajado(false); rpc('salidas_syscompsa', { p_desde: desde, p_hasta: hasta }).then(setD).catch(e => msg.mal((e as Error).message)) }
  useEffect(cargar, [desde, hasta])
  function descargar() {
    const filas = [['NO_PARTE', 'CENTRO DE CONSUMO', 'Sub-Centro', 'Cantidad'], ...d.filas.map((x: R) => [x.no_parte, x.centro, x.subcentro, Number(x.cantidad)])]
    const libro = XLSX.utils.book_new(), ws = XLSX.utils.aoa_to_sheet(filas)
    ws['!cols'] = [{ wch: 22 }, { wch: 26 }, { wch: 14 }, { wch: 10 }]
    XLSX.utils.book_append_sheet(libro, ws, 'Hoja1')
    XLSX.writeFile(libro, `salidas_syscompsa_${desde}_a_${hasta}.xlsx`)
    setBajado(true)
  }
  async function marcar() {
    msg.limpiar()
    if (!s3.trim()) { msg.mal('Escriba el número de S3 que le dio el Syscompsa.'); return }
    if (!window.confirm(`¿Poner el S3 ${s3.trim()} a las ${d.movimientos} salida(s) de este Excel? Ya no volverán a salir aquí.`)) return
    setOcupado(true)
    try { const n = await rpc('marcar_s3_masivo', { p_ids: d.ids, p_s3: s3.trim() }); msg.ok(`${n} salida(s) quedaron con el S3 ${s3.trim()}.`); setS3(''); onListo(); cargar() }
    catch (e) { msg.mal((e as Error).message) } finally { setOcupado(false) }
  }
  return (
    <Modal titulo="Salidas masivas para el S3 del Syscompsa" icono="fa-file-export" ancho="max-w-3xl" onCerrar={onCerrar}
      pie={<button type="button" className="btn-gris" onClick={onCerrar}>Cerrar</button>}>
      <p className="text-xs text-slate-500">Junta las salidas de artículos <b>contables</b> que todavía <b>no tienen S3</b>, sumadas por código, centro de consumo (la unidad o el lugar) y subcentro (preventivo o correctivo), con el formato para cargarlas de una vez en el Syscompsa.</p>
      <div className="flex flex-wrap items-end gap-3">
        <Campo etiqueta="Desde"><input type="date" className="campo-texto" value={desde} onChange={e => setDesde(e.target.value)} /></Campo>
        <Campo etiqueta="Hasta"><input type="date" className="campo-texto" value={hasta} max={hoyISO()} onChange={e => setHasta(e.target.value)} /></Campo>
      </div>
      {!d ? <Cargando /> : <>
        <p className="text-xs"><b>{d.filas.length}</b> línea(s) del formato · <b>{d.movimientos}</b> salida(s) del kardex del {fD(desde)} al {fD(hasta)}.</p>
        {Number(d.sin_centro) > 0 && <Aviso tipo="alerta">{d.sin_centro} salida(s) no tienen unidad ni lugar: salen con el centro de consumo vacío. Complételas en el Excel o corrija el movimiento.</Aviso>}
        <div className="max-h-72 overflow-auto border border-slate-200 rounded-xl" data-syscompsa><table className="w-full text-xs">
          <thead className="bg-slate-50 text-[10px] uppercase text-slate-500 sticky top-0"><tr><th className="p-2 text-left">NO_PARTE</th><th className="p-2 text-left">Centro de consumo</th><th className="p-2 text-left">Sub-Centro</th><th className="p-2 text-right">Cantidad</th></tr></thead>
          <tbody className="divide-y divide-slate-100">{d.filas.map((x: R, i: number) => <tr key={i}><td className="p-2 font-mono" title={x.nombre}>{x.no_parte}</td><td className="p-2">{x.centro || <span className="text-industrial-red">(vacío)</span>}</td>
            <td className="p-2">{x.subcentro}</td><td className="p-2 text-right font-bold">{fN(x.cantidad)}</td></tr>)}</tbody></table>
          {!d.filas.length && <p className="p-4 text-xs text-slate-400">No hay salidas contables sin S3 en esas fechas. 👍</p>}</div>
        {d.filas.length > 0 && <div className="flex flex-wrap items-end gap-2 border-t border-slate-200 pt-3">
          <button type="button" className="btn-rojo" onClick={descargar}><i className="fa-solid fa-file-excel" />1. Descargar Excel para el Syscompsa</button>
          <div className="flex-1" />
          <Campo etiqueta="2. Número de S3 que dio el Syscompsa"><input aria-label="Número de S3" className="campo-texto w-44" value={s3} onChange={e => setS3(e.target.value)} placeholder="Ej. 4521" /></Campo>
          <button type="button" className={bajado ? 'btn-rojo' : 'btn-gris'} disabled={ocupado} onClick={() => void marcar()}><i className="fa-solid fa-check" />Poner el S3 a todas</button>
        </div>}
      </>}
      {msg.vista}
    </Modal>
  )
}
