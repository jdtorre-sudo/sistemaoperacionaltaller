/* eslint-disable @typescript-eslint/no-explicit-any */
// Portal del técnico: producción estándar e historial de trabajos (también los usa el supervisor en Tableros).
import { useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import { useSesion } from '../lib/sesion'
import { cargarCatalogos } from '../lib/catalogos'
import { fecha, nombreTaller, hm } from '../lib/formato'
import { fN } from '../lib/inventario'
import { calcularPeriodo, exportarExcel, exportarPDF, fCorta, leer, type Periodo } from '../lib/tableros'
import { Aviso, Cargando, Pildora, TituloSeccion } from '../components/ui'
import { Tarjeta } from '../components/TablaKardex'
import { Barras, BotonesExportar, usePeriodo } from '../components/Tableros'

type R = any
function useCorte() {
  const [corte, setCorte] = useState<number | null>(null)
  useEffect(() => { cargarCatalogos().then(c => setCorte(Number(c.config.periodo_produccion_dia_corte) || 24)).catch(() => setCorte(24)) }, [])
  return corte
}

// ======================================================================= Producción estándar
export default function MiProduccion() {
  const corte = useCorte()
  return (
    <section className="space-y-5">
      <TituloSeccion icono="fa-chart-line" titulo="Producción estándar" subtitulo="Valoración de la producción generada por los trabajos terminados donde usted participó." />
      {corte == null ? <Cargando /> : <ProduccionTecnico corte={corte} />}
    </section>
  )
}

export function ProduccionTecnico({ tecnicoId, corte }: { tecnicoId?: string; corte: number }) {
  const { perfil } = useSesion()
  const per = usePeriodo('periodo', corte)
  const [d, setD] = useState<R | null>(null)
  const [error, setError] = useState('')
  const [hist, setHist] = useState<{ p: Periodo; d: R }[] | null>(null)
  useEffect(() => {
    setD(null); setError('')
    leer('produccion_tecnico', { p_tecnico: tecnicoId || null, p_desde: per.desde, p_hasta: per.hasta }).then(setD).catch(e => setError((e as Error).message))
  }, [tecnicoId, per.desde, per.hasta])
  useEffect(() => {
    // Últimos 5 períodos oficiales (24 a 23)
    const ps: Periodo[] = []; let ref = calcularPeriodo('periodo', undefined, corte).desde
    for (let i = 0; i < 5; i++) { const p = calcularPeriodo('periodo', ref, corte); ps.push(p); const x = new Date(p.desde + 'T12:00:00'); x.setDate(x.getDate() - 1); ref = x.toISOString().slice(0, 10) }
    Promise.all(ps.map(p => leer('produccion_tecnico', { p_tecnico: tecnicoId || null, p_desde: p.desde, p_hasta: p.hasta }).then(d => ({ p, d }))))
      .then(setHist).catch(() => setHist([]))
  }, [tecnicoId, corte])
  if (error) return <Aviso tipo="alerta">{error}</Aviso>
  const datos = (d?.dias || []) as R[]
  const hoy = new Date().toLocaleDateString('en-CA', { timeZone: 'America/Guayaquil' })
  // Todos los días del período hasta hoy (los días sin trabajos quedan en cero), como el portal del técnico.
  const grafico = datos.filter(x => x.fecha <= hoy || Number(x.horas) > 0)
  const nombre = d?.tecnico ? `${d.tecnico.codigo} · ${d.tecnico.nombres}` : ''
  const exp = () => {
    const kpis: [string, string | number][] = [['Técnico', nombre], ['Producción acumulada (h estándar)', Number(d.horas)], ['Trabajos realizados', Number(d.trabajos)],
      ['Imprevistos aprobados (h)', Number(d.imprevistos)], ['Horas presentes', Number(d.presentes)], ['Utilización %', d.utilizacion == null ? '—' : Number(d.utilizacion)]]
    const sec = [{ titulo: 'Producción por día', cab: ['Fecha', 'Horas estándar', 'Trabajos', 'Imprevistos (h)', 'Horas presentes', 'Asistencia'], num: [1, 2, 3, 4],
      filas: datos.map(x => [fecha(x.fecha), Number(x.horas), Number(x.trabajos), Number(x.imprevistos), x.presentes == null ? '' : Number(x.presentes), (x.estado || '') + (x.reemplazo ? ' · supervisor de reemplazo' : '')]) }]
    return { kpis, sec }
  }
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-2">{per.vista}
        <BotonesExportar deshabilitado={!d} excel={() => { const e = exp(); exportarExcel(`produccion_${d.tecnico.codigo}_${per.desde}`, 'PRODUCCIÓN ESTÁNDAR ' + nombre, per.label, e.kpis, e.sec) }}
          pdf={() => { const e = exp(); exportarPDF('Producción estándar · ' + nombre, per.label, e.kpis, e.sec, perfil?.nombre_completo) }} />
      </div>
      {!d ? <Cargando /> : <>
        <div className="grid grid-cols-2 lg:grid-cols-4 gap-2">
          <Tarjeta k="Producción acumulada" v={hm(d.horas) + ' h'} s="horas estándar de trabajos terminados" tono="azul" />
          <Tarjeta k="Trabajos realizados" v={fN(d.trabajos, 0)} s="intervenciones terminadas en el período" />
          <Tarjeta k="Imprevistos aprobados" v={hm(d.imprevistos) + ' h'} s="afectación reconocida por jefatura" tono="alerta" />
          <Tarjeta k="Utilización" v={d.utilizacion == null ? '—' : fN(d.utilizacion, 1) + '%'} s={`(estándar + imprevistos) ÷ ${hm(d.presentes)} h presentes`} tono="ok" />
        </div>
        <div className="tarjeta p-4 space-y-2">
          <h3 className="font-extrabold text-industrial-navy text-sm">Evolución diaria de horas estándar acreditadas</h3>
          <Barras datos={grafico.map(x => ({ k: fCorta(x.fecha), v: Number(x.horas), t: fecha(x.fecha) + (x.reemplazo ? ' · supervisor de reemplazo (100 %)' : ''), c: x.reemplazo ? '#7c3aed' : undefined }))} />
          {Number(d.dias_reemplazo) > 0 && <p className="text-[11px] text-violet-700 font-bold" data-dias-reemplazo><i className="fa-solid fa-user-tie mr-1" />Barras violetas: {d.dias_reemplazo} día(s) como supervisor de reemplazo. Esos días cuentan al 100 % (sus horas presentes).</p>}
        </div>
        <Aviso tipo="info"><b>Aclaración:</b> la producción estándar suma los tiempos de referencia de los trabajos terminados (su parte, si fueron varios técnicos). No son horas reloj ni define por sí sola bonificaciones; los imprevistos aprobados no le restan producción.</Aviso>
      </>}
      <div className="space-y-2">
        <h3 className="font-extrabold text-industrial-navy text-sm">Últimos períodos oficiales ({corte} al {corte - 1})</h3>
        {!hist ? <Cargando /> : hist.map(({ p, d: h }, i) => (
          <div key={p.desde} className="tarjeta p-3 flex flex-wrap items-center gap-3 text-xs">
            <b className="text-industrial-navy w-56">{p.label.replace('Período ', '')}</b>
            {i === 0 && <Pildora tipo="info">EN CURSO</Pildora>}
            <span>Producción: <b>{hm(h.horas)} h</b></span><span>Trabajos: <b>{fN(h.trabajos, 0)}</b></span>
            <span>Imprevistos: <b>{hm(h.imprevistos)} h</b></span><span>Utilización: <b>{h.utilizacion == null ? '—' : fN(h.utilizacion, 1) + '%'}</b></span>
          </div>
        ))}
      </div>
    </div>
  )
}

// ======================================================================= Historial de trabajos
export function MiHistorial() {
  const corte = useCorte()
  return (
    <section className="space-y-5">
      <TituloSeccion icono="fa-clock-rotate-left" titulo="Historial de trabajos" subtitulo="Sus intervenciones en las OT, con su parte de las horas estándar." />
      {corte == null ? <Cargando /> : <HistorialTecnico corte={corte} />}
    </section>
  )
}

export function HistorialTecnico({ tecnicoId, corte }: { tecnicoId?: string; corte: number }) {
  const { perfil } = useSesion()
  const per = usePeriodo('periodo', corte)
  const [filas, setFilas] = useState<R[] | null>(null)
  const [error, setError] = useState('')
  useEffect(() => {
    setFilas(null); setError('')
    leer<R[]>('historial_tecnico', { p_tecnico: tecnicoId || null, p_desde: per.desde, p_hasta: per.hasta }).then(setFilas).catch(e => setError((e as Error).message))
  }, [tecnicoId, per.desde, per.hasta])
  if (error) return <Aviso tipo="alerta">{error}</Aviso>
  const tot = (filas || []).filter(f => f.estado === 'terminado').reduce((a, f) => a + Number(f.mis_horas), 0)
  const sec = () => [{ titulo: 'Historial de trabajos', cab: ['Fecha', 'OT', 'Vehículo', 'Taller', 'Componente', 'Elemento', 'Intervención', 'Cantidad', 'Estado', 'Técnicos', 'Horas del trabajo', 'Mis horas'], num: [7, 10, 11],
    filas: (filas || []).map(f => [fecha(f.fecha), f.ot_numero, f.vehiculo || '', nombreTaller(f.taller), f.sistema || '', f.elemento || '', f.intervencion, Number(f.cantidad), f.estado, f.tecnicos, Number(f.horas_trabajo), Number(f.mis_horas)]) }]
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-2">{per.vista}
        <BotonesExportar deshabilitado={!filas} excel={() => exportarExcel(`historial_${per.desde}`, 'HISTORIAL DE TRABAJOS', per.label, [['Trabajos', filas!.length], ['Horas estándar (terminados)', tot]], sec())}
          pdf={() => exportarPDF('Historial de trabajos', per.label, [['Trabajos', filas!.length], ['Horas estándar (terminados)', Math.round(tot * 100) / 100]], sec(), perfil?.nombre_completo)} />
      </div>
      {filas && filas.length > 0 && <div className="flex flex-wrap items-center gap-1.5 text-[11px]" data-ot-del-tecnico>
        <b className="text-slate-600">Trabajó en {new Set(filas.map(f => f.orden_trabajo_id)).size} OT:</b>
        {[...new Map(filas.map(f => [f.orden_trabajo_id, f])).values()].map(f => <Link key={f.orden_trabajo_id} to={`/ot/${f.orden_trabajo_id}`} className="px-2 py-0.5 rounded-full bg-sky-50 border border-sky-200 text-industrial-blue font-bold hover:border-industrial-blue">{f.ot_numero}{f.vehiculo ? ` · ${f.vehiculo}` : ''}</Link>)}
      </div>}
      {!filas ? <Cargando /> : (
        <div className="tarjeta overflow-x-auto"><table className="w-full text-xs">
          <thead className="bg-slate-50 text-[10px] uppercase text-slate-500"><tr><th className="p-2 text-left">Fecha</th><th className="p-2 text-left">Vehículo</th><th className="p-2 text-left">Orden</th><th className="p-2 text-left">Componente</th><th className="p-2 text-left">Intervención ejecutada</th><th className="p-2 text-left">Técnicos</th><th className="p-2 text-right">Prod. estándar</th></tr></thead>
          <tbody className="divide-y divide-slate-100">
            {filas.map((f, i) => (
              <tr key={i}><td className="p-2 whitespace-nowrap">{fecha(f.fecha)}</td><td className="p-2 font-bold">{f.vehiculo || '—'}</td>
                <td className="p-2"><Link className="text-industrial-blue font-bold hover:underline" to={`/ot/${f.orden_trabajo_id}`}>{f.ot_numero}</Link></td>
                <td className="p-2">{f.sistema}{f.elemento ? <span className="text-slate-400"> · {f.elemento}</span> : null}</td>
                <td className="p-2">{f.intervencion}{Number(f.cantidad) !== 1 && <span className="text-slate-500"> × {fN(f.cantidad)}</span>} {f.estado !== 'terminado' && <Pildora tipo="alerta">{f.estado === 'en_proceso' ? 'En proceso' : 'Pendiente'}</Pildora>}</td>
                <td className="p-2">{f.tecnicos}</td>
                <td className="p-2 text-right font-bold">{hm(f.mis_horas)} h{Number(f.horas_trabajo) !== Number(f.mis_horas) && <span className="block text-[10px] text-slate-400 font-normal">de {hm(f.horas_trabajo)} h</span>}</td></tr>
            ))}
            {!filas.length && <tr><td colSpan={7} className="p-4 text-center text-slate-400">Sin trabajos en el período.</td></tr>}
          </tbody>
          {filas.length > 0 && <tfoot><tr className="bg-slate-50 font-bold"><td colSpan={6} className="p-2 text-right">Total terminados</td><td className="p-2 text-right">{hm(tot)} h</td></tr></tfoot>}
        </table></div>
      )}
    </div>
  )
}
