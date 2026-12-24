/* eslint-disable @typescript-eslint/no-explicit-any */
// Comparación mensual — físico vs sistema; kardex del sistema; ajuste al físico; cierre de mes.
import { useMemo, useState } from 'react'
import * as XLSX from 'xlsx'
import { supabase, mensajeError, ok } from '../../lib/supabase'
import { useSesion } from '../../lib/sesion'
import { cierreStats, monthEnd, norm, parseKardexSistema, pNumX } from '../../lib/motor'
import { fD, fM, fN, mesesDesdeInicio, nombreMes } from '../../lib/inventario'
import { hoyISO } from '../../lib/formato'
import { exportCierre } from '../../lib/reportesKardex'
import { Aviso, Campo, Modal, Pildora, useMensaje, useToast } from '../../components/ui'
import { ChipsFiltro, PildoraTipo, TablaKardex, Tarjeta, type Col } from '../../components/TablaKardex'
import { PedirClave } from '../../components/KardexComunes'
import { useInventario } from '../Inventarios'

type R = any
const rpc = async (fn: string, args: Record<string, unknown>) => { const r = await supabase.rpc(fn, args); if (r.error) throw new Error(mensajeError(r.error)); return r.data }
const tonoEst = (e: string) => e.startsWith('✅') ? 'ok' : e.startsWith('🔴') ? 'mal' : e.startsWith('🔵') ? 'info' : e === 'Pendiente' ? 'neutro' : 'alerta'

export default function Cierre() {
  const { foto, parcheFoto, recargarFoto, recargar } = useInventario()
  const { tiene } = useSesion()
  const toast = useToast()
  const costos = tiene('ver_costos')
  const meses = mesesDesdeInicio(hoyISO())
  const [mes, setMes] = useState(() => { try { const m = sessionStorage.getItem('cierre_mes'); return m && meses.includes(m) ? m : meses[0] } catch { return meses[0] } })
  const [tipo, setTipo] = useState('CONTABLE'); const [ver, setVer] = useState(''); const [q, setQ] = useState('')
  const [modal, setModal] = useState<'' | 'sistema' | 'pegar' | 'ajustar' | 'cerrar' | 'reabrir'>('')
  const stats = useMemo(() => foto ? cierreStats(foto, mes) : null, [foto, mes])
  if (!foto || !stats) return null
  const cierre = foto.cierres.get(mes), cerrado = cierre?.estado === 'CERRADO'
  const { C, E } = stats
  let filas = stats.rows.filter(r => (!tipo || r.tipo === tipo) && (!q || norm(`${r.cod || ''} ${r.art}`).includes(norm(q))))
  if (ver === 'pend') filas = filas.filter(r => r.fis == null)
  if (ver === 'dif') filas = filas.filter(r => r.fis != null && r.dif !== 0)
  if (ver === 'mov') filas = filas.filter(r => r.movsMes > 0 || r.calc !== 0 || r.sist)
  filas.sort((a, b) => String(a.art).localeCompare(String(b.art)))

  async function guardar(r: R, campo: 'sist' | 'fis' | 'crit' | 'obs', valor: string) {
    let v: string | number | null = valor
    if (campo === 'sist' || campo === 'fis') { v = valor.trim() === '' ? null : pNumX(valor); if (valor.trim() !== '' && v == null) { toast('Número no válido', undefined, 'alerta'); return } }
    else v = valor || null
    const col = { sist: 'saldo_sistema', fis: 'fisico', crit: 'criterio', obs: 'observacion' }[campo]
    try {
      ok(await supabase.from('inv_conteos_mes').upsert({ mes, articulo_id: r.id, [col]: v }, { onConflict: 'mes,articulo_id' }))
      parcheFoto(F => { const k = mes + '|' + r.id; const prev = F.conteos.get(k) || { mes, itemId: r.id, sist: null, fis: null, crit: '', obs: '' }; F.conteos.set(k, { ...prev, [campo]: v ?? (campo === 'crit' || campo === 'obs' ? '' : null) }) }, 'conteos')
    } catch (e) { toast('No se guardó', (e as Error).message, 'alerta') }
  }
  const entrada = (r: R, campo: 'sist' | 'fis' | 'obs', ancho = 'w-24') => (
    <input data-c={campo} className={`${ancho} border border-slate-200 rounded-md px-1.5 py-1 ${campo === 'obs' ? '' : 'text-right'} disabled:bg-slate-50`} disabled={cerrado}
      inputMode={campo === 'obs' ? undefined : 'decimal'} defaultValue={(campo === 'obs' ? r.obs : r[campo]) ?? ''}
      onBlur={e => { const actual = (campo === 'obs' ? r.obs : r[campo]) ?? ''; if (String(actual) !== e.target.value) void guardar(r, campo, e.target.value) }}
      onKeyDown={e => { if (e.key === 'Enter') { e.preventDefault(); const els = [...document.querySelectorAll<HTMLInputElement>(`[data-c="${campo}"]`)]; const i = els.indexOf(e.currentTarget); e.currentTarget.blur(); els[i + 1]?.focus(); els[i + 1]?.select() } }} />
  )
  const cols: Col<R>[] = [
    { k: 'cod', h: 'Código' }, { k: 'art', h: 'Artículo', cls: 'min-w-[220px]' }, { k: 'tipo', h: 'Tipo', render: r => <PildoraTipo tipo={r.tipo} /> },
    { k: 'calc', h: 'Saldo calculado (kardex)', num: true },
    { k: 'sist', h: 'Saldo sistema', num: true, render: r => r.tipo === 'CONTABLE' ? entrada(r, 'sist') : <span className="text-slate-400">n/a</span> },
    { k: 'fis', h: 'Conteo físico', num: true, render: r => entrada(r, 'fis') },
    { k: 'dif', h: 'Diferencia', num: true, cls: r => r.dif < 0 ? 'text-industrial-red font-bold' : r.dif > 0 ? 'text-emerald-600 font-bold' : '' },
    { k: 'pct', h: '% dif.', num: true, render: r => r.pct != null ? fN(r.pct * 100, 1) + '%' : '' },
    { k: 'estado', h: 'Estado', render: r => <Pildora tipo={tonoEst(r.estado)}>{r.estado}</Pildora> },
    { k: 'difCalc', h: 'Dif. vs kardex', num: true, render: r => r.tipo === 'CONTABLE' ? <span className={r.difCalc < 0 ? 'text-industrial-red' : r.difCalc > 0 ? 'text-emerald-600' : ''}>{fN(r.difCalc)}</span> : '' },
    ...(costos ? [{ k: 'costo', h: 'Costo', dinero: true }, { k: 'valor', h: 'Valor a ajustar', dinero: true, cls: (r: R) => (r.valor || 0) < 0 ? 'text-industrial-red' : '' }] as Col<R>[] : []),
    { k: 'crit', h: 'Criterio a tomar', render: r => (
      <select className="border border-slate-200 rounded-md px-1 py-1 disabled:bg-slate-50" disabled={cerrado} defaultValue={r.crit} onChange={e => void guardar(r, 'crit', e.target.value)}>
        <option />{(foto.listas.criterio || []).map(o => <option key={o}>{o}</option>)}{r.crit && !(foto.listas.criterio || []).includes(r.crit) && <option>{r.crit}</option>}
      </select>) },
    { k: 'nota', h: 'Nota 1', cls: 'text-slate-500' }, { k: 'diag', h: 'Diagnóstico', cls: 'text-slate-500 min-w-[200px]' },
    { k: 'obs', h: 'Observación', render: r => entrada(r, 'obs', 'w-48') }
  ]

  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center gap-2">
        <h3 className="font-extrabold text-industrial-navy">Comparación mensual — físico vs sistema</h3>
        <select className="campo-texto w-auto" value={mes} onChange={e => { setMes(e.target.value); try { sessionStorage.setItem('cierre_mes', e.target.value) } catch { /* */ } }}>{meses.map(m => <option key={m} value={m}>{nombreMes(m)}</option>)}</select>
        {cerrado ? <Pildora tipo="ok">CERRADO {fD(cierre.fecha)} · {cierre.por}</Pildora> : <Pildora tipo="alerta">ABIERTO</Pildora>}
        <span className="flex-1" />
        {cerrado ? <button type="button" className="btn-gris" onClick={() => setModal('reabrir')}>Reabrir mes</button> : <>
          <button type="button" className="btn-gris" onClick={() => setModal('sistema')}><i className="fa-solid fa-paperclip" />Cargar kardex del sistema</button>
          <button type="button" className="btn-gris" onClick={() => setModal('pegar')}><i className="fa-solid fa-paste" />Pegar saldos del sistema</button>
          <button type="button" className="btn-gris" onClick={() => setModal('ajustar')}>Ajustar kardex al físico</button>
          <button type="button" className="btn-rojo" onClick={() => setModal('cerrar')}><i className="fa-solid fa-lock" />Cerrar mes</button></>}
        <button type="button" className="btn-gris" onClick={() => exportCierre(foto, mes)}><i className="fa-solid fa-file-excel" />Exportar cuadre</button>
      </div>
      <p className="text-xs text-slate-500">Cada fin de mes: (1) cargue el kardex del sistema o pegue los saldos para los <b>contables</b>, (2) registre el <b>conteo físico</b>, (3) revise diferencias y criterio, (4) ajuste el kardex al físico y (5) cierre el mes. Contables se cuadran <b>físico vs sistema</b>; extracontables se cuadran <b>físico vs kardex</b>. Saldo calculado = kardex al {fD(monthEnd(mes))}.</p>
      {cerrado && <Aviso tipo="alerta">🔒 Mes cerrado. Los conteos y movimientos de {nombreMes(mes)} están bloqueados; el costo de los repuestos de las OT de ese mes quedó fijo.</Aviso>}
      <div className="grid grid-cols-2 lg:grid-cols-6 gap-2">
        <Tarjeta k="Contables contados" v={<>{fN(C.contados, 0)} <span className="text-sm text-slate-400">/ {fN(C.total, 0)}</span></>} s={`${fN(C.sinSist, 0)} sin saldo de sistema`} />
        <Tarjeta k="✅ Cuadran (fís = sist)" v={fN(C.cuadra, 0)} s={C.contados ? fN(C.cuadra / C.contados * 100, 1) + '% exactitud' : ''} tono="ok" />
        <Tarjeta k="🔴 Faltantes" v={fN(C.falta, 0)} s={costos ? fM(C.vFalta) : undefined} tono="mal" />
        <Tarjeta k="🔵 Sobrantes" v={fN(C.sobra, 0)} s={costos ? fM(C.vSobra) : undefined} tono="azul" />
        <Tarjeta k="Valor neto a ajustar en sistema" v={costos ? fM(C.valor) : '—'} s="(físico − sistema) × costo" tono={C.valor < 0 ? 'mal' : undefined} />
        <Tarjeta k="Extracontables contados" v={fN(E.contados, 0)} s={`${fN(E.cuadra, 0)} cuadran vs kardex${E.contados ? ' · ' + fN(E.cuadra / E.contados * 100, 1) + '%' : ''}`} />
      </div>
      <div className="flex flex-wrap items-center gap-2">
        <input className="campo-texto max-w-xs" placeholder="Buscar código o artículo…" value={q} onChange={e => setQ(e.target.value)} />
        <ChipsFiltro opciones={[['CONTABLE', 'Contables'], ['EXTRACONTABLE', 'Extracontables'], ['', 'Todos']]} valor={tipo} onChange={setTipo} />
        <ChipsFiltro opciones={[['', 'Todas las filas'], ['mov', 'Con saldo o movimiento'], ['pend', 'Pendientes de contar'], ['dif', 'Con diferencia']]} valor={ver} onChange={setVer} />
        <span className="text-xs text-slate-400 ml-auto">Enter = siguiente fila · se guarda solo</span>
      </div>
      <TablaKardex key={mes + tipo + ver + (cerrado ? 'c' : 'a')} cols={cols} filas={filas} />

      {modal === 'sistema' && <CargarSistema mesActual={mes} onCerrar={() => setModal('')} />}
      {modal === 'pegar' && <PegarSaldos mes={mes} onCerrar={() => setModal('')} />}
      {modal === 'ajustar' && <PedirClave motivo={`Ajustar el kardex al conteo físico de ${nombreMes(mes)}: se generan movimientos de ajuste con fecha ${fD(monthEnd(mes))} para que el kardex quede igual al físico contado (reemplaza los ajustes anteriores de este mes). Los artículos sin conteo no se tocan. El ajuste en el SISTEMA contable lo hace contabilidad con el cuadre exportado.`}
        onCerrar={() => setModal('')} onAprobar={async c => { const n = await rpc('ajustar_kardex_mes', { p_mes: mes, p_clave: c }); await recargarFoto(['conteos', 'cierres']); await recargar(); toast(`${n} ajustes generados`) }} />}
      {modal === 'cerrar' && <PedirClave titulo={`Cerrar ${nombreMes(mes)}`} motivo={`Contables contados: ${C.contados}/${C.total} · cuadran ${C.cuadra}${costos ? ' · diferencia neta ' + fM(C.valor) : ''}. Extracontables contados: ${E.contados}. Al cerrar se bloquean conteos y movimientos con fecha de este mes, y queda fijo el costo de los repuestos de sus OT.`}
        onCerrar={() => setModal('')} onAprobar={async c => { await rpc('cerrar_mes', { p_mes: mes, p_clave: c, p_resumen: { C, E } }); await recargarFoto(['cierres', 'conteos', 'movs']); toast('Mes cerrado', nombreMes(mes)) }} />}
      {modal === 'reabrir' && <PedirClave titulo={`Reabrir ${nombreMes(mes)}`} motivo={`Reabrir ${nombreMes(mes)} permite volver a modificar conteos y movimientos de ese mes.`}
        onCerrar={() => setModal('')} onAprobar={async c => { await rpc('reabrir_mes', { p_mes: mes, p_clave: c }); await recargarFoto(['cierres', 'conteos', 'movs']); toast('Mes reabierto', nombreMes(mes)) }} />}
    </div>
  )
}

function CargarSistema({ mesActual, onCerrar }: { mesActual: string; onCerrar: () => void }) {
  const { foto, recargarFoto, recargar } = useInventario()
  const { tiene } = useSesion()
  const toast = useToast()
  const msg = useMensaje()
  const [p, setP] = useState<{ nombre: string; codes: Map<string, R>; corte: string | null } | null>(null)
  const [costos, setCostos] = useState(tiene('ver_costos')); const [saldosOn, setSaldosOn] = useState(true); const [crear, setCrear] = useState(true)
  const [mes, setMes] = useState(mesActual); const [ocupado, setOcupado] = useState(false)
  const meses = mesesDesdeInicio(hoyISO())
  async function leer(f?: File) {
    if (!f) return
    msg.limpiar()
    try {
      const wb = XLSX.read(await f.arrayBuffer(), { type: 'array', cellDates: false })
      const aoa = XLSX.utils.sheet_to_json(wb.Sheets[wb.SheetNames[0]], { header: 1, raw: true, defval: '' }) as unknown[][]
      const r = parseKardexSistema(aoa)
      if ('err' in r) { msg.mal(r.err as string); return }
      setP({ nombre: f.name, codes: r.codes, corte: r.corte }); if (r.corte) setMes(r.corte.slice(0, 7))
    } catch (e) { msg.mal('No se pudo leer el archivo: ' + (e as Error).message) }
  }
  const res = useMemo(() => {
    if (!p || !foto) return null
    let match = 0, cambia = 0; const nuevos: [string, R][] = [], revisar: [R, R][] = []
    const okCost = (it: R, c: number) => c > 0 && !((it.costo || 0) > 0 && !(c / it.costo >= 0.2 && c / it.costo <= 5))
    for (const [cod, v] of p.codes) { const it = foto.byCod.get(norm(cod)); if (!it) { nuevos.push([cod, v]); continue } match++; if (it.tipo !== 'CONTABLE') continue; if (v.costo && Math.abs((it.costo || 0) - v.costo) > 1e-6) { if (okCost(it, v.costo)) cambia++; else revisar.push([it, v]) } }
    return { match, cambia, nuevos, revisar }
  }, [p, foto])
  async function cargar() {
    if (!p) return
    setOcupado(true)
    try {
      const r = await rpc('cargar_saldos_sistema', { p: { mes, corte: p.corte, fuente: p.nombre, costos, saldos: saldosOn, crear, ceros: true, limitar: true,
        filas: [...p.codes.entries()].map(([cod, v]) => ({ cod, saldo: v.saldo, costo: v.costo, nombre: v.nombre })) } }) as R
      await recargarFoto(['conteos', 'cierres']); await recargar(); onCerrar()
      toast('Kardex del sistema cargado', `${r.costos} costos actualizados${saldosOn ? ' · saldos en ' + nombreMes(mes) : ''}${r.nuevos ? ' · ' + r.nuevos + ' artículos nuevos' : ''}${r.ot_recalculadas ? ' · ' + r.ot_recalculadas + ' repuestos de OT recalculados' : ''}`)
    } catch (e) { msg.mal((e as Error).message) } finally { setOcupado(false) }
  }
  return (
    <Modal titulo="Cargar kardex del sistema" icono="fa-paperclip" onCerrar={onCerrar} ancho="max-w-2xl"
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" disabled={!p || ocupado} onClick={() => void cargar()}>Cargar</button></>}>
      <p className="text-slate-600">Use el reporte de kardex tal como sale del sistema contable (.xls, .xlsx o .csv, con las columnas no_parte, costopmd, saldo…).</p>
      <label className="btn-marino cursor-pointer w-fit"><i className="fa-solid fa-folder-open" />Elegir archivo<input type="file" accept=".xls,.xlsx,.csv" className="hidden" onChange={e => void leer(e.target.files?.[0])} /></label>
      {p && res && <>
        <p>Archivo: <b>{p.nombre}</b> · movimientos hasta <b>{p.corte ? fD(p.corte) : '—'}</b></p>
        <div className="tarjeta p-3"><b>{fN(p.codes.size, 0)}</b> códigos · <b>{fN(res.match, 0)}</b> encontrados en el kardex · <b>{fN(res.cambia, 0)}</b> con costo distinto · <b className={res.nuevos.length ? 'text-industrial-red' : ''}>{res.nuevos.length}</b> códigos que no están en el kardex</div>
        {res.revisar.length > 0 && <Aviso tipo="alerta"><b>{res.revisar.length} costos no se aplicarán</b> porque son negativos o muy distintos al del kardex (posible diferencia de unidad, ej. rollo vs. metro). Quedan marcados en Saldo actual para revisar.
          <div className="max-h-28 overflow-auto mt-1">{res.revisar.map(([it, v]) => <div key={it.id}><code>{it.cod}</code> {it.art} · kardex {fM(it.costo)} · sistema {fM(v.costo)}</div>)}</div></Aviso>}
        <label className="flex items-center gap-2"><input type="checkbox" checked={costos} disabled={!tiene('ver_costos')} onChange={e => setCostos(e.target.checked)} /> Actualizar el costo unitario de los artículos CONTABLES con el costo promedio del sistema (y recalcular los repuestos de las OT de ese mes)</label>
        <label className="flex items-center gap-2"><input type="checkbox" checked={saldosOn} onChange={e => setSaldosOn(e.target.checked)} /> Cargar los saldos como “saldo sistema” de
          <select className="border border-slate-200 rounded-md px-1 py-0.5" value={mes} onChange={e => setMes(e.target.value)}>{meses.map(m => <option key={m} value={m}>{nombreMes(m)}</option>)}</select> en Comparación mensual</label>
        {res.nuevos.length > 0 && <><label className="flex items-center gap-2"><input type="checkbox" checked={crear} onChange={e => setCrear(e.target.checked)} /> Crear los {res.nuevos.length} códigos nuevos como artículos CONTABLES</label>
          <div className="max-h-28 overflow-auto text-slate-500">{res.nuevos.map(([c, v]) => <div key={c}><code>{c}</code> {v.nombre} · saldo {fN(v.saldo)}</div>)}</div></>}
      </>}
      {msg.vista}
    </Modal>
  )
}

function PegarSaldos({ mes, onCerrar }: { mes: string; onCerrar: () => void }) {
  const { foto, recargarFoto, recargar } = useInventario()
  const { tiene } = useSesion()
  const toast = useToast()
  const msg = useMensaje()
  const [txt, setTxt] = useState(''); const [costo, setCosto] = useState(false); const [ceros, setCeros] = useState(true); const [crear, setCrear] = useState(false); const [ocupado, setOcupado] = useState(false)
  const p = useMemo(() => {
    const okL: R[] = [], bad: string[] = [], nf: string[][] = []
    if (!foto) return { okL, bad, nf }
    for (const l of txt.split(/\r?\n/).filter(x => x.trim())) {
      const c = l.split(/\t|;/).map(x => x.trim()); if (c.length < 2) { bad.push(l); continue }
      const s = pNumX(c[1]); if (s == null) { if (okL.length === 0 && bad.length === 0) continue; bad.push(l); continue }
      const it = foto.byCod.get(norm(c[0])); if (!it) { nf.push(c); continue } okL.push({ cod: c[0], saldo: s, costo: pNumX(c[2]) })
    }
    return { okL, bad, nf }
  }, [txt, foto])
  async function cargar() {
    if (!p.okL.length && !p.nf.length) { msg.mal('No se leyó ningún código.'); return }
    setOcupado(true)
    try {
      const filas = [...p.okL, ...(crear ? p.nf.map(c => ({ cod: c[0], saldo: pNumX(c[1]), costo: pNumX(c[2]), nombre: c[3] || c[0] })) : [])]
      await rpc('cargar_saldos_sistema', { p: { mes, costos: costo, saldos: true, crear, ceros, limitar: false, filas } })
      await recargarFoto(['conteos', 'cierres']); await recargar(); onCerrar(); toast('Saldos del sistema cargados', String(filas.length))
    } catch (e) { msg.mal((e as Error).message) } finally { setOcupado(false) }
  }
  return (
    <Modal titulo={`Pegar saldos del sistema — ${nombreMes(mes)}`} icono="fa-paste" onCerrar={onCerrar} ancho="max-w-2xl"
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" disabled={ocupado} onClick={() => void cargar()}>Cargar saldos</button></>}>
      <p className="text-slate-600">Copie desde el reporte de existencias del sistema (Excel) dos columnas: <b>CÓDIGO</b> y <b>SALDO</b>. Opcional una tercera columna con el <b>COSTO</b> para actualizar costos. Pegue aquí:</p>
      <Campo etiqueta="Datos pegados"><textarea className="campo-texto font-mono text-xs" rows={10} value={txt} onChange={e => setTxt(e.target.value)} placeholder={'ATF\t142\nABRAZ3/4\t8'} /></Campo>
      <label className="flex items-center gap-2"><input type="checkbox" checked={costo} disabled={!tiene('ver_costos')} onChange={e => setCosto(e.target.checked)} /> Actualizar costo unitario con la 3.ª columna</label>
      <label className="flex items-center gap-2"><input type="checkbox" checked={ceros} onChange={e => setCeros(e.target.checked)} /> Contables que no aparezcan en el reporte → saldo sistema 0</label>
      <div className="tarjeta p-3"><b>{p.okL.length}</b> códigos encontrados · <b className={p.nf.length ? 'text-industrial-red' : ''}>{p.nf.length}</b> códigos que no existen en el kardex · {p.bad.length} líneas no leídas
        {p.nf.length > 0 && <><div className="max-h-28 overflow-auto mt-1 text-slate-500">{p.nf.map(c => <div key={c[0]}><code>{c[0]}</code> saldo {c[1]} {c[3] || ''}</div>)}</div>
          <label className="flex items-center gap-2 mt-1"><input type="checkbox" checked={crear} onChange={e => setCrear(e.target.checked)} /> Crear estos códigos como artículos CONTABLES nuevos</label></>}
      </div>
      {msg.vista}
    </Modal>
  )
}
