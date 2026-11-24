/* eslint-disable @typescript-eslint/no-explicit-any */
// Resumen e indicadores del kardex (mismos grupos: inventario, despachos, insumos, componentes y gestión).
import { useMemo, useState } from 'react'
import { useSesion } from '../../lib/sesion'
import { addDays, cierreStats, costoLinea, despachosMes, monthEnd, norm, prevData, repetidos, saldos, sal0, salidasReales, sinMovimiento, SIS, SISN, today, topInsumos, vehInfo, weekStart, type Foto } from '../../lib/motor'
import { fD, fM, fN, mesesDesdeInicio, nombreMes } from '../../lib/inventario'
import { repCompExcel, repCompPDF, repInvExcel, repInvPDF } from '../../lib/reportesKardex'
import { Aviso, Pildora } from '../../components/ui'
import { ChipsFiltro, PildoraTipo, TablaKardex, Tarjeta, type Col } from '../../components/TablaKardex'
import { ModalPeriodo } from '../../components/KardexComunes'
import { useInventario } from '../Inventarios'

type R = any

function Grupo({ id, titulo, sub, children, abierto, onToggle }: { id: string; titulo: string; sub: string; children: React.ReactNode; abierto: boolean; onToggle: (id: string, o: boolean) => void }) {
  return (
    <details className="tarjeta" open={abierto} onToggle={e => onToggle(id, (e.target as HTMLDetailsElement).open)}>
      <summary className="cursor-pointer px-4 py-3 flex flex-wrap items-baseline gap-2"><span className="font-extrabold text-industrial-navy text-sm">{titulo}</span><span className="text-xs text-slate-400">{sub}</span></summary>
      {abierto && <div className="px-4 pb-4 space-y-3">{children}</div>}
    </details>
  )
}
const Tabla = ({ cab, filas, num = [] }: { cab: string[]; filas: React.ReactNode[][]; num?: number[] }) => (
  <table className="w-full text-xs">
    <thead className="text-[10px] uppercase text-slate-400"><tr>{cab.map((h, i) => <th key={i} className={'py-1 ' + (num.includes(i) ? 'text-right' : 'text-left')}>{h}</th>)}</tr></thead>
    <tbody>{filas.map((f, j) => <tr key={j} className="border-t border-slate-100">{f.map((c, i) => <td key={i} className={'py-1.5 ' + (num.includes(i) ? 'text-right' : '')}>{c}</td>)}</tr>)}
      {!filas.length && <tr><td colSpan={cab.length} className="py-2 text-slate-400">Sin datos</td></tr>}</tbody>
  </table>
)
const Panel = ({ titulo, children }: { titulo: string; children: React.ReactNode }) => <div className="border border-slate-200 rounded-xl p-3"><h4 className="font-bold text-xs text-industrial-navy mb-2">{titulo}</h4>{children}</div>

export default function Resumen() {
  const { foto, abrirArticulo } = useInventario()
  const { tiene, perfil } = useSesion()
  const costos = tiene('ver_costos')
  const hoy = today(), meses = mesesDesdeInicio(hoy)
  const [mes, setMes] = useState(meses[0])
  const [rep, setRep] = useState<'' | 'inv' | 'comp'>('')
  const [abiertos, setAbiertos] = useState<Record<string, boolean>>(() => { try { return JSON.parse(localStorage.getItem('resumen_grupos') || '') } catch { return { inv: true, desp: true, ins: false, comp: false, ges: false } } })
  const toggle = (id: string, o: boolean) => { const n = { ...abiertos, [id]: o }; setAbiertos(n); try { localStorage.setItem('resumen_grupos', JSON.stringify(n)) } catch { /* */ } }
  const todos = (o: boolean) => { const n = { inv: o, desp: o, ins: o, comp: o, ges: o }; setAbiertos(n); try { localStorage.setItem('resumen_grupos', JSON.stringify(n)) } catch { /* */ } }
  if (!foto) return null
  if (!foto.items.size) return <Aviso tipo="info">Todavía no hay artículos. El maestro debe importar el kardex (pestaña <b>Importar kardex</b>).</Aviso>
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center gap-2">
        <h3 className="font-extrabold text-industrial-navy">Resumen e indicadores</h3>
        <select className="campo-texto w-auto" value={mes} onChange={e => setMes(e.target.value)}>{meses.map(m => <option key={m} value={m}>{nombreMes(m)}</option>)}</select>
        <span className="text-xs text-slate-500">Datos al {fD(hoy)}</span><span className="flex-1" />
        <button type="button" className="btn-gris" onClick={() => todos(true)}>Expandir todo</button><button type="button" className="btn-gris" onClick={() => todos(false)}>Contraer todo</button>
        <button type="button" className="btn-gris" onClick={() => setRep('inv')}><i className="fa-solid fa-file-lines" />Reporte de gestión de inventario</button>
        <button type="button" className="btn-gris" onClick={() => setRep('comp')}><i className="fa-solid fa-file-lines" />Reporte de componentes</button>
      </div>
      <Grupo id="inv" titulo="📦 Indicadores de inventario" sub="stock, valor, negativos, sin movimiento y cuadre" abierto={!!abiertos.inv} onToggle={toggle}><Inventario F={foto} mes={mes} costos={costos} abrir={abrirArticulo} /></Grupo>
      <Grupo id="desp" titulo="🚚 Indicadores de despachos" sub="volumen por día, móviles atendidos y despachos repetidos" abierto={!!abiertos.desp} onToggle={toggle}><Despachos F={foto} mes={mes} costos={costos} /></Grupo>
      <Grupo id="ins" titulo="💲 Indicadores de insumos" sub="valor descargado y artículos más consumidos" abierto={!!abiertos.ins} onToggle={toggle}><Insumos F={foto} mes={mes} costos={costos} /></Grupo>
      <Grupo id="comp" titulo="🛠️ Indicadores de componentes" sub="cambios, frecuencias, vencidos y costo por sistema" abierto={!!abiertos.comp} onToggle={toggle}><ComponentesInd F={foto} mes={mes} costos={costos} /></Grupo>
      <Grupo id="ges" titulo="📋 Gestión de bodega" sub="conteos, ajustes, herramientas y compras" abierto={!!abiertos.ges} onToggle={toggle}><Gestion F={foto} mes={mes} costos={costos} /></Grupo>
      {rep && <ModalPeriodo titulo={rep === 'inv' ? 'Reporte de gestión de inventario' : 'Reporte de componentes'} conSistemas={rep === 'comp'} onCerrar={() => setRep('')}
        onGenerar={(p, f) => rep === 'inv' ? (f === 'xlsx' ? repInvExcel(foto, p) : repInvPDF(foto, p, perfil?.nombre_completo)) : (f === 'xlsx' ? repCompExcel(foto, p) : repCompPDF(foto, p, perfil?.nombre_completo))} />}
    </div>
  )
}

function Inventario({ F, mes, costos, abrir }: { F: Foto; mes: string; costos: boolean; abrir: (id: string) => void }) {
  const d = useMemo(() => {
    const S = saldos(F), items = [...F.items.values()]
    let conStock = 0, sinStock = 0, neg = 0, valor = 0, bajoMin = 0, negC = 0
    for (const it of items) { const s = (S.get(it.id) || sal0).saldo; if (s > 0) conStock++; else if (s === 0) sinStock++; else { neg++; if (it.tipo === 'CONTABLE') negC++ } if (it.tipo === 'CONTABLE' && s > 0) valor += s * (it.costo || 0); if (it.min != null && s < it.min) bajoMin++ }
    const sm = sinMovimiento(F, 60)
    const sinS3 = F.movs.filter(m => m.fecha?.startsWith(mes) && m.sal > 0 && !m.s3 && !m.ajuste && !m.ajusteMes && F.items.get(m.itemId)?.tipo === 'CONTABLE')
    const pm = new Map<string, R>(); for (const m of F.movs) { if (m.ajuste || m.ajusteMes) continue; const k = (m.fecha || '').slice(0, 7); let o = pm.get(k); if (!o) { o = { n: 0, ent: 0, sal: 0, vsal: 0 }; pm.set(k, o) } o.n++; o.ent += m.ent > 0 ? 1 : 0; o.sal += m.sal > 0 ? 1 : 0; o.vsal += costoLinea(F, m) }
    const negs = items.filter(it => it.tipo === 'CONTABLE' && (S.get(it.id) || sal0).saldo < 0).map(it => ({ it, s: (S.get(it.id) || sal0).saldo })).sort((a, b) => a.s - b.s)
    return { items, cont: items.filter(i => i.tipo === 'CONTABLE').length, conStock, sinStock, neg, negC, valor, bajoMin, sm, sinS3, pm, negs }
  }, [F, mes])
  const cierres = mesesDesdeInicio(today()).map(m => { const r = cierreStats(F, m); const c = F.cierres.get(m); return [nombreMes(m), c?.estado === 'CERRADO' ? <Pildora tipo="ok">CERRADO</Pildora> : <Pildora tipo="alerta">ABIERTO</Pildora>, fN(r.C.contados, 0), fN(r.C.cuadra, 0), r.C.contados ? fN(r.C.cuadra / r.C.contados * 100, 1) + '%' : '', costos ? fM(r.C.valor) : '—'] })
  return <>
    <div className="grid grid-cols-2 lg:grid-cols-4 gap-2">
      <Tarjeta k="Artículos totales" v={fN(d.items.length, 0)} s="contables + extracontables" /><Tarjeta k="Contables" v={fN(d.cont, 0)} s="con código en sistema" tono="azul" />
      <Tarjeta k="Extracontables" v={fN(d.items.length - d.cont, 0)} s="control físico" /><Tarjeta k="Valor inventario contable" v={costos ? fM(d.valor) : '—'} s="saldo > 0 × costo" tono="ok" />
    </div>
    <div className="grid grid-cols-2 lg:grid-cols-6 gap-2">
      <Tarjeta k="Con stock" v={fN(d.conStock, 0)} /><Tarjeta k="Sin stock" v={fN(d.sinStock, 0)} /><Tarjeta k="En negativo" v={fN(d.neg, 0)} s={`${fN(d.negC, 0)} contables · revisar registro`} tono="mal" />
      <Tarjeta k="Bajo el mínimo" v={fN(d.bajoMin, 0)} s="según MÍNIMO en Saldo actual" tono="alerta" />
      <Tarjeta k="Contables sin movimiento 60+ días" v={fN(d.sm.length, 0)} s={costos ? fM(d.sm.reduce((a, o) => a + o.valor, 0)) + ' inmovilizado' : undefined} tono={d.sm.length ? 'alerta' : undefined} />
      <Tarjeta k="Salidas contables sin S3" v={fN(d.sinS3.length, 0)} s={nombreMes(mes)} tono={d.sinS3.length ? 'alerta' : 'ok'} />
    </div>
    <div className="grid lg:grid-cols-2 gap-3">
      <Panel titulo="Cuadre mensual (físico vs sistema)"><Tabla cab={['Mes', 'Estado', 'Contados', 'Cuadran', '% exactitud', 'Valor dif.']} filas={cierres} num={[2, 3, 4, 5]} /></Panel>
      <Panel titulo="Movimientos por mes"><Tabla cab={['Mes', 'Líneas', 'Entradas', 'Salidas', 'Valor salidas contables']} num={[1, 2, 3, 4]}
        filas={[...d.pm.keys()].filter(Boolean).sort().reverse().map(k => { const o = d.pm.get(k); return [nombreMes(k), fN(o.n, 0), fN(o.ent, 0), fN(o.sal, 0), costos ? fM(o.vsal) : '—'] })} /></Panel>
    </div>
    <div className="grid lg:grid-cols-2 gap-3">
      <Panel titulo="Artículos contables con saldo negativo"><div className="max-h-64 overflow-auto custom-scrollbar">
        <Tabla cab={['Código', 'Artículo', 'Saldo']} num={[2]} filas={d.negs.slice(0, 40).map(o => [o.it.cod, <button key={o.it.id} type="button" className="text-left hover:underline" onClick={() => abrir(o.it.id)}>{o.it.art}</button>, <b key="s" className="text-industrial-red">{fN(o.s)}</b>])} /></div></Panel>
      <Panel titulo="Inventario inmovilizado (contables sin movimiento 60+ días)"><div className="max-h-64 overflow-auto custom-scrollbar">
        <Tabla cab={['Código', 'Artículo', 'Saldo', 'Valor', 'Último movimiento']} num={[2, 3]} filas={d.sm.slice(0, 50).map(o => [o.it.cod, <button key={o.it.id} type="button" className="text-left hover:underline" onClick={() => abrir(o.it.id)}>{o.it.art}</button>, fN(o.saldo), costos ? fM(o.valor) : '—', o.ult ? fD(o.ult) : 'sin movimientos'])} /></div></Panel>
    </div>
  </>
}

function Grafico({ D }: { D: R }) {
  const W = Math.max(620, D.days.length * 30), H = 200, pl = 34, pb = 26, pt = 14, cw = (W - pl - 8) / D.days.length
  const max = Math.max(1, ...D.days.map((o: R) => o.desp.size)); const nice = Math.ceil(max / 5) * 5 || 5
  const act = D.days.filter((o: R) => o.desp.size > 0), avg = act.length ? act.reduce((a: number, o: R) => a + o.desp.size, 0) / act.length : 0
  const y = (v: number) => pt + (H - pt - pb) * (1 - v / nice); const td = today()
  const marcas: number[] = []; for (let t = 0; t <= nice; t += nice / 5) marcas.push(t)
  return (
    <svg viewBox={`0 0 ${W} ${H}`} style={{ width: '100%', minWidth: 560, height: 'auto', display: 'block' }} role="img" aria-label="Despachos por día">
      {marcas.map(t => <g key={t}><line x1={pl} x2={W - 6} y1={y(t)} y2={y(t)} stroke="#eef1f5" /><text x={pl - 6} y={y(t) + 4} fontSize="10" textAnchor="end" fill="#64748b">{Math.round(t)}</text></g>)}
      {D.days.map((o: R, i: number) => {
        const v = o.desp.size, x = pl + i * cw + cw * 0.15, w = cw * 0.7, dow = new Date(o.d + 'T12:00:00').getDay(), fut = o.d > td
        const col = fut ? '#e2e8f0' : dow === 0 || dow === 6 ? '#93c5fd' : '#1e3a8a'
        return <g key={o.d}><title>{`${fD(o.d)}: ${v} despachos · ${o.lin} líneas · ${o.mov.size} móviles · ${fM(o.val)}`}</title>
          <rect x={x} y={y(v)} width={w} height={Math.max(0, H - pb - y(v))} rx="2" fill={col} />
          {v > 0 && <text x={x + w / 2} y={y(v) - 3} fontSize="9.5" textAnchor="middle" fill="#334155">{v}</text>}
          <text x={x + w / 2} y={H - pb + 13} fontSize="10" textAnchor="middle" fill={dow === 0 ? '#dc2626' : '#64748b'}>{i + 1}</text></g>
      })}
      {avg > 0 && <><line x1={pl} x2={W - 6} y1={y(avg)} y2={y(avg)} stroke="#dc2626" strokeDasharray="5 4" /><text x={W - 8} y={y(avg) - 4} fontSize="10" textAnchor="end" fill="#dc2626">promedio {fN(avg, 1)}</text></>}
    </svg>
  )
}

function Despachos({ F, mes, costos }: { F: Foto; mes: string; costos: boolean }) {
  const [rmin, setRmin] = useState('2'); const [q, setQ] = useState('')
  const D = useMemo(() => despachosMes(F, mes), [F, mes])
  const prevM = (() => { const [y, m] = mes.split('-').map(Number); const d = new Date(y, m - 2, 1); return d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0') })()
  const P = useMemo(() => despachosMes(F, prevM), [F, prevM])
  const reps = useMemo(() => repetidos(F, mes + '-01', monthEnd(mes), +rmin || 2), [F, mes, rmin])
  const act = D.days.filter((o: R) => o.desp.size > 0), avg = act.length ? D.desp / act.length : 0, peak = act.reduce((a: R, o: R) => o.desp.size > (a?.desp.size || 0) ? o : a, null)
  const delta = P.desp ? ((D.desp - P.desp) / P.desp * 100) : null
  const cols: Col<R>[] = [{ k: 'movil', h: 'Móvil', render: r => <b>{r.movil}</b> }, { k: 'cod', h: 'Código' }, { k: 'art', h: 'Artículo', cls: 'min-w-[200px]' }, { k: 'tipo', h: 'Tipo', render: r => <PildoraTipo tipo={r.tipo} /> },
    { k: 'veces', h: 'Veces', num: true, render: r => <b className={r.veces >= 3 ? 'text-industrial-red' : ''}>{r.veces}</b> }, { k: 'cant', h: 'Cantidad total', num: true }, { k: 'gap', h: 'Mín. días entre despachos', num: true, dec: 0 },
    { k: 'fechas', h: 'Fechas', v: r => r.fechasL.map(fD).join(' · '), cls: 'min-w-[160px]' }, { k: 'ots', h: 'OTs', v: r => r.ots.join(', ') }, ...(costos ? [{ k: 'val', h: 'Valor', dinero: true }] as Col<R>[] : [])]
  return <>
    <p className="text-xs text-slate-500">{nombreMes(mes)} · Despacho = una OT/móvil atendida en el día (varias líneas de la misma OT cuentan como 1)</p>
    <div className="grid grid-cols-2 lg:grid-cols-6 gap-2">
      <Tarjeta k="Despachos del mes" v={fN(D.desp, 0)} s={delta == null ? '' : `${delta >= 0 ? '▲ ' : '▼ '}${fN(Math.abs(delta), 1)}% vs ${nombreMes(prevM)} (${fN(P.desp, 0)})`} />
      <Tarjeta k="Líneas despachadas" v={fN(D.lin, 0)} s={`${D.desp ? fN(D.lin / D.desp, 1) : 0} líneas por despacho`} />
      <Tarjeta k="Promedio por día con actividad" v={fN(avg, 1)} s={`${act.length} días con despachos`} />
      <Tarjeta k="Día pico" v={peak ? fN(peak.desp.size, 0) : '—'} s={peak ? fD(peak.d) : ''} />
      <Tarjeta k="Móviles atendidos" v={fN(D.moviles.length, 0)} />
      <Tarjeta k="Valor despachado (costo)" v={costos ? fM(D.val) : '—'} s="solo artículos contables" />
    </div>
    <div className="overflow-x-auto"><Grafico D={D} /></div>
    <p className="text-[11px] text-slate-500">■ <span className="text-industrial-blue">día laboral</span> · ■ <span className="text-blue-300">fin de semana</span> · pase el mouse sobre la barra para ver líneas, móviles y valor</p>
    <div className="grid lg:grid-cols-2 gap-3">
      <Panel titulo={`Móviles con más despachos — ${nombreMes(mes)}`}><Tabla cab={['Móvil', 'Despachos', 'Líneas', 'Valor']} num={[1, 2, 3]} filas={D.moviles.slice(0, 10).map((x: R) => [<b key="m">{x.movil}</b>, fN(x.desp, 0), fN(x.lin, 0), costos ? fM(x.val) : '—'])} /></Panel>
      <Panel titulo="🔁 Despachos repetidos al mismo carro">
        <p className="text-xs text-slate-500 mb-2">Mismo artículo entregado al mismo móvil en días distintos dentro de {nombreMes(mes)}.</p>
        <div className="grid grid-cols-3 gap-2"><Tarjeta k="Casos repetidos" v={fN(reps.length, 0)} tono={reps.length ? 'alerta' : 'ok'} /><Tarjeta k="Móviles involucrados" v={fN(new Set(reps.map(r => r.movil)).size, 0)} /><Tarjeta k="Valor repetido" v={costos ? fM(reps.reduce((a, r) => a + r.val, 0)) : '—'} /></div>
      </Panel>
    </div>
    <div className="flex flex-wrap items-center gap-2"><b className="text-xs">Detalle de repeticiones</b><ChipsFiltro opciones={[['2', '2+ veces'], ['3', '3+ veces'], ['4', '4+ veces']]} valor={rmin} onChange={setRmin} /><input className="campo-texto max-w-xs" placeholder="Filtrar móvil o artículo…" value={q} onChange={e => setQ(e.target.value)} /></div>
    <TablaKardex cols={cols} filas={reps.filter(r => !q || norm(`${r.movil} ${r.cod || ''} ${r.art}`).includes(norm(q)))} alto="50vh" />
  </>
}

function Insumos({ F, mes, costos }: { F: Foto; mes: string; costos: boolean }) {
  const d = useMemo(() => {
    const I = F.items, td = today(), ws = weekStart(td); let vHoy = 0, vSem = 0, vMes = 0, sinCosto = 0, vSinS3 = 0, nSinS3 = 0
    const porDia = new Map<string, R>(), porOT = new Map<string, R>()
    for (const m of salidasReales(F)) {
      const it = I.get(m.itemId) || {}; const v = costoLinea(F, m)
      if (m.fecha === td) vHoy += v; if (m.fecha >= ws && m.fecha <= td) vSem += v
      if (!m.fecha?.startsWith(mes)) continue
      vMes += v; if (it.tipo === 'CONTABLE' && !(it.costo > 0)) sinCosto++; if (it.tipo === 'CONTABLE' && !m.s3) { vSinS3 += v; nSinS3++ }
      let x = porDia.get(m.fecha); if (!x) { x = { c: 0, l: 0, lc: 0 }; porDia.set(m.fecha, x) } x.l++; if (it.tipo === 'CONTABLE') { x.c += v; x.lc++ }
      const k = (m.ot || '(sin OT)') + '|' + (m.movil || ''); let o = porOT.get(k); if (!o) { o = { ot: m.ot || '(sin OT)', movil: m.movil || '', v: 0, l: 0, f: m.fecha }; porOT.set(k, o) } o.v += v; o.l++; if (m.fecha > o.f) o.f = m.fecha
    }
    const T = topInsumos(F, mes + '-01', monthEnd(mes))
    return { vHoy, vSem, vMes, sinCosto, vSinS3, nSinS3, ws, dias: [...porDia.entries()].sort((a, b) => b[0].localeCompare(a[0])), ots: [...porOT.values()].sort((a, b) => b.v - a.v).slice(0, 10),
      tv: T.filter(o => o.it.tipo === 'CONTABLE').sort((a, b) => b.v - a.v).slice(0, 10), tq: [...T].sort((a, b) => b.q - a.q).slice(0, 10) }
  }, [F, mes])
  const dsem = ['dom', 'lun', 'mar', 'mié', 'jue', 'vie', 'sáb']
  return <>
    {costos ? <>
      <p className="text-xs text-slate-500">💲 Valor de los descargos de inventario — solo artículos contables, valorizados al costo promedio del sistema, sin esperar al S3.</p>
      <div className="grid grid-cols-2 lg:grid-cols-5 gap-2">
        <Tarjeta k="Descargado hoy" v={fM(d.vHoy)} s={fD(today())} /><Tarjeta k="Esta semana" v={fM(d.vSem)} s={`desde el lunes ${fD(d.ws)}`} />
        <Tarjeta k={nombreMes(mes)} v={fM(d.vMes)} s={d.dias.length ? fM(d.vMes / d.dias.length) + ' por día con despachos' : ''} />
        <Tarjeta k="Contables aún sin S3" v={fM(d.vSinS3)} s={`${fN(d.nSinS3, 0)} líneas del mes por cargar al sistema`} tono={d.nSinS3 ? 'alerta' : undefined} />
        {d.sinCosto > 0 && <Tarjeta k="Líneas con código sin costo" v={fN(d.sinCosto, 0)} s="no suman valor" tono="alerta" />}
      </div>
      <div className="grid lg:grid-cols-2 gap-3">
        <Panel titulo="Por día"><div className="max-h-72 overflow-auto custom-scrollbar"><Tabla cab={['Fecha', 'Líneas', 'Líneas contables', 'Valor']} num={[1, 2, 3]} filas={d.dias.map(([f, x]) => [<>{fD(f)} <span className="text-slate-400">{dsem[new Date(f + 'T12:00:00').getDay()]}</span></>, x.l, x.lc, <b key="v">{fM(x.c)}</b>])} /></div></Panel>
        <Panel titulo="OT con mayor valor del mes"><Tabla cab={['OT', 'Móvil', 'Fecha', 'Líneas', 'Valor']} num={[3, 4]} filas={d.ots.map(o => [o.ot, <b key="m">{o.movil}</b>, fD(o.f), o.l, <b key="v">{fM(o.v)}</b>])} /></Panel>
      </div>
    </> : <Aviso tipo="info">El valor de los descargos requiere el permiso Ver costos.</Aviso>}
    <div className="grid lg:grid-cols-2 gap-3">
      {costos && <Panel titulo={`Insumos contables de mayor valor — ${nombreMes(mes)}`}><Tabla cab={['Código', 'Artículo', 'Cant.', 'Despachos', 'Móviles', 'Valor']} num={[2, 3, 4, 5]} filas={d.tv.map(o => [o.it.cod, o.it.art, fN(o.q), o.d, o.mov, <b key="v">{fM(o.v)}</b>])} /></Panel>}
      <Panel titulo={`Insumos más despachados (cantidad) — ${nombreMes(mes)}`}><Tabla cab={['Código', 'Artículo', 'Cant.', 'Despachos', 'Móviles']} num={[2, 3, 4]} filas={d.tq.map(o => [o.it.cod, o.it.art, fN(o.q), o.d, o.mov])} /></Panel>
    </div>
  </>
}

function ComponentesInd({ F, mes, costos }: { F: Foto; mes: string; costos: boolean }) {
  const D = prevData(F), y = mes.slice(0, 4), ms = mes + '-01', me = monthEnd(mes), ys = y + '-01-01', ye = y + '-12-31'
  const filas = SIS.map(s => {
    const all = D.allEv.filter((e: R) => e.sis === s.id), m = all.filter((e: R) => e.fecha >= ms && e.fecha <= me), a = all.filter((e: R) => e.fecha >= ys && e.fecha <= ye)
    const ints = all.filter((e: R) => e.dDias != null).map((e: R) => e.dDias), ki = all.filter((e: R) => e.dKm > 0).map((e: R) => e.dKm), mat = D.mat[s.id] || []
    return { s, m: m.length, a: a.length, movA: new Set(a.map((e: R) => e.key)).size, avgD: ints.length ? ints.reduce((x: number, z: number) => x + z, 0) / ints.length : null, avgK: ki.length ? ki.reduce((x: number, z: number) => x + z, 0) / ki.length : null,
      prem: a.filter((e: R) => e.prem).length, falla: a.filter((e: R) => e.falla).length, venc: mat.filter((r: R) => r.estado === 'VENCIDO').length, prox: mat.filter((r: R) => r.estado === 'PRÓXIMO').length, cm: m.reduce((x: number, e: R) => x + e.costo, 0), ca: a.reduce((x: number, e: R) => x + e.costo, 0) }
  })
  const tm = filas.reduce((a, r) => a + r.m, 0), tv = filas.reduce((a, r) => a + r.venc, 0), tp = filas.reduce((a, r) => a + r.prox, 0), tc = filas.reduce((a, r) => a + r.cm, 0), tpr = filas.reduce((a, r) => a + r.prem, 0)
  const last6: string[] = []; for (let i = 5; i >= 0; i--) { const d = new Date(mes + '-01T12:00:00'); d.setMonth(d.getMonth() - i); last6.push(d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0')) }
  const byMovY = new Map<string, R>(); for (const e of D.allEv) { if (e.fecha < ys || e.fecha > ye) continue; let o = byMovY.get(e.key); if (!o) { o = { key: e.key, n: 0, c: 0, s: {} }; byMovY.set(e.key, o) } o.n++; o.c += e.costo; o.s[e.sis] = (o.s[e.sis] || 0) + 1 }
  const topM = [...byMovY.values()].sort((a, b) => b.n - a.n || b.c - a.c).slice(0, 10)
  return <>
    <div className="grid grid-cols-2 lg:grid-cols-5 gap-2">
      <Tarjeta k={'Cambios en ' + nombreMes(mes)} v={fN(tm, 0)} s="todos los sistemas" /><Tarjeta k="Vencidos hoy" v={fN(tv, 0)} s="según pronóstico" tono={tv ? 'mal' : 'ok'} />
      <Tarjeta k={`Próximos ${D.P.prox} días`} v={fN(tp, 0)} tono={tp ? 'alerta' : undefined} /><Tarjeta k={'Cambios prematuros ' + y} v={fN(tpr, 0)} tono={tpr ? 'mal' : undefined} />
      <Tarjeta k={'Costo componentes ' + nombreMes(mes)} v={costos ? fM(tc) : '—'} s="solo contables" />
    </div>
    <div className="overflow-x-auto"><Tabla cab={['Sistema', `Cambios ${nombreMes(mes)}`, `Cambios ${y}`, `Móviles ${y}`, 'Días prom. entre cambios', 'Km prom. entre cambios', `Prematuros ${y}`, `Fallas ${y}`, 'Vencidos', 'Próximos', 'Costo mes', `Costo ${y}`]} num={[1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]}
      filas={filas.map(r => [<b key="n">{r.s.n}</b>, fN(r.m, 0), fN(r.a, 0), fN(r.movA, 0), fN(r.avgD, 0), fN(r.avgK, 0), r.prem ? <span className="text-industrial-red">{r.prem}</span> : '0', r.s.id === 'llantas' ? fN(r.falla, 0) : '', r.s.modo === 'falla' ? '' : fN(r.venc, 0), r.s.modo === 'falla' ? '' : fN(r.prox, 0), costos ? fM(r.cm) : '—', costos ? fM(r.ca) : '—'])} /></div>
    <div className="grid lg:grid-cols-2 gap-3">
      <Panel titulo="Cambios por mes (últimos 6 meses)"><Tabla cab={['Sistema', ...last6.map(m => nombreMes(m).slice(0, 3) + ' ' + m.slice(2, 4))]} num={[1, 2, 3, 4, 5, 6]} filas={SIS.map(s => [s.n, ...last6.map(m => fN(D.allEv.filter((e: R) => e.sis === s.id && e.fecha.startsWith(m)).length, 0) || '')])} /></Panel>
      <Panel titulo={`Móviles con más cambios de componentes en ${y}`}><Tabla cab={['Móvil', 'Cambios', 'Detalle', 'Costo']} num={[1, 3]} filas={topM.map(o => [<b key="m">{vehInfo(o.key, D.F).codigo || o.key}</b>, o.n, <span key="d" className="text-slate-500">{Object.entries(o.s).map(([k, n]) => SISN(k) + ' ' + n).join(' · ')}</span>, costos ? fM(o.c) : '—'])} /></Panel>
    </div>
  </>
}

function Gestion({ F, mes, costos }: { F: Foto; mes: string; costos: boolean }) {
  const tPend = F.tomas.filter(t => t.estado === 'POR APROBAR').length, tCont = F.tomas.filter(t => t.estado === 'EN CONTEO').length
  const tAp = F.tomas.filter(t => t.estado === 'APROBADO').sort((a, b) => (b.aprobado_fecha || '').localeCompare(a.aprobado_fecha || ''))[0]
  const ajM = F.movs.filter(m => m.ajuste === 'CONTEO' && m.fecha?.startsWith(mes))
  const ajV = ajM.reduce((a, m) => { const it = F.items.get(m.itemId); return a + (it?.tipo === 'CONTABLE' ? ((m.ent || 0) - (m.sal || 0)) * (it.costo || 0) : 0) }, 0)
  const herrP = F.herr.filter(h => h.estado === 'PENDIENTE').length, compP = F.compras.filter(c => c.estado === 'Pendiente').length
  return (
    <div className="grid grid-cols-2 lg:grid-cols-5 gap-2">
      <Tarjeta k="Conteos por aprobar" v={fN(tPend, 0)} s={tCont ? tCont + ' en conteo' : ''} tono={tPend ? 'alerta' : undefined} />
      <Tarjeta k="Último conteo aprobado" v={tAp ? fD(tAp.aprobado_fecha) : '—'} s={tAp ? `${tAp.nombre} · ${tAp.n_ajustes || 0} ajustes` : ''} />
      <Tarjeta k={'Ajustes por conteo ' + nombreMes(mes)} v={fN(ajM.length, 0)} s={costos ? fM(ajV) + ' (contables)' : undefined} tono={ajV < 0 ? 'mal' : undefined} />
      <Tarjeta k="Herramientas prestadas pendientes" v={fN(herrP, 0)} tono={herrP ? 'alerta' : undefined} />
      <Tarjeta k="Compras pendientes" v={fN(compP, 0)} />
      <p className="col-span-full text-[11px] text-slate-400">Semana actual desde {fD(weekStart(today()))} · datos hasta {fD(addDays(today(), 0))}</p>
    </div>
  )
}
