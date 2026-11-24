// Calendario mensual del taller (o del técnico): ausencias por día, feriados y alerta por taller.
import { useEffect, useState } from 'react'
import { leerCalendario, nombreAusencia, sumar, type DiaCal } from '../lib/personal'
import { nombreTaller } from '../lib/formato'
import { Cargando, Pildora } from './ui'

const CORTO: Record<string, string> = { vacaciones: 'Vac.', dia_libre: 'Libre', permiso: 'Permiso', licencia_medica: 'Lic. méd.', falta: 'Falta' }
const MESES = ['Enero', 'Febrero', 'Marzo', 'Abril', 'Mayo', 'Junio', 'Julio', 'Agosto', 'Septiembre', 'Octubre', 'Noviembre', 'Diciembre']

export function CalendarioPersonal({ propio, version }: { propio?: boolean; version?: unknown }) {
  const hoy = new Date()
  const [mes, setMes] = useState({ y: hoy.getFullYear(), m: hoy.getMonth() })
  const [d, setD] = useState<DiaCal | null>(null)
  const ini = `${mes.y}-${String(mes.m + 1).padStart(2, '0')}-01`
  const fin = sumar(`${mes.m === 11 ? mes.y + 1 : mes.y}-${String(mes.m === 11 ? 1 : mes.m + 2).padStart(2, '0')}-01`, -1)
  useEffect(() => { setD(null); leerCalendario(ini, fin).then(setD).catch(() => setD({ feriados: [], max_ausentes: 2, ausencias: [] })) }, [ini, fin, version])
  const primero = new Date(ini + 'T12:00:00').getDay(), vacios = (primero + 6) % 7
  const dias: string[] = []; for (let f = ini; f <= fin; f = sumar(f, 1)) dias.push(f)
  const mover = (n: number) => setMes(x => { const t = new Date(x.y, x.m + n, 1); return { y: t.getFullYear(), m: t.getMonth() } })
  return (
    <div className="tarjeta p-4 space-y-3">
      <div className="flex items-center gap-2">
        <button type="button" className="btn-gris !px-2.5" onClick={() => mover(-1)} aria-label="Mes anterior"><i className="fa-solid fa-chevron-left" /></button>
        <h3 className="font-extrabold text-industrial-navy w-44 text-center">{MESES[mes.m]} {mes.y}</h3>
        <button type="button" className="btn-gris !px-2.5" onClick={() => mover(1)} aria-label="Mes siguiente"><i className="fa-solid fa-chevron-right" /></button>
        {!propio && d && <span className="text-xs text-slate-500 ml-2">Alerta si faltan más de <b>{d.max_ausentes}</b> técnicos del mismo taller en un día.</span>}
      </div>
      {!d ? <Cargando /> : (
        <div className="grid grid-cols-7 gap-1 text-xs">
          {['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom'].map(x => <div key={x} className="text-center text-[10px] font-black uppercase text-slate-400 py-1">{x}</div>)}
          {Array.from({ length: vacios }).map((_, i) => <div key={'v' + i} />)}
          {dias.map(f => {
            const aus = d.ausencias.filter(a => a.fecha === f), fer = d.feriados.find(x => x.fecha === f)
            const porTaller: Record<string, number> = {}
            for (const a of aus) if (a.estado !== 'solicitado') { const t = a.especialidad === 'soldadura' ? 'soldadura' : 'mecanica'; porTaller[t] = (porTaller[t] || 0) + 1 }
            const alerta = !propio && Object.entries(porTaller).filter(([, n]) => n > d.max_ausentes)
            const esHoy = f === new Date().toISOString().slice(0, 10)
            return (
              <div key={f} data-dia={f} className={'min-h-[86px] rounded-xl border p-1.5 space-y-1 ' + (alerta && alerta.length ? 'border-industrial-red bg-red-50/60' : fer ? 'border-amber-300 bg-amber-50/60' : 'border-slate-200 bg-white') + (esHoy ? ' ring-2 ring-industrial-blue' : '')}>
                <div className="flex justify-between"><b className="text-slate-600">{Number(f.slice(8))}</b>{fer && <span className="text-[9px] font-bold text-amber-700 truncate" title={fer.nombre}>Feriado</span>}</div>
                {aus.slice(0, 4).map(a => (
                  <div key={a.tecnico_id + a.tipo} className={'rounded px-1 py-0.5 text-[10px] font-bold truncate ' + (a.estado === 'solicitado' ? 'bg-amber-100 text-amber-800' : a.tipo === 'vacaciones' ? 'bg-rose-100 text-rose-700' : a.tipo === 'falta' ? 'bg-red-200 text-red-800' : 'bg-blue-100 text-industrial-blue')}
                    title={`${a.codigo} ${a.nombres} · ${nombreAusencia(a.tipo)}${a.estado === 'solicitado' ? ' (pendiente)' : ''}`}>{propio ? nombreAusencia(a.tipo) : a.codigo} {!propio && <span className="font-normal">{CORTO[a.tipo] || nombreAusencia(a.tipo)}</span>}</div>
                ))}
                {aus.length > 4 && <div className="text-[10px] text-slate-500">+{aus.length - 4} más</div>}
                {alerta && alerta.map(([t, n]) => <div key={t} className="text-[9px] font-black text-industrial-red">⚠ {n} fuera · {nombreTaller(t)}</div>)}
              </div>
            )
          })}
        </div>
      )}
      <div className="flex flex-wrap gap-2 text-[10px]"><Pildora tipo="alerta">Pendiente de aprobar</Pildora><Pildora tipo="mal">Vacaciones</Pildora><Pildora tipo="info">Día libre / permiso / licencia</Pildora><Pildora tipo="neutro">Feriado (se trabaja)</Pildora></div>
    </div>
  )
}
