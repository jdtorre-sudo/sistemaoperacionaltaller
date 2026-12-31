/* eslint-disable @typescript-eslint/no-explicit-any */
// Nómina del taller (solo maestro): pisos por el indicador de tiempo estándar, horas extras validadas,
// incentivo nocturno, ajustes, costo de la hora hombre y valor referencial de lo hecho en casa.
// Exporta el libro para RRHH con el formato de la hoja "Variables" y la hoja "HE".
import { useEffect, useState } from 'react'
import { Navigate, useNavigate, useParams } from 'react-router-dom'
import { useSesion } from '../lib/sesion'
import { supabase } from '../lib/supabase'
import { fecha, hm, nombreTaller } from '../lib/formato'
import { fM, fN, pNum } from '../lib/inventario'
import { periodoProduccion, rpc } from '../lib/personal'
import { exportarExcel, exportarPDF, type Kpi, type Seccion } from '../lib/tableros'
import { Aviso, Campo, Cargando, Modal, Pildora, TituloSeccion, useMensaje, useToast } from '../components/ui'
import { Tarjeta } from '../components/TablaKardex'
import ReporteNomina from '../components/ReporteNomina'

type R = any
const PISOS = ['BASE', 'PISO 0', 'PISO 1', 'PISO 2', 'NO APLICA']
const tonoPiso = (p: string) => p === 'PISO 2' ? 'ok' : p === 'PISO 1' ? 'info' : p === 'PISO 0' ? 'marino' : p === 'BASE' ? 'mal' : 'neutro'
const anios = (f?: string | null) => f ? Math.round((Date.now() - new Date(f + 'T12:00:00').getTime()) / (365.25 * 864e5) * 10) / 10 : ''

export default function Nomina() {
  const { pestana } = useParams()
  const nav = useNavigate()
  const { perfil } = useSesion()
  if (perfil?.rol !== 'maestro') return <Aviso tipo="alerta">La nómina del taller es solo para el maestro.</Aviso>
  const p = pestana || 'periodo'
  if (!['periodo', 'esquema'].includes(p)) return <Navigate to="/nomina" replace />
  return (
    <section className="space-y-5">
      <TituloSeccion icono="fa-money-check-dollar" titulo="Nómina del taller" subtitulo="Dos partes: operativa (técnicos, con pisos según el indicador de tiempo estándar) y administrativa (controlistas, bodega, oficina: sueldo + horas extras). Reporte para RRHH con imagen y Excel." />
      <div className="bg-slate-100 p-1.5 rounded-2xl border border-slate-200 flex gap-1 w-fit">
        {[['periodo', 'Nómina del período', 'fa-file-invoice-dollar'], ['esquema', 'Esquema de pago', 'fa-sliders']].map(([k, n, ic]) => (
          <button key={k} onClick={() => nav(k === 'periodo' ? '/nomina' : `/nomina/${k}`)} className={'py-2 px-3 rounded-xl text-xs font-bold flex items-center gap-1.5 ' + (k === p ? 'bg-industrial-navy text-white shadow-md' : 'text-slate-600 hover:bg-white')}><i className={`fa-solid ${ic}`} />{n}</button>))}
      </div>
      {p === 'periodo' ? <Periodo /> : <Esquema />}
    </section>
  )
}

// ======================================================================= Nómina del período
function Periodo() {
  const toast = useToast()
  const { perfil } = useSesion()
  const [[desde, hasta], setPer] = useState(periodoProduccion())
  const [nominas, setNominas] = useState<R[]>([])
  const [nom, setNom] = useState<R | null>(null)
  const [lineas, setLineas] = useState<R[] | null>(null)
  const [res, setRes] = useState<R | null>(null)
  const [esq, setEsq] = useState<Record<string, R>>({})
  const [editar, setEditar] = useState<R | null>(null)
  const [ocupado, setOcupado] = useState(false)
  const [heSinValidar, setHeSinValidar] = useState(0)
  const [parte, setParte] = useState<'operativa' | 'administrativa'>('operativa')
  const [reporte, setReporte] = useState<string | null>(null)

  const cargarLista = async () => { const r = await supabase.from('nominas').select('*').eq('anulado', false).order('desde', { ascending: false }); setNominas((r.data || []) as R[]); return (r.data || []) as R[] }
  const abrir = async (n: R | null) => {
    setNom(n); setLineas(null); setRes(null)
    if (!n) { setLineas([]); return }
    setPer([n.desde, n.hasta])   // 138: al abrir una nómina anterior, Recalcular trabaja sobre ESA nómina
    const [l, r, e, he] = await Promise.all([supabase.from('nomina_lineas').select('*').eq('nomina_id', n.id).order('especialidad').order('codigo'), rpc('resumen_nomina', { p_id: n.id }),
      supabase.from('tecnicos_nomina').select('*'), supabase.from('horas_extras').select('id', { count: 'exact', head: true }).eq('estado', 'registrada').eq('anulado', false).gte('fecha', n.desde).lte('fecha', n.hasta)])
    setLineas((l.data || []) as R[]); setRes(r); setEsq(Object.fromEntries(((e.data || []) as R[]).map(x => [x.tecnico_id, x]))); setHeSinValidar(he.count || 0)
  }
  useEffect(() => { cargarLista().then(l => { const n = l.find(x => x.desde === desde && x.hasta === hasta); void abrir(n || null) }) }, [])
  async function generar() {
    setOcupado(true)
    try { const id = await rpc('generar_nomina', { p_desde: desde, p_hasta: hasta }) as string; const l = await cargarLista(); await abrir(l.find(x => x.id === id)); toast('Nómina calculada', 'Con la asistencia, la producción y las horas extras validadas del período.') }
    catch (e) { toast('No se pudo', (e as Error).message, 'alerta') }
    setOcupado(false)
  }
  const hacer = async (fn: string, args: Record<string, unknown>, okm: string) => { try { await rpc(fn, args); toast(okm); const l = await cargarLista(); await abrir(l.find(x => x.id === nom!.id)) } catch (e) { toast('No se pudo', (e as Error).message, 'alerta') } }

  const piso = (l: R) => l.piso_manual || l.piso_calculado
  const vis = (lineas || []).filter(l => !l.fuera)
  const ops = vis.filter(l => (l.grupo || 'operativa') === 'operativa'), adms = vis.filter(l => l.grupo === 'administrativa')
  const dias = (l: R) => [Number(l.dias_presente), Number(l.atrasos), Number(l.faltas), Number(l.dias_libres), Number(l.dias_vacaciones), Number(l.dias_licencia)]
  const secciones = (det?: R): Seccion[] => [
    { titulo: 'Variables', cab: ['#', 'FECHA ING', 'TIEMPO (AÑOS)', 'CARGO', 'TALLER', 'NOMBRE DEL COLABORADOR', 'ACTA DE HERRAMIENTAS', 'BASE', 'PISO 0', 'PISO 1', 'PISO 2', 'INDICADOR %', 'HORAS PRESENTES', 'HORAS ESTÁNDAR', 'BASE MARCADA', 'PISO MARCADO', 'INCENTIVO / NOCHE', 'PRODUCTIVIDAD', 'HORAS EXTRAS', 'AJUSTE', 'TOTAL', 'OBSERVACIONES'],
      num: [2, 7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 18, 19, 20],
      filas: ops.map((l, i) => [i + 1, l.fecha_ingreso ? fecha(l.fecha_ingreso) : '', anios(l.fecha_ingreso), l.cargo || '', nombreTaller(l.especialidad || ''), l.nombres, l.acta_herramientas ? fecha(l.acta_herramientas) : 'PENDIENTE',
        Number(esq[l.tecnico_id]?.sueldo_base || 0), Number(esq[l.tecnico_id]?.bono_piso0 || 0), Number(esq[l.tecnico_id]?.bono_piso1 || 0), Number(esq[l.tecnico_id]?.bono_piso2 || 0),
        l.indicador == null ? '' : Number(l.indicador), Number(l.horas_presentes), Number(l.horas_estandar), Number(l.sueldo_base), piso(l) === 'NO APLICA' ? 'NO APLICA BONO' : piso(l), Number(l.incentivo_noche), Number(l.variable),
        Number(l.valor_horas_extras), Number(l.ajuste), Number(l.total), [l.piso_manual ? `Piso marcado a mano: ${l.piso_motivo}` : '', l.ajuste ? `Ajuste: ${l.ajuste_motivo}` : '', l.observacion || ''].filter(Boolean).join(' · ')]) },
    { titulo: 'Administrativa', cab: ['#', 'FECHA ING', 'TIEMPO (AÑOS)', 'CARGO', 'NOMBRE DEL COLABORADOR', 'DÍAS PRESENTE', 'ATRASOS', 'FALTAS', 'DÍAS LIBRES', 'VACACIONES', 'LICENCIA', 'HORAS PRESENTES', 'BASE', 'HORAS EXTRAS (h)', 'HORAS EXTRAS ($)', 'INCENTIVO', 'AJUSTE', 'TOTAL', 'OBSERVACIONES'],
      num: [2, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17],
      filas: adms.map((l, i) => [i + 1, l.fecha_ingreso ? fecha(l.fecha_ingreso) : '', anios(l.fecha_ingreso), l.cargo || '', l.nombres, ...dias(l), Number(l.horas_presentes), Number(l.sueldo_base),
        Number(l.horas_extras_50) + Number(l.horas_extras_100), Number(l.valor_horas_extras), Number(l.incentivo_noche), Number(l.ajuste), Number(l.total),
        [l.ajuste ? `Ajuste: ${l.ajuste_motivo}` : '', l.observacion || ''].filter(Boolean).join(' · ')]) },
    { titulo: 'Asistencia resumen', cab: ['PARTE', 'CÓDIGO', 'NOMBRE', 'DÍAS PRESENTE', 'ATRASOS', 'FALTAS', 'DÍAS LIBRES', 'VACACIONES', 'LICENCIA', 'HORAS PRESENTES'], num: [3, 4, 5, 6, 7, 8, 9],
      filas: [...ops, ...adms].map(l => [l.grupo === 'administrativa' ? 'Administrativa' : 'Operativa', l.codigo, l.nombres, ...dias(l), Number(l.horas_presentes)]) },
    { titulo: 'HE', cab: ['NOMINA', 'SUELDO', 'VALOR HORA 50%', 'VALOR HORA 100%', 'TOTAL HX 50%', 'TOTAL HX 100%', 'TOTAL $ 50%', 'TOTAL $ 100%', 'TOTAL H EXTRAS'], num: [1, 2, 3, 4, 5, 6, 7, 8],
      filas: vis.filter(l => Number(l.horas_extras_50) + Number(l.horas_extras_100) > 0).map(l => [l.nombres, Number(l.sueldo_base), Math.round(l.valor_hora * 1.5 * 100) / 100, Math.round(l.valor_hora * 2 * 100) / 100,
        Number(l.horas_extras_50), Number(l.horas_extras_100), Math.round(l.valor_hora * 1.5 * l.horas_extras_50 * 100) / 100, Math.round(l.valor_hora * 2 * l.horas_extras_100 * 100) / 100, Number(l.valor_horas_extras)]) },
    { titulo: 'Costo hora hombre', cab: ['Taller', 'Técnicos', 'Total nómina', 'Horas presentes', 'Horas estándar', 'Costo hora hombre', 'Valor referencial in-house'], num: [1, 2, 3, 4, 5, 6],
      filas: (res?.por_taller || []).map((x: R) => [nombreTaller(x.taller || ''), x.tecnicos, Number(x.total), Number(x.horas_presentes), Number(x.horas_estandar), x.costo_hora_hombre == null ? '' : Number(x.costo_hora_hombre), x.valor_inhouse == null ? '' : Number(x.valor_inhouse)]) },
    ...(det ? [
      { titulo: 'HE detalle', cab: ['PARTE', 'FECHA', 'CÓDIGO', 'NOMBRE', 'HORAS (h)', 'RECARGO %', 'MOTIVO', 'OT', 'VALIDADA POR', 'COMENTARIO'], num: [4, 5],
        filas: (det.horas_extras || []).map((h: R) => [h.grupo === 'administrativa' ? 'Administrativa' : 'Operativa', fecha(h.fecha), h.codigo, h.nombres, Number(h.horas), Number(h.recargo), h.motivo || '', h.ot || '', h.validado_por || '', h.comentario || '']) },
      { titulo: 'Producción detalle', cab: ['FECHA', 'CÓDIGO', 'TÉCNICO', 'OT', 'UNIDAD', 'TALLER', 'TRABAJO', '% DEL TÉCNICO', 'HORAS ESTÁNDAR (h)'], num: [7, 8],
        filas: (det.produccion || []).map((p: R) => [fecha(p.fecha), p.codigo, p.nombres, p.ot || '', p.unidad || '', nombreTaller(p.taller || ''), p.trabajo || '', Number(p.porcentaje), Number(p.horas)]) },
      { titulo: 'Imprevistos', cab: ['FECHA', 'CÓDIGO', 'TÉCNICO', 'OT', 'MOTIVO', 'DETALLE', 'MINUTOS'], num: [6],
        filas: (det.imprevistos || []).map((p: R) => [fecha(p.fecha), p.codigo, p.nombres, p.ot || '', p.motivo || '', p.detalle || '', Number(p.minutos)]) },
      { titulo: 'Asistencia diaria', cab: ['PARTE', 'FECHA', 'CÓDIGO', 'NOMBRE', 'ESTADO', 'ENTRADA', 'SALIDA', 'HORAS PRESENTES', 'DESCUENTO (h)', 'SUPERVISOR DE REEMPLAZO', 'COMENTARIO'], num: [7, 8],
        filas: (det.asistencia || []).map((a: R) => [a.grupo === 'administrativa' ? 'Administrativa' : 'Operativa', fecha(a.fecha), a.codigo, a.nombres, String(a.estado || '').replace(/_/g, ' '),
          (a.entrada || '').slice(0, 5), (a.salida || '').slice(0, 5), Number(a.horas), Number(a.descuento), a.reemplazo ? 'Sí' : '', a.comentario || '']) }] as Seccion[] : [])]
  const excelRRHH = async () => {
    try { const det = await rpc('detalle_nomina_rrhh', { p_id: nom.id }); exportarExcel(`nomina_${nom.desde}_${nom.hasta}`, 'NÓMINA DEL TALLER · OPERATIVA Y ADMINISTRATIVA', `${fecha(nom.desde)} al ${fecha(nom.hasta)}`, kpis(), secciones(det)) }
    catch (e) { toast('No se pudo', (e as Error).message, 'alerta') }
  }
  const [correoRRHH, setCorreoRRHH] = useState('')
  useEffect(() => { void supabase.from('configuracion').select('valor').eq('clave', 'correo_rrhh').maybeSingle().then(r => setCorreoRRHH((r.data as R)?.valor || '')) }, [])
  const kpis = (): Kpi[] => res ? [['Período', `${fecha(nom.desde)} al ${fecha(nom.hasta)}`], ['Estado', nom.estado === 'cerrada' ? 'CERRADA' : 'BORRADOR'],
    ['TOTAL NÓMINA (operativa + administrativa)', Number(res.total_general ?? res.total)], ['Personas', Number(res.personas_general ?? ops.length)],
    ['Total administrativa', Number(res.administrativa?.total || 0)], ['Personas administrativas', Number(res.administrativa?.personas || 0)], ['Horas extras administrativa', Number(res.administrativa?.horas_extras || 0)],
    ['Total operativa (técnicos)', Number(res.total)], ['Base operativa', Number(res.base)], ['Variable por producción', Number(res.variable)],
    ['Horas extras operativa', Number(res.horas_extras)], ['Incentivos', Number(res.incentivos)], ['Ajustes', Number(res.ajustes)], ['Costo hora hombre', res.costo_hora_hombre ?? ''], ['Valor referencial de los trabajos hechos en casa', res.valor_inhouse ?? ''],
    ['Pisos: PISO 0 desde / PISO 1 desde / PISO 2 desde (%)', `${fN(nom.piso0_pct, 0)} / ${fN(nom.piso1_pct, 0)} / ${fN(nom.piso2_pct, 0)}`]] : []

  return (
    <div className="space-y-4">
      <div className="tarjeta p-4 flex flex-wrap items-end gap-2">
        <Campo etiqueta="Desde"><input type="date" className="campo-texto" value={desde} onChange={e => setPer([e.target.value, hasta])} /></Campo>
        <Campo etiqueta="Hasta"><input type="date" className="campo-texto" value={hasta} onChange={e => setPer([desde, e.target.value])} /></Campo>
        <button type="button" className="btn-gris" onClick={() => { const [a, b] = periodoProduccion(); const d = new Date(a + 'T12:00:00'); d.setMonth(d.getMonth() - 1); setPer(periodoProduccion(d.toISOString().slice(0, 10))); void b }}>Período anterior</button>
        <button type="button" className="btn-rojo" disabled={ocupado} onClick={() => void generar()}><i className="fa-solid fa-calculator" />{nominas.some(n => n.desde === desde && n.hasta === hasta) ? 'Recalcular' : 'Calcular nómina'}</button>
        <span className="flex-1" />
        {nominas.length > 0 && <Campo etiqueta="Nóminas anteriores"><select aria-label="Nóminas anteriores" className="campo-texto" value={nom?.id || ''} onChange={e => void abrir(nominas.find(n => n.id === e.target.value) || null)}>
          <option value="">—</option>{nominas.map(n => <option key={n.id} value={n.id}>{fecha(n.desde)} al {fecha(n.hasta)} · {n.estado === 'cerrada' ? 'cerrada' : 'borrador'}</option>)}</select></Campo>}
      </div>
      {!nom ? <Aviso tipo="info">Elija el período (por defecto del 24 al 23, como la producción) y pulse <b>Calcular nómina</b>. Antes, ponga en <b>Esquema de pago por técnico</b> la base y los bonos de cada uno, y valide las horas extras en Gestión de personal → Horas extras.</Aviso>
        : !lineas || !res ? <Cargando /> : <>
        <div className="flex flex-wrap items-center gap-2">
          <h3 className="font-extrabold text-industrial-navy">{nom.titulo}</h3><Pildora tipo={nom.estado === 'cerrada' ? 'ok' : 'alerta'}>{nom.estado === 'cerrada' ? 'CERRADA' : 'BORRADOR'}</Pildora>
          <span className="flex-1" />
          <button type="button" className="btn-rojo" data-abrir-reporte-rrhh onClick={() => setReporte(correoRRHH)}><i className="fa-solid fa-envelope" />Reporte para RRHH</button>
          <button type="button" className="btn-gris" onClick={() => void excelRRHH()}><i className="fa-solid fa-file-excel" />Excel para RRHH</button>
          <button type="button" className="btn-gris" onClick={() => exportarPDF('Nómina del taller', `${fecha(nom.desde)} al ${fecha(nom.hasta)} · ${nom.estado === 'cerrada' ? 'CERRADA' : 'BORRADOR'}`, kpis(), secciones(), perfil?.nombre_completo)}><i className="fa-solid fa-file-pdf" />PDF</button>
          {nom.estado === 'borrador' ? <button type="button" className="btn-rojo" onClick={() => { if (confirm('¿Cerrar la nómina? Queda fija para RRHH.')) void hacer('cerrar_nomina', { p_id: nom.id }, 'Nómina cerrada') }}><i className="fa-solid fa-lock" />Cerrar nómina</button>
            : <button type="button" className="btn-gris" onClick={() => { const m = prompt('Motivo para reabrir:'); if (m) void hacer('reabrir_nomina', { p_id: nom.id, p_motivo: m }, 'Nómina reabierta') }}><i className="fa-solid fa-lock-open" />Reabrir</button>}
        </div>
        {heSinValidar > 0 && <Aviso tipo="alerta">Hay {heSinValidar} registro(s) de horas extras del período sin validar: no entran a la nómina hasta que las valide (Gestión de personal → Horas extras).</Aviso>}
        {Number(res.fuera) > 0 && <Aviso tipo="info">{res.fuera} línea(s) quedaron fuera de esta nómina porque la ficha se desactivó: no suman ni salen en el reporte.</Aviso>}
        <div className="grid grid-cols-2 lg:grid-cols-4 gap-2" data-resumen-general>
          <Tarjeta k="Total nómina" v={fM(res.total_general ?? res.total)} s={`${res.personas_general ?? ops.length} persona(s)`} tono="azul" />
          <Tarjeta k="Operativa (técnicos)" v={fM(res.total)} s={`${ops.length} técnico(s) · variable ${fM(res.variable)}`} />
          <Tarjeta k="Administrativa" v={fM(res.administrativa?.total || 0)} s={`${adms.length} persona(s) · sin pisos`} tono="ok" />
          <Tarjeta k="Horas extras (todos)" v={fM(res.horas_extras_general ?? res.horas_extras)} s={`${hm(res.horas_extras_h || 0)} h validadas`} tono="alerta" />
        </div>
        <div className="bg-slate-100 p-1.5 rounded-2xl border border-slate-200 flex gap-1 w-fit" data-partes-nomina>
          {([['operativa', `Operativa · técnicos (${ops.length})`, 'fa-screwdriver-wrench'], ['administrativa', `Administrativa (${adms.length})`, 'fa-user-tie']] as const).map(([k, n, ic]) => (
            <button key={k} type="button" data-parte={k} onClick={() => setParte(k)} className={'py-2 px-3 rounded-xl text-xs font-bold flex items-center gap-1.5 ' + (k === parte ? 'bg-industrial-navy text-white shadow-md' : 'text-slate-600 hover:bg-white')}><i className={`fa-solid ${ic}`} />{n}</button>))}
        </div>
        {parte === 'administrativa' ? <TablaAdministrativa lineas={adms} res={res} esq={esq} editable={nom.estado === 'borrador'} onEditar={setEditar} /> : <>
        <div className="grid grid-cols-2 lg:grid-cols-4 gap-2" data-resumen-nomina>
          <Tarjeta k="Total operativa" v={fM(res.total)} s={`base ${fM(res.base)} · variable ${fM(res.variable)}`} tono="azul" />
          <Tarjeta k="Horas extras operativa" v={fM(res.horas_extras)} s={`incentivos ${fM(res.incentivos)} · ajustes ${fM(res.ajustes)}`} tono="alerta" />
          <Tarjeta k="Costo hora hombre" v={res.costo_hora_hombre == null ? '—' : fM(res.costo_hora_hombre)} s={`total ÷ ${hm(res.horas_presentes)} h presentes`} />
          <Tarjeta k="Trabajos hechos en casa (referencial)" v={res.valor_inhouse == null ? '—' : fM(res.valor_inhouse)} s={`${hm(res.horas_estandar)} h estándar × costo hora hombre`} tono="ok" />
        </div>
        <div className="grid lg:grid-cols-3 gap-3">
          {(res.por_taller || []).map((x: R) => <div key={x.taller} className="tarjeta p-3 text-xs space-y-1"><b className="text-industrial-navy">{nombreTaller(x.taller || '') || 'Sin taller'}</b> · {x.tecnicos} técnico(s)
            <div>Nómina {fM(x.total)} · costo hora hombre <b>{x.costo_hora_hombre == null ? '—' : fM(x.costo_hora_hombre)}</b></div><div className="text-slate-500">{hm(x.horas_estandar)} h estándar ≈ {x.valor_inhouse == null ? '—' : fM(x.valor_inhouse)} hechos en casa</div></div>)}
          <div className="tarjeta p-3 text-xs space-y-1"><b className="text-industrial-navy">Pisos alcanzados</b>
            <div className="flex flex-wrap gap-1">{PISOS.filter(p => res.pisos?.[p]).map(p => <Pildora key={p} tipo={tonoPiso(p) as any}>{p}: {res.pisos[p]}</Pildora>)}</div>
            <div className="text-slate-500">PISO 0 desde {fN(nom.piso0_pct, 0)} % · PISO 1 desde {fN(nom.piso1_pct, 0)} % · PISO 2 desde {fN(nom.piso2_pct, 0)} % (Maestros → Parámetros).</div></div>
        </div>
        <div className="tarjeta overflow-x-auto"><table className="w-full text-xs" data-nomina>
          <thead className="bg-slate-50 text-[10px] uppercase text-slate-500"><tr><th className="p-2 text-left">Técnico</th><th className="p-2 text-right">H. presentes</th><th className="p-2 text-right">H. estándar</th><th className="p-2 text-right">Indicador</th><th className="p-2 text-left">Piso</th>
            <th className="p-2 text-right">Base</th><th className="p-2 text-right">Variable</th><th className="p-2 text-right">Horas extras</th><th className="p-2 text-right">Incentivo</th><th className="p-2 text-right">Ajuste</th><th className="p-2 text-right">Total</th><th /></tr></thead>
          <tbody className="divide-y divide-slate-100">{ops.map(l => <tr key={l.id} data-linea={l.codigo}>
            <td className="p-2"><b>{l.codigo}</b> · {l.nombres}<div className="text-slate-400">{l.cargo || ''} {nombreTaller(l.especialidad || '')}{!esq[l.tecnico_id] && <span className="text-industrial-red font-bold"> · sin esquema de pago</span>}</div></td>
            <td className="p-2 text-right">{hm(l.horas_presentes)}</td><td className="p-2 text-right">{hm(l.horas_estandar)}</td>
            <td className="p-2 text-right font-bold">{l.indicador == null ? '—' : `${fN(l.indicador, 1)} %`}</td>
            <td className="p-2"><Pildora tipo={tonoPiso(piso(l)) as any}>{piso(l)}</Pildora>{l.piso_manual && <div className="text-[10px] text-slate-500" title={l.piso_motivo}>a mano (calc.: {l.piso_calculado})</div>}</td>
            <td className="p-2 text-right">{fM(l.sueldo_base)}</td><td className="p-2 text-right">{fM(l.variable)}</td>
            <td className="p-2 text-right">{fM(l.valor_horas_extras)}{Number(l.horas_extras_50) + Number(l.horas_extras_100) > 0 && <div className="text-slate-400">{hm(Number(l.horas_extras_50) + Number(l.horas_extras_100))} h</div>}</td>
            <td className="p-2 text-right">{fM(l.incentivo_noche)}</td><td className="p-2 text-right">{fM(l.ajuste)}</td><td className="p-2 text-right font-extrabold text-industrial-navy">{fM(l.total)}</td>
            <td className="p-2">{nom.estado === 'borrador' && <button type="button" className="btn-gris !py-0.5 !px-2" title="Editar" aria-label={`Editar ${l.codigo}`} onClick={() => setEditar(l)}><i className="fa-solid fa-pen" /></button>}</td></tr>)}
            {!ops.length && <tr><td colSpan={12} className="p-4 text-center text-slate-400">Sin técnicos.</td></tr>}</tbody>
          <tfoot><tr className="bg-slate-50 font-bold"><td className="p-2">Total</td><td className="p-2 text-right">{hm(res.horas_presentes)}</td><td className="p-2 text-right">{hm(res.horas_estandar)}</td><td colSpan={2} />
            <td className="p-2 text-right">{fM(res.base)}</td><td className="p-2 text-right">{fM(res.variable)}</td><td className="p-2 text-right">{fM(res.horas_extras)}</td><td className="p-2 text-right">{fM(res.incentivos)}</td><td className="p-2 text-right">{fM(res.ajustes)}</td><td className="p-2 text-right">{fM(res.total)}</td><td /></tr></tfoot>
        </table></div>
        <p className="text-[11px] text-slate-500">Indicador = (horas estándar de trabajos terminados + imprevistos aprobados) ÷ horas presentes de la asistencia. Variable: PISO 0 = bono piso 0; PISO 1 = piso 0 + piso 1; PISO 2 = piso 0 + piso 1 + piso 2; BASE = solo la base.
          Horas extras = sueldo ÷ 30 ÷ 8 × 1,5 (o × 2 al 100 %), solo las validadas. Costo hora hombre = total de la nómina operativa ÷ horas presentes; el valor in-house es una referencia de cuánto costó hacer en casa los trabajos del período.</p>
      </>}
      </>}
      {reporte !== null && nom && res && <ReporteNomina datos={{ nom, res, operativa: ops, administrativa: adms }} correo={reporte} onExcel={excelRRHH} onCerrar={() => setReporte(null)} />}
      {editar && <ModalLinea l={editar} onCerrar={() => setEditar(null)} onGuardar={async p => { try { await rpc('editar_linea_nomina', { p_id: editar.id, p }); toast('Línea actualizada'); setEditar(null); await abrir(nom) } catch (e) { toast('No se pudo', (e as Error).message, 'alerta') } }} />}
    </div>
  )
}

function TablaAdministrativa({ lineas, res, esq, editable, onEditar }: { lineas: R[]; res: R; esq: Record<string, R>; editable: boolean; onEditar: (l: R) => void }) {
  const a = res.administrativa || {}
  return <>
    <div className="tarjeta overflow-x-auto"><table className="w-full text-xs" data-nomina-administrativa>
      <thead className="bg-slate-50 text-[10px] uppercase text-slate-500"><tr><th className="p-2 text-left">Persona</th><th className="p-2 text-left">Asistencia</th><th className="p-2 text-right">H. presentes</th>
        <th className="p-2 text-right">Base</th><th className="p-2 text-right">Horas extras</th><th className="p-2 text-right">Incentivo</th><th className="p-2 text-right">Ajuste</th><th className="p-2 text-right">Total</th><th /></tr></thead>
      <tbody className="divide-y divide-slate-100">{lineas.map(l => <tr key={l.id} data-linea={l.codigo}>
        <td className="p-2"><b>{l.codigo}</b> · {l.nombres}<div className="text-slate-400">{l.cargo || ''}{!esq[l.tecnico_id] && <span className="text-industrial-red font-bold"> · sin esquema de pago</span>}</div></td>
        <td className="p-2">{l.dias_presente} día(s){Number(l.atrasos) > 0 && ` · ${l.atrasos} atraso(s)`}<div className="text-slate-400">{[Number(l.faltas) ? `${l.faltas} falta(s)` : '', Number(l.dias_libres) ? `${l.dias_libres} libre(s)` : '', Number(l.dias_vacaciones) ? `${l.dias_vacaciones} vacac.` : '', Number(l.dias_licencia) ? `${l.dias_licencia} licencia` : ''].filter(Boolean).join(' · ')}</div></td>
        <td className="p-2 text-right">{hm(l.horas_presentes)}</td><td className="p-2 text-right">{fM(l.sueldo_base)}</td>
        <td className="p-2 text-right">{fM(l.valor_horas_extras)}{Number(l.horas_extras_50) + Number(l.horas_extras_100) > 0 && <div className="text-slate-400">{hm(Number(l.horas_extras_50) + Number(l.horas_extras_100))} h</div>}</td>
        <td className="p-2 text-right">{fM(l.incentivo_noche)}</td><td className="p-2 text-right">{fM(l.ajuste)}</td><td className="p-2 text-right font-extrabold text-industrial-navy">{fM(l.total)}</td>
        <td className="p-2">{editable && <button type="button" className="btn-gris !py-0.5 !px-2" title="Editar" aria-label={`Editar ${l.codigo}`} onClick={() => onEditar(l)}><i className="fa-solid fa-pen" /></button>}</td></tr>)}
        {!lineas.length && <tr><td colSpan={9} className="p-4 text-center text-slate-400">Sin personal administrativo en el período. Ponga su sueldo en «Esquema de pago» o márquele la asistencia.</td></tr>}</tbody>
      <tfoot><tr className="bg-slate-50 font-bold"><td className="p-2">Total administrativa</td><td className="p-2">{a.faltas ? `${a.faltas} falta(s)` : ''}</td><td className="p-2 text-right">{hm(a.horas_presentes || 0)}</td>
        <td className="p-2 text-right">{fM(a.base || 0)}</td><td className="p-2 text-right">{fM(a.horas_extras || 0)}</td><td className="p-2 text-right">{fM(a.incentivos || 0)}</td><td className="p-2 text-right">{fM(a.ajustes || 0)}</td><td className="p-2 text-right">{fM(a.total || 0)}</td><td /></tr></tfoot>
    </table></div>
    <p className="text-[11px] text-slate-500">Parte administrativa (controlistas, bodega, oficina: ficha con tipo de personal «administrativo»): sueldo base + horas extras validadas (sueldo ÷ 30 ÷ 8 × 1,5 o × 2) + incentivo + ajuste. No tiene indicador ni pisos.</p>
  </>
}

function ModalLinea({ l, onCerrar, onGuardar }: { l: R; onCerrar: () => void; onGuardar: (p: R) => Promise<void> }) {
  const [v, setV] = useState({ piso_manual: l.piso_manual || '', piso_motivo: l.piso_motivo || '', incentivo_noche: String(l.incentivo_noche ?? 0), ajuste: String(l.ajuste ?? 0), ajuste_motivo: l.ajuste_motivo || '', observacion: l.observacion || '' })
  const msg = useMensaje()
  const guardar = () => {
    if (v.piso_manual && !v.piso_motivo.trim()) { msg.mal('Escriba por qué marca el piso a mano.'); return }
    if ((pNum(v.ajuste) || 0) !== 0 && !v.ajuste_motivo.trim()) { msg.mal('Escriba el motivo del ajuste.'); return }
    void onGuardar({ ...v, incentivo_noche: pNum(v.incentivo_noche) || 0, ajuste: pNum(v.ajuste) || 0 })
  }
  return (
    <Modal titulo={`${l.codigo} · ${l.nombres}`} icono="fa-pen" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" onClick={guardar}>Guardar</button></>}>
      {l.grupo === 'administrativa' ? <p className="text-xs text-slate-500">Parte administrativa: sin indicador ni pisos.</p>
        : <p className="text-xs text-slate-500">Indicador {l.indicador == null ? '—' : `${fN(l.indicador, 1)} %`} → piso calculado <b>{l.piso_calculado}</b>.</p>}
      <div className="grid grid-cols-2 gap-3">
        {l.grupo !== 'administrativa' && <>
        <Campo etiqueta="Piso marcado a mano"><select aria-label="Piso a mano" className="campo-texto" value={v.piso_manual} onChange={e => setV({ ...v, piso_manual: e.target.value })}><option value="">— El calculado —</option>{PISOS.map(p => <option key={p}>{p}</option>)}</select></Campo>
        <Campo etiqueta="Motivo del piso a mano"><input className="campo-texto" value={v.piso_motivo} onChange={e => setV({ ...v, piso_motivo: e.target.value })} disabled={!v.piso_manual} /></Campo></>}
        <Campo etiqueta="Incentivo / noche ($)"><input aria-label="Incentivo" className="campo-texto" inputMode="decimal" value={v.incentivo_noche} onChange={e => setV({ ...v, incentivo_noche: e.target.value })} /></Campo>
        <Campo etiqueta="Ajuste ($, + o −)"><input aria-label="Ajuste" className="campo-texto" inputMode="decimal" value={v.ajuste} onChange={e => setV({ ...v, ajuste: e.target.value })} /></Campo>
      </div>
      <Campo etiqueta="Motivo del ajuste"><input className="campo-texto" value={v.ajuste_motivo} onChange={e => setV({ ...v, ajuste_motivo: e.target.value })} /></Campo>
      <Campo etiqueta="Observación para RRHH"><input className="campo-texto" value={v.observacion} onChange={e => setV({ ...v, observacion: e.target.value })} /></Campo>
      {msg.vista}
    </Modal>
  )
}

// ======================================================================= Esquema de pago por técnico
function Esquema() {
  const toast = useToast()
  const [tecs, setTecs] = useState<R[] | null>(null)
  const [esq, setEsq] = useState<Record<string, R>>({})
  const [ed, setEd] = useState<R | null>(null)
  const cargar = async () => {
    const [t, e] = await Promise.all([supabase.from('tecnicos').select('id, codigo, nombres, cargo, especialidad, fecha_ingreso, activo, tipo_personal, en_nomina').eq('activo', true).order('codigo'), supabase.from('tecnicos_nomina').select('*')])
    setTecs((t.data || []) as R[]); setEsq(Object.fromEntries(((e.data || []) as R[]).map(x => [x.tecnico_id, x])))
  }
  useEffect(() => { void cargar() }, [])
  const [verFuera, setVerFuera] = useState(false)
  const marcar = async (t: R, si: boolean) => {
    try { await rpc('marcar_en_nomina', { p_tecnico: t.id, p_si: si }); toast(si ? 'Agregado a la nómina' : 'Quitado de la nómina', `${t.codigo} · ${t.nombres} · pulse Recalcular en la nómina del período`); await cargar() }
    catch (x) { toast('No se pudo', (x as Error).message, 'alerta') }
  }
  if (!tecs) return <Cargando />
  const fuera = tecs.filter(t => !t.en_nomina)
  const quitar = (t: R) => <button type="button" className="btn-gris !py-0.5 !px-2" title="Quitar de la nómina" aria-label={`Quitar ${t.codigo} de la nómina`} onClick={() => { if (confirm(`¿Quitar a ${t.nombres} de la nómina?`)) void marcar(t, false) }}><i className="fa-solid fa-user-minus" /></button>
  return (
    <div className="space-y-3">
      <Aviso tipo="info">Solo entra en la nómina el personal del taller marcado aquí (operativo y administrativo). Nadie más. Para sacar a alguien use <i className="fa-solid fa-user-minus" />; para agregarlo, abajo en <b>Fuera de la nómina</b>.</Aviso>
      <p className="text-xs text-slate-500">La base y los bonos de cada técnico (como las columnas BASE, PISO 0, PISO 1 y PISO 2 de la hoja Variables) y el sueldo del personal administrativo. Solo el maestro ve estos valores.</p>
      <h3 className="font-extrabold text-industrial-navy text-sm"><i className="fa-solid fa-screwdriver-wrench mr-1" />Operativa · técnicos</h3>
      <div className="tarjeta overflow-x-auto"><table className="w-full text-xs" data-esquema>
        <thead className="bg-slate-50 text-[10px] uppercase text-slate-500"><tr><th className="p-2 text-left">Técnico</th><th className="p-2 text-left">Ingreso</th><th className="p-2 text-left">Acta herramientas</th><th className="p-2 text-right">Base</th><th className="p-2 text-right">Piso 0</th><th className="p-2 text-right">Piso 1</th><th className="p-2 text-right">Piso 2</th><th className="p-2 text-right">Incentivo noche</th><th className="p-2">Bono</th><th /></tr></thead>
        <tbody className="divide-y divide-slate-100">{tecs.filter(t => t.en_nomina && t.tipo_personal !== 'administrativo').map(t => { const e = esq[t.id]; return <tr key={t.id} data-tecnico={t.codigo}>
          <td className="p-2"><b>{t.codigo}</b> · {t.nombres}<div className="text-slate-400">{t.cargo || ''} {nombreTaller(t.especialidad || '')}</div></td>
          <td className="p-2">{t.fecha_ingreso ? `${fecha(t.fecha_ingreso)} (${anios(t.fecha_ingreso)} años)` : '—'}</td><td className="p-2">{e?.acta_herramientas ? fecha(e.acta_herramientas) : <span className="text-amber-600">Pendiente</span>}</td>
          {e ? <><td className="p-2 text-right font-bold">{fM(e.sueldo_base)}</td><td className="p-2 text-right">{fM(e.bono_piso0)}</td><td className="p-2 text-right">{fM(e.bono_piso1)}</td><td className="p-2 text-right">{fM(e.bono_piso2)}</td><td className="p-2 text-right">{fM(e.incentivo_noche)}</td>
            <td className="p-2 text-center">{e.aplica_bono ? <Pildora tipo="ok">Aplica</Pildora> : <Pildora tipo="neutro">No aplica</Pildora>}</td></>
            : <td colSpan={6} className="p-2 text-center text-industrial-red font-bold">Sin esquema de pago</td>}
          <td className="p-2 whitespace-nowrap"><button type="button" className="btn-gris !py-0.5 !px-2" aria-label={`Editar esquema ${t.codigo}`} onClick={() => setEd({ t, e })}><i className="fa-solid fa-pen" /></button> {quitar(t)}</td></tr> })}</tbody></table></div>
      <h3 className="font-extrabold text-industrial-navy text-sm pt-2"><i className="fa-solid fa-user-tie mr-1" />Administrativa · controlistas, bodega y oficina</h3>
      <div className="tarjeta overflow-x-auto"><table className="w-full text-xs" data-esquema-administrativa>
        <thead className="bg-slate-50 text-[10px] uppercase text-slate-500"><tr><th className="p-2 text-left">Persona</th><th className="p-2 text-left">Ingreso</th><th className="p-2 text-right">Sueldo base</th><th className="p-2 text-right">Incentivo fijo</th><th className="p-2 text-left">Observación</th><th /></tr></thead>
        <tbody className="divide-y divide-slate-100">{tecs.filter(t => t.en_nomina && t.tipo_personal === 'administrativo').map(t => { const e = esq[t.id]; return <tr key={t.id} data-tecnico={t.codigo}>
          <td className="p-2"><b>{t.codigo}</b> · {t.nombres}<div className="text-slate-400">{t.cargo || ''}</div></td>
          <td className="p-2">{t.fecha_ingreso ? `${fecha(t.fecha_ingreso)} (${anios(t.fecha_ingreso)} años)` : '—'}</td>
          {e ? <><td className="p-2 text-right font-bold">{fM(e.sueldo_base)}</td><td className="p-2 text-right">{fM(e.incentivo_noche)}</td><td className="p-2 text-slate-500">{e.observacion || ''}</td></>
            : <td colSpan={3} className="p-2 text-center text-industrial-red font-bold">Sin sueldo registrado</td>}
          <td className="p-2 whitespace-nowrap"><button type="button" className="btn-gris !py-0.5 !px-2" aria-label={`Editar esquema ${t.codigo}`} onClick={() => setEd({ t, e })}><i className="fa-solid fa-pen" /></button> {quitar(t)}</td></tr> })}
          {!tecs.some(t => t.en_nomina && t.tipo_personal === 'administrativo') && <tr><td colSpan={6} className="p-4 text-center text-slate-400">No hay personal administrativo en la nómina. Agréguelo abajo en «Fuera de la nómina».</td></tr>}</tbody></table></div>
      <div className="tarjeta p-3" data-fuera-nomina>
        <button type="button" className="text-xs font-bold text-industrial-navy flex items-center gap-1.5" onClick={() => setVerFuera(!verFuera)}><i className={`fa-solid ${verFuera ? 'fa-chevron-down' : 'fa-chevron-right'}`} />Fuera de la nómina ({fuera.length}): fichas activas que no cobran en esta nómina</button>
        {verFuera && <div className="divide-y divide-slate-100 mt-2">{fuera.map(t => <div key={t.id} className="flex items-center gap-2 py-1.5 text-xs" data-fuera={t.codigo}>
          <span className="flex-1"><b>{t.codigo}</b> · {t.nombres} <span className="text-slate-400">{t.cargo || ''} · {t.tipo_personal === 'administrativo' ? 'administrativo' : 'técnico'}</span></span>
          <button type="button" className="btn-gris !py-0.5 !px-2" aria-label={`Agregar ${t.codigo} a la nómina`} onClick={() => void marcar(t, true)}><i className="fa-solid fa-user-plus" />Agregar</button></div>)}
          {!fuera.length && <p className="text-slate-400 text-xs py-2">Todas las fichas activas están en la nómina.</p>}</div>}
      </div>
      {ed && <ModalEsquema t={ed.t} e={ed.e} onCerrar={() => setEd(null)} onGuardar={async p => { try { await rpc('guardar_esquema_nomina', { p: { ...p, tecnico_id: ed.t.id } }); toast('Esquema guardado', `${ed.t.codigo} · ${ed.t.nombres}`); setEd(null); await cargar() } catch (x) { toast('No se pudo', (x as Error).message, 'alerta') } }} />}
    </div>
  )
}

function ModalEsquema({ t, e, onCerrar, onGuardar }: { t: R; e?: R; onCerrar: () => void; onGuardar: (p: R) => Promise<void> }) {
  const [v, setV] = useState({ sueldo_base: String(e?.sueldo_base ?? ''), bono_piso0: String(e?.bono_piso0 ?? ''), bono_piso1: String(e?.bono_piso1 ?? '100'), bono_piso2: String(e?.bono_piso2 ?? '170'),
    incentivo_noche: String(e?.incentivo_noche ?? '0'), aplica_bono: e?.aplica_bono ?? true, acta_herramientas: e?.acta_herramientas || '', observacion: e?.observacion || '' })
  const n = (k: keyof typeof v) => <input aria-label={k} className="campo-texto" inputMode="decimal" value={v[k] as string} onChange={x => setV({ ...v, [k]: x.target.value })} />
  const adm = t.tipo_personal === 'administrativo'
  return (
    <Modal titulo={`Esquema de pago · ${t.codigo} ${t.nombres}`} icono="fa-sliders" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" onClick={() => void onGuardar({ ...v, sueldo_base: pNum(v.sueldo_base) || 0, bono_piso0: pNum(v.bono_piso0) || 0, bono_piso1: pNum(v.bono_piso1) || 0, bono_piso2: pNum(v.bono_piso2) || 0, incentivo_noche: pNum(v.incentivo_noche) || 0 })}>Guardar</button></>}>
      <div className="grid grid-cols-2 gap-3">
        <Campo etiqueta="Sueldo base ($)">{n('sueldo_base')}</Campo>
        <Campo etiqueta={adm ? 'Incentivo fijo ($)' : 'Incentivo / noche fijo ($)'}>{n('incentivo_noche')}</Campo>
        {!adm && <>
        <Campo etiqueta="Bono PISO 0 ($)">{n('bono_piso0')}</Campo>
        <Campo etiqueta="Bono PISO 1 ($, se suma)">{n('bono_piso1')}</Campo>
        <Campo etiqueta="Bono PISO 2 ($, se suma)">{n('bono_piso2')}</Campo>
        <Campo etiqueta="Acta de herramientas"><input type="date" className="campo-texto" value={v.acta_herramientas} onChange={x => setV({ ...v, acta_herramientas: x.target.value })} /></Campo></>}
      </div>
      {adm ? <p className="text-xs text-slate-500">Personal administrativo: cobra el sueldo base + horas extras validadas + incentivo; no tiene pisos por producción.</p>
        : <label className="flex items-center gap-2 text-xs font-bold"><input type="checkbox" checked={v.aplica_bono} onChange={x => setV({ ...v, aplica_bono: x.target.checked })} />Aplica el pago por producción (si no, solo base)</label>}
      <Campo etiqueta="Observación"><input className="campo-texto" value={v.observacion} onChange={x => setV({ ...v, observacion: x.target.value })} /></Campo>
    </Modal>
  )
}
