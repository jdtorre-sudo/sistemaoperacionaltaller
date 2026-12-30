/* eslint-disable @typescript-eslint/no-explicit-any */
// 128: OT de cuadrilla. La abre el controlista de la cuadrilla (permiso «Abrir OT de cuadrilla»);
// después funciona como cualquier OT: el jefe de patio asigna trabajos, técnicos y la cierra.
import { useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import { supabase, mensajeError } from '../lib/supabase'
import { useSesion } from '../lib/sesion'
import { fechaHora, nombreEstado } from '../lib/formato'
import { Aviso, Cargando, PildoraCuadrilla, TituloSeccion } from '../components/ui'

export default function OtCuadrilla() {
  const { tiene } = useSesion()
  const [dias, setDias] = useState(30)
  const [filas, setFilas] = useState<any[] | null>(null)
  const [error, setError] = useState('')
  const [solo, setSolo] = useState<'abiertas' | 'todas'>('abiertas')
  useEffect(() => {
    setFilas(null)
    void supabase.rpc('ot_cuadrilla_lista', { p_dias: dias }).then(r => { if (r.error) setError(mensajeError(r.error)); else setFilas(r.data || []) })
  }, [dias])
  if (!tiene('ot_cuadrilla') && !tiene('operar_ot')) return <Aviso tipo="alerta">Esta pantalla es para quien abre las OT de la cuadrilla.</Aviso>
  const vis = (filas || []).filter(o => solo === 'todas' || (!o.anulado && o.estado !== 'entregado'))
  return (
    <section className="space-y-4">
      <TituloSeccion icono="fa-people-carry-box" titulo="OT de cuadrilla" subtitulo="Abra aquí la orden de trabajo de lo que encontró la cuadrilla. Luego el taller la trabaja como una OT normal y usted ve cómo avanza.">
        <Link to="/ot/nueva?cuadrilla=1" className="btn-rojo" data-nueva-cuadrilla><i className="fa-solid fa-plus" />Nueva OT de cuadrilla</Link>
      </TituloSeccion>
      {error && <Aviso tipo="mal">{error}</Aviso>}
      <div className="flex flex-wrap gap-2 text-xs">
        {(['abiertas', 'todas'] as const).map(k => <button key={k} type="button" onClick={() => setSolo(k)} className={'px-3 py-1 rounded-full border font-bold ' + (solo === k ? 'bg-teal-600 text-white border-teal-700' : 'bg-white text-slate-600 border-slate-200')}>{k === 'abiertas' ? 'Abiertas' : 'Todas'}</button>)}
        <span className="w-px h-5 bg-slate-200 mx-1" />
        {[7, 30, 90].map(d => <button key={d} type="button" onClick={() => setDias(d)} className={'px-3 py-1 rounded-full border font-bold ' + (dias === d ? 'bg-industrial-navy text-white border-industrial-navy' : 'bg-white text-slate-600 border-slate-200')}>Últimos {d} días</button>)}
      </div>
      {!filas ? <Cargando /> : !vis.length ? <p className="text-sm text-slate-400">No hay OT de cuadrilla {solo === 'abiertas' ? 'abiertas' : 'en este periodo'}.</p> :
        <div className="grid md:grid-cols-2 xl:grid-cols-3 gap-3">
          {vis.map(o => (
            <Link key={o.id} to={`/ot/${o.id}`} data-ot-cuadrilla={o.numero} className="block p-4 rounded-2xl border bg-teal-50 border-teal-300 hover:border-teal-600 text-xs space-y-1.5">
              <div className="flex items-center gap-2"><b className="text-industrial-blue text-sm">{o.codigo || 'Sin unidad'}{o.placa ? ` · ${o.placa}` : ''}</b><span className="flex-1" /><span className="font-mono bg-slate-200 px-2 rounded-full">{o.numero}</span></div>
              <div className="flex items-center gap-2"><PildoraCuadrilla /><span className={'font-bold ' + (o.anulado ? 'text-red-700' : o.estado === 'entregado' ? 'text-emerald-700' : 'text-amber-700')}>{o.anulado ? 'Anulada' : nombreEstado(o.estado)}</span></div>
              {o.falla && <p className="text-slate-700 line-clamp-2">{o.falla}</p>}
              <p className="text-slate-500">Abierta {fechaHora(o.fecha_apertura)}{o.abierta_por ? ` por ${o.abierta_por}` : ''}</p>
              <p className="text-slate-500">{o.trabajos} trabajos · {o.trabajos_abiertos} por terminar{o.fecha_cierre ? ` · cerrada ${fechaHora(o.fecha_cierre)}` : ''}</p>
            </Link>))}
        </div>}
    </section>
  )
}
