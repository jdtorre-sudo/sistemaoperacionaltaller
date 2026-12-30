import { useEffect, useState } from 'react'
import { Link, useNavigate, useSearchParams } from 'react-router-dom'
import { useFiltroUrl } from '../lib/navegacion'
import { supabase, ok, mensajeError } from '../lib/supabase'
import { useSesion } from '../lib/sesion'
import { duracion, fecha, nombreEstado } from '../lib/formato'
import { horasTxt, nombreTipoOT, tituloOT, type FilaOT, PERIODOS_OT, rangoPeriodoOT, turnoOT } from '../lib/ot'
import { Aviso, CLASE_PARADO, PildoraParado, CLASE_RENTADO, CLASE_RESCATE, PildoraRescate, CLASE_CUADRILLA, PildoraCuadrilla, pasaPropiedad, type FiltroPropiedad, Cargando, Kpi, LeyendaPropiedad, Pildora, PildoraRentado, Segmentado, TituloSeccion } from '../components/ui'

/** OT de un montacargas (061): se diferencian en ámbar y con su filtro. */
export const esMC = (o: { tipo_vehiculo?: string | null; es_montacargas?: boolean }) => o.es_montacargas ?? /montacarg/i.test(o.tipo_vehiculo || '')

/** Lista de órdenes de trabajo: tarjetas de OT abiertas y búsqueda (técnicos, bodega y supervisores). */
export default function Ordenes() {
  const { tiene, perfil } = useSesion()
  const nav = useNavigate()
  const [vista, setVista] = useFiltroUrl('ver', 'abiertas')
  const [ots, setOts] = useState<FilaOT[] | null>(null)
  const [texto, setTexto] = useFiltroUrl('buscar', '')
  const [prop, setProp] = useFiltroUrl('propiedad', '') as [FiltroPropiedad, (v: FiltroPropiedad) => void]
  const [params] = useSearchParams()
  const [equipo, setEquipo] = useState(params.get('equipo') === 'montacargas' ? 'montacargas' : '')
  // 100: apartado de OT de unidades paradas
  const [soloParados, setSoloParados] = useFiltroUrl('parados', '')
  const [soloCuadrilla, setSoloCuadrilla] = useFiltroUrl('cuadrilla', '')
  const [error, setError] = useState('')
  // 091: filtro por fecha de ingreso y por turno (día / noche)
  const [periodo, setPeriodo] = useFiltroUrl('fecha', '')
  const [desde, setDesde] = useFiltroUrl('desde', '')
  const [hasta, setHasta] = useFiltroUrl('hasta', '')
  const [turnoF, setTurnoF] = useFiltroUrl('turno', '')
  const [noche, setNoche] = useState(19)
  useEffect(() => { void supabase.from('configuracion').select('valor').eq('clave', 'hora_inicio_turno_noche').maybeSingle().then(({ data }) => { const n = Number(data?.valor); if (Number.isFinite(n) && n > 0) setNoche(n) }) }, [])
  const rango = rangoPeriodoOT(periodo, desde, hasta)

  useEffect(() => {
    setOts(null)
    let q = supabase.from('v_ot_lista').select('*').eq('formato', 'segmentos')
    if (rango) q = q.gte('fecha_apertura', rango[0] + 'T00:00:00-05:00').lte('fecha_apertura', rango[1] + 'T23:59:59-05:00')
    q = vista === 'abiertas' ? q.eq('anulado', false).neq('estado', 'entregado').order('fecha_apertura') : q.or('estado.eq.entregado,anulado.eq.true').order('fecha_apertura', { ascending: false }).limit(rango ? 1000 : 200)
    q.then(r => setOts(ok(r) as FilaOT[]), e => setError(mensajeError(e)))
  }, [vista, rango?.[0], rango?.[1]])

  const t = texto.trim().toUpperCase()
  const buscadas = (ots || []).filter(o => !t || o.numero.includes(t) || (o.codigo || '').toUpperCase().includes(t) || (o.placa || '').toUpperCase().replace(/-/g, '').includes(t.replace(/-/g, '')) || (o.fabricacion_descripcion || '').toUpperCase().includes(t))
  const visibles = buscadas.filter(o => pasaPropiedad(prop, o.propiedad === 'rentado') && (!equipo || (equipo === 'montacargas') === esMC(o)) && (!soloParados || !!o.unidad_parada) && (!soloCuadrilla || o.motivo_ingreso === 'cuadrilla') && (!turnoF || turnoOT(o.fecha_apertura, noche) === turnoF))
  const nTurno = (k: string) => buscadas.filter(o => turnoOT(o.fecha_apertura, noche) === k).length
  const abiertas = vista === 'abiertas' ? ots || [] : []

  return (
    <section className="space-y-6">
      <TituloSeccion icono="fa-clipboard-list" titulo="Órdenes de trabajo" subtitulo="Busque por número de OT, código o placa. Toque una tarjeta para ver la OT completa por segmentos.">
        {tiene('operar_ot') && perfil?.rol !== 'lider_taller' && <Link to="/ot/nueva" className="btn-rojo"><i className="fa-solid fa-plus" />Nueva OT</Link>}
      </TituloSeccion>
      {vista === 'abiertas' && ots && (
        <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-4">
          <Kpi titulo="OT abiertas" valor={abiertas.length} icono="fa-clipboard-list" />
          <button type="button" className="text-left" data-kpi-parados onClick={() => setSoloParados(soloParados ? '' : '1')} title="Ver solo las OT de unidades paradas"><Kpi titulo="Unidades paradas" valor={abiertas.filter(o => o.unidad_parada).length} icono="fa-circle-stop" tono="rojo" /></button>
          <Kpi titulo="Trabajos abiertos" valor={abiertas.reduce((a, o) => a + o.trabajos_abiertos, 0)} icono="fa-screwdriver-wrench" tono="ambar" />
          <Kpi titulo="Imprevistos por validar" valor={abiertas.reduce((a, o) => a + o.imprevistos_pendientes, 0)} icono="fa-clock" tono="verde" />
        </div>
      )}
      <div className="flex flex-col sm:flex-row gap-3 sm:items-center">
        <div className="w-full sm:w-72"><Segmentado opciones={[{ k: 'abiertas', n: 'ABIERTAS' }, { k: 'cerradas', n: 'CERRADAS / ANULADAS' }]} valor={vista} onChange={setVista} /></div>
        <div className="relative flex-1 max-w-sm"><i className="fa-solid fa-magnifying-glass absolute left-3 top-3 text-slate-400 text-xs" />
          <input className="campo-texto pl-8" placeholder="OT, código o placa…" value={texto} onChange={e => setTexto(e.target.value)} /></div>
      </div>
      <div className="flex flex-wrap items-center gap-3">
        <LeyendaPropiedad valor={prop} onChange={setProp} propias={buscadas.filter(o => o.propiedad !== 'rentado').length} rentadas={buscadas.filter(o => o.propiedad === 'rentado').length} />
        <button type="button" data-filtro-parados onClick={() => setSoloParados(soloParados ? '' : '1')} className={'px-2.5 py-1 rounded-full border font-bold text-[11px] ' + (soloParados ? 'bg-red-600 text-white border-red-700' : 'bg-white text-red-700 border-red-300')}>
          <i className="fa-solid fa-circle-stop mr-1" />Parados ({buscadas.filter(o => o.unidad_parada).length})</button>
        <button type="button" data-filtro-cuadrilla onClick={() => setSoloCuadrilla(soloCuadrilla ? '' : '1')} className={'px-2.5 py-1 rounded-full border font-bold text-[11px] ' + (soloCuadrilla ? 'bg-teal-600 text-white border-teal-700' : 'bg-white text-teal-700 border-teal-300')}>
          <i className="fa-solid fa-people-carry-box mr-1" />Cuadrilla ({buscadas.filter(o => o.motivo_ingreso === 'cuadrilla').length})</button>
        <div className="flex gap-1 text-[11px]" data-filtro-equipo>
          {[{ k: '', n: 'Todos los equipos' }, { k: 'camiones', n: `Camiones (${buscadas.filter(o => !esMC(o)).length})` }, { k: 'montacargas', n: `Montacargas (${buscadas.filter(esMC).length})` }].map(x =>
            <button key={x.k} type="button" data-equipo={x.k || 'todos'} onClick={() => setEquipo(x.k)} className={'px-2.5 py-1 rounded-full border font-bold ' + (equipo === x.k ? (x.k === 'montacargas' ? 'bg-amber-500 text-white border-amber-500' : 'bg-industrial-navy text-white border-industrial-navy') : 'bg-white text-slate-600 border-slate-200')}>
              {x.k === 'montacargas' && <i className="fa-solid fa-dolly mr-1" />}{x.n}</button>)}
        </div>
      </div>
      <div className="flex flex-wrap items-center gap-2 text-[11px]" data-filtro-fecha>
        <span className="font-bold text-slate-500"><i className="fa-solid fa-calendar-day mr-1" />Ingreso:</span>
        {PERIODOS_OT.map(([k, n]) => <button key={k || 'todas'} type="button" data-periodo={k || 'todas'} onClick={() => setPeriodo(k)}
          className={'px-2.5 py-1 rounded-full border font-bold ' + (periodo === k ? 'bg-industrial-navy text-white border-industrial-navy' : 'bg-white text-slate-600 border-slate-200')}>{n}</button>)}
        {periodo === 'rango' && <span className="flex items-center gap-1"><input type="date" aria-label="Desde" className="campo-texto !py-1 w-auto" value={desde} onChange={e => setDesde(e.target.value)} />a<input type="date" aria-label="Hasta" className="campo-texto !py-1 w-auto" value={hasta} onChange={e => setHasta(e.target.value)} /></span>}
        <span className="w-px h-5 bg-slate-200 mx-1" />
        {[{ k: '', n: 'Día y noche', i: '' }, { k: 'dia', n: `Día (${nTurno('dia')})`, i: 'fa-sun' }, { k: 'noche', n: `Noche (${nTurno('noche')})`, i: 'fa-moon' }].map(x =>
          <button key={x.k || 'ambos'} type="button" data-turno-ot={x.k || 'ambos'} onClick={() => setTurnoF(x.k)} title={x.k === 'noche' ? `Abiertas desde las ${noche}:00 hasta antes de las 6:00` : x.k === 'dia' ? `Abiertas de 6:00 a ${noche}:00` : ''}
            className={'px-2.5 py-1 rounded-full border font-bold ' + (turnoF === x.k ? (x.k === 'noche' ? 'bg-indigo-700 text-white border-indigo-700' : x.k === 'dia' ? 'bg-amber-400 text-slate-900 border-amber-400' : 'bg-industrial-navy text-white border-industrial-navy') : 'bg-white text-slate-600 border-slate-200')}>
            {x.i && <i className={`fa-solid ${x.i} mr-1`} />}{x.n}</button>)}
      </div>
      {error && <Aviso tipo="mal">{error}</Aviso>}
      {!ots ? <Cargando /> : !visibles.length ? (
        <div className="py-16 text-center bg-slate-50 rounded-3xl border border-dashed border-slate-300">
          <i className="fa-solid fa-circle-check text-slate-300 text-4xl mb-3" /><h3 className="font-extrabold text-slate-700 text-sm">No hay órdenes {vista === 'abiertas' ? 'abiertas' : 'cerradas'}{turnoF === 'noche' ? ' de noche' : turnoF === 'dia' ? ' de día' : ''}{rango ? (rango[0] === rango[1] ? ` del ${fecha(rango[0] + 'T12:00:00')}` : ` del ${fecha(rango[0] + 'T12:00:00')} al ${fecha(rango[1] + 'T12:00:00')}`) : ''}{soloParados ? ' de unidades paradas' : ''}{prop === 'rentado' ? ' de carros rentados' : prop === 'propio' ? ' de flota propia' : ''}{t ? ` con “${texto}”` : ''}</h3>
        </div>
      ) : (
        <div className="grid grid-cols-1 md:grid-cols-2 xl:grid-cols-3 gap-4">
          {visibles.map(o => (
            <button key={o.id} onClick={() => nav(`/ot/${o.id}`)} data-ot-tarjeta={o.numero} className={'text-left p-4 rounded-3xl border transition-all space-y-3 text-xs ' + (o.unidad_parada ? CLASE_PARADO : o.motivo_ingreso === 'rescate' ? CLASE_RESCATE : o.motivo_ingreso === 'cuadrilla' ? CLASE_CUADRILLA : o.propiedad === 'rentado' ? CLASE_RENTADO : esMC(o) ? 'bg-amber-50 border-amber-300 hover:border-amber-500' : 'bg-slate-50 border-slate-200 hover:border-industrial-blue') + (o.inmovilizado && vista === 'abiertas' ? ' border-l-4 border-l-industrial-red' : '')}>
              <div className="flex justify-between items-center border-b border-slate-200 pb-2 gap-2">
                <span className="font-black text-industrial-blue text-sm truncate"><i className={`fa-solid ${esMC(o) ? 'fa-dolly' : o.vehiculo_id ? 'fa-truck-front' : 'fa-screwdriver-wrench'} mr-1`} />{tituloOT(o)}</span>
                <span className="bg-slate-200 text-slate-700 text-[10px] font-extrabold px-2 py-0.5 rounded-full font-mono shrink-0">{o.numero}</span>
              </div>
              <div className="space-y-1">
                <p><strong className="text-slate-600">Tipo:</strong> {nombreTipoOT(o.motivo_ingreso)}</p>
                <p><strong className="text-slate-600">Ingreso:</strong> {fecha(o.fecha_apertura)} {new Date(o.fecha_apertura).toLocaleTimeString('es-EC', { timeZone: 'America/Guayaquil', hour: '2-digit', minute: '2-digit', hour12: false })} · {o.anulado ? 'anulada' : o.estado === 'entregado' ? `cerrada ${fecha(o.fecha_cierre)}` : `parada ${duracion(o.horas_parado_actual)}`}</p>
                <p><strong className="text-industrial-navy">Trabajos:</strong> {o.trabajos_mecanica} mecánica · {o.trabajos_soldadura} soldadura · {horasTxt(o.horas_estandar)}</p>
              </div>
              <div className="flex flex-wrap gap-1 pt-2 border-t border-slate-200">
                {turnoOT(o.fecha_apertura, noche) === 'noche'
                  ? <span data-pildora-turno="noche" className="text-[10px] font-extrabold px-2 py-0.5 rounded-full border bg-indigo-700 text-white border-indigo-800"><i className="fa-solid fa-moon mr-1" />NOCHE</span>
                  : <span data-pildora-turno="dia" className="text-[10px] font-extrabold px-2 py-0.5 rounded-full border bg-amber-100 text-amber-800 border-amber-300"><i className="fa-solid fa-sun mr-1" />DÍA</span>}
                {o.unidad_parada && <PildoraParado />}
                {o.motivo_ingreso === 'rescate' && <PildoraRescate />}
                {o.motivo_ingreso === 'cuadrilla' && <PildoraCuadrilla />}
                {o.propiedad === 'rentado' && <PildoraRentado cliente={o.cliente} />}
                {esMC(o) && <span data-pildora-mc className="text-[10px] font-extrabold px-2 py-0.5 rounded-full border bg-amber-100 text-amber-700 border-amber-300"><i className="fa-solid fa-dolly mr-1" />MONTACARGAS</span>}
                <Pildora tipo={o.anulado ? 'neutro' : o.estado === 'entregado' ? 'ok' : 'info'}>{o.anulado ? 'Anulada' : nombreEstado(o.estado)}</Pildora>
                {o.prioridad === 'alta' && <Pildora tipo="mal">Prioridad alta</Pildora>}
                {o.solicitudes_pendientes > 0 && <Pildora tipo="neutro">{o.solicitudes_pendientes} del chofer sin trabajo</Pildora>}
                {o.hallazgos_pendientes > 0 && <Pildora tipo="alerta">{o.hallazgos_pendientes} hallazgos por atender</Pildora>}
                {o.imprevistos_pendientes > 0 && <Pildora tipo="alerta">{o.imprevistos_pendientes} imprevistos</Pildora>}
              </div>
            </button>
          ))}
        </div>
      )}
    </section>
  )
}
