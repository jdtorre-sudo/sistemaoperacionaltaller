/* eslint-disable @typescript-eslint/no-explicit-any */
// Choferes nuevos (103, Recursos humanos): el proceso de contratación de cada chofer, de postulante a asignado.
//  · Proceso: una columna por etapa con las personitas (color de la etapa; insignia = días en la etapa).
//  · Agenda: entrevistas, pruebas de manejo, inducciones, ingresos y fin del período de prueba (atrasado, hoy, semana).
//  · Registro: todos los choferes nuevos en tabla, con descarga a Excel (reemplaza el Excel de RRHH).
//  · Unidades: camiones propios sin chofer, para separar uno a cada nuevo ingreso.
// El paso final «Asignado» lo pone solo el acta de entrega que hace el controlista.
import { useEffect, useMemo, useState } from 'react'
import { useNavigate, useParams, Navigate, Link } from 'react-router-dom'
import { supabase, ok, mensajeError } from '../lib/supabase'
import { useSesion } from '../lib/sesion'
import { fecha, fechaHora } from '../lib/formato'
import { rpc } from '../lib/personal'
import { exportarExcel } from '../lib/tableros'
import { Aviso, BotonAnular, Campo, Cargando, Modal, Pildora, TituloSeccion, useToast } from '../components/ui'
import { Leyenda, Personita, RejillaPersonas, type ColorPersona } from '../components/Personitas'
import { Camion } from '../components/TableroCamiones'
import Autocompletar from '../components/Autocompletar'

type R = any
export const ETAPAS: { k: string; n: string; color: ColorPersona; que: string }[] = [
  { k: 'postulante', n: 'Postulantes', color: 'gris', que: 'Llegó la hoja de vida o el referido: agendar la entrevista.' },
  { k: 'entrevista', n: 'Entrevista', color: 'azul', que: 'Entrevista agendada o hecha: registrar el resultado.' },
  { k: 'prueba_manejo', n: 'Prueba de manejo', color: 'naranja', que: 'Prueba práctica con el camión: registrar el resultado.' },
  { k: 'documentos', n: 'Documentos', color: 'amarillo', que: 'Reuniendo los papeles de la lista (cédula, licencia, récord, médico…).' },
  { k: 'induccion', n: 'Inducción', color: 'amarillo', que: 'Charla de seguridad, rutas, cuidado de la unidad y actas.' },
  { k: 'listo', n: 'Listo para ingresar', color: 'verde', que: 'Todo completo: separar la unidad y esperar el acta de entrega.' },
  { k: 'asignado', n: 'Asignados', color: 'verde', que: 'El controlista le hizo el acta de entrega de su unidad.' },
  { k: 'descartado', n: 'Descartados', color: 'rojo', que: 'No siguió en el proceso (queda el motivo).' }
]
const ETAPA = Object.fromEntries(ETAPAS.map(e => [e.k, e]))
const SIGUIENTE: Record<string, string> = { postulante: 'entrevista', entrevista: 'prueba_manejo', prueba_manejo: 'documentos', documentos: 'induccion', induccion: 'listo' }
const FUENTES = [{ k: 'referido', n: 'Referido' }, { k: 'redes_sociales', n: 'Redes sociales' }, { k: 'bolsa_empleo', n: 'Bolsa de empleo' },
  { k: 'hoja_de_vida', n: 'Hoja de vida entregada' }, { k: 'reingreso', n: 'Reingreso' }, { k: 'otro', n: 'Otro' }]
const PEST = [{ k: 'proceso', n: 'Proceso', i: 'fa-people-arrows' }, { k: 'agenda', n: 'Agenda', i: 'fa-calendar-days' },
  { k: 'registro', n: 'Registro', i: 'fa-table-list' }, { k: 'unidades', n: 'Unidades para nuevos', i: 'fa-truck' }]

const hoyGye = () => new Date(new Date().toLocaleString('en-US', { timeZone: 'America/Guayaquil' })).toISOString().slice(0, 10)
const sumarDias = (f: string, n: number) => { const d = new Date(f + 'T12:00:00'); d.setDate(d.getDate() + n); return d.toISOString().slice(0, 10) }
/** timestamptz → valor de <input type="datetime-local"> en hora de Ecuador */
const aLocal = (t?: string | null) => {
  if (!t) return ''
  const d = new Date(new Date(t).toLocaleString('en-US', { timeZone: 'America/Guayaquil' }))
  const p = (n: number) => String(n).padStart(2, '0')
  return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}T${p(d.getHours())}:${p(d.getMinutes())}`
}
const deLocal = (v: string) => v ? v + ':00-05:00' : ''
const diaDe = (t?: string | null) => t ? (t.length === 10 ? t : aLocal(t).slice(0, 10)) : ''

export default function ChoferesNuevos() {
  const { pestana } = useParams()
  const nav = useNavigate()
  const toast = useToast()
  const { tiene } = useSesion()
  const [l, setL] = useState<R[] | null>(null)
  const [docs, setDocs] = useState<string[]>([])
  const [abierto, setAbierto] = useState<R | null>(null)
  const [vuelta, setVuelta] = useState(0)
  const recargar = () => setVuelta(v => v + 1)
  useEffect(() => {
    supabase.from('listas_valores').select('valor').eq('lista', 'documento_chofer_nuevo').eq('activo', true).order('orden')
      .then(r => setDocs(((r.data || []) as R[]).map(x => x.valor)))
  }, [])
  useEffect(() => {
    supabase.from('v_choferes_nuevos').select('*').eq('anulado', false).order('creado_en', { ascending: false })
      .then(r => setL(ok(r) as R[]), e => { toast('No se pudo cargar', mensajeError(e), 'alerta'); setL([]) })
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [vuelta])
  if (!tiene('rrhh')) return <Aviso tipo="alerta">Los choferes nuevos los maneja Recursos humanos.</Aviso>
  const actual = PEST.find(p => p.k === (pestana || 'proceso'))
  if (!actual) return <Navigate to="/rrhh" replace />
  const abrir = (c: R | 'nuevo') => setAbierto(c === 'nuevo' ? { etapa: 'postulante', documentos: {} } : c)
  return (
    <section className="space-y-5" data-choferes-nuevos>
      <TituloSeccion icono="fa-id-card-clip" titulo="Choferes nuevos" subtitulo="Proceso de contratación: entrevista, prueba de manejo, documentos e inducción. Separe la unidad y el controlista hace el acta de entrega.">
        <div className="flex flex-wrap gap-2">
          <button type="button" className="btn-marino" data-nuevo-chofer onClick={() => abrir('nuevo')}><i className="fa-solid fa-user-plus" />Nuevo chofer</button>
          <Link to="/actas" className="btn-gris"><i className="fa-solid fa-file-signature" />Ver actas</Link>
        </div>
      </TituloSeccion>
      <div className="bg-slate-100 p-1.5 rounded-2xl border border-slate-200 flex flex-nowrap sm:flex-wrap gap-1 overflow-x-auto custom-scrollbar">
        {PEST.map(p => <button key={p.k} data-pestana-rrhh={p.k} onClick={() => nav(p.k === 'proceso' ? '/rrhh' : `/rrhh/${p.k}`)}
          className={'py-2 px-3 rounded-xl text-xs font-bold flex items-center gap-1.5 whitespace-nowrap shrink-0 ' + (p.k === actual.k ? 'bg-industrial-navy text-white shadow-md' : 'text-slate-600 hover:bg-white')}>
          <i className={`fa-solid ${p.i}`} />{p.n}</button>)}
      </div>
      {!l ? <Cargando /> : <div key={actual.k}>
        {actual.k === 'proceso' && <Proceso l={l} abrir={abrir} />}
        {actual.k === 'agenda' && <Agenda l={l} abrir={abrir} />}
        {actual.k === 'registro' && <Registro l={l} abrir={abrir} />}
        {actual.k === 'unidades' && <Unidades l={l} abrir={abrir} vuelta={vuelta} />}
      </div>}
      {abierto && <Ficha key={`${abierto.id || 'nuevo'}-${abierto.etapa}-${abierto.actualizado_en || ''}`} c={abierto} docs={docs} onCerrar={() => setAbierto(null)} onCambio={(id?: string) => {
        recargar()
        if (id) supabase.from('v_choferes_nuevos').select('*').eq('id', id).single().then(r => r.data && setAbierto(r.data))
        else setAbierto(null)
      }} />}
    </section>
  )
}

function Proceso({ l, abrir }: { l: R[]; abrir: (c: R) => void }) {
  const [buscar, setBuscar] = useState('')
  const [verCerrados, setVerCerrados] = useState(false)
  const opciones = useMemo(() => l.map(c => ({ id: c.id, texto: c.nombre_completo, sub: `${c.cedula} · ${ETAPA[c.etapa]?.n}` })), [l])
  const etapas = ETAPAS.filter(e => verCerrados || !['asignado', 'descartado'].includes(e.k))
  const vis = buscar ? l.filter(c => c.id === buscar) : l
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-end gap-3">
        <div className="w-72"><Autocompletar etiqueta="Buscar chofer nuevo" opciones={opciones} valor={buscar} onChange={setBuscar} placeholder="Cédula o nombre…" vacio="Todos" /></div>
        <label className="flex items-center gap-2 text-xs font-bold text-slate-600"><input type="checkbox" checked={verCerrados} onChange={e => setVerCerrados(e.target.checked)} data-ver-cerrados />Ver asignados y descartados</label>
      </div>
      <Leyenda items={[['gris', 'Postulante'], ['azul', 'Entrevista'], ['naranja', 'Prueba de manejo'], ['amarillo', 'Documentos / inducción'], ['verde', 'Listo / asignado'], ['rojo', 'Descartado']]} />
      <p className="text-[11px] text-slate-500">El número debajo de cada personita son los días que lleva en esa etapa. Toque una personita para ver y avanzar su proceso.</p>
      <div className="space-y-4">
        {etapas.map(e => {
          const g = vis.filter(c => c.etapa === e.k)
          return (
            <div key={e.k} className="tarjeta p-3" data-etapa={e.k}>
              <div className="flex items-center justify-between mb-2">
                <div className="text-sm font-black text-slate-800">{e.n} <span className="text-slate-400">({g.length})</span></div>
                <div className="text-[11px] text-slate-500 hidden sm:block">{e.que}</div>
              </div>
              {g.length ? <RejillaPersonas>
                {g.map(c => <Personita key={c.id} nombre={c.nombre_completo} codigo={c.numero} color={e.color} onClick={() => abrir(c)}
                  insignia={`${c.dias_en_etapa ?? 0} d`}
                  detalle={c.etapa === 'asignado' ? (c.asignada_codigo || 'Asignado') : c.reservada_codigo ? `Unidad ${c.reservada_codigo}` : c.etapa === 'documentos' ? `${c.documentos_ok}/${c.documentos_total} docs` : c.telefono || ''} />)}
              </RejillaPersonas> : <div className="text-xs text-slate-400">Nadie en esta etapa.</div>}
            </div>)
        })}
      </div>
    </div>
  )
}

interface Evento { dia: string; hora?: string; que: string; icono: string; c: R; pendiente: boolean }
export function eventosAgenda(l: R[], hoy = hoyGye()): Evento[] {
  const ev: Evento[] = []
  for (const c of l) {
    if (c.etapa === 'descartado') continue
    if (c.entrevista_fecha && !c.entrevista_resultado) ev.push({ dia: diaDe(c.entrevista_fecha), hora: aLocal(c.entrevista_fecha).slice(11), que: 'Entrevista', icono: 'fa-comments', c, pendiente: true })
    if (c.prueba_fecha && !c.prueba_resultado) ev.push({ dia: diaDe(c.prueba_fecha), hora: aLocal(c.prueba_fecha).slice(11), que: 'Prueba de manejo', icono: 'fa-truck-moving', c, pendiente: true })
    if (c.induccion_fecha && !c.induccion_ok) ev.push({ dia: diaDe(c.induccion_fecha), hora: aLocal(c.induccion_fecha).slice(11), que: 'Inducción', icono: 'fa-chalkboard-user', c, pendiente: true })
    if (c.fecha_ingreso && c.etapa !== 'asignado') ev.push({ dia: c.fecha_ingreso, que: 'Ingreso (acta de entrega de la unidad)', icono: 'fa-key', c, pendiente: true })
    if (c.etapa === 'asignado' && c.fecha_ingreso) {
      const s30 = sumarDias(c.fecha_ingreso, 30)
      if (s30 >= sumarDias(hoy, -7)) ev.push({ dia: s30, que: 'Seguimiento a los 30 días', icono: 'fa-user-check', c, pendiente: false })
      if (c.fin_prueba && c.fin_prueba >= sumarDias(hoy, -7)) ev.push({ dia: c.fin_prueba, que: 'Fin del período de prueba: confirmar o no', icono: 'fa-flag-checkered', c, pendiente: false })
    }
    if (c.licencia_vence && c.etapa !== 'asignado' && c.licencia_vence <= sumarDias(hoy, 30)) ev.push({ dia: c.licencia_vence, que: 'Vence la licencia', icono: 'fa-id-card', c, pendiente: false })
  }
  return ev.sort((a, b) => (a.dia + (a.hora || '')).localeCompare(b.dia + (b.hora || '')))
}

function Agenda({ l, abrir }: { l: R[]; abrir: (c: R) => void }) {
  const hoy = hoyGye()
  const ev = eventosAgenda(l, hoy)
  const grupos: [string, string, Evento[]][] = [
    ['atrasado', 'Atrasado (pasó la fecha y no tiene resultado)', ev.filter(e => e.pendiente && e.dia < hoy)],
    ['hoy', 'Hoy', ev.filter(e => e.dia === hoy)],
    ['semana', 'Próximos 7 días', ev.filter(e => e.dia > hoy && e.dia <= sumarDias(hoy, 7))],
    ['despues', 'Más adelante', ev.filter(e => e.dia > sumarDias(hoy, 7))]
  ]
  const sinFecha = l.filter(c => ['postulante', 'entrevista'].includes(c.etapa) && !c.entrevista_fecha)
  return (
    <div className="space-y-4">
      {grupos.map(([k, n, g]) => (
        <div key={k} className={'tarjeta p-3 ' + (k === 'atrasado' && g.length ? 'border-red-300 bg-red-50' : '')} data-agenda={k}>
          <div className="text-sm font-black text-slate-800 mb-2">{n} <span className="text-slate-400">({g.length})</span></div>
          {!g.length ? <div className="text-xs text-slate-400">Nada.</div> : <div className="space-y-1">
            {g.map((e, i) => <button type="button" key={i} onClick={() => abrir(e.c)} data-evento={e.que}
              className="w-full text-left flex flex-wrap items-center gap-x-3 gap-y-0.5 text-xs p-2 rounded-xl bg-white border border-slate-200 hover:border-industrial-blue">
              <span className="font-black text-slate-700 w-24">{fecha(e.dia)}{e.hora ? ` ${e.hora}` : ''}</span>
              <span className="font-bold"><i className={`fa-solid ${e.icono} mr-1 text-industrial-blue`} />{e.que}</span>
              <span className="text-slate-600">{e.c.nombre_completo} · {e.c.telefono || 'sin teléfono'}</span>
            </button>)}
          </div>}
        </div>))}
      {sinFecha.length > 0 && <Aviso tipo="info">Sin fecha de entrevista: {sinFecha.map(c => c.nombre_completo).join(', ')}. Ábralos y agende la entrevista.</Aviso>}
    </div>
  )
}

const nFuente = (k?: string) => FUENTES.find(f => f.k === k)?.n || ''
function Registro({ l, abrir }: { l: R[]; abrir: (c: R) => void }) {
  const [etapa, setEtapa] = useState('')
  const vis = l.filter(c => !etapa || c.etapa === etapa)
  const filas = vis.map(c => [c.numero, c.cedula, c.nombre_completo, c.telefono || '', c.ciudad || '', nFuente(c.fuente), c.tipo_licencia || '', c.licencia_vence || '',
    ETAPA[c.etapa]?.n || c.etapa, c.entrevista_resultado || '', c.prueba_resultado || '', `${c.documentos_ok}/${c.documentos_total}`, c.induccion_ok ? 'Sí' : 'No',
    c.reservada_codigo || '', c.asignada_codigo || '', c.acta_numero || '', c.fecha_ingreso || '', c.fin_prueba || '', c.descartado_motivo || '', c.observaciones || ''])
  const cab = ['N.º', 'Cédula', 'Nombre', 'Teléfono', 'Ciudad', 'Fuente', 'Licencia', 'Licencia vence', 'Etapa', 'Entrevista', 'Prueba', 'Documentos', 'Inducción',
    'Unidad separada', 'Unidad asignada', 'Acta', 'Ingreso', 'Fin de prueba', 'Motivo descarte', 'Observaciones']
  return (
    <div className="space-y-3">
      <div className="flex flex-wrap items-end gap-3">
        <Campo etiqueta="Etapa"><select className="input" value={etapa} onChange={e => setEtapa(e.target.value)} aria-label="Etapa"><option value="">Todas</option>{ETAPAS.map(e => <option key={e.k} value={e.k}>{e.n}</option>)}</select></Campo>
        <button type="button" className="btn-gris" data-excel-rrhh onClick={() => exportarExcel(`choferes_nuevos_${hoyGye()}`, 'CHOFERES NUEVOS', hoyGye(), [['Registros', vis.length]], [{ titulo: 'Choferes nuevos', cab, filas }])}>
          <i className="fa-solid fa-file-excel" />Excel</button>
      </div>
      <div className="overflow-x-auto tarjeta">
        <table className="w-full text-xs" data-tabla-rrhh>
          <thead><tr className="text-left text-slate-500 border-b">{['N.º', 'Nombre', 'Cédula', 'Teléfono', 'Etapa', 'Docs', 'Unidad', 'Ingreso', 'Fin de prueba'].map(h => <th key={h} className="p-2">{h}</th>)}</tr></thead>
          <tbody>{vis.map(c => <tr key={c.id} className="border-b border-slate-100 hover:bg-slate-50 cursor-pointer" onClick={() => abrir(c)}>
            <td className="p-2 font-bold">{c.numero}</td><td className="p-2">{c.nombre_completo}</td><td className="p-2">{c.cedula}</td><td className="p-2">{c.telefono}</td>
            <td className="p-2"><Pildora tipo={c.etapa === 'descartado' ? 'mal' : ['listo', 'asignado'].includes(c.etapa) ? 'ok' : 'info'}>{ETAPA[c.etapa]?.n}</Pildora></td>
            <td className="p-2">{c.documentos_ok}/{c.documentos_total}</td><td className="p-2">{c.asignada_codigo || c.reservada_codigo || ''}</td>
            <td className="p-2">{c.fecha_ingreso ? fecha(c.fecha_ingreso) : ''}</td><td className="p-2">{c.fin_prueba ? fecha(c.fin_prueba) : ''}</td></tr>)}</tbody>
        </table>
        {!vis.length && <div className="p-4 text-xs text-slate-400">No hay registros.</div>}
      </div>
    </div>
  )
}

function Unidades({ l, abrir, vuelta }: { l: R[]; abrir: (c: R) => void; vuelta: number }) {
  const toast = useToast()
  const [u, setU] = useState<R[] | null>(null)
  useEffect(() => {
    supabase.from('v_unidades_para_nuevos').select('*').order('codigo')
      .then(r => setU(ok(r) as R[]), e => { toast('No se pudo cargar', mensajeError(e), 'alerta'); setU([]) })
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [vuelta])
  if (!u) return <Cargando />
  const orden = [...u].sort((a, b) => String(a.codigo).localeCompare(String(b.codigo), 'es', { numeric: true }))
  return (
    <div className="space-y-3">
      <p className="text-xs text-slate-600">Camiones propios, activos y <b>sin chofer</b>. <b>Blanco</b> = libre · <b>Azul</b> = separado para un chofer nuevo. Toque un camión azul para ver a quién está separado; para separar uno, abra el chofer (debe estar en proceso).</p>
      <div className="grid grid-cols-3 sm:grid-cols-5 md:grid-cols-7 lg:grid-cols-9 gap-3" data-unidades-nuevos>
        {orden.map(x => {
          const c = x.reservada_para_id ? l.find(y => y.id === x.reservada_para_id) : null
          return <button type="button" key={x.id} data-unidad-nuevo={x.codigo} data-reservada={x.reservada_para_id ? 'si' : 'no'} disabled={!c} onClick={() => c && abrir(c)}
            className="text-center disabled:cursor-default">
            <Camion codigo={x.codigo} color={x.reservada_para_id ? 'azul' : 'blanco'} />
            <div className="text-[10px] font-bold text-slate-600 truncate">{x.reservada_para || x.tipo || x.placa || ''}</div>
          </button>
        })}
      </div>
      {!orden.length && <Aviso tipo="info">No hay camiones propios sin chofer en este momento.</Aviso>}
    </div>
  )
}

function Ficha({ c, docs, onCerrar, onCambio }: { c: R; docs: string[]; onCerrar: () => void; onCambio: (id?: string) => void }) {
  const toast = useToast()
  const nuevo = !c.id
  const cerrado = ['asignado', 'descartado'].includes(c.etapa)
  const [f, setF] = useState<R>(() => ({ ...c, entrevista_fecha: aLocal(c.entrevista_fecha), prueba_fecha: aLocal(c.prueba_fecha), induccion_fecha: aLocal(c.induccion_fecha), documentos: { ...(c.documentos || {}) } }))
  const [enviando, setEnviando] = useState(false)
  const [motivo, setMotivo] = useState('')
  const [unidades, setUnidades] = useState<R[]>([])
  const [unidad, setUnidad] = useState('')
  useEffect(() => {
    if (nuevo || cerrado) return
    supabase.from('v_unidades_para_nuevos').select('id,codigo,placa,tipo,reservada_para_id').order('codigo').then(r => setUnidades(((r.data || []) as R[]).filter(x => !x.reservada_para_id || x.reservada_para_id === c.id)))
  }, [nuevo, cerrado, c.id])
  const p = (k: string, v: unknown) => setF((x: R) => ({ ...x, [k]: v }))
  const hacer = async (fn: () => Promise<unknown>, msj: string, cerrar = false) => {
    setEnviando(true)
    try { const r = await fn(); toast(msj, undefined, 'ok'); onCambio(cerrar ? undefined : (typeof r === 'string' ? r : c.id)) }
    catch (e) { toast('No se pudo', mensajeError(e), 'alerta') }
    finally { setEnviando(false) }
  }
  const datos = () => rpc('guardar_chofer_nuevo', { p: { ...f, entrevista_fecha: deLocal(f.entrevista_fecha), prueba_fecha: deLocal(f.prueba_fecha), induccion_fecha: deLocal(f.induccion_fecha) } })
  const guardar = () => hacer(datos, 'Guardado')
  // Al avanzar se guarda primero lo escrito en la ficha (así no se pierde nada)
  const mover = (etapa: string, m?: string) => hacer(async () => { if (etapa !== 'descartado') await datos(); return rpc('mover_chofer_nuevo', { p_id: c.id, p_etapa: etapa, p_motivo: m || null }) }, `Pasó a «${ETAPA[etapa].n}»`)
  const sig = SIGUIENTE[c.etapa]
  const txt = (k: string, et: string, tipo = 'text') => <Campo etiqueta={et}><input className="input" type={tipo} aria-label={et} value={f[k] ?? ''} disabled={cerrado} onChange={e => p(k, e.target.value)} /></Campo>
  const resultado = (k: string, et: string) => <Campo etiqueta={et}><select className="input" aria-label={et} value={f[k] || ''} disabled={cerrado} onChange={e => p(k, e.target.value)}>
    <option value="">Sin resultado</option><option value="aprobado">Aprobado</option><option value="no_aprobado">No aprobado</option></select></Campo>
  return (
    <Modal titulo={nuevo ? 'Nuevo chofer' : `${c.numero} · ${c.nombre_completo}`} icono="fa-id-card-clip" onCerrar={onCerrar} ancho="max-w-3xl"
      pie={!cerrado && <div className="flex flex-wrap gap-2 justify-start w-full">
        <button type="button" className="btn-marino" disabled={enviando} data-guardar-chofer onClick={() => void guardar()}><i className="fa-solid fa-floppy-disk" />Guardar</button>
      </div>}>
      <div className="space-y-4" data-ficha-chofer>
        {!nuevo && <div className="flex flex-wrap items-center gap-2 text-xs">
          <Pildora tipo={c.etapa === 'descartado' ? 'mal' : ['listo', 'asignado'].includes(c.etapa) ? 'ok' : 'info'}>{ETAPA[c.etapa]?.n}</Pildora>
          <span className="text-slate-500">desde hace {c.dias_en_etapa ?? 0} días</span>
          {c.asignada_codigo && <span className="font-bold">Unidad {c.asignada_codigo} · acta {c.acta_numero} · ingreso {fecha(c.fecha_ingreso)} · fin de prueba {fecha(c.fin_prueba)}</span>}
          {c.etapa === 'descartado' && <span className="text-red-700 font-bold">Motivo: {c.descartado_motivo}</span>}
        </div>}
        {!nuevo && !cerrado && c.faltantes?.length > 0 && <Aviso tipo="info">Para estar listo le falta: {c.faltantes.join(', ')}.</Aviso>}
        <fieldset className="grid sm:grid-cols-3 gap-3">
          {txt('cedula', 'Cédula')}{txt('nombres', 'Nombres')}{txt('apellidos', 'Apellidos')}
          {txt('telefono', 'Teléfono / WhatsApp')}{txt('correo', 'Correo')}{txt('ciudad', 'Ciudad')}
          <Campo etiqueta="¿Cómo llegó?"><select className="input" aria-label="¿Cómo llegó?" value={f.fuente || ''} disabled={cerrado} onChange={e => p('fuente', e.target.value)}><option value="">—</option>{FUENTES.map(x => <option key={x.k} value={x.k}>{x.n}</option>)}</select></Campo>
          {txt('referido_por', 'Referido por')}{txt('experiencia_anios', 'Años de experiencia', 'number')}
          {txt('tipo_licencia', 'Tipo de licencia')}{txt('licencia_vence', 'Licencia vence', 'date')}
        </fieldset>
        <div className="grid sm:grid-cols-2 gap-3">
          <div className="tarjeta p-3 space-y-2"><div className="text-xs font-black text-slate-700"><i className="fa-solid fa-comments mr-1" />1. Entrevista</div>
            {txt('entrevista_fecha', 'Fecha y hora de la entrevista', 'datetime-local')}{resultado('entrevista_resultado', 'Resultado de la entrevista')}{txt('entrevista_nota', 'Nota de la entrevista')}</div>
          <div className="tarjeta p-3 space-y-2"><div className="text-xs font-black text-slate-700"><i className="fa-solid fa-truck-moving mr-1" />2. Prueba de manejo</div>
            {txt('prueba_fecha', 'Fecha y hora de la prueba', 'datetime-local')}{resultado('prueba_resultado', 'Resultado de la prueba')}{txt('prueba_nota', 'Nota de la prueba')}</div>
          <div className="tarjeta p-3 space-y-1" data-documentos><div className="text-xs font-black text-slate-700"><i className="fa-solid fa-folder-open mr-1" />3. Documentos ({docs.filter(d => f.documentos?.[d]).length}/{docs.length})</div>
            {docs.map(d => <label key={d} className="flex items-center gap-2 text-xs"><input type="checkbox" data-doc={d} disabled={cerrado} checked={!!f.documentos?.[d]}
              onChange={e => p('documentos', { ...f.documentos, [d]: e.target.checked })} />{d}</label>)}
            <div className="text-[10px] text-slate-400">La lista se cambia en Maestros → Listas → Documentos del chofer nuevo.</div></div>
          <div className="tarjeta p-3 space-y-2"><div className="text-xs font-black text-slate-700"><i className="fa-solid fa-chalkboard-user mr-1" />4. Inducción e ingreso</div>
            {txt('induccion_fecha', 'Fecha y hora de la inducción', 'datetime-local')}
            <label className="flex items-center gap-2 text-xs font-bold"><input type="checkbox" data-induccion-ok disabled={cerrado} checked={!!f.induccion_ok} onChange={e => p('induccion_ok', e.target.checked)} />Recibió la inducción</label>
            {txt('fecha_ingreso', 'Fecha prevista de ingreso', 'date')}</div>
        </div>
        {txt('observaciones', 'Observaciones')}
        {!nuevo && !cerrado && <div className="tarjeta p-3 space-y-3" data-acciones-chofer>
          <div className="text-xs font-black text-slate-700">Avanzar el proceso <span className="font-normal text-slate-500">(al avanzar se guarda lo escrito)</span></div>
          <div className="flex flex-wrap gap-2">
            {sig && <button type="button" className="btn-verde" disabled={enviando} data-avanzar onClick={() => void mover(sig)}><i className="fa-solid fa-arrow-right" />Pasar a «{ETAPA[sig].n}»</button>}
            {c.etapa !== 'postulante' && <select className="input !w-auto" aria-label="Regresar a etapa" value="" onChange={e => e.target.value && void mover(e.target.value)}>
              <option value="">Regresar a…</option>{ETAPAS.filter(e => SIGUIENTE[e.k] && e.k !== c.etapa).map(e => <option key={e.k} value={e.k}>{e.n}</option>)}</select>}
          </div>
          <div className="grid sm:grid-cols-2 gap-3 border-t border-slate-100 pt-3">
            <div className="space-y-1">
              <div className="text-xs font-bold text-slate-600">Unidad separada: {c.reservada_codigo ? <b>{c.reservada_codigo}</b> : 'ninguna'}</div>
              <div className="flex gap-2">
                <div className="flex-1"><Autocompletar etiqueta="Unidad a separar" opciones={unidades.map(x => ({ id: x.id, texto: x.codigo, sub: [x.placa, x.tipo].filter(Boolean).join(' · ') }))} valor={unidad} onChange={setUnidad} placeholder="Código de la unidad…" /></div>
                <button type="button" className="btn-marino" disabled={enviando || !unidad} data-separar-unidad onClick={() => void hacer(() => rpc('reservar_unidad_chofer_nuevo', { p_id: c.id, p_vehiculo: unidad }), 'Unidad separada')}>Separar</button>
                {c.vehiculo_reservado_id && <button type="button" className="btn-gris" disabled={enviando} data-liberar-unidad onClick={() => void hacer(() => rpc('reservar_unidad_chofer_nuevo', { p_id: c.id, p_vehiculo: null }), 'Unidad liberada')}>Liberar</button>}
              </div>
            </div>
            <div className="space-y-1">
              <div className="text-xs font-bold text-slate-600">Ficha de chofer: {c.tiene_ficha_chofer ? <b className="text-green-700">creada</b> : 'no creada'}</div>
              {!c.tiene_ficha_chofer && <button type="button" className="btn-gris" disabled={enviando} data-crear-ficha onClick={() => void hacer(() => rpc('crear_conductor_chofer_nuevo', { p_id: c.id }), 'Ficha de chofer creada')}>
                <i className="fa-solid fa-id-card" />Crear ficha de chofer</button>}
              <div className="text-[10px] text-slate-500">Con la ficha creada, el controlista ya puede hacerle el acta de entrega de la unidad. Al firmarla, pasa solo a «Asignado».</div>
            </div>
          </div>
          <div className="flex flex-wrap items-end gap-2 border-t border-slate-100 pt-3">
            <div className="flex-1 min-w-48">{<Campo etiqueta="Motivo para descartar"><input className="input" aria-label="Motivo para descartar" value={motivo} onChange={e => setMotivo(e.target.value)} /></Campo>}</div>
            <button type="button" className="btn-rojo" disabled={enviando || motivo.trim().length < 3} data-descartar onClick={() => void mover('descartado', motivo)}><i className="fa-solid fa-user-xmark" />Descartar</button>
          </div>
        </div>}
        {c.etapa === 'descartado' && <button type="button" className="btn-gris" disabled={enviando} data-reactivar onClick={() => void mover('postulante')}><i className="fa-solid fa-rotate-left" />Volver a postulante</button>}
        {!nuevo && c.etapa !== 'asignado' && <div className="flex justify-end"><BotonAnular texto="Anular registro" onAnular={async m => { await hacer(() => rpc('anular_chofer_nuevo', { p_id: c.id, p_motivo: m }), 'Registro anulado', true) }} /></div>}
        {!nuevo && <div className="text-[10px] text-slate-400">Registrado el {fechaHora(c.creado_en)}.</div>}
      </div>
    </Modal>
  )
}
