// Saldo inicial — conteo oficial 1 de agosto 2026 (bloqueado).
import { useEffect, useMemo, useState } from 'react'
import { supabase, ok } from '../../lib/supabase'
import { useSesion } from '../../lib/sesion'
import { fM, fN, norm } from '../../lib/inventario'
import { Aviso, Cargando } from '../../components/ui'
import { ChipsFiltro, PildoraTipo, TablaKardex, type Col } from '../../components/TablaKardex'

interface Fila {
  id: string; codigo: string | null; nombre: string; tipo: string; saldo_sistema: number | null; conteo_fisico: number; diferencia: number
  observacion: string | null; fecha_creacion: string | null; costo: number | null; valor_ajustar: number | null; criterio: string | null; nota: string | null; conteo_steven: number | null
}

export default function SaldoInicial() {
  const { tiene } = useSesion()
  const costos = tiene('ver_costos')
  const [filas, setFilas] = useState<Fila[] | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [q, setQ] = useState(''); const [tipo, setTipo] = useState('')

  useEffect(() => {
    (async () => {
      const out: Fila[] = []
      for (let d = 0; ; d += 1000) {
        const r = ok(await supabase.from('v_saldo_inicial').select('*').order('nombre').range(d, d + 999)) as Fila[]
        out.push(...r); if (r.length < 1000) break
      }
      setFilas(out)
    })().catch(e => setError((e as Error).message))
  }, [])

  const vis = useMemo(() => (filas || []).filter(r => (!tipo || r.tipo === tipo) && (!q || norm([r.codigo, r.nombre, r.criterio, r.nota, r.observacion].join(' ')).includes(norm(q)))), [filas, q, tipo])
  const resumen = (campo: 'criterio' | 'nota') => {
    const m = new Map<string, { n: number; v: number }>()
    for (const r of filas || []) { const k = r[campo] || '(vacío)'; const o = m.get(k) || { n: 0, v: 0 }; o.n++; o.v += Number(r.valor_ajustar || 0); m.set(k, o) }
    return [...m.entries()]
  }

  if (error) return <Aviso tipo="mal">{error}</Aviso>
  if (!filas) return <Cargando />

  const cols: Col<Fila>[] = [
    { k: 'codigo', h: 'Código' }, { k: 'nombre', h: 'Artículo', cls: 'min-w-[240px]' }, { k: 'tipo', h: 'Tipo', render: r => <PildoraTipo tipo={r.tipo} /> },
    { k: 'saldo_sistema', h: 'Saldo sist al corte', num: true }, { k: 'conteo_fisico', h: 'Conteo inicial físico', num: true },
    { k: 'diferencia', h: 'Diferencia', num: true, cls: r => Number(r.diferencia) < 0 ? 'text-industrial-red font-bold' : Number(r.diferencia) > 0 ? 'text-emerald-600 font-bold' : '' },
    { k: 'observacion', h: 'Observaciones' }, { k: 'fecha_creacion', h: 'Fecha creación', fecha: true },
    ...(costos ? [{ k: 'costo', h: 'Costo', dinero: true }, { k: 'valor_ajustar', h: 'Valor a ajustar', dinero: true, cls: (r: Fila) => Number(r.valor_ajustar) < 0 ? 'text-industrial-red' : '' }] as Col<Fila>[] : []),
    { k: 'criterio', h: 'Criterio a tomar' }, { k: 'nota', h: 'Nota 1' }, { k: 'conteo_steven', h: 'Conteo Steven', num: true }
  ]

  const tablaResumen = (titulo: string, datos: [string, { n: number; v: number }][]) => (
    <div className="tarjeta p-4">
      <table className="w-full text-xs">
        <thead><tr className="text-[10px] uppercase text-slate-400"><th className="text-left py-1">{titulo}</th><th className="text-right">Cantidad</th>{costos && <th className="text-right">Valor a ajustar</th>}</tr></thead>
        <tbody>
          {datos.map(([k, o]) => <tr key={k} className="border-t border-slate-100"><td className="py-1.5">{k}</td><td className="text-right">{fN(o.n, 0)}</td>{costos && <td className={'text-right ' + (o.v < 0 ? 'text-industrial-red' : '')}>{fM(o.v)}</td>}</tr>)}
          <tr className="border-t-2 border-slate-200 font-bold"><td className="py-1.5">Total</td><td className="text-right">{fN(datos.reduce((a, [, o]) => a + o.n, 0), 0)}</td>{costos && <td className="text-right">{fM(datos.reduce((a, [, o]) => a + o.v, 0))}</td>}</tr>
        </tbody>
      </table>
    </div>
  )

  return (
    <div className="space-y-4">
      <div>
        <h3 className="font-extrabold text-industrial-navy">Saldo inicial — conteo oficial 1 de agosto 2026 <i className="fa-solid fa-lock text-slate-400 text-xs ml-1" /></h3>
        <p className="text-xs text-slate-500">Línea base oficial del control. Está bloqueada: no se modifica. Todo saldo se calcula como conteo inicial + entradas − salidas.</p>
      </div>
      {!filas.length && <Aviso tipo="info">Todavía no hay saldo inicial. El maestro debe importar el kardex (pestaña Importar kardex).</Aviso>}
      <div className="grid md:grid-cols-2 gap-3">{tablaResumen('Criterio a tomar', resumen('criterio'))}{tablaResumen('Nota 1', resumen('nota'))}</div>
      <div className="flex flex-wrap items-center gap-2">
        <input className="campo-texto max-w-xs" placeholder="Buscar código, artículo, criterio…" value={q} onChange={e => setQ(e.target.value)} />
        <ChipsFiltro opciones={[['', 'Todos'], ['CONTABLE', 'Contables'], ['EXTRACONTABLE', 'Extracontables']]} valor={tipo} onChange={setTipo} />
        <span className="text-xs text-slate-500 ml-auto">{fN(vis.length, 0)} líneas</span>
      </div>
      <TablaKardex cols={cols} filas={vis} />
    </div>
  )
}
