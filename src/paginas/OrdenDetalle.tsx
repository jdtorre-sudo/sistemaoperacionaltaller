// La OT completa (sección 4). 077: es una ventana como la del Innova: cabecera con los datos y totales, y pestañas.
import { ComprasDeOT } from './Compras'
import { SegmentoLlantas } from '../components/ot/Llantas'
import { useEffect, useRef, useState, type ReactNode } from 'react'
import { useFiltroUrl } from '../lib/navegacion'
import { fM } from '../lib/inventario'
import { ModalAgregarTrabajo, type Origen } from '../components/ot/AgregarTrabajo'
import { enlaceWaTexto, sincronizarSid, type TurnoSid } from '../lib/sid'
import { Link, useParams } from 'react-router-dom'
import { supabase, ok, mensajeError } from '../lib/supabase'
import { cargarCatalogos, nombreConductor, type Catalogos } from '../lib/catalogos'
import { useSesion } from '../lib/sesion'
import { COMBUSTIBLE, ESTADOS_OT, TALLERES, duracion, fecha, fechaHora, lectura, nombreDano, nombreEstado, nombreResultado, nombreTaller } from '../lib/formato'
import { ESTADOS_HALLAZGO, ESTADOS_SOLICITUD, TIPOS_OT, horasTxt, otSinUnidad, leerLista, leerTrabajos, nombreTipoOT, tituloOT, type FilaOT, type Imprevisto, type Trabajo } from '../lib/ot'
import type { Taller } from '../lib/tipos'
import Fotos from '../components/Fotos'
import Checklist from '../components/Checklist'
import DiagramaDanos from '../components/Diagrama'
import type { Dano, FilaChecklist } from '../lib/tipos'
import { Aviso, BotonAnular, Campo, Cargando, Modal, Pildora, type TonoInsignia, useToast } from '../components/ui'
import { SegmentoRepuestos } from '../components/ot/Repuestos'
import { IngresoReparado } from '../components/ot/IngresoReparado'
import { AvisoReingreso } from '../components/ot/Reingreso'
import { SoldaduraOT } from '../components/ot/SoldaduraOT'
import { FriccionEnOT } from './Friccion'
import { FichaRescate, ModalRescate } from './Rescates'
import ModalReceta from '../components/ot/Receta'
import LineasVentas from '../components/ot/LineasVentas'
import { PanelCierre, SegmentoActa, SegmentoCalidad, SegmentoTerceros } from '../components/ot/Cierre'
import { ModalEditarTrabajo, ModalNoRealizado, Novedades, TablaTrabajos, cargarContextoOT, type ContextoOT } from '../components/ot/Trabajos'

interface Datos {
  ot: FilaOT & Record<string, any>; trabajos: Trabajo[]; imprevistos: Imprevisto[]; ctx: ContextoOT
  checklist: { item_checklist_id: string; resultado: string; observacion: string | null }[]; danos: any[]
  observaciones: { id: string; fecha_hora: string; texto: string; tecnico_codigo: string | null; tecnico_nombre: string | null; anulado: boolean }[]
  historial: any[]; inspecciones: { sistema_id: string }[]
}

export default function OrdenDetalle() {
  const { id = '' } = useParams()
  const { tiene, perfil, esMaestro } = useSesion()
  const toast = useToast()
  const opera = tiene('operar_ot') && perfil?.rol !== 'lider_taller'  // el líder trabaja desde el ambiente de su taller
  const [cat, setCat] = useState<Catalogos | null>(null)
  const [d, setD] = useState<Datos | null>(null)
  const [error, setError] = useState('')
  const [revision, setRevision] = useState(false)
  const [costos, setCostos] = useState<Record<string, any> | null>(null)
  const [modal, setModal] = useState<null | { editar: Trabajo } | { nr: Trabajo } | { anular: Trabajo } | { cerrarSol: { id: string; estado: string } } | { descartarH: string } | 'hallazgo' | 'solicitud' | 'receta' | 'tipo'>(null)

  async function cargar() {
    try {
      // 104: catálogos y datos de la OT se piden a la vez (antes la OT esperaba a los catálogos)
      const catP = cat ? Promise.resolve(cat) : cargarCatalogos()
      const [c, base, extra, trabajos, imprevistos, ctx, checklist, danos, observaciones, historial, inspecciones, cst] = await Promise.all([
        catP,
        supabase.from('v_ot_lista').select('*').eq('id', id).single().then(r => ok(r)),
        supabase.from('ordenes_trabajo').select('*').eq('id', id).single().then(r => ok(r)),
        leerTrabajos(id),
        supabase.from('ot_imprevistos').select('*').eq('orden_trabajo_id', id).order('creado_en').then(r => ok(r) as Imprevisto[]),
        catP.then(c => cargarContextoOT(id, c.tecnicos, leerLista)),
        supabase.from('ot_checklist').select('*').eq('orden_trabajo_id', id).then(r => ok(r) as any[]),
        supabase.from('danos_vehiculo').select('*').eq('orden_trabajo_id', id).eq('anulado', false).order('numero_marca').then(r => ok(r) as any[]),
        supabase.from('v_observaciones_ot').select('*').eq('orden_trabajo_id', id).order('fecha_hora').then(r => ok(r) as any[]),
        supabase.from('historial_estados_ot').select('*').eq('orden_trabajo_id', id).order('fecha_hora').then(r => ok(r) as any[]),
        supabase.from('ot_inspecciones').select('sistema_id').eq('orden_trabajo_id', id).eq('anulado', false).then(r => ok(r) as any[]),
        tiene('ver_costos') ? supabase.from('v_ot_costos').select('*').eq('orden_trabajo_id', id).maybeSingle().then(r => r.data as any) : Promise.resolve(null)
      ])
      setCat(c); setCostos(cst)
      setD({ ot: { ...(extra as any), ...(base as any) }, trabajos, imprevistos, ctx, checklist, danos, observaciones, historial, inspecciones })
    } catch (e) { setError(mensajeError(e)) }
  }
  useEffect(() => { cargar() }, [id])
  // 073: si la OT viene de una solicitud de SID, cada cambio de estado (o anulación) se avisa a SID enseguida
  const [sid, setSid] = useState<TurnoSid[]>([])
  const ultEstado = useRef('')
  useEffect(() => { void supabase.from('v_sid_turnos').select('*').eq('orden_trabajo_id', id).then(({ data }) => setSid((data || []) as TurnoSid[])) }, [id])
  useEffect(() => {
    if (!d) return
    const e = `${d.ot.id}|${d.ot.estado}|${d.ot.anulado}`
    if (ultEstado.current && ultEstado.current !== e && sid.length) void sincronizarSid({ soloAvisos: true })
    ultEstado.current = e
  }, [d?.ot.estado, d?.ot.anulado, sid.length])
  // 077: pestaña abierta (queda en la dirección) y totales de la cabecera
  const [pestana, setPestana] = useFiltroUrl('pestana', perfil?.rol === 'ventas' ? '$' : tiene('bodega') && !opera ? '6' : '1')
  const [agregar, setAgregar] = useState<Origen | null>(null)
  if (error) return <Aviso tipo="mal">{error}</Aviso>
  if (!d || !cat) return <Cargando />
  const { ot, trabajos, ctx } = d
  if (ot.formato === 'anterior') return <Aviso tipo="info">La {ot.numero} es del sistema anterior. Sus datos se conservan y se consultan en la exportación completa.</Aviso>
  const cerrada = ot.estado === 'entregado' || ot.anulado
  const puede = opera && !cerrada
  const veh = cat.vehiculos.find(v => v.id === ot.vehiculo_id)
  const miTecnico = cat.tecnicos.find(t => t.usuario_id === perfil?.id)
  const asignado = !!miTecnico && trabajos.some(t => !t.anulado && t.tecnicos.some(x => x.tecnico_id === miTecnico.id))
  const titulo = `${tituloOT(ot)} · ${ot.numero}`
  const activos = trabajos.filter(t => !t.anulado)
  const porTaller = (tl: Taller) => activos.filter(t => t.taller === tl)
  const sols = ctx.solicitudes.filter(s => !s.anulado), hall = ctx.hallazgos.filter(h => !h.anulado)
  const deChofer = activos.filter(t => t.origen === 'chofer').length, deHallazgo = activos.filter(t => t.origen === 'hallazgo').length

  async function accion(f: () => PromiseLike<{ data: unknown; error: any }>, titulo: string, msg?: string) {
    try { ok(await f()); toast(titulo, msg); await cargar(); return true } catch (e) { toast('No se pudo', mensajeError(e), 'alerta'); return false }
  }
  const estadoTrab = (tl: Taller) => {
    const l = porTaller(tl); if (!l.length) return { t: 'Sin trabajos', tono: 'neutro' as TonoInsignia }
    const ab = l.filter(t => t.estado === 'pendiente' || t.estado === 'en_proceso').length
    return ab ? { t: `${l.length - ab}/${l.length} cerrados`, tono: 'alerta' as TonoInsignia } : { t: `${l.length} cerrados`, tono: 'ok' as TonoInsignia }
  }

  // 077: la OT es una ventana con pestañas (como el Innova). Cada pestaña guarda la clave del antiguo segmento.
  const pendSol = sols.filter(x => x.estado === 'pendiente').length, pendHall = hall.filter(h => h.estado === 'pendiente').length
  const pendNov = d.imprevistos.filter(i => !i.anulado && i.estado === 'pendiente').length
  const conVentas = tiene('ventas') || tiene('lineas_ot') || tiene('operar_ot') || tiene('ver_costos')
  const PESTANAS: { k: string; n: string; i: string; c?: number | string; alerta?: boolean; si?: boolean }[] = [
    { k: '1', n: 'Datos', i: 'fa-truck-front' },
    { k: 'RC', n: 'Rescate', i: 'fa-truck-medical', si: ot.motivo_ingreso === 'rescate' },
    { k: 'S', n: 'Solicitudes y hallazgos', i: 'fa-comment-dots', c: sols.length + hall.length || undefined },   // 091: informativo, no alerta
    { k: 'MO', n: 'Mano de obra', i: 'fa-screwdriver-wrench', c: activos.length || undefined, alerta: activos.some(t => t.estado === 'pendiente' || t.estado === 'en_proceso') },
    { k: '6', n: 'Repuestos', i: 'fa-boxes-stacked' },
    { k: '7', n: 'Terceros', i: 'fa-handshake' },
    { k: 'FR', n: 'Fricción', i: 'fa-compact-disc' },
    { k: 'LL', n: 'Llantas', i: 'fa-circle-dot', si: !!ot.vehiculo_id },
    { k: '!', n: 'Novedades', i: 'fa-triangle-exclamation', c: pendNov || undefined, alerta: pendNov > 0 },
    { k: '8', n: 'Obs. técnicos', i: 'fa-user-pen', c: d.observaciones.filter(o => !o.anulado).length || undefined },
    { k: '$', n: 'Ventas', i: 'fa-hand-holding-dollar', si: conVentas },
    { k: 'AE', n: 'Acta de entrega', i: 'fa-file-signature' },
    { k: 'QC', n: 'Revisión y calidad', i: 'fa-clipboard-check' },
    { k: '✓', n: 'Cierre y costos', i: 'fa-lock' }
  ].filter(x => x.si !== false)
  const actual = PESTANAS.some(x => x.k === pestana) ? pestana : '1'
  const chofer = cat.conductores.find(c => c.id === ot.conductor_id) as any
  const telChofer = chofer?.telefono_wa || chofer?.telefono || sid.find(t => t.chofer_telefono)?.chofer_telefono || ''
  // 076/089: mensaje de WhatsApp al chofer con la OT (lo que reportó y lo que se hizo). Sale al pasar a lista y al cerrar.
  const urlWa = (() => {
    const lineas = sols.map(s => `• ${s.descripcion}: ${(ESTADOS_SOLICITUD[s.estado] || s.estado).toLowerCase()}`)
    const hechos = [...new Set(activos.filter(t => t.estado === 'terminado' || t.estado === 'cerrado').map(t => [t.sistema_nombre, t.elemento_nombre, t.intervencion_nombre].filter(Boolean).join(' · ')))]
    const texto = [`Hola ${chofer ? nombreConductor(chofer) : ''}`.trim() + ',',
      ot.estado === 'entregado' ? `la unidad ${tituloOT(ot)} fue entregada por el taller Distrilógico (${ot.numero}${ot.fecha_cierre ? ', ' + fechaHora(ot.fecha_cierre) : ''}).` : `la unidad ${tituloOT(ot)} está lista para retirar en el taller Distrilógico (${ot.numero}).`,
      lineas.length ? 'Lo que usted reportó:\n' + lineas.join('\n') : '',
      hechos.length ? 'Trabajos realizados:\n' + hechos.map(h => '• ' + h).join('\n') : ''].filter(Boolean).join('\n')
    return enlaceWaTexto(telChofer, texto)
  })()
  const nivelComb = Math.max(0, COMBUSTIBLE.indexOf(ot.combustible || ''))
  const Dato = ({ k, children, ancho = '' }: { k: string; children: ReactNode; ancho?: string }) => (
    <div className={'min-w-0 ' + ancho}><p className="text-[10px] font-bold uppercase text-slate-500 leading-tight">{k}</p>
      <div className="mt-0.5 bg-white border border-slate-300 rounded-md px-2 py-1 text-xs font-bold text-slate-800 truncate min-h-[26px] flex items-center gap-1">{children}</div></div>
  )
  const total = (a: string, b: string) => Number(costos?.[a] || 0) + Number(costos?.[b] || 0)

  return (
    <section className="space-y-0 bg-white rounded-2xl shadow-sm border border-slate-300 overflow-hidden" data-ventana-ot>
      {/* BARRA DE TÍTULO DE LA VENTANA */}
      <div className="bg-industrial-navy text-white px-4 py-2.5 flex flex-wrap items-center gap-2 border-b-4 border-industrial-red">
        <i className="fa-solid fa-clipboard-list text-industrial-red" />
        <h2 className="font-bold text-sm">Orden de trabajo <span className="font-mono">{ot.numero}</span> · {tituloOT(ot)}</h2>
        {ot.inmovilizado && <span className="text-[10px] font-bold px-2 py-0.5 rounded-full bg-red-600 text-white">INMOVILIZADO</span>}
        {ot.propiedad === 'rentado' && <span className="text-[10px] font-bold px-2 py-0.5 rounded-full bg-amber-500/20 text-amber-300 border border-amber-500/40">RENTADO · {ot.cliente}</span>}
        {ot.unidad_parada && <span data-parado-ot className="text-[10px] font-bold px-2 py-0.5 rounded-full bg-red-600 text-white border border-red-400"><i className="fa-solid fa-circle-stop mr-1" />UNIDAD PARADA</span>}
        {ot.motivo_ingreso === 'rescate' && <span data-rescate-ot className="text-[10px] font-bold px-2 py-0.5 rounded-full bg-orange-600 text-white border border-orange-400"><i className="fa-solid fa-truck-medical mr-1" />RESCATE</span>}
        {ot.motivo_ingreso === 'cuadrilla' && <span data-cuadrilla-ot className="text-[10px] font-bold px-2 py-0.5 rounded-full bg-teal-600 text-white border border-teal-400"><i className="fa-solid fa-people-carry-box mr-1" />CUADRILLA</span>}
        {sid.length > 0 && <span className="text-[10px] font-bold px-2 py-0.5 rounded-full bg-sky-500/20 text-sky-200 border border-sky-400/40">SID turno {sid.map(t => t.sid_id).join(', ')}</span>}
        <span className="flex-1" />
        <span className={'px-2.5 py-1 rounded-lg font-bold text-[11px] ' + (ot.anulado ? 'bg-red-700' : cerrada ? 'bg-emerald-700' : 'bg-amber-500 text-slate-900')}>{ot.anulado ? 'ANULADA' : nombreEstado(ot.estado).toUpperCase()}</span>
      </div>

      {/* CABECERA CON LOS DATOS PRINCIPALES Y LOS TOTALES */}
      <div className="bg-slate-100 p-3 flex flex-col lg:flex-row gap-3 border-b border-slate-300" data-cabecera-ot>
        <div className="flex-1 grid grid-cols-2 sm:grid-cols-3 xl:grid-cols-5 gap-x-3 gap-y-2">
          <Dato k="Número orden"><span className="font-mono">{ot.numero}</span></Dato>
          <Dato k="Fecha ingreso">{fechaHora(ot.fecha_apertura)}</Dato>
          <div className="min-w-0"><p className="text-[10px] font-bold uppercase text-slate-500 leading-tight">Status</p>
            {puede ? <select aria-label="Estado de la OT" className="mt-0.5 w-full bg-white border border-slate-300 rounded-md px-1.5 py-1 text-xs font-bold" value={ot.estado}
              onChange={e => accion(() => supabase.rpc('cambiar_estado_ot', { p_ot: ot.id, p_estado: e.target.value, p_comentario: null }), 'Estado actualizado', `La OT pasó a “${nombreEstado(e.target.value)}”.`)}>
              {ESTADOS_OT.map(x => <option key={x.k} value={x.k}>{x.n}</option>)}
            </select> : <div className="mt-0.5 bg-white border border-slate-300 rounded-md px-2 py-1 text-xs font-bold min-h-[26px]">{ot.anulado ? 'Anulada' : nombreEstado(ot.estado)}</div>}</div>
          <Dato k="Tipo orden"><span className="truncate">{nombreTipoOT(ot.motivo_ingreso)}</span>
            {!cerrada && ['supervisor', 'gerente', 'maestro'].includes(perfil?.rol || '') && !otSinUnidad(ot.motivo_ingreso) && <button type="button" data-cambiar-tipo onClick={() => setModal('tipo')} title="Cambiar tipo" className="ml-auto text-industrial-blue"><i className="fa-solid fa-pen" /></button>}</Dato>
          <div className="min-w-0"><p className="text-[10px] font-bold uppercase text-slate-500 leading-tight" title="Fecha prometida de entrega (para OT atrasadas y cumplimiento)">Compromiso</p>
            {puede ? <input type="date" aria-label="Fecha de compromiso" className="mt-0.5 w-full bg-white border border-slate-300 rounded-md px-1.5 py-[3px] text-xs font-bold" value={ot.fecha_compromiso || ''}
              onChange={e => accion(() => supabase.rpc('fijar_fecha_compromiso', { p_ot: ot.id, p_fecha: e.target.value || null }), 'Fecha de compromiso guardada')} />
              : <div className="mt-0.5 bg-white border border-slate-300 rounded-md px-2 py-1 text-xs font-bold min-h-[26px]">{ot.fecha_compromiso ? fecha(ot.fecha_compromiso) : '—'}</div>}</div>
          <Dato k="Placa / unidad">{tituloOT(ot)}</Dato>
          <Dato k="Marca / modelo">{veh ? [veh.marca, veh.modelo].filter(Boolean).join(' ') || '—' : ot.tipo_vehiculo || '—'}</Dato>
          <Dato k="Chofer" ancho="sm:col-span-1">{nombreConductor(chofer) || '—'}</Dato>
          <Dato k="Teléfono">{telChofer || '—'}</Dato>
          <Dato k={ot.unidad_medida === 'horas' ? 'Horómetro' : 'Kilometraje'}>{ot.lectura != null ? lectura(ot.lectura, ot.unidad_medida || 'km') : '—'}</Dato>
          <Dato k="Centro de costo">{ot.centro_costo || '—'}</Dato>
          <Dato k="Prioridad"><span className="capitalize">{ot.prioridad || '—'}</span></Dato>
          <Dato k={cerrada ? 'Cierre' : 'Tiempo parado'}>{cerrada ? (ot.anulado ? 'Anulada' : fechaHora(ot.fecha_cierre)) : duracion(ot.horas_parado_actual)}</Dato>
          <Dato k="Horas estándar">{horasTxt(ot.horas_estandar)}</Dato>
          <div className="min-w-0"><p className="text-[10px] font-bold uppercase text-slate-500 leading-tight">Combustible</p>
            <div className="mt-0.5 flex items-center gap-1" title={ot.combustible || 'Sin registrar'} data-combustible>
              <span className="text-[10px] font-bold text-red-600">E</span>
              <div className="flex-1 flex gap-0.5">{COMBUSTIBLE.slice(1).map((_, i) => <span key={i} className={'h-3 flex-1 rounded-sm border border-slate-300 ' + (ot.combustible && i < nivelComb ? (nivelComb <= 1 ? 'bg-red-500' : 'bg-emerald-500') : 'bg-white')} />)}</div>
              <span className="text-[10px] font-bold text-emerald-700">F</span></div></div>
        </div>
        {/* TOTALES (como el recuadro del Innova): solo quien ve costos */}
        {costos ? (
          <div className="lg:w-56 bg-white border border-slate-300 rounded-lg p-2 text-xs self-start w-full" data-totales-ot>
            {([['Repuestos', total('repuestos_mecanica', 'repuestos_soldadura') + Number(costos.friccion || 0)], ['Mano de obra', total('mano_obra_mecanica', 'mano_obra_soldadura')], ['Terceros', total('terceros_mecanica', 'terceros_soldadura')]] as [string, number][]).map(([k, v]) =>
              <div key={k} className="flex justify-between py-0.5"><span className="text-slate-500">{k}</span><b>{fM(v)}</b></div>)}
            <div className="flex justify-between border-t-2 border-slate-300 mt-1 pt-1 text-sm"><span className="font-black">Total</span><b className="text-industrial-navy">{fM(costos.total)}</b></div>
            <p className="text-[10px] text-slate-400 mt-0.5">Costo interno (sin IVA)</p>
          </div>
        ) : (
          <div className="lg:w-56 bg-white border border-slate-300 rounded-lg p-2 text-xs self-start w-full" data-resumen-ot>
            {([['Trabajos', activos.length], ['Terminados', activos.filter(t => t.estado === 'terminado' || t.estado === 'cerrado').length], ['Del chofer sin trabajo', pendSol], ['Hallazgos sin trabajo', pendHall]] as [string, number][]).map(([k, v]) =>
              <div key={k} className="flex justify-between py-0.5"><span className="text-slate-500">{k}</span><b>{v}</b></div>)}
          </div>
        )}
      </div>
      {ot.vehiculo_id && !ot.anulado && <AvisoReingreso otId={ot.id} clave={activos.map(t => t.id + t.estado).join()} />}

      {/* PESTAÑAS */}
      <div className="bg-slate-200/70 px-2 pt-2 flex gap-0.5 overflow-x-auto custom-scrollbar border-b border-slate-300" role="tablist" data-pestanas-ot>
        {PESTANAS.map(x => (
          <button key={x.k} type="button" role="tab" data-tab={x.k} aria-selected={actual === x.k} onClick={() => setPestana(x.k)}
            className={'px-3 py-2 text-xs font-bold whitespace-nowrap rounded-t-lg border border-b-0 flex items-center gap-1.5 ' + (actual === x.k ? 'bg-white text-industrial-navy border-slate-300 -mb-px' : 'bg-slate-100 text-slate-600 border-transparent hover:bg-white/70')}>
            <i className={`fa-solid ${x.i} ${actual === x.k ? 'text-industrial-red' : 'text-slate-400'}`} />{x.n}
            {x.c != null && <span className={'px-1.5 rounded-full text-[10px] ' + (x.alerta ? 'bg-amber-400 text-slate-900' : 'bg-slate-300 text-slate-700')}>{x.c}</span>}
          </button>
        ))}
      </div>

      <div className="p-4 space-y-4 min-h-[300px]" data-segmento={actual}>
      {actual === '1' && <>
        {!ot.anulado && ['listo_entrega', 'entregado'].includes(ot.estado) && (() => {
          // 076: al terminar, se le manda la OT al chofer por WhatsApp (el asesor solo toca Enviar)
          const url = urlWa
          return <div className="flex flex-wrap items-center gap-2 text-xs" data-ot-wa>
            {url ? <a href={url} target="_blank" rel="noreferrer" className="btn-gris !text-emerald-700"><i className="fa-brands fa-whatsapp" />Enviar la OT al chofer por WhatsApp</a>
              : <span className="text-slate-500"><i className="fa-brands fa-whatsapp mr-1" />El chofer no tiene celular registrado para enviarle la OT.</span>}
          </div>
        })()}
        {sid.length > 0 && <Aviso tipo="info"><div data-ot-sid>
          <b>Solicitud de flota (SID):</b> {sid.map(t => `turno ${t.sid_id}${t.puntaje != null ? ` · puntaje ${t.puntaje}` : ''}`).join(', ')}. Cada cambio de estado de esta OT se le avisa a SID (el chofer y el coordinador lo ven); al entregarla, el turno se cierra en SID.
          {sid.some(t => t.fotos?.length) && <div className="flex flex-wrap gap-1.5 mt-2">{sid.flatMap(t => t.fotos || []).map((p, i) =>
            <a key={i} href={p.url} target="_blank" rel="noreferrer" title={p.campo || ''}><img src={p.url} alt={p.campo || 'foto'} loading="lazy" className="w-14 h-14 object-cover rounded-lg border border-slate-200" /></a>)}</div>}
        </div></Aviso>}
        {ot.observaciones_recepcion && <p className="text-xs"><b>Observaciones de recepción:</b> {ot.observaciones_recepcion}</p>}
        {d.checklist.length > 0 && <div className="text-xs"><p className="font-bold text-slate-600 uppercase mb-1">Checklist de recepción</p>
          <div className="flex flex-wrap gap-1">{d.checklist.map(c => { const it = cat.items.find(i => i.id === c.item_checklist_id)
            return <Pildora key={c.item_checklist_id} tipo={c.resultado === 'ok' ? 'ok' : c.resultado === 'falta' ? 'alerta' : 'mal'}>{it?.nombre}: {nombreResultado(c.resultado)}{c.observacion ? ` (${c.observacion})` : ''}</Pildora> })}</div></div>}
        {d.danos.length > 0 && <div className="text-xs"><p className="font-bold text-slate-600 uppercase mb-1">Daños registrados (inventario de golpes)</p>
          {d.danos.map(x => <p key={x.id}><span className="bg-red-700 text-white rounded-full px-1.5 font-bold mr-1">{x.numero_marca}</span>{nombreDano(x.tipo_dano)} · {x.vista} · {x.descripcion || 'sin descripción'}</p>)}</div>}
        {ot.vehiculo_id && !cerrada && (opera || ['tecnico', 'lider_taller'].includes(perfil?.rol || '')) &&
          <div className="flex flex-wrap items-center gap-2"><button type="button" className="btn-rojo" onClick={() => setRevision(true)}><i className="fa-solid fa-list-check" />{d.checklist.length ? 'Completar o corregir la revisión' : 'Hacer la revisión (checklist y daños)'}</button>
            {(ot as any).revision_en && <span className="text-[11px] text-slate-500">Última revisión: {fechaHora((ot as any).revision_en)}</span>}</div>}
        <Fotos titulo="Fotos de la recepción (galería)" tabla="ordenes_trabajo" registro={ot.id} categoria="recepcion" carpeta={ot.numero} puedeSubir={puede || ['tecnico', 'lider_taller'].includes(perfil?.rol || '')} />
        <details className="bg-slate-50 rounded-xl border border-slate-200 p-3 text-xs">
          <summary className="cursor-pointer font-bold text-slate-700 uppercase">Historial de estados</summary>
          <table className="w-full mt-3"><tbody className="divide-y divide-slate-100">{d.historial.map(h => (
            <tr key={h.id}><td className="py-2 pr-3">{fechaHora(h.fecha_hora)}</td><td className="py-2 pr-3 font-bold">{nombreEstado(h.estado_nuevo)}</td><td className="py-2 pr-3">{cat.usuarios.find(u => u.id === h.usuario_id)?.nombre_completo}</td><td className="py-2 text-slate-500">{h.comentario}</td></tr>))}</tbody></table>
        </details>
        {ot.reaperturas > 0 && (
          <Aviso tipo="info"><span data-ot-reabierta>Esta OT se reabrió {ot.reaperturas === 1 ? 'una vez' : ot.reaperturas + ' veces'}. Última: {fechaHora(ot.reabierta_en)} por {cat.usuarios.find(u => u.id === ot.reabierta_por)?.nombre_completo || 'el maestro'} — «{ot.reabierta_motivo}».</span></Aviso>
        )}
        {esMaestro && ot.estado === 'entregado' && !ot.anulado && (
          <div data-reabrir-ot className="flex flex-wrap gap-3 items-center justify-between border-2 border-dashed border-amber-300 rounded-2xl p-4 text-xs">
            <span>Reabrir esta OT (por ejemplo, si faltó un trabajo o hay que corregir algo). Vuelve al estado que tenía antes de cerrarse. Escriba la observación; queda en el historial.</span>
            <BotonAnular texto="Reabrir OT" ayuda="Observación: por qué se reabre (obligatorio)" onAnular={async m => { await accion(() => supabase.rpc('reabrir_ot', { p_ot: ot.id, p_motivo: m }), 'OT reabierta', 'Ya se puede trabajar de nuevo en ella.') }} />
          </div>
        )}
        {puede && (
          <div className="flex flex-wrap gap-3 items-center justify-between border-2 border-dashed border-red-200 rounded-2xl p-4 text-xs">
            <span>Anular esta OT (por ejemplo, si se abrió por error). El vehículo podrá ingresar de nuevo. No se borra nada.</span>
            <BotonAnular texto="Anular OT" onAnular={async m => { await accion(() => supabase.from('ordenes_trabajo').update({ anulado: true, anulado_motivo: m }).eq('id', ot.id), 'OT anulada', undefined) }} />
          </div>
        )}
      </>}

      {actual === 'S' && <>
        <div className="space-y-2" data-chofer><p className="text-[11px] font-black uppercase tracking-wider text-slate-500"><i className="fa-solid fa-comment-dots mr-1" />Lo que dice el chofer</p>
        {sols.length > 0 && <p className="text-[11px] text-slate-500" data-solicitudes-informativas>Es <b>informativo</b>: sirve para saber todo lo que reportó el chofer. No hace falta ponerle un trabajo a cada línea para cerrar la OT (por ejemplo, presión baja de llanta). Asigne trabajo solo a lo que el taller sí va a hacer.</p>}
        {!sols.length && <p className="text-slate-400 italic text-xs">El chofer no reportó novedades.</p>}
        <div className="space-y-2">
          {sols.map(s => {
            const trabs = activos.filter(t => t.solicitud_id === s.id)
            return (
              <div key={s.id} className="bg-slate-50 p-3 rounded-2xl border border-slate-200 text-xs flex flex-col sm:flex-row sm:items-center gap-2">
                <span className="font-mono text-slate-400">#{s.numero_linea}</span>
                <div className="flex-1"><p className="font-bold text-slate-800">{s.descripcion}</p>
                  <p className="text-[11px] text-slate-500">Sugerido: {nombreTaller(s.taller_sugerido)}{trabs.length ? ` · ${trabs.length} trabajo(s): ${trabs.map(t => `#${t.numero_linea} ${t.intervencion_nombre}`).join(', ')}` : ''}{s.motivo ? ` · Motivo: ${s.motivo}` : ''}{s.comentario ? ` — ${s.comentario}` : ''}</p></div>
                <Pildora tipo={s.estado === 'atendida' ? 'ok' : 'neutro'}>{s.estado === 'pendiente' ? 'Informativa' : ESTADOS_SOLICITUD[s.estado]}</Pildora>
                {puede && s.estado === 'pendiente' && <div className="flex gap-1">
                  <button type="button" className="btn-azul py-1.5 px-2.5" data-atender={s.numero_linea} onClick={() => setAgregar({ taller: s.taller_sugerido as Taller, solicitud_id: s.id, texto: `#${s.numero_linea} ${s.descripcion}` })}>Asignar trabajo</button>
                  <button className="btn-gris py-1.5 px-2.5" onClick={() => setModal({ cerrarSol: { id: s.id, estado: 'no_realizada' } })}>No realizada</button>
                  <button className="btn-gris py-1.5 px-2.5" onClick={() => setModal({ cerrarSol: { id: s.id, estado: 'descartada' } })}>Descartar</button>
                </div>}
              </div>
            )
          })}
        </div>
        {puede && <button className="btn-gris" onClick={() => setModal('solicitud')}><i className="fa-solid fa-plus" />Agregar línea</button>}
        </div>

        <div className="space-y-2 border-t border-slate-100 pt-3" data-hallazgos><p className="text-[11px] font-black uppercase tracking-wider text-slate-500"><i className="fa-solid fa-magnifying-glass mr-1" />Hallazgos (del asesor y del técnico)</p>
        <div className="grid grid-cols-3 gap-3">
          <div className="bg-slate-50 p-3 rounded-2xl border border-slate-200"><p className="text-[10px] font-bold uppercase text-slate-400">Trabajos por solicitud del chofer</p><p className="text-xl font-black text-industrial-navy">{deChofer}</p></div>
          <div className="bg-slate-50 p-3 rounded-2xl border border-slate-200"><p className="text-[10px] font-bold uppercase text-slate-400">Trabajos por hallazgos</p><p className="text-xl font-black text-industrial-red">{deHallazgo}</p></div>
          <div className="bg-slate-50 p-3 rounded-2xl border border-slate-200"><p className="text-[10px] font-bold uppercase text-slate-400">% de hallazgos</p><p className="text-xl font-black text-amber-600">{deChofer + deHallazgo ? Math.round(deHallazgo / (deChofer + deHallazgo) * 100) : 0} %</p></div>
        </div>
        {!hall.length && <p className="text-slate-400 italic text-xs">Sin hallazgos. El asesor o el técnico los anotan aquí (o al agregar un trabajo con origen “Hallazgo”).</p>}
        <div className="space-y-2">
          {hall.map(h => (
            <div key={h.id} className="bg-slate-50 p-3 rounded-2xl border border-slate-200 text-xs flex flex-col sm:flex-row sm:items-center gap-2">
              <span className="font-mono text-slate-400">#{h.numero_linea}</span>
              <div className="flex-1"><p className="font-bold text-slate-800">{h.descripcion}</p>
                <p className="text-[11px] text-slate-500">{nombreTaller(h.taller)}{activos.some(t => t.hallazgo_id === h.id) ? ` · trabajo(s): ${activos.filter(t => t.hallazgo_id === h.id).map(t => '#' + t.numero_linea).join(', ')}` : ''}{h.motivo ? ` · Motivo: ${h.motivo}` : ''}</p></div>
              <Pildora tipo={h.estado === 'aprobado' ? 'ok' : 'neutro'}>{h.estado === 'pendiente' ? 'Informativo' : ESTADOS_HALLAZGO[h.estado]}</Pildora>
              {puede && h.estado === 'pendiente' && <div className="flex gap-1">
                <button type="button" className="btn-azul py-1.5 px-2.5" data-registrar-hallazgo={h.numero_linea} onClick={() => setAgregar({ taller: h.taller as Taller, hallazgo_id: h.id, texto: `Hallazgo #${h.numero_linea} ${h.descripcion}` })}>Asignar trabajo</button>
                <button className="btn-gris py-1.5 px-2.5" onClick={() => setModal({ descartarH: h.id })}>Descartar</button>
              </div>}
            </div>
          ))}
        </div>
        <div className="flex flex-wrap gap-2">
          {!cerrada && (puede || ['tecnico', 'lider_taller'].includes(perfil?.rol || '')) && <button className="btn-gris" onClick={() => setModal('hallazgo')}><i className="fa-solid fa-plus" />Anotar hallazgo</button>}
          {puede && !ot.es_montacargas && <button className="btn-azul" data-boton-receta onClick={() => setModal('receta')}><i className="fa-solid fa-list-check" />Cargar receta preventiva</button>}
        </div>
        </div>
      </>}

      {actual === 'MO' && <>
        <div className="flex flex-wrap items-center gap-2">
          {puede && <button type="button" className="btn-rojo" data-agregar-trabajo onClick={() => setAgregar({ taller: 'mecanica' })}><i className="fa-solid fa-plus" />Agregar trabajo (tempario y técnicos)</button>}
          <span className="text-[11px] text-slate-500">{(['mecanica', 'soldadura'] as Taller[]).map(tl => `${nombreTaller(tl)}: ${estadoTrab(tl).t.toLowerCase()}`).join(' · ')}</span>
          <span className="flex-1" />
          {puede && <span className="text-[11px] text-slate-400">Seguimiento por taller:
            <Link to={`/ambiente/mecanica?ot=${ot.id}`} className="text-industrial-blue font-bold ml-1">Mecánica</Link> ·
            <Link to={`/ambiente/soldadura?ot=${ot.id}`} className="text-industrial-blue font-bold ml-1">Soldadura</Link></span>}
        </div>
        <div className="bg-white rounded-xl border border-slate-300 overflow-hidden" data-grilla-mano-obra>
          <TablaTrabajos trabajos={trabajos} mostrarTaller puedeOperar={puede} onEditar={t => setModal({ editar: t })} onNoRealizado={t => setModal({ nr: t })} onAnular={t => setModal({ anular: t })}
            onEstado={(t, est) => accion(() => supabase.from('ot_trabajos').update({ estado: est }).eq('id', t.id), 'Estado actualizado', `Trabajo #${t.numero_linea}.`)}
            onTiempo={(t, n) => accion(() => supabase.from('ot_trabajos').update({ cantidad: n }).eq('id', t.id), 'Tiempo registrado', `Trabajo #${t.numero_linea}: ${n} vez(ces) de ${horasTxt(t.horas_unitarias)}.`)}
            onFecha={(t, f) => accion(() => supabase.from('ot_trabajos').update({ fecha_programada: f }).eq('id', t.id), 'Día del trabajo guardado', `Trabajo #${t.numero_linea}.`)}
            exceso={{ ot: ot.id, ctx: d.ctx, imprevistos: d.imprevistos, onListo: cargar }} />
          {puede && <button type="button" onClick={() => setAgregar({ taller: 'mecanica' })} className="w-full text-left px-3 py-2 border-t border-dashed border-slate-300 text-xs font-bold text-industrial-blue hover:bg-blue-50"><i className="fa-solid fa-plus mr-1" />Nueva línea…</button>}
        </div>
        {activos.length > 0 && (
          <details className="bg-slate-50 rounded-xl border border-slate-200 p-3">
            <summary className="cursor-pointer text-[11px] font-bold uppercase tracking-wider text-slate-600">Fotos de antes y después de cada trabajo</summary>
            <div className="space-y-3 mt-3">
              {activos.map(t => (
                <div key={t.id} className="bg-white p-3 rounded-2xl border border-slate-200 space-y-2">
                  <p className="text-xs font-bold text-slate-700">#{t.numero_linea} {nombreTaller(t.taller as Taller)} · {t.sistema_nombre.toUpperCase()} {'>'} {t.elemento_nombre || '—'} {'>'} {t.intervencion_nombre}</p>
                  <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
                    <Fotos titulo="Antes" tabla="ot_trabajos" registro={t.id} categoria="antes" carpeta={ot.numero} puedeSubir={!cerrada && (opera || asignado || perfil?.rol === 'lider_taller')} />
                    <Fotos titulo="Después" tabla="ot_trabajos" registro={t.id} categoria="despues" carpeta={ot.numero} puedeSubir={!cerrada && (opera || asignado || perfil?.rol === 'lider_taller')} />
                  </div>
                </div>
              ))}
            </div>
          </details>
        )}
        <div className="grid grid-cols-1 md:grid-cols-2 gap-3">
          {(['mecanica', 'soldadura'] as Taller[]).map(tl => {
            const campo = tl === 'mecanica' ? 'obs_supervisor_mecanica' : 'obs_supervisor_soldadura'
            return <div key={tl} data-obs-sup={tl}><ObservacionSupervisor valor={ot[campo] || ''} editable={puede} etiqueta={`Observación del supervisor · ${nombreTaller(tl).toLowerCase()}`}
              onGuardar={v => accion(() => supabase.from('ordenes_trabajo').update({ [campo]: v || null }).eq('id', ot.id), 'Observación guardada')} /></div>
          })}
        </div>
      </>}

      {actual === '6' && <>
        {otSinUnidad(ot.motivo_ingreso) && <IngresoReparado ot={ot} />}
        <div className="tarjeta p-4 space-y-3 border-l-4 border-l-industrial-blue" data-repuestos-matriz>
          <h4 className="font-extrabold text-sm text-industrial-navy"><i className="fa-solid fa-boxes-stacked text-industrial-blue mr-1" />Bodega de repuestos (matriz)</h4>
          <SegmentoRepuestos ot={ot.id} otNumero={ot.numero} cerrada={cerrada} trabajos={trabajos} tecnicos={cat.tecnicos} preventivos={cat.preventivos} />
        </div>
        <SoldaduraOT ot={{ id: ot.id, numero: ot.numero }} abierta={!cerrada && !ot.anulado} />
        <ComprasDeOT ot={ot} cerrada={cerrada} onCambio={cargar} />
      </>}
      {actual === '7' && <SegmentoTerceros ot={ot} cerrada={cerrada} trabajos={trabajos} cat={cat} onCambio={cargar} />}
      {actual === 'FR' && <FriccionEnOT ot={ot} puedeMandar={!cerrada && (opera || tiene('bodega'))} />}
      {actual === 'LL' && <SegmentoLlantas ot={ot} cerrada={cerrada} cat={cat} />}
      {actual === '!' && <Novedades trabajos={trabajos} imprevistos={d.imprevistos} ctx={ctx} puedeOperar={puede} onCambio={cargar} />}

      {actual === '8' && <>
        <p className="text-[11px] text-slate-500">Solo escriben los técnicos asignados a la OT. Fecha, hora y código se ponen solos. No se editan ni se borran: para corregir, se agrega otra observación.</p>
        <div className="space-y-2">
          {d.observaciones.filter(o => !o.anulado).map(o => (
            <div key={o.id} className="bg-slate-50 border-l-4 border-industrial-blue p-3 rounded-r-2xl text-xs">
              <p className="text-[11px] text-slate-500"><b className="text-industrial-blue">{o.tecnico_codigo}</b> · {o.tecnico_nombre} · {fechaHora(o.fecha_hora)}</p>
              <p className="text-slate-800 mt-0.5 whitespace-pre-wrap">{o.texto}</p>
            </div>
          ))}
          {!d.observaciones.length && <p className="text-slate-400 italic text-xs">Sin observaciones de técnicos.</p>}
        </div>
        {asignado && !cerrada && <NuevaObservacion codigo={miTecnico!.codigo} onEnviar={t => accion(() => supabase.from('comentarios_ot').insert({ orden_trabajo_id: ot.id, texto: t }), 'Observación guardada', 'Quedó registrada con su código.')} />}
        {!asignado && miTecnico && !cerrada && <Aviso tipo="info">Usted no está asignado a ningún trabajo de esta OT, por eso no puede escribir aquí. Pida al supervisor que lo asigne al trabajo.</Aviso>}
        {!miTecnico && perfil?.rol === 'tecnico' && !cerrada && <Aviso tipo="alerta">Su usuario no está vinculado a su ficha de técnico, por eso no puede escribir observaciones. El maestro lo vincula en <b>Maestros → Técnicos</b>, campo <b>Usuario vinculado</b>.</Aviso>}
      </>}

      {actual === '$' && <LineasVentas ot={ot} esVentas={tiene('lineas_ot')} />}
      {actual === 'AE' && <SegmentoActa ot={ot} cerrada={cerrada} cat={cat} checklistIngreso={d.checklist as any} onCambio={cargar} />}
      {actual === 'QC' && <SegmentoCalidad ot={ot} cerrada={cerrada} trabajos={trabajos} onCambio={cargar} />}
      {actual === 'RC' && <RescateEnOT ot={ot} cat={cat} sols={sols} opera={opera} />}
      {actual === '✓' && <PanelCierre ot={ot} cerrada={cerrada} trabajos={trabajos} onCambio={cargar} refresco={d} urlWa={urlWa} />}

      {cerrada && <Aviso tipo={ot.anulado ? 'mal' : 'ok'}>{ot.anulado ? `OT anulada: ${ot.anulado_motivo}` : 'OT cerrada: ya no se puede modificar.'}</Aviso>}
      </div>
      {revision && <ModalRevision ot={ot} cat={cat} checklist={d.checklist} danos={d.danos} onCerrar={() => setRevision(false)} onListo={async () => { setRevision(false); toast('Revisión guardada'); await cargar() }} />}
      {agregar && <ModalAgregarTrabajo ot={ot} ctx={ctx} origen={agregar} onCerrar={() => setAgregar(null)}
        onListo={() => { setAgregar(null); if (actual !== 'MO') setPestana('MO'); void cargar() }} />}

      {/* VENTANAS */}
      {modal && typeof modal === 'object' && 'editar' in modal && <ModalEditarTrabajo t={modal.editar} ctx={ctx} aplicaComplejidad={!!cat.sistemas.find(s => s.id === modal.editar.sistema_id)?.aplica_complejidad}
        onCerrar={() => setModal(null)} onListo={() => { setModal(null); cargar() }} />}
      {modal && typeof modal === 'object' && 'nr' in modal && <ModalNoRealizado trabajos={trabajos} ctx={ctx} titulo={titulo} inicial={modal.nr.id} onCerrar={() => setModal(null)} onListo={() => { setModal(null); cargar() }} />}
      {modal && typeof modal === 'object' && 'anular' in modal && (
        <Modal titulo={`Anular trabajo #${modal.anular.numero_linea}`} icono="fa-ban" onCerrar={() => setModal(null)}>
          <p>{modal.anular.sistema_nombre.toUpperCase()} {'>'} {modal.anular.intervencion_nombre}. Queda anulado con su motivo; no se borra.</p>
          <BotonAnular texto="Anular trabajo" onAnular={async m => { if (await accion(() => supabase.from('ot_trabajos').update({ anulado: true, anulado_motivo: m }).eq('id', modal.anular.id), 'Trabajo anulado')) setModal(null) }} />
        </Modal>
      )}
      {modal && typeof modal === 'object' && 'cerrarSol' in modal && <ModalMotivo titulo={modal.cerrarSol.estado === 'descartada' ? 'Descartar línea del chofer' : 'Línea del chofer no realizada'}
        motivos={modal.cerrarSol.estado === 'descartada' ? ctx.motivosDescarte : ctx.motivosNoRealizado} onCerrar={() => setModal(null)}
        onGuardar={async (motivo, comentario) => { if (await accion(() => supabase.from('ot_solicitudes').update({ estado: modal.cerrarSol.estado, motivo, comentario: comentario || null }).eq('id', modal.cerrarSol.id), 'Solicitud actualizada')) setModal(null) }} />}
      {modal && typeof modal === 'object' && 'descartarH' in modal && <ModalMotivo titulo="Descartar hallazgo" motivos={ctx.motivosDescarte} onCerrar={() => setModal(null)}
        onGuardar={async (motivo, comentario) => { if (await accion(() => supabase.from('ot_hallazgos').update({ estado: 'descartado', motivo, comentario: comentario || null }).eq('id', modal.descartarH), 'Hallazgo descartado')) setModal(null) }} />}
      {modal === 'tipo' && <ModalTipo actual={ot.motivo_ingreso} onCerrar={() => setModal(null)}
        onGuardar={async (tipo, motivo) => { if (await accion(() => supabase.rpc('cambiar_tipo_ot', { p_ot: ot.id, p_tipo: tipo, p_motivo: motivo }), 'Tipo de OT cambiado', `Ahora es ${nombreTipoOT(tipo)}. Queda en el historial.`)) setModal(null) }} />}
      {modal === 'receta' && <ModalReceta ot={ot} lectura={ot.lectura ?? null} tecnicos={cat.tecnicos} onCerrar={() => setModal(null)} onListo={() => { setModal(null); cargar() }} />}
      {(modal === 'hallazgo' || modal === 'solicitud') && <ModalLinea titulo={modal === 'hallazgo' ? 'Registrar hallazgo' : 'Agregar línea de la solicitud del chofer'} onCerrar={() => setModal(null)}
        onGuardar={async (descripcion, taller) => {
          const r = modal === 'hallazgo'
            ? await accion(() => supabase.rpc('registrar_hallazgo_ot', { p_ot: ot.id, p_descripcion: descripcion, p_taller: taller }), 'Hallazgo registrado', 'Queda por atender: registre su trabajo cuando corresponda.')
            : await accion(() => supabase.from('ot_solicitudes').insert({ orden_trabajo_id: ot.id, descripcion, taller_sugerido: taller }), 'Línea agregada')
          if (r) setModal(null)
        }} />}
    </section>
  )
}

function ObservacionSupervisor({ valor, editable, etiqueta, onGuardar }: { valor: string; editable: boolean; etiqueta: string; onGuardar: (v: string) => void }) {
  const [v, setV] = useState(valor)
  useEffect(() => setV(valor), [valor])
  return (
    <div className="bg-blue-50/60 p-4 rounded-2xl border border-blue-200 space-y-2 text-xs">
      <p className="font-extrabold text-industrial-blue uppercase">{etiqueta}</p>
      {editable ? <>
        <textarea className="campo-texto" rows={2} value={v} onChange={e => setV(e.target.value)} placeholder="Espacio propio del supervisor / jefe de patio" />
        {v !== valor && <button className="btn-azul" onClick={() => onGuardar(v)}>Guardar observación</button>}
      </> : <p className="text-slate-700">{valor || <span className="italic text-slate-400">Sin observación.</span>}</p>}
    </div>
  )
}

function NuevaObservacion({ codigo, onEnviar }: { codigo: string; onEnviar: (t: string) => Promise<boolean> }) {
  const [t, setT] = useState('')
  return (
    <div className="space-y-2">
      <textarea id="nueva-observacion" className="campo-texto" rows={3} placeholder={`Su observación (queda con su código ${codigo}, la fecha y la hora)`} value={t} onChange={e => setT(e.target.value)} />
      <button className="btn-rojo" disabled={t.trim().length < 3} onClick={async () => { if (await onEnviar(t.trim())) setT('') }}><i className="fa-solid fa-paper-plane" />Guardar observación</button>
    </div>
  )
}

function ModalTipo({ actual, onCerrar, onGuardar }: { actual: string; onCerrar: () => void; onGuardar: (tipo: string, motivo: string) => void }) {
  const [tipo, setTipo] = useState(''); const [motivo, setMotivo] = useState('')
  return (
    <Modal titulo="Cambiar el tipo de la OT" icono="fa-pen" onCerrar={onCerrar} pie={<><button className="btn-gris" onClick={onCerrar}>Cancelar</button><button className="btn-azul" data-guardar-tipo disabled={!tipo || motivo.trim().length < 3} onClick={() => onGuardar(tipo, motivo.trim())}>Cambiar</button></>}>
      <div className="space-y-3 text-xs" data-modal-tipo>
        <p>Ahora es <b>{nombreTipoOT(actual)}</b>.</p>
        <div className="flex flex-wrap gap-1.5">{TIPOS_OT.filter(t => t.k !== actual && !otSinUnidad(t.k)).map(t => (
          <button key={t.k} type="button" data-tipo-ot={t.k} onClick={() => setTipo(t.k)} className={'py-1.5 px-3 rounded-xl border font-bold ' + (tipo === t.k ? 'bg-industrial-navy text-white border-industrial-navy' : 'bg-slate-50 border-slate-200 text-slate-700')}>{t.n}</button>))}</div>
        <Campo etiqueta="Motivo del cambio"><input className="campo-texto" aria-label="Motivo del cambio" placeholder="Ej. Al revisar se vio que es un golpe" value={motivo} onChange={e => setMotivo(e.target.value)} /></Campo>
        <p className="text-[11px] text-slate-500">El cambio queda en el historial de la OT con su nombre, la fecha y el motivo.</p>
      </div>
    </Modal>
  )
}

function ModalMotivo({ titulo, motivos, onCerrar, onGuardar }: { titulo: string; motivos: string[]; onCerrar: () => void; onGuardar: (m: string, c: string) => void }) {
  const [m, setM] = useState(motivos[0] || ''); const [c, setC] = useState('')
  return (
    <Modal titulo={titulo} icono="fa-ban" onCerrar={onCerrar} pie={<><button className="btn-gris" onClick={onCerrar}>Cancelar</button><button className="btn-rojo" disabled={!m} onClick={() => onGuardar(m, c)}>Guardar</button></>}>
      <Campo etiqueta="Motivo (obligatorio)"><select className="campo-texto" value={m} onChange={e => setM(e.target.value)}>{motivos.map(x => <option key={x}>{x}</option>)}</select></Campo>
      <Campo etiqueta="Comentario"><textarea className="campo-texto" rows={2} value={c} onChange={e => setC(e.target.value)} /></Campo>
    </Modal>
  )
}

function ModalLinea({ titulo, onCerrar, onGuardar }: { titulo: string; onCerrar: () => void; onGuardar: (d: string, t: string) => void }) {
  const [d, setD] = useState(''); const [t, setT] = useState('mecanica')
  return (
    <Modal titulo={titulo} icono="fa-plus" onCerrar={onCerrar} pie={<><button className="btn-gris" onClick={onCerrar}>Cancelar</button><button className="btn-azul" disabled={d.trim().length < 3} onClick={() => onGuardar(d.trim(), t)}>Guardar</button></>}>
      <Campo etiqueta="Descripción"><input autoFocus className="campo-texto" value={d} onChange={e => setD(e.target.value)} /></Campo>
      <Campo etiqueta="Taller"><div className="flex gap-1.5">{TALLERES.map(x => <button type="button" key={x.k} onClick={() => setT(x.k)}
        className={'flex-1 py-2 border rounded-xl text-xs font-bold ' + (t === x.k ? 'bg-industrial-blue text-white border-industrial-blue' : 'bg-slate-50 text-slate-700 border-slate-200')}>{x.n}</button>)}</div></Campo>
    </Modal>
  )
}

/** Revisión de la unidad (checklist de recepción y daños): la hace el técnico desde su usuario o quien opera la OT. */
function ModalRevision({ ot, cat, checklist, danos, onCerrar, onListo }: { ot: any; cat: Catalogos; checklist: any[]; danos: any[]; onCerrar: () => void; onListo: () => Promise<void> }) {
  const veh = cat.vehiculos.find(v => v.id === ot.vehiculo_id)
  const tv = cat.tipos.find(t => t.id === veh?.tipo_vehiculo_id)
  const [valores, setValores] = useState<FilaChecklist[]>(() => checklist.map(c => ({ item_checklist_id: c.item_checklist_id, resultado: c.resultado, observacion: c.observacion || '' })))
  const [nuevos, setNuevos] = useState<Dano[]>([])
  const [error, setError] = useState('')
  const [ocupado, setOcupado] = useState(false)
  const items = cat.items.filter(i => i.activo !== false)
  const hechos = valores.filter(v => v.resultado).length
  async function guardar() {
    setError('')
    const sinObs = valores.find(c => c.resultado && c.resultado !== 'ok' && !c.observacion?.trim())
    if (sinObs) { setError('Escriba una observación en los puntos marcados como Falta o Dañado.'); return }
    setOcupado(true)
    const r = await supabase.rpc('guardar_revision_ot', { p: { orden_trabajo_id: ot.id, checklist: valores.filter(v => v.resultado), danos: nuevos } })
    setOcupado(false)
    if (r.error) { setError(mensajeError(r.error)); return }
    await onListo()
  }
  return (
    <Modal titulo={`Revisión de la unidad · ${ot.numero}`} icono="fa-list-check" ancho="max-w-4xl" onCerrar={onCerrar}
      pie={<><span className="text-xs text-slate-500 mr-auto">{hechos} de {items.length} puntos revisados{nuevos.length ? ` · ${nuevos.length} daño(s) nuevo(s)` : ''}</span>
        <button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" disabled={ocupado} onClick={() => void guardar()}>Guardar revisión</button></>}>
      <p className="text-xs text-slate-500">Marque cada punto: OK, falta o dañado (con observación). Toque el dibujo para marcar golpes o daños nuevos. Lo que ya estaba marcado se puede corregir.</p>
      <div data-revision-checklist><Checklist items={items} valores={valores} onChange={setValores} /></div>
      {tv && <details className="bg-slate-50 rounded-2xl border border-slate-200 p-3" open={danos.length === 0}><summary className="cursor-pointer text-xs font-bold text-slate-700 uppercase">Daños ({danos.length} ya registrados{nuevos.length ? ` + ${nuevos.length} nuevos` : ''})</summary>
        <div className="mt-2"><DiagramaDanos diagrama={tv.diagrama} danos={nuevos} previos={danos as Dano[]} onChange={setNuevos} numeroInicial={Math.max(0, ...danos.map((x: any) => Number(x.numero_marca) || 0)) + 1} /></div></details>}
      {error && <Aviso tipo="mal">{error}</Aviso>}
    </Modal>
  )
}

/** 089: pestaña «Rescate» de la OT de rescate: lo mismo que el módulo de rescates (técnicos, bitácora, repuestos y cierre) ligado a esta OT. */
function RescateEnOT({ ot, cat, sols, opera }: { ot: any; cat: Catalogos; sols: { descripcion: string }[]; opera: boolean }) {
  const toast = useToast()
  const [rid, setRid] = useState<string | null | undefined>(undefined)
  const [nuevo, setNuevo] = useState(false)
  const cargar = () => supabase.from('rescates').select('id').eq('orden_trabajo_id', ot.id).eq('anulado', false).limit(1).then(r => setRid(r.data?.[0]?.id || null))
  useEffect(() => { void cargar() }, [ot.id])
  if (rid === undefined) return <Cargando />
  if (rid) return <div data-rescate-en-ot><FichaRescate id={rid} cat={cat} enOT /></div>
  return <div className="space-y-3" data-rescate-en-ot>
    <Aviso tipo="alerta">Esta es una OT de <b>rescate</b>. Anote dónde está la unidad, qué falla reporta y qué técnicos van. Después lleve aquí la bitácora, los repuestos y el cierre del rescate, igual que en el módulo de Rescates.</Aviso>
    {opera && <button type="button" className="btn-rojo" data-iniciar-rescate onClick={() => setNuevo(true)}><i className="fa-solid fa-truck-medical" />Asignar el rescate</button>}
    {nuevo && <ModalRescate cat={cat} inicial={{ vehiculo_id: ot.vehiculo_id, conductor_id: ot.conductor_id || '', falla_reportada: sols.map(x => x.descripcion).join('; ') || ot.falla_reportada || '', prioridad: 'alta' }}
      onCerrar={() => setNuevo(false)}
      onGuardado={async r => {
        try { ok(await supabase.rpc('ligar_rescate_ot', { p_ot: ot.id, p_rescate: r.id })); toast('Rescate asignado', `${r.numero}: los técnicos lo ven en «Mis rescates».`); await cargar() }
        catch (e) { toast('No se pudo ligar el rescate', mensajeError(e), 'alerta') }
      }} />}
  </div>
}
