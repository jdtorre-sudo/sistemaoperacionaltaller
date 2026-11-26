// Maestros → Turnos: horario de cada turno y días de la semana en que aplica.
import { hm, jornadaTurno } from '../lib/formato'
import { useEffect, useState } from 'react'
import { supabase, ok, mensajeError } from '../lib/supabase'
import { useSesion } from '../lib/sesion'
import { invalidarCatalogos } from '../lib/catalogos'
import type { Turno } from '../lib/tipos'
import { Aviso, Campo, MarcaJornada, Modal, Pildora, TituloSeccion, useMensaje, useToast } from '../components/ui'

export const DIAS = ['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom']
export function horasTurno(t: Pick<Turno, 'hora_inicio' | 'hora_fin' | 'descanso_min'>) {
  const m = (h: string) => { const [a, b] = h.split(':').map(Number); return a * 60 + b }
  let d = m(t.hora_fin) - m(t.hora_inicio); if (d <= 0) d += 1440
  return Math.round((d - (t.descanso_min || 0)) / 60 * 100) / 100
}

export default function Turnos() {
  const { esMaestro } = useSesion()
  const toast = useToast()
  const [lista, setLista] = useState<Turno[]>([])
  const [form, setForm] = useState<Turno | null | undefined>(undefined)
  const cargar = async () => setLista(ok(await supabase.from('turnos').select('*').order('orden')) as Turno[])
  useEffect(() => { void cargar() }, [])
  return (
    <div className="space-y-4">
      <TituloSeccion icono="fa-clock" titulo="Turnos" subtitulo="Horario de cada turno. Si termina antes de la hora de inicio, cruza la medianoche (turno nocturno). ☀ Día = diurno y sábados · 🌙 Noche = nocturno y domingos. Las horas del turno son las horas presentes del día en la asistencia.">
        {esMaestro && <button type="button" className="btn-rojo" onClick={() => setForm(null)}><i className="fa-solid fa-plus" />Nuevo turno</button>}
      </TituloSeccion>
      <div className="grid md:grid-cols-2 xl:grid-cols-3 gap-3">
        {lista.map(t => (
          <button key={t.id} type="button" disabled={!esMaestro} onClick={() => setForm(t)} className="tarjeta p-4 text-left space-y-1 hover:shadow-md disabled:hover:shadow-sm">
            <div className="flex items-center gap-2"><MarcaJornada j={jornadaTurno(t)} /><b className="text-industrial-navy">{t.nombre}</b>{!t.activo && <Pildora tipo="neutro">INACTIVO</Pildora>}</div>
            <p className="text-sm font-bold">{t.hora_inicio.slice(0, 5)} – {t.hora_fin.slice(0, 5)} <span className="text-xs text-slate-500 font-normal">· {hm(horasTurno(t))} h{t.descanso_min ? ` (descanso ${t.descanso_min} min)` : ''}</span></p>
            <p className="text-xs text-slate-500">{t.dias.slice().sort().map(d => DIAS[d - 1]).join(' · ')}</p>
          </button>
        ))}
      </div>
      {form !== undefined && <FormTurno turno={form} onCerrar={() => setForm(undefined)} onGuardado={async () => { await cargar(); await invalidarCatalogos(); toast('Turno guardado') }} />}
    </div>
  )
}

function FormTurno({ turno, onCerrar, onGuardado }: { turno: Turno | null; onCerrar: () => void; onGuardado: () => Promise<void> }) {
  const msg = useMensaje()
  const [v, setV] = useState({ nombre: turno?.nombre || '', hora_inicio: turno?.hora_inicio.slice(0, 5) || '09:00', hora_fin: turno?.hora_fin.slice(0, 5) || '18:00',
    descanso_min: String(turno?.descanso_min ?? 0), dias: turno?.dias || [1, 2, 3, 4, 5], orden: String(turno?.orden ?? 10), activo: turno?.activo ?? true })
  async function guardar() {
    if (!v.nombre.trim()) { msg.mal('Escriba el nombre del turno.'); return }
    if (!v.dias.length) { msg.mal('Marque al menos un día.'); return }
    const datos = { nombre: v.nombre.trim(), hora_inicio: v.hora_inicio, hora_fin: v.hora_fin, descanso_min: Number(v.descanso_min) || 0, dias: v.dias, orden: Number(v.orden) || 0, activo: v.activo }
    try {
      if (turno) ok(await supabase.from('turnos').update(datos).eq('id', turno.id)); else ok(await supabase.from('turnos').insert(datos))
      await onGuardado(); onCerrar()
    } catch (e) { msg.mal(mensajeError(e)) }
  }
  return (
    <Modal titulo={turno ? 'Editar turno' : 'Nuevo turno'} icono="fa-clock" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" onClick={() => void guardar()}>Guardar</button></>}>
      <Campo etiqueta="Nombre"><input className="campo-texto" value={v.nombre} onChange={e => setV({ ...v, nombre: e.target.value })} /></Campo>
      <div className="grid grid-cols-3 gap-3">
        <Campo etiqueta="Entrada"><input type="time" className="campo-texto" value={v.hora_inicio} onChange={e => setV({ ...v, hora_inicio: e.target.value })} /></Campo>
        <Campo etiqueta="Salida"><input type="time" className="campo-texto" value={v.hora_fin} onChange={e => setV({ ...v, hora_fin: e.target.value })} /></Campo>
        <Campo etiqueta="Descanso (min)"><input className="campo-texto" inputMode="numeric" value={v.descanso_min} onChange={e => setV({ ...v, descanso_min: e.target.value })} /></Campo>
      </div>
      <p className="text-xs text-slate-500">Horas del turno: <b>{hm(horasTurno({ hora_inicio: v.hora_inicio, hora_fin: v.hora_fin, descanso_min: Number(v.descanso_min) || 0 }))} h</b></p>
      <Campo etiqueta="Días">
        <div className="flex flex-wrap gap-1.5">{DIAS.map((d, i) => (
          <button key={d} type="button" onClick={() => setV({ ...v, dias: v.dias.includes(i + 1) ? v.dias.filter(x => x !== i + 1) : [...v.dias, i + 1] })}
            className={'px-3 py-1.5 rounded-lg text-xs font-bold border ' + (v.dias.includes(i + 1) ? 'bg-industrial-navy text-white border-industrial-navy' : 'bg-white border-slate-200')}>{d}</button>
        ))}</div>
      </Campo>
      <div className="grid grid-cols-2 gap-3">
        <Campo etiqueta="Orden"><input className="campo-texto" inputMode="numeric" value={v.orden} onChange={e => setV({ ...v, orden: e.target.value })} /></Campo>
        <label className="flex items-center gap-2 text-xs mt-6"><input type="checkbox" checked={v.activo} onChange={e => setV({ ...v, activo: e.target.checked })} /> Activo</label>
      </div>
      <Aviso tipo="info">Para el horario de sábado y domingo cree un turno por grupo (por ejemplo, “Sábado · grupo mañana”) y márquelo en la asistencia del día.</Aviso>
      {msg.vista}
    </Modal>
  )
}
