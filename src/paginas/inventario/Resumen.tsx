// Resumen e indicadores del inventario (grupo "Indicadores de inventario" del kardex).
// Los indicadores de despachos, insumos, componentes y gestión de bodega llegan en la entrega 3c.
import { useEffect, useMemo, useState } from 'react'
import { supabase, ok } from '../../lib/supabase'
import { useSesion } from '../../lib/sesion'
import { fD, fM, fN, finMes, mesesDesdeInicio, nombreMes, sumarDias } from '../../lib/inventario'
import { hoyISO } from '../../lib/formato'
import { Aviso } from '../../components/ui'
import { Tarjeta } from '../../components/TablaKardex'
import { useInventario } from '../Inventarios'

interface MesMov { mes: string; lineas: number; entradas: number; salidas: number; valor_salidas: number | null }

function Grupo({ id, titulo, sub, children, abierto = true }: { id: string; titulo: string; sub: string; children: React.ReactNode; abierto?: boolean }) {
  const ini = (() => { try { const v = localStorage.getItem('grp_' + id); return v === null ? abierto : v === '1' } catch { return abierto } })()
  return (
    <details className="tarjeta" open={ini} onToggle={e => { try { localStorage.setItem('grp_' + id, (e.target as HTMLDetailsElement).open ? '1' : '0') } catch { /* */ } }}>
      <summary className="cursor-pointer px-4 py-3 flex flex-wrap items-baseline gap-2">
        <span className="font-extrabold text-industrial-navy text-sm">{titulo}</span><span className="text-xs text-slate-400">{sub}</span>
      </summary>
      <div className="px-4 pb-4 space-y-3">{children}</div>
    </details>
  )
}

export default function Resumen() {
  const { saldos, abrirArticulo } = useInventario()
  const { tiene } = useSesion()
  const costos = tiene('ver_costos')
  const hoy = hoyISO()
  const meses = mesesDesdeInicio(hoy)
  const [mes, setMes] = useState(meses[0])
  const [porMes, setPorMes] = useState<MesMov[]>([])
  const [sinS3, setSinS3] = useState<number | null>(null)

  useEffect(() => {
    supabase.from('v_movimientos_por_mes').select('*').order('mes', { ascending: false }).then(r => setPorMes((r.data || []) as MesMov[]))
  }, [])
  useEffect(() => {
    supabase.from('v_movimientos_inventario').select('id', { count: 'exact', head: true })
      .eq('anulado', false).eq('tipo', 'CONTABLE').gt('salida', 0).is('ajuste', null).is('ajuste_mes', null).or('s3.is.null,s3.eq.')
      .gte('fecha', mes + '-01').lte('fecha', finMes(mes))
      .then(r => { ok(r); setSinS3(r.count ?? 0) }, () => setSinS3(null))
  }, [mes])

  const k = useMemo(() => {
    const cont = saldos.filter(s => s.tipo === 'CONTABLE')
    let conStock = 0, sinStock = 0, neg = 0, negC = 0, valor = 0, bajoMin = 0
    for (const s of saldos) {
      if (s.saldo > 0) conStock++; else if (s.saldo === 0) sinStock++; else { neg++; if (s.tipo === 'CONTABLE') negC++ }
      if (s.tipo === 'CONTABLE' && s.saldo > 0) valor += s.valor || 0
      if (s.minimo !== null && s.saldo < Number(s.minimo)) bajoMin++
    }
    const lim = sumarDias(hoy, -60)
    const inmov = cont.filter(s => s.saldo > 0 && (!s.ultimo_movimiento || s.ultimo_movimiento < lim)).sort((a, b) => (b.valor || 0) - (a.valor || 0))
    const negativos = cont.filter(s => s.saldo < 0).sort((a, b) => a.saldo - b.saldo)
    return { total: saldos.length, cont: cont.length, ext: saldos.length - cont.length, conStock, sinStock, neg, negC, valor, bajoMin, inmov, negativos }
  }, [saldos, hoy])

  if (!saldos.length) return <Aviso tipo="info">Todavía no hay artículos. El maestro debe importar el kardex (pestaña <b>Importar kardex</b>).</Aviso>

  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center gap-2">
        <h3 className="font-extrabold text-industrial-navy">Resumen e indicadores</h3>
        <select className="campo-texto w-auto" value={mes} onChange={e => setMes(e.target.value)}>{meses.map(m => <option key={m} value={m}>{nombreMes(m)}</option>)}</select>
        <span className="text-xs text-slate-500">Datos al {fD(hoy)}</span>
      </div>

      <Grupo id="inv" titulo="📦 Indicadores de inventario" sub="stock, valor, negativos y sin movimiento">
        <div className="grid grid-cols-2 lg:grid-cols-4 gap-2">
          <Tarjeta k="Artículos totales" v={fN(k.total, 0)} s="contables + extracontables" />
          <Tarjeta k="Contables" v={fN(k.cont, 0)} s="con código en sistema" tono="azul" />
          <Tarjeta k="Extracontables" v={fN(k.ext, 0)} s="control físico" />
          {costos ? <Tarjeta k="Valor inventario contable" v={fM(k.valor)} s="saldo > 0 × costo" tono="ok" /> : <Tarjeta k="Valor inventario contable" v="—" s="requiere permiso Ver costos" />}
        </div>
        <div className="grid grid-cols-2 lg:grid-cols-6 gap-2">
          <Tarjeta k="Con stock" v={fN(k.conStock, 0)} />
          <Tarjeta k="Sin stock" v={fN(k.sinStock, 0)} />
          <Tarjeta k="En negativo" v={fN(k.neg, 0)} s={`${fN(k.negC, 0)} contables · revisar registro`} tono="mal" />
          <Tarjeta k="Bajo el mínimo" v={fN(k.bajoMin, 0)} s="según MÍNIMO en Saldo actual" tono="alerta" />
          <Tarjeta k="Contables sin movimiento 60+ días" v={fN(k.inmov.length, 0)} s={costos ? `${fM(k.inmov.reduce((a, s) => a + (s.valor || 0), 0))} inmovilizado` : undefined} tono={k.inmov.length ? 'alerta' : undefined} />
          <Tarjeta k="Salidas contables sin S3" v={sinS3 === null ? '…' : fN(sinS3, 0)} s={nombreMes(mes)} tono={sinS3 ? 'alerta' : 'ok'} />
        </div>
        <div className="grid lg:grid-cols-2 gap-3">
          <div className="border border-slate-200 rounded-xl p-3">
            <h4 className="font-bold text-xs text-industrial-navy mb-2">Movimientos por mes</h4>
            <table className="w-full text-xs">
              <thead className="text-[10px] uppercase text-slate-400"><tr><th className="text-left py-1">Mes</th><th className="text-right">Líneas</th><th className="text-right">Entradas</th><th className="text-right">Salidas</th>{costos && <th className="text-right">Valor salidas contables</th>}</tr></thead>
              <tbody>{porMes.map(m => (
                <tr key={m.mes} className="border-t border-slate-100"><td className="py-1.5">{nombreMes(m.mes)}</td><td className="text-right">{fN(m.lineas, 0)}</td><td className="text-right">{fN(m.entradas, 0)}</td><td className="text-right">{fN(m.salidas, 0)}</td>{costos && <td className="text-right">{fM(m.valor_salidas)}</td>}</tr>
              ))}</tbody>
            </table>
          </div>
          <div className="border border-slate-200 rounded-xl p-3">
            <h4 className="font-bold text-xs text-industrial-navy mb-2">Artículos contables con saldo negativo</h4>
            <div className="max-h-64 overflow-auto custom-scrollbar">
              <table className="w-full text-xs">
                <tbody>{k.negativos.slice(0, 40).map(s => (
                  <tr key={s.id} className="border-t border-slate-100 cursor-pointer hover:bg-slate-50" onClick={() => abrirArticulo(s.id)}>
                    <td className="py-1.5">{s.codigo}</td><td>{s.nombre}</td><td className="text-right text-industrial-red font-bold">{fN(s.saldo)}</td>
                  </tr>
                ))}</tbody>
              </table>
              {!k.negativos.length && <p className="text-xs text-slate-400">Ninguno.</p>}
            </div>
          </div>
        </div>
        <div className="border border-slate-200 rounded-xl p-3">
          <h4 className="font-bold text-xs text-industrial-navy mb-2">Inventario inmovilizado (contables sin movimiento 60+ días)</h4>
          <div className="max-h-64 overflow-auto custom-scrollbar">
            <table className="w-full text-xs">
              <thead className="text-[10px] uppercase text-slate-400"><tr><th className="text-left py-1">Código</th><th className="text-left">Artículo</th><th className="text-right">Saldo</th>{costos && <th className="text-right">Valor</th>}<th className="text-right">Último movimiento</th></tr></thead>
              <tbody>{k.inmov.slice(0, 50).map(s => (
                <tr key={s.id} className="border-t border-slate-100 cursor-pointer hover:bg-slate-50" onClick={() => abrirArticulo(s.id)}>
                  <td className="py-1.5">{s.codigo}</td><td>{s.nombre}</td><td className="text-right">{fN(s.saldo)}</td>{costos && <td className="text-right">{fM(s.valor)}</td>}<td className="text-right">{s.ultimo_movimiento ? fD(s.ultimo_movimiento) : 'sin movimientos'}</td>
                </tr>
              ))}</tbody>
            </table>
          </div>
        </div>
      </Grupo>

      {[['desp', '🚚 Indicadores de despachos', 'volumen por día, móviles atendidos y despachos repetidos'],
        ['ins', '💲 Indicadores de insumos', 'valor descargado y artículos más consumidos'],
        ['comp', '🛠️ Indicadores de componentes', 'cambios, frecuencias, vencidos y costo por sistema'],
        ['ges', '📋 Gestión de bodega', 'conteos, ajustes, herramientas, compras y cuadre mensual']].map(([id, t, s]) => (
        <Grupo key={id} id={id} titulo={t} sub={s} abierto={false}>
          <p className="text-xs text-slate-400 font-semibold">Llega en la entrega 3c, junto con su pestaña y sus reportes en Excel y PDF.</p>
        </Grupo>
      ))}
    </div>
  )
}
