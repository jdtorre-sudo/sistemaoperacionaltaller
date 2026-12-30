/* eslint-disable @typescript-eslint/no-explicit-any */
// Registro de componentes — cambios y pronóstico (aceite, caja y corona, embrague, frenos, llantas,
// radiador, inyección y baterías) con los km diarios de Hunter. Misma lógica que el kardex.
import { createContext, useContext, useEffect, useState } from 'react'
import * as XLSX from 'xlsx'
import { supabase, ok, mensajeError } from '../../lib/supabase'
import { useSesion } from '../../lib/sesion'
import { addDays, vk, detOpts, diffDays, estPrevTono, kmDelDia, kmDesde, norm, parseHunter, pNumX, prevData, promDia, recIdx, SIS, SISN, sisFromName, today, vehInfo, weekStart, type Foto } from '../../lib/motor'
import { fD, fM, fN } from '../../lib/inventario'
import { repCompExcel, repCompPDF } from '../../lib/reportesKardex'
import { Aviso, Campo, Modal, Pildora, useMensaje, useToast, type TonoInsignia } from '../../components/ui'
import { ChipsFiltro, TablaKardex, Tarjeta, type Col } from '../../components/TablaKardex'
import { HojaExcel, type FilaHoja } from '../../components/HojaExcel'
import { ModalPeriodo } from '../../components/KardexComunes'
import { useInventario } from '../Inventarios'

type R = any
const tono = (e: string) => estPrevTono(e) as TonoInsignia
// 113: unidades paradas (parada abierta en Flota y parados, o estado «parado» del sistema de flota) se ven en rojo: no tienen recorrido
interface Parada { desde: string | null; dias: number | null; motivo: string | null }
const CtxParados = createContext<Map<string, Parada>>(new Map())
const useParada = () => useContext(CtxParados)
export const paradaDe = (m: Map<string, Parada>, r: R): Parada | null => m.get(vk(r.codigo || r.key)) || m.get(r.key) || (/^parado$/i.test(String(r.estadoVeh ?? r.estado ?? '')) ? { desde: null, dias: null, motivo: 'Parado en el sistema de flota' } : null)
const CLASE_FILA_PARADA = '!bg-red-50 text-red-800 border-l-4 border-l-red-500'
function VehLbl({ r }: { r: R }) {
  const p = paradaDe(useParada(), r)
  return <><b>{r.codigo || r.key}</b>{r.placa && <span className="text-slate-400"> {r.placa}</span>}
    {p && <span className="ml-1 inline-block text-[10px] font-extrabold text-white bg-industrial-red rounded px-1" title={p.motivo || ''} data-parado>
      PARADO{p.dias != null ? ` ${p.dias} d` : ''}</span>}</>
}
const vehLbl = (r: R) => <VehLbl r={r} />
const valPill = (e: R) => e.prem ? <Pildora tipo="mal">⚠ PREMATURO</Pildora> : e.kmErr ? <Pildora tipo="alerta">Km menor</Pildora> : e.falla ? <Pildora tipo="mal">Falla</Pildora> : e.dDias == null ? <Pildora tipo="neutro">Primer registro</Pildora> : <Pildora tipo="ok">OK</Pildora>

export default function Componentes() {
  const { foto } = useInventario()
  const { perfil } = useSesion()
  const [vista, setVista] = useState(() => { try { return sessionStorage.getItem('comp_vista') || 'mat' } catch { return 'mat' } })
  const [sis, setSis] = useState('aceite')
  const [ficha, setFicha] = useState<string | null>(null)
  const [reporte, setReporte] = useState(false)
  const [hunter, setHunter] = useState<'' | 'archivo' | 'pegar'>('')
  const [parados, setParados] = useState<Map<string, Parada>>(new Map())
  useEffect(() => {
    supabase.from('v_parados').select('codigo,fecha_parada,dias_parado,tipo_dano').eq('estado', 'parado').eq('anulado', false)
      .then(r => setParados(new Map(((r.data as any[]) || []).map(x => [vk(x.codigo), { desde: x.fecha_parada, dias: x.dias_parado == null ? null : Number(x.dias_parado), motivo: x.tipo_dano ? `Parado desde ${x.fecha_parada}: ${x.tipo_dano}` : `Parado desde ${x.fecha_parada}` }]))))
  }, [])
  if (!foto) return null
  const D = prevData(foto), R0 = recIdx(foto)
  const poner = (v: string) => { setVista(v); try { sessionStorage.setItem('comp_vista', v) } catch { /* */ } }
  const vistas: [string, string][] = [['mat', '📋 Matriz y pronóstico'], ['hist', '🗂️ Historial de cambios'], ['sug', `🔎 Por confirmar desde kardex (${D.sug.length})`], ['plan', '🗓️ Plan semanal'], ['flota', '🚛 Flota y km'], ['par', '⚙️ Parámetros']]
  return (
    <CtxParados.Provider value={parados}>
    <div className="space-y-4">
      <div className="flex flex-wrap items-center gap-2">
        <h3 className="font-extrabold text-industrial-navy">Registro de componentes — cambios y pronóstico</h3>
        <span className="flex-1" />
        <span className="text-xs text-slate-500">Km (Hunter + sistema de flota) hasta: <b>{R0.last ? fD(R0.last) : 'sin datos'}</b>{R0.last && diffDays(R0.last, today()) > 7 && <> <Pildora tipo="alerta">desactualizado</Pildora></>}</span>
        <button type="button" className="btn-gris" onClick={() => setReporte(true)}><i className="fa-solid fa-file-lines" />Reporte de componentes</button>
        <button type="button" className="btn-rojo" onClick={() => setHunter('archivo')}><i className="fa-solid fa-paperclip" />Adjuntar reporte de Hunter</button>
      </div>
      <ChipsFiltro opciones={vistas} valor={vista} onChange={poner} />
      {vista === 'mat' && <Matriz F={foto} D={D} sis={sis} setSis={setSis} onFicha={setFicha} />}
      {vista === 'hist' && <Historial F={foto} D={D} />}
      {vista === 'sug' && <Sugerencias F={foto} D={D} />}
      {vista === 'plan' && <Plan F={foto} D={D} />}
      {vista === 'flota' && <Flota F={foto} D={D} onHunter={setHunter} onFicha={setFicha} />}
      {vista === 'par' && <Parametros F={foto} />}
      {ficha && <FichaMovil F={foto} keyMovil={ficha} onCerrar={() => setFicha(null)} />}
      {reporte && <ModalPeriodo titulo="Reporte de componentes" conSistemas onCerrar={() => setReporte(false)} onGenerar={(p, f) => f === 'xlsx' ? repCompExcel(foto, p) : repCompPDF(foto, p, perfil?.nombre_completo)} />}
      {hunter && <CargarHunter modo={hunter} onCerrar={() => setHunter('')} />}
    </div>
    </CtxParados.Provider>
  )
}

// ---------------------------------------------------------------- Matriz y pronóstico
function Matriz({ F, D, sis, setSis, onFicha }: { F: Foto; D: R; sis: string; setSis: (s: string) => void; onFicha: (k: string) => void }) {
  const costos = useSesion().tiene('ver_costos')
  const [est, setEst] = useState(''); const [q, setQ] = useState('')
  const parados = useParada()
  const s = SIS.find(x => x.id === sis)!, sp = D.P.sis[s.id]
  const all: R[] = D.mat[s.id], cnt = (e: string) => e === 'PARADOS' ? all.filter(r => paradaDe(parados, r)).length : all.filter(r => r.estado === e).length
  const orden: Record<string, number> = { 'VENCIDO': 0, 'PRÓXIMO': 1, 'REINCIDENTE': 1, 'OK': 2, '1 DAÑO': 2, 'BAJO USO': 3, 'SIN DATO': 4, 'SIN REGISTRO': 5 }
  const filas = all.filter(r => (est === 'PARADOS' ? !!paradaDe(parados, r) : est ? r.estado === est : !(s.modo === 'falla' && r.estado === 'SIN REGISTRO') && r.estado !== 'BAJA' && r.estado !== 'VENDIDO') && (!q || norm(`${r.codigo} ${r.placa} ${r.key}`).includes(norm(q))))
    .sort((a, b) => (orden[a.estado] ?? 6) - (orden[b.estado] ?? 6) || (a.dias ?? 1e9) - (b.dias ?? 1e9) || String(a.codigo).localeCompare(String(b.codigo)))
  const evs = all.flatMap(r => r.evs); const prem = evs.filter((e: R) => e.prem).length
  const first = evs.length ? evs.reduce((a: string, e: R) => e.fecha < a ? e.fecha : a, today()) : today(); const meses = Math.max(1, diffDays(first, today()) / 30.4)
  const costo = evs.reduce((a: number, e: R) => a + e.costo, 0)
  const estCol: Col<R> = { k: 'estado', h: 'Estado', render: r => <Pildora tipo={tono(r.estado)}>{r.estado}</Pildora> }
  const base: Col<R>[] = [{ k: 'codigo', h: 'Móvil', render: vehLbl }, { k: 'tipo', h: 'Tipo' }]
  const tail: Col<R>[] = [{ k: 'n', h: '# cambios', num: true }, { k: 'avgK', h: 'Km prom. entre cambios', num: true, dec: 0 }, { k: 'avgD', h: 'Días prom. entre cambios', num: true, dec: 0 },
    { k: 'prem', h: 'Prematuros', num: true, render: r => r.prem ? <b className="text-industrial-red">⚠ {r.prem}</b> : '' }, { k: 'kmErr', h: 'Km inconsistente', num: true, render: r => r.kmErr ? <Pildora tipo="alerta">{r.kmErr}</Pildora> : '' }, ...(costos ? [{ k: 'costo', h: 'Costo (kardex)', dinero: true }] as Col<R>[] : [])]
  let cols: Col<R>[]
  if (s.modo === 'km') cols = [...base, { k: 'fechaUlt', h: 'Fecha último mtto', fecha: true }, { k: 'kmUlt', h: 'Km último mtto', num: true, dec: 0 }, { k: 'recorrido', h: 'Recorrido (km)', num: true, dec: 0 }, { k: 'kmProx', h: 'Km próx. mtto', num: true, dec: 0 }, { k: 'kmAct', h: 'Km actual', num: true, dec: 0, render: r => r.kmAct == null ? '' : <span title={r.kmActOdo ? `Odómetro real del ${fD(r.kmActFecha)}` : 'Estimado: km último + recorrido (Hunter)'}>{fN(r.kmAct, 0)}{!r.kmActOdo && <span className="text-slate-400 text-[10px]"> est.</span>}</span> },
    { k: 'faltan', h: 'Km faltantes', num: true, dec: 0, cls: r => r.faltan < 0 ? 'text-industrial-red font-bold' : '' }, { k: 'prom', h: 'Prom. km/día', num: true, dec: 1 }, { k: 'dias', h: 'Días restantes', num: true, render: r => r.bajo ? <span className="text-slate-400">Bajo uso</span> : fN(r.dias, 0) },
    { k: 'fechaProy', h: 'Fecha proyectada', fecha: true }, { k: 'metodo', h: 'Cálculo' }, estCol, ...tail]
  else if (s.modo === 'dias') cols = [...base, { k: 'fechaUlt', h: 'Fecha último cambio', fecha: true }, { k: 'detUlt', h: s.id === 'llantas' ? 'Motivo último' : 'Detalle último' }, { k: 'kmUlt', h: 'Km último', num: true, dec: 0 }, { k: 'recorrido', h: 'Recorrido desde el cambio', num: true, dec: 0 },
    { k: 'fechaProy', h: 'Fecha próx. cambio', fecha: true }, { k: 'dias', h: 'Días para cambio', num: true, dec: 0, cls: r => r.dias < 0 ? 'text-industrial-red' : '' }, estCol,
    { k: 'n', h: '# cambios', num: true }, { k: 'uds', h: 'Unidades', num: true }, { k: 'fallas', h: 'Fallas (no desgaste)', num: true, render: r => r.fallas ? <b className="text-industrial-red">{r.fallas}</b> : '' }, { k: 'avgD', h: 'Días prom. entre cambios', num: true, dec: 0 }, ...(costos ? [{ k: 'costo', h: 'Costo (kardex)', dinero: true }] as Col<R>[] : [])]
  else {
    const cnt2 = (r: R, t: string) => r.evs.filter((e: R) => norm(e.det) === t).length
    cols = [...base, { k: 'n', h: '# daños', num: true, render: r => r.n ? <b className={r.n >= 2 ? 'text-industrial-red' : ''}>{r.n}</b> : '' },
      ...(s.id === 'inyeccion' ? [{ k: 'b', h: 'Bomba', num: true, v: (r: R) => cnt2(r, 'BOMBA') || null }, { k: 'i', h: 'Inyectores', num: true, v: (r: R) => cnt2(r, 'INYECTORES') || null }, { k: 'bi', h: 'Bomba e inyectores', num: true, v: (r: R) => cnt2(r, 'BOMBA E INYECTORES') || null }] as Col<R>[] : []),
      { k: 'fechaUlt', h: 'Último daño', fecha: true }, { k: 'detUlt', h: 'Tipo último' }, { k: 'avgD', h: 'Días prom. entre daños', num: true, dec: 0 }, { k: 'avgK', h: 'Km prom. entre daños', num: true, dec: 0 },
      { k: 'recorrido', h: 'Km desde el último', num: true, dec: 0 }, { k: 'fechaProy', h: 'Próximo daño esperado', fecha: true }, estCol, ...(costos ? [{ k: 'costo', h: 'Costo (kardex)', dinero: true }] as Col<R>[] : [])]
  }
  const desc = s.modo === 'km' ? <>Intervalo: <b>{fN(sp.cab)} km</b> cabezal · <b>{fN(sp.pla)} km</b> plataforma. Km actual = el odómetro real (sistema de flota, acta u OT) si hay lectura de los últimos 3 días; si no, se estima con km último + recorrido desde la fecha del cambio (Hunter) y sale «est.». Días restantes = km faltantes ÷ promedio km/día de los últimos {D.P.ventana} días con datos. Móviles sin km de Hunter (ej. montacargas) se calculan por tiempo: {fN(sp.dias)} días.</>
    : s.modo === 'dias' ? (s.id === 'llantas' ? <>Por tiempo: la fecha del despacho de la llanta es la fecha del cambio; próximo cambio = fecha + <b>{fN(sp.cab)} días</b>. El motivo dice si fue desgaste o falla ({String(sp.falla || '').toLowerCase()}).</> : <>Por tiempo: cada batería despachada a un móvil se registra sola como cambio; próximo cambio = fecha + <b>{fN(sp.cab)} días</b>. Se marca prematuro si se cambia antes del {sp.pre}% de esa vida útil.</>)
      : s.id === 'radiador' ? <>Cada radiador (nuevo o reparado) despachado a un móvil se registra solo como cambio. Mide cuántas veces se cambia el radiador por móvil, cada cuántos días/km y cuándo se esperaría el siguiente si sigue el mismo patrón.</> : <>Mide la frecuencia de daños del sistema de inyección (bomba, inyectores o ambos) por móvil: cuántas veces, cada cuántos días/km y cuándo se esperaría el siguiente si sigue el mismo patrón.</>
  return (
    <div className="space-y-3">
      <ChipsFiltro opciones={SIS.map(x => [x.id, x.n] as [string, string])} valor={sis} onChange={v => { setSis(v); setEst('') }} />
      <p className="text-xs text-slate-500">{desc}{sp.kmInc && <> <b>Registro automático por km:</b> si la salida de {String(sp.kmInc).toLowerCase()} trae KILOMETRAJE MÓVIL, se registra sola como cambio con ese km.</>}{sp.auto && <> <b>Registro automático:</b> todo despacho de {String(sp.inc).toLowerCase()} a un móvil cuenta como cambio.</>}</p>
      <div className="grid grid-cols-2 lg:grid-cols-6 gap-2">
        {s.modo === 'falla' ? <>
          <Tarjeta k="Daños registrados" v={fN(evs.length, 0)} s={fN(evs.length / meses, 1) + ' por mes'} />
          <Tarjeta k="Móviles con daño" v={fN(all.filter(r => r.n).length, 0)} />
          <Tarjeta k="Reincidentes (2+)" v={fN(cnt('REINCIDENTE'), 0)} tono={cnt('REINCIDENTE') ? 'mal' : undefined} />
          {s.id === 'inyeccion' && <Tarjeta k="Bomba / Inyectores / Ambos" v={['BOMBA', 'INYECTORES', 'BOMBA E INYECTORES'].map(t => evs.filter((e: R) => norm(e.det) === t).length).join(' / ')} />}
          {costos && <Tarjeta k="Costo" v={fM(costo)} s={evs.length ? fM(costo / evs.length) + ' por daño' : ''} />}
        </> : <>
          <Tarjeta k="Flota activa" v={fN(all.filter(r => r.estadoVeh === 'Activo').length, 0)} s={`${fN(all.filter(r => r.n).length, 0)} con registro`} />
          <Tarjeta k="Vencidos" v={fN(cnt('VENCIDO'), 0)} tono={cnt('VENCIDO') ? 'mal' : 'ok'} />
          <Tarjeta k={`Próximos (${D.P.prox} días)`} v={fN(cnt('PRÓXIMO'), 0)} tono={cnt('PRÓXIMO') ? 'alerta' : undefined} />
          {s.modo === 'km' && <Tarjeta k="Bajo uso" v={fN(cnt('BAJO USO'), 0)} s={`pronóstico > ${D.P.tope} días`} />}
          <Tarjeta k="Sin registro" v={fN(cnt('SIN REGISTRO'), 0)} />
          <Tarjeta k="Parados" v={<span data-parados-total>{fN(cnt('PARADOS'), 0)}</span>} s="en rojo: sin recorrido" tono={cnt('PARADOS') ? 'mal' : undefined} />
          {+sp.pre > 0 && <Tarjeta k="Cambios prematuros" v={fN(prem, 0)} s={`antes del ${sp.pre}% del intervalo`} tono={prem ? 'mal' : undefined} />}
          {costos && <Tarjeta k="Costo registrado en kardex" v={fM(costo)} s={evs.length ? fM(costo / meses) + ' por mes' : ''} />}
        </>}
      </div>
      <div className="flex flex-wrap items-center gap-2">
        <ChipsFiltro opciones={[['', 'Todos'], ...(s.modo === 'falla' ? [['REINCIDENTE', 'Reincidentes'], ['1 DAÑO', '1 daño'], ['SIN REGISTRO', 'Sin daños']] : [['VENCIDO', 'Vencidos'], ['PRÓXIMO', 'Próximos'], ['OK', 'OK'], ...(s.modo === 'km' ? [['BAJO USO', 'Bajo uso']] : []), ['SIN REGISTRO', 'Sin registro'], ['VENTA', 'Venta'], ['INHABILITADO', 'Inhabilitados'], ['BAJA', 'Dados de baja'], ['VENDIDO', 'Vendidos']]) as [string, string][]]} valor={est} onChange={setEst} />
        <input className="campo-texto max-w-xs" placeholder="Buscar móvil o placa…" value={q} onChange={e => setQ(e.target.value)} />
        <button type="button" onClick={() => setEst(est === 'PARADOS' ? '' : 'PARADOS')} data-filtro-parados
          className={'px-3 py-1.5 rounded-xl text-xs font-bold border ' + (est === 'PARADOS' ? 'bg-industrial-red text-white border-industrial-red' : 'bg-red-50 text-industrial-red border-red-200')}>
          <i className="fa-solid fa-circle-stop mr-1" />Parados ({cnt('PARADOS')})</button>
        <span className="text-xs text-slate-400 ml-auto">Clic en un móvil para ver su historial · <span className="text-industrial-red font-bold">en rojo: parados, sin recorrido</span></span>
      </div>
      <TablaKardex cols={cols} filas={filas} onClic={r => onFicha(r.key)} claseFila={r => paradaDe(parados, r) ? CLASE_FILA_PARADA : ''} />
    </div>
  )
}

// ---------------------------------------------------------------- Ficha del móvil (todos los componentes)
function FichaMovil({ F, keyMovil, onCerrar }: { F: Foto; keyMovil: string; onCerrar: () => void }) {
  const { perfil } = useSesion()
  const [editar, setEditar] = useState<R | null>(null)
  const D = prevData(F), v = vehInfo(keyMovil, D.F)
  const filas = SIS.map(s => ({ s, r: (D.mat[s.id] || []).find((x: R) => x.key === keyMovil) }))
  const evs = D.allEv.filter((e: R) => e.key === keyMovil).sort((a: R, b: R) => b.fecha.localeCompare(a.fecha))
  const prom = promDia(F, keyMovil)
  const prox = (s: R, r: R) => !r || !r.n ? '—' : s.modo === 'km' ? (r.bajo ? 'Bajo uso' : r.fechaProy ? <>{fD(r.fechaProy)}{r.faltan != null && <span className="text-slate-400"> ({fN(r.faltan, 0)} km)</span>}</> : '—') : r.fechaProy ? fD(r.fechaProy) : '—'
  const p = { desde: '2000-01-01', hasta: '2100-12-31', label: 'Historial completo', movil: keyMovil }
  return (
    <Modal titulo={`Registro de componentes — ${v.codigo || keyMovil} ${v.placa || ''}`} icono="fa-truck-front" onCerrar={onCerrar} ancho="max-w-6xl"
      pie={<><button type="button" className="btn-gris" onClick={() => setEditar({ movil: v.codigo + (v.placa ? '-' + v.placa : ''), sis: 'aceite', fecha: today(), origen: 'Manual' })}><i className="fa-solid fa-plus" />Registrar cambio a mano</button>
        <span className="flex-1" /><button type="button" className="btn-gris" onClick={() => repCompExcel(F, p)}><i className="fa-solid fa-file-excel" />Excel</button>
        <button type="button" className="btn-gris" onClick={() => repCompPDF(F, p, perfil?.nombre_completo)}><i className="fa-solid fa-print" />PDF</button></>}>
      <div className="flex flex-wrap gap-2 items-center"><Pildora tipo="neutro">{v.tipo}</Pildora><Pildora tipo={v.estado === 'Activo' ? 'ok' : 'neutro'}>{v.estado || 'Activo'}</Pildora><span className="text-slate-500">Prom. {fN(prom, 1)} km/día</span></div>
      <div className="overflow-x-auto border border-slate-200 rounded-xl"><table className="w-full text-xs">
        <thead className="bg-slate-50 text-[10px] uppercase text-slate-500"><tr><th className="p-2 text-left">Componente</th><th className="p-2 text-right">Cambios</th><th className="p-2 text-left">Último cambio</th><th className="p-2 text-right">Km último</th><th className="p-2 text-left">Detalle</th><th className="p-2 text-right">Días prom.</th><th className="p-2 text-right">Km prom.</th><th className="p-2 text-left">Próximo cambio</th><th className="p-2 text-left">Estado</th><th className="p-2 text-right">Costo</th></tr></thead>
        <tbody className="divide-y divide-slate-100">{filas.map(({ s, r }) => (
          <tr key={s.id}><td className="p-2 font-bold">{s.n}</td><td className="p-2 text-right">{fN(r?.n || 0, 0)}</td><td className="p-2">{r?.fechaUlt ? fD(r.fechaUlt) : '—'}</td><td className="p-2 text-right">{fN(r?.kmUlt, 0)}</td><td className="p-2 text-slate-500">{r?.detUlt}</td><td className="p-2 text-right">{fN(r?.avgD, 0)}</td><td className="p-2 text-right">{fN(r?.avgK, 0)}</td><td className="p-2">{prox(s, r)}</td><td className="p-2">{r && <Pildora tipo={tono(r.estado)}>{r.estado}</Pildora>}</td><td className="p-2 text-right">{fM(r?.costo || 0)}</td></tr>
        ))}</tbody></table></div>
      <h4 className="font-bold text-industrial-navy">Historial de cambios ({evs.length})</h4>
      <div className="overflow-auto max-h-[40vh] border border-slate-200 rounded-xl custom-scrollbar"><table className="w-full text-xs">
        <thead className="bg-slate-50 text-[10px] uppercase text-slate-500 sticky top-0"><tr><th className="p-2 text-left">Fecha</th><th className="p-2 text-left">Componente</th><th className="p-2 text-left">Detalle</th><th className="p-2 text-right">Km</th><th className="p-2 text-right">Días desde anterior</th><th className="p-2 text-right">Km desde anterior</th><th className="p-2 text-left">Validación</th><th className="p-2 text-left">Despachado</th><th className="p-2 text-left">OT</th><th className="p-2 text-right">Costo</th></tr></thead>
        <tbody className="divide-y divide-slate-100">{evs.map((e: R) => (
          <tr key={e.id} className={e.stored ? 'cursor-pointer hover:bg-blue-50/50' : ''} onClick={() => e.stored && setEditar(e.rec)}>
            <td className="p-2 whitespace-nowrap">{fD(e.fecha)}</td><td className="p-2 font-bold">{SISN(e.sis)}</td><td className="p-2">{e.det}</td>
            <td className="p-2 text-right">{e.km ? fN(e.km, 0) : e.kmEst ? <span className="text-slate-400" title={e.kmFlota ? 'Lectura del sistema de flota de ese día' : 'Estimado: km del cambio anterior + recorrido'}>{fN(e.kmEst, 0)} {e.kmFlota ? '(flota)' : 'est.'}</span> : ''}</td><td className="p-2 text-right">{fN(e.dDias, 0)}</td><td className="p-2 text-right">{fN(e.dKm, 0)}</td>
            <td className="p-2">{valPill(e)}</td><td className="p-2">{e.items.map((i: R) => fN(i.q) + ' × ' + i.art).join(' | ')}</td><td className="p-2">{e.ots.join(', ')}</td><td className="p-2 text-right">{fM(e.costo)}</td></tr>
        ))}{!evs.length && <tr><td colSpan={10} className="p-4 text-center text-slate-400">Sin cambios registrados</td></tr>}</tbody></table></div>
      {editar && <EditarCambio F={F} rec={editar} onCerrar={() => setEditar(null)} />}
    </Modal>
  )
}

/** Cambio registrado a mano (o confirmado): editar o anular. */
function EditarCambio({ F, rec, onCerrar }: { F: Foto; rec: R; onCerrar: () => void }) {
  const { recargarFoto } = useInventario()
  const toast = useToast(); const msg = useMensaje()
  const [v, setV] = useState<R>({ movil: rec.movil || '', sis: rec.sis || 'aceite', fecha: rec.fecha || today(), km: rec.km ?? '', det: rec.det || '', nota: rec.nota || '' })
  const set = (k: string) => (e: React.ChangeEvent<HTMLInputElement | HTMLSelectElement>) => setV({ ...v, [k]: e.target.value })
  const sugKm = v.movil.trim() && v.fecha ? kmDelDia(F, v.movil, v.fecha) : null
  async function guardar() {
    try {
      if (!v.movil.trim()) throw new Error('Falta el móvil.')
      const km = String(v.km).trim() ? pNumX(v.km) : null; if (String(v.km).trim() && km == null) throw new Error('Km no válido.')
      const d = { movil: v.movil.trim().toUpperCase(), sistema: v.sis, fecha: v.fecha, km, detalle: v.det || null, nota: v.nota || null }
      if (rec.id) ok(await supabase.from('cambios_componentes').update(d).eq('id', rec.id))
      else ok(await supabase.from('cambios_componentes').insert({ ...d, origen: rec.origen || 'Manual', movimientos: rec.movIds || [] }))
      toast('Cambio guardado'); await recargarFoto(['cambios']); onCerrar()
    } catch (e) { msg.mal((e as Error).message) }
  }
  async function anular() {
    const m = window.prompt('Motivo de la anulación:'); if (!m || m.trim().length < 3) return
    try { ok(await supabase.from('cambios_componentes').update({ anulado: true, anulado_motivo: m.trim() }).eq('id', rec.id)); await recargarFoto(['cambios']); onCerrar() } catch (e) { msg.mal((e as Error).message) }
  }
  return (
    <Modal titulo={`Cambio — ${SISN(v.sis)} · ${v.movil}`} icono="fa-gears" onCerrar={onCerrar}
      pie={<>{rec.id && <button type="button" className="btn-peligro" onClick={() => void anular()}>Anular</button>}<span className="flex-1" /><button type="button" className="btn-rojo" onClick={() => void guardar()}>Guardar</button></>}>
      <div className="grid grid-cols-2 gap-3">
        <Campo etiqueta="Móvil"><input className="campo-texto" value={v.movil} onChange={set('movil')} /></Campo>
        <Campo etiqueta="Sistema"><select className="campo-texto" value={v.sis} onChange={set('sis')}>{SIS.map(s => <option key={s.id} value={s.id}>{s.n}</option>)}</select></Campo>
        <Campo etiqueta="Fecha del cambio"><input type="date" className="campo-texto" value={v.fecha} onChange={set('fecha')} /></Campo>
        <Campo etiqueta="Km del cambio"><input className="campo-texto" inputMode="decimal" aria-label="Km del cambio" value={v.km} onChange={set('km')} />
          {sugKm != null && String(sugKm) !== String(v.km).trim() && <p className="text-[11px] text-slate-500 mt-1" data-km-flota>Sistema de flota ese día: <b>{fN(sugKm, 0)} km</b> <button type="button" className="text-industrial-blue font-bold hover:underline" onClick={() => setV({ ...v, km: String(sugKm) })}>Usar</button>{!String(v.km).trim() && <span className="block text-slate-400">Si lo deja vacío, se usa este km solo.</span>}</p>}</Campo>
        <Campo etiqueta="Detalle"><input className="campo-texto" list="dlDetE" value={v.det} onChange={set('det')} /><datalist id="dlDetE">{detOpts(F, v.sis).map(d => <option key={d} value={d} />)}</datalist></Campo>
        <Campo etiqueta="Nota"><input className="campo-texto" value={v.nota} onChange={set('nota')} /></Campo>
      </div>
      <p className="text-[11px] text-slate-400">Origen: {rec.origen || 'Manual'}{rec.by ? ' · ' + rec.by : ''}</p>
      {msg.vista}
    </Modal>
  )
}

// ---------------------------------------------------------------- Historial
function Historial({ F, D }: { F: Foto; D: R }) {
  const { recargarFoto } = useInventario()
  const costos = useSesion().tiene('ver_costos')
  const [sis, setSis] = useState(''); const [est, setEst] = useState(''); const [q, setQ] = useState('')
  const [editar, setEditar] = useState<R | null>(null)
  const filas = D.allEv.filter((e: R) => (!sis || e.sis === sis) && (!est || (est === 'PREM' && e.prem) || (est === 'KM' && e.kmErr) || (est === 'FAL' && e.falla) || (est === 'MAN' && e.stored) || (est === 'KAR' && !e.stored))
    && (!q || norm([e.movil, e.det, e.nota, e.ots.join(' '), e.items.map((i: R) => i.art).join(' ')].join(' ')).includes(norm(q)))).map((e: R) => ({ ...e, sisN: SISN(e.sis) })).sort((a: R, b: R) => b.fecha.localeCompare(a.fecha))
  const cols: Col<R>[] = [
    { k: 'fecha', h: 'Fecha del cambio', fecha: true }, { k: 'movil', h: 'Móvil', render: r => <b>{r.movil}</b> }, { k: 'sisN', h: 'Sistema' }, { k: 'det', h: 'Detalle / motivo' },
    { k: 'km', h: 'Km del cambio', num: true, render: r => r.km ? fN(r.km, 0) : r.kmEst ? <span className="text-slate-400" title={r.kmFlota ? 'Lectura del sistema de flota de ese día' : 'Estimado: km del cambio anterior + recorrido'}>{fN(r.kmEst, 0)} {r.kmFlota ? '(flota)' : '(est.)'}</span> : '' },
    { k: 'dDias', h: 'Días desde el anterior', num: true, dec: 0 }, { k: 'dKm', h: 'Km desde el anterior', num: true, dec: 0 },
    { k: 'pct', h: '% del intervalo', num: true, render: r => r.pct != null ? <span className={r.prem ? 'text-industrial-red' : ''}>{fN(r.pct, 0)}%</span> : '' },
    { k: 'val', h: 'Validación', v: r => r.prem ? 'PREMATURO' : r.kmErr ? 'KM MENOR' : r.falla ? 'FALLA' : r.dDias == null ? 'PRIMER REGISTRO' : 'OK', render: valPill },
    { k: 'items', h: 'Despachado en kardex', v: r => r.items.map((i: R) => fN(i.q) + ' × ' + i.art).join(' | '), cls: 'min-w-[200px]' }, { k: 'ots', h: 'OT', v: r => r.ots.join(', ') },
    ...(costos ? [{ k: 'costo', h: 'Costo', dinero: true }] as Col<R>[] : []), { k: 'origen', h: 'Origen', render: r => <Pildora tipo={r.stored ? 'info' : 'neutro'}>{r.origen}</Pildora> }, { k: 'nota', h: 'Nota' }
  ]
  const movilesFlota = [...F.flota.values()].map(v => v.nombre || v.codigo)
  return (
    <div className="space-y-3">
      <ChipsFiltro opciones={[['', 'Todos'], ...SIS.map(s => [s.id, s.n] as [string, string])]} valor={sis} onChange={setSis} />
      <p className="text-xs text-slate-500">Un solo historial para todos los sistemas. Los cambios llegan solos desde el kardex cuando se llena la columna del sistema (<b>Cambio de aceite, Kit de embrague, Cambio de frenos, Motivo cambio llanta, Trabajo de inyección</b>) —también desde los despachos de la OT—. Lo que no venga del kardex (talleres externos, históricos) se escribe abajo como en Excel; también puede pegar filas copiadas de su archivo (Móvil, Sistema, Fecha, KM, Nota).</p>
      <datalist id="dlFleet">{movilesFlota.map(x => <option key={x} value={x} />)}</datalist>
      <HojaExcel id="prev" cols={[{ k: 'movil', h: 'Móvil', w: 170, lista: 'dlFleet' }, { k: 'sis', h: 'Sistema', t: 'select', opciones: SIS.map(s => s.n) }, { k: 'fecha', h: 'Fecha del cambio', t: 'date', w: 128 },
        { k: 'km', h: 'KM del cambio', t: 'num', w: 95 }, { k: 'nota', h: 'Nota', w: 220 }, { k: 'det', h: 'Detalle / motivo', w: 160 }]}
        blank={u => ({ fecha: u?.fecha || today(), sis: u?.sis || 'Aceite motor' })} vacia={(r: FilaHoja) => !(r.movil || r.km || r.nota || r.det)}
        guardar={async r => {
          if (!r.movil) throw new Error('Falta móvil'); const s = sisFromName(r.sis); if (!s) throw new Error('Sistema no válido'); if (!r.fecha) throw new Error('Falta fecha')
          let km: number | null = null; if (r.km && String(r.km).trim()) { km = pNumX(r.km); if (km == null) throw new Error('Km no válido') }
          const d = { movil: String(r.movil).trim().toUpperCase(), sistema: s, fecha: r.fecha, km, nota: r.nota?.trim() || null, detalle: r.det?.trim() || null }
          if (r._id) { ok(await supabase.from('cambios_componentes').update(d).eq('id', r._id)); return r._id }
          const x = ok(await supabase.from('cambios_componentes').insert({ ...d, origen: 'Manual' }).select('id').single()) as { id: string }; return x.id
        }} onGuardado={() => void recargarFoto(['cambios'])} />
      <div className="flex flex-wrap items-center gap-2">
        <ChipsFiltro opciones={[['', 'Todos'], ['PREM', 'Prematuros'], ['KM', 'Km inconsistente'], ['FAL', 'Fallas'], ['MAN', 'Registrados a mano'], ['KAR', 'Desde kardex']]} valor={est} onChange={setEst} />
        <input className="campo-texto max-w-xs" placeholder="Buscar móvil, detalle, artículo…" value={q} onChange={e => setQ(e.target.value)} />
        <span className="text-xs text-slate-500 ml-auto">{fN(filas.length, 0)} cambios</span>
      </div>
      <TablaKardex cols={cols} filas={filas} onClic={r => { if (r.stored) setEditar(r.rec) }} />
      {editar && <EditarCambio F={F} rec={editar} onCerrar={() => setEditar(null)} />}
    </div>
  )
}

// ---------------------------------------------------------------- Por confirmar
function Sugerencias({ F, D }: { F: Foto; D: R }) {
  const { recargarFoto } = useInventario()
  const toast = useToast()
  const [sis, setSis] = useState(''); const [q, setQ] = useState('')
  const [conf, setConf] = useState<R | null>(null)
  const filas = D.sug.filter((g: R) => (!sis || g.sis === sis) && (!q || norm([g.movil, g.items.map((i: R) => i.art).join(' '), g.ots.join(' ')].join(' ')).includes(norm(q)))).map((g: R) => ({ ...g, sisN: SISN(g.sis) }))
  async function descartar(g: R) {
    try { ok(await supabase.from('cambios_componentes').insert({ movil: g.movil, sistema: g.sis, fecha: g.fecha, estado: 'DESCARTADO', movimientos: g.movIds, nota: 'Descartado (no es cambio)', origen: 'Kardex (descartado)' })); toast('Descartado', 'No era cambio'); await recargarFoto(['cambios']) }
    catch (e) { toast('No se pudo', mensajeError(e), 'alerta') }
  }
  const cols: Col<R>[] = [
    { k: 'fecha', h: 'Fecha despacho', fecha: true }, { k: 'movil', h: 'Móvil', render: r => <b>{r.movil}</b> }, { k: 'sisN', h: 'Sistema sugerido' },
    { k: 'items', h: 'Artículos despachados', v: r => r.items.map((i: R) => fN(i.q) + ' × ' + i.art).join(' | '), cls: 'min-w-[220px]' }, { k: 'ots', h: 'OT', v: r => r.ots.join(', ') }, { k: 'km', h: 'Km', num: true, dec: 0 },
    { k: 'prevFecha', h: 'Último cambio registrado', fecha: true }, { k: 'dDias', h: 'Días desde ese cambio', num: true, dec: 0 }, { k: 'rec', h: 'Km recorridos desde ese cambio', num: true, dec: 0 },
    { k: 'pct', h: '% del intervalo', num: true, render: r => r.pct != null ? <b className={r.pct < 60 ? 'text-industrial-red' : r.pct >= 85 ? 'text-emerald-600' : ''}>{fN(r.pct, 0)}%</b> : '' },
    { k: 'acc', h: '', render: r => <span className="flex gap-1"><button type="button" className="btn-verde !py-1" onClick={e => { e.stopPropagation(); setConf(r) }}>✓ Es cambio</button><button type="button" className="btn-gris !py-1" onClick={e => { e.stopPropagation(); void descartar(r) }}>✕ No (relleno)</button></span> }
  ]
  return (
    <div className="space-y-3">
      <div className="flex flex-wrap items-center gap-2"><ChipsFiltro opciones={[['', 'Todos'], ...SIS.map(s => [s.id, s.n] as [string, string])]} valor={sis} onChange={setSis} /><input className="campo-texto max-w-xs" placeholder="Buscar móvil, artículo, OT…" value={q} onChange={e => setQ(e.target.value)} /></div>
      <p className="text-xs text-slate-500">Despachos de repuestos de estos sistemas que <b>no</b> tienen marcada la columna de cambio. La columna <b>% del intervalo</b> muestra cuánto había recorrido desde el último cambio (cerca de 100% = probablemente sí es cambio; muy bajo = relleno o reproceso). Confirme ✓ o descarte ✕. Los despachos que caen a ±3 días de un cambio ya registrado se vinculan solos.</p>
      <TablaKardex cols={cols} filas={filas} vacio="No hay despachos por confirmar." />
      {conf && <EditarCambio F={F} rec={{ movil: conf.movil, sis: conf.sis, fecha: conf.fecha, km: conf.km ?? (conf.prevKm && conf.rec != null ? '' : ''), origen: 'Kardex (confirmado)', movIds: conf.movIds }} onCerrar={() => setConf(null)} />}
    </div>
  )
}

// ---------------------------------------------------------------- Plan semanal
function Plan({ F, D }: { F: Foto; D: R }) {
  const { recargarFoto } = useInventario()
  const { perfil } = useSesion()
  const toast = useToast()
  const [wk, setWk] = useState(weekStart(today())); const we = addDays(wk, 6)
  const plan = F.planes.find(p => p.semana === wk)
  const semanas: string[] = []; for (let i = -8; i <= 2; i++) semanas.push(addDays(weekStart(today()), i * 7)); semanas.sort().reverse()
  const hecho = (key: string, sis: string) => D.allEv.find((e: R) => e.key === key && e.sis === sis && e.fecha >= wk && e.fecha <= we)
  let filas: R[]
  if (plan) filas = (plan.items || []).map((x: R) => ({ ...x, id: x.key + '|' + x.sis, sisN: SISN(x.sis), hecho: hecho(x.key, x.sis)?.fecha || null }))
  else { filas = []; for (const s of SIS) { if (s.modo === 'falla') continue; for (const r of D.mat[s.id]) { if (r.estadoVeh !== 'Activo' || (!r.fechaProy && r.estado !== 'VENCIDO')) continue; if (r.estado === 'VENCIDO' || (r.fechaProy && r.fechaProy <= we)) filas.push({ id: r.key + '|' + s.id, key: r.key, codigo: r.codigo, placa: r.placa, sis: s.id, sisN: s.n, fechaProy: r.fechaProy, faltan: r.faltan, estado: r.estado, hecho: hecho(r.key, s.id)?.fecha || null }) } } }
  const meta = filas.length, av = filas.filter(r => r.hecho).length
  async function guardar() {
    const items = filas.map(r => ({ key: r.key, codigo: r.codigo, placa: r.placa, sis: r.sis, fechaProy: r.fechaProy || null, faltan: r.faltan ?? null, estado: r.estado }))
    try { ok(await supabase.from('planes_preventivos').insert({ semana: wk, items, por: perfil?.nombre_completo })); toast('Plan guardado', `${items.length} móviles`); await recargarFoto(['planes']) } catch (e) { toast('No se pudo', mensajeError(e), 'alerta') }
  }
  async function rehacer() {
    if (!plan || !window.confirm('¿Rehacer el plan de esta semana? Se anula el plan guardado y se vuelve a calcular con el pronóstico actual.')) return
    try { ok(await supabase.from('planes_preventivos').update({ anulado: true, anulado_motivo: 'Rehecho' }).eq('id', plan.id)); await recargarFoto(['planes']) } catch (e) { toast('No se pudo', mensajeError(e), 'alerta') }
  }
  const cols: Col<R>[] = [{ k: 'codigo', h: 'Móvil', render: vehLbl }, { k: 'sisN', h: 'Sistema' }, { k: 'estado', h: 'Estado al planificar', render: r => <Pildora tipo={tono(r.estado)}>{r.estado}</Pildora> },
    { k: 'fechaProy', h: 'Fecha proyectada', fecha: true }, { k: 'faltan', h: 'Km faltantes', num: true, dec: 0, cls: r => r.faltan < 0 ? 'text-industrial-red' : '' }, { k: 'hecho', h: 'Fecha de cambio', fecha: true },
    { k: 'ok', h: 'Cumplido', v: r => r.hecho ? 'SÍ' : '', render: r => r.hecho ? <Pildora tipo="ok">✓ Cumplido</Pildora> : <Pildora tipo="neutro">Pendiente</Pildora> }]
  return (
    <div className="space-y-3">
      <div className="flex flex-wrap items-center gap-2">
        <select className="campo-texto w-auto" value={wk} onChange={e => setWk(e.target.value)}>{semanas.map(w => <option key={w} value={w}>Semana del {fD(w)} al {fD(addDays(w, 6))}</option>)}</select>
        {plan ? <><Pildora tipo="info">Plan guardado {fD(String(plan.creado_en).slice(0, 10))} · {plan.por || ''}</Pildora><button type="button" className="btn-gris" onClick={() => void rehacer()}>Rehacer plan</button></>
          : <><Pildora tipo="alerta">Vista previa (sin guardar)</Pildora><button type="button" className="btn-rojo" onClick={() => void guardar()}><i className="fa-solid fa-floppy-disk" />Guardar plan de esta semana</button></>}
      </div>
      <p className="text-xs text-slate-500">La meta son los móviles activos vencidos o que se proyectan dentro de la semana. Guarde el plan el lunes; el avance se marca solo cuando se registra el cambio (desde el kardex, la OT o a mano) dentro de la semana.</p>
      <div className="grid grid-cols-2 lg:grid-cols-6 gap-2">
        <Tarjeta k="Meta" v={meta} /><Tarjeta k="Avance" v={av} tono="ok" /><Tarjeta k="% cumplimiento" v={meta ? fN(av / meta * 100, 0) + '%' : '—'} tono={meta && av / meta < 0.8 ? 'alerta' : 'ok'} />
        {SIS.filter(s => s.modo !== 'falla').map(s => { const t = filas.filter(r => r.sis === s.id); return t.length ? <Tarjeta key={s.id} k={s.n} v={`${t.filter(r => r.hecho).length} / ${t.length}`} /> : null })}
      </div>
      <TablaKardex cols={cols} filas={filas} />
    </div>
  )
}

// ---------------------------------------------------------------- 125: conexión automática con Hunter
function EstadoHunter() {
  const toast = useToast()
  const [h, setH] = useState<any>(null)
  const [pidiendo, setPidiendo] = useState(false)
  const [nRastreo, setNRastreo] = useState(0)
  const cargar = () => {
    supabase.from('hunter_nube').select('*').eq('id', 1).maybeSingle().then(({ data }) => setH(data ?? false))
    supabase.from('v_rastreo').select('vehiculo_id', { count: 'exact', head: true }).in('rastreo', ['no_en_hunter', 'sin_reporte']).then(({ count }) => setNRastreo(count || 0))
  }
  useEffect(() => { cargar() }, [])
  if (h === null) return null
  const fh = (t: string | null) => t ? new Date(t).toLocaleString('es-EC', { dateStyle: 'short', timeStyle: 'short' }) : '—'
  const no: string[] = Array.isArray(h?.no_reconocidas) ? h.no_reconocidas : []
  const conError = h?.ultimo_error && (!h.ultimo_ok || h.ultimo_error_en > h.ultimo_ok)
  async function pedir() {
    setPidiendo(true)
    const { error } = await supabase.rpc('hunter_pedir')
    setPidiendo(false)
    if (error) { toast('No se pudo pedir', mensajeError(error), 'alerta'); return }
    toast('Pedido a Hunter', 'La próxima vuelta de la tarea automática (máximo 5 minutos) trae el km. Vuelva a abrir esta pestaña luego.')
  }
  return (
    <div className="rounded border border-slate-200 bg-slate-50 p-2 text-xs space-y-1" data-hunter-estado>
      <div className="flex flex-wrap items-center gap-2">
        <b><i className="fa-solid fa-satellite-dish mr-1" />Km de Hunter automático:</b>
        {!h || !h.ultimo_intento ? <Pildora tipo="neutro">todavía sin lecturas (falta el usuario de Hunter en Cloudflare)</Pildora>
          : conError ? <Pildora tipo="alerta">error</Pildora> : <Pildora tipo="ok">funcionando</Pildora>}
        {h?.ultimo_ok && <span>Última lectura: <b>{fh(h.ultimo_ok)}</b> · {fN(h.reconocidas ?? 0, 0)} de {fN(h.total ?? 0, 0)} carros reconocidos</span>}
        <button type="button" className="btn-gris !py-0.5 !text-xs ml-auto" disabled={pidiendo} onClick={pedir} data-hunter-pedir><i className="fa-solid fa-rotate" />Actualizar ahora</button>
      </div>
      {nRastreo > 0 && <div className="text-red-700" data-hunter-rastreo><b>{nRastreo} carros para REVISAR RASTREO</b> (activos, sin chofer o parados que no están en Hunter o no reportan hace más de 24 h). Véalos en <b>Flota y parados → Unidades → Revisar rastreo</b>.</div>}
      {conError && <div className="text-red-700">Último error ({fh(h.ultimo_error_en)}): {h.ultimo_error}</div>}
      {no.length > 0 && <div className="text-amber-800" data-hunter-no>Carros de Hunter que no se reconocieron ({no.length}): {no.slice(0, 40).join(', ')}{no.length > 40 ? '…' : ''}. Para que cuenten, ponga ese nombre en <b>Maestros → Vehículos → Nombre en Hunter</b> del carro (si existe).</div>}
    </div>
  )
}

// ---------------------------------------------------------------- Flota y km de Hunter
function Flota({ F, D, onHunter, onFicha }: { F: Foto; D: R; onHunter: (m: 'archivo' | 'pegar') => void; onFicha: (k: string) => void }) {
  const [est, setEst] = useState(''); const [q, setQ] = useState('')
  const parados = useParada()
  const R0 = recIdx(F)
  const filas = [...F.flota.values()].map(v => ({ ...v, lect: (() => { const o = F.odo?.get(v.key); return o?.length ? o[o.length - 1] : null })(), prom: promDia(F, v.key), tot: kmDesde(F, v.key, '0000'), ult: (() => { const o = R0.per.get(v.key); return o ? o.f[o.f.length - 1] : null })() }))
    .filter(r => (!est || (est === 'Parado' ? !!paradaDe(parados, r) : r.estado === est)) && (!q || norm([r.codigo, r.placa, r.nombre].join(' ')).includes(norm(q))))
  const cols: Col<R>[] = [{ k: 'codigo', h: 'Código', render: r => <VehLbl r={{ ...r, placa: null }} /> }, { k: 'placa', h: 'Placa' }, { k: 'nombre', h: 'Nombre en Hunter' }, { k: 'tipo', h: 'Tipo' },
    { k: 'estado', h: 'Estado', render: r => <Pildora tipo={r.estado === 'Activo' ? 'ok' : 'neutro'}>{r.estado}</Pildora> }, { k: 'prom', h: `Prom. km/día (${D.P.ventana} d)`, num: true, dec: 1 },
    { k: 'lectura', h: 'Km actual (sistema de flota)', num: true, v: r => r.lect?.km ?? '', render: r => r.lect ? <>{fN(r.lect.km, 0)} <span className="text-slate-400 text-[10px]">{fD(r.lect.f)}</span></> : <span className="text-slate-300">—</span> },
    { k: 'ult', h: 'Último dato km', fecha: true }, { k: 'tot', h: `Km cargados desde ${R0.first ? fD(R0.first) : '—'}`, num: true, dec: 0 }]
  return (
    <div className="space-y-3">
      <div className="flex flex-wrap items-center gap-2">
        <button type="button" className="btn-rojo" onClick={() => onHunter('archivo')}><i className="fa-solid fa-paperclip" />Adjuntar reporte de Hunter</button>
        <button type="button" className="btn-gris" onClick={() => onHunter('pegar')}><i className="fa-solid fa-paste" />Pegar (sin internet)</button>
        <ChipsFiltro opciones={[['', 'Todos'], ['Activo', 'Activo'], ['Parado', 'Parado'], ['Venta', 'Venta'], ['Tramite', 'Trámite']]} valor={est} onChange={setEst} />
        <input className="campo-texto max-w-xs" placeholder="Buscar código o placa…" value={q} onChange={e => setQ(e.target.value)} />
      </div>
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-2">
        <Tarjeta k="Móviles en flota" v={fN(F.flota.size, 0)} s={`${fN([...F.flota.values()].filter(v => v.estado === 'Activo').length, 0)} activos`} />
        <Tarjeta k="Días con km cargados" v={fN(R0.nDays, 0)} s={R0.first ? fD(R0.first) + ' – ' + fD(R0.last) : ''} />
        <Tarjeta k="Último día con datos" v={R0.last ? fD(R0.last) : '—'} s={R0.last ? diffDays(R0.last, today()) + ' días atrás' : ''} tono={R0.last && diffDays(R0.last, today()) > 7 ? 'alerta' : undefined} />
      </div>
      <EstadoHunter />
      <p className="text-xs text-slate-500"><b>Los km se actualizan solos:</b> Hunter (125) manda el odómetro de cada carro cada hora, de 6:00 a 23:00, y con eso sale el recorrido de cada día; el sistema de flota (SID) manda el km de cada unidad cada 5 minutos, de 6:00 a 23:00, y también cuenta el km de actas y OT. Con eso sale el recorrido diario, el km actual y el km de cada cambio que llega del kardex sin km (dice «(flota)»). Si un día no se actualizó, revise en Flota → Sistema de flota que diga la última sincronización. El reporte de Hunter (Odómetro flota) sigue sirviendo para cargar días pasados o corregir: si un día tiene dato de Hunter, manda Hunter. Adjunte el archivo tal como lo descarga (.xlsx o .csv): se ordena solo por código/placa, ignora CHASIS, S/P y Consumo, y si un día ya existe lo actualiza. La flota es la de <b>Maestros → Vehículos</b>: ahí se cambia el tipo, el estado (Activo / Parado / Venta / Trámite) y el nombre en Hunter. Clic en un móvil para ver sus componentes.</p>
      <TablaKardex cols={cols} filas={filas} onClic={r => onFicha(r.key)} claseFila={r => paradaDe(parados, r) ? CLASE_FILA_PARADA : ''} />
    </div>
  )
}

function CargarHunter({ modo, onCerrar }: { modo: 'archivo' | 'pegar'; onCerrar: () => void }) {
  const { foto, recargarFoto } = useInventario()
  const toast = useToast(); const msg = useMensaje()
  const [p, setP] = useState<R | null>(null); const [nombre, setNombre] = useState(''); const [txt, setTxt] = useState(''); const [ocupado, setOcupado] = useState(false)
  if (!foto) return null
  async function archivo(f?: File) {
    if (!f) return; msg.limpiar(); setNombre(f.name)
    try {
      let aoa: unknown[][]
      if (/\.(csv|txt)$/i.test(f.name)) { const t = await f.text(); const l0 = t.split('\n')[0]; const sep = l0.includes('\t') ? '\t' : (l0.split(';').length > l0.split(',').length ? ';' : ','); aoa = t.replace(/\r/g, '').split('\n').map(l => l.split(sep)) }
      else {
        const wb = XLSX.read(await f.arrayBuffer(), { type: 'array', cellDates: true }); let mejor: R = null
        for (const n of wb.SheetNames) { const a = XLSX.utils.sheet_to_json(wb.Sheets[n], { header: 1, raw: true, defval: '' }) as unknown[][]; const r = parseHunter(foto!, a); if (!('err' in r) && (!mejor || r.days.length > mejor.days.length)) mejor = r }
        if (mejor) { setP(mejor); return }
        aoa = XLSX.utils.sheet_to_json(wb.Sheets[wb.SheetNames[0]], { header: 1, raw: true, defval: '' }) as unknown[][]
      }
      const r = parseHunter(foto!, aoa); if ('err' in r) { msg.mal(r.err as string); return } if (!r.days.length) { msg.mal('El archivo no tiene filas de días con datos.'); return } setP(r)
    } catch (e) { msg.mal('No se pudo leer el archivo: ' + (e as Error).message) }
  }
  function revisar() { const r = parseHunter(foto!, txt.replace(/\r/g, '').split('\n').filter(l => l.trim()).map(l => l.split('\t'))); if ('err' in r) { msg.mal(r.err as string); setP(null) } else { msg.limpiar(); setP(r) } }
  async function cargar() {
    if (!p?.days.length) return; setOcupado(true)
    try {
      const r = await supabase.rpc('cargar_recorrido', { p: { dias: p.days, nuevos: p.nuevos.map((n: R) => ({ codigo: n.sp.codigo, placa: n.sp.placa, nombre: n.h })) } })
      if (r.error) throw new Error(mensajeError(r.error))
      await recargarFoto(['recorrido', 'movs']); toast('Km de Hunter actualizados', `${p.days.length} días · el pronóstico ya está recalculado`); onCerrar()
    } catch (e) { msg.mal((e as Error).message) } finally { setOcupado(false) }
  }
  const R0 = recIdx(foto)
  return (
    <Modal titulo={modo === 'archivo' ? 'Actualizar km de Hunter' : 'Pegar km de Hunter'} icono="fa-route" onCerrar={onCerrar} ancho="max-w-2xl"
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button>{modo === 'pegar' && <button type="button" className="btn-gris" onClick={revisar}>Revisar</button>}<button type="button" className="btn-rojo" disabled={!p || ocupado} onClick={() => void cargar()}>Actualizar pronóstico</button></>}>
      {modo === 'archivo' ? <label className="btn-marino cursor-pointer w-fit"><i className="fa-solid fa-folder-open" />Elegir reporte de Hunter<input type="file" accept=".xlsx,.xls,.csv,.txt" className="hidden" onChange={e => void archivo(e.target.files?.[0])} /></label>
        : <><p className="text-slate-600">Abra el reporte de Hunter, seleccione todo (Ctrl+A), copie y pegue aquí.</p><textarea className="campo-texto font-mono text-xs" rows={10} value={txt} onChange={e => setTxt(e.target.value)} placeholder={'Año\tMes\tDia\tDC001--GBP1502\t…'} /></>}
      {nombre && <p>Archivo: <b>{nombre}</b></p>}
      {p && <div className="tarjeta p-3"><b>{p.days.length}</b> días ({p.days.length ? fD(p.days[0].f) + ' – ' + fD(p.days[p.days.length - 1].f) : ''}) · <b>{p.cols.size}</b> móviles{p.nuevos.length > 0 && <> · {p.nuevos.length} móviles nuevos que se agregarán a Maestros → Vehículos: {p.nuevos.map((n: R) => n.h).join(', ')}</>}</div>}
      <p className="text-xs text-slate-500">Los días que ya estaban cargados se actualizan con los valores del archivo; los nuevos se agregan. Último día cargado antes: {R0.last ? fD(R0.last) : 'ninguno'}.</p>
      {msg.vista}
    </Modal>
  )
}

// ---------------------------------------------------------------- Parámetros
function Parametros({ F }: { F: Foto }) {
  const { esMaestro } = useSesion()
  const { recargarFoto } = useInventario()
  const toast = useToast()
  const P = F.P
  const [g, setG] = useState({ ventana: String(P.ventana), tope: String(P.tope), prox: String(P.prox) })
  const [s, setS] = useState<R>(() => JSON.parse(JSON.stringify(P.sis)))
  const set = (id: string, k: string, v: unknown) => setS({ ...s, [id]: { ...s[id], [k]: v } })
  async function guardar() {
    try {
      ok(await supabase.from('parametros_preventivos').update({ ventana_dias: pNumX(g.ventana) || 60, tope_dias: pNumX(g.tope) || 365, proximo_dias: pNumX(g.prox) || 30 }).eq('id', true))
      for (const x of SIS) {
        const o = s[x.id]; if (!o?._id) continue
        ok(await supabase.from('sistemas_preventivos').update({ intervalo_cabezal: pNumX(o.cab) ?? 0, intervalo_plataforma: pNumX(o.pla) ?? 0, intervalo_montacarga: pNumX(o.mon) ?? 0,
          dias_sin_km: pNumX(o.dias) ?? 0, pct_prematuro: pNumX(o.pre) ?? 0, registro_automatico: !!o.auto, incluye: o.inc, excluye: o.exc, km_incluye: o.kmInc || null, km_excluye: o.kmExc || null, motivos_falla: o.falla || null }).eq('id', o._id))
      }
      toast('Parámetros guardados', 'El pronóstico ya está recalculado'); await recargarFoto(['sist'])
    } catch (e) { toast('No se pudo', mensajeError(e), 'alerta') }
  }
  const dis = !esMaestro
  const inp = (id: string, k: string, w = 'w-20') => <input disabled={dis} className={`${w} border border-slate-200 rounded-md px-1.5 py-1 text-right disabled:bg-slate-50`} value={s[id]?.[k] ?? ''} onChange={e => set(id, k, e.target.value)} />
  const area = (id: string, k: string, w = 'w-56') => <textarea disabled={dis} rows={2} className={`${w} border border-slate-200 rounded-md px-1.5 py-1 disabled:bg-slate-50`} value={s[id]?.[k] ?? ''} onChange={e => set(id, k, e.target.value)} />
  return (
    <div className="space-y-4">
      {dis && <Aviso tipo="info">Los parámetros los cambia el maestro (también están en Maestros → Intervalos preventivos).</Aviso>}
      <div className="tarjeta p-4 space-y-2">
        <h4 className="font-bold text-industrial-navy">Intervalos de mantenimiento</h4>
        <p className="text-xs text-slate-500">“Registrar solo al despachar”: cada despacho que contenga esas palabras se registra como cambio sin confirmar; si no, va a “Por confirmar”. Montacarga en 0 = se calcula por tiempo. “Días si no hay km” se usa para móviles sin datos de Hunter. % prematuro = se marca si el cambio se hizo antes de ese % del intervalo (0 = no medir).</p>
        <div className="overflow-x-auto"><table className="text-xs"><thead className="text-[10px] uppercase text-slate-500"><tr><th className="p-1.5 text-left">Sistema</th><th className="p-1.5">Cabezal (DC)</th><th className="p-1.5">Plataforma</th><th className="p-1.5">Montacarga</th><th className="p-1.5">Días si no hay km</th><th className="p-1.5">% prematuro</th><th className="p-1.5">Registrar solo al despachar</th><th className="p-1.5">Sugerir si el artículo incluye</th><th className="p-1.5">…y no incluye</th><th className="p-1.5">Motivos = falla</th></tr></thead>
          <tbody>{SIS.map(x => (
            <tr key={x.id} className="border-t border-slate-100"><td className="p-1.5"><b>{x.n}</b><div className="text-slate-400 text-[10px]">{x.modo === 'km' ? 'por km' : x.modo === 'dias' ? 'por tiempo' : 'frecuencia de daños'}</div></td>
              {x.modo === 'falla' ? <td colSpan={3} className="p-1.5 text-slate-400">no aplica</td> : <>{['cab', 'pla', 'mon'].map(k => <td key={k} className="p-1.5 whitespace-nowrap">{inp(x.id, k)} <span className="text-slate-400">{x.modo === 'dias' ? 'días' : 'km'}</span></td>)}</>}
              <td className="p-1.5">{x.modo === 'km' && inp(x.id, 'dias', 'w-16')}</td><td className="p-1.5">{x.modo !== 'falla' && inp(x.id, 'pre', 'w-14')}</td>
              <td className="p-1.5 text-center"><input type="checkbox" disabled={dis} checked={!!s[x.id]?.auto} onChange={e => set(x.id, 'auto', e.target.checked)} /></td>
              <td className="p-1.5">{area(x.id, 'inc')}</td><td className="p-1.5">{area(x.id, 'exc', 'w-36')}</td><td className="p-1.5">{x.modo === 'dias' && area(x.id, 'falla', 'w-36')}</td></tr>
          ))}</tbody></table></div>
      </div>
      <div className="tarjeta p-4 space-y-2">
        <h4 className="font-bold text-industrial-navy">Registro automático por kilometraje</h4>
        <p className="text-xs text-slate-500">Cuando una salida trae <b>KILOMETRAJE MÓVIL</b> y el artículo contiene estas palabras, se registra sola como cambio con ese km. Las demás líneas del mismo móvil (±3 días) sin km —aceite, filtros— se suman a ese mismo cambio.</p>
        <table className="text-xs"><thead className="text-[10px] uppercase text-slate-500"><tr><th className="p-1.5 text-left">Sistema</th><th className="p-1.5">Con km, el artículo incluye</th><th className="p-1.5">…y no incluye</th></tr></thead>
          <tbody>{SIS.filter(x => x.id === 'aceite' || x.id === 'caja').map(x => <tr key={x.id}><td className="p-1.5 font-bold">{x.n}</td><td className="p-1.5">{area(x.id, 'kmInc', 'w-96')}</td><td className="p-1.5">{area(x.id, 'kmExc', 'w-72')}</td></tr>)}</tbody></table>
      </div>
      <div className="tarjeta p-4 grid grid-cols-1 md:grid-cols-3 gap-3 max-w-3xl">
        <Campo etiqueta="Ventana para promedio (días)"><input disabled={dis} className="campo-texto" value={g.ventana} onChange={e => setG({ ...g, ventana: e.target.value })} /></Campo>
        <Campo etiqueta="Tope de pronóstico (días) → “Bajo uso”"><input disabled={dis} className="campo-texto" value={g.tope} onChange={e => setG({ ...g, tope: e.target.value })} /></Campo>
        <Campo etiqueta="Avisar “Próximo” con (días)"><input disabled={dis} className="campo-texto" value={g.prox} onChange={e => setG({ ...g, prox: e.target.value })} /></Campo>
      </div>
      {!dis && <button type="button" className="btn-rojo" onClick={() => void guardar()}><i className="fa-solid fa-floppy-disk" />Guardar parámetros</button>}
    </div>
  )
}

