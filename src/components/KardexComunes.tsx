// Piezas comunes del kardex: pedir la clave de aprobación y elegir el período de un reporte.
import { useState } from 'react'
import { finMes, fD, nombreMes } from '../lib/inventario'
import { hoyISO } from '../lib/formato'
import { SIS, vk } from '../lib/motor'
import type { Periodo } from '../lib/reportesKardex'
import { Campo, Modal, useMensaje } from './ui'

/** Pide la clave de aprobación y ejecuta la acción con ella (la base la verifica). */
export function PedirClave({ titulo, motivo, onCerrar, onAprobar }: { titulo?: string; motivo: string; onCerrar: () => void; onAprobar: (clave: string) => Promise<void> }) {
  const [clave, setClave] = useState('')
  const [ocupado, setOcupado] = useState(false)
  const msg = useMensaje()
  async function ir() {
    if (!clave) return
    setOcupado(true); msg.limpiar()
    try { await onAprobar(clave); onCerrar() } catch (e) { msg.mal((e as Error).message) } finally { setOcupado(false) }
  }
  return (
    <Modal titulo={titulo || 'Requiere clave de aprobación'} icono="fa-lock" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" disabled={ocupado || !clave} onClick={() => void ir()}>Aprobar</button></>}>
      <p className="text-slate-600">{motivo}</p>
      <Campo etiqueta="Clave de aprobación"><input type="password" autoFocus className="campo-texto" autoComplete="off" value={clave} onChange={e => setClave(e.target.value)} onKeyDown={e => e.key === 'Enter' && void ir()} /></Campo>
      <p className="text-[11px] text-slate-400">Se necesita el permiso “Aprobar ajustes”. La clave la define el maestro en Maestros → Parámetros y clave.</p>
      {msg.vista}
    </Modal>
  )
}

/** Período del reporte (mensual, anual o rango) y salida en Excel o PDF. */
export function ModalPeriodo({ titulo, conSistemas, onCerrar, onGenerar }: {
  titulo: string; conSistemas?: boolean; onCerrar: () => void; onGenerar: (p: Periodo, formato: 'xlsx' | 'pdf') => void
}) {
  const hoy = hoyISO(), m0 = hoy.slice(0, 7)
  const [tipo, setTipo] = useState('mes'); const [mes, setMes] = useState(m0); const [anio, setAnio] = useState(hoy.slice(0, 4))
  const [d1, setD1] = useState(m0 + '-01'); const [d2, setD2] = useState(hoy)
  const [sis, setSis] = useState<string[]>(SIS.map(s => s.id)); const [movil, setMovil] = useState('')
  const periodo = (): Periodo => {
    const extra = conSistemas ? { sis, movil: movil.trim() ? vk(movil) : undefined } : {}
    if (tipo === 'mes') return { desde: mes + '-01', hasta: finMes(mes), label: nombreMes(mes), ...extra }
    if (tipo === 'anio') return { desde: anio + '-01-01', hasta: anio + '-12-31', label: 'Año ' + anio, ...extra }
    return { desde: d1, hasta: d2, label: fD(d1) + ' al ' + fD(d2), ...extra }
  }
  return (
    <Modal titulo={titulo} icono="fa-file-lines" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button>
        <button type="button" className="btn-verde" onClick={() => { onGenerar(periodo(), 'xlsx'); onCerrar() }}><i className="fa-solid fa-file-excel" />Excel</button>
        <button type="button" className="btn-rojo" onClick={() => { onGenerar(periodo(), 'pdf'); onCerrar() }}><i className="fa-solid fa-print" />PDF</button></>}>
      <Campo etiqueta="Período"><select className="campo-texto" value={tipo} onChange={e => setTipo(e.target.value)}><option value="mes">Mensual</option><option value="anio">Anual</option><option value="rango">Rango de fechas</option></select></Campo>
      {tipo === 'mes' && <Campo etiqueta="Mes"><input type="month" className="campo-texto" value={mes} onChange={e => setMes(e.target.value)} /></Campo>}
      {tipo === 'anio' && <Campo etiqueta="Año"><input className="campo-texto" value={anio} onChange={e => setAnio(e.target.value)} /></Campo>}
      {tipo === 'rango' && <div className="grid grid-cols-2 gap-3"><Campo etiqueta="Desde"><input type="date" className="campo-texto" value={d1} onChange={e => setD1(e.target.value)} /></Campo><Campo etiqueta="Hasta"><input type="date" className="campo-texto" value={d2} onChange={e => setD2(e.target.value)} /></Campo></div>}
      {conSistemas && <>
        <Campo etiqueta="Sistemas">
          <div className="flex flex-wrap gap-3">{SIS.map(s => (
            <label key={s.id} className="flex items-center gap-1 text-xs"><input type="checkbox" checked={sis.includes(s.id)} onChange={e => setSis(e.target.checked ? [...sis, s.id] : sis.filter(x => x !== s.id))} />{s.n}</label>
          ))}</div>
        </Campo>
        <Campo etiqueta="Móvil (opcional)"><input className="campo-texto" placeholder="Todos" value={movil} onChange={e => setMovil(e.target.value)} /></Campo>
      </>}
    </Modal>
  )
}
