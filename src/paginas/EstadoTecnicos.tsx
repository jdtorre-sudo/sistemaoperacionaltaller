/* eslint-disable @typescript-eslint/no-explicit-any */
// Estado de los técnicos (102): cada técnico es una personita con su foto, pintada según lo que hace hoy.
// Naranja = trabajando (tiene un trabajo en proceso) · Azul = asignado (tiene trabajos por empezar)
// Verde = disponible · Gris = ausente (falta, permiso, vacaciones, día libre, licencia o no le toca).
// Al tocar una personita se ve la OT y la unidad en la que trabaja.
import { useEffect, useMemo, useState } from 'react'
import { Link } from 'react-router-dom'
import { supabase, ok, mensajeError } from '../lib/supabase'
import { useSesion } from '../lib/sesion'
import { hm, nombreEstado, nombreTaller, fecha } from '../lib/formato'
import { nombreAusencia } from '../lib/personal'
import { Aviso, Cargando, Modal, Pildora, TituloSeccion, useToast } from '../components/ui'
import { BotonFotoPerfil, Cara, Leyenda, Personita, RejillaPersonas, type ColorPersona } from '../components/Personitas'
import Autocompletar from '../components/Autocompletar'

type R = any
export const ESTADOS_TEC: { k: string; n: string; color: ColorPersona; que: string }[] = [
  { k: 'trabajando', n: 'Trabajando', color: 'naranja', que: 'Tiene un trabajo en proceso en una OT.' },
  { k: 'asignado', n: 'Asignado', color: 'azul', que: 'Tiene trabajos asignados que aún no empieza.' },
  { k: 'disponible', n: 'Disponible', color: 'verde', que: 'Vino hoy y no tiene trabajos abiertos: se le puede asignar.' },
  { k: 'ausente', n: 'Ausente', color: 'gris', que: 'Falta, permiso, vacaciones, día libre, licencia o no le toca hoy.' },
]
/** Estado para pintar: el de la base, separando «ocupado» en trabajando o asignado. */
export const estadoTec = (t: R) => t.estado === 'ocupado' ? (Number(t.trabajos_en_proceso) > 0 ? 'trabajando' : 'asignado') : t.estado
const DEF = Object.fromEntries(ESTADOS_TEC.map(e => [e.k, e]))

export default function EstadoTecnicos() {
  const { perfil, tiene } = useSesion()
  const toast = useToast()
  const [lista, setLista] = useState<R[] | null>(null)
  const [filtro, setFiltro] = useState('')
  const [taller, setTaller] = useState(perfil?.rol === 'lider_taller' && perfil?.taller ? perfil.taller : '')
  const [busca, setBusca] = useState('')
  const [abierto, setAbierto] = useState<R | null>(null)
  const [hora, setHora] = useState('')
  const subeFotos = tiene('gestion_personal') || ['maestro', 'gerente', 'supervisor'].includes(perfil?.rol || '')
  const cargar = async () => {
    try { setLista(ok(await supabase.from('v_estado_tecnicos').select('*').order('codigo')) as R[]); setHora(new Date().toLocaleTimeString('es-EC', { hour: '2-digit', minute: '2-digit' })) }
    catch (e) { toast('No se pudo cargar', mensajeError(e), 'alerta'); setLista(l => l || []) }
  }
  useEffect(() => { void cargar(); const t = setInterval(() => void cargar(), 60000); return () => clearInterval(t) // se actualiza solo cada minuto
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [])
  const deTaller = useMemo(() => (lista || []).filter(t => !taller || t.especialidad === taller || t.especialidad === 'ambas'), [lista, taller])
  const vis = deTaller.filter(t => (!filtro || estadoTec(t) === filtro) && (!busca || t.id === busca))
  const cuenta = (k: string) => deTaller.filter(t => estadoTec(t) === k).length
  const talleres = [...new Set((lista || []).map(t => t.especialidad).filter((x: string) => x && x !== 'ambas'))] as string[]
  return (
    <div className="space-y-4" data-estado-tecnicos>
      <TituloSeccion icono="fa-people-group" titulo="Estado de los técnicos" subtitulo={`Hoy, en vivo${hora ? ` · actualizado ${hora}` : ''}. Toque una persona para ver en qué OT y unidad trabaja.`} />
      <div className="flex flex-wrap items-center gap-2">
        <button type="button" onClick={() => setFiltro('')} className={'px-3 py-1.5 rounded-xl border text-xs font-bold ' + (!filtro ? 'bg-industrial-navy text-white border-industrial-navy' : 'bg-white border-slate-200')}>Todos ({deTaller.length})</button>
        {ESTADOS_TEC.map(e => <button key={e.k} type="button" data-filtro-estado={e.k} onClick={() => setFiltro(filtro === e.k ? '' : e.k)} title={e.que}
          className={'px-3 py-1.5 rounded-xl border text-xs font-bold ' + (filtro === e.k ? 'ring-2 ring-industrial-navy ' : '') + 'bg-white'}>
          <span className="inline-block w-2.5 h-2.5 rounded-full mr-1 align-middle" style={{ background: { naranja: '#f97316', azul: '#2563eb', verde: '#16a34a', gris: '#94a3b8' }[e.color as string] }} />{e.n} ({cuenta(e.k)})</button>)}
        <span className="flex-1" />
        {talleres.length > 1 && <select aria-label="Taller" className="campo-texto w-auto !py-1.5 text-xs" value={taller} onChange={e => setTaller(e.target.value)}>
          <option value="">Todos los talleres</option>{talleres.map(t => <option key={t} value={t}>{nombreTaller(t)}</option>)}</select>}
        <div className="w-56"><Autocompletar etiqueta="Buscar técnico" placeholder="Buscar técnico…" valor={busca} onChange={setBusca}
          opciones={deTaller.map(t => ({ id: t.id, texto: `${t.codigo} · ${t.nombres}` }))} /></div>
        <button type="button" className="btn-gris !py-1.5" onClick={() => void cargar()} aria-label="Actualizar"><i className="fa-solid fa-rotate" /></button>
      </div>
      {!lista ? <Cargando /> : (
        <div className="tarjeta p-3">
          <RejillaPersonas vacio={vis.length ? undefined : 'Nadie en este grupo.'}>
            {vis.map(t => { const e = DEF[estadoTec(t)]; const tr = (t.trabajos || []) as R[]; const actual = tr.find(x => x.estado === 'en_proceso') || tr[0]
              return <Personita key={t.id} nombre={t.nombres} codigo={t.codigo} foto={t.foto} color={e.color} onClick={() => setAbierto(t)}
                insignia={Number(t.trabajos_abiertos) ? `${t.trabajos_abiertos} trab.` : undefined}
                detalle={e.k === 'ausente' ? (t.ausencia ? nombreAusencia(t.ausencia) : nombreAusencia(t.asistencia || 'no_programado')) : actual ? `${actual.vehiculo || actual.ot_numero}` : e.n} /> })}
          </RejillaPersonas>
        </div>)}
      <Leyenda items={ESTADOS_TEC.map(e => [e.color, `${e.n}: ${e.que}`])} />
      <p className="text-[11px] text-slate-500">Cuenta los trabajos de OT abiertas que no están terminados (los programados para otro día no cuentan hasta su fecha). Ausente sale de la asistencia del día o de una ausencia aprobada.</p>
      {abierto && <ModalTecnico t={abierto} subeFotos={subeFotos} onCerrar={() => setAbierto(null)} onFoto={() => { void cargar().then(() => setAbierto(null)) }} />}
    </div>
  )
}

function ModalTecnico({ t, subeFotos, onCerrar, onFoto }: { t: R; subeFotos: boolean; onCerrar: () => void; onFoto: () => void }) {
  const e = DEF[estadoTec(t)]
  const trabajos = (t.trabajos || []) as R[]
  const ots = [...new Map(trabajos.map(x => [x.ot_id, x])).values()]
  return (
    <Modal titulo={`${t.codigo} · ${t.nombres}`} icono="fa-user-gear" ancho="max-w-2xl" onCerrar={onCerrar}
      pie={<button className="btn-gris" onClick={onCerrar}>Cerrar</button>}>
      <div className="flex items-center gap-4 mb-3">
        <Cara foto={t.foto} color={e.color} tam={80} />
        <div className="space-y-1">
          <div className="text-sm font-black text-industrial-navy">{e.n}</div>
          <div className="text-xs text-slate-500">{nombreTaller(t.especialidad)}{t.cargo ? ` · ${t.cargo}` : ''}{t.hora_entrada ? ` · entró ${String(t.hora_entrada).slice(0, 5)}` : ''}</div>
          {e.k === 'ausente' && <Pildora tipo="neutro">{t.ausencia ? nombreAusencia(t.ausencia) : nombreAusencia(t.asistencia || 'no_programado')}</Pildora>}
          {subeFotos && <div><BotonFotoPerfil persona={t} onListo={onFoto} /></div>}
        </div>
      </div>
      {!trabajos.length ? <Aviso tipo="info">No tiene trabajos abiertos en ninguna OT.</Aviso> : ots.map(o => (
        <div key={o.ot_id} className="border border-slate-200 rounded-xl p-3 mb-2" data-ot-tecnico={o.ot_numero}>
          <div className="flex flex-wrap items-center gap-2 mb-2">
            <Link to={`/ot/${o.ot_id}`} className="font-black text-industrial-blue hover:underline" onClick={onCerrar}>{o.ot_numero}</Link>
            {o.vehiculo ? <Pildora tipo="marino">Unidad {o.vehiculo}{o.placa ? ` · ${o.placa}` : ''}</Pildora> : <Pildora tipo="neutro">Sin unidad</Pildora>}
            <Pildora tipo="info">{nombreEstado(o.ot_estado)}</Pildora>
            <span className="flex-1" />
            <Link to={`/ot/${o.ot_id}`} className="btn-gris !py-1 text-xs" onClick={onCerrar}><i className="fa-solid fa-arrow-up-right-from-square" />Abrir OT</Link>
          </div>
          {o.motivo && <p className="text-[11px] text-slate-500 mb-1">{o.motivo}</p>}
          <table className="w-full text-xs"><tbody className="divide-y divide-slate-100">
            {trabajos.filter(x => x.ot_id === o.ot_id).map(x => (
              <tr key={x.trabajo_id}><td className="py-1 pr-2 text-slate-400">#{x.linea}</td>
                <td className="py-1">{x.trabajo || '—'}<span className="text-slate-400">{x.sistema ? ` · ${x.sistema}` : ''}</span></td>
                <td className="py-1 text-right whitespace-nowrap">{x.fecha_programada ? fecha(x.fecha_programada) + ' · ' : ''}{hm(Number(x.horas) || 0)} h</td>
                <td className="py-1 pl-2 text-right">{x.estado === 'en_proceso' ? <Pildora tipo="alerta">En proceso</Pildora> : <Pildora tipo="neutro">Por empezar</Pildora>}</td></tr>))}
          </tbody></table>
        </div>))}
    </Modal>
  )
}
