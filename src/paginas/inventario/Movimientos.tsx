// Movimientos — entradas y salidas desde el 1 de agosto: ingreso rápido tipo Excel,
// formulario y historial con filtros (como la pestaña Movimientos del kardex).
import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import { useSesion } from '../../lib/sesion'
import {
  anularMovimiento, buscarMovimientos, fD, fM, fN, guardarMovimiento, inicioSemana, leerListasKardex, leerOpciones, norm, pDate, pNum, sumarDias,
  verificarClave, type Movimiento, type Opciones, type ResultadoBusqueda, type SaldoArticulo
} from '../../lib/inventario'
import { hoyISO } from '../../lib/formato'
import { supabase, ok } from '../../lib/supabase'
import { Aviso, BotonAnular, Campo, Modal, Pildora, useMensaje, useToast } from '../../components/ui'
import { ChipsFiltro, PildoraTipo, TablaKardex, type Col } from '../../components/TablaKardex'
import { useInventario } from '../Inventarios'
import SalidasSyscompsa from './SalidasSyscompsa'

type Listas = Record<string, string[]>
const vacias: Listas = { motivo_llanta: [], kit_embrague: [], frenos: [], aceite: [], inyeccion: [] }

/** Busca un artículo por código o por nombre exacto (como el kardex). */
function indiceArticulos(saldos: SaldoArticulo[]) {
  const porCod = new Map<string, SaldoArticulo>(), porNom = new Map<string, SaldoArticulo>()
  for (const s of saldos) { if (s.codigo && !porCod.has(norm(s.codigo))) porCod.set(norm(s.codigo), s); if (!porNom.has(norm(s.nombre))) porNom.set(norm(s.nombre), s) }
  return (t: string) => { const k = norm(t); return k ? porCod.get(k) || porNom.get(k) || null : null }
}

export default function Movimientos() {
  const { saldos, recargar } = useInventario()
  const { tiene } = useSesion()
  const puede = tiene('bodega'), costos = tiene('ver_costos')
  const [listas, setListas] = useState<Listas>(vacias)
  const [opciones, setOpciones] = useState<Opciones>({ moviles: [], proveedores: [], registros: [], llantas: [] })
  const [form, setForm] = useState<{ mov: Movimiento | null; dir: 'E' | 'S' } | null>(null)
  const [syscompsa, setSyscompsa] = useState(false)
  const buscar = useMemo(() => indiceArticulos(saldos), [saldos])
  const [version, setVersion] = useState(0)
  const temporizador = useRef<number>()

  useEffect(() => {
    leerListasKardex().then(setListas).catch(() => undefined)
    leerOpciones().then(setOpciones).catch(() => undefined)
  }, [])

  // Después de guardar: refresca historial al instante y los saldos un momento después.
  const cambiado = useCallback(() => {
    setVersion(v => v + 1)
    window.clearTimeout(temporizador.current)
    temporizador.current = window.setTimeout(() => { void recargar() }, 1500)
  }, [recargar])

  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-start gap-2 justify-between">
        <div>
          <h3 className="font-extrabold text-industrial-navy">Movimientos — entradas y salidas desde el 1 de agosto</h3>
          <p className="text-xs text-slate-500">Las salidas a vehículos nacerán en la OT (pantalla de bodega, entrega 3b). Una salida sin OT exige el motivo en Observaciones.</p>
        </div>
        {puede && <div className="flex flex-wrap gap-2">
          <button type="button" className="btn-gris" onClick={() => setSyscompsa(true)}><i className="fa-solid fa-file-export text-industrial-blue" />Salidas masivas Syscompsa (S3)</button>
          <button type="button" className="btn-gris" onClick={() => setForm({ mov: null, dir: 'S' })}><i className="fa-solid fa-arrow-up text-industrial-red" />Salida con formulario</button>
          <button type="button" className="btn-gris" onClick={() => setForm({ mov: null, dir: 'E' })}><i className="fa-solid fa-arrow-down text-emerald-600" />Entrada con formulario</button>
        </div>}
      </div>

      <datalist id="dlArticulos">{saldos.map(s => <option key={s.id} value={s.codigo || s.nombre}>{s.codigo ? s.nombre : ''}</option>)}</datalist>
      <datalist id="dlMoviles">{opciones.moviles.map(m => <option key={m} value={m} />)}</datalist>
      <datalist id="dlProveedores">{opciones.proveedores.map(m => <option key={m} value={m} />)}</datalist>
      <datalist id="dlLlantas">{opciones.llantas.map(m => <option key={m} value={m} />)}</datalist>

      {puede && <HojaRapida buscar={buscar} listas={listas} onGuardado={cambiado} recargarYa={recargar} />}
      <Historial version={version} registros={opciones.registros} costos={costos} onAbrir={m => setForm({ mov: m, dir: Number(m.entrada) > 0 ? 'E' : 'S' })} />
      {syscompsa && <SalidasSyscompsa onCerrar={() => setSyscompsa(false)} onListo={cambiado} />}
      {form && <FormMovimiento mov={form.mov} dirInicial={form.dir} buscar={buscar} listas={listas} puede={puede}
        onCerrar={() => setForm(null)} onGuardado={cambiado} />}
    </div>
  )
}

// ====================================================================== Hoja de ingreso rápido
interface FilaHoja { [k: string]: string | undefined; _id?: string; _st?: '' | 'ok' | 'warn' | 'edit'; _msg?: string; _act?: string }
interface ColHoja { k: string; h: string; w?: number; t?: 'num' | 'date' | 'select'; lista?: string; ro?: boolean }

const COLS_HOJA: ColHoja[] = [
  { k: 'e2', h: 'E2', w: 60 }, { k: 's3', h: 'S3', w: 70 }, { k: 'factura', h: '# Fact/G Rem/Etc', w: 100 }, { k: 'proveedor', h: 'Proveedor', w: 140, lista: 'dlProveedores' },
  { k: 'fecha', h: 'Fecha', t: 'date', w: 130 }, { k: 'tipo', h: 'Tipo', ro: true }, { k: 'cod', h: 'Código / nombre', w: 180, lista: 'dlArticulos' }, { k: 'art', h: 'Artículo', ro: true },
  { k: 'ent', h: 'Entrada', t: 'num', w: 68 }, { k: 'sal', h: 'Salida', t: 'num', w: 68 }, { k: 'saldo', h: 'Saldo actual', ro: true },
  { k: 'ot', h: 'OT / referencia', w: 90 }, { k: 'movil', h: 'Móvil', w: 80, lista: 'dlMoviles' }, { k: 'llanta', h: 'Descripción llanta', w: 120, lista: 'dlLlantas' },
  { k: 'km', h: 'Kilometraje', t: 'num', w: 85 }, { k: 'motivo_llanta', h: 'Motivo cambio llanta', t: 'select' }, { k: 'kit_embrague', h: 'Kit embrague', t: 'select' },
  { k: 'frenos', h: 'Cambio de frenos', t: 'select' }, { k: 'aceite', h: 'Cambio de aceite', t: 'select' }, { k: 'inyeccion', h: 'Trabajo inyección', t: 'select' },
  { k: 'observacion', h: 'Observaciones', w: 220 }
]
const EDITABLES = COLS_HOJA.filter(c => !c.ro)
const vaciaHoja = (r: FilaHoja) => !['e2', 's3', 'factura', 'proveedor', 'cod', 'ent', 'sal', 'ot', 'movil', 'llanta', 'km', 'motivo_llanta', 'kit_embrague', 'frenos', 'aceite', 'inyeccion', 'observacion'].some(k => r[k] && String(r[k]).trim())

function HojaRapida({ buscar, listas, onGuardado, recargarYa }: { buscar: (t: string) => SaldoArticulo | null; listas: Listas; onGuardado: () => void; recargarYa: () => Promise<void> }) {
  const toast = useToast()
  const buscarRef = useRef(buscar); buscarRef.current = buscar
  const [abierta, setAbierta] = useState(() => { try { return localStorage.getItem('hoja_movs') !== '0' } catch { return true } })
  const [filas, setFilas] = useState<FilaHoja[]>(() => Array.from({ length: 8 }, () => ({ fecha: hoyISO() })))
  const filasRef = useRef(filas); filasRef.current = filas
  const [saldoVivo, setSaldoVivo] = useState<Record<string, number>>({})
  const tabla = useRef<HTMLTableSectionElement>(null)

  const asegurar = (fs: FilaHoja[]) => {
    let finales = 0; for (let i = fs.length - 1; i >= 0 && vaciaHoja(fs[i]); i--) finales++
    const ult = [...fs].reverse().find(r => !vaciaHoja(r))
    const out = [...fs]; while (finales < 8) { out.push({ fecha: ult?.fecha || hoyISO() }); finales++ }
    return out
  }
  const cambiar = (i: number, k: string, v: string) => setFilas(fs => asegurar(fs.map((r, j) => j === i ? { ...r, [k]: v, _st: r._st === 'warn' || r._st === 'ok' || !r._st ? 'edit' : r._st } : r)))

  async function guardarFila(i: number) {
    const r = filasRef.current[i]; if (!r) return
    if (vaciaHoja(r)) return
    if (r._st !== 'edit') return
    const marcar = (p: Partial<FilaHoja>) => setFilas(fs => fs.map((x, j) => j === i ? { ...x, ...p } : x))
    const it = buscarRef.current(r.cod || '')
    if (!r.cod?.trim()) return marcar({ _st: 'warn', _msg: 'Falta código / nombre' })
    if (!it) return marcar({ _st: 'warn', _msg: 'Artículo no existe', _act: 'crear' })
    const e = r.ent?.trim() ? pNum(r.ent) : 0, s = r.sal?.trim() ? pNum(r.sal) : 0
    if (e === null || s === null) return marcar({ _st: 'warn', _msg: 'Cantidad no válida' })
    if (e > 0 && s > 0) return marcar({ _st: 'warn', _msg: 'Ponga entrada o salida, no las dos' })
    if (!(e > 0 || s > 0)) return marcar({ _st: 'warn', _msg: 'Falta cantidad' })
    if (!r.fecha) return marcar({ _st: 'warn', _msg: 'Falta fecha' })
    let km: number | null = null
    if (r.km?.trim()) { km = pNum(r.km); if (km === null) return marcar({ _st: 'warn', _msg: 'Kilometraje no válido' }) }
    if (s > 0 && !r.ot?.trim() && !r.observacion?.trim()) return marcar({ _st: 'warn', _msg: 'Salida sin OT: escriba el motivo en Observaciones' })
    try {
      const id = await guardarMovimiento(r._id || null, {
        fecha: r.fecha, articulo_id: it.id, entrada: e, salida: s, ot_referencia: r.ot?.trim(), movil: r.movil?.trim(), proveedor: r.proveedor?.trim(),
        factura: r.factura?.trim(), e2: r.e2?.trim(), s3: r.s3?.trim(), km, llanta: r.llanta?.trim(), motivo_llanta: r.motivo_llanta, kit_embrague: r.kit_embrague,
        frenos: r.frenos, aceite: r.aceite, inyeccion: r.inyeccion, observacion: r.observacion?.trim()
      })
      const sal = ok(await supabase.from('v_saldos_articulo').select('saldo').eq('id', it.id).single()) as { saldo: number }
      setSaldoVivo(v => ({ ...v, [it.id]: Number(sal.saldo) }))
      const neg = Number(sal.saldo) < 0
      marcar({ _id: id, _st: 'ok', _msg: neg ? '⚠ Saldo negativo' : '', _act: undefined })
      onGuardado()
    } catch (err) { marcar({ _st: 'warn', _msg: (err as Error).message }) }
  }

  async function crear(i: number) {
    const r = filasRef.current[i]; const nombre = norm(r.cod)
    if (!nombre) return
    try {
      ok(await supabase.from('articulos').insert({ nombre, tipo: 'EXTRACONTABLE', fecha_creacion: hoyISO(), origen: 'Creado en ingreso rápido' }))
      toast('Artículo extracontable creado', nombre)
      await recargarYa()
      setFilas(fs => fs.map((x, j) => j === i ? { ...x, _st: 'edit', _act: undefined } : x))
      setTimeout(() => void guardarFila(i), 50)
    } catch (e) { toast('No se pudo crear', (e as Error).message, 'alerta') }
  }

  const enfocar = (fila: number, k: string) => {
    const el = tabla.current?.querySelector<HTMLInputElement | HTMLSelectElement>(`tr[data-r="${fila}"] [data-k="${k}"]`)
    if (el) { el.focus(); if ('select' in el && el.type !== 'date') (el as HTMLInputElement).select?.(); el.scrollIntoView({ block: 'nearest', inline: 'nearest' }) }
  }

  function teclas(e: React.KeyboardEvent, i: number, k: string) {
    const el = e.target as HTMLInputElement
    if ((e.ctrlKey || e.metaKey) && (e.key === 'd' || e.key === 'D')) {
      e.preventDefault(); if (i > 0) cambiar(i, k, filas[i - 1][k] ?? ''); return
    }
    if (e.key === 'Enter') {
      e.preventDefault()
      if (k === 'cod') { const ks = EDITABLES.map(c => c.k); enfocar(i, ks[ks.indexOf(k) + 1]); return }
      setTimeout(() => enfocar(i + 1, k), 0); return
    }
    if (el.tagName === 'SELECT' || el.type === 'date' || el.list) return
    if (e.key === 'ArrowDown') { e.preventDefault(); enfocar(i + 1, k) } else if (e.key === 'ArrowUp') { e.preventDefault(); enfocar(i - 1, k) }
  }

  function pegar(e: React.ClipboardEvent, i0: number, k: string) {
    let t = e.clipboardData.getData('text'); t = t.replace(/\r/g, '').replace(/\n+$/, '')
    if (!/[\t\n]/.test(t)) return
    e.preventDefault()
    const lineas = t.split('\n').map(l => l.split('\t'))
    const c0 = COLS_HOJA.findIndex(c => c.k === k)
    const nuevas = [...filasRef.current]
    lineas.forEach((celdas, li) => {
      const i = i0 + li
      while (nuevas.length <= i) nuevas.push({ fecha: nuevas[nuevas.length - 1]?.fecha || hoyISO() })
      const r: FilaHoja = { ...nuevas[i] }
      celdas.forEach((v, ci) => {
        const c = COLS_HOJA[c0 + ci]; if (!c) return; v = v.trim()
        if (c.ro) { if (c.k === 'art' && v && !r.cod) r.cod = v; return }
        r[c.k] = c.t === 'date' ? (pDate(v) || r[c.k]) : v
      })
      r._st = 'edit'; nuevas[i] = r
    })
    const listas = asegurar(nuevas); filasRef.current = listas; setFilas(listas)
    void (async () => {
      for (let i = i0; i < i0 + lineas.length; i++) await guardarFila(i)
      const okN = filasRef.current.slice(i0, i0 + lineas.length).filter(r => r._st === 'ok').length
      toast(`Pegadas ${lineas.length} filas · ${okN} guardadas`, okN < lineas.length ? `${lineas.length - okN} con aviso (revise la columna Estado)` : undefined, okN < lineas.length ? 'alerta' : 'ok')
    })()
  }

  const estado = (r: FilaHoja) => {
    if (r._st === 'ok') return r._msg ? <Pildora tipo="alerta">✓ Guardado · {r._msg}</Pildora> : <Pildora tipo="ok">✓ Guardado</Pildora>
    if (r._st === 'warn') return <span className="flex items-center gap-1"><Pildora tipo="mal">⚠ {r._msg}</Pildora>{r._act === 'crear' && <button type="button" className="text-[10px] font-bold text-industrial-blue underline" onClick={() => void crear(filas.indexOf(r))}>＋ Crear</button>}</span>
    if (r._st === 'edit') return <Pildora tipo="neutro">sin guardar</Pildora>
    return null
  }
  const opcionesDe = (k: string) => listas[k] || []

  return (
    <details className="tarjeta p-3" open={abierta} onToggle={e => { const o = (e.target as HTMLDetailsElement).open; setAbierta(o); try { localStorage.setItem('hoja_movs', o ? '1' : '0') } catch { /* */ } }}>
      <summary className="cursor-pointer text-xs"><b className="text-industrial-navy">✏️ Ingreso rápido — escriba como en Excel</b>
        <span className="text-slate-500"> · Tab → siguiente columna · Enter ↓ fila de abajo · Ctrl+D copia la celda de arriba · puede pegar varias filas copiadas de Excel · cada fila se guarda sola al pasar a otra fila</span></summary>
      <div className="flex justify-end my-2">
        <button type="button" className="btn-gris" onClick={() => setFilas(fs => asegurar(fs.filter(r => r._st !== 'ok' && !vaciaHoja(r))))}>Limpiar filas ya guardadas</button>
      </div>
      <div className="overflow-auto custom-scrollbar max-h-[50vh] border border-slate-200 rounded-xl">
        <table className="text-xs">
          <thead className="bg-slate-50 text-[10px] uppercase text-slate-500 sticky top-0 z-10">
            <tr><th className="p-1.5">#</th><th className="p-1.5 text-left">Estado</th>{COLS_HOJA.map(c => <th key={c.k} className="p-1.5 text-left whitespace-nowrap">{c.h}</th>)}</tr>
          </thead>
          <tbody ref={tabla}>
            {filas.map((r, i) => {
              const it = r.cod ? buscar(r.cod) : null
              return (
                <tr key={i} data-r={i} className={r._st === 'ok' ? 'bg-emerald-50/50' : r._st === 'warn' ? 'bg-red-50/50' : ''}
                  onBlur={e => { const tr = e.currentTarget; setTimeout(() => { if (!tr.contains(document.activeElement)) void guardarFila(i) }, 0) }}>
                  <td className="p-1 text-slate-400 text-right">{i + 1}</td>
                  <td className="p-1 min-w-[110px]">{estado(r)}</td>
                  {COLS_HOJA.map(c => {
                    if (c.ro) {
                      if (c.k === 'tipo') return <td key={c.k} className="p-1">{it && <PildoraTipo tipo={it.tipo} />}</td>
                      if (c.k === 'art') return <td key={c.k} className="p-1 min-w-[200px]">{it ? it.nombre : r.cod ? <span className="text-industrial-red">No existe en el kardex</span> : ''}</td>
                      const sv = it ? (saldoVivo[it.id] ?? it.saldo) : null
                      return <td key={c.k} className="p-1 text-right">{sv !== null && <b className={sv < 0 ? 'text-industrial-red' : ''}>{fN(sv)}</b>}</td>
                    }
                    const comun = { 'data-k': c.k, value: r[c.k] ?? '', onKeyDown: (e: React.KeyboardEvent) => teclas(e, i, c.k), onPaste: (e: React.ClipboardEvent) => pegar(e, i, c.k) }
                    if (c.t === 'select') return (
                      <td key={c.k} className="p-1"><select {...comun} className="border border-slate-200 rounded-md px-1 py-1 text-xs bg-white" onChange={e => cambiar(i, c.k, e.target.value)}>
                        <option />{opcionesDe(c.k).map(o => <option key={o}>{o}</option>)}{r[c.k] && !opcionesDe(c.k).includes(r[c.k] as string) && <option>{r[c.k]}</option>}
                      </select></td>
                    )
                    return (
                      <td key={c.k} className="p-1"><input {...comun} type={c.t === 'date' ? 'date' : 'text'} inputMode={c.t === 'num' ? 'decimal' : undefined} list={c.lista} autoComplete="off"
                        className={'border border-slate-200 rounded-md px-1.5 py-1 text-xs bg-white focus:outline-none focus:border-industrial-blue ' + (c.t === 'num' ? 'text-right' : '')}
                        style={{ width: c.w || 110 }} onChange={e => cambiar(i, c.k, e.target.value)} /></td>
                    )
                  })}
                </tr>
              )
            })}
          </tbody>
        </table>
      </div>
    </details>
  )
}

// ====================================================================== Historial con filtros
const PERIODOS: [string, string][] = [['hoy', 'Hoy'], ['ayer', 'Ayer'], ['sem', 'Esta semana'], ['semp', 'Semana pasada'], ['mes', 'Este mes'], ['mesp', 'Mes pasado'], ['30', 'Últimos 30 días']]
function periodo(k: string): [string, string] {
  const t = hoyISO()
  if (k === 'hoy') return [t, t]
  if (k === 'ayer') { const y = sumarDias(t, -1); return [y, y] }
  if (k === 'sem') return [inicioSemana(t), t]
  if (k === 'semp') { const w = sumarDias(inicioSemana(t), -7); return [w, sumarDias(w, 6)] }
  if (k === 'mes') return [t.slice(0, 8) + '01', t]
  if (k === 'mesp') { const z = sumarDias(t.slice(0, 8) + '01', -1); return [z.slice(0, 8) + '01', z] }
  if (k === '30') return [sumarDias(t, -29), t]
  return ['', '']
}
const FILTROS0 = { desde: '', hasta: '', per: '', q: '', movil: '', ot: '', registro: '', tipo: '', dir: '', s3: '', aj: '' }

function Historial({ version, registros, costos, onAbrir }: { version: number; registros: string[]; costos: boolean; onAbrir: (m: Movimiento) => void }) {
  const [f, setF] = useState(() => { try { return { ...FILTROS0, ...JSON.parse(sessionStorage.getItem('filtros_movs') || '{}') } } catch { return FILTROS0 } })
  const [res, setRes] = useState<ResultadoBusqueda | null>(null)
  const [limite, setLimite] = useState(300)
  const [error, setError] = useState<string | null>(null)
  const [texto, setTexto] = useState(f.q)

  useEffect(() => { const t = setTimeout(() => setF((x: typeof FILTROS0) => ({ ...x, q: texto })), 350); return () => clearTimeout(t) }, [texto])
  useEffect(() => {
    try { sessionStorage.setItem('filtros_movs', JSON.stringify(f)) } catch { /* */ }
    let vivo = true
    buscarMovimientos(f, limite).then(r => { if (vivo) { setRes(r); setError(null) } }).catch(e => vivo && setError((e as Error).message))
    return () => { vivo = false }
  }, [f, limite, version])

  const poner = (k: string, v: string) => { setLimite(300); setF((x: typeof FILTROS0) => ({ ...x, [k]: v })) }
  const nf = (Object.keys(FILTROS0) as (keyof typeof FILTROS0)[]).filter(k => k !== 'per' && f[k]).length
  const cols: Col<Movimiento>[] = [
    { k: 'e2', h: 'E2' }, { k: 's3', h: 'S3' }, { k: 'factura', h: '# Fact/G Rem/Etc' }, { k: 'proveedor', h: 'Proveedor' }, { k: 'fecha', h: 'Fecha', fecha: true },
    { k: 'tipo', h: 'Tipo', render: r => <PildoraTipo tipo={r.tipo} /> }, { k: 'codigo', h: 'Código / nombre' }, { k: 'articulo', h: 'Artículo', cls: 'min-w-[220px]' },
    { k: 'entrada', h: 'Entrada', num: true, v: r => Number(r.entrada) || null, cls: 'text-emerald-600 font-semibold' },
    { k: 'salida', h: 'Salida', num: true, v: r => Number(r.salida) || null, cls: 'text-industrial-red font-semibold' },
    { k: 'saldo_despues', h: 'Saldo después del movimiento', num: true, v: r => r.anulado ? null : r.saldo_despues, cls: r => 'font-bold ' + (Number(r.saldo_despues) < 0 ? 'text-industrial-red' : 'text-industrial-navy') },
    { k: 'saldo_articulo', h: 'Saldo de hoy del artículo', num: true, cls: r => Number(r.saldo_articulo) < 0 ? 'text-industrial-red' : 'text-slate-400' },
    ...(costos ? [{ k: 'valor', h: 'Valor', dinero: true }] as Col<Movimiento>[] : []),
    { k: 'ot', h: 'OT / referencia', v: r => r.ot_numero || r.ot_referencia }, { k: 'movil', h: 'Móvil' }, { k: 'llanta', h: 'Descripción llanta' },
    { k: 'km', h: 'Kilometraje móvil', num: true, dec: 0 }, { k: 'motivo_llanta', h: 'Motivo cambio llanta' }, { k: 'kit_embrague', h: 'Cambio kit de embrague' },
    { k: 'frenos', h: 'Cambio de frenos' }, { k: 'aceite', h: 'Cambio de aceite' }, { k: 'inyeccion', h: 'Trabajo inyección' },
    { k: 'observacion', h: 'Observaciones', cls: 'min-w-[200px]', render: r => <>{r.ajuste && <Pildora tipo="alerta">AJUSTE {r.ajuste}</Pildora>} {r.observacion}</> },
    { k: 'registro', h: 'Registró' }
  ]

  return (
    <div className="space-y-3">
      <h3 className="font-extrabold text-industrial-navy text-sm">Historial de movimientos</h3>
      <div className="tarjeta p-3 space-y-2">
        <div className="flex flex-wrap items-center gap-2 text-xs">
          <b><i className="fa-regular fa-calendar mr-1" />Fechas</b>
          <label className="text-slate-500">Desde <input type="date" className="border border-slate-200 rounded-lg px-2 py-1" value={f.desde} onChange={e => setF((x: typeof FILTROS0) => ({ ...x, desde: e.target.value, per: '' }))} /></label>
          <label className="text-slate-500">Hasta <input type="date" className="border border-slate-200 rounded-lg px-2 py-1" value={f.hasta} onChange={e => setF((x: typeof FILTROS0) => ({ ...x, hasta: e.target.value, per: '' }))} /></label>
          <ChipsFiltro opciones={PERIODOS} valor={f.per} onChange={k => { const [a, z] = periodo(k); setLimite(300); setF((x: typeof FILTROS0) => ({ ...x, desde: a, hasta: z, per: k })) }} />
        </div>
        <div className="flex flex-wrap items-center gap-2">
          <input className="campo-texto max-w-xs" placeholder="Buscar artículo, proveedor, S3, observación…" value={texto} onChange={e => setTexto(e.target.value)} />
          <input className="campo-texto w-28" placeholder="Móvil" list="dlMoviles" value={f.movil} onChange={e => poner('movil', e.target.value.trim())} />
          <input className="campo-texto w-24" placeholder="OT" value={f.ot} onChange={e => poner('ot', e.target.value.trim())} />
          <select className="campo-texto w-auto" value={f.registro} onChange={e => poner('registro', e.target.value)}>
            <option value="">Registrado por: todos</option>{registros.map(u => <option key={u}>{u}</option>)}
          </select>
          {nf > 0 && <button type="button" className="btn-gris ml-auto" onClick={() => { setTexto(''); setLimite(300); setF(FILTROS0) }}>✕ Quitar filtros ({nf})</button>}
        </div>
        <div className="flex flex-wrap gap-3">
          <ChipsFiltro opciones={[['', 'Todos'], ['CONTABLE', 'Contables'], ['EXTRACONTABLE', 'Extracontables']]} valor={f.tipo} onChange={v => poner('tipo', v)} />
          <ChipsFiltro opciones={[['', 'E + S'], ['E', 'Entradas'], ['S', 'Salidas']]} valor={f.dir} onChange={v => poner('dir', v)} />
          <ChipsFiltro opciones={[['', 'Con y sin S3'], ['1', 'Salidas contables sin S3']]} valor={f.s3} onChange={v => poner('s3', v)} />
          <ChipsFiltro opciones={[['', 'Con ajustes'], ['0', 'Sin ajustes'], ['1', 'Solo ajustes']]} valor={f.aj} onChange={v => poner('aj', v)} />
        </div>
      </div>
      {error && <Aviso tipo="mal">{error}</Aviso>}
      {res && (
        <p className="text-xs text-slate-500 text-right">
          {(f.desde || f.hasta) && <>{f.desde ? fD(f.desde) : 'inicio'} → {f.hasta ? fD(f.hasta) : 'hoy'} · </>}
          {fN(res.total, 0)} líneas · Σ entradas <b className="text-emerald-600">{fN(res.entradas)}</b> · Σ salidas <b className="text-industrial-red">{fN(res.salidas)}</b>
          {costos && res.valor_salidas !== null && <> · valor salidas contables <b>{fM(res.valor_salidas)}</b></>} · clic en una fila para editarla
        </p>
      )}
      {res && <TablaKardex cols={cols} filas={res.filas} onClic={onAbrir} limiteInicial={100000} />}
      {res && res.total > res.filas.length && (
        <div className="text-center"><button type="button" className="btn-gris" onClick={() => setLimite(l => l + 500)}>Ver más ({fN(res.total - res.filas.length, 0)} restantes)</button></div>
      )}
    </div>
  )
}

// ====================================================================== Formulario de un movimiento
function FormMovimiento({ mov, dirInicial, buscar, listas, puede, onCerrar, onGuardado }: {
  mov: Movimiento | null; dirInicial: 'E' | 'S'; buscar: (t: string) => SaldoArticulo | null; listas: Listas; puede: boolean; onCerrar: () => void; onGuardado: () => void
}) {
  const toast = useToast()
  const msg = useMensaje()
  const [dir, setDir] = useState<'E' | 'S'>(dirInicial)
  const [claveOk, setClaveOk] = useState(!mov?.ajuste)
  const [clave, setClave] = useState('')
  const [v, setV] = useState<Record<string, string>>((): Record<string, string> => mov ? {
    cod: mov.codigo || mov.articulo, fecha: mov.fecha, cant: String(Number(mov.entrada) || Number(mov.salida) || ''), ot: mov.ot_referencia || '', movil: mov.movil || '',
    s3: mov.s3 || '', e2: mov.e2 || '', factura: mov.factura || '', proveedor: mov.proveedor || '', observacion: mov.observacion || '', llanta: mov.llanta || '',
    km: mov.km === null ? '' : String(mov.km), motivo_llanta: mov.motivo_llanta || '', kit_embrague: mov.kit_embrague || '', frenos: mov.frenos || '', aceite: mov.aceite || '', inyeccion: mov.inyeccion || ''
  } : { fecha: hoyISO() } as Record<string, string>)
  const [ocupado, setOcupado] = useState(false)
  const it = v.cod ? buscar(v.cod) : null
  const set = (k: string) => (e: React.ChangeEvent<HTMLInputElement | HTMLSelectElement | HTMLTextAreaElement>) => setV({ ...v, [k]: e.target.value })
  const deOT = mov?.origen === 'ot'
  const editable = puede && !mov?.anulado && claveOk && !deOT
  const editableDoc = puede && !mov?.anulado && claveOk

  async function guardar(otro: boolean) {
    msg.limpiar()
    if (!it) { msg.mal('Seleccione el artículo (código o nombre exacto).'); return }
    const cant = pNum(v.cant)
    if (!cant || cant <= 0) { msg.mal('Ingrese una cantidad mayor a 0.'); return }
    if (!v.fecha) { msg.mal('Ingrese la fecha.'); return }
    let km: number | null = null
    if (v.km?.trim()) { km = pNum(v.km); if (km === null) { msg.mal('Kilometraje no válido.'); return } }
    if (dir === 'S' && !v.ot?.trim() && !v.observacion?.trim() && !mov?.orden_trabajo_id) { msg.mal('Una salida sin OT necesita el motivo en Observaciones.'); return }
    if (deOT && mov) {
      setOcupado(true)
      try { await guardarMovimiento(mov.id, { s3: v.s3?.trim(), e2: v.e2?.trim(), factura: v.factura?.trim() }); toast('Movimiento guardado', 'S3 / E2 actualizados'); onGuardado(); onCerrar() }
      catch (e) { msg.mal((e as Error).message) } finally { setOcupado(false) }
      return
    }
    setOcupado(true)
    try {
      await guardarMovimiento(mov?.id || null, {
        fecha: v.fecha, articulo_id: it.id, entrada: dir === 'E' ? cant : 0, salida: dir === 'S' ? cant : 0, ot_referencia: v.ot?.trim(), movil: v.movil?.trim(),
        s3: v.s3?.trim(), e2: v.e2?.trim(), factura: v.factura?.trim(), proveedor: v.proveedor?.trim(), observacion: v.observacion?.trim(), llanta: v.llanta?.trim(), km,
        motivo_llanta: v.motivo_llanta, kit_embrague: v.kit_embrague, frenos: v.frenos, aceite: v.aceite, inyeccion: v.inyeccion
      })
      const s = ok(await supabase.from('v_saldos_articulo').select('saldo').eq('id', it.id).single()) as { saldo: number }
      toast('Movimiento guardado', `Saldo actual ${fN(s.saldo)}${Number(s.saldo) < 0 ? ' ⚠ NEGATIVO' : ''}`, Number(s.saldo) < 0 ? 'alerta' : 'ok')
      onGuardado()
      if (otro) setV({ fecha: v.fecha, ot: v.ot, movil: v.movil, s3: v.s3, factura: v.factura, proveedor: v.proveedor, e2: v.e2 })
      else onCerrar()
    } catch (e) { msg.mal((e as Error).message) } finally { setOcupado(false) }
  }

  async function probarClave() {
    try { if (await verificarClave(clave)) setClaveOk(true); else msg.mal('Clave incorrecta.') } catch (e) { msg.mal((e as Error).message) }
  }

  const campo = (k: string, h: string, extra: Record<string, unknown> = {}) => (
    <Campo etiqueta={h}><input className="campo-texto" value={v[k] || ''} onChange={set(k)} disabled={!(['s3', 'e2', 'factura'].includes(k) ? editableDoc : editable)} {...extra} /></Campo>
  )
  const lista = (k: string, h: string) => (
    <Campo etiqueta={h}><select className="campo-texto" value={v[k] || ''} onChange={set(k)} disabled={!editable}>
      <option value="" />{(listas[k] || []).map(o => <option key={o}>{o}</option>)}{v[k] && !(listas[k] || []).includes(v[k]) && <option>{v[k]}</option>}
    </select></Campo>
  )

  return (
    <Modal titulo={mov ? 'Editar movimiento' : 'Nuevo movimiento'} icono="fa-arrow-right-arrow-left" onCerrar={onCerrar} ancho="max-w-3xl"
      pie={<>
        {mov && puede && !mov.anulado && claveOk && !deOT && <BotonAnular onAnular={async m => { await anularMovimiento(mov.id, m); toast('Movimiento anulado'); onGuardado(); onCerrar() }} />}
        <span className="flex-1" />
        {!mov && editable && <button type="button" className="btn-gris" disabled={ocupado} onClick={() => void guardar(true)}>Guardar y registrar otro</button>}
        {editableDoc && <button type="button" className="btn-rojo" disabled={ocupado} onClick={() => void guardar(false)}><i className="fa-solid fa-floppy-disk" />Guardar</button>}
      </>}>
      {mov?.anulado && <Aviso tipo="alerta">Movimiento anulado: {mov.anulado_motivo}</Aviso>}
      {deOT && !mov?.anulado && <Aviso tipo="info">Este movimiento es un despacho a la <b>{mov?.ot_numero || mov?.ot_referencia}</b>. La cantidad, el artículo y la anulación se corrigen desde la OT (segmento Repuestos). Aquí solo se completan el S3, el E2 y la factura.</Aviso>}
      {mov?.ajuste && !claveOk && (
        <div className="space-y-2">
          <Aviso tipo="alerta">Este movimiento es un ajuste de saldo aprobado. Modificarlo requiere la clave de aprobación.</Aviso>
          <div className="flex gap-2"><input type="password" className="campo-texto" placeholder="Clave de aprobación" value={clave} onChange={e => setClave(e.target.value)} onKeyDown={e => e.key === 'Enter' && void probarClave()} />
            <button type="button" className="btn-marino" onClick={() => void probarClave()}>Aprobar</button></div>
        </div>
      )}
      <div className="flex gap-2">
        <button type="button" disabled={!editable} onClick={() => setDir('E')} className={'flex-1 py-2 rounded-xl font-bold border ' + (dir === 'E' ? 'bg-emerald-600 text-white border-emerald-600' : 'bg-white text-slate-500 border-slate-200')}>⬇ ENTRADA</button>
        <button type="button" disabled={!editable} onClick={() => setDir('S')} className={'flex-1 py-2 rounded-xl font-bold border ' + (dir === 'S' ? 'bg-industrial-red text-white border-industrial-red' : 'bg-white text-slate-500 border-slate-200')}>⬆ SALIDA</button>
      </div>
      <div className="grid grid-cols-2 md:grid-cols-3 gap-3">
        <div className="col-span-2">
          <Campo etiqueta="Artículo (código o nombre)" ayuda={it ? <span>{it.nombre} · <PildoraTipo tipo={it.tipo} /> · saldo <b className={it.saldo < 0 ? 'text-industrial-red' : ''}>{fN(it.saldo)}</b></span> : v.cod ? <span className="text-industrial-red">No existe en el kardex</span> : undefined}>
            <input className="campo-texto" list="dlArticulos" value={v.cod || ''} onChange={set('cod')} disabled={!editable} autoFocus={!mov} />
          </Campo>
        </div>
        {campo('cant', 'Cantidad', { inputMode: 'decimal' })}
        {campo('fecha', 'Fecha', { type: 'date' })}
        {campo('ot', 'OT / referencia')}
        {campo('movil', 'Móvil', { list: 'dlMoviles' })}
        {campo('s3', 'S3 (n.º egreso sistema)')}
        {campo('e2', 'E2 (n.º ingreso sistema)')}
        {campo('factura', '# Fact / G. rem / etc')}
        {campo('proveedor', 'Proveedor', { list: 'dlProveedores' })}
        <div className="col-span-2 md:col-span-3"><Campo etiqueta="Observaciones (motivo si es salida sin OT)"><textarea className="campo-texto" rows={2} value={v.observacion || ''} onChange={set('observacion')} disabled={!editable} /></Campo></div>
      </div>
      <p className="text-[11px] font-black uppercase tracking-wide text-slate-400 pt-1">Cambio de componente (si aplica) — alimenta Preventivos</p>
      <div className="grid grid-cols-2 md:grid-cols-3 gap-3">
        {campo('llanta', 'Descripción llanta', { list: 'dlLlantas' })}
        {campo('km', 'Kilometraje móvil', { inputMode: 'decimal' })}
        {lista('motivo_llanta', 'Motivo cambio llanta')}
        {lista('kit_embrague', 'Cambio kit de embrague')}
        {lista('frenos', 'Cambio de frenos')}
        {lista('aceite', 'Cambio de aceite')}
        {lista('inyeccion', 'Trabajo de inyección')}
      </div>
      {mov && <p className="text-[11px] text-slate-400">Registrado/modificado por {mov.registro || '—'}{mov.id_kardex && ` · importado del kardex (${mov.id_kardex})`}</p>}
      {msg.vista}
    </Modal>
  )
}
