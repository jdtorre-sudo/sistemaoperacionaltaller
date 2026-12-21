/* eslint-disable @typescript-eslint/no-explicit-any */
// Compras → Análisis: cuánto y cuándo comprar con el consumo real, el tiempo de entrega,
// lo ya pedido y lo que piden los mantenimientos próximos.
import { useEffect, useMemo, useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { useSesion } from '../lib/sesion'
import { fD, fM, fN, norm, sumarDias } from '../lib/inventario'
import { hoyISO } from '../lib/formato'
import { cargarFoto } from '../lib/motor'
import { leerFichasTodas } from '../lib/fichaTecnica'
import { aplicarMinMax, calcular, demandaPreventiva, gastoCompras, historialPrecios, leerAnalisis, type ArticuloAnalisis, type Calculo, type Demanda, type ParamAnalisis } from '../lib/analisisCompras'
import { exportarExcel, type Seccion } from '../lib/tableros'
import { Aviso, Cargando, Modal, Pildora, useToast } from '../components/ui'
import { ChipsFiltro, Tarjeta } from '../components/TablaKardex'
import { BarraH } from '../components/Tableros'
import { ModalSolicitud, usePermisosCompra } from './Compras'

type R = any
type Fila = ArticuloAnalisis & { k: Calculo }
const FILTROS: [string, string][] = [['pedir', 'Pedir ahora'], ['prev', 'Piden los mantenimientos'], ['A', 'Clase A'], ['sube', 'Consumo subiendo'], ['minmax', 'Mín/máx por ajustar'], ['todos', 'Todos']]
const FUENTE: Record<string, string> = { articulo: 'promedio real de este artículo', promedio: 'promedio de todas las compras', parametro: 'valor por defecto (sin historial)' }

export default function AnalisisCompras() {
  const P = usePermisosCompra()
  const { perfil } = useSesion()
  const toast = useToast()
  const nav = useNavigate()
  const [meses, setMeses] = useState<number | null>(null)
  const [d, setD] = useState<{ parametros: ParamAnalisis; articulos: ArticuloAnalisis[] } | null>(null)
  const [error, setError] = useState('')
  const [dem, setDem] = useState<Demanda | null>(null)
  const [demEstado, setDemEstado] = useState<'cargando' | 'listo' | 'error'>('cargando')
  const [base, setBase] = useState<{ F: Awaited<ReturnType<typeof cargarFoto>>; fichas: Awaited<ReturnType<typeof leerFichasTodas>> } | null>(null)
  const [horiz, setHoriz] = useState<number | null>(null)
  const [f, setF] = useState('pedir')
  const [q, setQ] = useState('')
  const [sel, setSel] = useState<Set<string>>(new Set())
  const [pedir, setPedir] = useState<R[] | null>(null)
  const [hist, setHist] = useState<Fila | null>(null)
  const [ayuda, setAyuda] = useState(false)
  const [ocasionales, setOcasionales] = useState(false)
  const cambiaMinMax = P.bodega || ['maestro', 'gerente'].includes(perfil?.rol || '')

  const cargar = (m?: number | null) => { setD(null); leerAnalisis(m || undefined).then(r => { setD(r); if (!m) setMeses(r.parametros.meses) }).catch(e => setError((e as Error).message)) }
  useEffect(() => { cargar() }, [])
  useEffect(() => {
    if (!d || base || demEstado === 'error') return
    Promise.all([cargarFoto(), leerFichasTodas()]).then(([F, fichas]) => setBase({ F, fichas })).catch(() => setDemEstado('error'))
  }, [d])
  const dias = horiz ?? d?.parametros.horizonte_preventivo ?? 30
  useEffect(() => {
    if (!base) return
    try { setDem(demandaPreventiva(base.F, base.fichas, dias)); setDemEstado('listo') } catch { setDemEstado('error') }
  }, [base, dias])

  const todas: Fila[] = useMemo(() => !d ? [] : d.articulos.map(a => ({ ...a, k: calcular(a, d.parametros, dem?.porArticulo.get(a.id)?.cantidad || 0) })), [d, dem])
  // Uso frecuente = salió en varios meses, tiene mínimo, ya está pedido o está en una ficha técnica (084). Los de una sola vez se ven con un botón.
  const filas = useMemo(() => ocasionales ? todas : todas.filter(x => x.frecuente !== false), [todas, ocasionales])
  const nOcasionales = todas.filter(x => x.frecuente === false).length
  // Al cargar, se marcan los que hay que pedir
  useEffect(() => { setSel(new Set(filas.filter(x => x.k.pedir).map(x => x.id))) }, [filas])
  if (error) return <Aviso tipo="mal">{error}</Aviso>
  if (!d) return <Cargando />
  const p = d.parametros
  const t = norm(q)
  const cumple = (x: Fila, k: string) => k === 'pedir' ? x.k.pedir : k === 'prev' ? x.k.prev > 0 : k === 'A' ? x.abc === 'A'
    : k === 'sube' ? (x.tendencia ?? 0) >= 30 && x.c3 >= 3 : k === 'minmax' ? x.diario > 0 && (Number(x.minimo) !== x.k.minSug || Number(x.maximo) !== x.k.maxSug) : true
  const vis = filas.filter(x => cumple(x, f) && (!t || norm(`${x.codigo} ${x.nombre} ${x.linea} ${x.proveedor}`).includes(t)))
  const precioDe = (x: Fila) => x.precio ?? x.costo
  const aPedir = filas.filter(x => x.k.pedir)
  const valorSug = aPedir.reduce((s, x) => s + x.k.sugerido * (precioDe(x) || 0), 0)
  const riesgo = filas.filter(x => x.k.cobertura != null && x.k.cobertura < x.dias_entrega && x.en_camino <= 0)
  const marcados = vis.filter(x => sel.has(x.id))
  const todosMarcados = vis.length > 0 && marcados.length === vis.length
  const flecha = (x: Fila) => x.tendencia == null ? null : x.tendencia >= 30 ? <span className="text-industrial-red font-bold" title="Últimos 3 meses contra los 3 anteriores">▲ {fN(x.tendencia, 0)}%</span>
    : x.tendencia <= -30 ? <span className="text-emerald-600 font-bold" title="Últimos 3 meses contra los 3 anteriores">▼ {fN(Math.abs(x.tendencia), 0)}%</span> : <span className="text-slate-400">≈</span>

  function pedirMant(ls: { id: string; texto: string; falta: number; necesita: number }[]) {
    if (!ls.length) { toast('Nada que pedir', 'Con el saldo y lo ya pedido alcanza para los mantenimientos.', 'alerta'); return }
    setPedir(ls.map(x => ({ articulo_id: x.id, texto: x.texto, cantidad: x.falta, observacion: `Cambios programados próximos ${dias} días: se necesitan ${fN(x.necesita, 2)}` })))
  }
  function pedirSeleccion() {
    const ls = marcados.filter(x => x.k.sugerido > 0)
    if (!ls.length) { toast('Nada que pedir', 'Marque artículos con cantidad sugerida.', 'alerta'); return }
    setPedir(ls.map(x => ({ articulo_id: x.id, texto: `${x.codigo || ''} · ${x.nombre}`, cantidad: x.k.sugerido, observacion: x.k.prev > 0 ? `Mant. próximos: ${fN(x.k.prev, 2)}` : '' })))
  }
  async function aplicar() {
    const ls = marcados.filter(x => x.diario > 0)
    if (!ls.length) { toast('Nada que aplicar', 'Solo se aplica a artículos con consumo.', 'alerta'); return }
    if (!window.confirm(`¿Cambiar el mínimo y el máximo del kardex de ${ls.length} artículo(s) por los sugeridos?\nMínimo = punto de pedido; máximo = punto de pedido + ${p.cobertura_dias} días de consumo.`)) return
    try { const n = await aplicarMinMax(ls.map(x => ({ articulo_id: x.id, minimo: x.k.minSug, maximo: x.k.maxSug }))); toast('Mínimo y máximo actualizados', `${n} artículo(s)`); cargar(meses) }
    catch (e) { toast('No se pudo', (e as Error).message, 'alerta') }
  }
  const secciones = (): Seccion[] => [{ titulo: 'Análisis de compras', cab: ['Código', 'Artículo', 'Línea', 'ABC', 'Saldo', 'Ya pedido', 'Consumo 3 m', 'Consumo 6 m', 'Consumo 12 m', 'Consumo/mes', 'Tendencia %', 'Cobertura (días)',
      'Entrega (días)', 'Mant. próximos', 'Punto de pedido', 'Sugerido', 'Motivo', 'Mínimo', 'Máximo', 'Mínimo sugerido', 'Máximo sugerido', ...(p.precios || p.costos ? ['Precio/costo', 'Proveedor', 'Valor sugerido'] : [])],
    num: [4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 17, 18, 19, 20],
    filas: vis.map(x => [x.codigo || '', x.nombre, x.linea || '', x.abc || '', x.saldo, x.en_camino, x.c3, x.c6, x.c12, x.mensual, x.tendencia ?? '', x.k.cobertura ?? '', x.dias_entrega, x.k.prev || '', x.k.punto, x.k.sugerido, x.k.motivo,
      x.minimo ?? '', x.maximo ?? '', x.diario > 0 ? x.k.minSug : '', x.diario > 0 ? x.k.maxSug : '', ...(p.precios || p.costos ? [precioDe(x) ?? '', x.proveedor || '', precioDe(x) ? Math.round(x.k.sugerido * precioDe(x)! * 100) / 100 : ''] : [])]) }]

  return (
    <div className="space-y-4" data-analisis>
      <div className="grid grid-cols-2 lg:grid-cols-5 gap-2">
        <Tarjeta k="Artículos para pedir ahora" v={aPedir.length} tono={aPedir.length ? 'mal' : 'ok'} s="llegaron al punto de pedido" />
        <Tarjeta k="Sin stock" v={filas.filter(x => x.saldo <= 0).length} tono="alerta" />
        <Tarjeta k="En riesgo" v={riesgo.length} tono={riesgo.length ? 'mal' : undefined} s="se acaban antes de que llegue una compra" />
        <Tarjeta k="Ya pedidos (en camino)" v={filas.filter(x => x.en_camino > 0).length} s="no se vuelven a sugerir" />
        {(p.precios || p.costos) ? <Tarjeta k="Valor de lo sugerido" v={aPedir.some(x => precioDe(x)) ? fM(valorSug) : '—'} s={`con el último precio (sin IVA)${aPedir.filter(x => !precioDe(x)).length ? ` · ${aPedir.filter(x => !precioDe(x)).length} sin precio` : ''}`} /> : <Tarjeta k="Clase A" v={filas.filter(x => x.abc === 'A').length} s="80 % de la plata" />}
      </div>

      {dem && <Mantenimientos dem={dem} horizonte={dias} filas={todas} pide={P.pide} onPedir={pedirMant} />}

      <div className="tarjeta p-3 text-xs text-slate-600 space-y-2">
        <div className="flex flex-wrap items-center gap-2">
          <span>Promedio de los últimos</span>
          <select className="campo-texto w-auto !py-1" value={meses || p.meses} onChange={e => { const m = Number(e.target.value); setMeses(m); cargar(m) }}>{[3, 6, 12].map(m => <option key={m} value={m}>{m} meses</option>)}</select>
          <span>· compra para <b>{p.cobertura_dias} días</b> · seguridad <b>{p.seguridad_dias} días</b> · mantenimientos de los próximos</span>
          <select className="campo-texto w-auto !py-1" aria-label="Días de mantenimientos" value={dias} onChange={e => setHoriz(Number(e.target.value))}>{[...new Set([15, 30, 60, 90, p.horizonte_preventivo])].sort((a, b) => a - b).map(n => <option key={n} value={n}>{n} días</option>)}</select>
          <button type="button" className="text-industrial-blue font-bold hover:underline" onClick={() => setAyuda(!ayuda)}>{ayuda ? 'Ocultar' : '¿Cómo se calcula?'}</button>
          {P.maestro && <button type="button" className="text-industrial-blue font-bold hover:underline" onClick={() => nav('/maestros/parametros')}>Cambiar parámetros</button>}
        </div>
        {ayuda && <div className="bg-slate-50 rounded-xl p-3 space-y-1 leading-relaxed" data-ayuda>
          <p><b>Consumo diario</b> = salidas reales del kardex en el período ÷ días (no cuenta ajustes de conteo ni de cierre).</p>
          <p><b>Tiempo de entrega</b> = días reales desde la solicitud hasta la recepción de ese artículo. Si nunca se compró, el promedio de todas las compras; si no hay compras, {p.dias_entrega} días.</p>
          <p><b>Punto de pedido</b> = consumo diario × (días de entrega + {p.seguridad_dias} de seguridad). Cuando <b>saldo + ya pedido</b> llega ahí, toca comprar.</p>
          <p><b>Cuánto pedir</b> = lo que se consume en (entrega + {p.cobertura_dias} días) — o lo que piden los mantenimientos próximos si es más — + la seguridad − saldo − ya pedido.</p>
          <p><b>Mantenimientos próximos</b> = unidades con el preventivo vencido o proyectado en los próximos {dias} días × lo que dice su <b>ficha técnica</b> (litros de aceite, filtros). Si a un carro le toca dos veces en ese tiempo (anda mucho), cuenta dos.</p>
          <p><b>Uso frecuente</b> = salió de bodega en {p.meses_frecuente ?? 2} meses distintos o más del último año, o tiene mínimo, o ya está pedido, o está en una ficha técnica. Lo que salió una sola vez (reparados, de segunda, cosas sueltas) queda como <b>ocasional</b> y no se muestra salvo que toque «Ver también los ocasionales».</p>
          <p><b>ABC</b> = A: los artículos donde se va el 80 % de la plata del año; B: el siguiente 15 %; C: el resto. Cuide más los A.</p>
          <p><b>Mín/máx sugerido</b>: mínimo = punto de pedido; máximo = punto de pedido + {p.cobertura_dias} días de consumo.</p>
        </div>}
        {nOcasionales > 0 && <p data-ocasionales>{ocasionales
          ? <>Se ven <b>todos</b> los artículos, también los {fN(nOcasionales, 0)} de uso ocasional. </>
          : <>Se ven solo los <b>{fN(filas.length, 0)} de uso frecuente</b> (salieron de bodega en {p.meses_frecuente ?? 2} meses distintos o más del último año, tienen mínimo, ya están pedidos o están en una ficha técnica). Hay {fN(nOcasionales, 0)} de uso ocasional (salieron una sola vez). </>}
          <button type="button" className="text-industrial-blue font-bold hover:underline" data-ver-ocasionales onClick={() => setOcasionales(!ocasionales)}>{ocasionales ? 'Ver solo los de uso frecuente' : 'Ver también los ocasionales'}</button></p>}
        {demEstado === 'cargando' && <p className="text-slate-400"><i className="fa-solid fa-spinner fa-spin mr-1" />Calculando lo que piden los mantenimientos próximos…</p>}
        {demEstado === 'error' && <p className="text-amber-700"><i className="fa-solid fa-triangle-exclamation mr-1" />No se pudo calcular la demanda de los mantenimientos; el análisis usa solo el consumo.</p>}
      </div>

      <div className="flex flex-wrap items-center gap-2">
        <ChipsFiltro opciones={FILTROS.map(([k, n]) => [k, k === 'todos' ? `${n} (${filas.length})` : `${n} (${filas.filter(x => cumple(x, k)).length})`])} valor={f} onChange={setF} />
        <input className="campo-texto w-auto !py-1.5" placeholder="Buscar código, artículo, proveedor…" value={q} onChange={e => setQ(e.target.value)} />
        <span className="flex-1" />
        <button type="button" className="btn-gris" onClick={() => exportarExcel('analisis_compras', 'ANÁLISIS DE COMPRAS', `Promedio ${p.meses} meses · ${fD(hoyISO())}`, [['Para pedir ahora', aPedir.length], ['En riesgo', riesgo.length]], secciones())}><i className="fa-solid fa-file-excel" />Excel</button>
        {cambiaMinMax && <button type="button" className="btn-gris" disabled={!marcados.length} onClick={() => void aplicar()}><i className="fa-solid fa-sliders" />Aplicar mín/máx sugerido ({marcados.filter(x => x.diario > 0).length})</button>}
        {P.pide && <button type="button" className="btn-rojo" disabled={!marcados.length} onClick={pedirSeleccion}><i className="fa-solid fa-cart-plus" />Pedir lo sugerido ({marcados.filter(x => x.k.sugerido > 0).length})</button>}
      </div>

      <div className="tarjeta overflow-x-auto">
        <table className="w-full text-xs" data-tabla-analisis>
          <thead className="bg-slate-50 text-[10px] uppercase text-slate-500"><tr>
            <th className="p-2"><input type="checkbox" aria-label="Marcar todos" checked={todosMarcados} onChange={e => setSel(s => { const n = new Set(s); vis.forEach(x => e.target.checked ? n.add(x.id) : n.delete(x.id)); return n })} /></th>
            <th className="p-2 text-left">Artículo</th><th className="p-2 text-right">Saldo</th><th className="p-2 text-right">Ya pedido</th><th className="p-2 text-right">Consumo/mes</th>
            <th className="p-2 text-right" title="Con el saldo actual, cuántos días alcanza">Alcanza</th><th className="p-2 text-right">Entrega</th><th className="p-2 text-right" title="Lo que piden los mantenimientos próximos según la ficha técnica">Mant. próx.</th>
            <th className="p-2 text-right">Punto de pedido</th><th className="p-2 text-right">Pedir</th><th className="p-2 text-left">Mín / máx</th>{(p.precios || p.costos) && <th className="p-2 text-right">Último precio</th>}<th className="p-2" />
          </tr></thead>
          <tbody className="divide-y divide-slate-100">{vis.map(x => <tr key={x.id} data-art={x.codigo} className={x.k.pedir ? 'bg-red-50/40' : ''}>
            <td className="p-2 text-center"><input type="checkbox" aria-label={`Marcar ${x.codigo}`} checked={sel.has(x.id)} onChange={e => setSel(s => { const n = new Set(s); e.target.checked ? n.add(x.id) : n.delete(x.id); return n })} /></td>
            <td className="p-2 min-w-[220px]"><b className="font-mono text-industrial-navy">{x.codigo}</b> {x.nombre}
              <div className="flex flex-wrap gap-1 mt-0.5">{x.abc && <Pildora tipo={x.abc === 'A' ? 'mal' : x.abc === 'B' ? 'alerta' : 'neutro'}>Clase {x.abc}</Pildora>}{x.linea && <span className="text-[10px] text-slate-400">{x.linea}</span>}
                {x.k.motivo && <Pildora tipo="mal">{x.k.motivo}</Pildora>}</div></td>
            <td className={'p-2 text-right font-bold ' + (x.saldo <= 0 ? 'text-industrial-red' : '')}>{fN(x.saldo, 2)}</td>
            <td className="p-2 text-right" title={x.solicitudes || ''}>{x.en_camino ? <b className="text-industrial-blue">{fN(x.en_camino, 2)}</b> : '—'}</td>
            <td className="p-2 text-right whitespace-nowrap">{fN(x.mensual, 2)} {flecha(x)}</td>
            <td className={'p-2 text-right ' + (x.k.cobertura != null && x.k.cobertura < x.dias_entrega ? 'text-industrial-red font-bold' : '')}>{x.k.cobertura == null ? '—' : `${fN(x.k.cobertura, 0)} d`}</td>
            <td className="p-2 text-right" title={FUENTE[x.dias_entrega_fuente]}>{fN(x.dias_entrega, 0)} d{x.dias_entrega_fuente !== 'articulo' && <span className="text-slate-400">*</span>}</td>
            <td className="p-2 text-right" title={dem?.porArticulo.get(x.id) ? [...dem.porArticulo.get(x.id)!.unidades].join(', ') : ''}>{x.k.prev ? <b className="text-industrial-blue">{fN(x.k.prev, 2)}</b> : '—'}</td>
            <td className="p-2 text-right">{fN(x.k.punto, 0)}</td>
            <td className="p-2 text-right text-sm">{x.k.sugerido ? <b className="text-industrial-red">{fN(x.k.sugerido, 0)}</b> : <span className="text-slate-300">0</span>}</td>
            <td className="p-2 whitespace-nowrap">{x.minimo ?? '—'} / {x.maximo ?? '—'}{x.diario > 0 && (Number(x.minimo) !== x.k.minSug || Number(x.maximo) !== x.k.maxSug) && <span className="text-slate-400"> → {x.k.minSug} / {x.k.maxSug}</span>}</td>
            {(p.precios || p.costos) && <td className="p-2 text-right whitespace-nowrap">{precioDe(x) != null ? fM(precioDe(x)) : '—'}<div className="text-[10px] text-slate-400 truncate max-w-[140px]">{x.proveedor || (x.costo != null ? 'costo kardex' : '')}</div></td>}
            <td className="p-2">{p.precios && <button type="button" className="text-industrial-blue" title="Historial de precios" onClick={() => setHist(x)}><i className="fa-solid fa-clock-rotate-left" /></button>}</td>
          </tr>)}</tbody>
        </table>
        {!vis.length && <p className="p-4 text-xs text-slate-400 font-semibold">{f === 'pedir' ? 'No hay nada que pedir: todo está sobre el punto de pedido. 👍' : 'Nada con ese filtro.'}</p>}
      </div>
      <p className="text-[10px] text-slate-400">* Entrega sin historial propio del artículo (se usa el promedio o el valor por defecto). Pase el mouse sobre “Ya pedido” para ver las solicitudes.</p>

      {p.precios && <Gasto />}

      {pedir && <ModalSolicitud sugeridas={pedir} onCerrar={() => setPedir(null)} onGuardado={id => { toast('Solicitud registrada'); cargar(meses); nav(`/compras/sc/${id}`) }} />}
      {hist && <Historial a={hist} onCerrar={() => setHist(null)} />}
    </div>
  )
}

function Mantenimientos({ dem, horizonte, filas, pide, onPedir }: { dem: Demanda; horizonte: number; filas: Fila[]; pide: boolean; onPedir: (ls: { id: string; texto: string; falta: number; necesita: number }[]) => void }) {
  const [ver, setVer] = useState(false)
  const porId = new Map(filas.map(x => [x.id, x]))
  const lista = [...dem.porArticulo.entries()].map(([id, e]) => {
    const a = porId.get(id), hay = a?.saldo ?? 0, camino = a?.en_camino ?? 0, necesita = Math.round(e.cantidad * 100) / 100
    return { id, componente: e.componente, codigo: a?.codigo ?? e.codigo, nombre: a?.nombre ?? e.nombre ?? '', cambios: e.cambios, carros: e.unidades.size, necesita, hay, camino,
      falta: Math.max(0, Math.ceil(Math.round((necesita - Math.max(hay, 0) - camino) * 1000) / 1000)), unidades: [...e.unidades].sort() }
  }).sort((x, y) => (y.falta > 0 ? 1 : 0) - (x.falta > 0 ? 1 : 0) || x.componente.localeCompare(y.componente) || x.nombre.localeCompare(y.nombre))
  const faltan = lista.filter(x => x.falta > 0)
  const carros = new Set(dem.servicios.map(s => s.codigo)).size
  return (
    <div className="tarjeta p-4 space-y-3" data-mantenimientos>
      <div className="flex flex-wrap items-center gap-2"><h3 className="font-extrabold text-industrial-navy text-sm"><i className="fa-solid fa-oil-can mr-1.5" />Cuánto comprar para los cambios programados de los próximos {horizonte} días</h3>
        <span className="flex-1" />
        {pide && <button type="button" className="btn-rojo" data-pedir-mant disabled={!faltan.length} onClick={() => onPedir(faltan.map(x => ({ id: x.id, texto: `${x.codigo || ''} · ${x.nombre}`, falta: x.falta, necesita: x.necesita })))}><i className="fa-solid fa-cart-plus" />Pedir lo que falta ({faltan.length})</button>}</div>
      <p className="text-xs text-slate-500">{carros} carro(s) con el cambio <b>vencido</b> o que les toca hasta el {fD(sumarDias(hoyISO(), horizonte))} (según los km que andan), por lo que dice su <b>ficha técnica</b>.
        <b> Falta comprar</b> = lo que se necesita − lo que hay en bodega − lo que ya está pedido. Solo cuenta los mantenimientos: la tabla de abajo suma además el consumo de reparaciones.</p>
      {lista.length > 0 && <div className="overflow-x-auto"><table className="w-full text-xs" data-tabla-mant>
        <thead className="bg-slate-50 text-[10px] uppercase text-slate-500"><tr><th className="p-2 text-left">Qué</th><th className="p-2 text-left">Artículo</th><th className="p-2 text-right">Cambios</th><th className="p-2 text-right">Se necesita</th>
          <th className="p-2 text-right">Hay</th><th className="p-2 text-right">Ya pedido</th><th className="p-2 text-right">Falta comprar</th></tr></thead>
        <tbody className="divide-y divide-slate-100">{lista.map(x => <tr key={x.id} data-mant-art={x.codigo || x.nombre} className={x.falta ? 'bg-red-50/40' : ''}>
          <td className="p-2 text-slate-500">{x.componente}</td>
          <td className="p-2"><b className="font-mono text-industrial-navy">{x.codigo}</b> {x.nombre}</td>
          <td className="p-2 text-right" title={x.unidades.join(', ')}>{x.cambios}{x.cambios !== x.carros && <span className="text-slate-400"> ({x.carros} carros)</span>}</td>
          <td className="p-2 text-right font-bold">{fN(x.necesita, 2)}</td>
          <td className={'p-2 text-right ' + (x.hay <= 0 ? 'text-industrial-red font-bold' : '')}>{fN(x.hay, 2)}</td>
          <td className="p-2 text-right">{x.camino ? <b className="text-industrial-blue">{fN(x.camino, 2)}</b> : '—'}</td>
          <td className="p-2 text-right text-sm" data-falta>{x.falta ? <b className="text-industrial-red">{fN(x.falta, 0)}</b> : <span className="text-emerald-600 font-bold">alcanza ✓</span>}</td>
        </tr>)}</tbody></table></div>}
      {!lista.length && <p className="text-xs text-slate-400 font-semibold">No hay cambios programados con ficha técnica en estos días.</p>}
      <button type="button" className="text-industrial-blue text-xs font-bold hover:underline" onClick={() => setVer(!ver)}>{ver ? 'Ocultar' : `Ver ${dem.servicios.length} mantenimientos`}</button>
      {ver && <div className="max-h-64 overflow-y-auto text-xs divide-y divide-slate-100">{dem.servicios.map((s, i) => <div key={i} className="flex flex-wrap gap-2 py-1"><b className="font-mono w-16">{s.codigo}</b><span className="w-32">{s.sistema}</span>
        <Pildora tipo={s.estado === 'VENCIDO' ? 'mal' : 'alerta'}>{s.estado === 'VENCIDO' ? 'Vencido' : fD(s.fecha)}</Pildora>{s.veces > 1 && <Pildora tipo="neutro">{s.veces} veces</Pildora>}<span className="text-slate-500">{s.items.join(', ')}</span></div>)}</div>}
      {dem.sinArticulo.length > 0 && <div className="space-y-1"><p className="text-xs font-bold text-amber-700"><i className="fa-solid fa-link-slash mr-1" />Sin artículo del kardex en la ficha (no se pueden cruzar con el saldo):</p>
        <table className="w-full text-xs"><tbody className="divide-y divide-slate-100">{dem.sinArticulo.map((x, i) => <tr key={i}><td className="py-1">{x.componente}{x.especificacion ? ` · ${x.especificacion}` : ''}</td><td className="py-1 text-right font-bold">{fN(x.cantidad, 2)} {x.unidad}</td><td className="py-1 pl-3 text-slate-400">{x.unidades.join(', ')}</td></tr>)}</tbody></table></div>}
      {dem.sinFicha.length > 0 && <Aviso tipo="alerta">{dem.sinFicha.length} unidad(es) con mantenimiento próximo no tienen ficha técnica, así que no se sabe cuánto piden: {dem.sinFicha.slice(0, 25).join(', ')}{dem.sinFicha.length > 25 ? '…' : ''}. Llénela en Flota → Fichas técnicas.</Aviso>}
    </div>
  )
}

function Gasto() {
  const [desde, setDesde] = useState(() => sumarDias(hoyISO(), -180))
  const [hasta, setHasta] = useState(hoyISO())
  const [g, setG] = useState<R | null>(null)
  useEffect(() => { setG(null); gastoCompras(desde, hasta).then(setG).catch(() => setG({ total: 0, por_mes: [], por_proveedor: [], por_linea: [] })) }, [desde, hasta])
  const max = (l: R[]) => Math.max(1, ...l.map(x => Number(x.monto)))
  return (
    <div className="tarjeta p-4 space-y-3" data-gasto>
      <div className="flex flex-wrap items-center gap-2"><h3 className="font-extrabold text-industrial-navy text-sm"><i className="fa-solid fa-sack-dollar mr-1.5" />Gasto en compras aprobadas (sin IVA)</h3><span className="flex-1" />
        <input type="date" className="campo-texto w-auto !py-1" value={desde} onChange={e => setDesde(e.target.value)} /><span className="text-xs">a</span><input type="date" className="campo-texto w-auto !py-1" value={hasta} onChange={e => setHasta(e.target.value)} /></div>
      {!g ? <Cargando /> : <>
        <p className="text-xs">Total <b className="text-industrial-navy text-sm">{fM(g.total)}</b> en {g.compras} compra(s).</p>
        <div className="grid md:grid-cols-3 gap-4">
          <div className="space-y-1.5"><p className="etiqueta">Por mes</p>{g.por_mes.map((x: R) => <BarraH key={x.mes} k={x.mes} v={Number(x.monto)} max={max(g.por_mes)} texto={fM(x.monto)} />)}</div>
          <div className="space-y-1.5"><p className="etiqueta">Por proveedor</p>{g.por_proveedor.slice(0, 10).map((x: R) => <BarraH key={x.proveedor} k={`${x.proveedor}${x.dias_entrega != null ? ` · entrega ${x.dias_entrega} d` : ''}`} v={Number(x.monto)} max={max(g.por_proveedor)} texto={fM(x.monto)} />)}</div>
          <div className="space-y-1.5"><p className="etiqueta">Por línea</p>{g.por_linea.map((x: R) => <BarraH key={x.linea} k={x.linea} v={Number(x.monto)} max={max(g.por_linea)} texto={fM(x.monto)} />)}</div>
        </div>
        {!g.por_mes.length && <p className="text-xs text-slate-400">Sin compras aprobadas en esas fechas.</p>}
      </>}
    </div>
  )
}

function Historial({ a, onCerrar }: { a: Fila; onCerrar: () => void }) {
  const [l, setL] = useState<R[] | null>(null)
  useEffect(() => { historialPrecios(a.id).then(setL).catch(() => setL([])) }, [a.id])
  const elegidas = (l || []).filter(x => x.elegida)
  const min = elegidas.length ? Math.min(...elegidas.map(x => Number(x.precio))) : null
  return (
    <Modal titulo={`Precios de ${a.codigo || ''} ${a.nombre}`} icono="fa-clock-rotate-left" ancho="max-w-2xl" onCerrar={onCerrar} pie={<button type="button" className="btn-gris" onClick={onCerrar}>Cerrar</button>}>
      {!l ? <Cargando /> : !l.length ? <p className="text-xs text-slate-400">Este artículo no tiene cotizaciones en el sistema.</p> : <>
        {min != null && <p className="text-xs">Precio más bajo comprado: <b>{fM(min)}</b> · último: <b>{fM(elegidas[0].precio)}</b>{Number(elegidas[0].precio) > min && <span className="text-industrial-red font-bold"> (+{fN((Number(elegidas[0].precio) / min - 1) * 100, 0)} %)</span>}</p>}
        <table className="w-full text-xs"><thead className="text-[10px] uppercase text-slate-500"><tr><th className="text-left p-1">Fecha</th><th className="text-left p-1">SC</th><th className="text-left p-1">Proveedor</th><th className="text-right p-1">Precio</th><th className="text-right p-1">Cant.</th><th className="text-right p-1">Plazo</th><th /></tr></thead>
          <tbody className="divide-y divide-slate-100">{l.map((x, i) => <tr key={i} className={x.elegida ? 'font-bold' : 'text-slate-500'}><td className="p-1">{fD(x.fecha)}</td><td className="p-1 font-mono">{x.solicitud}</td><td className="p-1">{x.proveedor}</td>
            <td className="p-1 text-right">{fM(x.precio)}</td><td className="p-1 text-right">{fN(x.cantidad, 2)} {x.unidad}</td><td className="p-1 text-right">{x.plazo_entrega_dias != null ? `${x.plazo_entrega_dias} d` : ''}</td><td className="p-1">{x.elegida && <Pildora tipo="ok">Elegida</Pildora>}</td></tr>)}</tbody></table>
      </>}
    </Modal>
  )
}
