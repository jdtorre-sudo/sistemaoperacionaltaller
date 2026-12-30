/* eslint-disable @typescript-eslint/no-explicit-any */
// Tableros y reportes (sección 9): taller, producción por técnico, mecánica, soldadura, bodega y clientes.
import { useEffect, useMemo, useState } from 'react'
import { Link, Navigate, useNavigate, useParams } from 'react-router-dom'
import { useSesion } from '../lib/sesion'
import { cargarCatalogos, type Catalogos } from '../lib/catalogos'
import { fecha, nombreEstado, nombreTaller, hm } from '../lib/formato'
import { fM, fN } from '../lib/inventario'
import { cargarFoto, prevData, SIS, SISN, type Foto } from '../lib/motor'
import { exportarExcel, exportarPDF, leer, type Kpi, type Seccion } from '../lib/tableros'
import { Aviso, Cargando, Pildora, TituloSeccion } from '../components/ui'
import { Tarjeta } from '../components/TablaKardex'
import { BarraH, BotonesExportar, usePeriodo } from '../components/Tableros'
import { CtxInventario } from './Inventarios'
import Resumen from './inventario/Resumen'
import { HistorialTecnico, ProduccionTecnico } from './Produccion'
import ReporteProduccion from '../components/ReporteProduccion'
import Autocompletar, { opcionesPersonas } from '../components/Autocompletar'
import { BotonDescarte, type Reingreso } from '../components/ot/Reingreso'
import { Leyenda, Personita, RejillaPersonas, colorSemaforo, useFotosPerfil } from '../components/Personitas'

type R = any
const PESTANAS = [
  { k: 'taller', n: 'Taller', icono: 'fa-warehouse' }, { k: 'produccion', n: 'Producción por técnico', icono: 'fa-user-gear' },
  { k: 'mecanica', n: 'Mecánica', icono: 'fa-screwdriver-wrench' }, { k: 'soldadura', n: 'Soldadura', icono: 'fa-fire-flame-curved' },
  { k: 'reingresos', n: 'Reingresos', icono: 'fa-rotate-left' },
  { k: 'bodega', n: 'Bodega', icono: 'fa-boxes-stacked' }, { k: 'clientes', n: 'Clientes', icono: 'fa-handshake' }
]
const pct = (v: unknown) => v == null ? '—' : fN(v as number, 1) + '%'
const dinero = (v: unknown) => v == null ? '—' : fM(v as number)

export default function Tableros() {
  const { pestana } = useParams()
  const nav = useNavigate()
  const { perfil } = useSesion()
  const [cat, setCat] = useState<Catalogos | null>(null)
  useEffect(() => { cargarCatalogos().then(setCat).catch(() => undefined) }, [])
  if (!perfil || !['maestro', 'gerente', 'supervisor'].includes(perfil.rol)) return <Aviso tipo="alerta">Los tableros son para el supervisor y el maestro.</Aviso>
  const actual = PESTANAS.find(p => p.k === pestana)
  if (!actual) return <Navigate to="/tableros/taller" replace />
  const corte = Number(cat?.config.periodo_produccion_dia_corte) || 24
  return (
    <section className="space-y-5">
      <TituloSeccion icono="fa-chart-pie" titulo="Tableros y reportes" subtitulo="Indicadores del taller por período. Todo se exporta a Excel y PDF." />
      <div className="bg-slate-100 p-1.5 rounded-2xl border border-slate-200 flex flex-nowrap sm:flex-wrap gap-1 overflow-x-auto custom-scrollbar">
        {PESTANAS.map(p => (
          <button key={p.k} onClick={() => nav(`/tableros/${p.k}`)} className={'py-2 px-3 rounded-xl text-xs font-bold transition flex items-center gap-1.5 whitespace-nowrap shrink-0 ' + (p.k === actual.k ? 'bg-industrial-navy text-white shadow-md' : 'text-slate-600 hover:bg-white')}>
            <i className={`fa-solid ${p.icono}`} />{p.n}
          </button>
        ))}
      </div>
      {!cat ? <Cargando /> : <div key={actual.k}>
        {actual.k === 'taller' && <TabTaller corte={corte} />}
        {actual.k === 'produccion' && <TabProduccion cat={cat} corte={corte} />}
        {actual.k === 'mecanica' && <TabMecanica corte={corte} />}
        {actual.k === 'soldadura' && <TabSoldadura corte={corte} />}
        {actual.k === 'reingresos' && <TabReingresos corte={corte} />}
        {actual.k === 'bodega' && <TabBodega />}
        {actual.k === 'clientes' && <TabClientes corte={corte} />}
      </div>}
    </section>
  )
}

/** Lee un tablero del período y vuelve a leer al cambiarlo. */
function useTablero(fn: string, desde: string, hasta: string) {
  const [d, setD] = useState<R | null>(null)
  const [error, setError] = useState('')
  useEffect(() => { setD(null); setError(''); leer(fn, { p_desde: desde, p_hasta: hasta }).then(setD).catch(e => setError((e as Error).message)) }, [fn, desde, hasta])
  return { d, error }
}
function Cabecera({ per, onExcel, onPdf, listo }: { per: { vista: JSX.Element }; onExcel: () => void; onPdf: () => void; listo: boolean }) {
  return <div className="flex flex-wrap items-center justify-between gap-2">{per.vista}<BotonesExportar deshabilitado={!listo} excel={onExcel} pdf={onPdf} /></div>
}
const Panel = ({ titulo, children, extra }: { titulo: string; children: React.ReactNode; extra?: React.ReactNode }) => (
  <div className="tarjeta p-4 space-y-3"><div className="flex items-center gap-2"><h3 className="font-extrabold text-industrial-navy text-sm">{titulo}</h3><span className="flex-1" />{extra}</div>{children}</div>
)
function Tabla({ s, render }: { s: Seccion; render?: (fila: unknown[], i: number) => React.ReactNode[] }) {
  return (
    <div className="overflow-x-auto"><table className="w-full text-xs">
      <thead className="bg-slate-50 text-[10px] uppercase text-slate-500"><tr>{s.cab.map((h, i) => <th key={i} className={'p-2 ' + (s.num?.includes(i) ? 'text-right' : 'text-left')}>{h}</th>)}</tr></thead>
      <tbody className="divide-y divide-slate-100">
        {s.filas.map((f, j) => <tr key={j}>{(render ? render(f, j) : f.map(c => typeof c === 'number' ? fN(c) : String(c ?? ''))).map((c, i) => <td key={i} className={'p-2 ' + (s.num?.includes(i) ? 'text-right' : '')}>{typeof f[i] === 'number' && /hora|\(h\)/i.test(s.cab[i]) ? hm(f[i] as number) : c}</td>)}</tr>)}
        {!s.filas.length && <tr><td colSpan={s.cab.length} className="p-3 text-center text-slate-400">Sin datos en el período.</td></tr>}
      </tbody>
    </table></div>
  )
}
function useExport(titulo: string, archivo: string) {
  const { perfil } = useSesion()
  return {
    excel: (label: string, kpis: Kpi[], sec: Seccion[]) => exportarExcel(archivo, titulo.toUpperCase(), label, kpis, sec),
    pdf: (label: string, kpis: Kpi[], sec: Seccion[]) => exportarPDF(titulo, label, kpis, sec, perfil?.nombre_completo)
  }
}

// ======================================================================= Taller
function TabTaller({ corte }: { corte: number }) {
  const per = usePeriodo('periodo', corte)
  const { d, error } = useTablero('tablero_taller', per.desde, per.hasta)
  const ex = useExport('Tablero del taller', `tablero_taller_${per.desde}`)
  const datos = useMemo(() => {
    if (!d) return null
    const ret = d.retrabajos.length, term = Number(d.terminados_periodo)
    const kpis: Kpi[] = [['OT abiertas', d.abiertas], ['Inmovilizadas', d.inmovilizadas], ['OT atrasadas', d.atrasadas.length],
      ['Horas de vehículo parado (abiertas inmovilizadas)', Number(d.parado_abiertas_h)], ['Promedio de horas parado (entregadas)', d.parado_promedio_h == null ? '—' : Number(d.parado_promedio_h)],
      ['OT abiertas en el período', d.ot_periodo], ['OT entregadas en el período', d.entregadas], ['Cumplimiento de fecha', pct(d.cumplimiento)],
      ['% de hallazgos', pct(d.pct_hallazgos)], ['Trabajos no realizados', d.no_realizados.length], ['Retrabajos', `${ret} de ${term} (${term ? fN(ret / term * 100, 1) : '0'}%)`]]
    const sec: Seccion[] = [
      { titulo: 'OT atrasadas', cab: ['OT', 'Vehículo', 'Estado', 'Apertura', 'Compromiso', 'Días de atraso', 'Inmovilizado'], num: [5],
        filas: d.atrasadas.map((o: R) => [o.numero, o.vehiculo || '', nombreEstado(o.estado), fecha(o.apertura), fecha(o.compromiso), o.dias_atraso, o.inmovilizado ? 'Sí' : 'No']) },
      { titulo: 'Trabajos por taller', cab: ['Taller', 'Trabajos', 'Del chofer', 'Hallazgos', 'Preventivos', '% hallazgos', 'Terminados', 'Horas estándar', 'No realizados'], num: [1, 2, 3, 4, 5, 6, 7, 8],
        filas: Object.entries(d.por_taller).map(([t, x]: [string, any]) => [nombreTaller(t), x.trabajos, x.chofer, x.hallazgo, x.preventivo, x.pct_hallazgos == null ? '' : Number(x.pct_hallazgos), x.terminados, Number(x.horas), x.no_realizado]) },
      { titulo: 'Trabajos no realizados', cab: ['OT', 'Vehículo', 'Taller', 'Trabajo', 'Motivo', 'Detalle'],
        filas: d.no_realizados.map((x: R) => [x.numero, x.vehiculo || '', nombreTaller(x.taller), x.trabajo, x.motivo || '', x.detalle || '']) },
      { titulo: 'Retrabajos', cab: ['Fecha', 'OT', 'Vehículo', 'Taller', 'Trabajo', 'OT anterior', 'Fecha anterior'],
        filas: d.retrabajos.map((x: R) => [fecha(x.fecha), x.numero, x.vehiculo, nombreTaller(x.taller), x.intervencion_nombre, x.ot_anterior, fecha(x.fecha_anterior)]) },
      { titulo: 'OT abiertas por estado', cab: ['Estado', 'OT'], num: [1], filas: Object.entries(d.abiertas_estado).map(([k, v]) => [nombreEstado(k), v as number]) }
    ]
    return { kpis, sec }
  }, [d])
  if (error) return <Aviso tipo="alerta">{error}</Aviso>
  return (
    <div className="space-y-4">
      <Cabecera per={per} listo={!!datos} onExcel={() => ex.excel(per.label, datos!.kpis, datos!.sec)} onPdf={() => ex.pdf(per.label, datos!.kpis, datos!.sec)} />
      {!d || !datos ? <Cargando /> : <>
        <div className="grid grid-cols-2 md:grid-cols-3 xl:grid-cols-6 gap-2">
          <Tarjeta k="OT abiertas" v={d.abiertas} s={`${d.inmovilizadas} inmovilizadas`} tono="azul" />
          <Tarjeta k="OT atrasadas" v={d.atrasadas.length} s="pasada la fecha de compromiso" tono={d.atrasadas.length ? 'mal' : 'ok'} />
          <Tarjeta k="Vehículo parado" v={hm(d.parado_abiertas_h) + ' h'} s={`promedio entregadas: ${d.parado_promedio_h == null ? '—' : hm(d.parado_promedio_h) + ' h'}`} tono="alerta" />
          <Tarjeta k="Cumplimiento de fecha" v={pct(d.cumplimiento)} s={`${d.a_tiempo} de ${d.entregadas} entregadas a tiempo`} tono="ok" />
          <Tarjeta k="% de hallazgos" v={pct(d.pct_hallazgos)} s={`de ${d.trabajos} trabajos de OT del período`} />
          <Tarjeta k="Retrabajo" v={d.retrabajos.length} s={`mismo trabajo en ${d.dias_retrabajo} días · ${d.no_realizados.length} no realizados`} tono={d.retrabajos.length ? 'mal' : 'ok'} />
        </div>
        <div className="grid lg:grid-cols-2 gap-4">
          <Panel titulo="OT atrasadas"><Tabla s={datos.sec[0]} render={(f, i) => [<Link key="l" className="text-industrial-blue font-bold hover:underline" to={`/ot/${d.atrasadas[i].id}`}>{f[0] as string}</Link>, ...f.slice(1).map(x => String(x))]} /></Panel>
          <Panel titulo="Trabajos por taller"><Tabla s={datos.sec[1]} /></Panel>
          <Panel titulo="Trabajos no realizados"><Tabla s={datos.sec[2]} /></Panel>
          <Panel titulo="Retrabajos"><Tabla s={datos.sec[3]} /></Panel>
        </div>
        <p className="text-[11px] text-slate-500">Atrasada: OT abierta con la fecha de compromiso vencida (si la OT no tiene fecha, se usa la apertura + parámetro <b>dias_objetivo_ot</b>). Retrabajo: la misma unidad vuelve con la misma intervención antes de <b>{d.dias_retrabajo}</b> días. Los trabajos y hallazgos son de las OT abiertas en el período.</p>
      </>}
    </div>
  )
}

// ======================================================================= Producción por técnico
function TabProduccion({ cat, corte }: { cat: Catalogos; corte: number }) {
  const { tiene } = useSesion()
  const per = usePeriodo('periodo', corte)
  const [filas, setFilas] = useState<R[] | null>(null)
  const [tec, setTec] = useState('')
  // 128: al dar clic en un técnico se abre su historial de OT (y se baja hasta él)
  const [vista, setVista] = useState<'prod' | 'hist'>('hist')
  const verTec = (id: string) => { setTec(id); setVista('hist'); setTimeout(() => document.getElementById('detalle-tecnico')?.scrollIntoView({ behavior: 'smooth', block: 'start' }), 150) }
  const [comoTabla, setComoTabla] = useState(false)
  const [imagen, setImagen] = useState(false)
  const { fotos } = useFotosPerfil((filas || []).map(f => f.tecnico_id))
  const verde = Number(cat.config.semaforo_utilizacion_verde || 85), amarillo = Number(cat.config.semaforo_utilizacion_amarillo || 70)
  const ex = useExport('Producción por técnico', `produccion_tecnicos_${per.desde}`)
  useEffect(() => { if (tiene('gestion_personal')) { setFilas(null); leer<R[]>('utilizacion_personal', { p_desde: per.desde, p_hasta: per.hasta }).then(setFilas).catch(() => setFilas([])) } else setFilas([]) }, [per.desde, per.hasta])
  const sec = (): Seccion[] => [{ titulo: 'Producción por técnico', cab: ['Código', 'Técnico', 'Taller', 'Horas estándar', 'Imprevistos aprobados (h)', 'Horas presentes', 'Utilización %', 'Días presente', 'Faltas', 'Atrasos'], num: [3, 4, 5, 6, 7, 8, 9],
    filas: (filas || []).map(f => [f.codigo, f.nombres, nombreTaller(f.especialidad), Number(f.horas_estandar), Math.round(Number(f.imprevistos_min) / 6) / 10, Number(f.horas_presentes), f.utilizacion == null ? '' : Number(f.utilizacion), f.dias_presente, f.faltas, f.atrasos]) }]
  const tot = (filas || []).reduce((a, f) => a + Number(f.horas_estandar), 0)
  return (
    <div className="space-y-4">
      <Cabecera per={per} listo={!!filas} onExcel={() => ex.excel(per.label, [['Horas estándar del taller', tot]], sec())} onPdf={() => ex.pdf(per.label, [['Horas estándar del taller', Math.round(tot * 100) / 100]], sec())} />
      {!filas ? <Cargando /> : <Panel titulo="Todos los técnicos">
        <div className="flex flex-wrap items-center gap-3 mb-3">
          <Leyenda items={[['verde', `Está bien (desde ${verde} %)`], ['amarillo', `Debe mejorar (${amarillo} a ${verde} %)`], ['rojo', `Está mal (menos de ${amarillo} %)`], ['gris', 'Sin asistencia']]} />
          <span className="flex-1" />
          <button type="button" className="btn-rojo !py-1 text-xs" data-imagen-produccion disabled={!filas.length} onClick={() => setImagen(true)}><i className="fa-brands fa-whatsapp" />Imagen para WhatsApp</button>
          <button type="button" className="btn-gris !py-1 text-xs" onClick={() => setComoTabla(!comoTabla)}><i className={`fa-solid ${comoTabla ? 'fa-people-group' : 'fa-table'}`} />{comoTabla ? 'Ver personitas' : 'Ver como tabla'}</button>
        </div>
        {comoTabla ? <Tabla s={sec()[0]} render={(f, i) => f.map((c, j) => j === 1 ? <button key={j} type="button" className="text-industrial-blue font-bold hover:underline" onClick={() => verTec(filas[i].tecnico_id)}>{c as string}</button> : j === 6 ? (c === '' ? '—' : fN(c as number, 1) + '%') : typeof c === 'number' ? fN(c, j >= 7 ? 0 : 2) : String(c))} />
          : <RejillaPersonas vacio={filas.length ? undefined : 'Sin técnicos en el período.'}>{filas.map(f => (
            <Personita key={f.tecnico_id} nombre={f.nombres} codigo={f.codigo} foto={fotos[f.tecnico_id]} color={colorSemaforo(f.utilizacion, cat.config)} marcada={tec === f.tecnico_id}
              insignia={f.utilizacion == null ? '—' : fN(f.utilizacion, 0) + ' %'} onClick={() => verTec(f.tecnico_id)}
              detalle={`${hm(Number(f.horas_estandar))} de ${hm(Number(f.horas_presentes))} h${Number(f.faltas) ? ` · ${f.faltas} falta${Number(f.faltas) > 1 ? 's' : ''}` : ''}`} />))}</RejillaPersonas>}
      </Panel>}
      <div className="flex flex-wrap items-center gap-2">
        <span className="text-xs font-bold text-slate-600">Ver el detalle de:</span>
        <div className="w-64"><Autocompletar etiqueta="Técnico" vacio="— Elija un técnico —" valor={tec} onChange={setTec} opciones={opcionesPersonas(cat.tecnicos)} /></div>
        {tec && <div className="flex gap-1">{([['prod', 'Producción'], ['hist', 'Historial']] as const).map(([k, n]) => <button key={k} type="button" onClick={() => setVista(k)} className={'py-1 px-2.5 border rounded-lg text-[11px] font-bold ' + (vista === k ? 'bg-industrial-navy text-white border-industrial-navy' : 'bg-white')}>{n}</button>)}</div>}
      </div>
      {imagen && filas && <ReporteProduccion datos={{ filas, periodo: per.label, verde, amarillo }} desde={per.desde} hasta={per.hasta} onCerrar={() => setImagen(false)} />}
      {tec && <div id="detalle-tecnico" className="scroll-mt-4 space-y-2" data-detalle-tecnico>
        <p className="font-extrabold text-industrial-navy text-sm"><i className="fa-solid fa-user-gear mr-1 text-industrial-red" />{vista === 'hist' ? 'Historial de OT de ' : 'Producción de '}{cat.tecnicos.find(t => t.id === tec)?.nombres || 'el técnico'}</p>
        {vista === 'prod' ? <ProduccionTecnico key={tec} tecnicoId={tec} corte={corte} /> : <HistorialTecnico key={tec} tecnicoId={tec} corte={corte} />}</div>}
    </div>
  )
}

// ======================================================================= Mecánica
function useFoto() {
  const [F, setF] = useState<Foto | null>(null)
  const [error, setError] = useState('')
  useEffect(() => { cargarFoto().then(setF).catch(e => setError((e as Error).message)) }, [])
  return { F, error }
}
function TabMecanica({ corte }: { corte: number }) {
  const { tiene } = useSesion()
  const per = usePeriodo('periodo', corte)
  const { d, error } = useTablero('tablero_mecanica', per.desde, per.hasta)
  const { F, error: errF } = useFoto()
  const [sis, setSis] = useState('')
  const ex = useExport('Tablero de mecánica', `tablero_mecanica_${per.desde}`)
  const prev = useMemo(() => {
    if (!F) return null
    const D = prevData(F), filas: R[] = []
    for (const s of SIS) for (const r of D.mat[s.id] || []) if (r.estado === 'VENCIDO' || r.estado === 'PRÓXIMO') filas.push({ ...r, sis: s.id })
    return filas.sort((a, b) => (a.estado === b.estado ? 0 : a.estado === 'VENCIDO' ? -1 : 1) || (a.dias ?? 0) - (b.dias ?? 0))
  }, [F])
  const unid = (d?.unidades || []) as R[]
  const porKm = unid.filter(u => u.por_km)
  const totG = porKm.reduce((a, u) => a + Number(u.total || 0), 0), totK = porKm.reduce((a, u) => a + Number(u.km || 0), 0)
  const vis = (prev || []).filter(r => !sis || r.sis === sis)
  const sec = (): Seccion[] => [
    { titulo: 'Costo por km', cab: ['Unidad', 'Placa', 'Tipo', 'Centro de costo', 'Costo por km', 'OT', 'Horas mecánica', 'Km recorridos', 'Repuestos', 'Terceros', 'Mano de obra', 'Rescates', 'Gasto mecánica', '$ por km'], num: [5, 6, 7, 8, 9, 10, 11, 12, 13],
      filas: unid.map(u => [u.codigo, u.placa || '', u.tipo || '', u.centro_costo || '', u.por_km ? 'Sí' : 'No', u.ots, Number(u.horas), u.km == null ? '' : Number(u.km),
        u.repuestos == null ? '' : Number(u.repuestos), u.terceros == null ? '' : Number(u.terceros), u.mano_obra == null ? '' : Number(u.mano_obra), u.rescates == null ? '' : Number(u.rescates), u.total == null ? '' : Number(u.total), u.costo_km == null ? '' : Number(u.costo_km)]) },
    { titulo: 'Preventivos vencidos y próximos', cab: ['Estado', 'Sistema', 'Unidad', 'Tipo', 'Último cambio', 'Km último', 'Recorrido desde', 'Intervalo', 'Faltan (km)', 'Días', 'Fecha proyectada'], num: [5, 6, 7, 8, 9],
      filas: vis.map(r => [r.estado, SISN(r.sis), r.codigo, r.tipo, r.fechaUlt ? fecha(r.fechaUlt) : '', r.kmUlt ?? '', r.recorrido ?? '', r.intv || '', r.faltan == null ? '' : Math.round(r.faltan), r.dias ?? '', r.fechaProy ? fecha(r.fechaProy) : '']) }
  ]
  const kpis = (): Kpi[] => [['Gasto mecánica (unidades con costo por km)', d?.ver_costos ? Math.round(totG * 100) / 100 : '—'], ['Km recorridos (Hunter)', totK], ['Costo por km de la flota', d?.ver_costos && totK ? fN(totG / totK, 4) : '—'],
    ['Preventivos vencidos', (prev || []).filter(r => r.estado === 'VENCIDO').length], ['Preventivos próximos', (prev || []).filter(r => r.estado === 'PRÓXIMO').length]]
  if (error) return <Aviso tipo="alerta">{error}</Aviso>
  return (
    <div className="space-y-4">
      <Cabecera per={per} listo={!!d && !!prev} onExcel={() => ex.excel(per.label, kpis(), sec())} onPdf={() => ex.pdf(per.label, kpis(), sec())} />
      {!d ? <Cargando /> : <>
        {!d.ver_costos && <Aviso tipo="info">Los valores en dólares se ven con el permiso <b>Ver costos</b> (Maestros → Usuarios). Sin él se muestran OT, horas y km.</Aviso>}
        <div className="grid grid-cols-2 lg:grid-cols-5 gap-2">
          <Tarjeta k="Costo por km de la flota" v={d.ver_costos && totK ? '$' + fN(totG / totK, 4) : '—'} s="gasto mecánica ÷ km de Hunter" tono="azul" />
          <Tarjeta k="Gasto mecánica" v={d.ver_costos ? dinero(totG) : '—'} s={`${porKm.length} unidades con costo por km`} />
          <Tarjeta k="Km recorridos" v={fN(totK, 0)} s="según el reporte de Hunter" />
          <Tarjeta k="Preventivos vencidos" v={prev ? prev.filter(r => r.estado === 'VENCIDO').length : '…'} s="según el registro de componentes" tono="mal" />
          <Tarjeta k="Preventivos próximos" v={prev ? prev.filter(r => r.estado === 'PRÓXIMO').length : '…'} s={`en los próximos días`} tono="alerta" />
        </div>
        <Panel titulo="Costo por km por unidad">
          <Tabla s={sec()[0]} render={f => f.map((c, j) => j >= 8 && j <= 12 ? (c === '' ? '—' : fM(c as number)) : j === 13 ? (c === '' ? '—' : '$' + fN(c as number, 4)) : j === 7 ? (c === '' ? 'sin km' : fN(c as number, 0)) : typeof c === 'number' ? fN(c, j === 5 ? 0 : 2) : String(c))} />
          <p className="text-[11px] text-slate-500">Unidades cuyo centro de costo está marcado “costo por km” (Maestros → Centros de costo), más las que tuvieron OT. Gasto de mecánica de las OT abiertas en el período: repuestos, terceros y mano de obra. Km: suma del reporte de Hunter en el período.</p>
        </Panel>
      </>}
      <Panel titulo="Preventivos vencidos y próximos" extra={<select aria-label="Sistema" className="campo-texto w-auto !py-1" value={sis} onChange={e => setSis(e.target.value)}><option value="">Todos los sistemas</option>{SIS.map(s => <option key={s.id} value={s.id}>{s.n}</option>)}</select>}>
        {errF ? <Aviso tipo="alerta">{errF}</Aviso> : !prev ? <Cargando /> : <Tabla s={sec()[1]} render={f => f.map((c, j) => j === 0 ? <Pildora key={j} tipo={c === 'VENCIDO' ? 'mal' : 'alerta'}>{c as string}</Pildora> : typeof c === 'number' ? fN(c, 0) : String(c))} />}
        {tiene('bodega') && <Link to="/inventarios/componentes" className="text-xs text-industrial-blue font-bold hover:underline">Abrir el registro de componentes →</Link>}
      </Panel>
    </div>
  )
}

// ======================================================================= Soldadura
function TabSoldadura({ corte }: { corte: number }) {
  const per = usePeriodo('periodo', corte)
  const { d, error } = useTablero('tablero_soldadura', per.desde, per.hasta)
  const ex = useExport('Tablero de soldadura', `tablero_soldadura_${per.desde}`)
  if (error) return <Aviso tipo="alerta">{error}</Aviso>
  const c = d?.ver_costos
  const grupo = (titulo: string, l: R[], extra: string[] = []): Seccion => ({ titulo, cab: [titulo.split(' por ')[1] ? titulo.split(' por ')[1][0].toUpperCase() + titulo.split(' por ')[1].slice(1) : 'Grupo', 'Trabajos', ...extra, 'Horas estándar', 'Gasto'], num: [1, 2, 3, 4].slice(0, 3 + extra.length),
    filas: l.map(x => [x.k, x.trabajos, ...extra.map(e => x[e === 'Unidades' ? 'unidades' : e]), Number(x.horas), x.gasto == null ? '' : Number(x.gasto)]) })
  const secs = (): Seccion[] => d ? [grupo('Gasto por causa', d.por_causa), grupo('Gasto por zona', d.por_zona), grupo('Gasto por edad', d.por_edad, ['Unidades']),
    { titulo: 'Plataformas problema', cab: ['Unidad', 'Trabajos', 'OT', 'Horas estándar', 'Edad', 'Zonas', 'Gasto'], num: [1, 2, 3, 6], filas: d.problema.map((x: R) => [x.k, x.trabajos, x.ots, Number(x.horas), x.edad, x.zonas, x.gasto == null ? '' : Number(x.gasto)]) },
    ...(c ? [{ titulo: 'Fabricar o comprar', cab: ['Unidad', 'Elemento', 'Zona', 'Reparaciones', `Gasto ${d.meses} meses`, 'Pieza nueva', '% de la pieza nueva', 'Conviene'], num: [3, 4, 5, 6],
      filas: d.fabricar_comprar.map((x: R) => [x.vehiculo, x.elemento || '', x.zona, x.veces, Number(x.gasto), x.pieza_nueva == null ? '' : Number(x.pieza_nueva), x.pct == null ? '' : Number(x.pct), x.conviene]) }] : [])] : []
  const kpis = (): Kpi[] => [['Trabajos de soldadura', d.trabajos], ['Horas estándar', Number(d.horas)], ['Gasto', c ? Number(d.gasto) : '—']]
  const barras = (l: R[]) => { const max = Math.max(0, ...l.map(x => c ? Number(x.gasto) : Number(x.horas)))
    return l.length ? l.map(x => <BarraH key={x.k} k={x.k} v={c ? Number(x.gasto) : Number(x.horas)} max={max} texto={c ? `${dinero(x.gasto)} · ${x.trabajos} trab.` : `${hm(x.horas)} h · ${x.trabajos} trab.`} />) : <p className="text-xs text-slate-400">Sin datos en el período.</p> }
  return (
    <div className="space-y-4">
      <Cabecera per={per} listo={!!d} onExcel={() => ex.excel(per.label, kpis(), secs())} onPdf={() => ex.pdf(per.label, kpis(), secs())} />
      {!d ? <Cargando /> : <>
        {!c && <Aviso tipo="info">Sin el permiso <b>Ver costos</b> se comparan horas estándar en lugar de dólares, y no se muestra “Fabricar o comprar”.</Aviso>}
        <div className="grid grid-cols-2 lg:grid-cols-4 gap-2">
          <Tarjeta k="Trabajos de soldadura" v={d.trabajos} s="de OT abiertas en el período" tono="azul" />
          <Tarjeta k="Horas estándar" v={hm(d.horas)} s="de esos trabajos" />
          <Tarjeta k="Gasto" v={c ? dinero(d.gasto) : '—'} s="repuestos + terceros + mano de obra" />
          <Tarjeta k="Unidades problema" v={d.problema.length} s="con más trabajos en el período" tono="alerta" />
        </div>
        <div className="grid lg:grid-cols-3 gap-4">
          <Panel titulo="Gasto por causa"><div className="space-y-2">{barras(d.por_causa)}</div></Panel>
          <Panel titulo="Gasto por zona"><div className="space-y-2">{barras(d.por_zona)}</div></Panel>
          <Panel titulo="Gasto por edad de la plataforma"><div className="space-y-2">{barras(d.por_edad)}</div></Panel>
        </div>
        <Panel titulo="Plataformas problema"><Tabla s={secs()[3]} render={f => f.map((x, j) => j === 6 ? (x === '' ? '—' : fM(x as number)) : typeof x === 'number' ? fN(x, j === 3 ? 2 : 0) : String(x ?? ''))} /></Panel>
        {c && <Panel titulo="Fabricar o comprar">
          <Tabla s={secs()[4]} render={f => f.map((x, j) => j === 7 ? <Pildora key={j} tipo={x === 'Pieza nueva' ? 'mal' : x === 'Reparar' ? 'ok' : 'neutro'}>{x as string}</Pildora> : j === 4 || j === 5 ? (x === '' ? '—' : fM(x as number)) : j === 6 ? (x === '' ? '—' : fN(x as number, 1) + '%') : String(x ?? ''))} />
          <p className="text-[11px] text-slate-500">Suma lo gastado en reparar cada elemento de cada unidad en los últimos {d.meses} meses. Si pasa del <b>{fN(d.umbral_pct, 0)}%</b> del costo de la pieza nueva (parámetro umbral_renovado_pct), conviene fabricar o comprar nueva. El costo de la pieza nueva se pone en Maestros → Catálogo de soldadura → elemento.</p>
        </Panel>}
      </>}
    </div>
  )
}

// ======================================================================= Bodega (indicadores del kardex)
function TabBodega() {
  const { F, error } = useFoto()
  if (error) return <Aviso tipo="alerta">{error}</Aviso>
  if (!F) return <Cargando />
  return (
    <CtxInventario.Provider value={{ saldos: [], cargando: false, error: null, recargar: async () => undefined, abrirArticulo: () => undefined, foto: F, recargarFoto: async () => undefined, parcheFoto: () => undefined }}>
      <Resumen />
    </CtxInventario.Provider>
  )
}

// ======================================================================= Reingresos (120)
function TabReingresos({ corte }: { corte: number }) {
  const per = usePeriodo('periodo', corte)
  const [n, setN] = useState(0)
  const [d, setD] = useState<R | null>(null)
  const [error, setError] = useState('')
  const [verDesc, setVerDesc] = useState(false)
  useEffect(() => { setError(''); leer('reingresos', { p_desde: per.desde, p_hasta: per.hasta }).then(setD).catch(e => setError((e as Error).message)) }, [per.desde, per.hasta, n])
  const ex = useExport('Reingresos', `reingresos_${per.desde}`)
  if (error) return <Aviso tipo="alerta">{error}</Aviso>
  const lista: Reingreso[] = d ? d.lista : []
  const validos = lista.filter(r => !r.descarte_id)
  const pctTotal = d && Number(d.trabajos_terminados) > 0 ? Math.round(Number(d.total) * 1000 / Number(d.trabajos_terminados)) / 10 : null
  const sec = (): Seccion[] => [
    { titulo: 'Reingresos', cab: ['Unidad', 'Sistema', 'OT anterior', 'Terminado', 'Técnicos (se les carga)', 'OT nueva', 'Abierta', 'Días', 'Trabajo nuevo', 'Descartado'], num: [7],
      filas: lista.map(r => [r.vehiculo, r.sistema, r.ot_anterior, fecha(r.terminado_en), r.tecnicos || '', r.ot_numero, fecha(r.fecha_apertura), Number(r.dias), r.trabajo_nuevo, r.descarte_id ? `Sí: ${r.descarte_motivo}` : '']) },
    { titulo: 'Por técnico', cab: ['Código', 'Técnico', 'Taller', 'Trabajos terminados', 'Reingresos', '% reingreso'], num: [3, 4, 5],
      filas: (d?.por_tecnico || []).map((t: R) => [t.codigo, t.nombres, nombreTaller(t.taller), Number(t.terminados), Number(t.reingresos), t.porcentaje == null ? '' : Number(t.porcentaje)]) },
    { titulo: 'Por taller', cab: ['Taller', 'Trabajos terminados', 'Reingresos', '% reingreso'], num: [1, 2, 3],
      filas: (d?.por_taller || []).map((t: R) => [nombreTaller(t.taller), Number(t.terminados), Number(t.reingresos), t.porcentaje == null ? '' : Number(t.porcentaje)]) }
  ]
  const kpis = (): Kpi[] => [['Reingresos', Number(d?.total || 0)], ['% de los trabajos terminados', pctTotal ?? ''], ['Descartados', Number(d?.descartados || 0)], ['Días para contar', Number(d?.dias || 15)]]
  return (
    <div className="space-y-4" data-tablero-reingresos>
      <Cabecera per={per} listo={!!d} onExcel={() => ex.excel(per.label, kpis(), sec())} onPdf={() => ex.pdf(per.label, kpis(), sec())} />
      <Aviso tipo="info">Es <b>reingreso</b> cuando un carro vuelve con un trabajo del <b>mismo sistema</b> (ej. frenos) dentro de <b>{d?.dias ?? 15} días</b> de terminado el anterior.
        Se carga a los técnicos del trabajo anterior. No cuentan los preventivos ni las OT de siniestro. El supervisor, el maestro o el gerente puede descartar uno con motivo (ej. mal uso del chofer).</Aviso>
      {!d ? <Cargando /> : <>
        <div className="grid grid-cols-2 lg:grid-cols-4 gap-2">
          <Tarjeta k="Reingresos" v={d.total} s={`${new Set(validos.map(r => r.vehiculo)).size} carros`} tono={Number(d.total) ? 'alerta' : 'ok'} />
          <Tarjeta k="% de los trabajos" v={pct(pctTotal)} s={`de ${d.trabajos_terminados} terminados`} />
          {(d.por_taller as R[]).map(t => <Tarjeta key={t.taller} k={nombreTaller(t.taller)} v={`${t.reingresos} · ${pct(t.porcentaje)}`} s={`de ${t.terminados} trabajos`} />)}
          <Tarjeta k="Descartados" v={d.descartados} s="no cuentan" />
        </div>
        <Panel titulo="Por técnico (se carga a quien hizo el trabajo que falló)">
          {!(d.por_tecnico as R[]).length ? <p className="text-xs text-slate-500">Sin trabajos terminados en el período.</p> : <Tabla s={sec()[1]} render={(f) => f.map((c, j) => j === 5 ? (c === '' ? '—' : <span className={Number(c) > 0 ? 'text-red-700 font-bold' : ''}>{pct(c)}</span>) : j === 4 ? <b className={Number(c) ? 'text-red-700' : ''}>{String(c)}</b> : String(c))} />}
        </Panel>
        <Panel titulo={`Carros que volvieron (${validos.length})`} extra={lista.length > validos.length && <label className="text-[11px] font-bold text-slate-600 flex items-center gap-1"><input type="checkbox" checked={verDesc} onChange={e => setVerDesc(e.target.checked)} />Ver descartados</label>}>
          {!lista.length ? <p className="text-xs text-slate-500">Ningún carro volvió por lo mismo en el período. 👍</p> :
          <div className="overflow-x-auto custom-scrollbar"><table className="w-full text-xs">
            <thead><tr className="text-left text-slate-500 border-b">{['Unidad', 'Sistema', 'Antes', 'Volvió', 'Días', 'Técnicos', 'Trabajo nuevo', ''].map(h => <th key={h} className="py-1.5 pr-2">{h}</th>)}</tr></thead>
            <tbody>{lista.filter(r => verDesc || !r.descarte_id).map(r => (
              <tr key={r.orden_trabajo_id + r.sistema_id} data-fila-reingreso className={'border-b last:border-0 align-top ' + (r.descarte_id ? 'text-slate-400' : '')}>
                <td className="py-1.5 pr-2 font-bold">{r.vehiculo}</td><td className="pr-2">{r.sistema}</td>
                <td className="pr-2"><Link className="text-industrial-blue font-bold hover:underline" to={`/ot/${r.ot_anterior_id}`}>{r.ot_anterior}</Link><br /><span className="text-slate-500">{fecha(r.terminado_en)} · {r.trabajo_anterior}</span></td>
                <td className="pr-2"><Link className="text-industrial-blue font-bold hover:underline" to={`/ot/${r.orden_trabajo_id}`}>{r.ot_numero}</Link><br /><span className="text-slate-500">{fecha(r.fecha_apertura)}</span></td>
                <td className="pr-2 font-bold">{r.dias}</td><td className="pr-2">{r.tecnicos || '—'}</td>
                <td className="pr-2">{r.trabajo_nuevo}{r.descarte_id && <p className="italic">Descartado: {r.descarte_motivo}{r.descartado_por ? ` (${r.descartado_por})` : ''}</p>}</td>
                <td className="text-right"><BotonDescarte r={r} onListo={() => setN(n + 1)} /></td>
              </tr>))}</tbody>
          </table></div>}
        </Panel>
      </>}
    </div>
  )
}

// ======================================================================= Clientes
function TabClientes({ corte }: { corte: number }) {
  const per = usePeriodo('periodo', corte)
  const { d, error } = useTablero('tablero_clientes', per.desde, per.hasta)
  const { perfil } = useSesion()
  if (error) return <Aviso tipo="alerta">{error}</Aviso>
  const c = d?.ver_costos
  const secs = (x: R): Seccion[] => [
    { titulo: 'OT', cab: ['OT', 'Unidad', 'Placa', 'Apertura', 'Estado', 'Cierre'], filas: x.ots.map((o: R) => [o.numero, o.vehiculo, o.placa || '', fecha(o.fecha), nombreEstado(o.estado), o.cierre ? fecha(o.cierre) : '']) },
    { titulo: 'Insumos', cab: ['Fecha', 'OT', 'Unidad', 'Código', 'Artículo', 'Tipo', 'Cantidad', 'Costo unitario', 'Total'], num: [6, 7, 8],
      filas: x.insumos.map((i: R) => [fecha(i.fecha), i.numero, i.vehiculo, i.codigo || '', i.articulo, i.tipo, Number(i.cantidad), i.costo_unitario == null ? '' : Number(i.costo_unitario), i.total == null ? '' : Number(i.total)]) },
    { titulo: 'Trabajos', cab: ['Fecha', 'OT', 'Unidad', 'Taller', 'Componente', 'Trabajo', 'Cantidad', 'Horas estándar', 'Mano de obra'], num: [6, 7, 8],
      filas: x.trabajos.map((t: R) => [fecha(t.fecha), t.numero, t.vehiculo, nombreTaller(t.taller), [t.sistema, t.elemento].filter(Boolean).join(' · '), t.trabajo, Number(t.cantidad), Number(t.horas), t.mano_obra == null ? '' : Number(t.mano_obra)]) },
    { titulo: 'Terceros', cab: ['Fecha', 'OT', 'Unidad', 'Trabajo', 'Proveedor', 'Factura', 'Valor'], num: [6],
      filas: x.terceros.map((t: R) => [fecha(t.fecha), t.numero, t.vehiculo, t.descripcion, t.proveedor || '', t.factura || '', t.valor == null ? '' : Number(t.valor)]) }
  ]
  const tot = (x: R) => ({ ins: x.insumos.reduce((a: number, i: R) => a + Number(i.total || 0), 0), mo: x.trabajos.reduce((a: number, t: R) => a + Number(t.mano_obra || 0), 0), ter: x.terceros.reduce((a: number, t: R) => a + Number(t.valor || 0), 0), h: x.trabajos.reduce((a: number, t: R) => a + Number(t.horas || 0), 0) })
  const kpis = (x: R): Kpi[] => { const t = tot(x); return [['Cliente', x.cliente], ['RUC', x.ruc || ''], ['OT', x.ots.length], ['Unidades', new Set(x.ots.map((o: R) => o.vehiculo)).size], ['Horas estándar', Math.round(t.h * 100) / 100],
    ...(c ? [['Insumos', Math.round(t.ins * 100) / 100], ['Mano de obra', Math.round(t.mo * 100) / 100], ['Terceros', Math.round(t.ter * 100) / 100], ['Total', Math.round((t.ins + t.mo + t.ter) * 100) / 100]] as Kpi[] : [])] }
  const todos = () => (d.clientes as R[]).flatMap(x => secs(x).map(s => ({ ...s, titulo: `${x.cliente.slice(0, 14)} · ${s.titulo}` })))
  return (
    <div className="space-y-4">
      <Cabecera per={per} listo={!!d} onExcel={() => exportarExcel(`clientes_${per.desde}`, 'CONCILIACIÓN DE CLIENTES', per.label, (d.clientes as R[]).map(x => [x.cliente, c ? Math.round(Object.values(tot(x)).slice(0, 3).reduce((a, b) => a + b, 0) * 100) / 100 : x.ots.length]), todos())}
        onPdf={() => exportarPDF('Conciliación de clientes', per.label, [], todos(), perfil?.nombre_completo)} />
      {!d ? <Cargando /> : !d.clientes.length ? <Aviso tipo="info">No hay OT de unidades rentadas a clientes en el período.</Aviso> : d.clientes.map((x: R) => { const t = tot(x), s = secs(x); return (
        <Panel key={x.cliente_id} titulo={x.cliente} extra={<BotonesExportar excel={() => exportarExcel(`conciliacion_${x.cliente}_${per.desde}`, 'CONCILIACIÓN ' + x.cliente.toUpperCase(), per.label, kpis(x), s)} pdf={() => exportarPDF('Conciliación · ' + x.cliente, per.label, kpis(x), s, perfil?.nombre_completo)} />}>
          <div className="grid grid-cols-2 lg:grid-cols-5 gap-2">
            <Tarjeta k="OT" v={x.ots.length} s={`${new Set(x.ots.map((o: R) => o.vehiculo)).size} unidades`} tono="azul" />
            <Tarjeta k="Horas estándar" v={hm(t.h)} />
            <Tarjeta k="Insumos" v={c ? dinero(t.ins) : x.insumos.length + ' líneas'} />
            <Tarjeta k="Mano de obra + terceros" v={c ? dinero(t.mo + t.ter) : x.terceros.length + ' terceros'} />
            <Tarjeta k="Total" v={c ? dinero(t.ins + t.mo + t.ter) : '—'} tono="ok" />
          </div>
          <details className="text-xs" open><summary className="cursor-pointer font-bold text-slate-600">Insumos ({x.insumos.length})</summary><Tabla s={s[1]} render={f => f.map((v, j) => j >= 7 ? (v === '' ? '—' : fM(v as number)) : typeof v === 'number' ? fN(v) : String(v))} /></details>
          <details className="text-xs"><summary className="cursor-pointer font-bold text-slate-600">Trabajos ({x.trabajos.length})</summary><Tabla s={s[2]} render={f => f.map((v, j) => j === 8 ? (v === '' ? '—' : fM(v as number)) : typeof v === 'number' ? fN(v) : String(v))} /></details>
          {x.terceros.length > 0 && <details className="text-xs"><summary className="cursor-pointer font-bold text-slate-600">Terceros ({x.terceros.length})</summary><Tabla s={s[3]} render={f => f.map((v, j) => j === 6 ? (v === '' ? '—' : fM(v as number)) : String(v))} /></details>}
        </Panel>) })}
    </div>
  )
}
