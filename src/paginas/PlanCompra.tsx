/* eslint-disable @typescript-eslint/no-explicit-any */
// 112: Compras → Plan de compra del mes. En vez de comprar todos los meses la misma plata, se compra lo que piden
// los cambios pronosticados del mes (aceites y filtros, por la ficha técnica de cada unidad) + un stock de seguridad.
import { useEffect, useMemo, useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { useSesion } from '../lib/sesion'
import { ok, supabase } from '../lib/supabase'
import { rpc } from '../lib/personal'
import { fM, fN, norm } from '../lib/inventario'
import { hoyISO } from '../lib/formato'
import { cargarFoto } from '../lib/motor'
import { leerFichasTodas } from '../lib/fichaTecnica'
import { demandaPreventiva, leerAnalisis, type ArticuloAnalisis, type Demanda } from '../lib/analisisCompras'
import { clasificacion, leerVisual, type FilaVisual } from '../lib/inventarioVisual'
import { exportarExcel } from '../lib/tableros'
import { Aviso, Cargando, Modal, Pildora, useToast } from '../components/ui'
import { Tarjeta } from '../components/TablaKardex'
import { ModalSolicitud, usePermisosCompra } from './Compras'

const MESES = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre']
const nombreMes = (m: string) => `${MESES[Number(m.slice(5, 7)) - 1]} ${m.slice(0, 4)}`
const sumarMes = (m: string, n: number) => { const d = new Date(Number(m.slice(0, 4)), Number(m.slice(5, 7)) - 1 + n, 1); return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-01` }
const finMes = (m: string) => { const d = new Date(Number(m.slice(0, 4)), Number(m.slice(5, 7)), 0); return `${m.slice(0, 8)}${String(d.getDate()).padStart(2, '0')}` }
const dias = (a: string, b: string) => Math.round((new Date(b + 'T12:00:00').getTime() - new Date(a + 'T12:00:00').getTime()) / 86400000)
const arriba = (x: number) => Math.ceil(Math.round(x * 1000) / 1000)

export interface LineaPlan {
  articulo_id: string; codigo: string | null; nombre: string; tipo: 'fluido' | 'filtro'; cambios: number; unidades: number
  antes: number; mes: number; seguridad: number; saldo: number; en_camino: number; sugerido: number; comprar: number
  precio: number | null; valor: number; consumo_mes: number
  /** 116: conversión de litros de la ficha a la unidad del kardex, o aviso si no se pudo saber la unidad */
  conversion?: string | null; sinConfirmar?: boolean
}
interface Plan { id: string; mes: string; estado: 'borrador' | 'aprobado'; seguridad_pct: number; lineas: LineaPlan[]; total: number; cambios: number; observacion: string | null; aprobado_en: string | null; solicitud_id: string | null; creado_en: string }

/** Cuánto comprar: lo que piden los cambios antes del mes (con lo que hay) + los del mes + seguridad − saldo − ya pedido. */
export function calcularLinea(a: Pick<ArticuloAnalisis, 'saldo' | 'en_camino'>, antes: number, mes: number, pct: number) {
  const seguridad = mes > 0 ? arriba(mes * pct / 100) : 0
  const disponible = Math.max(0, a.saldo) + Math.max(0, a.en_camino)
  return { seguridad, sugerido: Math.max(0, arriba(antes + mes + seguridad - disponible)) }
}

export default function PlanCompra() {
  const P = usePermisosCompra()
  const { perfil } = useSesion()
  const toast = useToast()
  const nav = useNavigate()
  const aprueba = ['maestro', 'gerente'].includes(perfil?.rol || '')
  const hoy = hoyISO()
  const esteMes = hoy.slice(0, 8) + '01'
  const [mes, setMes] = useState(sumarMes(esteMes, 1))
  const [pct, setPct] = useState(10)
  const [base, setBase] = useState<{ arts: ArticuloAnalisis[]; F: any; fichas: any[]; vis: Map<string, FilaVisual>; precios: boolean } | null>(null)
  const [error, setError] = useState('')
  const [planes, setPlanes] = useState<Plan[] | null>(null)
  const [cant, setCant] = useState<Record<string, number>>({})
  const [real, setReal] = useState<Record<string, { salidas: number; entradas: number; entradas_6m: number }>>({})
  const [verUnidades, setVerUnidades] = useState(false)
  const [pedir, setPedir] = useState<any[] | null>(null)
  const [anular, setAnular] = useState<Plan | null>(null)
  const [motivo, setMotivo] = useState('')
  const [q, setQ] = useState('')
  const [ocupado, setOcupado] = useState(false)

  const cargarPlanes = () => supabase.from('planes_compra').select('*').eq('anulado', false).order('mes', { ascending: false }).limit(24)
    .then(r => setPlanes(((r.data as any[]) || []).map(p => ({ ...p, total: Number(p.total), seguridad_pct: Number(p.seguridad_pct) }))))
  useEffect(() => {
    Promise.all([leerAnalisis(), cargarFoto(), leerFichasTodas(), leerVisual()])
      .then(([a, F, fichas, vis]) => setBase({ arts: a.articulos, F, fichas, vis, precios: a.parametros.precios || a.parametros.costos }))
      .catch(e => setError((e as Error).message))
    void cargarPlanes()
  }, [])

  const guardado = planes?.find(p => p.mes === mes) || null
  useEffect(() => { if (guardado) setPct(guardado.seguridad_pct); setCant({}) }, [mes, guardado?.id])

  // Demanda: antes del mes (incluye vencidos) y dentro del mes
  const dem = useMemo(() => {
    if (!base) return null
    const ini = mes < hoy ? hoy : mes, fin = finMes(mes)
    if (fin < hoy) return null
    const hasta = dias(hoy, fin)
    const delMes: Demanda = demandaPreventiva(base.F, base.fichas, hasta, ini > hoy ? ini : undefined, { sinMuyVencidos: true })
    const antes: Demanda | null = ini > hoy ? demandaPreventiva(base.F, base.fichas, Math.max(0, dias(hoy, ini) - 1), undefined, { sinMuyVencidos: true }) : null
    return { delMes, antes }
  }, [base, mes])

  const calculadas: LineaPlan[] = useMemo(() => {
    if (!base || !dem) return []
    const porId = new Map(base.arts.map(a => [a.id, a]))
    const ids = new Set([...dem.delMes.porArticulo.keys(), ...(dem.antes?.porArticulo.keys() || [])])
    const out: LineaPlan[] = []
    for (const id of ids) {
      const m = dem.delMes.porArticulo.get(id), b = dem.antes?.porArticulo.get(id)
      const e = m || b!
      const a = porId.get(id)
      const c = clasificacion({ id, nombre: a?.nombre || e.nombre || '' }, base.vis)
      const tipo = c?.categoria === 'fluido' || e.tipo === 'liquido' ? 'fluido' : c?.categoria === 'filtro' || e.tipo === 'filtro' ? 'filtro' : null
      if (!tipo) continue // 112: solo aceites/fluidos y filtros (baterías y arranques no entran al pronóstico)
      const saldo = a?.saldo ?? 0, en_camino = a?.en_camino ?? 0
      const antes = Math.round((b?.cantidad || 0) * 1000) / 1000, delMes = Math.round((m?.cantidad || 0) * 1000) / 1000
      const k = calcularLinea({ saldo, en_camino }, antes, delMes, pct)
      // 116: primero el costo del kardex (viene en la misma unidad del kardex); la cotización puede ser por otra presentación
      const precio = a ? (a.costo != null && a.costo > 0 ? a.costo : a.precio) : null
      out.push({ articulo_id: id, codigo: a?.codigo ?? e.codigo, nombre: a?.nombre || e.nombre || e.componente, tipo, cambios: m?.cambios || 0, unidades: m?.unidades.size || 0,
        antes, mes: delMes, seguridad: k.seguridad, saldo, en_camino, sugerido: k.sugerido, comprar: k.sugerido, precio, valor: precio ? k.sugerido * precio : 0, consumo_mes: a?.mensual || 0,
        conversion: m?.conversion || b?.conversion || null, sinConfirmar: !!(m?.sinConfirmar || b?.sinConfirmar) })
    }
    return out.sort((x, y) => x.tipo.localeCompare(y.tipo) || y.valor - x.valor || x.nombre.localeCompare(y.nombre))
  }, [base, dem, pct])

  // Lo que se ve: el plan guardado (foto del día en que se guardó) o el cálculo de hoy con las cantidades corregidas
  const editable = !guardado || guardado.estado === 'borrador'
  const lineas: LineaPlan[] = useMemo(() => {
    const src = guardado && !editable ? guardado.lineas : calculadas
    return src.map(l => {
      const comprar = editable && cant[l.articulo_id] != null ? cant[l.articulo_id] : (guardado && editable ? (guardado.lineas.find(g => g.articulo_id === l.articulo_id)?.comprar ?? l.comprar) : l.comprar)
      return { ...l, comprar, valor: l.precio ? comprar * l.precio : 0 }
    })
  }, [guardado, editable, calculadas, cant])

  const idsClave = lineas.map(l => l.articulo_id).join(',')
  useEffect(() => {
    if (!lineas.length) { setReal({}); return }
    rpc('plan_compra_real', { p_mes: mes, p_ids: lineas.map(l => l.articulo_id) }).then(r => setReal((r as any) || {})).catch(() => setReal({}))
  }, [mes, idsClave])

  if (error) return <Aviso tipo="mal">{error}</Aviso>
  if (!base || !planes) return <Cargando texto="Calculando los cambios pronosticados…" />

  const total = lineas.reduce((s, l) => s + l.valor, 0)
  const antesPorMes = lineas.reduce((s, l) => s + (real[l.articulo_id]?.entradas_6m || 0) / 6 * (l.precio || 0), 0)
  const cambiosMes = dem ? dem.delMes.servicios.reduce((s, x) => s + x.veces, 0) : guardado?.cambios || 0
  const unidadesMes = dem ? new Set(dem.delMes.servicios.map(s => s.codigo)).size : 0
  const pasado = mes < esteMes
  const t = norm(q)
  const vis = lineas.filter(l => !t || norm(`${l.codigo || ''} ${l.nombre}`).includes(t))
  const sinPrecio = lineas.filter(l => l.comprar > 0 && !l.precio).length

  async function guardar() {
    setOcupado(true)
    try {
      ok(await supabase.rpc('guardar_plan_compra', { p: { mes, seguridad_pct: pct, cambios: cambiosMes, lineas: lineas.map(l => ({ ...l, valor: Math.round(l.valor * 100) / 100 })) } }))
      toast('Plan guardado', `Plan de ${nombreMes(mes)}: ${fM(total)}`); setCant({}); await cargarPlanes()
    } catch (e) { toast('No se pudo guardar', (e as Error).message, 'alerta') } finally { setOcupado(false) }
  }
  async function aprobar() {
    if (!guardado) return
    if (!window.confirm(`¿Aprobar el plan de compra de ${nombreMes(mes)} por ${fM(guardado.total)}?\nDespués ya no se puede cambiar (solo anular con motivo).`)) return
    try { ok(await supabase.rpc('aprobar_plan_compra', { p_id: guardado.id })); toast('Plan aprobado'); await cargarPlanes() } catch (e) { toast('No se pudo aprobar', (e as Error).message, 'alerta') }
  }
  async function confirmarAnular() {
    if (!anular) return
    try { ok(await supabase.rpc('anular_plan_compra', { p_id: anular.id, p_motivo: motivo })); toast('Plan anulado'); setAnular(null); setMotivo(''); await cargarPlanes() }
    catch (e) { toast('No se pudo anular', (e as Error).message, 'alerta') }
  }
  function pedirPlan() {
    const ls = lineas.filter(l => l.comprar > 0)
    if (!ls.length) { toast('Nada que pedir', 'Con el saldo y lo ya pedido alcanza para los cambios del mes.', 'alerta'); return }
    setPedir(ls.map(l => ({ articulo_id: l.articulo_id, texto: `${l.codigo || ''} · ${l.nombre}`, cantidad: l.comprar,
      observacion: `Plan de compra ${nombreMes(mes)}: ${l.cambios} cambio(s) del mes (${fN(l.mes, 2)}) + seguridad ${fN(l.seguridad, 2)}` })))
  }
  function excel() {
    exportarExcel(`plan_compra_${mes.slice(0, 7)}`, 'PLAN DE COMPRA DEL MES', nombreMes(mes),
      [['Cambios pronosticados', cambiosMes], ['Stock de seguridad', `${pct} %`], ['Total del plan', Math.round(total * 100) / 100], ['Antes se compraba por mes (prom. 6 meses)', Math.round(antesPorMes * 100) / 100]],
      [{ titulo: 'Plan', cab: ['Código', 'Artículo', 'Tipo', 'Cambios del mes', 'Antes del mes', 'Para el mes', 'Seguridad', 'Saldo', 'Ya pedido', 'Sugerido', 'Comprar', 'Precio', 'Valor', 'Consumo real/mes', 'Salidas del mes', 'Entradas del mes'],
        num: [3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15],
        filas: lineas.map(l => [l.codigo || '', l.nombre, l.tipo === 'fluido' ? 'Fluido' : 'Filtro', l.cambios, l.antes, l.mes, l.seguridad, l.saldo, l.en_camino, l.sugerido, l.comprar, l.precio ?? '', Math.round(l.valor * 100) / 100, l.consumo_mes,
          real[l.articulo_id]?.salidas ?? '', real[l.articulo_id]?.entradas ?? ''])}])
  }

  const opcionesMes = [sumarMes(esteMes, 2), sumarMes(esteMes, 1), esteMes, ...planes.map(p => p.mes)].filter((m, i, a) => a.indexOf(m) === i).sort().reverse()

  return (
    <div className="space-y-4" data-plan-compra>
      <Aviso tipo="info">
        <b>Comprar lo planificado:</b> el sistema cuenta los cambios de aceite y filtros que les tocan a las unidades en el mes (por kilometraje o tiempo, con la ficha técnica de cada una),
        les suma un pequeño stock de seguridad y resta lo que hay en bodega y lo ya pedido. Entran el <b>cambio de aceite de motor</b> (aceite y sus filtros) y el de <b>caja y corona</b> (aceite de caja y de diferencial).
        Hidráulico, refrigerante, filtro secante, baterías y motores de arranque no entran todavía. Los litros de la ficha se pasan a la unidad del kardex (galón, balde o tanque) y el valor usa el costo del kardex.
      </Aviso>
      <div className="flex flex-wrap items-center gap-2">
        <span className="text-sm font-bold text-slate-600">Mes:</span>
        <select className="campo-texto w-auto" value={mes} onChange={e => setMes(e.target.value)} data-mes-plan>
          {opcionesMes.map(m => <option key={m} value={m}>{nombreMes(m)}{m === esteMes ? ' (este mes)' : ''}{planes.find(p => p.mes === m) ? ' · con plan' : ''}</option>)}
        </select>
        <span className="text-sm font-bold text-slate-600 ml-2">Seguridad:</span>
        <select className="campo-texto w-auto" value={pct} disabled={!editable} onChange={e => { setPct(Number(e.target.value)); setCant({}) }} data-seguridad>
          {[0, 5, 10, 15, 20, 25, 30].map(n => <option key={n} value={n}>{n} % de lo del mes</option>)}
        </select>
        {guardado && <Pildora tipo={guardado.estado === 'aprobado' ? 'ok' : 'alerta'}>{guardado.estado === 'aprobado' ? 'APROBADO' : 'BORRADOR GUARDADO'}</Pildora>}
        <button type="button" className="btn-gris ml-auto" onClick={excel}><i className="fa-solid fa-file-excel" />Excel</button>
      </div>

      <div className="grid grid-cols-2 lg:grid-cols-4 gap-2">
        <Tarjeta k="Cambios pronosticados" v={<span data-cambios-mes>{cambiosMes}</span>} s={`${unidadesMes} unidades en ${nombreMes(mes)}`} tono="azul" />
        <Tarjeta k="Artículos a comprar" v={lineas.filter(l => l.comprar > 0).length} s={`de ${lineas.length} que piden los cambios`} />
        {base.precios && <Tarjeta k="Total del plan" v={<span data-total-plan>{fM(total)}</span>} s={sinPrecio ? `${sinPrecio} sin precio` : 'con el último precio (sin IVA)'} tono="ok" />}
        {base.precios && <Tarjeta k="Antes se compraba por mes" v={fM(antesPorMes)} s={antesPorMes > 0 ? (total < antesPorMes ? `el plan es ${fN((1 - total / antesPorMes) * 100, 0)} % menos` : `el plan es ${fN((total / antesPorMes - 1) * 100, 0)} % más`) : 'promedio de ingresos de 6 meses'} tono={antesPorMes > 0 && total < antesPorMes ? 'ok' : undefined} />}
      </div>

      {dem && dem.delMes.sinFicha.length > 0 && <Aviso tipo="alerta">
        <b>{dem.delMes.sinFicha.length} unidad(es) tienen cambio en el mes pero no tienen ficha técnica</b>: sus aceites y filtros <b>no</b> se cuentan. Complete la ficha en Flota → Fichas técnicas: {dem.delMes.sinFicha.slice(0, 15).join(', ')}{dem.delMes.sinFicha.length > 15 ? '…' : ''}.
      </Aviso>}
      {dem && dem.delMes.sinArticulo.length > 0 && <Aviso tipo="alerta">
        <b>Componentes de la ficha sin artículo del kardex</b> (no se pueden comprar desde aquí): {dem.delMes.sinArticulo.map(s => `${s.componente}${s.especificacion ? ' ' + s.especificacion : ''} (${fN(s.cantidad, 2)} ${s.unidad})`).join(', ')}.
      </Aviso>}
      {dem && ((dem.antes?.muyVencidos?.length || 0) + (dem.delMes.muyVencidos?.length || 0)) > 0 && <Aviso tipo="info">
        <b>No se cuentan {new Set([...(dem.antes?.muyVencidos || []), ...(dem.delMes.muyVencidos || [])].map(x => x.codigo + x.sistema)).size} cambios «muy vencidos»</b> (atrasados más de un intervalo completo): casi siempre es que falta registrar el último cambio. Revíselos en Inventarios → Registro de componentes: {[...new Set([...(dem.antes?.muyVencidos || []), ...(dem.delMes.muyVencidos || [])].map(x => `${x.codigo} (${x.sistema})`))].slice(0, 15).join(', ')}{((dem.antes?.muyVencidos?.length || 0) + (dem.delMes.muyVencidos?.length || 0)) > 15 ? '…' : ''}.
      </Aviso>}
      {pasado && <Aviso tipo="info">Es un mes que ya pasó: se muestra el plan guardado y lo que de verdad salió de bodega.</Aviso>}
      {!dem && !guardado && <Aviso tipo="info">No hay plan guardado para {nombreMes(mes)}.</Aviso>}

      {dem && <div className="tarjeta p-3 text-sm">
        <button type="button" className="font-bold text-industrial-blue hover:underline" onClick={() => setVerUnidades(!verUnidades)}>
          <i className={`fa-solid ${verUnidades ? 'fa-chevron-up' : 'fa-chevron-down'} mr-1`} />{verUnidades ? 'Ocultar' : 'Ver'} las unidades y cambios del mes ({dem.delMes.servicios.length})</button>
        {verUnidades && <div className="mt-2 max-h-72 overflow-y-auto">
          <table className="w-full text-xs"><thead className="text-slate-500 uppercase"><tr><th className="text-left p-1">Unidad</th><th className="text-left p-1">Sistema</th><th className="text-left p-1">Fecha prevista</th><th className="text-right p-1">Veces</th><th className="text-left p-1">Componentes</th></tr></thead>
            <tbody>{dem.delMes.servicios.map((s, i) => <tr key={i} className="border-t border-slate-100"><td className="p-1 font-bold">{s.codigo}</td><td className="p-1">{s.sistema}</td><td className="p-1">{s.estado === 'VENCIDO' ? <span className="text-industrial-red font-bold">vencido</span> : s.fecha}</td><td className="p-1 text-right">{s.veces}</td><td className="p-1">{s.items.join(', ')}</td></tr>)}</tbody></table>
        </div>}
      </div>}

      <div className="flex flex-wrap gap-2 items-center">
        <input className="campo-texto max-w-xs" placeholder="Buscar artículo…" value={q} onChange={e => setQ(e.target.value)} />
        <span className="text-xs text-slate-500">Comprar = cambios antes del mes + cambios del mes + seguridad − saldo − ya pedido. Puede corregir la cantidad antes de guardar.</span>
      </div>
      <div className="tarjeta overflow-x-auto">
        <table className="w-full text-xs" data-tabla-plan>
          <thead className="bg-slate-50 text-slate-500 uppercase"><tr className="[&>th]:p-2 [&>th]:text-right">
            <th className="!text-left">Artículo</th><th>Cambios</th><th title="Lo que piden los cambios que tocan antes de empezar el mes (incluye vencidos)">Antes del mes</th><th>Para el mes</th><th>Seguridad</th><th>Saldo</th><th>Ya pedido</th><th>Comprar</th>
            {base.precios && <><th>Precio</th><th>Valor</th></>}<th title="Promedio real de salidas por mes (todas, no solo mantenimientos)">Consumo real/mes</th><th title="Salidas de bodega en el mes del plan">Salió en el mes</th>
          </tr></thead>
          <tbody>
            {vis.map(l => {
              const r = real[l.articulo_id]
              return (
                <tr key={l.articulo_id} className="border-t border-slate-100 [&>td]:p-2 [&>td]:text-right" data-linea-plan={l.codigo || l.articulo_id}>
                  <td className="!text-left"><b>{l.nombre}</b><div className="text-slate-400">{l.codigo || 's/c'} · {l.tipo === 'fluido' ? 'fluido' : 'filtro'}{l.conversion && <> · <span className="text-industrial-blue" data-conversion>{l.conversion}</span></>}</div>
                    {l.sinConfirmar && <div className="text-[10px] text-amber-700 font-bold" data-sin-confirmar>No sé en qué unidad lleva el kardex este artículo: se tomó 1 litro = 1 unidad. Llene «cantidad en unidad del kardex» en la ficha técnica.</div>}
                    {l.consumo_mes > 0 && l.comprar > 3 * l.consumo_mes && <div className="text-[10px] text-industrial-red font-bold" data-muy-alto>Revise: es {fN(l.comprar / l.consumo_mes, 0)} veces lo que sale por mes</div>}</td>
                  <td>{l.cambios}</td><td>{fN(l.antes)}</td><td>{fN(l.mes)}</td><td>{fN(l.seguridad)}</td>
                  <td className={l.saldo <= 0 ? 'text-industrial-red font-bold' : ''}>{fN(l.saldo)}</td><td>{fN(l.en_camino)}</td>
                  <td>{editable && !pasado
                    ? <input className="campo-texto !py-1 w-20 text-right" inputMode="decimal" value={l.comprar} data-comprar
                        onChange={e => { const n = Number(e.target.value.replace(',', '.')); setCant(c => ({ ...c, [l.articulo_id]: isFinite(n) && n >= 0 ? n : 0 })) }} />
                    : <b>{fN(l.comprar)}</b>}
                    {l.comprar !== l.sugerido && <div className="text-[10px] text-amber-700">sugerido {fN(l.sugerido)}</div>}</td>
                  {base.precios && <><td>{l.precio ? fM(l.precio) : '—'}</td><td className="font-bold">{l.valor ? fM(l.valor) : '—'}</td></>}
                  <td className={l.consumo_mes > l.mes + l.seguridad + l.antes && l.consumo_mes > 0 ? 'text-amber-700 font-bold' : ''} title={l.consumo_mes > l.mes + l.seguridad ? 'Se usa más de lo que piden los cambios (también sale en reparaciones o rellenos)' : ''}>{fN(l.consumo_mes)}</td>
                  <td>{r ? fN(r.salidas) : '—'}</td>
                </tr>
              )
            })}
          </tbody>
        </table>
        {!vis.length && <div className="p-4 text-sm text-slate-500">No hay aceites ni filtros que pidan los cambios de este mes.</div>}
      </div>
      <p className="text-xs text-slate-500">Si el <b>consumo real/mes</b> sale en amarillo es porque ese artículo también se usa fuera de los cambios (reparaciones, rellenos): revise si conviene subir la cantidad.</p>

      <div className="flex flex-wrap gap-2 items-center">
        {editable && !pasado && <button type="button" className="btn-azul" disabled={ocupado || !lineas.length} onClick={() => void guardar()} data-guardar-plan>
          <i className="fa-solid fa-floppy-disk" />{guardado ? 'Guardar cambios del plan' : 'Guardar plan'}</button>}
        {guardado && guardado.estado === 'borrador' && aprueba && <button type="button" className="btn-verde" onClick={() => void aprobar()} data-aprobar-plan><i className="fa-solid fa-check" />Aprobar plan</button>}
        {guardado && guardado.estado === 'borrador' && !aprueba && <span className="text-xs text-slate-500">El plan lo aprueba el maestro o el gerente.</span>}
        {guardado && guardado.estado === 'aprobado' && P.pide && !guardado.solicitud_id && <button type="button" className="btn-rojo" onClick={pedirPlan} data-pedir-plan><i className="fa-solid fa-cart-plus" />Pedir lo del plan</button>}
        {guardado?.solicitud_id && <button type="button" className="btn-gris" onClick={() => nav(`/compras/sc/${guardado.solicitud_id}`)}><i className="fa-solid fa-file-invoice" />Ver la solicitud del plan</button>}
        {guardado && (guardado.estado === 'borrador' || aprueba) && <button type="button" className="btn-peligro ml-auto" onClick={() => setAnular(guardado)}>Anular plan</button>}
      </div>

      {planes.length > 0 && <div className="tarjeta p-3">
        <h3 className="font-bold text-industrial-navy mb-2"><i className="fa-solid fa-scale-balanced mr-2 text-slate-400" />Planes guardados</h3>
        <table className="w-full text-xs"><thead className="text-slate-500 uppercase"><tr className="[&>th]:p-1 [&>th]:text-left"><th>Mes</th><th>Estado</th><th className="!text-right">Cambios</th>{base.precios && <th className="!text-right">Total</th>}<th>Solicitud</th></tr></thead>
          <tbody>{planes.map(p => <tr key={p.id} className="border-t border-slate-100 [&>td]:p-1 cursor-pointer hover:bg-slate-50" onClick={() => setMes(p.mes)}>
            <td className="font-bold">{nombreMes(p.mes)}</td><td>{p.estado === 'aprobado' ? <Pildora tipo="ok">APROBADO</Pildora> : <Pildora tipo="alerta">BORRADOR</Pildora>}</td>
            <td className="text-right">{p.cambios}</td>{base.precios && <td className="text-right">{fM(p.total)}</td>}<td>{p.solicitud_id ? 'pedida' : '—'}</td></tr>)}</tbody></table>
      </div>}

      {pedir && <ModalSolicitud sugeridas={pedir} onCerrar={() => setPedir(null)} onGuardado={async id => {
        if (guardado) { try { ok(await supabase.rpc('ligar_plan_solicitud', { p_id: guardado.id, p_solicitud: id })) } catch { /* la solicitud ya quedó */ } }
        toast('Solicitud registrada', 'Quedó ligada al plan del mes'); await cargarPlanes(); nav(`/compras/sc/${id}`)
      }} />}
      {anular && <Modal titulo={`Anular el plan de ${nombreMes(anular.mes)}`} icono="fa-ban" onCerrar={() => setAnular(null)}
        pie={<><button type="button" className="btn-gris" onClick={() => setAnular(null)}>Cancelar</button><button type="button" className="btn-rojo" disabled={motivo.trim().length < 5} onClick={() => void confirmarAnular()}>Anular</button></>}>
        <label className="block text-sm"><span className="etiqueta">Motivo (obligatorio)</span><textarea className="campo-texto" rows={3} value={motivo} onChange={e => setMotivo(e.target.value)} /></label>
        <p className="text-xs text-slate-500 mt-2">El plan no se borra: queda anulado con el motivo y puede armar uno nuevo para ese mes.</p>
      </Modal>}
    </div>
  )
}
