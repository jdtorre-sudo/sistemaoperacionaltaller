/* eslint-disable @typescript-eslint/no-explicit-any */
// Solicitudes de flota (073): turnos que llegan de SID (inspección visual reprobada, coordinador de flota).
// El asesor los programa (SID avisa al chofer) o los rechaza; cuando el carro llega, abre la OT con las fallas ya escritas.
import { useEffect, useMemo, useState } from 'react'
import { Link, useNavigate } from 'react-router-dom'
import { supabase, ok, mensajeError } from '../lib/supabase'
import { useSesion } from '../lib/sesion'
import { useFiltroUrl } from '../lib/navegacion'
import { fechaHora } from '../lib/formato'
import { norm } from '../lib/inventario'
import { ESTADOS_SID, ORIGEN_SID, sincronizarSid, type TurnoSid } from '../lib/sid'
import { Aviso, Campo, Cargando, Modal, Pildora, useMensaje, useToast } from '../components/ui'
import { ChipsFiltro } from '../components/TablaKardex'

const ahoraMas = (h: number) => { const d = new Date(Date.now() + h * 3600e3); d.setMinutes(0 - d.getTimezoneOffset(), 0, 0); return d.toISOString().slice(0, 16) }
const VISTAS = [{ k: 'atender', n: 'Por atender' }, { k: 'en_ot', n: 'En OT' }, { k: 'historial', n: 'Cerradas y rechazadas' }]
const TONO_PRIO: Record<string, 'mal' | 'alerta' | 'neutro'> = { ALTA: 'mal', MEDIA: 'alerta', BAJA: 'neutro' }

export default function SolicitudesFlota() {
  const { tiene, perfil } = useSesion()
  const nav = useNavigate()
  const toast = useToast()
  const msg = useMensaje()
  const puede = tiene('operar_ot')
  const maestro = perfil?.rol === 'maestro'
  const [vista, setVista] = useFiltroUrl('ver', 'atender')
  const [q, setQ] = useFiltroUrl('buscar', '')
  const [filas, setFilas] = useState<TurnoSid[] | null>(null)
  const [est, setEst] = useState<any>(null)
  const [fallidos, setFallidos] = useState<any[]>([])
  const [sel, setSel] = useState<string[]>([])
  const [modal, setModal] = useState<null | { tipo: 'programar' | 'rechazar'; ids: string[] }>(null)
  const [hora, setHora] = useState(ahoraMas(2))
  const [texto, setTexto] = useState('')
  const [ocupado, setOcupado] = useState(false)
  const [foto, setFoto] = useState<string | null>(null)

  async function cargar() {
    try {
      const [t, e] = await Promise.all([
        supabase.from('v_sid_turnos').select('*').order('fecha_solicitud', { ascending: false }).limit(500),
        supabase.rpc('sid_estado')
      ])
      setFilas(ok(t) as TurnoSid[]); setEst(ok(e))
      if (maestro) setFallidos(ok(await supabase.from('sid_eventos').select('id, sid_id, accion, intentos, http, respuesta, creado_en').eq('estado', 'fallido').order('id').limit(50)) as any[])
    } catch (e) { msg.mal(mensajeError(e)) }
  }
  async function traer(forzar = false) {
    const r = await sincronizarSid({ forzar })
    if (forzar && !r.ok) msg.mal(`No se pudo conectar con SID: ${r.mensaje || 'la función /api/sid no respondió. Revise las variables en Cloudflare (SID_URL) y vuelva a publicar.'}`)
    else if (forzar && r.turnos?.error) msg.mal(r.turnos.error)
    else if (forzar) msg.limpiar()
    await cargar()
  }
  useEffect(() => {
    void cargar().then(() => traer())
    const i = setInterval(() => { void traer() }, 60000)
    return () => clearInterval(i)
  }, [])

  const t = norm(q)
  const vis = useMemo(() => (filas || []).filter(f =>
    (vista === 'atender' ? ['nuevo', 'programado'].includes(f.estado) : vista === 'en_ot' ? f.estado === 'en_ot' : ['cerrado', 'rechazado', 'cancelado'].includes(f.estado)) &&
    (!t || norm(`${f.vehiculo_codigo || ''} ${f.movil_codigo || ''} ${f.movil_placa || ''} ${f.chofer_nombre || ''} ${f.fallas.join(' ')} ${f.motivo || ''} ${f.sid_id}`).includes(t))), [filas, vista, t])
  const grupos = useMemo(() => {
    const m = new Map<string, TurnoSid[]>()
    for (const f of vis) { const k = f.vehiculo_id || `?${f.movil_codigo || f.movil_placa}`; m.set(k, [...(m.get(k) || []), f]) }
    return [...m.values()]
  }, [vis])
  const cuenta = (e: string[]) => (filas || []).filter(f => e.includes(f.estado)).length

  async function hacer(fn: () => Promise<unknown>, listo: string) {
    setOcupado(true); msg.limpiar()
    try { await fn(); toast('Listo', listo); setModal(null); setSel([]); setTexto(''); await cargar(); void sincronizarSid({ soloAvisos: true }).then(cargar) }
    catch (e) { msg.mal(mensajeError(e)) } finally { setOcupado(false) }
  }
  const programar = (ids: string[]) => hacer(async () => ok(await supabase.rpc('sid_programar', { p_ids: ids, p_hora: new Date(hora).toISOString(), p_observacion: texto || null })), 'Turno programado: SID le avisa al chofer.')
  const rechazar = (ids: string[]) => hacer(async () => ok(await supabase.rpc('sid_rechazar', { p_ids: ids, p_motivo: texto })), 'Solicitud rechazada y avisada a SID.')
  const agregar = (ids: string[], ot: string, num: string) => hacer(async () => ok(await supabase.rpc('sid_agregar_a_ot', { p_ids: ids, p_ot: ot })), `Las fallas se agregaron a la ${num}.`)
  const activar = (a: boolean) => hacer(async () => { ok(await supabase.rpc('sid_activar', { p_activo: a })); if (a) await sincronizarSid({ forzar: true }) }, a ? 'SID conectado.' : 'SID desconectado.')
  const reintentar = (id: number, descartar: boolean) => hacer(async () => ok(await supabase.rpc('sid_reintentar_evento', { p_id: id, p_descartar: descartar })), descartar ? 'Aviso descartado.' : 'Se volverá a mandar.')

  if (!filas) return <Cargando />
  return (
    <div className="space-y-3" data-solicitudes-flota>
      <div className="tarjeta p-4 flex flex-col sm:flex-row sm:items-center gap-3 justify-between">
        <div className="text-xs space-y-0.5">
          <div className="font-bold text-slate-800"><i className="fa-solid fa-satellite-dish mr-1.5 text-industrial-blue" />Conexión con SID: {est?.activo ? <Pildora tipo="ok">Conectado</Pildora> : <Pildora tipo="neutro">Desconectado</Pildora>}</div>
          {est?.activo && <div className="text-slate-500">Última consulta correcta: {est.ultimo_ok ? fechaHora(est.ultimo_ok) : 'todavía ninguna'} · entran las solicitudes desde {fechaHora(est.desde)}</div>}
          {est?.activo && Number(est.avisos_pendientes) > 0 && <div className="text-amber-600">{est.avisos_pendientes} aviso(s) por mandar a SID</div>}
          {est?.ultimo_error && <div className="text-industrial-red">Último error ({fechaHora(est.ultimo_error_en)}): {est.ultimo_error}</div>}
        </div>
        <div className="flex gap-2 flex-wrap">
          {est?.activo && <button className="btn-gris" disabled={ocupado} onClick={() => traer(true)}><i className="fa-solid fa-rotate" />Traer ahora</button>}
          {maestro && <button className={est?.activo ? 'btn-gris' : 'btn-rojo'} disabled={ocupado} onClick={() => activar(!est?.activo)}><i className="fa-solid fa-plug" />{est?.activo ? 'Desconectar' : 'Conectar SID'}</button>}
        </div>
      </div>
      {!est?.activo && <Aviso tipo="info">La conexión con SID está apagada. {maestro ? 'Tóquela en «Conectar SID»: entrarán las solicitudes creadas desde hoy.' : 'La enciende el maestro.'}</Aviso>}
      {maestro && fallidos.length > 0 && <Aviso tipo="mal">
        <b>SID no aceptó {fallidos.length} aviso(s)</b> después de 8 intentos. Revise el motivo y vuelva a mandarlo o descártelo.
        <ul className="mt-2 space-y-1">{fallidos.map(e => <li key={e.id} className="flex flex-wrap items-center gap-2">
          <span>Turno {e.sid_id} · {e.accion} · HTTP {e.http || '—'} · <span className="text-slate-600">{(e.respuesta || '').slice(0, 160)}</span></span>
          <button className="btn-gris py-1" disabled={ocupado} onClick={() => reintentar(e.id, false)}>Reintentar</button>
          <button className="btn-gris py-1" disabled={ocupado} onClick={() => reintentar(e.id, true)}>Descartar</button></li>)}</ul>
      </Aviso>}
      {msg.vista}
      <div className="flex flex-col sm:flex-row gap-2 sm:items-center">
        <ChipsFiltro valor={vista} onChange={v => { setVista(v || 'atender'); setSel([]) }} opciones={VISTAS.map(v => [v.k, `${v.n} (${cuenta(v.k === 'atender' ? ['nuevo', 'programado'] : v.k === 'en_ot' ? ['en_ot'] : ['cerrado', 'rechazado', 'cancelado'])})`] as [string, string])} />
        <input className="campo-texto max-w-xs" placeholder="Buscar unidad, placa, chofer, falla…" value={q} onChange={e => setQ(e.target.value)} />
      </div>
      {!grupos.length && <p className="text-xs text-slate-400 py-8 text-center">No hay solicitudes en esta vista.</p>}
      {grupos.map(g => {
        const v = g[0]
        const abiertos = g.filter(f => ['nuevo', 'programado'].includes(f.estado))
        const elegidos = abiertos.filter(f => sel.includes(f.id)).map(f => f.id)
        const ids = elegidos.length ? elegidos : abiertos.map(f => f.id)
        return (
          <div key={v.id} className="tarjeta overflow-hidden" data-grupo-sid={v.vehiculo_codigo || v.movil_codigo}>
            <div className="px-4 py-3 bg-slate-50 border-b border-slate-200 flex flex-wrap items-center gap-2 justify-between">
              <div className="text-sm font-extrabold text-industrial-navy">
                {v.vehiculo_id ? <Link className="hover:underline" to={`/flota/${v.vehiculo_id}`}>{v.vehiculo_codigo}</Link> : <span>{v.movil_codigo}</span>}
                <span className="text-slate-400 font-normal ml-2">{v.movil_placa}</span>
                {v.chofer_nombre && <span className="text-xs text-slate-600 font-semibold ml-3"><i className="fa-solid fa-user mr-1" />{v.chofer_nombre}{v.chofer_telefono ? ` · ${v.chofer_telefono}` : ''}</span>}
                {!v.vehiculo_id && <span className="ml-2"><Pildora tipo="mal">Unidad no encontrada en el sistema</Pildora></span>}
                {v.ot_abierta_id && <Link to={`/ot/${v.ot_abierta_id}`} className="ml-2"><Pildora tipo="info">OT abierta {v.ot_abierta_numero}</Pildora></Link>}
              </div>
              {puede && abiertos.length > 0 && <div className="flex flex-wrap gap-1.5">
                <button className="btn-gris" disabled={ocupado} onClick={() => { setHora(ahoraMas(2)); setTexto(''); setModal({ tipo: 'programar', ids }) }}><i className="fa-solid fa-calendar-check" />Programar llegada</button>
                <button className="btn-gris" disabled={ocupado} onClick={() => { setTexto(''); setModal({ tipo: 'rechazar', ids }) }}><i className="fa-solid fa-ban" />Rechazar</button>
                {v.ot_abierta_id
                  ? <button className="btn-rojo" disabled={ocupado} onClick={() => agregar(ids, v.ot_abierta_id!, v.ot_abierta_numero || '')}><i className="fa-solid fa-plus" />Agregar a la {v.ot_abierta_numero}</button>
                  : v.vehiculo_id && <button className="btn-rojo" disabled={ocupado} onClick={() => nav(`/ot/nueva?sid=${ids.join(',')}`)}><i className="fa-solid fa-folder-open" />Llegó: abrir OT</button>}
              </div>}
            </div>
            {puede && abiertos.length > 1 && <p className="px-4 pt-2 text-[11px] text-slate-500">Hay {abiertos.length} solicitudes de esta unidad: los botones toman {elegidos.length ? `las ${elegidos.length} marcadas` : 'todas'}. Marque solo las que quiera.</p>}
            <div className="divide-y divide-slate-100">{g.map(f => <Turno key={f.id} f={f} marcable={puede && ['nuevo', 'programado'].includes(f.estado) && abiertos.length > 1}
              marcado={sel.includes(f.id)} onMarcar={m => setSel(m ? [...sel, f.id] : sel.filter(x => x !== f.id))} onFoto={setFoto} />)}</div>
          </div>
        )
      })}

      {modal && <Modal titulo={modal.tipo === 'programar' ? 'Programar llegada al taller' : 'Rechazar solicitud'} icono={modal.tipo === 'programar' ? 'fa-calendar-check' : 'fa-ban'} onCerrar={() => setModal(null)}
        pie={<><button className="btn-gris" onClick={() => setModal(null)}>Cancelar</button>
          <button className="btn-rojo" disabled={ocupado} onClick={() => modal.tipo === 'programar' ? programar(modal.ids) : rechazar(modal.ids)}>{ocupado ? 'Guardando…' : modal.tipo === 'programar' ? 'Programar' : 'Rechazar'}</button></>}>
        <div className="space-y-3">
          {modal.tipo === 'programar' ? <>
            <Campo etiqueta="Fecha y hora en que debe llegar" ayuda="SID le avisa al chofer con esta hora."><input type="datetime-local" className="campo-texto" value={hora} onChange={e => setHora(e.target.value)} /></Campo>
            <Campo etiqueta="Observación para el chofer (opcional)"><textarea className="campo-texto" rows={2} value={texto} onChange={e => setTexto(e.target.value)} /></Campo>
          </> : <Campo etiqueta="Motivo del rechazo *" ayuda="SID se lo muestra al coordinador de flota."><textarea className="campo-texto" rows={3} value={texto} onChange={e => setTexto(e.target.value)} placeholder="Ej. La falla ya se reparó en la OT anterior" /></Campo>}
          <p className="text-[11px] text-slate-500">{modal.ids.length} solicitud(es).</p>
        </div>
      </Modal>}
      {foto && <Modal titulo="Foto de la inspección" icono="fa-image" ancho="max-w-3xl" onCerrar={() => setFoto(null)}><img src={foto} alt="Foto de la inspección" className="w-full rounded-xl" /></Modal>}
    </div>
  )
}

function Turno({ f, marcable, marcado, onMarcar, onFoto }: { f: TurnoSid; marcable: boolean; marcado: boolean; onMarcar: (m: boolean) => void; onFoto: (u: string) => void }) {
  const e = ESTADOS_SID[f.estado] || { n: f.estado, tono: 'neutro' as const }
  return (
    <div className="p-4 flex gap-3 text-xs" data-turno-sid={f.sid_id}>
      {marcable && <input type="checkbox" className="w-5 h-5 mt-0.5 accent-industrial-blue" checked={marcado} onChange={x => onMarcar(x.target.checked)} aria-label={`Marcar turno ${f.sid_id}`} />}
      <div className="flex-1 min-w-0 space-y-1.5">
        <div className="flex flex-wrap items-center gap-1.5">
          <Pildora tipo={e.tono}>{e.n}</Pildora>
          {f.prioridad && <Pildora tipo={TONO_PRIO[f.prioridad] || 'neutro'}>Prioridad {f.prioridad.toLowerCase()}</Pildora>}
          <span className="font-bold text-slate-700">{ORIGEN_SID[f.origen] || f.origen_texto || f.origen}</span>
          {f.puntaje != null && <span className="text-slate-500">· puntaje {f.puntaje}</span>}
          {f.km_inspeccion != null && <span className="text-slate-500">· {Number(f.km_inspeccion).toLocaleString('es-EC')} km</span>}
          <span className="text-slate-400">· {fechaHora(f.fecha_solicitud)} · turno SID {f.sid_id}{f.solicitante ? ` · pidió ${f.solicitante}` : ''}</span>
        </div>
        {f.fallas.length > 0 && <ul className="list-disc ml-5 text-slate-800 font-semibold">{f.fallas.map((x, i) => <li key={i}>{x}</li>)}</ul>}
        {f.fallas_conductor.length > 0 && <div className="text-slate-600"><b>Del conductor:</b> {f.fallas_conductor.join(' · ')}</div>}
        {f.accesorios && <div className="text-amber-700"><i className="fa-solid fa-toolbox mr-1" /><b>Accesorios faltantes:</b> {f.accesorios}</div>}
        {f.motivo && !f.fallas.includes(f.motivo) && <div className="text-slate-500">Motivo: {f.motivo}</div>}
        {f.fotos?.length > 0 && <div className="flex flex-wrap gap-1.5 pt-1">{f.fotos.map((p, i) => <button key={i} type="button" onClick={() => onFoto(p.url)} title={p.campo || ''}>
          <img src={p.url} alt={p.campo || 'foto'} loading="lazy" className="w-16 h-16 object-cover rounded-lg border border-slate-200" /></button>)}</div>}
        {f.estado === 'programado' && <div className="text-amber-700 font-bold"><i className="fa-solid fa-calendar mr-1" />Debe llegar: {fechaHora(f.hora_programada)}{f.observacion ? ` · ${f.observacion}` : ''}</div>}
        {f.estado === 'rechazado' && <div className="text-slate-500">Rechazada: {f.rechazo_motivo}</div>}
        {f.estado === 'cancelado' && f.observacion && <div className="text-slate-500">{f.observacion}</div>}
        {f.orden_trabajo_id && <div><Link className="font-bold text-industrial-blue hover:underline" to={`/ot/${f.orden_trabajo_id}`}>{f.ot_numero}</Link>{f.fase_sid ? <span className="text-slate-400"> · en SID: {f.fase_sid.toLowerCase().replace(/_/g, ' ')}</span> : null}</div>}
        {Number(f.avisos_pendientes) > 0 && <div className="text-[11px] text-slate-400"><i className="fa-solid fa-clock mr-1" />{f.avisos_pendientes} aviso(s) por llegar a SID{f.ultimo_error ? ` · último error: ${f.ultimo_error.slice(0, 120)}` : ''}</div>}
      </div>
    </div>
  )
}
