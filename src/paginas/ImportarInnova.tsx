import { useEffect, useMemo, useState } from 'react'
import { Link } from 'react-router-dom'
import { ok, supabase, mensajeError } from '../lib/supabase'
import { leerExcelInnova, lotesPorOT, type LineaInnova } from '../lib/innova'
import { numero } from '../lib/formato'
import { Aviso, Kpi, useMensaje } from '../components/ui'

interface TecPrevia { codigo: string; nombre: string; lineas: number; horas: number; tecnico_id: string | null; fuente: string | null }
interface Previa {
  ots: number; lineas: number; ya_importadas: number; a_importar: number; abiertas: string[]; horas: number
  sin_carro: { disco: string; ots: number }[]
  trabajos: { codigo: number; nombre: number; innova: number }
  trabajos_distintos: { codigo: number; nombre: number; innova: number }
  tecnicos: TecPrevia[]
}
interface Resultado { importadas: number; trabajos: number; ya_estaban: number; sin_carro: number; abiertas: number; por_codigo: number; por_nombre: number; historico: number; sin_tecnico: number }

const FUENTE: Record<string, string> = { guardado: 'elegido antes', codigo: 'mismo código', nombre: 'parecido por nombre' }

/** 111: importar las OT cerradas del Innova (solo el maestro). */
export default function ImportarInnova() {
  const [lineas, setLineas] = useState<LineaInnova[] | null>(null)
  const [archivo, setArchivo] = useState('')
  const [previa, setPrevia] = useState<Previa | null>(null)
  const [tecnicos, setTecnicos] = useState<{ id: string; codigo: string; nombres: string; activo: boolean }[]>([])
  const [mapa, setMapa] = useState<Record<string, string>>({})
  const [ocupado, setOcupado] = useState(false)
  const [avance, setAvance] = useState('')
  const [res, setRes] = useState<Resultado | null>(null)
  const msg = useMensaje()

  useEffect(() => {
    supabase.from('tecnicos').select('id,codigo,nombres,activo').order('nombres').then(r => setTecnicos(((r.data as any[]) || []).filter(t => t.activo)))
  }, [])

  const leer = async (f: File) => {
    msg.limpiar(); setPrevia(null); setRes(null); setOcupado(true); setArchivo(f.name)
    try {
      const l = await leerExcelInnova(f)
      setLineas(l)
      await revisar(l)
    } catch (e) { setLineas(null); msg.mal(mensajeError(e)) } finally { setOcupado(false) }
  }
  const revisar = async (l: LineaInnova[]) => {
    const p = ok(await supabase.rpc('innova_previa', { p_lineas: l })) as Previa
    setPrevia(p)
    setMapa(Object.fromEntries(p.tecnicos.map(t => [t.codigo, t.tecnico_id || ''])))
  }

  const importar = async () => {
    if (!lineas || !previa) return
    msg.limpiar(); setOcupado(true); setRes(null)
    const total: Resultado = { importadas: 0, trabajos: 0, ya_estaban: 0, sin_carro: 0, abiertas: 0, por_codigo: 0, por_nombre: 0, historico: 0, sin_tecnico: 0 }
    const lotes = lotesPorOT(lineas)
    try {
      for (let i = 0; i < lotes.length; i++) {
        setAvance(`Importando… parte ${i + 1} de ${lotes.length}`)
        const r = ok(await supabase.rpc('innova_importar', { p_lineas: lotes[i], p_tecnicos: mapa })) as Resultado
        for (const k of Object.keys(total) as (keyof Resultado)[]) total[k] += r[k] || 0
      }
      setRes(total)
      msg.ok(`Listo: se importaron ${total.importadas} OT con ${total.trabajos} trabajos.`)
      await revisar(lineas)
    } catch (e) {
      setRes(total)
      msg.mal('Se detuvo: ' + mensajeError(e) + ' Lo que ya entró queda guardado; puede volver a presionar Importar y seguirá con lo que falta.')
    } finally { setOcupado(false); setAvance('') }
  }

  const sinElegir = useMemo(() => (previa?.tecnicos || []).filter(t => !mapa[t.codigo]).length, [previa, mapa])
  const rango = useMemo(() => {
    const f = (lineas || []).map(l => l.fecha_cierre).filter(Boolean).sort() as string[]
    return f.length ? `${f[0].slice(0, 10)} al ${f[f.length - 1].slice(0, 10)}` : ''
  }, [lineas])

  return (
    <div className="space-y-4" data-importar-innova>
      <Aviso tipo="info">
        Suba el Excel de <b>trabajos</b> que saca del Innova. Primero verá una vista previa (no se guarda nada). Al presionar <b>Importar</b>,
        las OT cerradas entran como <b>entregadas</b>, con número <b>INN-</b> y la orden del Innova, sus trabajos, horas nominales y técnicos.
        Si sube el mismo archivo otra vez no se duplica nada. El precio del Innova queda solo como referencia en el trabajo.
      </Aviso>
      <label className="btn-azul inline-flex cursor-pointer">
        <i className="fa-solid fa-file-excel mr-2" />{archivo ? 'Elegir otro archivo' : 'Elegir el Excel del Innova'}
        <input type="file" accept=".xlsx,.xls" className="hidden" data-archivo-innova disabled={ocupado}
          onChange={e => { const f = e.target.files?.[0]; if (f) leer(f); e.target.value = '' }} />
      </label>
      {archivo && <span className="ml-3 text-sm text-slate-600">{archivo}{rango && ` · cierres del ${rango}`}</span>}
      {msg.vista}
      {ocupado && <Aviso tipo="info"><i className="fa-solid fa-spinner fa-spin mr-2" />{avance || 'Revisando el archivo…'}</Aviso>}

      {previa && (
        <div className="space-y-4" data-previa-innova>
          <div className="grid grid-cols-2 md:grid-cols-4 gap-3">
            <Kpi titulo="OT en el archivo" valor={numero(previa.ots)} icono="fa-file-lines" />
            <Kpi titulo="Listas para importar" valor={<span data-a-importar>{numero(previa.a_importar)}</span>} icono="fa-circle-check" tono="verde" />
            <Kpi titulo="Ya importadas antes" valor={numero(previa.ya_importadas)} icono="fa-clock-rotate-left" />
            <Kpi titulo="Horas nominales" valor={numero(previa.horas, 1)} icono="fa-stopwatch" tono="ambar" />
          </div>

          <div className="tarjeta p-4">
            <h3 className="font-semibold mb-2"><i className="fa-solid fa-screwdriver-wrench mr-2 text-slate-400" />Cómo se asocian los trabajos</h3>
            <ul className="text-sm space-y-1">
              <li><b>{numero(previa.trabajos.codigo)}</b> líneas con el mismo código del tempario.</li>
              <li><b>{numero(previa.trabajos.nombre)}</b> líneas con el mismo nombre del tempario.</li>
              <li><b>{numero(previa.trabajos.innova)}</b> líneas sin igual en el tempario ({numero(previa.trabajos_distintos.innova)} trabajos distintos):
                se guardan tal cual en la cápsula oculta <b>Histórico Innova</b>, con el nombre y las horas del Innova. Cuentan en los indicadores pero no aparecen al crear OT nuevas.</li>
            </ul>
          </div>

          {(previa.sin_carro.length > 0 || previa.abiertas.length > 0) && (
            <Aviso tipo="alerta">
              {previa.sin_carro.length > 0 && <div data-sin-carro>
                <b>Unidades que no existen en el sistema</b> (sus OT no se importan; créelas en <Link className="underline" to="/maestros/vehiculos">Maestros → Vehículos</Link> y vuelva a revisar):{' '}
                {previa.sin_carro.map(s => `${s.disco} (${s.ots} OT)`).join(', ')}.
              </div>}
              {previa.abiertas.length > 0 && <div className="mt-1"><b>OT sin fecha de cierre</b> (no se importan hasta que se cierren en el Innova): {previa.abiertas.join(', ')}.</div>}
            </Aviso>
          )}

          <div className="tarjeta p-4">
            <h3 className="font-semibold mb-1"><i className="fa-solid fa-user-gear mr-2 text-slate-400" />Técnicos del Innova → técnicos del sistema</h3>
            <p className="text-sm text-slate-500 mb-3">Elija una sola vez quién es cada código; el sistema lo recuerda para el próximo mes. Si deja “Sin técnico”, esas líneas entran sin técnico (no suman a nadie).</p>
            <div className="overflow-x-auto">
              <table className="w-full text-sm">
                <thead className="bg-slate-50 text-xs uppercase text-slate-500"><tr className="[&>th]:py-2 [&>th]:px-3 [&>th]:text-left"><th>Código Innova</th><th>Nombre en el Innova</th><th className="text-right">Líneas</th><th className="text-right">Horas</th><th>Técnico del sistema</th></tr></thead>
                <tbody>
                  {previa.tecnicos.map(t => (
                    <tr key={t.codigo} data-tec-innova={t.codigo} className="border-t border-slate-100 [&>td]:py-1.5 [&>td]:px-3">
                      <td className="font-mono">{t.codigo}</td>
                      <td>{t.nombre}</td>
                      <td className="text-right">{t.lineas}</td>
                      <td className="text-right">{numero(t.horas, 1)}</td>
                      <td>
                        <select className="campo-texto py-1" value={mapa[t.codigo] || ''} onChange={e => setMapa(m => ({ ...m, [t.codigo]: e.target.value }))}>
                          <option value="">— Sin técnico —</option>
                          {tecnicos.map(x => <option key={x.id} value={x.id}>{x.nombres}{x.codigo ? ` (${x.codigo})` : ''}</option>)}
                        </select>
                        {t.fuente && mapa[t.codigo] === t.tecnico_id && <span className="ml-2 text-xs text-slate-400">{FUENTE[t.fuente] || ''}</span>}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </div>

          <div className="flex flex-wrap items-center gap-3">
            <button type="button" className="btn-verde" data-importar disabled={ocupado || previa.a_importar === 0} onClick={importar}>
              <i className="fa-solid fa-file-import mr-2" />Importar {numero(previa.a_importar)} OT
            </button>
            {sinElegir > 0 && <span className="text-sm text-amber-700">{sinElegir} código(s) de técnico quedan “Sin técnico”.</span>}
          </div>
        </div>
      )}

      {res && (
        <div className="tarjeta p-4 text-sm" data-resultado-innova>
          <h3 className="font-semibold mb-2">Resultado</h3>
          <ul className="space-y-1">
            <li>OT importadas: <b>{res.importadas}</b> · trabajos: <b>{res.trabajos}</b></li>
            <li>Trabajos asociados por código: {res.por_codigo} · por nombre: {res.por_nombre} · en Histórico Innova: {res.historico}</li>
            <li>Líneas sin técnico: {res.sin_tecnico}</li>
            {res.ya_estaban > 0 && <li>Ya estaban importadas (no se tocaron): {res.ya_estaban}</li>}
            {res.sin_carro > 0 && <li>Sin unidad en el sistema (no entraron): {res.sin_carro}</li>}
          </ul>
          <p className="mt-2 text-slate-500">Vea los indicadores en <Link className="underline" to="/tableros">Tableros</Link> eligiendo el mes. Ojo: el % de utilización necesita la asistencia del mes (horas presentes), que el Innova no trae.</p>
        </div>
      )}
    </div>
  )
}
