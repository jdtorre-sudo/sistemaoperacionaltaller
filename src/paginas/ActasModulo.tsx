/* eslint-disable @typescript-eslint/no-explicit-any */
// Módulo de actas de unidades (controlista): historial, por unidad, por chofer y descuentos.
import { useEffect, useMemo, useState } from 'react'
import BuscadorChofer from '../components/BuscadorChofer'
import { Link, Navigate, useNavigate, useParams } from 'react-router-dom'
import { useSesion } from '../lib/sesion'
import { supabase, ok } from '../lib/supabase'
import { cargarCatalogos, etiquetaVehiculo, nombreConductor, type Catalogos } from '../lib/catalogos'
import { fecha, fechaHora, nombreMotivoActa } from '../lib/formato'
import { fM, fN } from '../lib/inventario'
import { llantasActuales, danosVigentes, NOMBRE_DESCUENTO, NOMBRE_NOVEDAD } from '../lib/actas'
import { ejesDe, type FilaLlanta } from '../lib/llantas'
import { exportarExcel, exportarPDF, type Seccion } from '../lib/tableros'
import type { Dano } from '../lib/tipos'
import { Aviso, Campo, Cargando, Modal, Pildora, TituloSeccion, useToast } from '../components/ui'
import { ChipsFiltro, Tarjeta } from '../components/TablaKardex'
import { BotonesExportar, usePeriodo } from '../components/Tableros'
import BuscadorVehiculo from '../components/BuscadorVehiculo'
import DiagramaLlantas from '../components/Llantas'

type R = any
const PESTANAS = [{ k: 'historial', n: 'Actas', icono: 'fa-list' }, { k: 'alertas', n: 'Alertas', icono: 'fa-bell' }, { k: 'unidad', n: 'Por unidad', icono: 'fa-truck' },
  { k: 'chofer', n: 'Por chofer', icono: 'fa-id-card' }, { k: 'descuentos', n: 'Descuentos a choferes', icono: 'fa-hand-holding-dollar' }]

export default function ActasModulo() {
  const { pestana } = useParams()
  const nav = useNavigate()
  const { tiene, perfil } = useSesion()
  const [cat, setCat] = useState<Catalogos | null>(null)
  useEffect(() => { cargarCatalogos().then(setCat).catch(() => undefined) }, [])
  if (!tiene('actas') && !tiene('operar_ot') && !tiene('gestion_personal') && perfil?.rol !== 'coordinador_flota') return <Aviso tipo="alerta">Las actas son para el controlista, el supervisor y el maestro.</Aviso>
  const actual = PESTANAS.find(p => p.k === (pestana || 'historial'))
  if (!actual) return <Navigate to="/actas" replace />
  return (
    <section className="space-y-5">
      <TituloSeccion icono="fa-file-signature" titulo="Actas de entrega y recepción" subtitulo="Constancia de cómo se entrega y se recibe cada unidad: accesorios, llantas y daños. Lo que se pierde queda a nombre del chofer.">
        {tiene('actas') && <div className="flex flex-wrap gap-2">
          <Link to="/actas/nueva/entrega" className="btn-marino"><i className="fa-solid fa-key" />Entregar unidad</Link>
          <Link to="/actas/nueva/recepcion" className="btn-rojo"><i className="fa-solid fa-truck-ramp-box" />Recibir unidad</Link></div>}
      </TituloSeccion>
      <div className="bg-slate-100 p-1.5 rounded-2xl border border-slate-200 flex flex-nowrap sm:flex-wrap gap-1 overflow-x-auto custom-scrollbar">
        {PESTANAS.map(p => <button key={p.k} onClick={() => nav(p.k === 'historial' ? '/actas' : `/actas/${p.k}`)} className={'py-2 px-3 rounded-xl text-xs font-bold flex items-center gap-1.5 whitespace-nowrap shrink-0 ' + (p.k === actual.k ? 'bg-industrial-navy text-white shadow-md' : 'text-slate-600 hover:bg-white')}><i className={`fa-solid ${p.icono}`} />{p.n}</button>)}
      </div>
      {!cat ? <Cargando /> : <div key={actual.k}>
        {actual.k === 'historial' && <Historial />}
        {actual.k === 'alertas' && <Alertas />}
        {actual.k === 'unidad' && <PorUnidad cat={cat} />}
        {actual.k === 'chofer' && <PorChofer cat={cat} />}
        {actual.k === 'descuentos' && <Descuentos cat={cat} />}
      </div>}
    </section>
  )
}

function FilaActa({ a }: { a: R }) {
  return (
    <Link to={`/actas/ver/${a.tipo}/${a.id}`} data-acta={a.numero} className={'tarjeta p-3 flex flex-wrap items-center gap-x-3 gap-y-1 text-xs hover:shadow-md ' + (a.anulado ? 'opacity-50' : '')}>
      <span className="font-mono font-bold text-industrial-navy">{a.numero}</span>
      <Pildora tipo={a.tipo === 'entrega' ? 'marino' : 'info'}>{a.tipo === 'entrega' ? 'ENTREGA' : 'RECEPCIÓN'}</Pildora>
      {a.anulado && <Pildora tipo="mal">ANULADA</Pildora>}
      <span className="text-slate-500">{fechaHora(a.fecha_hora)}</span>
      <b>{a.codigo}{a.placa ? ` · ${a.placa}` : ''}</b><span>{a.conductor}</span>
      <span className="text-slate-500 flex-1">{nombreMotivoActa(a.motivo)}</span>
      {Number(a.novedades) > 0 && <Pildora tipo="mal">{a.novedades} novedad(es){Number(a.descuento) > 0 ? ` · ${fM(a.descuento)}` : ''}</Pildora>}
      {a.ot_numero && <span className="text-slate-500">→ {a.ot_numero}</span>}
    </Link>
  )
}

// ======================================================================= Historial
function Historial() {
  const per = usePeriodo('mes')
  const { perfil } = useSesion()
  const [lista, setLista] = useState<R[] | null>(null)
  const [tipo, setTipo] = useState('')
  const [q, setQ] = useState('')
  useEffect(() => {
    setLista(null)
    supabase.from('v_actas').select('*').gte('fecha_hora', per.desde + 'T00:00:00-05:00').lte('fecha_hora', per.hasta + 'T23:59:59-05:00').order('fecha_hora', { ascending: false }).limit(1000)
      .then(r => setLista((r.data || []) as R[]))
  }, [per.desde, per.hasta])
  const vis = (lista || []).filter(a => (!tipo || (tipo === 'novedades' ? Number(a.novedades) > 0 : a.tipo === tipo)) && (!q || `${a.numero} ${a.codigo} ${a.placa} ${a.conductor} ${a.conductor_cedula}`.toLowerCase().includes(q.toLowerCase())))
  const sec = (): Seccion[] => [{ titulo: 'Actas', cab: ['Número', 'Tipo', 'Fecha', 'Unidad', 'Placa', 'Chofer', 'Cédula', 'Motivo', 'Km', 'Combustible', 'Responsable', 'Novedades', 'Descuento', 'OT', 'Anulada'], num: [8, 11, 12],
    filas: vis.map(a => [a.numero, a.tipo === 'entrega' ? 'Entrega' : 'Recepción', fechaHora(a.fecha_hora), a.codigo, a.placa || '', a.conductor, a.conductor_cedula || '', nombreMotivoActa(a.motivo), Number(a.lectura), a.combustible, a.responsable || '', Number(a.novedades), Number(a.descuento), a.ot_numero || '', a.anulado ? 'Sí' : '']) }]
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center gap-2">{per.vista}
        <ChipsFiltro opciones={[['', 'Todas'], ['entrega', 'Entregas'], ['recepcion', 'Recepciones'], ['novedades', 'Con novedades']]} valor={tipo} onChange={setTipo} />
        <input className="campo-texto w-auto !py-1.5" placeholder="Buscar unidad, placa, chofer, número…" value={q} onChange={e => setQ(e.target.value)} />
        <span className="flex-1" />
        <BotonesExportar deshabilitado={!lista} excel={() => exportarExcel(`actas_${per.desde}`, 'ACTAS DE ENTREGA Y RECEPCIÓN', per.label, [['Actas', vis.length]], sec())} pdf={() => exportarPDF('Actas de entrega y recepción', per.label, [['Actas', vis.length]], sec(), perfil?.nombre_completo)} />
      </div>
      {!lista ? <Cargando /> : <div className="space-y-2">{vis.map(a => <FilaActa key={a.tipo + a.id} a={a} />)}{!vis.length && <p className="text-xs text-slate-400">No hay actas en el período.</p>}</div>}
    </div>
  )
}

// ======================================================================= Alertas
const TIPOS_ALERTA: Record<string, { n: string; ayuda: string; acta: 'entrega' | 'recepcion' }> = {
  cambio_chofer: { n: 'Cambio de chofer sin acta de entrega', ayuda: 'La unidad tiene un chofer nuevo y no se le hizo el acta de entrega.', acta: 'entrega' },
  sin_recepcion_chofer: { n: 'Unidad sin chofer y sin acta de recepción', ayuda: 'Se quitó el chofer de la unidad y no se recibió con acta.', acta: 'recepcion' },
  ot_sin_recepcion: { n: 'Ingreso al taller sin acta de recepción', ayuda: 'Tiene OT y no se hizo el acta de recepción al llegar.', acta: 'recepcion' },
  salida_sin_entrega: { n: 'Salida del taller sin acta de entrega', ayuda: 'La OT se cerró y la unidad salió sin acta de entrega.', acta: 'entrega' },
  sin_acta_dias: { n: 'Muchos días sin acta', ayuda: 'La unidad tiene chofer y su última acta es muy antigua (o no tiene ninguna).', acta: 'entrega' }
}

function Alertas() {
  const { tiene, esMaestro } = useSesion()
  const toast = useToast()
  const [d, setD] = useState<{ alertas: R[]; unidades: R[]; par: R } | null>(null)
  const [q, setQ] = useState('')
  const [orden, setOrden] = useState('dias')
  const [par, setPar] = useState<{ horas: string; dias: string } | null>(null)
  const [revisando, setRevisando] = useState(false)
  async function cargar() {
    const [alertas, unidades, p] = await Promise.all([
      supabase.from('actas_alertas').select('*, vehiculos(codigo, placa, conductor_asignado_id), ordenes_trabajo(numero)').is('resuelta_en', null).order('desde', { ascending: true }).then(r => ok(r) as R[]),
      supabase.from('v_actas_por_unidad').select('*').eq('propiedad', 'propio').then(r => ok(r) as R[]),
      supabase.from('parametros_actas').select('*').maybeSingle().then(r => ok(r) as R)
    ])
    setD({ alertas, unidades, par: p || {} })
  }
  useEffect(() => { cargar().catch(e => toast('No se pudo cargar', (e as Error).message, 'alerta')) }, [])
  async function revisar() {
    setRevisando(true)
    try { const r = ok(await supabase.rpc('revisar_alertas_actas')) as R; toast('Revisado', `${r.nuevas} nueva(s), ${r.resueltas} resuelta(s). Abiertas: ${r.abiertas}.`); await cargar() }
    catch (e) { toast('No se pudo revisar', (e as Error).message, 'alerta') } finally { setRevisando(false) }
  }
  async function guardarPar() {
    if (!par) return
    try { ok(await supabase.rpc('guardar_parametros_actas', { p_horas: Number(par.horas), p_dias: Number(par.dias) })); setPar(null); toast('Plazos guardados', 'Las alertas se recalcularon.'); await cargar() }
    catch (e) { toast('No se pudo guardar', (e as Error).message, 'alerta') }
  }
  if (!d) return <Cargando />
  const t = q.toLowerCase()
  const vis = d.unidades.filter(u => !t || `${u.codigo} ${u.placa} ${u.chofer_asignado} ${u.ultima_numero}`.toLowerCase().includes(t))
    .sort((a, b) => orden === 'codigo' ? String(a.codigo).localeCompare(String(b.codigo)) : (b.dias_sin_acta ?? 99999) - (a.dias_sin_acta ?? 99999))
  const grupos = Object.keys(TIPOS_ALERTA).map(k => ({ k, l: d.alertas.filter(a => a.tipo === k && (!t || `${a.vehiculos?.codigo} ${a.vehiculos?.placa} ${a.detalle}`.toLowerCase().includes(t))) })).filter(g => g.l.length)
  const puedeHacer = tiene('actas')
  return (
    <div className="space-y-5" data-alertas-actas>
      <div className="flex flex-wrap items-center gap-2">
        <input className="campo-texto w-auto !py-1.5" placeholder="Buscar unidad, placa, chofer…" value={q} onChange={e => setQ(e.target.value)} />
        <span className="flex-1" />
        <span className="text-[11px] text-slate-500">Plazo para hacer el acta: <b>{d.par.horas_gracia} h</b> · aviso si pasan <b>{d.par.dias_sin_acta} días</b> sin acta · se revisa sola cada 10 min</span>
        {esMaestro && <button className="btn-gris py-1.5" onClick={() => setPar({ horas: String(d.par.horas_gracia), dias: String(d.par.dias_sin_acta) })}><i className="fa-solid fa-sliders" />Plazos</button>}
        <button className="btn-gris py-1.5" data-revisar-alertas disabled={revisando} onClick={revisar}><i className={'fa-solid fa-rotate ' + (revisando ? 'fa-spin' : '')} />Revisar ahora</button>
      </div>
      <div className="grid grid-cols-2 lg:grid-cols-5 gap-2">
        {Object.entries(TIPOS_ALERTA).map(([k, x]) => { const n = d.alertas.filter(a => a.tipo === k).length
          return <Tarjeta key={k} k={x.n} v={n} s={n ? 'por resolver' : 'al día'} tono={n ? 'alerta' : 'ok'} /> })}
      </div>
      {!grupos.length ? <Aviso tipo="ok">No hay actas pendientes. Todo al día.</Aviso> : grupos.map(g => (
        <div key={g.k} className="space-y-2" data-grupo-alerta={g.k}>
          <h3 className="font-extrabold text-industrial-navy text-sm">{TIPOS_ALERTA[g.k].n} <span className="text-slate-400">({g.l.length})</span></h3>
          <p className="text-[11px] text-slate-500 -mt-1">{TIPOS_ALERTA[g.k].ayuda}</p>
          {g.l.map(a => (
            <div key={a.id} className="tarjeta p-3 flex flex-wrap items-center gap-x-3 gap-y-1 text-xs border-l-4 border-l-amber-400" data-alerta={a.vehiculos?.codigo}>
              <b className="text-industrial-navy">{a.vehiculos?.codigo}{a.vehiculos?.placa ? ` · ${a.vehiculos.placa}` : ''}</b>
              <span className="flex-1 text-slate-600">{a.detalle}</span>
              {a.desde && <span className="text-slate-400">desde {fechaHora(a.desde)}</span>}
              {a.ordenes_trabajo?.numero && <Link to={`/ot/${a.orden_trabajo_id}`} className="text-industrial-blue font-bold">{a.ordenes_trabajo.numero}</Link>}
              {puedeHacer && <Link to={`/actas/nueva/${TIPOS_ALERTA[g.k].acta}?unidad=${a.vehiculo_id}${a.vehiculos?.conductor_asignado_id ? `&chofer=${a.vehiculos.conductor_asignado_id}` : ''}`} className={TIPOS_ALERTA[g.k].acta === 'entrega' ? 'btn-marino py-1 px-2' : 'btn-rojo py-1 px-2'}>
                <i className={`fa-solid ${TIPOS_ALERTA[g.k].acta === 'entrega' ? 'fa-key' : 'fa-truck-ramp-box'}`} />Hacer acta de {TIPOS_ALERTA[g.k].acta === 'entrega' ? 'entrega' : 'recepción'}</Link>}
            </div>))}
        </div>))}
      <div className="space-y-2">
        <div className="flex flex-wrap items-center gap-2"><h3 className="font-extrabold text-industrial-navy text-sm flex-1">Última acta de cada unidad (flota propia)</h3>
          <ChipsFiltro opciones={[['dias', 'Más días primero'], ['codigo', 'Por código']]} valor={orden} onChange={setOrden} /></div>
        <div className="tarjeta overflow-x-auto"><table className="w-full text-xs" data-ultima-acta>
          <thead><tr className="bg-slate-50 text-slate-500 text-left"><th className="p-2">Unidad</th><th className="p-2">Chofer asignado</th><th className="p-2">Última acta</th><th className="p-2">Chofer del acta</th><th className="p-2 text-right">Días</th></tr></thead>
          <tbody>{vis.map(u => { const viejo = u.dias_sin_acta == null || u.dias_sin_acta > Number(d.par.dias_sin_acta)
            return <tr key={u.vehiculo_id} className="border-t border-slate-100" data-unidad-acta={u.codigo}>
              <td className="p-2 font-bold">{u.codigo}{u.placa ? <span className="text-slate-400 font-normal"> · {u.placa}</span> : ''}</td>
              <td className="p-2">{u.chofer_asignado || <span className="text-slate-400">libre</span>}</td>
              <td className="p-2">{u.ultima_id ? <Link to={`/actas/ver/${u.ultima_tipo}/${u.ultima_id}`} className="text-industrial-blue font-bold">{u.ultima_numero}</Link> : <span className="text-slate-400">ninguna</span>}
                {u.ultima_tipo && <span className="text-slate-500"> · {u.ultima_tipo === 'entrega' ? 'entrega' : 'recepción'} · {fecha(u.ultima_fecha)}</span>}</td>
              <td className="p-2">{u.ultima_chofer || '—'}</td>
              <td className={'p-2 text-right font-black ' + (viejo && u.chofer_asignado ? 'text-industrial-red' : 'text-slate-700')}>{u.dias_sin_acta ?? '—'}</td>
            </tr> })}</tbody></table></div>
      </div>
      {par && <Modal titulo="Plazos de las alertas de actas" icono="fa-sliders" onCerrar={() => setPar(null)}
        pie={<><button className="btn-gris" onClick={() => setPar(null)}>Cancelar</button><button className="btn-azul" onClick={guardarPar}>Guardar</button></>}>
        <div className="space-y-3">
          <Campo etiqueta="Horas de plazo para hacer el acta" ayuda="Después de este tiempo sin acta, se avisa (cambio de chofer, ingreso o salida del taller)."><input type="number" className="campo-texto" value={par.horas} onChange={e => setPar({ ...par, horas: e.target.value })} /></Campo>
          <Campo etiqueta="Días sin acta" ayuda="Unidades con chofer cuya última acta tenga más días que esto."><input type="number" className="campo-texto" value={par.dias} onChange={e => setPar({ ...par, dias: e.target.value })} /></Campo>
        </div>
      </Modal>}
    </div>
  )
}

// ======================================================================= Por unidad
function PorUnidad({ cat }: { cat: Catalogos }) {
  const [vehId, setVehId] = useState('')
  const [d, setD] = useState<{ actas: R[]; llantas: Record<string, FilaLlanta>; danos: Dano[] } | null>(null)
  const veh = cat.vehiculos.find(v => v.id === vehId)
  useEffect(() => {
    if (!vehId) { setD(null); return }
    setD(null)
    Promise.all([supabase.from('v_actas').select('*').eq('vehiculo_id', vehId).order('fecha_hora', { ascending: false }).limit(200).then(r => ok(r) as R[]), llantasActuales(vehId), danosVigentes(vehId)])
      .then(([actas, llantas, danos]) => setD({ actas, llantas, danos })).catch(() => setD({ actas: [], llantas: {}, danos: [] }))
  }, [vehId])
  const conf = cat.ejes.find(e => e.id === veh?.configuracion_ejes_id)
  const asignado = cat.conductores.find(c => c.id === veh?.conductor_asignado_id)
  return (
    <div className="space-y-4">
      <div className="max-w-md"><BuscadorVehiculo cat={cat} valor={veh} onChange={v => setVehId(v?.id || '')} /></div>
      {!veh ? <p className="text-xs text-slate-400">Elija una unidad para ver su historial.</p> : !d ? <Cargando /> : <>
        <div className="grid grid-cols-2 lg:grid-cols-4 gap-2">
          <Tarjeta k="Unidad" v={etiquetaVehiculo(veh)} s={conf?.nombre || 'sin configuración de ejes'} tono="azul" />
          <Tarjeta k="Chofer asignado" v={asignado ? nombreConductor(asignado) : 'Ninguno'} s={asignado ? `C.I. ${asignado.cedula}` : 'unidad libre'} />
          <Tarjeta k="Actas" v={d.actas.filter(a => !a.anulado).length} s={`${d.actas.filter(a => !a.anulado && Number(a.novedades) > 0).length} con novedades`} />
          <Tarjeta k="Daños vigentes" v={d.danos.length} s="sin reparar" tono={d.danos.length ? 'alerta' : 'ok'} />
        </div>
        <div className="tarjeta p-4"><DiagramaLlantas ejes={ejesDe(conf?.numero_ejes || 2, conf?.numero_llantas || 6)} valores={d.llantas} titulo="Último estado conocido de las llantas" /></div>
        <div className="space-y-2"><h3 className="font-extrabold text-industrial-navy text-sm">Historial de actas</h3>{d.actas.map(a => <FilaActa key={a.tipo + a.id} a={a} />)}{!d.actas.length && <p className="text-xs text-slate-400">Sin actas.</p>}</div>
      </>}
    </div>
  )
}

// ======================================================================= Por chofer
function PorChofer({ cat }: { cat: Catalogos }) {
  const [cond, setCond] = useState('')
  const [d, setD] = useState<{ actas: R[]; nov: R[] } | null>(null)
  useEffect(() => {
    if (!cond) { setD(null); return }
    setD(null)
    Promise.all([supabase.from('v_actas').select('*').eq('conductor_id', cond).order('fecha_hora', { ascending: false }).limit(300).then(r => ok(r) as R[]),
      supabase.from('v_actas_novedades').select('*').eq('conductor_id', cond).eq('anulado', false).order('fecha_hora', { ascending: false }).then(r => (r.data || []) as R[])])
      .then(([actas, nov]) => setD({ actas, nov })).catch(() => setD({ actas: [], nov: [] }))
  }, [cond])
  const c = cat.conductores.find(x => x.id === cond)
  const unidad = cat.vehiculos.find(v => v.conductor_asignado_id === cond)
  const pend = (d?.nov || []).filter(n => n.tipo === 'accesorio' && n.descuento === 'pendiente'), apl = (d?.nov || []).filter(n => n.tipo === 'accesorio' && n.descuento === 'aplicado')
  return (
    <div className="space-y-4">
      <div className="max-w-md"><BuscadorChofer conductores={cat.conductores} valor={cond} onChange={setCond} inactivos /></div>
      {!c ? <p className="text-xs text-slate-400">Elija un chofer para ver sus actas y novedades.</p> : !d ? <Cargando /> : <>
        <div className="grid grid-cols-2 lg:grid-cols-4 gap-2">
          <Tarjeta k="Unidad a cargo" v={unidad ? etiquetaVehiculo(unidad) : 'Ninguna'} s={`C.I. ${c.cedula}`} tono="azul" />
          <Tarjeta k="Actas" v={d.actas.filter(a => !a.anulado).length} s={`${d.actas.filter(a => !a.anulado && a.tipo === 'recepcion').length} recepciones`} />
          <Tarjeta k="Novedades" v={d.nov.length} s={`${d.nov.filter(n => n.tipo === 'dano').length} daños · ${d.nov.filter(n => n.tipo === 'llanta').length} llantas`} tono={d.nov.length ? 'alerta' : 'ok'} />
          <Tarjeta k="Descuentos" v={fM(pend.reduce((a, n) => a + Number(n.valor || 0), 0))} s={`pendiente · ${fM(apl.reduce((a, n) => a + Number(n.valor || 0), 0))} ya descontado`} tono={pend.length ? 'mal' : 'ok'} />
        </div>
        <div className="tarjeta p-4 space-y-2"><h3 className="font-extrabold text-industrial-navy text-sm">Novedades atribuidas</h3>
          {!d.nov.length ? <p className="text-xs text-slate-400">Sin novedades.</p> : d.nov.map(n => (
            <div key={n.id} className="flex flex-wrap items-center gap-2 text-xs border-b border-slate-100 pb-1"><span className="text-slate-500">{fecha(n.fecha_hora)}</span>
              <Link to={`/actas/ver/recepcion/${n.acta_recepcion_id}`} className="font-mono font-bold text-industrial-blue">{n.acta_numero}</Link><span>{n.vehiculo}</span>
              <Pildora tipo={n.tipo === 'accesorio' ? 'mal' : 'alerta'}>{NOMBRE_NOVEDAD[n.tipo]}</Pildora><span className="flex-1">{n.descripcion}</span>
              {n.valor != null && <b>{fM(n.valor)}</b>}{n.tipo === 'accesorio' && <Pildora tipo={NOMBRE_DESCUENTO[n.descuento][1]}>{NOMBRE_DESCUENTO[n.descuento][0]}</Pildora>}</div>))}
        </div>
        <div className="space-y-2"><h3 className="font-extrabold text-industrial-navy text-sm">Actas del chofer</h3>{d.actas.map(a => <FilaActa key={a.tipo + a.id} a={a} />)}</div>
      </>}
    </div>
  )
}

// ======================================================================= Descuentos
function Descuentos({ cat }: { cat: Catalogos }) {
  const { perfil, tiene } = useSesion()
  const toast = useToast()
  const per = usePeriodo('mes')
  const resuelve = !!perfil && (['maestro', 'gerente', 'supervisor'].includes(perfil.rol) || tiene('gestion_personal'))
  const [lista, setLista] = useState<R[] | null>(null)
  const [estado, setEstado] = useState('pendiente')
  const [sel, setSel] = useState<Set<string>>(new Set())
  const [coment, setComent] = useState('')
  const cargar = () => {
    setLista(null)
    let q = supabase.from('v_actas_novedades').select('*').eq('tipo', 'accesorio').eq('anulado', false).order('conductor').order('fecha_hora')
    if (estado !== 'pendiente') q = q.gte('fecha_hora', per.desde + 'T00:00:00-05:00').lte('fecha_hora', per.hasta + 'T23:59:59-05:00')
    if (estado) q = q.eq('descuento', estado)
    return q.then(r => setLista((r.data || []) as R[]))
  }
  useEffect(() => { void cargar(); setSel(new Set()) }, [estado, per.desde, per.hasta])
  const porChofer = useMemo(() => {
    const m = new Map<string, R[]>(); for (const n of lista || []) { const k = n.conductor_id; if (!m.has(k)) m.set(k, []); m.get(k)!.push(n) }
    return [...m.values()]
  }, [lista])
  const total = (lista || []).reduce((a, n) => a + Number(n.valor || 0), 0)
  const etiqueta = estado === 'pendiente' ? 'Pendientes (todas las fechas)' : `${NOMBRE_DESCUENTO[estado]?.[0] || 'Todos'} · ${per.label}`
  const secs = (): Seccion[] => [
    { titulo: 'Resumen por chofer', cab: ['Chofer', 'Cédula', 'Novedades', 'Total a descontar'], num: [2, 3], filas: porChofer.map(g => [g[0].conductor, g[0].cedula || '', g.length, g.reduce((a, n) => a + Number(n.valor || 0), 0)]) },
    { titulo: 'Detalle', cab: ['Chofer', 'Cédula', 'Fecha', 'Acta', 'Entrega', 'Unidad', 'Accesorio', 'Detalle', 'Valor', 'Estado', 'Comentario', 'Controlista'], num: [8],
      filas: (lista || []).map(n => [n.conductor, n.cedula || '', fecha(n.fecha_hora), n.acta_numero, n.entrega_numero || '', n.vehiculo, n.accesorio || '', n.descripcion, n.valor == null ? '' : Number(n.valor), NOMBRE_DESCUENTO[n.descuento][0], n.comentario_descuento || '', n.controlista || '']) }]
  async function resolver(e: string) {
    try { const n = await supabase.rpc('resolver_descuentos', { p_ids: [...sel], p_estado: e, p_comentario: coment || null }); if (n.error) throw new Error(n.error.message)
      toast(e === 'aplicado' ? 'Marcados como descontados' : e === 'justificado' ? 'Marcados como justificados' : 'Vueltos a pendiente', `${n.data} novedad(es)`); setSel(new Set()); setComent(''); await cargar() }
    catch (x) { toast('No se pudo', (x as Error).message, 'alerta') }
  }
  async function corregirValor(n: R) {
    const v = prompt(`Valor a descontar por “${n.accesorio}” a ${n.conductor}:`, n.valor ?? ''); if (v === null) return
    const r = await supabase.rpc('corregir_valor_descuento', { p_id: n.id, p_valor: v.trim() === '' ? null : Number(v.replace(',', '.')) })
    if (r.error) toast('No se pudo', r.error.message, 'alerta'); else { toast('Valor corregido'); await cargar() }
  }
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center gap-2">
        <ChipsFiltro opciones={[['pendiente', 'Pendientes'], ['aplicado', 'Descontados'], ['justificado', 'Justificados'], ['', 'Todos']]} valor={estado} onChange={setEstado} />
        {estado !== 'pendiente' && per.vista}
        <span className="flex-1" />
        <BotonesExportar deshabilitado={!lista} excel={() => exportarExcel(`descuentos_choferes_${estado || 'todos'}`, 'DESCUENTOS A CHOFERES POR ACCESORIOS', etiqueta, [['Novedades', (lista || []).length], ['Total', Math.round(total * 100) / 100]], secs())}
          pdf={() => exportarPDF('Descuentos a choferes por accesorios', etiqueta, [['Choferes', porChofer.length], ['Novedades', (lista || []).length], ['Total', fM(total)]], secs(), perfil?.nombre_completo)} />
      </div>
      <p className="text-xs text-slate-500">Accesorios que estaban OK al entregar la unidad y faltaban o estaban dañados al recibirla. El valor sale de <b>Maestros → Checklist de accesorios</b> (valor de reposición). {resuelve ? 'Marque los que ya se descontaron en el rol, o justifique los que no se descuentan.' : 'Los resuelve el supervisor o el maestro.'}</p>
      {!lista ? <Cargando /> : !lista.length ? <Aviso tipo="ok">No hay descuentos {estado === 'pendiente' ? 'pendientes' : 'en el período'}.</Aviso> : <>
        <div className="grid grid-cols-2 lg:grid-cols-3 gap-2"><Tarjeta k="Choferes" v={porChofer.length} tono="azul" /><Tarjeta k="Novedades" v={lista.length} /><Tarjeta k="Total" v={fM(total)} tono={estado === 'pendiente' ? 'mal' : 'ok'} /></div>
        {porChofer.map(g => (
          <div key={g[0].conductor_id} className="tarjeta p-4 space-y-2" data-chofer={g[0].cedula}>
            <div className="flex flex-wrap items-center gap-2"><b className="text-industrial-navy">{g[0].conductor}</b><span className="text-xs text-slate-500">C.I. {g[0].cedula}</span><span className="flex-1" /><b>{fM(g.reduce((a, n) => a + Number(n.valor || 0), 0))}</b></div>
            {g.map(n => (
              <label key={n.id} className="flex flex-wrap items-center gap-2 text-xs border-t border-slate-100 pt-1">
                {resuelve && <input type="checkbox" checked={sel.has(n.id)} onChange={e => { const s = new Set(sel); if (e.target.checked) s.add(n.id); else s.delete(n.id); setSel(s) }} />}
                <span className="text-slate-500">{fecha(n.fecha_hora)}</span><Link to={`/actas/ver/recepcion/${n.acta_recepcion_id}`} className="font-mono font-bold text-industrial-blue">{n.acta_numero}</Link>
                <span>{n.vehiculo}</span><span className="flex-1">{n.descripcion}</span>
                <b>{n.valor == null ? <span className="text-amber-600">sin valor</span> : fM(n.valor)}</b>
                {resuelve && n.descuento === 'pendiente' && <button type="button" className="text-industrial-blue font-bold" onClick={e => { e.preventDefault(); void corregirValor(n) }}>valor</button>}
                <Pildora tipo={NOMBRE_DESCUENTO[n.descuento][1]}>{NOMBRE_DESCUENTO[n.descuento][0]}</Pildora>
                {n.comentario_descuento && <span className="text-slate-500 w-full pl-6">{n.comentario_descuento}{n.resuelto_por ? ` · ${n.resuelto_por}` : ''}</span>}
              </label>))}
          </div>))}
        {resuelve && sel.size > 0 && (
          <div className="sticky bottom-3 tarjeta p-3 flex flex-wrap items-center gap-2 border-2 border-industrial-navy">
            <b className="text-xs">{sel.size} seleccionada(s)</b>
            <input className="campo-texto flex-1 min-w-[200px] !py-1.5" placeholder="Comentario (obligatorio para justificar; ej. rol de diciembre)" value={coment} onChange={e => setComent(e.target.value)} />
            <button type="button" className="btn-verde" onClick={() => void resolver('aplicado')}>Descontado</button>
            <button type="button" className="btn-gris" onClick={() => void resolver('justificado')}>Justificar</button>
            {estado !== 'pendiente' && <button type="button" className="btn-gris" onClick={() => void resolver('pendiente')}>Volver a pendiente</button>}
          </div>)}
      </>}
      <p className="text-[11px] text-slate-400">Total del filtro: {fN((lista || []).length, 0)} novedades.{cat.items.some(i => i.activo && i.valor_reposicion == null) && ' Hay accesorios sin valor de reposición en Maestros.'}</p>
    </div>
  )
}
