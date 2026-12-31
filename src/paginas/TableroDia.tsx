/* eslint-disable @typescript-eslint/no-explicit-any */
// Tablero de atención del día (para exponer a flota propia): se arma solo con las OT, los llamados a taller y la tabla de parados.
// Se actualiza cada minuto; se puede poner en pantalla completa en un televisor.
import { supabase } from '../lib/supabase'
import { useEffect, useState } from 'react'
import { cadaVisible } from '../lib/visible'
import { Link } from 'react-router-dom'
import { useSesion } from '../lib/sesion'
import { cargarCatalogos, type Catalogos } from '../lib/catalogos'
import { fecha, hoyISO, nombreEstado } from '../lib/formato'
import { rpc } from '../lib/personal'
import { leerLista, rentados } from '../lib/ot'
import { exportarExcel } from '../lib/tableros'
import { esc, imprimirDocumento, seccionHtml, tablaHtml } from '../lib/imprimir'
import { Aviso, Cargando, Modal, Pildora, useToast } from '../components/ui'
import BuscadorVehiculo from '../components/BuscadorVehiculo'
import { Camion, type ColorCamion } from '../components/TableroCamiones'

type R = any
const PROG: Record<string, [string, string]> = { programado: ['PROGRAMADO', 'bg-emerald-600'], fuera_programa: ['FUERA DE PROGRAMA', 'bg-amber-500'], unidad_parada: ['UNIDAD PARADA', 'bg-industrial-red'] }
const EST: Record<string, string> = { 'EN ATENCIÓN': 'bg-amber-100 text-amber-800', OPERATIVO: 'bg-emerald-100 text-emerald-800', PARADO: 'bg-red-100 text-industrial-red', 'EN VIAJE': 'bg-blue-100 text-blue-800' }
const hora = (t?: string | null) => t ? String(t).slice(11, 16) : ''
// 130: color del camioncito según el estado en el taller
const COLOR_EST: Record<string, ColorCamion> = { 'EN ATENCIÓN': 'azul', OPERATIVO: 'verde', PARADO: 'rojo', 'EN VIAJE': 'blanco' }

/** 130: una unidad como camioncito con su información al lado (OT, trabajos, técnicos, estado…). */
function TarjetaCamion({ f, n, rescate, rentado }: { f: R; n: number; rescate: boolean; rentado?: string }) {
  const av = Number(f.trabajos) ? Math.round(Number(f.terminados) / Number(f.trabajos) * 100) : 0
  return (
    <Link to={`/ot/${f.id}`} data-camion-dia={f.codigo} className={'flex gap-3 rounded-2xl border-2 p-3 bg-white hover:shadow-md transition-shadow ' + (rescate ? 'border-orange-400 bg-orange-50' : rentado ? 'border-violet-300 bg-violet-50' : f.inmovilizado || f.estado_taller === 'PARADO' ? 'border-red-300' : 'border-slate-200')}>
      <div className="w-28 md:w-32 shrink-0 text-center space-y-1">
        <Camion codigo={f.codigo || 'FAB'} color={COLOR_EST[f.estado_taller] || 'azul'} />
        <span className={'inline-block text-white text-[9px] font-bold rounded px-1.5 py-0.5 ' + PROG[f.programa][1]}>{PROG[f.programa][0]}</span>
        <p className="text-[10px] text-slate-500 font-mono">N° {n} · {f.turno === 'noche' ? '🌙' : '☀'} {hora(f.ingreso)}{f.de_dias_anteriores ? ` · ${fecha(f.ingreso)}` : ''}</p>
      </div>
      <div className="flex-1 min-w-0 space-y-1 text-xs">
        <div className="flex flex-wrap items-center gap-1.5">
          <b className="text-industrial-navy text-base">{f.codigo || 'Fabricación'}</b>
          <span className="font-mono text-[11px] bg-slate-100 border border-slate-200 rounded px-1.5">{f.numero}</span>
          <span className={'px-2 py-0.5 rounded-full text-[10px] font-extrabold ' + (EST[f.estado_taller] || 'bg-slate-100')}>{f.estado_taller}</span>
          {rescate && <span className="text-[10px] font-extrabold text-orange-700">RESCATE</span>}
          {rentado && <span className="text-[10px] font-extrabold text-violet-700">RENTADO · {rentado}</span>}
          {f.inmovilizado && <span className="text-[10px] font-extrabold text-industrial-red">INMOVILIZADO</span>}
        </div>
        <p className="text-slate-800 line-clamp-3" title={f.descripcion}><i className="fa-solid fa-screwdriver-wrench text-slate-400 mr-1" />{f.descripcion || 'Sin trabajos todavía'}</p>
        <p><i className="fa-solid fa-user-gear text-slate-400 mr-1" />{f.tecnicos ? <b>{f.tecnicos}</b> : <span className="text-amber-700 font-bold">Sin técnico asignado</span>}</p>
        <div className="flex items-center gap-2"><div className="flex-1 h-2 rounded-full bg-slate-200 overflow-hidden"><div className={'h-full ' + (av === 100 ? 'bg-emerald-500' : 'bg-industrial-blue')} style={{ width: `${av}%` }} /></div>
          <span className="text-[10px] text-slate-500 whitespace-nowrap">{f.terminados}/{f.trabajos} trabajos · {nombreEstado(f.estado)}</span></div>
        <p className="text-[11px] text-slate-600 flex flex-wrap gap-x-3">
          {f.locacion && <span><i className="fa-solid fa-location-dot mr-1" />{f.locacion}</span>}
          {f.salida ? <span className="text-emerald-700 font-bold"><i className="fa-solid fa-flag-checkered mr-1" />Salió {hora(f.salida)}</span> : f.compromiso && <span><i className="fa-regular fa-clock mr-1" />Compromiso {hora(f.compromiso)}</span>}
          {f.prioridad_flota && <span className="font-bold text-industrial-red"><i className="fa-solid fa-star mr-1" />{f.prioridad_flota}</span>}
        </p>
        {f.observacion_tablero && <p className="text-[11px] bg-amber-50 border border-amber-200 rounded px-1.5 py-0.5"><i className="fa-solid fa-comment mr-1 text-amber-600" />{f.observacion_tablero}</p>}
      </div>
    </Link>
  )
}

export default function TableroDia() {
  const toast = useToast()
  const { perfil } = useSesion()
  const jefe = !!perfil && ['maestro', 'gerente', 'supervisor'].includes(perfil.rol)
  const [dia, setDia] = useState(hoyISO())
  const [turno, setTurno] = useState<'todos' | 'dia' | 'noche'>('todos')
  // 130: ver como camioncitos (por defecto) o como tabla; se recuerda en el equipo
  const [vista, setVistaE] = useState<'camiones' | 'tabla'>(() => { try { return localStorage.getItem('tablero_dia_vista') === 'tabla' ? 'tabla' : 'camiones' } catch { return 'camiones' } })
  const setVista = (v: 'camiones' | 'tabla') => { setVistaE(v); try { localStorage.setItem('tablero_dia_vista', v) } catch { /* */ } }
  const [d, setD] = useState<R | null>(null)
  const [error, setError] = useState('')
  const [locs, setLocs] = useState<string[]>([]), [prios, setPrios] = useState<string[]>([])
  const [llamar, setLlamar] = useState(false)
  const [act, setAct] = useState(new Date())
  const cargar = () => rpc('tablero_dia', { p_fecha: dia }).then(x => { setD(x); setAct(new Date()) }).catch(e => setError((e as Error).message))
  useEffect(() => { void cargar(); return cadaVisible(() => void cargar(), 60000) }, [dia]) // 107: solo a la vista
  const [rent, setRent] = useState<Map<string, string>>(new Map())
  // 089: OT de rescate en naranja (como los rentados en violeta)
  const [resc, setResc] = useState<Set<string>>(new Set())
  useEffect(() => {
    const ids = ((d?.filas || []) as R[]).map(f => f.id).filter(Boolean)
    if (!ids.length) return
    void supabase.from('ordenes_trabajo').select('id').eq('motivo_ingreso', 'rescate').in('id', ids).then(r => setResc(new Set((r.data || []).map((x: R) => x.id))))
  }, [d])
  useEffect(() => { leerLista('locacion_taller').then(setLocs); leerLista('prioridad_flota').then(setPrios); rentados().then(setRent).catch(() => undefined) }, [])
  if (error) return <Aviso tipo="mal">{error}</Aviso>
  if (!d) return <Cargando />
  const filas = (d.filas as R[]).filter(f => turno === 'todos' || f.turno === turno)
  const poner = async (f: R, c: R) => { try { await rpc('datos_tablero_ot', { p_ot: f.id, p: c }); await cargar() } catch (e) { toast('No se pudo', (e as Error).message, 'alerta') } }
  const pantalla = () => { const el = document.getElementById('tablero-dia'); if (el?.requestFullscreen) void el.requestFullscreen() }
  const cab = ['Programa', 'Hora ingreso', 'Turno', 'N°', 'Unidad', 'Descripción de trabajos', 'Locación', 'Técnico asignado', 'Estado taller', 'Hora salida', 'Observaciones', 'Prioridad flota propia', 'OT']
  const fx = filas.map((f, i) => [PROG[f.programa][0], hora(f.ingreso) + (f.de_dias_anteriores ? ` (${fecha(f.ingreso)})` : ''), f.turno === 'noche' ? 'NOCHE' : 'DÍA', i + 1, f.codigo || 'Fabricación', f.descripcion, f.locacion, f.tecnicos || '', f.estado_taller,
    f.salida ? hora(f.salida) : f.compromiso ? `Comp. ${hora(f.compromiso)}` : '', f.observacion_tablero || '', f.prioridad_flota || '', f.numero])
  const excel = () => exportarExcel(`atencion_dia_${dia}`, 'ATENCIÓN DEL DÍA', fecha(dia), [['Ingresos del día', d.ingresos_hoy], ['En atención', d.en_atencion], ['Atendidas (entregadas)', d.atendidas_hoy], ['Unidades paradas', d.parados_total], ['Llamados pendientes', d.llamados_pendientes]],
    [{ titulo: 'Atención del día', cab, num: [3], filas: fx }, { titulo: 'Llamados', cab: ['Unidad', 'Trabajo', 'Llamados', 'Último llamado'], filas: d.llamados.map((l: R) => [l.codigo, l.descripcion || '', l.llamados, hora(l.ultimo_llamado)]) },
      { titulo: 'Unidades paradas', cab: ['Unidad', 'Tipo', 'Categoría', 'Días', 'Atraso', 'Responsable', 'Observación', 'Repuestos que faltan'], num: [3, 4], filas: d.parados.map((p: R) => [p.codigo, p.tipo_dano, p.categoria || '', p.dias_parado, p.atraso, p.responsable || '', p.observacion || '', [p.repuestos_faltantes, p.compras_pendientes].filter(Boolean).join(' · ')]) }])
  const imprimir = () => imprimirDocumento('Atención del día', fecha(dia), seccionHtml('Atención del día', tablaHtml(cab.slice(0, 12), fx.map(f => f.slice(0, 12).map(x => esc(x))), [3]))
    + seccionHtml('Llamados pendientes', tablaHtml(['Unidad', 'Trabajo', 'Llamados'], d.llamados.map((l: R) => [esc(l.codigo), esc(l.descripcion || ''), `${l.llamados}° llamado`])))
    + seccionHtml('Unidades paradas', tablaHtml(['Unidad', 'Tipo', 'Días', 'Observación', 'Repuestos que faltan'], d.parados.map((p: R) => [esc(p.codigo), esc(p.tipo_dano), p.dias_parado, esc(p.observacion || ''), esc([p.repuestos_faltantes, p.compras_pendientes].filter(Boolean).join(' · '))]))), { horizontal: true })
  const tiposParado = [...new Set((d.parados as R[]).map(p => p.tipo_dano))]
  return (
    <section id="tablero-dia" className="space-y-4 bg-slate-100 p-1 min-h-full overflow-auto">
      <div className="bg-marca-azul text-white rounded-2xl px-4 py-3 flex flex-wrap items-center gap-3 border-b-4 border-industrial-red">
        <img src="/logo-blanco-marca.png" alt="Distrilógico" className="h-6" />
        <h1 className="text-lg md:text-xl font-extrabold tracking-tight">ATENCIÓN DEL DÍA · TALLER</h1>
        <input type="date" aria-label="Día" className="bg-white/10 border border-white/30 rounded-xl px-2 py-1 text-sm" value={dia} onChange={e => e.target.value && setDia(e.target.value)} />
        <div className="flex bg-white/10 rounded-xl p-0.5">{([['todos', 'Todos'], ['dia', '☀ Día'], ['noche', '🌙 Noche']] as const).map(([k, n]) => <button key={k} type="button" onClick={() => setTurno(k)} className={'px-3 py-1 rounded-lg text-xs font-bold ' + (turno === k ? 'bg-white text-industrial-navy' : '')}>{n}</button>)}</div>
        <div className="flex bg-white/10 rounded-xl p-0.5" data-vista-dia>{([['camiones', 'fa-truck', 'Camioncitos'], ['tabla', 'fa-table', 'Tabla']] as const).map(([k, ic, n]) => <button key={k} type="button" data-vista={k} onClick={() => setVista(k)} className={'px-3 py-1 rounded-lg text-xs font-bold ' + (vista === k ? 'bg-white text-industrial-navy' : '')}><i className={`fa-solid ${ic} mr-1`} />{n}</button>)}</div>
        <span className="flex-1" /><span className="text-xs text-slate-200">Actualizado {act.toLocaleTimeString('es-EC', { hour: '2-digit', minute: '2-digit' })} · se actualiza solo cada minuto</span>
        <button type="button" className="bg-white/10 hover:bg-white/20 px-3 py-1.5 rounded-xl text-xs font-bold" onClick={pantalla}><i className="fa-solid fa-expand" /> Pantalla completa</button>
        <button type="button" className="bg-white/10 hover:bg-white/20 px-3 py-1.5 rounded-xl text-xs font-bold" onClick={excel}><i className="fa-solid fa-file-excel" /></button>
        <button type="button" className="bg-white/10 hover:bg-white/20 px-3 py-1.5 rounded-xl text-xs font-bold" onClick={imprimir}><i className="fa-solid fa-print" /></button>
      </div>
      <div className="grid grid-cols-2 md:grid-cols-5 gap-2" data-kpis-dia>
        {[['Ingresos del día', d.ingresos_hoy, 'text-industrial-navy'], ['En atención', d.en_atencion, 'text-amber-600'], ['Atendidas hoy', d.atendidas_hoy, 'text-emerald-600'], ['Unidades paradas', d.parados_total, 'text-industrial-red'], ['Disponibles para asignar', d.disponibles, 'text-industrial-blue']].map(([k, v, c]) =>
          <div key={k as string} className="bg-white rounded-2xl p-3 border border-slate-200 text-center"><p className="text-[11px] uppercase font-bold text-slate-500">{k}</p><p className={'text-4xl font-black ' + c}>{v}</p></div>)}
      </div>
      {vista === 'camiones' && <div data-camiones-dia>
        <div className="flex flex-wrap gap-3 text-[11px] text-slate-600 mb-2 px-1">{Object.entries(COLOR_EST).map(([e, c]) => <span key={e} className="flex items-center gap-1"><span className="w-7"><Camion codigo="" color={c} /></span>{e}</span>)}
          {jefe && <span className="text-slate-400">· Para cambiar programa, locación, observación o prioridad use la vista Tabla.</span>}</div>
        <div className="grid md:grid-cols-2 2xl:grid-cols-3 gap-3">{filas.map((f, i) => <TarjetaCamion key={f.id} f={f} n={i + 1} rescate={resc.has(f.id)} rentado={rent.has(f.codigo) ? (rent.get(f.codigo) || 'cliente') : undefined} />)}</div>
        {!filas.length && <p className="bg-white rounded-2xl border border-slate-200 p-6 text-center text-slate-400 text-sm">Sin unidades en atención.</p>}
      </div>}
      {vista === 'tabla' && <div className="bg-white rounded-2xl border border-slate-200 overflow-x-auto">
        <table className="w-full text-xs md:text-sm" data-tablero-dia>
          <thead className="bg-industrial-navy text-white text-[10px] md:text-xs uppercase"><tr><th className="p-2 text-left">Programa</th><th className="p-2">Ingreso</th><th className="p-2">N°</th><th className="p-2 text-left">Unidad</th><th className="p-2 text-left">Descripción de trabajos</th><th className="p-2 text-left">Locación</th><th className="p-2 text-left">Técnico</th><th className="p-2">Estado taller</th><th className="p-2">Salida</th><th className="p-2 text-left">Observaciones</th><th className="p-2 text-left">Prioridad flota</th></tr></thead>
          <tbody className="divide-y divide-slate-100">{filas.map((f, i) => <tr key={f.id} data-fila-ot={f.codigo} className={resc.has(f.id) ? 'bg-orange-100/80' : rent.has(f.codigo) ? 'bg-violet-100/70' : f.inmovilizado ? 'bg-red-50/60' : ''}>
            <td className="p-2">{jefe ? <select aria-label={`Programa ${f.codigo}`} className={'text-white text-[10px] font-bold rounded px-1 py-0.5 ' + PROG[f.programa][1]} value={f.programa} onChange={e => void poner(f, { programa: e.target.value })}>{Object.entries(PROG).map(([k, [n]]) => <option key={k} value={k} className="bg-white text-black">{n}</option>)}</select>
              : <span className={'text-white text-[10px] font-bold rounded px-1.5 py-0.5 ' + PROG[f.programa][1]}>{PROG[f.programa][0]}</span>}</td>
            <td className="p-2 text-center font-mono">{hora(f.ingreso)}{f.de_dias_anteriores && <div className="text-[10px] text-slate-400">{fecha(f.ingreso)}</div>}<div className="text-[10px]">{f.turno === 'noche' ? '🌙' : '☀'}</div></td>
            <td className="p-2 text-center font-bold">{i + 1}</td>
            <td className="p-2"><Link to={`/ot/${f.id}`} className="font-black text-base text-industrial-navy hover:underline">{f.codigo || 'FABRIC.'}</Link><div className="text-[10px] text-slate-400">{f.numero}</div>{resc.has(f.id) && <div className="text-[10px] font-extrabold text-orange-700" data-rescate-ot>RESCATE</div>}{rent.has(f.codigo) && <div className="text-[10px] font-extrabold text-violet-700" data-rentado>RENTADO{rent.get(f.codigo) ? ' · ' + rent.get(f.codigo) : ''}</div>}</td>
            <td className="p-2 max-w-xs">{f.descripcion}<div className="text-[10px] text-slate-400">{f.terminados}/{f.trabajos} trabajos · {nombreEstado(f.estado)}</div></td>
            <td className="p-2">{jefe ? <select aria-label={`Locación ${f.codigo}`} className="border border-slate-200 rounded px-1 py-0.5 text-xs" value={f.locacion} onChange={e => void poner(f, { locacion: e.target.value })}>{[...new Set([f.locacion, ...locs])].map(l => <option key={l}>{l}</option>)}</select> : f.locacion}</td>
            <td className="p-2">{f.tecnicos || <span className="text-slate-400">sin asignar</span>}</td>
            <td className="p-2 text-center"><span className={'px-2 py-1 rounded-full text-[10px] font-extrabold ' + (EST[f.estado_taller] || '')}>{f.estado_taller}</span></td>
            <td className="p-2 text-center font-mono">{f.salida ? hora(f.salida) : f.compromiso ? <span className="text-slate-500">comp. {hora(f.compromiso)}</span> : ''}</td>
            <td className="p-2">{jefe ? <input aria-label={`Observación ${f.codigo}`} className="border border-slate-200 rounded px-1 py-0.5 text-xs w-full min-w-[8rem]" defaultValue={f.observacion_tablero || ''} onBlur={e => { if (e.target.value !== (f.observacion_tablero || '')) void poner(f, { observacion_tablero: e.target.value }) }} /> : f.observacion_tablero}</td>
            <td className="p-2">{jefe ? <select className="border border-slate-200 rounded px-1 py-0.5 text-xs" value={f.prioridad_flota || ''} onChange={e => void poner(f, { prioridad_flota: e.target.value })}><option value="">—</option>{prios.map(p => <option key={p}>{p}</option>)}</select> : f.prioridad_flota}</td>
          </tr>)}{!filas.length && <tr><td colSpan={11} className="p-6 text-center text-slate-400">Sin unidades en atención.</td></tr>}</tbody>
        </table>
      </div>}
      <div className="grid lg:grid-cols-3 gap-3">
        <div className="bg-white rounded-2xl border border-slate-200 p-3 space-y-2"><div className="flex items-center"><h3 className="font-extrabold text-industrial-navy text-sm flex-1">Unidades llamadas que no llegan</h3>{jefe && <button type="button" className="btn-gris !py-1" onClick={() => setLlamar(true)}><i className="fa-solid fa-phone" />Llamado</button>}</div>
          {d.llamados.map((l: R) => <div key={l.id} className="flex items-center gap-2 text-xs border-t border-slate-100 pt-1" data-llamado={l.codigo}><b className="text-base">{l.codigo}</b><span className="flex-1 text-slate-500">{l.descripcion}</span>
            <Pildora tipo={l.llamados > 1 ? 'mal' : 'alerta'}>{l.llamados}° LLAMADO</Pildora>
            {jefe && <><button type="button" className="btn-gris !py-0.5 !px-2" title="Otro llamado" onClick={async () => { await rpc('registrar_llamado', { p_vehiculo: (await idVehiculo(l.codigo)), p_descripcion: null }); await cargar() }}>+1</button>
              <button type="button" className="btn-gris !py-0.5 !px-2" title="Cancelar" onClick={async () => { await rpc('cerrar_llamado', { p_id: l.id, p_estado: 'cancelado', p_observacion: null }); await cargar() }}><i className="fa-solid fa-xmark" /></button></>}</div>)}
          {!d.llamados.length && <p className="text-xs text-slate-400">Sin llamados pendientes. Al abrir la OT de una unidad llamada, sale sola de esta lista.</p>}</div>
        <div className="bg-white rounded-2xl border border-slate-200 p-3 space-y-2 lg:col-span-2"><div className="flex items-center"><h3 className="font-extrabold text-industrial-navy text-sm flex-1">Unidades paradas y repuestos que faltan</h3><Link to="/flota/v/parados" className="text-xs text-industrial-blue underline">Tabla de parados</Link></div>
          {tiposParado.map(t => <div key={t}><p className="text-[10px] font-extrabold uppercase text-slate-500">{t}</p>
            {(d.parados as R[]).filter(p => p.tipo_dano === t).map(p => <div key={p.id} className="flex flex-wrap gap-2 text-xs border-t border-slate-100 py-1"><b className="w-16">{p.codigo}</b><span className={p.atraso > 0 ? 'text-industrial-red font-bold' : ''}>{p.dias_parado} días{p.atraso > 0 ? ` (+${p.atraso})` : ''}</span>
              <span className="flex-1">{p.observacion}</span>{(p.repuestos_faltantes || p.compras_pendientes) && <span className="text-amber-700"><i className="fa-solid fa-box-open" /> {[p.repuestos_faltantes, p.compras_pendientes].filter(Boolean).join(' · ')}</span>}</div>)}</div>)}
          {!d.parados.length && <p className="text-xs text-slate-400">No hay unidades paradas.</p>}</div>
      </div>
      {llamar && <ModalLlamado onCerrar={() => setLlamar(false)} onListo={async () => { setLlamar(false); await cargar() }} />}
    </section>
  )
}

let catCache: Catalogos | null = null
async function idVehiculo(codigo: string) { catCache = catCache || await cargarCatalogos(); return catCache.vehiculos.find(v => v.codigo === codigo)?.id }

function ModalLlamado({ onCerrar, onListo }: { onCerrar: () => void; onListo: () => Promise<void> }) {
  const toast = useToast()
  const [cat, setCat] = useState<Catalogos | null>(null)
  const [veh, setVeh] = useState<R>(null)
  const [t, setT] = useState('')
  useEffect(() => { cargarCatalogos().then(setCat) }, [])
  return (
    <Modal titulo="Unidad llamada a taller" icono="fa-phone" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" disabled={!veh} onClick={async () => { const r = await rpc('registrar_llamado', { p_vehiculo: veh.id, p_descripcion: t }) as R; toast(`${veh.codigo}: ${r.llamados}° llamado`); await onListo() }}>Registrar llamado</button></>}>
      {cat ? <BuscadorVehiculo cat={cat} valor={veh} onChange={setVeh} /> : <Cargando />}
      <input aria-label="Trabajo a realizar" className="campo-texto" placeholder="Para qué se llama (ej. revisión de frenos)" value={t} onChange={e => setT(e.target.value)} />
    </Modal>
  )
}
