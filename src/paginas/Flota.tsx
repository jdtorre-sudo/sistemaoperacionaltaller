/* eslint-disable @typescript-eslint/no-explicit-any */
// Flota: unidades con su estado, ficha del vehículo y tabla de parados dinámica (con seguimiento, atraso y lucro cesante).
import Fotos from '../components/Fotos'
import { useEffect, useMemo, useState } from 'react'
import { Link, Navigate, useNavigate, useParams } from 'react-router-dom'
import { useFiltroUrl, useVolver } from '../lib/navegacion'
import { useSesion } from '../lib/sesion'
import { supabase } from '../lib/supabase'
import { cargarCatalogos, nombreConductor, type Catalogos } from '../lib/catalogos'
import { ESTADOS_VEHICULO, edad, fecha, fechaHora, hoyISO, lectura, nombreEstado, nombreMotivo, nombreMotivoActa } from '../lib/formato'
import { fM, fN, norm, pNum } from '../lib/inventario'
import { rpc } from '../lib/personal'
import { leerLista } from '../lib/ot'
import { exportarExcel, type Seccion } from '../lib/tableros'
import { esc, imprimirDocumento, tablaHtml } from '../lib/imprimir'
import { Aviso, Campo, Cargando, Modal, Pildora, TituloSeccion, useMensaje, useToast } from '../components/ui'
import { ChipsFiltro, Tarjeta } from '../components/TablaKardex'
import BuscadorVehiculo from '../components/BuscadorVehiculo'
import Cuadrilla from './Cuadrilla'
import FichasTecnicas, { SeccionFichaTecnica } from './FichasTecnicas'
import PiezasEntreUnidades from './PiezasEntreUnidades'
import SincronizacionFlota, { BotonWhatsApp } from '../components/SincronizacionFlota'
import ReporteParados from '../components/ReporteParados'
import SolicitudesFlota from './SolicitudesFlota'

type R = any
const PEST = [{ k: 'unidades', n: 'Unidades', i: 'fa-truck' }, { k: 'solicitudes', n: 'Solicitudes de SID', i: 'fa-satellite-dish' }, { k: 'parados', n: 'Tabla de parados', i: 'fa-triangle-exclamation' }, { k: 'cuadrilla', n: 'Cuadrilla y listas para asignar', i: 'fa-people-group' }, { k: 'fichas', n: 'Fichas técnicas', i: 'fa-oil-can' }, { k: 'piezas', n: 'Piezas entre unidades', i: 'fa-right-left' }]
const TONO_EST: Record<string, 'ok' | 'info' | 'mal' | 'neutro' | 'alerta'> = { activo: 'ok', disponible: 'info', parado: 'mal', venta: 'neutro', tramite: 'alerta', inhabilitado: 'alerta', baja: 'neutro', vendido: 'neutro' }
export const nombreEstadoVeh = (k: string) => ESTADOS_VEHICULO.find(e => e.k === k)?.n || k

export default function Flota() {
  const { pestana, id } = useParams()
  const nav = useNavigate()
  const { perfil } = useSesion()
  if (!perfil || ['proveedor', 'tecnico', 'ventas'].includes(perfil.rol)) return <Aviso tipo="alerta">Sin acceso.</Aviso>
  if (id) return <FichaVehiculo id={id} />
  const p = pestana || 'unidades'
  if (!PEST.some(x => x.k === p)) return <Navigate to="/flota" replace />
  return (
    <section className="space-y-5">
      <TituloSeccion icono="fa-truck-fast" titulo="Flota" subtitulo="Estado de cada unidad, su ficha, la tabla de parados, la cuadrilla que revisa las unidades sin chofer y las fichas técnicas (aceite y filtros) por modelo.">
        <Link to="/tablero-dia" className="btn-gris"><i className="fa-solid fa-tv" />Tablero del día</Link>
      </TituloSeccion>
      <div className="bg-slate-100 p-1.5 rounded-2xl border border-slate-200 flex gap-1 w-fit max-w-full overflow-x-auto">
        {PEST.map(x => <button key={x.k} onClick={() => nav(x.k === 'unidades' ? '/flota' : `/flota/v/${x.k}`)} className={'py-2 px-3 rounded-xl text-xs font-bold flex items-center gap-1.5 whitespace-nowrap ' + (x.k === p ? 'bg-industrial-navy text-white shadow-md' : 'text-slate-600 hover:bg-white')}><i className={`fa-solid ${x.i}`} />{x.n}</button>)}
      </div>
      {p === 'unidades' ? <Unidades /> : p === 'solicitudes' ? <SolicitudesFlota /> : p === 'parados' ? <Parados /> : p === 'fichas' ? <FichasTecnicas /> : p === 'piezas' ? <PiezasEntreUnidades /> : <Cuadrilla />}
    </section>
  )
}

// ======================================================================= Unidades
// 127: «REVISAR RASTREO»: activo, disponible o parado que no está en Hunter o que no reporta hace más de 24 h
type Rastreo = { rastreo: 'ok' | 'no_en_hunter' | 'sin_reporte' | null; ultimo_reporte: string | null; alias_hunter: string | null }
function useRastreo() {
  const [m, setM] = useState<Map<string, Rastreo>>(new Map())
  useEffect(() => {
    supabase.from('v_rastreo').select('vehiculo_id, rastreo, ultimo_reporte, alias_hunter').not('rastreo', 'is', null)
      .then(({ data }) => setM(new Map((data || []).map((r: R) => [r.vehiculo_id, r]))))
  }, [])
  return m
}
const revisar = (r?: Rastreo) => !!r && (r.rastreo === 'no_en_hunter' || r.rastreo === 'sin_reporte')
const motivoRastreo = (r: Rastreo) => r.rastreo === 'no_en_hunter' ? 'No aparece en la cuenta de Hunter.'
  : `Hunter no recibe reporte de este carro ${r.ultimo_reporte ? 'desde el ' + fechaHora(r.ultimo_reporte) : 'hace más de 24 horas'}.`
function EtiquetaRastreo({ r }: { r?: Rastreo }) {
  if (!revisar(r)) return null
  return <span className="inline-block text-[10px] font-extrabold text-white bg-industrial-red rounded px-1 mt-0.5" title={motivoRastreo(r!) + ' Puede estar dañado o desconectado el GPS.'} data-revisar-rastreo>REVISAR RASTREO</span>
}

function Unidades() {
  const rastreo = useRastreo()
  const [cat, setCat] = useState<Catalogos | null>(null)
  const [ver, setVer] = useFiltroUrl('ver', '')
  const [q, setQ] = useFiltroUrl('buscar', '')
  useEffect(() => { cargarCatalogos(true).then(setCat) }, [])
  if (!cat) return <Cargando />
  const t = norm(q)
  const chofer = (v: R) => cat.conductores.find(c => c.id === v.conductor_asignado_id) as R | undefined
  const nRastreo = cat.vehiculos.filter(v => revisar(rastreo.get(v.id))).length
  const vis = cat.vehiculos.filter(v => (!ver || (ver === 'rastreo' ? revisar(rastreo.get(v.id)) : v.estado === ver)) && (!t || norm(`${v.codigo} ${v.placa} ${v.marca} ${v.modelo} ${(v as R).estado_flota_label || ''} ${nombreConductor(chofer(v)) || ''}`).includes(t)))
  const n = (e: string) => cat.vehiculos.filter(v => v.estado === e).length
  return (
    <div className="space-y-3">
      <div className="grid grid-cols-2 lg:grid-cols-5 gap-2">
        {ESTADOS_VEHICULO.map(e => <button key={e.k} type="button" onClick={() => setVer(ver === e.k ? '' : e.k)} className="text-left"><Tarjeta k={e.n} v={n(e.k)} tono={TONO_EST[e.k] === 'ok' ? 'ok' : TONO_EST[e.k] === 'mal' ? 'mal' : TONO_EST[e.k] === 'info' ? 'azul' : undefined} s={ver === e.k ? 'filtrando · toque para quitar' : 'toque para filtrar'} /></button>)}
        {nRastreo > 0 && <button type="button" onClick={() => setVer(ver === 'rastreo' ? '' : 'rastreo')} className="text-left" data-filtro-rastreo><Tarjeta k="Revisar rastreo" v={nRastreo} tono="mal" s={ver === 'rastreo' ? 'filtrando · toque para quitar' : 'sin Hunter o sin reporte de 24 h'} /></button>}
      </div>
      <SincronizacionFlota onListo={() => { void cargarCatalogos(true).then(setCat) }} />
      <input className="campo-texto max-w-sm" placeholder="Buscar código, placa, chofer, estado de flota…" value={q} onChange={e => setQ(e.target.value)} />
      <div className="tarjeta overflow-x-auto"><table className="w-full text-xs" data-unidades>
        <thead className="bg-slate-50 text-[10px] uppercase text-slate-500"><tr><th className="p-2 text-left">Unidad</th><th className="p-2 text-left">Marca / modelo</th><th className="p-2 text-left">Año</th><th className="p-2 text-right">Tonelaje</th><th className="p-2 text-right">Bines</th><th className="p-2 text-left">Chofer</th><th className="p-2 text-left">Estado</th><th className="p-2 text-right">Km</th></tr></thead>
        <tbody className="divide-y divide-slate-100">{vis.map(v => <tr key={v.id} className="hover:bg-slate-50">
          <td className="p-2"><Link className="font-bold text-industrial-blue hover:underline" to={`/flota/${v.id}`}>{v.codigo}</Link> <span className="text-slate-400">{v.placa}</span>{rastreo.get(v.id)?.rastreo !== 'no_en_hunter' && !['vendido', 'baja'].includes(v.estado) && <BotonHunterVivo vehiculoId={v.id} compacto />}</td>
          <td className="p-2">{[v.marca, v.modelo].filter(Boolean).join(' ')}</td><td className="p-2">{v.anio || ''}</td><td className="p-2 text-right">{(v as R).tonelaje ?? ''}</td><td className="p-2 text-right">{(v as R).capacidad_bines ?? ''}</td>
          <td className="p-2">{chofer(v) ? <span className="inline-flex items-center gap-1.5">{nombreConductor(chofer(v))} <BotonWhatsApp telefono={chofer(v)?.telefono} wa={chofer(v)?.telefono_wa} /></span> : <span className="text-slate-400">sin chofer</span>}</td>
          <td className="p-2"><Pildora tipo={TONO_EST[v.estado] || 'neutro'}>{nombreEstadoVeh(v.estado)}</Pildora> <EtiquetaRastreo r={rastreo.get(v.id)} />{(v as R).estado_flota_label && <div className="text-[10px] text-slate-500 mt-0.5" title={(v as R).observaciones_flota || ''}>Flota: {(v as R).estado_flota_label}</div>}</td><td className="p-2 text-right">{fN(v.lectura_actual, 0)}</td></tr>)}</tbody></table></div>
    </div>
  )
}

// ======================================================================= Ficha del vehículo
// 126: link en vivo de Hunter (CrearLinkSeguimiento, dura 4 horas; si hay uno vigente se reusa)
const ROLES_UBICACION = ['maestro', 'gerente', 'supervisor', 'lider_taller', 'coordinador_flota']
function BotonHunterVivo({ vehiculoId, compacto }: { vehiculoId: string; compacto?: boolean }) {
  const { perfil } = useSesion()
  const toast = useToast()
  const [cargando, setCargando] = useState(false)
  const [l, setL] = useState<{ link: string; vigente_hasta: string } | null>(null)
  if (!perfil || !ROLES_UBICACION.includes(perfil.rol)) return null
  async function pedir() {
    const w = window.open('', '_blank') // se abre ya (si se abre después, el navegador la bloquea)
    if (w) w.document.write('<p style="font-family:sans-serif;padding:2em">Pidiendo a Hunter la ubicación en vivo…</p>')
    setCargando(true)
    try {
      const { data } = await supabase.auth.getSession()
      const r = await fetch('/api/hunter_link', { method: 'POST', headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${data.session?.access_token || ''}` }, body: JSON.stringify({ vehiculo_id: vehiculoId }) })
      const d = await r.json().catch(() => ({ mensaje: 'La función /api/hunter_link no respondió. ¿Se subió el zip?' }))
      if (!r.ok || !d.link) throw new Error(d.mensaje || 'Hunter no dio el link.')
      setL(d)
      if (w) w.location.href = d.link; else window.open(d.link, '_blank')
    } catch (e) {
      w?.close()
      toast('No se pudo ver en vivo', (e as Error).message, 'alerta')
    } finally { setCargando(false) }
  }
  if (compacto) return (
    <button type="button" onClick={pedir} disabled={cargando} title="Ver en vivo (Hunter)" data-hunter-vivo-fila
      className="ml-1 inline-flex items-center justify-center w-6 h-6 rounded-full text-industrial-red hover:bg-red-50 align-middle">
      <i className={`fa-solid ${cargando ? 'fa-spinner fa-spin' : 'fa-location-dot'}`} />
    </button>
  )
  return (
    <span className="inline-flex flex-wrap items-center gap-2">
      <button type="button" className="btn-rojo" onClick={pedir} disabled={cargando} data-hunter-vivo><i className={`fa-solid ${cargando ? 'fa-spinner fa-spin' : 'fa-location-dot'}`} />Ver en vivo (Hunter)</button>
      {l && <span className="text-xs text-slate-500" data-hunter-link>
        <a href={l.link} target="_blank" rel="noreferrer" className="underline text-industrial-blue">Abrir link</a> · sirve hasta {fechaHora(l.vigente_hasta)} ·{' '}
        <button type="button" className="underline" onClick={() => navigator.clipboard?.writeText(l.link).then(() => toast('Link copiado', 'Puede pegarlo en WhatsApp. Cualquiera con el link ve el carro hasta esa hora.'))}>Copiar</button>
      </span>}
    </span>
  )
}

function AvisoRastreo({ id }: { id: string }) {
  const r = useRastreo().get(id)
  if (!revisar(r)) return null
  return <Aviso tipo="mal"><b>REVISAR RASTREO:</b> {motivoRastreo(r!)} Puede estar dañado o desconectado el GPS: revíselo o avise a Hunter.</Aviso>
}

function FichaVehiculo({ id }: { id: string }) {
  const [d, setD] = useState<R | null>(null)
  const volver = useVolver('/flota')
  const [error, setError] = useState('')
  useEffect(() => { rpc('ficha_vehiculo', { p_id: id }).then(setD).catch(e => setError((e as Error).message)) }, [id])
  if (error) return <Aviso tipo="mal">{error}</Aviso>
  if (!d) return <Cargando />
  const v = d.vehiculo
  const dato = (k: string, x: unknown) => <div><p className="text-[10px] uppercase text-slate-400 font-bold">{k}</p><p className="font-bold text-sm">{x == null || x === '' ? '—' : String(x)}</p></div>
  return (
    <section className="space-y-5" data-ficha>
      <TituloSeccion icono="fa-truck" titulo={`${v.codigo}${v.placa ? ' · ' + v.placa : ''}`} subtitulo={[v.marca, v.modelo, v.anio, v.tipo].filter(Boolean).join(' · ')}>
        <button type="button" onClick={volver} className="btn-gris"><i className="fa-solid fa-arrow-left" />Flota</button>
        <Link to="/maestros/vehiculos" className="btn-gris"><i className="fa-solid fa-pen" />Editar en Maestros</Link>
        <BotonHunterVivo vehiculoId={v.id} />
      </TituloSeccion>
      <div className="tarjeta p-4 grid grid-cols-2 md:grid-cols-4 lg:grid-cols-6 gap-4">
        {dato('Estado', nombreEstadoVeh(v.estado))}{dato('Desde', fecha(v.estado_desde))}{dato('Marca', v.marca)}{dato('Modelo', v.modelo)}{dato('Año', v.anio)}{dato('Edad', edad(v.fecha_ingreso_flota))}
        {dato('Tonelaje', v.tonelaje != null ? `${fN(v.tonelaje, 2)} t` : '')}{dato('Capacidad de bines', v.capacidad_bines)}{dato('Configuración', v.configuracion)}{dato(v.unidad_medida === 'horas' ? 'Horómetro' : 'Kilometraje', lectura(v.lectura_actual, v.unidad_medida))}
        {dato('Próx. cambio aceite motor', v.proximo_aceite_motor != null ? `${lectura(v.proximo_aceite_motor, v.unidad_medida)} (${v.proximo_aceite_motor_acta || ''})` : '')}{dato('Próx. cambio aceite caja y corona', v.proximo_aceite_caja != null ? `${lectura(v.proximo_aceite_caja, v.unidad_medida)} (${v.proximo_aceite_caja_acta || ''})` : '')}
        {dato('Chofer', v.conductor)}<div><p className="text-[10px] uppercase text-slate-400 font-bold">Teléfono del chofer</p><p className="font-bold text-sm flex items-center gap-2">{v.conductor_telefono || '—'} <BotonWhatsApp telefono={v.conductor_telefono} texto="WhatsApp" /></p></div>{dato('Propiedad', v.propiedad === 'rentado' ? `Rentado a ${v.cliente}` : 'Propio')}{dato('Centro de costo', v.centro_costo)}
        {dato('Chasis', v.numero_chasis)}{dato('Motor', v.numero_motor)}{dato('Color', v.color)}{dato('Nombre en Hunter', v.nombre_hunter)}
      </div>
      <AvisoRastreo id={v.id} />
      {v.estado_flota_label && <div className="tarjeta p-4 text-xs space-y-1 border-l-4 border-l-industrial-blue" data-estado-flota>
        <p><b className="text-industrial-navy">Sistema de flota:</b> <Pildora tipo="info">{v.estado_flota_label}</Pildora>{v.es_fga && <> <Pildora tipo="neutro">FGA</Pildora></>}{v.asignado_logistica && <> <Pildora tipo="neutro">Logística</Pildora></>}{v.tiene_rastreo === false && <> <Pildora tipo="alerta">Sin rastreo</Pildora></>}
          {v.sincronizado_en && <span className="text-slate-400"> · último cambio desde flota {fechaHora(v.sincronizado_en)}</span>}</p>
        {v.observaciones_flota && <p className="text-slate-600">{v.observaciones_flota}</p>}
        {v.turno_hoy && <p><b>Hoy:</b> {[v.turno_hoy.cliente, v.turno_hoy.camaronera, v.turno_hoy.destino].filter(Boolean).join(' → ')}{v.turno_hoy.bines_asignados ? ` · ${v.turno_hoy.bines_asignados} bines` : ''}{v.turno_hoy.estado ? ` · ${v.turno_hoy.estado}` : ''}</p>}
      </div>}
      <SeccionFichaTecnica vehiculo={v} />
      <details className="tarjeta p-4" data-piezas-vehiculo><summary className="font-extrabold text-industrial-navy text-sm cursor-pointer"><i className="fa-solid fa-right-left mr-1.5" />Piezas que salieron o llegaron de otras unidades</summary><div className="mt-3"><PiezasEntreUnidades vehiculoId={v.id} /></div></details>
      <div className="tarjeta p-4 grid sm:grid-cols-2 gap-4"><Fotos titulo="Fotos de la unidad" tabla="vehiculos" registro={v.id} categoria="unidad" carpeta={v.codigo} modulo="flota" puedeSubir={true} />
        <Fotos titulo="Fotos de las revisiones de cuadrilla" tabla="vehiculos" registro={v.id} categoria="revision" carpeta={v.codigo} modulo="flota" puedeSubir={false} /></div>
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-2">
        <Tarjeta k="Órdenes de trabajo" v={d.resumen.ot_total} tono="azul" />
        <Tarjeta k="Días parado (12 meses)" v={d.resumen.dias_parado_12m} tono={d.resumen.dias_parado_12m > 30 ? 'mal' : undefined} />
        <Tarjeta k="Costo de mantenimiento (12 meses)" v={d.resumen.costo_12m == null ? '—' : fM(d.resumen.costo_12m)} />
        <Tarjeta k="Última revisión de cuadrilla" v={d.revisiones[0] ? fecha(d.revisiones[0].fecha_hora) : '—'} s={d.revisiones[0] ? d.revisiones[0].resultado.replace('_', ' ') : ''} />
      </div>
      <div className="grid lg:grid-cols-2 gap-4">
        <div className="tarjeta p-4 space-y-2"><h3 className="font-extrabold text-industrial-navy text-sm">Órdenes de trabajo</h3>
          {d.ots.map((o: R) => <Link key={o.id} to={`/ot/${o.id}`} className="flex flex-wrap gap-2 text-xs border-t border-slate-100 pt-1 hover:bg-slate-50"><b className="font-mono">{o.numero}</b><span>{fecha(o.fecha_apertura)}</span><span>{nombreMotivo(o.motivo_ingreso)}</span>
            <span className="flex-1 text-slate-500 truncate">{o.falla_reportada}</span><span>{o.trabajos} trab.</span>{o.costo != null && <b>{fM(o.costo)}</b>}<Pildora tipo={o.estado === 'entregado' ? 'ok' : 'alerta'}>{nombreEstado(o.estado)}</Pildora></Link>)}
          {!d.ots.length && <p className="text-xs text-slate-400">Sin OT.</p>}</div>
        <div className="space-y-4">
          <div className="tarjeta p-4 space-y-1"><h3 className="font-extrabold text-industrial-navy text-sm">Paradas</h3>
            {d.parados.map((p: R) => <div key={p.id} className="flex flex-wrap gap-2 text-xs border-t border-slate-100 pt-1"><span>{fecha(p.fecha_parada)} → {p.fecha_salida ? fecha(p.fecha_salida) : 'sigue parada'}</span><b>{p.dias_parado} días</b><span>{p.tipo_dano} · {p.categoria}</span><span className="flex-1 text-slate-500">{p.observacion}</span><span>{fM(p.lucro_cesante)}</span></div>)}
            {!d.parados.length && <p className="text-xs text-slate-400">Sin paradas registradas.</p>}</div>
          <div className="tarjeta p-4 space-y-1"><h3 className="font-extrabold text-industrial-navy text-sm">Revisiones de cuadrilla</h3>
            {d.revisiones.map((r: R) => <div key={r.id} className="flex gap-2 text-xs border-t border-slate-100 pt-1"><span>{fechaHora(r.fecha_hora)}</span><Pildora tipo={r.resultado === 'lista' ? 'ok' : r.resultado === 'no_apta' ? 'mal' : 'alerta'}>{r.resultado.replace('_', ' ').toUpperCase()}</Pildora><span className="flex-1 text-slate-500">{r.observacion}</span><span>{r.por}</span></div>)}
            {!d.revisiones.length && <p className="text-xs text-slate-400">Sin revisiones.</p>}</div>
          <div className="tarjeta p-4 space-y-1"><h3 className="font-extrabold text-industrial-navy text-sm">Actas</h3>
            {d.actas.map((a: R) => <Link key={a.id} to={`/actas/ver/${a.tipo}/${a.id}`} className="flex gap-2 text-xs border-t border-slate-100 pt-1 hover:bg-slate-50"><b className="font-mono">{a.numero}</b><span>{fecha(a.fecha_hora)}</span><span>{a.tipo === 'entrega' ? 'Entrega a' : 'Recepción de'} {a.conductor}</span><span className="text-slate-500">{nombreMotivoActa(a.motivo)}</span></Link>)}
            {!d.actas.length && <p className="text-xs text-slate-400">Sin actas.</p>}</div>
          <div className="tarjeta p-4 space-y-1"><h3 className="font-extrabold text-industrial-navy text-sm">Historial de estados</h3>
            {d.estados.map((e: R, i: number) => <div key={i} className="flex gap-2 text-xs"><Pildora tipo={TONO_EST[e.estado] || 'neutro'}>{nombreEstadoVeh(e.estado)}</Pildora><span>{fecha(e.desde)} → {e.hasta ? fecha(e.hasta) : 'hoy'}</span></div>)}</div>
        </div>
      </div>
    </section>
  )
}

// ======================================================================= Tabla de parados
function Parados() {
  const toast = useToast()
  const { perfil, tiene } = useSesion()
  const edita = !!perfil && (['maestro', 'gerente', 'supervisor'].includes(perfil.rol) || tiene('actas'))
  const [lista, setLista] = useState<R[] | null>(null)
  const [tipos, setTipos] = useState<R[]>([])
  const [ver, setVer] = useState('parado')
  const [f, setF] = useState({ tipo: '', categoria: '', q: '' })
  const [ed, setEd] = useState<R | null>(null)
  const [hist, setHist] = useState<R | null>(null)
  const [reporte, setReporte] = useState(false)
  const [orden, setOrden] = useState('atraso')
  const hoy = hoyISO()
  const cargar = async () => { const r = await supabase.from('v_parados').select('*').eq('anulado', false).order('fecha_parada'); setLista((r.data || []) as R[]) }
  useEffect(() => { void cargar(); supabase.from('parados_tipos').select('*').eq('activo', true).order('orden').then(r => setTipos((r.data || []) as R[])) }, [])
  const vis = useMemo(() => (lista || []).filter(p => (ver === 'todos' || (ver === 'hoy' ? (p.fecha_parada === hoy || p.fecha_salida === hoy) : p.estado === ver)) && (!f.tipo || p.tipo_dano === f.tipo) && (!f.categoria || p.categoria === f.categoria)
    && (!f.q || norm(`${p.codigo} ${p.placa} ${p.responsable} ${p.observacion}`).includes(norm(f.q))))
    .sort((a, b) => orden === 'atraso' ? (b.atraso - a.atraso) || (b.dias_parado - a.dias_parado) : orden === 'dias' ? b.dias_parado - a.dias_parado : orden === 'lucro' ? Number(b.lucro_cesante) - Number(a.lucro_cesante) : String(a.fecha_parada).localeCompare(String(b.fecha_parada))), [lista, ver, f, hoy, orden])
  if (!lista) return <Cargando />
  const act = lista.filter(p => p.estado === 'parado')
  const lucro = act.reduce((a, p) => a + Number(p.lucro_cesante), 0)
  const atrasados = act.filter(p => p.atraso > 0)
  const entran = lista.filter(p => p.fecha_parada === hoy), salen = lista.filter(p => p.fecha_salida === hoy)
  const porTipo = tipos.map(t => [t.nombre, act.filter(p => p.tipo_dano === t.nombre).length] as const)
  const filasExcel = (l: R[]) => l.map(p => [p.area || '', p.tipo_dano, p.codigo, p.marca, p.turno === 'noche' ? 'TURNO NOCHE' : 'TURNO DÍA', fecha(p.fecha_parada), p.pronostico_inicial ? fecha(p.pronostico_inicial) : '', p.pronostico_actual ? fecha(p.pronostico_actual) : 'POR DEFINIR',
    p.dias_parado, p.dias_estandar, p.atraso, p.responsable || '', p.categoria || '', p.observacion || '', [p.repuestos_faltantes, p.compras_pendientes].filter(Boolean).join(' · '), p.estimacion == null ? '' : Number(p.estimacion), p.ultimo_seguimiento || '', p.taller_externo || '',
    Number(p.lucro_cesante), p.revision_jd_1 ? fecha(p.revision_jd_1) : '', p.revision_jd_2 ? fecha(p.revision_jd_2) : '', p.observacion_jd || '', p.ot_numero || ''])
  const CAB = ['AREA', 'TIPO DE DAÑO', 'UNIDAD', 'MARCA', 'TURNO DE PARA', 'FECHA PARA', 'PRONOSTICO DE SALIDA', 'PRONOSTICO ACTUAL', 'DIAS DE PARA', 'DIAS ESTANDAR', 'DIAS DE ATRASO', 'RESPONSABLE', 'CATEGORIA', 'OBSERVACION', 'REPUESTOS', 'ESTIMACION', 'SEGUIMIENTO', 'TALLER EXTERNO', 'LUCRO CESANTE', '1RA REVISION JD', '2DA REVISION JD', 'OBSERVACION JD', 'OT']
  const excel = () => {
    const s: Seccion[] = [{ titulo: 'Tabla de parados', cab: CAB, num: [8, 9, 10, 15, 18], filas: filasExcel(act.filter(p => !p.proyecto_lucro)) },
      { titulo: 'Proyecto lucro cesante', cab: CAB, num: [8, 9, 10, 15, 18], filas: filasExcel(act.filter(p => p.proyecto_lucro)) },
      { titulo: 'Entran hoy', cab: CAB, num: [8, 9, 10, 15, 18], filas: filasExcel(entran) }, { titulo: 'Salen hoy', cab: CAB, num: [8, 9, 10, 15, 18], filas: filasExcel(salen) }]
    exportarExcel(`tabla_parados_${hoy}`, 'TABLA DE PARADOS', fecha(hoy), [['Unidades paradas', act.length], ['Con atraso', atrasados.length], ['Lucro cesante acumulado', Math.round(lucro * 100) / 100], ['Entran hoy', entran.length], ['Salen hoy', salen.length]], s)
  }
  const imprimir = () => imprimirDocumento('Tabla de parados', fecha(hoy), `<p><b>${act.length}</b> unidades paradas · <b>${atrasados.length}</b> con atraso · lucro cesante acumulado <b>${fM(lucro)}</b></p>` +
    tablaHtml(['Unidad', 'Marca', 'Tipo', 'Categoría', 'Parada', 'Días', 'Atraso', 'Pronóstico', 'Responsable', 'Observación / repuestos', 'Lucro'], act.map(p => [`<b>${esc(p.codigo)}</b>`, esc(p.marca), esc(p.tipo_dano), esc(p.categoria || ''), fecha(p.fecha_parada), p.dias_parado,
      p.atraso > 0 ? `<b style="color:#b42318">+${p.atraso}</b>` : p.atraso, p.pronostico_actual ? fecha(p.pronostico_actual) : 'POR DEFINIR', esc(p.responsable || ''), esc([p.observacion, p.repuestos_faltantes, p.compras_pendientes].filter(Boolean).join(' · ')), fM(p.lucro_cesante)]), [5, 6, 10]), { horizontal: true })
  return (
    <div className="space-y-3">
      <div className="grid grid-cols-2 lg:grid-cols-5 gap-2">
        <Tarjeta k="Unidades paradas" v={act.length} s={porTipo.filter(x => x[1]).map(x => `${x[0]} ${x[1]}`).join(' · ')} tono="mal" />
        <Tarjeta k="Con atraso" v={atrasados.length} s="más días que el estándar" tono="alerta" />
        <Tarjeta k="Lucro cesante acumulado" v={fM(lucro)} s="días parado × valor por día" />
        <Tarjeta k="Días promedio parado" v={act.length ? fN(act.reduce((a, p) => a + p.dias_parado, 0) / act.length, 1) : '—'} />
        <Tarjeta k="Hoy" v={`+${entran.length} / −${salen.length}`} s="entran / salen" tono="azul" />
      </div>
      <div className="flex flex-wrap items-center gap-2">
        {edita && <button type="button" className="btn-rojo" onClick={() => setEd({})}><i className="fa-solid fa-plus" />Unidad parada</button>}
        <ChipsFiltro opciones={[['parado', `Paradas (${act.length})`], ['hoy', `Entran y salen hoy (${entran.length + salen.length})`], ['liberado', 'Liberadas'], ['todos', 'Todas']]} valor={ver} onChange={setVer} />
        <select className="campo-texto max-w-[11rem]" value={f.tipo} onChange={e => setF({ ...f, tipo: e.target.value })}><option value="">Todo tipo de daño</option>{tipos.map(t => <option key={t.id}>{t.nombre}</option>)}</select>
        <select className="campo-texto max-w-[11rem]" value={f.categoria} onChange={e => setF({ ...f, categoria: e.target.value })}><option value="">Toda categoría</option>{[...new Set(lista.map(p => p.categoria).filter(Boolean))].map(c => <option key={c}>{c}</option>)}</select>
        <input className="campo-texto max-w-[12rem]" placeholder="Buscar…" value={f.q} onChange={e => setF({ ...f, q: e.target.value })} />
        <select className="campo-texto max-w-[11rem]" aria-label="Ordenar" value={orden} onChange={e => setOrden(e.target.value)}>
          <option value="atraso">Más atraso primero</option><option value="dias">Más días parado</option><option value="lucro">Más lucro cesante</option><option value="fecha">Por fecha de parada</option></select>
        <span className="flex-1" />
        <button type="button" className="btn-rojo" data-reporte-gerencia onClick={() => setReporte(true)}><i className="fa-solid fa-image" />Reporte para gerencia</button>
        <button type="button" className="btn-gris" onClick={excel}><i className="fa-solid fa-file-excel" />Excel</button><button type="button" className="btn-gris" onClick={imprimir}><i className="fa-solid fa-print" />Imprimir</button>
      </div>
      {act.length > 0 && <div className="tarjeta p-3" data-resumen-tipos>
        <p className="text-[10px] font-black uppercase tracking-widest text-slate-400 mb-2">Paradas por tipo de daño <span className="normal-case font-semibold tracking-normal">· toque uno para filtrar · en rojo, las que tienen atraso</span></p>
        <div className="grid sm:grid-cols-2 lg:grid-cols-3 gap-x-6 gap-y-1.5">{porTipo.filter(x => x[1]).sort((a, b) => b[1] - a[1]).map(([n, c]) => { const at = act.filter(p => p.tipo_dano === n && p.atraso > 0).length; const max = Math.max(...porTipo.map(x => x[1]))
          return <button key={n} type="button" onClick={() => setF({ ...f, tipo: f.tipo === n ? '' : n })} className={'flex items-center gap-2 text-xs text-left rounded-lg px-1 ' + (f.tipo === n ? 'bg-blue-50 ring-1 ring-industrial-accent' : 'hover:bg-slate-50')}>
            <span className="w-32 truncate font-bold text-slate-700">{n}</span>
            <span className="flex-1 h-3 rounded-full bg-slate-100 relative overflow-hidden"><span className="absolute inset-y-0 left-0 bg-slate-400 rounded-full" style={{ width: `${c / max * 100}%` }} /><span className="absolute inset-y-0 left-0 bg-industrial-red rounded-full" style={{ width: `${at / max * 100}%` }} /></span>
            <span className="w-16 text-right font-extrabold">{c}{at ? <span className="text-industrial-red"> ({at})</span> : ''}</span></button> })}</div>
      </div>}
      <div className="tarjeta overflow-x-auto"><table className="w-full text-xs" data-parados>
        <thead className="bg-industrial-navy text-white text-[10px] uppercase sticky top-0 z-10"><tr><th className="p-2 text-left">Unidad</th><th className="p-2 text-left">Tipo · categoría</th><th className="p-2 text-left">Parada</th><th className="p-2 text-right">Días</th><th className="p-2 text-right">Atraso</th><th className="p-2 text-left">Pronóstico</th><th className="p-2 text-left">Responsable</th><th className="p-2 text-left">Observación · repuestos · seguimiento</th><th className="p-2 text-right">Lucro</th><th /></tr></thead>
        <tbody className="divide-y divide-slate-100">{vis.map(p => {
          const sem = p.estado !== 'parado' ? 'border-l-slate-300' : p.atraso > 0 ? 'border-l-industrial-red' : p.atraso >= -1 ? 'border-l-amber-400' : 'border-l-emerald-500'
          return <tr key={p.id} data-parado={p.codigo} className={'border-l-4 hover:bg-slate-50 ' + sem + (p.proyecto_lucro ? ' bg-amber-50/50' : p.atraso > 0 && p.estado === 'parado' ? ' bg-red-50/40' : '')}>
            <td className="p-2"><Link to={`/flota/${p.vehiculo_id}`} className="font-bold text-industrial-blue hover:underline">{p.codigo}</Link><div className="text-slate-400">{p.marca}</div>{p.proyecto_lucro && <Pildora tipo="alerta">LUCRO CESANTE</Pildora>}</td>
            <td className="p-2"><b>{p.tipo_dano}</b><div>{p.categoria}</div><div className="text-slate-400">{p.area}{p.turno === 'noche' ? ' · 🌙' : ''}</div></td>
            <td className="p-2">{fecha(p.fecha_parada)}{p.fecha_salida && <div className="text-emerald-700">salió {fecha(p.fecha_salida)}</div>}</td>
            <td className="p-2 text-right font-bold">{p.dias_parado}<div className="text-slate-400 font-normal">de {p.dias_estandar}</div>
              {p.estado === 'parado' && <div className="mt-1 ml-auto w-16 h-1.5 rounded-full bg-slate-200 overflow-hidden"><div className={'h-full rounded-full ' + (p.atraso > 0 ? 'bg-industrial-red' : p.atraso >= -1 ? 'bg-amber-400' : 'bg-emerald-500')} style={{ width: `${Math.min(100, p.dias_estandar ? p.dias_parado / p.dias_estandar * 100 : 100)}%` }} /></div>}</td>
            <td className="p-2 text-right">{p.atraso > 0 ? <span className="inline-block px-2 py-0.5 rounded-full bg-red-100 text-industrial-red font-extrabold">+{p.atraso}</span> : <span className="font-bold text-emerald-700">{p.atraso}</span>}</td>
            <td className="p-2">{p.pronostico_actual ? fecha(p.pronostico_actual) : <span className="text-industrial-red font-bold">POR DEFINIR</span>}{p.pronostico_inicial && p.pronostico_inicial !== p.pronostico_actual && <div className="text-slate-400 line-through">{fecha(p.pronostico_inicial)}</div>}</td>
            <td className="p-2">{p.responsable}{p.taller_externo && <div className="text-slate-500">Ext.: {p.taller_externo}</div>}</td>
            <td className="p-2 max-w-md">{p.observacion}{(p.repuestos_faltantes || p.compras_pendientes) && <div className="text-amber-700"><i className="fa-solid fa-box-open" /> {[p.repuestos_faltantes, p.compras_pendientes].filter(Boolean).join(' · ')}</div>}
              {p.ultimo_seguimiento && <div className="text-slate-500"><i className="fa-solid fa-clock-rotate-left" /> {p.ultimo_seguimiento} <span className="text-slate-400">({fecha(p.ultimo_seguimiento_en)})</span></div>}
              {p.observacion_jd && <div className="text-indigo-700"><b>JD:</b> {p.observacion_jd}</div>}{p.ot_numero && <Link className="text-industrial-blue underline" to={`/ot/${p.orden_trabajo_id}`}>{p.ot_numero}</Link>}</td>
            <td className="p-2 text-right">{fM(p.lucro_cesante)}</td>
            <td className="p-2 whitespace-nowrap space-x-1">{edita && p.estado === 'parado' && <><button type="button" className="btn-gris !py-0.5 !px-2" title="Editar" aria-label={`Editar ${p.codigo}`} onClick={() => setEd(p)}><i className="fa-solid fa-pen" /></button>
              <button type="button" className="btn-gris !py-0.5 !px-2" title="Seguimiento" onClick={() => setHist(p)}><i className="fa-solid fa-comment-dots" /></button>
              <button type="button" className="btn-rojo !py-0.5 !px-2" title="Sale de parados" aria-label={`Liberar ${p.codigo}`} onClick={async () => { const m = prompt(`¿${p.codigo} sale de parados? Comentario:`); if (m !== null) { try { await rpc('liberar_parado', { p_id: p.id, p_comentario: m, p_fecha: null }); toast(`${p.codigo} sale de parados`); await cargar() } catch (e) { toast('No se pudo', (e as Error).message, 'alerta') } } }}><i className="fa-solid fa-flag-checkered" /></button></>}
              {p.estado !== 'parado' && <button type="button" className="btn-gris !py-0.5 !px-2" title="Seguimiento" onClick={() => setHist(p)}><i className="fa-solid fa-clock-rotate-left" /></button>}</td></tr>
        })}{!vis.length && <tr><td colSpan={10} className="p-4 text-center text-slate-400">Sin unidades.</td></tr>}</tbody></table></div>
      <p className="text-[11px] text-slate-500">Borde rojo: pasó los días estándar · amarillo: está por cumplirlos · verde: a tiempo. Los repuestos pendientes de compras de la OT aparecen solos. Los días, el atraso y el lucro cesante se calculan solos.</p>
      {ed && <ModalParado inicial={ed} tipos={tipos} onCerrar={() => setEd(null)} onListo={async m => { toast(m); setEd(null); await cargar() }} />}
      {reporte && <ReporteParados datos={{ paradas: act, entran: entran.length, salen: salen.length, hoy }} onCerrar={() => setReporte(false)} />}
      {hist && <ModalSeguimiento p={hist} edita={edita && hist.estado === 'parado'} onCerrar={() => setHist(null)} onCambio={cargar} />}
    </div>
  )
}

function ModalParado({ inicial, tipos, onCerrar, onListo }: { inicial: R; tipos: R[]; onCerrar: () => void; onListo: (m: string) => Promise<void> }) {
  const msg = useMensaje()
  const [cat, setCat] = useState<Catalogos | null>(null)
  const [veh, setVeh] = useState<R>(null)
  const [areas, setAreas] = useState<string[]>([]), [cats, setCats] = useState<string[]>([])
  const s = (x: unknown) => x == null ? '' : String(x)
  const [v, setV] = useState({ tipo_id: inicial.tipo_id || tipos[0]?.id || '', area: s(inicial.area), categoria: s(inicial.categoria), turno: inicial.turno || 'dia', fecha_parada: s(inicial.fecha_parada) || hoyISO(),
    pronostico_inicial: s(inicial.pronostico_inicial), pronostico_actual: s(inicial.pronostico_actual), dias_estandar: s(inicial.dias_estandar), responsable: s(inicial.responsable), observacion: s(inicial.observacion),
    repuestos_faltantes: s(inicial.repuestos_faltantes), estimacion: s(inicial.estimacion), taller_externo: s(inicial.taller_externo), lucro_dia: inicial.id ? s(inicial.lucro_dia) : '', proyecto_lucro: !!inicial.proyecto_lucro,
    revision_jd_1: s(inicial.revision_jd_1), revision_jd_2: s(inicial.revision_jd_2), observacion_jd: s(inicial.observacion_jd), seguimiento: '' })
  useEffect(() => { cargarCatalogos().then(setCat); leerLista('area_parado').then(setAreas); leerLista('categoria_parado').then(setCats) }, [])
  const set = (k: keyof typeof v, x: unknown) => setV({ ...v, [k]: x })
  const t = (k: keyof typeof v, n: string, tipo = 'text') => <Campo etiqueta={n}><input aria-label={n} type={tipo} className="campo-texto" value={v[k] as string} onChange={e => set(k, e.target.value)} /></Campo>
  async function guardar() {
    try { await rpc('guardar_parado', { p: { id: inicial.id || null, vehiculo_id: veh?.id, ...v, dias_estandar: v.dias_estandar || null, estimacion: pNum(v.estimacion), lucro_dia: pNum(v.lucro_dia) } }); await onListo(inicial.id ? 'Parado actualizado' : 'Unidad en la tabla de parados') }
    catch (e) { msg.mal((e as Error).message) }
  }
  return (
    <Modal titulo={inicial.id ? `Parado · ${inicial.codigo}` : 'Unidad parada'} icono="fa-triangle-exclamation" ancho="max-w-3xl" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" onClick={() => void guardar()}>Guardar</button></>}>
      {!inicial.id && cat && <Campo etiqueta="Unidad"><BuscadorVehiculo cat={cat} valor={veh} onChange={setVeh} /></Campo>}
      <div className="grid sm:grid-cols-4 gap-3">
        <Campo etiqueta="Tipo de daño"><select aria-label="Tipo de daño" className="campo-texto" value={v.tipo_id} onChange={e => setV({ ...v, tipo_id: e.target.value, dias_estandar: inicial.id ? v.dias_estandar : String(tipos.find(x => x.id === e.target.value)?.dias_estandar || '') })}>{tipos.map(x => <option key={x.id} value={x.id}>{x.nombre}</option>)}</select></Campo>
        <Campo etiqueta="Categoría"><select aria-label="Categoría" className="campo-texto" value={v.categoria} onChange={e => set('categoria', e.target.value)}><option value="">—</option>{cats.map(x => <option key={x}>{x}</option>)}</select></Campo>
        <Campo etiqueta="Área"><select className="campo-texto" value={v.area} onChange={e => set('area', e.target.value)}><option value="">—</option>{areas.map(x => <option key={x}>{x}</option>)}</select></Campo>
        <Campo etiqueta="Turno de parada"><select className="campo-texto" value={v.turno} onChange={e => set('turno', e.target.value)}><option value="dia">☀ Día</option><option value="noche">🌙 Noche</option></select></Campo>
        {t('fecha_parada', 'Fecha de parada', 'date')}{t('pronostico_inicial', 'Pronóstico de salida', 'date')}{t('pronostico_actual', 'Pronóstico actual', 'date')}
        <Campo etiqueta="Días estándar"><input className="campo-texto" inputMode="numeric" placeholder={String(tipos.find(x => x.id === v.tipo_id)?.dias_estandar || '')} value={v.dias_estandar} onChange={e => set('dias_estandar', e.target.value)} /></Campo>
      </div>
      <div className="grid sm:grid-cols-3 gap-3">{t('responsable', 'Responsable')}{t('taller_externo', 'Taller externo / ubicación')}{t('estimacion', 'Estimación ($)')}</div>
      {t('observacion', 'Observación (qué tiene)')}{t('repuestos_faltantes', 'Repuestos que faltan')}
      <div className="grid sm:grid-cols-3 gap-3">{t('lucro_dia', 'Lucro cesante por día (vacío = parámetro)')}
        <label className="flex items-center gap-2 text-xs font-bold mt-5"><input type="checkbox" checked={v.proyecto_lucro} onChange={e => set('proyecto_lucro', e.target.checked)} />En proyecto de lucro cesante</label></div>
      {inicial.id && <div className="grid sm:grid-cols-3 gap-3 border-t border-slate-100 pt-2">{t('revision_jd_1', '1ra revisión del jefe', 'date')}{t('revision_jd_2', '2da revisión del jefe', 'date')}{t('observacion_jd', 'Observación del jefe')}</div>}
      {t('seguimiento', inicial.id ? 'Seguimiento de hoy (queda en la bitácora)' : 'Seguimiento inicial')}
      {msg.vista}
    </Modal>
  )
}

function ModalSeguimiento({ p, edita, onCerrar, onCambio }: { p: R; edita: boolean; onCerrar: () => void; onCambio: () => Promise<void> }) {
  const [l, setL] = useState<R[] | null>(null)
  const [t, setT] = useState('')
  const cargar = () => supabase.from('parados_seguimiento').select('*, usuarios:creado_por(nombre_completo)').eq('parado_id', p.id).order('fecha_hora', { ascending: false }).then(r => setL((r.data || []) as R[]))
  useEffect(() => { void cargar() }, [])
  return (
    <Modal titulo={`Seguimiento · ${p.codigo}`} icono="fa-clock-rotate-left" onCerrar={onCerrar}>
      {edita && <div className="flex gap-2"><input aria-label="Seguimiento" className="campo-texto" placeholder="Novedad de hoy…" value={t} onChange={e => setT(e.target.value)} />
        <button type="button" className="btn-rojo" disabled={!t.trim()} onClick={async () => { await rpc('seguimiento_parado', { p_id: p.id, p_texto: t }); setT(''); await cargar(); await onCambio() }}>Agregar</button></div>}
      <Fotos titulo="Fotos del parado" tabla="parados" registro={p.id} categoria="parado" carpeta={p.codigo} modulo="flota" puedeSubir={edita} />
      {!l ? <Cargando /> : <div className="space-y-1 max-h-[50vh] overflow-auto">{l.map(x => <div key={x.id} className={'text-xs border-l-4 pl-2 py-1 ' + (x.automatico ? 'border-slate-300 text-slate-500' : 'border-industrial-blue')}><span className="text-slate-400">{fechaHora(x.fecha_hora)} · {x.usuarios?.nombre_completo || ''}</span><div>{x.texto}</div></div>)}</div>}
    </Modal>
  )
}
