// Pantalla de bodega (sección 5): tablero de OT abiertas y despacho de repuestos a la OT.
import { useEffect, useMemo, useState } from 'react'
import { Link, useNavigate, useParams } from 'react-router-dom'
import { useFiltroUrl, useVolver } from '../lib/navegacion'
import { supabase, ok, mensajeError } from '../lib/supabase'
import { useSesion } from '../lib/sesion'
import { cargarCatalogos, type Catalogos } from '../lib/catalogos'
import { fechaHora, nombreEstado, nombreTaller } from '../lib/formato'
import { leerTrabajos, nombreTipoOT, rentados, type Trabajo } from '../lib/ot'
import { norm } from '../lib/inventario'
import { Aviso, Cargando, PildoraCuadrilla, LeyendaPropiedad, pasaPropiedad, type FiltroPropiedad, Pildora, PildoraRentado, TituloSeccion } from '../components/ui'
import { ChipsFiltro } from '../components/TablaKardex'
import { CambiosPendientes, SegmentoRepuestos } from '../components/ot/Repuestos'
import { CierresArea } from '../components/ot/Cierre'
import { PERIODOS_OT, fechaHoraEcuador, rangoPeriodoOT, turnoOT } from '../lib/ot'

interface TarjetaOT {
  id: string; numero: string; estado: string; motivo_ingreso: string; fecha_apertura: string; lectura: number | null
  fabricacion_descripcion: string | null; fabricacion_cantidad: number | null; codigo: string | null; placa: string | null; tipo_vehiculo: string | null
  dias_abierta: number; esperando_repuestos: boolean; lineas_repuesto: number; trabajos_mecanica: number; trabajos_soldadura: number; ultimo_despacho: string | null
}

const titulo = (o: Pick<TarjetaOT, 'codigo' | 'placa' | 'fabricacion_descripcion' | 'fabricacion_cantidad'> & { motivo_ingreso?: string | null }) =>
  o.codigo ? `${o.codigo}${o.placa ? ' · ' + o.placa : ''}` : `${o.motivo_ingreso === 'reparacion_stock' ? 'Reparación' : 'Fabricación'}: ${o.fabricacion_descripcion || ''}${o.fabricacion_cantidad ? ` (${o.fabricacion_cantidad})` : ''}`

export default function Bodega() {
  const { id } = useParams()
  const { tiene } = useSesion()
  if (!tiene('bodega')) return <Aviso tipo="alerta">La pantalla de bodega es para bodega y el maestro.</Aviso>
  return id ? <DespachoOT id={id} /> : <Tablero />
}

function Tablero() {
  const nav = useNavigate()
  const [ots, setOts] = useState<TarjetaOT[] | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [q, setQ] = useFiltroUrl('buscar', ''); const [filtro, setFiltro] = useFiltroUrl('ver', ''); const [prop, setProp] = useFiltroUrl('propiedad', '') as [FiltroPropiedad, (v: FiltroPropiedad) => void]
  // 128: los mismos filtros de fecha y turno que en Órdenes de trabajo, por tipo de equipo y por cierre de bodega
  const [periodo, setPeriodo] = useFiltroUrl('fecha', ''); const [desde, setDesde] = useFiltroUrl('desde', ''); const [hasta, setHasta] = useFiltroUrl('hasta', '')
  const [turnoF, setTurnoF] = useFiltroUrl('turno', ''); const [equipo, setEquipo] = useFiltroUrl('equipo', '')
  const [noche, setNoche] = useState(19)
  useEffect(() => { void supabase.from('configuracion').select('valor').eq('clave', 'hora_inicio_turno_noche').maybeSingle().then(({ data }) => { const n = Number(data?.valor); if (Number.isFinite(n) && n > 0) setNoche(n) }) }, [])
  const [cierreBod, setCierreBod] = useState<Set<string>>(new Set())
  const rango = rangoPeriodoOT(periodo, desde, hasta)
  const [cambios, setCambios] = useState<any[]>([])
  const [rent, setRent] = useState<Map<string, string>>(new Map())
  useEffect(() => { rentados().then(setRent).catch(() => undefined) }, [])
  const cargarCambios = async () => { const r = await supabase.from('v_repuestos_cambios').select('*').eq('estado', 'pendiente').order('creado_en'); setCambios(r.data || []) }
  useEffect(() => { void cargarCambios() }, [])
  useEffect(() => {
    supabase.from('v_bodega_ot').select('*').order('fecha_apertura').then(r => { try { setOts(ok(r) as TarjetaOT[]) } catch (e) { setError(mensajeError(e)) } })
    void supabase.from('ot_cierres_area').select('orden_trabajo_id').eq('area', 'bodega').eq('anulado', false).then(({ data }) => setCierreBod(new Set((data || []).map((x: any) => x.orden_trabajo_id))))
  }, [])
  const esMC = (o: TarjetaOT) => /montacarg/i.test(o.tipo_vehiculo || '')
  const pasaFecha = (o: TarjetaOT) => { if (!rango) return true; const d = fechaHoraEcuador(o.fecha_apertura).fecha; return d >= rango[0] && d <= rango[1] }
  const vis = useMemo(() => (ots || []).filter(o => (!filtro || (filtro === 'esp' ? o.esperando_repuestos : filtro === 'por_cerrar' ? o.lineas_repuesto > 0 && !cierreBod.has(o.id) : filtro === 'cerrada' ? cierreBod.has(o.id) : o.lineas_repuesto === 0))
    && pasaFecha(o) && (!turnoF || turnoOT(o.fecha_apertura, noche) === turnoF) && (!equipo || (equipo === 'montacargas') === esMC(o))
    && pasaPropiedad(prop, rent.has(o.codigo || ''))
    && (!q || norm(`${o.numero} ${o.codigo || ''} ${o.placa || ''} ${o.fabricacion_descripcion || ''}`).includes(norm(q)))), [ots, q, filtro, prop, rent, cierreBod, rango?.[0], rango?.[1], turnoF, equipo, noche])
  const chip = (on: boolean, color = 'bg-industrial-navy text-white border-industrial-navy') => 'px-2.5 py-1 rounded-full border font-bold ' + (on ? color : 'bg-white text-slate-600 border-slate-200')

  return (
    <section className="space-y-5">
      <TituloSeccion icono="fa-boxes-stacked" titulo="Bodega · OT abiertas" subtitulo="El técnico pide en ventanilla; bodega registra y despacha. Cada línea genera la salida en el kardex con la OT, el móvil y el km." />
      {error && <Aviso tipo="mal">{error}</Aviso>}
      <CambiosPendientes cambios={cambios} onCambio={cargarCambios} />
      <LeyendaPropiedad valor={prop} onChange={setProp} propias={(ots || []).filter(o => !rent.has(o.codigo || '')).length} rentadas={(ots || []).filter(o => rent.has(o.codigo || '')).length} />
      <div className="flex flex-wrap items-center gap-2">
        <input className="campo-texto max-w-xs" placeholder="Buscar OT, móvil o placa…" value={q} onChange={e => setQ(e.target.value)} />
        <ChipsFiltro opciones={[['', 'Todas'], ['esp', 'Esperando repuestos'], ['sin', 'Sin repuestos todavía'], ['por_cerrar', 'Cierre de bodega pendiente'], ['cerrada', 'Bodega ya cerrada']]} valor={filtro} onChange={setFiltro} />
        {ots && <span className="text-xs text-slate-500 ml-auto">{vis.length} OT abiertas</span>}
      </div>
      <div className="flex flex-wrap items-center gap-2 text-[11px]" data-filtro-fecha>
        <span className="font-bold text-slate-500"><i className="fa-solid fa-calendar-day mr-1" />Ingreso:</span>
        {PERIODOS_OT.map(([k, n]) => <button key={k || 'todas'} type="button" data-periodo={k || 'todas'} onClick={() => setPeriodo(k)} className={chip(periodo === k)}>{n}</button>)}
        {periodo === 'rango' && <span className="flex items-center gap-1"><input type="date" aria-label="Desde" className="campo-texto !py-1 w-auto" value={desde} onChange={e => setDesde(e.target.value)} />a<input type="date" aria-label="Hasta" className="campo-texto !py-1 w-auto" value={hasta} onChange={e => setHasta(e.target.value)} /></span>}
        <span className="w-px h-5 bg-slate-200 mx-1" />
        {[{ k: '', n: 'Día y noche', i: '' }, { k: 'dia', n: 'Día', i: 'fa-sun' }, { k: 'noche', n: 'Noche', i: 'fa-moon' }].map(x =>
          <button key={x.k || 'ambos'} type="button" data-turno-ot={x.k || 'ambos'} onClick={() => setTurnoF(x.k)} title={x.k === 'noche' ? `Abiertas desde las ${noche}:00 hasta antes de las 6:00` : x.k === 'dia' ? `Abiertas de 6:00 a ${noche}:00` : ''}
            className={chip(turnoF === x.k, x.k === 'noche' ? 'bg-indigo-700 text-white border-indigo-700' : x.k === 'dia' ? 'bg-amber-400 text-slate-900 border-amber-400' : undefined)}>{x.i && <i className={`fa-solid ${x.i} mr-1`} />}{x.n}</button>)}
        <span className="w-px h-5 bg-slate-200 mx-1" />
        {[{ k: '', n: 'Todos los equipos' }, { k: 'camiones', n: `Camiones (${(ots || []).filter(o => !esMC(o)).length})` }, { k: 'montacargas', n: `Montacargas (${(ots || []).filter(esMC).length})` }].map(x =>
          <button key={x.k || 'todos'} type="button" data-equipo={x.k || 'todos'} onClick={() => setEquipo(x.k)} className={chip(equipo === x.k, x.k === 'montacargas' ? 'bg-amber-500 text-white border-amber-500' : undefined)}>{x.n}</button>)}
      </div>
      {!ots ? <Cargando /> : !vis.length ? <p className="text-xs text-slate-400 font-semibold">No hay OT abiertas{q || filtro || prop ? ' con ese filtro' : ''}.</p> : (
        <div className="grid sm:grid-cols-2 lg:grid-cols-3 2xl:grid-cols-4 gap-4">
          {vis.map(o => (
            <button key={o.id} type="button" onClick={() => nav(`/bodega/${o.id}`)} data-ot={o.numero}
              className={'dock-capsule text-left border shadow-sm p-4 space-y-2 hover:shadow-lg ' + (rent.has(o.codigo || '') ? '!bg-violet-50 ' : '') + (o.esperando_repuestos ? 'border-amber-400 ring-2 ring-amber-200' : rent.has(o.codigo || '') ? 'border-violet-300' : 'border-slate-200')}>
              <div className="flex items-start gap-2">
                <div className="bg-industrial-navy text-white rounded-2xl w-11 h-11 flex items-center justify-center shrink-0"><i className="fa-solid fa-truck-front" /></div>
                <div className="min-w-0 flex-1">
                  <p className="font-mono text-[11px] text-slate-400">{o.numero}</p>
                  <p className="font-extrabold text-industrial-navy truncate">{titulo(o)}</p>
                  <p className="text-[11px] text-slate-500">{o.tipo_vehiculo || 'Sin vehículo'} · {nombreTipoOT(o.motivo_ingreso)}</p>
                </div>
              </div>
              <div className="flex flex-wrap gap-1.5">
                <Pildora tipo={o.dias_abierta >= 7 ? 'mal' : o.dias_abierta >= 3 ? 'alerta' : 'neutro'}><i className="fa-regular fa-clock mr-1" />{o.dias_abierta === 0 ? 'Hoy' : `${o.dias_abierta} d`}</Pildora>
                {rent.has(o.codigo || '') && <PildoraRentado cliente={rent.get(o.codigo || '')} />}
                <Pildora tipo="info">{nombreEstado(o.estado)}</Pildora>
                {o.esperando_repuestos && <Pildora tipo="alerta"><i className="fa-solid fa-hourglass-half mr-1" />Esperando repuestos</Pildora>}
                {cierreBod.has(o.id) && <Pildora tipo="ok"><i className="fa-solid fa-lock mr-1" />Bodega cerrada</Pildora>}
                {o.motivo_ingreso === 'cuadrilla' && <PildoraCuadrilla />}
              </div>
              <div className="flex justify-between text-[11px] text-slate-500 border-t border-slate-100 pt-2">
                <span><i className="fa-solid fa-screwdriver-wrench mr-1" />{o.trabajos_mecanica} · <i className="fa-solid fa-fire-flame-curved mr-1" />{o.trabajos_soldadura} trabajos</span>
                <span className="font-bold text-slate-700"><i className="fa-solid fa-boxes-stacked mr-1" />{o.lineas_repuesto} repuestos</span>
              </div>
            </button>
          ))}
        </div>
      )}
    </section>
  )
}

function DespachoOT({ id }: { id: string }) {
  const [ot, setOt] = useState<TarjetaOT | null>(null)
  const [trabajos, setTrabajos] = useState<Trabajo[] | null>(null)
  const [cat, setCat] = useState<Catalogos | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [cerrada, setCerrada] = useState(false)
  const volver = useVolver('/bodega')
  useEffect(() => {
    (async () => {
      const [b, t, c] = await Promise.all([
        supabase.from('v_bodega_ot').select('*').eq('id', id).maybeSingle(),
        leerTrabajos(id), cargarCatalogos()
      ])
      let o = ok(b) as TarjetaOT | null
      if (!o) {
        // OT cerrada: se muestra para consulta
        const r = ok(await supabase.from('v_ot_lista').select('*').eq('id', id).maybeSingle()) as (TarjetaOT & { tipo_vehiculo: string }) | null
        if (!r) throw new Error('La OT no existe.')
        o = { ...r, dias_abierta: 0, esperando_repuestos: false, lineas_repuesto: 0, trabajos_mecanica: 0, trabajos_soldadura: 0, ultimo_despacho: null }
        setCerrada(true)
      }
      setOt(o); setTrabajos(t); setCat(c)
    })().catch(e => setError(mensajeError(e)))
  }, [id])
  if (error) return <Aviso tipo="mal">{error}</Aviso>
  if (!ot || !trabajos || !cat) return <Cargando />
  const activos = trabajos.filter(t => !t.anulado)
  const asignados = [...new Map(activos.flatMap(t => t.tecnicos).map(x => [x.tecnico_id, x])).values()]

  return (
    <section className="space-y-5">
      <div className="flex items-center gap-2 text-xs"><button type="button" onClick={volver} className="font-bold text-industrial-blue"><i className="fa-solid fa-arrow-left mr-1" />OT abiertas</button></div>
      <div className="bg-industrial-navy text-white rounded-2xl p-4 flex flex-col md:flex-row md:items-center gap-3 border-b-4 border-industrial-red">
        <div className="flex-1 min-w-0">
          <div className="flex items-center gap-2 flex-wrap">
            <span className="font-mono text-xs bg-slate-800 border border-slate-700 px-2 py-0.5 rounded-lg">{ot.numero}</span>
            <span className="text-[10px] font-bold px-2 py-0.5 rounded-full bg-industrial-red/20 text-red-300 border border-industrial-red/30 uppercase">{nombreTipoOT(ot.motivo_ingreso)}</span>
            {cerrada && <span className="text-[10px] font-bold px-2 py-0.5 rounded-full bg-slate-700">CERRADA</span>}
          </div>
          <h2 className="text-lg font-bold mt-1 truncate"><i className="fa-solid fa-truck-front mr-2 text-slate-400" />{titulo(ot)}</h2>
          <p className="text-xs text-slate-400">Ingreso {fechaHora(ot.fecha_apertura)} · km del segmento 1: <b className="text-white">{ot.lectura ?? '—'}</b> · {nombreEstado(ot.estado)}</p>
        </div>
        <Link to={`/ot/${ot.id}`} className="bg-slate-700 hover:bg-slate-600 px-3 py-2 rounded-xl text-xs font-bold border border-slate-600"><i className="fa-solid fa-clipboard-list mr-1" />Ver OT completa</Link>
      </div>

      <div className="grid lg:grid-cols-3 gap-4">
        <div className="tarjeta p-4 space-y-2">
          <h3 className="font-extrabold text-industrial-navy text-sm">Trabajos de la OT</h3>
          {!activos.length && <p className="text-xs text-slate-400">Sin trabajos todavía. Puede despachar igual eligiendo el taller.</p>}
          {activos.map(t => (
            <div key={t.id} className="text-xs border-b border-slate-100 pb-1.5">
              <b>{t.numero_linea}.</b> <Pildora tipo={t.taller === 'mecanica' ? 'info' : 'mal'}>{nombreTaller(t.taller)}</Pildora> {t.sistema_nombre} · {t.intervencion_nombre}
              <div className="text-slate-400">{t.tecnicos.map(x => x.codigo).join(', ') || 'Sin técnico'}</div>
            </div>
          ))}
        </div>
        <div className="tarjeta p-4 space-y-2 lg:col-span-2">
          <h3 className="font-extrabold text-industrial-navy text-sm">Técnicos asignados</h3>
          <div className="flex flex-wrap gap-2">
            {asignados.length ? asignados.map(x => <Pildora key={x.tecnico_id} tipo="marino">{x.codigo} · {x.nombre}</Pildora>) : <span className="text-xs text-slate-400">Ninguno todavía: al despachar puede elegir cualquier técnico.</span>}
          </div>
        </div>
      </div>

      <div className="tarjeta p-4 space-y-3">
        <h3 className="font-extrabold text-industrial-navy flex items-center gap-2"><i className="fa-solid fa-boxes-stacked text-industrial-red" />Repuestos e insumos (segmento 6)</h3>
        <SegmentoRepuestos ot={ot.id} otNumero={ot.numero} cerrada={cerrada} trabajos={trabajos} tecnicos={cat.tecnicos} preventivos={cat.preventivos} />
      </div>
      {/* 128: el bodeguero revisa los repuestos y hace el cierre de bodega */}
      <div className="tarjeta p-4"><CierresArea otId={ot.id} cerrada={cerrada} soloArea="bodega" /></div>
    </section>
  )
}
