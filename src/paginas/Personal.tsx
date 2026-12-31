/* eslint-disable @typescript-eslint/no-explicit-any */
// Gestión de personal (sección 8): asistencia rápida, calendario, solicitudes, novedades, saldos y utilización.
import HorasExtras from './HorasExtras'
import { useEffect, useMemo, useState } from 'react'
import { Navigate, useNavigate, useParams } from 'react-router-dom'
import { supabase, ok, mensajeError } from '../lib/supabase'
import { useSesion } from '../lib/sesion'
import { cargarCatalogos, grupoPersona, todoElPersonal, type Catalogos } from '../lib/catalogos'
import SelectorPersona, { gruposPersonal } from '../components/SelectorPersona'
import { fecha, fechaHora, hoyISO, nombreTaller, hm, jornadaTurno, nombreTurno } from '../lib/formato'
import { fN, pNum } from '../lib/inventario'
import { ESTADOS_ASIST, ESTADOS_AUSENCIA, TIPOS_AUSENCIA, diaSemana, inicioSemana, leerAusencias, leerSaldos, nombreAusencia, periodoProduccion, rpc, sumar, type Ausencia, type Saldo } from '../lib/personal'
import { horasTurno } from './Turnos'
import { Aviso, BotonAnular, Campo, Cargando, MarcaJornada, Modal, Pildora, TituloSeccion, useMensaje, useToast } from '../components/ui'
import { ChipsFiltro, Tarjeta } from '../components/TablaKardex'
import { CalendarioPersonal } from '../components/CalendarioPersonal'
import { Cara, Leyenda, Personita, RejillaPersonas, colorSemaforo, useFotosPerfil, type ColorPersona } from '../components/Personitas'

type R = any
const PESTANAS = [
  { k: 'asistencia', n: 'Asistencia del día', icono: 'fa-user-check' }, { k: 'calendario', n: 'Calendario', icono: 'fa-calendar-days' },
  { k: 'solicitudes', n: 'Vacaciones y permisos', icono: 'fa-plane-departure' }, { k: 'novedades', n: 'Novedades', icono: 'fa-bullhorn' },
  { k: 'saldos', n: 'Saldos', icono: 'fa-scale-balanced' }, { k: 'utilizacion', n: 'Horas y utilización', icono: 'fa-chart-line' },
  { k: 'horas_extras', n: 'Horas extras', icono: 'fa-business-time' }
]

export default function Personal() {
  const { pestana } = useParams()
  const nav = useNavigate()
  const { tiene } = useSesion()
  const [cat, setCat] = useState<Catalogos | null>(null)
  const [pend, setPend] = useState(0)
  useEffect(() => { cargarCatalogos().then(setCat).catch(() => undefined); supabase.from('ausencias').select('id', { count: 'exact', head: true }).eq('estado', 'solicitado').eq('anulado', false).then(r => setPend(r.count || 0)) }, [pestana])
  if (!tiene('gestion_personal')) return <Aviso tipo="alerta">Gestión de personal es para el supervisor, el maestro o quien tenga el permiso “Gestión de personal”.</Aviso>
  const actual = PESTANAS.find(p => p.k === pestana)
  if (!actual) return <Navigate to="/personal/asistencia" replace />
  return (
    <section className="space-y-5">
      <TituloSeccion icono="fa-users-gear" titulo="Gestión de personal" subtitulo="Asistencia, novedades, vacaciones y días libres, saldos y horas disponibles de los técnicos.">
        <button type="button" className="btn-gris" onClick={() => nav('/tecnicos')}><i className="fa-solid fa-people-group" />Estado de técnicos</button>
      </TituloSeccion>
      <div className="bg-slate-100 p-1.5 rounded-2xl border border-slate-200 flex flex-nowrap sm:flex-wrap gap-1 overflow-x-auto custom-scrollbar">
        {PESTANAS.map(p => (
          <button key={p.k} onClick={() => nav(`/personal/${p.k}`)} className={'py-2 px-3 rounded-xl text-xs font-bold transition flex items-center gap-1.5 whitespace-nowrap shrink-0 ' + (p.k === actual.k ? 'bg-industrial-navy text-white shadow-md' : 'text-slate-600 hover:bg-white')}>
            <i className={`fa-solid ${p.icono}`} />{p.n}{p.k === 'solicitudes' && pend > 0 && <span className="bg-industrial-red text-white rounded-full px-1.5 text-[10px]">{pend}</span>}
          </button>
        ))}
      </div>
      {!cat ? <Cargando /> : <div key={actual.k}>
        {actual.k === 'asistencia' && <Asistencia cat={cat} />}
        {actual.k === 'calendario' && <CalendarioPersonal />}
        {actual.k === 'solicitudes' && <Solicitudes cat={cat} onCambio={() => supabase.from('ausencias').select('id', { count: 'exact', head: true }).eq('estado', 'solicitado').eq('anulado', false).then(r => setPend(r.count || 0))} />}
        {actual.k === 'novedades' && <Novedades cat={cat} />}
        {actual.k === 'saldos' && <Saldos />}
        {actual.k === 'utilizacion' && <Utilizacion cat={cat} />}
        {actual.k === 'horas_extras' && <HorasExtras cat={cat} />}
      </div>}
    </section>
  )
}

// ======================================================================= Asistencia del día
/** Color de la personita según la asistencia del día. */
const COLOR_ASIST: Record<string, ColorPersona> = { presente: 'verde', atraso: 'amarillo', falta: 'rojo', permiso: 'naranja', licencia_medica: 'naranja', dia_libre: 'azul', vacaciones: 'azul', no_programado: 'gris' }

function Asistencia({ cat }: { cat: Catalogos }) {
  const toast = useToast()
  const [dia, setDia] = useState(hoyISO())
  const [taller, setTaller] = useState('')
  const [filas, setFilas] = useState<Record<string, R> | null>(null)
  const [guardado, setGuardado] = useState(false)
  const [feriado, setFeriado] = useState<string | null>(null)
  const [ocupado, setOcupado] = useState(false)
  const [comoTabla, setComoTabla] = useState(false)
  const [editar, setEditar] = useState<string | null>(null)
  // Todo el personal: técnicos y personal de apoyo (compras, bodega, controlistas…)
  const tecnicos = todoElPersonal(cat).filter(t => t.activo)
  const turnos = cat.turnos.filter(t => t.activo)
  const dsem = diaSemana(dia)
  useEffect(() => {
    let vivo = true
    ;(async () => {
      const [as, au, fe] = await Promise.all([
        supabase.from('asistencia').select('*').eq('fecha', dia).then(r => ok(r) as R[]),
        supabase.from('ausencias').select('*').eq('anulado', false).eq('estado', 'aprobado').lte('desde', dia).gte('hasta', dia).then(r => ok(r) as R[]),
        supabase.from('feriados').select('nombre').eq('fecha', dia).eq('activo', true).maybeSingle().then(r => r.data as R)
      ])
      if (!vivo) return
      setFeriado(fe?.nombre || null); setGuardado(as.length > 0)
      const o: Record<string, R> = {}
      for (const t of tecnicos) {
        const a = as.find(x => x.tecnico_id === t.id)
        if (a) { o[t.id] = { estado: a.estado, turno_id: a.turno_id || '', hora_entrada: a.hora_entrada?.slice(0, 5) || '', hora_salida: a.hora_salida?.slice(0, 5) || '', horas_descuento: a.horas_descuento ? String(a.horas_descuento) : '', comentario: a.comentario || '', supervisor_reemplazo: !!a.supervisor_reemplazo }; continue }
        const au1 = au.find(x => x.tecnico_id === t.id)
        // Lunes a viernes: su turno base. Sábado y domingo: no le toca hasta que se marque.
        const base = turnos.find(x => x.id === t.turno_id && x.dias.includes(dsem)) || (dsem <= 5 ? turnos.find(x => x.dias.includes(dsem)) : null)
        o[t.id] = { estado: au1 ? au1.tipo : base ? 'presente' : 'no_programado', turno_id: base?.id || '', hora_entrada: '', hora_salida: '', horas_descuento: '', comentario: au1 ? 'Ausencia aprobada' : '', supervisor_reemplazo: false }
      }
      setFilas(o)
    })().catch(e => toast('No se pudo cargar', mensajeError(e), 'alerta'))
    return () => { vivo = false }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [dia])
  const vis = tecnicos.filter(t => !taller || grupoPersona(cat, t) === taller)
  const { fotos } = useFotosPerfil(tecnicos.map(t => t.id))
  const poner = (id: string, k: string, v: string) => setFilas(f => ({ ...f!, [id]: { ...f![id], [k]: v } }))
  const horas = (r: R) => {
    if (!['presente', 'atraso', 'permiso'].includes(r.estado)) return 0
    const t = turnos.find(x => x.id === r.turno_id)
    let h = r.hora_entrada && r.hora_salida ? horasTurno({ hora_inicio: r.hora_entrada, hora_fin: r.hora_salida, descanso_min: t?.descanso_min || 0 }) : t ? horasTurno(t) : 8
    h -= pNum(r.horas_descuento) || 0; return Math.max(h, 0)
  }
  // 133: supervisor de reemplazo. Cuenta al 100 % solo si ese día un supervisor titular está libre.
  const titularLibre = !!filas && tecnicos.some(t => t.supervisor_titular && ['dia_libre', 'vacaciones', 'licencia_medica', 'falta', 'no_programado'].includes(filas[t.id]?.estado))
  const esReemplazo = (r: R) => !!r?.supervisor_reemplazo && ['presente', 'atraso', 'permiso'].includes(r.estado)
  const colorDe = (r: R): ColorPersona => esReemplazo(r) && titularLibre ? 'violeta' : COLOR_ASIST[r.estado] || 'gris'
  const marcarTurno = (turnoId: string) => setFilas(f => { const n = { ...f! }; for (const t of vis) n[t.id] = { ...n[t.id], estado: 'presente', turno_id: turnoId }; return n })
  async function guardar() {
    if (!filas) return
    setOcupado(true)
    try {
      const n = await rpc('guardar_asistencia', { p_fecha: dia, p_filas: vis.map(t => ({ tecnico_id: t.id, ...filas[t.id], horas_descuento: pNum(filas[t.id].horas_descuento) || 0 })) })
      setGuardado(true); toast('Asistencia guardada', `${n} técnicos · ${fecha(dia)}`)
    } catch (e) { toast('No se guardó', (e as Error).message, 'alerta') } finally { setOcupado(false) }
  }
  const resumen = useMemo(() => { const c: Record<string, number> = {}; for (const t of vis) { const e = filas?.[t.id]?.estado; if (e) c[e] = (c[e] || 0) + 1 } return c }, [filas, vis])
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center gap-2">
        <button type="button" className="btn-gris !px-2.5" onClick={() => setDia(sumar(dia, -1))} aria-label="Día anterior"><i className="fa-solid fa-chevron-left" /></button>
        <input type="date" className="campo-texto w-auto" value={dia} max={hoyISO()} onChange={e => e.target.value && setDia(e.target.value)} />
        <button type="button" className="btn-gris !px-2.5" disabled={dia >= hoyISO()} onClick={() => setDia(sumar(dia, 1))} aria-label="Día siguiente"><i className="fa-solid fa-chevron-right" /></button>
        <b className="text-industrial-navy">{['', 'Lunes', 'Martes', 'Miércoles', 'Jueves', 'Viernes', 'Sábado', 'Domingo'][dsem]}</b>
        {guardado ? <Pildora tipo="ok">Guardada</Pildora> : <Pildora tipo="alerta">Sin guardar</Pildora>}
        <ChipsFiltro opciones={[['', `Todos (${tecnicos.length})`], ...gruposPersonal(cat).map(g => [g, g] as [string, string])]} valor={taller} onChange={setTaller} />
        <span className="flex-1" />
        <button type="button" className="btn-gris" onClick={() => setComoTabla(!comoTabla)}><i className={`fa-solid ${comoTabla ? 'fa-people-group' : 'fa-table'}`} />{comoTabla ? 'Ver personitas' : 'Ver como tabla'}</button>
        <button type="button" className="btn-rojo" disabled={ocupado || !filas} onClick={() => void guardar()}><i className="fa-solid fa-floppy-disk" />Guardar asistencia</button>
      </div>
      {feriado && <Aviso tipo="alerta"><b>Feriado: {feriado}.</b> Se trabaja; a quien esté presente se le suma <b>1 día libre</b> para devolvérselo entre semana.</Aviso>}
      {dsem >= 6 && <div className="flex flex-wrap items-center gap-2 text-xs"><span className="text-slate-500">Fin de semana: marque quién vino con el botón de su grupo (o fila por fila):</span>
        {turnos.filter(t => t.dias.includes(dsem)).map(t => <button key={t.id} type="button" className="btn-gris !py-1" onClick={() => marcarTurno(t.id)}>Todos en {nombreTurno(t)}</button>)}</div>}
      <div className="flex flex-wrap gap-2">{ESTADOS_ASIST.filter(e => resumen[e.k]).map(e => <Pildora key={e.k} tipo={e.tono}>{e.n}: {resumen[e.k]}</Pildora>)}</div>
      {!filas ? <Cargando /> : !comoTabla ? (
        <div className="tarjeta p-3">
          <RejillaPersonas vacio={vis.length ? undefined : 'Nadie en este grupo.'}>{vis.map(t => { const r = filas[t.id]; const e = ESTADOS_ASIST.find(x => x.k === r.estado)
            return <Personita key={t.id} nombre={t.nombres} codigo={t.codigo} foto={fotos[t.id]} color={colorDe(r)} onClick={() => setEditar(t.id)}
              insignia={esReemplazo(r) ? 'SR' : e?.corto} detalle={esReemplazo(r) ? 'Supervisor de reemplazo' : r.estado === 'presente' && horas(r) ? `${hm(horas(r))} h` : e?.n || r.estado} /> })}</RejillaPersonas>
        </div>
      ) : (
        <div className="tarjeta overflow-x-auto">
          <table className="w-full text-xs">
            <thead className="bg-slate-50 text-[10px] uppercase text-slate-500"><tr><th className="p-2 text-left">Persona</th><th className="p-2 text-left">Estado</th><th className="p-2 text-left">Turno</th><th className="p-2">Entrada</th><th className="p-2">Salida</th><th className="p-2">Descuento (h)</th><th className="p-2 text-right">Horas</th><th className="p-2 text-left">Comentario</th></tr></thead>
            <tbody className="divide-y divide-slate-100">
              {vis.map(t => { const r = filas[t.id]; return (
                <tr key={t.id} data-tec={t.codigo} className={r.estado === 'falta' ? 'bg-red-50/60' : r.estado === 'no_programado' ? 'opacity-60' : ''}>
                  <td className="p-2 whitespace-nowrap"><Pildora tipo="marino">{t.codigo}</Pildora> {t.nombres} <span className="text-slate-400">· {grupoPersona(cat, t)}</span></td>
                  <td className="p-2"><div className="flex flex-nowrap gap-1">{ESTADOS_ASIST.map(e => (
                    <button key={e.k} type="button" title={e.n} onClick={() => poner(t.id, 'estado', e.k)}
                      className={'px-2 py-1 rounded-md text-[10px] font-bold border ' + (r.estado === e.k ? 'bg-industrial-navy text-white border-industrial-navy' : 'bg-white border-slate-200 text-slate-600')}>{e.corto}</button>))}
                    <button type="button" title="Supervisor de reemplazo" data-reemplazo={t.codigo} onClick={() => setFilas(f => ({ ...f!, [t.id]: { ...f![t.id], supervisor_reemplazo: !f![t.id].supervisor_reemplazo } }))}
                      className={'px-2 py-1 rounded-md text-[10px] font-bold border ' + (r.supervisor_reemplazo ? 'bg-violet-600 text-white border-violet-700' : 'bg-white border-slate-200 text-slate-600')}>SR</button></div></td>
                  <td className="p-2"><select className="border border-slate-200 rounded-md px-1 py-1" value={r.turno_id} onChange={e => poner(t.id, 'turno_id', e.target.value)}><option value="">—</option>{turnos.map(x => <option key={x.id} value={x.id}>{nombreTurno(x)}</option>)}</select>{r.turno_id && <span className="ml-1"><MarcaJornada j={jornadaTurno(turnos.find(x => x.id === r.turno_id))} texto={false} /></span>}</td>
                  <td className="p-2"><input type="time" className="border border-slate-200 rounded-md px-1 py-1" value={r.hora_entrada} onChange={e => poner(t.id, 'hora_entrada', e.target.value)} /></td>
                  <td className="p-2"><input type="time" className="border border-slate-200 rounded-md px-1 py-1" value={r.hora_salida} onChange={e => poner(t.id, 'hora_salida', e.target.value)} /></td>
                  <td className="p-2"><input className="border border-slate-200 rounded-md px-1 py-1 w-16 text-right" inputMode="decimal" value={r.horas_descuento} onChange={e => poner(t.id, 'horas_descuento', e.target.value)} /></td>
                  <td className="p-2 text-right font-bold">{hm(horas(r))}</td>
                  <td className="p-2"><input className="border border-slate-200 rounded-md px-1.5 py-1 w-44" value={r.comentario} onChange={e => poner(t.id, 'comentario', e.target.value)} /></td>
                </tr>) })}
            </tbody>
          </table>
        </div>
      )}
      {editar && filas?.[editar] && (() => { const t = tecnicos.find(x => x.id === editar)!; const r = filas[editar]; return (
        <Modal titulo={`${t.codigo} · ${t.nombres}`} icono="fa-user-clock" ancho="max-w-lg" onCerrar={() => setEditar(null)}
          pie={<button type="button" className="btn-rojo" onClick={() => setEditar(null)}>Listo</button>}>
          <div className="space-y-3" data-editar-asistencia={t.codigo}>
            <div className="flex items-center gap-3"><Cara foto={fotos[t.id]} color={colorDe(r)} tam={56} /><div className="text-xs text-slate-500">{grupoPersona(cat, t)}<br />Toque el estado; se guarda con «Guardar asistencia».</div></div>
            <div className="grid grid-cols-2 gap-1.5">{ESTADOS_ASIST.map(e => (
              <button key={e.k} type="button" title={e.n} onClick={() => poner(t.id, 'estado', e.k)}
                className={'px-2 py-2 rounded-lg text-xs font-bold border ' + (r.estado === e.k ? 'bg-industrial-navy text-white border-industrial-navy' : 'bg-white border-slate-200 text-slate-600')}>{e.n}</button>))}</div>
            <label className={'flex items-start gap-2 rounded-lg border p-2 text-xs cursor-pointer ' + (r.supervisor_reemplazo ? 'border-violet-400 bg-violet-50' : 'border-slate-200')}>
              <input type="checkbox" className="mt-0.5" data-check-reemplazo checked={!!r.supervisor_reemplazo} onChange={e => setFilas(f => ({ ...f!, [t.id]: { ...f![t.id], supervisor_reemplazo: e.target.checked } }))} />
              <span><b className="text-violet-800">Supervisor de reemplazo</b> — hoy cubrió al supervisor de taller. Ese día cuenta al <b>100 %</b> en su productividad (no hace trabajos de mecánica),
                siempre que un supervisor titular esté libre.{r.supervisor_reemplazo && !titularLibre && <span className="block text-amber-700 font-bold mt-1">Ojo: hoy ningún supervisor titular está libre en la asistencia, así que no contará al 100 %. Marque al supervisor como libre, o márquelos en Maestros → Técnicos (Supervisor de taller titular).</span>}</span>
            </label>
            <div className="grid grid-cols-2 gap-2">
              <Campo etiqueta="Turno"><select className="campo-texto" value={r.turno_id} onChange={e => poner(t.id, 'turno_id', e.target.value)}><option value="">—</option>{turnos.map(x => <option key={x.id} value={x.id}>{nombreTurno(x)}</option>)}</select></Campo>
              <Campo etiqueta="Descuento (h)"><input className="campo-texto" inputMode="decimal" value={r.horas_descuento} onChange={e => poner(t.id, 'horas_descuento', e.target.value)} /></Campo>
              <Campo etiqueta="Entrada"><input type="time" className="campo-texto" value={r.hora_entrada} onChange={e => poner(t.id, 'hora_entrada', e.target.value)} /></Campo>
              <Campo etiqueta="Salida"><input type="time" className="campo-texto" value={r.hora_salida} onChange={e => poner(t.id, 'hora_salida', e.target.value)} /></Campo>
            </div>
            <Campo etiqueta="Comentario"><input className="campo-texto" value={r.comentario} onChange={e => poner(t.id, 'comentario', e.target.value)} /></Campo>
            <p className="text-xs font-bold text-industrial-navy">Horas del día: {hm(horas(r))}</p>
          </div>
        </Modal>) })()}
      <p className="text-[11px] text-slate-500">Estados: {ESTADOS_ASIST.map(e => `${e.corto} = ${e.n}`).join(' · ')} · SR = Supervisor de reemplazo (violeta si un supervisor titular está libre: ese día cuenta al 100 %). Las horas salen del turno, o de la entrada y salida si se escriben, menos el descuento (atraso o permiso por horas).</p>
    </div>
  )
}

// ======================================================================= Solicitudes de vacaciones, días libres, permisos y licencias
function Solicitudes({ cat, onCambio }: { cat: Catalogos; onCambio: () => void }) {
  const toast = useToast()
  const [lista, setLista] = useState<Ausencia[] | null>(null)
  const [ver, setVer] = useState('solicitado')
  const [nueva, setNueva] = useState(false)
  const [resolver, setResolver] = useState<Ausencia | null>(null)
  const cargar = async () => { setLista(await leerAusencias(ver ? { estado: ver } : undefined)); onCambio() }
  useEffect(() => { void cargar() // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [ver])
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center gap-2">
        <ChipsFiltro opciones={[['solicitado', 'Pendientes'], ['aprobado', 'Aprobadas'], ['rechazado', 'Rechazadas'], ['', 'Todas']]} valor={ver} onChange={setVer} />
        <span className="flex-1" />
        <button type="button" className="btn-rojo" onClick={() => setNueva(true)}><i className="fa-solid fa-plus" />Registrar (ya aprobada)</button>
      </div>
      {!lista ? <Cargando /> : <ListaAusencias lista={lista} gestion onResolver={setResolver} onAnulada={async () => { toast('Anulada'); await cargar() }} />}
      {nueva && <ModalAusencia cat={cat} gestion onCerrar={() => setNueva(false)} onGuardado={async () => { toast('Registrada y aprobada'); await cargar() }} />}
      {resolver && <ModalResolver a={resolver} onCerrar={() => setResolver(null)} onGuardado={async ok2 => { toast(ok2 ? 'Solicitud aprobada' : 'Solicitud rechazada'); await cargar() }} />}
    </div>
  )
}

export function ListaAusencias({ lista, gestion, onResolver, onAnulada }: { lista: Ausencia[]; gestion?: boolean; onResolver?: (a: Ausencia) => void; onAnulada: () => Promise<void> }) {
  if (!lista.length) return <p className="text-xs text-slate-400 font-semibold">No hay registros.</p>
  return (
    <div className="space-y-2">
      {lista.map(a => { const [tono, n] = ESTADOS_AUSENCIA[a.estado] || ['alerta', a.estado]; return (
        <div key={a.id} data-ausencia={a.id} className="tarjeta p-3 flex flex-wrap items-center gap-2 text-xs">
          {gestion && a.tecnicos && <><Pildora tipo="marino">{a.tecnicos.codigo}</Pildora><b>{a.tecnicos.nombres}</b></>}
          <b className="text-industrial-navy">{nombreAusencia(a.tipo)}</b>
          <span>{fecha(a.desde)}{a.hasta !== a.desde && <> al {fecha(a.hasta)}</>} · <b>{fN(a.dias)} {Number(a.dias) === 1 ? 'día' : 'días'}</b></span>
          <Pildora tipo={tono}>{n}</Pildora>
          {a.origen === 'supervisor' && <span className="text-slate-400">registrada por el supervisor</span>}
          {a.motivo && <span className="text-slate-500">· {a.motivo}</span>}
          {a.comentario_resolucion && <span className="text-slate-500">· {a.comentario_resolucion}</span>}
          <span className="flex-1" />
          {gestion && a.estado === 'solicitado' && onResolver && <button type="button" className="btn-marino !py-1" onClick={() => onResolver(a)}>Aprobar / rechazar</button>}
          {(gestion || a.estado === 'solicitado') && <BotonAnular texto={gestion ? 'Anular' : 'Retirar'} onAnular={async m => { await rpc('anular_ausencia', { p_id: a.id, p_motivo: m }); await onAnulada() }} />}
        </div>) })}
    </div>
  )
}

function ModalResolver({ a, onCerrar, onGuardado }: { a: Ausencia; onCerrar: () => void; onGuardado: (aprobada: boolean) => Promise<void> }) {
  const msg = useMensaje()
  const [com, setCom] = useState('')
  const ir = async (ap: boolean) => { try { await rpc('resolver_ausencia', { p_id: a.id, p_aprobar: ap, p_comentario: com }); await onGuardado(ap); onCerrar() } catch (e) { msg.mal((e as Error).message) } }
  return (
    <Modal titulo={`${nombreAusencia(a.tipo)} · ${a.tecnicos?.codigo || ''} ${a.tecnicos?.nombres || ''}`} icono="fa-plane-departure" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-peligro" onClick={() => void ir(false)}>Rechazar</button><button type="button" className="btn-verde" onClick={() => void ir(true)}>Aprobar</button></>}>
      <p>{fecha(a.desde)}{a.hasta !== a.desde && <> al {fecha(a.hasta)}</>} · <b>{fN(a.dias)} días</b>{a.motivo && <> · {a.motivo}</>}</p>
      <p className="text-slate-500">Solicitada el {fechaHora(a.creado_en)}. Revise el calendario: si ese día ya faltan muchos técnicos del mismo taller, aparece la alerta.</p>
      <Campo etiqueta="Comentario (obligatorio si rechaza)"><input className="campo-texto" value={com} onChange={e => setCom(e.target.value)} /></Campo>
      {msg.vista}
    </Modal>
  )
}

export function ModalAusencia({ cat, gestion, onCerrar, onGuardado }: { cat?: Catalogos; gestion?: boolean; onCerrar: () => void; onGuardado: () => Promise<void> }) {
  const msg = useMensaje()
  const [v, setV] = useState({ tecnico_id: '', tipo: 'vacaciones', desde: sumar(hoyISO(), 1), hasta: sumar(hoyISO(), 1), motivo: '' })
  const dias = v.desde && v.hasta && v.hasta >= v.desde ? Math.round((new Date(v.hasta).getTime() - new Date(v.desde).getTime()) / 864e5) + 1 : 0
  async function guardar() {
    try { await rpc('registrar_ausencia', { p: { ...v, tecnico_id: gestion ? v.tecnico_id : null } }); await onGuardado(); onCerrar() } catch (e) { msg.mal((e as Error).message) }
  }
  return (
    <Modal titulo={gestion ? 'Registrar ausencia (ya aprobada)' : 'Solicitar vacaciones / día libre'} icono="fa-plane-departure" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" onClick={() => void guardar()}>{gestion ? 'Registrar' : 'Enviar solicitud'}</button></>}>
      {gestion && cat && <Campo etiqueta="Persona"><SelectorPersona cat={cat} valor={v.tecnico_id} onChange={id => setV({ ...v, tecnico_id: id })} /></Campo>}
      <Campo etiqueta="Tipo"><select className="campo-texto" value={v.tipo} onChange={e => setV({ ...v, tipo: e.target.value })}>{TIPOS_AUSENCIA.map(t => <option key={t.k} value={t.k}>{t.n}</option>)}</select></Campo>
      <div className="grid grid-cols-2 gap-3">
        <Campo etiqueta="Desde"><input type="date" className="campo-texto" value={v.desde} onChange={e => setV({ ...v, desde: e.target.value, hasta: v.hasta < e.target.value ? e.target.value : v.hasta })} /></Campo>
        <Campo etiqueta="Hasta"><input type="date" className="campo-texto" value={v.hasta} onChange={e => setV({ ...v, hasta: e.target.value })} /></Campo>
      </div>
      <p className="text-xs text-slate-600"><b>{dias}</b> {dias === 1 ? 'día' : 'días'} calendario{v.tipo === 'vacaciones' ? ' (se descuentan del saldo de vacaciones)' : v.tipo === 'dia_libre' ? ' (se descuentan de los días libres a favor)' : ''}.</p>
      <Campo etiqueta="Motivo"><textarea className="campo-texto" rows={2} value={v.motivo} onChange={e => setV({ ...v, motivo: e.target.value })} /></Campo>
      {msg.vista}
    </Modal>
  )
}

// ======================================================================= Novedades
function Novedades({ cat }: { cat: Catalogos }) {
  const toast = useToast(); const msg = useMensaje()
  const [desde, setDesde] = useState(sumar(hoyISO(), -30))
  const [lista, setLista] = useState<R[] | null>(null)
  const [tipos, setTipos] = useState<string[]>([])
  const [v, setV] = useState({ fecha: hoyISO(), tecnico_id: '', tipo: '', horas: '', comentario: '' })
  const cargar = async () => {
    const [n, im, t] = await Promise.all([
      supabase.from('novedades_personal').select('*, tecnicos(codigo, nombres)').eq('anulado', false).gte('fecha', desde).order('fecha', { ascending: false }).then(r => ok(r) as R[]),
      supabase.from('ot_imprevistos').select('*, tecnicos(codigo, nombres)').eq('anulado', false).eq('estado', 'aprobado').gte('creado_en', desde).order('creado_en', { ascending: false }).then(r => (r.data || []) as R[]),
      supabase.from('listas_valores').select('valor').eq('lista', 'tipo_novedad_personal').eq('activo', true).order('orden').then(r => (r.data || []).map((x: R) => x.valor))
    ])
    setTipos(t)
    setLista([...n.map(x => ({ ...x, clase: 'novedad' })), ...im.map(x => ({ id: x.id, fecha: x.creado_en.slice(0, 10), tecnicos: x.tecnicos, tipo: 'Imprevisto en OT: ' + x.motivo, horas: x.minutos / 60, comentario: x.detalle, clase: 'imprevisto' }))]
      .sort((a, b) => b.fecha.localeCompare(a.fecha)))
  }
  useEffect(() => { void cargar() // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [desde])
  async function agregar() {
    msg.limpiar()
    if (!v.tecnico_id || !v.tipo) { msg.mal('Elija el técnico y el tipo de novedad.'); return }
    try { ok(await supabase.from('novedades_personal').insert({ ...v, horas: pNum(v.horas), comentario: v.comentario || null })); toast('Novedad registrada'); setV({ ...v, horas: '', comentario: '' }); await cargar() }
    catch (e) { msg.mal(mensajeError(e)) }
  }
  return (
    <div className="space-y-4">
      <div className="tarjeta p-4 grid grid-cols-2 md:grid-cols-6 gap-3 items-end">
        <Campo etiqueta="Fecha"><input type="date" className="campo-texto" value={v.fecha} onChange={e => setV({ ...v, fecha: e.target.value })} /></Campo>
        <Campo etiqueta="Persona"><SelectorPersona cat={cat} valor={v.tecnico_id} onChange={id => setV({ ...v, tecnico_id: id })} /></Campo>
        <Campo etiqueta="Tipo"><select className="campo-texto" value={v.tipo} onChange={e => setV({ ...v, tipo: e.target.value })}><option value="" />{tipos.map(t => <option key={t}>{t}</option>)}</select></Campo>
        <Campo etiqueta="Horas afectadas"><input className="campo-texto" inputMode="decimal" value={v.horas} onChange={e => setV({ ...v, horas: e.target.value })} /></Campo>
        <Campo etiqueta="Comentario"><input className="campo-texto" value={v.comentario} onChange={e => setV({ ...v, comentario: e.target.value })} /></Campo>
        <button type="button" className="btn-rojo" onClick={() => void agregar()}><i className="fa-solid fa-plus" />Registrar</button>
      </div>
      {msg.vista}
      <div className="flex items-center gap-2 text-xs"><span className="text-slate-500">Desde</span><input type="date" className="campo-texto w-auto" value={desde} onChange={e => setDesde(e.target.value)} />
        <span className="text-slate-400">Los tipos se editan en Maestros → Listas. Los imprevistos aprobados en las OT aparecen aquí solo para consulta.</span></div>
      {!lista ? <Cargando /> : (
        <div className="tarjeta overflow-x-auto"><table className="w-full text-xs">
          <thead className="bg-slate-50 text-[10px] uppercase text-slate-500"><tr><th className="p-2 text-left">Fecha</th><th className="p-2 text-left">Técnico</th><th className="p-2 text-left">Tipo</th><th className="p-2 text-right">Horas</th><th className="p-2 text-left">Comentario</th><th /></tr></thead>
          <tbody className="divide-y divide-slate-100">{lista.map(n => (
            <tr key={n.clase + n.id}><td className="p-2">{fecha(n.fecha)}</td><td className="p-2">{n.tecnicos?.codigo} {n.tecnicos?.nombres}</td>
              <td className="p-2">{n.clase === 'imprevisto' ? <Pildora tipo="info">{n.tipo}</Pildora> : n.tipo}</td><td className="p-2 text-right">{hm(n.horas)}</td><td className="p-2">{n.comentario}</td>
              <td className="p-2 text-right">{n.clase === 'novedad' && <BotonAnular onAnular={async m => { ok(await supabase.from('novedades_personal').update({ anulado: true, anulado_motivo: m }).eq('id', n.id)); await cargar() }} />}</td></tr>
          ))}{!lista.length && <tr><td colSpan={6} className="p-4 text-center text-slate-400">Sin novedades en el período.</td></tr>}</tbody>
        </table></div>
      )}
    </div>
  )
}

// ======================================================================= Saldos
function Saldos() {
  const [lista, setLista] = useState<Saldo[] | null>(null)
  const [comoTabla, setComoTabla] = useState(false)
  useEffect(() => { leerSaldos().then(setLista).catch(() => setLista([])) }, [])
  const { fotos } = useFotosPerfil((lista || []).map(s => s.tecnico_id))
  if (!lista) return <Cargando />
  return (
    <div className="space-y-3">
      <p className="text-xs text-slate-500">Vacaciones: saldo de arranque (Maestros → Técnicos) + 15 días calendario por año − vacaciones aprobadas. Días libres: feriados trabajados (más el saldo de arranque) − días libres aprobados.</p>
      <div className="flex flex-wrap items-center gap-3">
        <Leyenda items={[['verde', 'Con saldo'], ['rojo', 'Saldo en contra (tomó más de lo ganado)'], ['gris', 'Falta el saldo de arranque']]} />
        <span className="flex-1" />
        <button type="button" className="btn-gris !py-1 text-xs" onClick={() => setComoTabla(!comoTabla)}><i className={`fa-solid ${comoTabla ? 'fa-people-group' : 'fa-table'}`} />{comoTabla ? 'Ver personitas' : 'Ver como tabla'}</button>
      </div>
      {!comoTabla ? <div className="tarjeta p-3"><RejillaPersonas>{lista.map(s => { const sv = Number(s.vacaciones_ganadas) - Number(s.vacaciones_tomadas), sl = Number(s.libres_ganados) - Number(s.libres_tomados)
        return <Personita key={s.tecnico_id} nombre={s.nombres} codigo={s.codigo} foto={fotos[s.tecnico_id]} color={sv < 0 || sl < 0 ? 'rojo' : !s.saldo_vacaciones_fecha ? 'gris' : 'verde'}
          insignia={`${fN(sv, 1)} vac.`} detalle={`${fN(sl, 1)} días libres${Number(s.vacaciones_pendientes) ? ` · ${fN(s.vacaciones_pendientes, 1)} por aprobar` : ''}`} /> })}</RejillaPersonas></div> : (
      <div className="tarjeta overflow-x-auto"><table className="w-full text-xs">
        <thead className="bg-slate-50 text-[10px] uppercase text-slate-500"><tr><th className="p-2 text-left">Técnico</th><th className="p-2 text-left">Taller</th><th className="p-2 text-right">Vacaciones ganadas</th><th className="p-2 text-right">Tomadas</th><th className="p-2 text-right">Saldo vacaciones</th><th className="p-2 text-right">Pendientes de aprobar</th><th className="p-2 text-right">Días libres a favor</th><th className="p-2 text-right">Libres tomados</th><th className="p-2 text-right">Saldo libres</th></tr></thead>
        <tbody className="divide-y divide-slate-100">{lista.map(s => { const sv = Number(s.vacaciones_ganadas) - Number(s.vacaciones_tomadas), sl = Number(s.libres_ganados) - Number(s.libres_tomados); return (
          <tr key={s.tecnico_id}><td className="p-2"><Pildora tipo="marino">{s.codigo}</Pildora> {s.nombres}{!s.saldo_vacaciones_fecha && <span className="text-[10px] text-amber-700 ml-1">· falta el saldo de arranque</span>}</td>
            <td className="p-2">{nombreTaller(s.especialidad)}</td><td className="p-2 text-right">{fN(s.vacaciones_ganadas, 1)}</td><td className="p-2 text-right">{fN(s.vacaciones_tomadas, 1)}</td>
            <td className={'p-2 text-right font-black ' + (sv < 0 ? 'text-industrial-red' : 'text-industrial-navy')}>{fN(sv, 1)}</td><td className="p-2 text-right">{fN(s.vacaciones_pendientes, 1)}</td>
            <td className="p-2 text-right">{fN(s.libres_ganados, 1)}</td><td className="p-2 text-right">{fN(s.libres_tomados, 1)}</td><td className={'p-2 text-right font-black ' + (sl < 0 ? 'text-industrial-red' : '')}>{fN(sl, 1)}</td></tr>) })}</tbody>
      </table></div>
      )}
    </div>
  )
}

// ======================================================================= Horas y utilización
function Utilizacion({ cat }: { cat: Catalogos }) {
  const hoy = hoyISO()
  const corte = Number(cat.config.periodo_produccion_dia_corte || 24)
  const [modo, setModo] = useState('periodo')
  const [ref, setRef] = useState(hoy)
  const [filas, setFilas] = useState<R[] | null>(null)
  const [comoTabla, setComoTabla] = useState(false)
  const { fotos } = useFotosPerfil((filas || []).map(f => f.tecnico_id))
  const [desde, hasta] = modo === 'dia' ? [ref, ref] : modo === 'semana' ? [inicioSemana(ref), sumar(inicioSemana(ref), 6)] : periodoProduccion(ref, corte)
  useEffect(() => { setFilas(null); rpc('utilizacion_personal', { p_desde: desde, p_hasta: hasta }).then(r => setFilas(r as R[])).catch(() => setFilas([])) }, [desde, hasta])
  const tot = (t?: string) => { const l = (filas || []).filter(f => !t || f.especialidad === t); const hp = l.reduce((a, f) => a + Number(f.horas_presentes), 0), he = l.reduce((a, f) => a + Number(f.horas_estandar), 0); return { hp, he, u: hp ? he / hp * 100 : null } }
  const T = tot(), M = tot('mecanica'), S = tot('soldadura')
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center gap-2">
        <ChipsFiltro opciones={[['dia', 'Diario'], ['semana', 'Semanal'], ['periodo', `Período ${corte} a ${corte - 1}`]]} valor={modo} onChange={setModo} />
        <input type="date" className="campo-texto w-auto" value={ref} onChange={e => e.target.value && setRef(e.target.value)} />
        <span className="text-xs text-slate-500">{fecha(desde)} al {fecha(hasta)}</span>
      </div>
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-2">
        <Tarjeta k="Utilización del taller" v={T.u == null ? '—' : fN(T.u, 1) + '%'} s={`${hm(T.he)} h estándar ÷ ${hm(T.hp)} h presentes`} tono="azul" />
        <Tarjeta k="Mecánica" v={M.u == null ? '—' : fN(M.u, 1) + '%'} s={`${fN(M.he, 1)} ÷ ${hm(M.hp)} h`} />
        <Tarjeta k="Soldadura" v={S.u == null ? '—' : fN(S.u, 1) + '%'} s={`${fN(S.he, 1)} ÷ ${hm(S.hp)} h`} />
        <Tarjeta k="Horas presentes" v={hm(T.hp)} s="según la asistencia" />
      </div>
      <div className="flex flex-wrap items-center gap-3">
        <Leyenda items={[['verde', `Está bien (desde ${cat.config.semaforo_utilizacion_verde || 85} %)`], ['amarillo', 'Debe mejorar'], ['rojo', `Está mal (menos de ${cat.config.semaforo_utilizacion_amarillo || 70} %)`], ['gris', 'Sin asistencia']]} />
        <span className="flex-1" />
        <button type="button" className="btn-gris !py-1 text-xs" onClick={() => setComoTabla(!comoTabla)}><i className={`fa-solid ${comoTabla ? 'fa-people-group' : 'fa-table'}`} />{comoTabla ? 'Ver personitas' : 'Ver como tabla'}</button>
      </div>
      {!filas ? <Cargando /> : !comoTabla ? <div className="tarjeta p-3"><RejillaPersonas vacio={filas.length ? undefined : 'Sin técnicos.'}>{filas.map(f => (
        <Personita key={f.tecnico_id} nombre={f.nombres} codigo={f.codigo} foto={fotos[f.tecnico_id]} color={colorSemaforo(f.utilizacion, cat.config)}
          insignia={f.utilizacion == null ? '—' : fN(f.utilizacion, 0) + ' %'} detalle={`${hm(f.horas_estandar)} de ${hm(f.horas_presentes)} h${Number(f.faltas) ? ` · ${f.faltas} F` : ''}${Number(f.atrasos) ? ` · ${f.atrasos} A` : ''}`} />))}</RejillaPersonas></div> : (
        <div className="tarjeta overflow-x-auto"><table className="w-full text-xs">
          <thead className="bg-slate-50 text-[10px] uppercase text-slate-500"><tr><th className="p-2 text-left">Técnico</th><th className="p-2 text-left">Taller</th><th className="p-2 text-right">Días presente</th><th className="p-2 text-right">Faltas</th><th className="p-2 text-right">Atrasos</th><th className="p-2 text-right">Horas presentes</th><th className="p-2 text-right">Horas estándar</th><th className="p-2 text-right">Imprevistos aprobados</th><th className="p-2 text-right">Utilización</th></tr></thead>
          <tbody className="divide-y divide-slate-100">{filas.map(f => (
            <tr key={f.tecnico_id}><td className="p-2"><Pildora tipo="marino">{f.codigo}</Pildora> {f.nombres}</td><td className="p-2">{nombreTaller(f.especialidad)}</td>
              <td className="p-2 text-right">{f.dias_presente}</td><td className={'p-2 text-right ' + (f.faltas ? 'text-industrial-red font-bold' : '')}>{f.faltas}</td><td className="p-2 text-right">{f.atrasos}</td>
              <td className="p-2 text-right">{hm(f.horas_presentes)}</td><td className="p-2 text-right">{hm(f.horas_estandar)}</td><td className="p-2 text-right">{hm(Number(f.imprevistos_min) / 60)} h</td>
              <td className="p-2 text-right font-black">{f.utilizacion == null ? '—' : fN(f.utilizacion, 1) + '%'}</td></tr>
          ))}</tbody>
        </table></div>
      )}
      <p className="text-[11px] text-slate-500">Utilización = horas estándar de los trabajos terminados (la parte de cada técnico) ÷ horas presentes de la asistencia. Sin asistencia registrada, las horas presentes son 0.</p>
    </div>
  )
}
