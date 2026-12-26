// 112: Inventarios → Saldo actual → vista Visual. Fluidos como tanques que se llenan y vacían con los movimientos;
// filtros, baterías y motores de arranque como dibujos con su stock debajo.
import { useEffect, useMemo, useRef, useState } from 'react'
import { fM, fN, norm, type SaldoArticulo } from '../lib/inventario'
import { cadaVisible } from '../lib/visible'
import {
  CATEGORIAS, SUBTIPOS, clasificacion, colorDe, guardarVisual, leerVisual, nombreSubtipo, saldosDe,
  type Categoria, type Clasificacion, type FilaVisual
} from '../lib/inventarioVisual'
import { Aviso, Modal, useToast } from './ui'

type Item = SaldoArticulo & { c: Clasificacion & { categoria: Categoria } }

// ------------------------------------------------------------------ dibujos
function Tanque({ pct, color, minimo }: { pct: number | null; color: string; minimo: number | null }) {
  const p = Math.max(0, Math.min(1, pct ?? 0))
  const H = 120, Y = 22
  return (
    <svg viewBox="0 0 120 160" className="w-28 h-36" aria-hidden>
      <defs><clipPath id={'cuerpo'}><rect x="18" y={Y} width="84" height={H} rx="10" /></clipPath></defs>
      <rect x="18" y={Y} width="84" height={H} rx="10" fill="#f1f5f9" stroke="#94a3b8" strokeWidth="3" />
      <g clipPath="url(#cuerpo)">
        <g style={{ transform: `scaleY(${p})`, transformOrigin: `60px ${Y + H}px`, transition: 'transform 1.2s ease-in-out' }}>
          <rect x="18" y={Y} width="84" height={H} fill={color} opacity="0.9" />
          <rect x="18" y={Y} width="84" height="5" fill="#fff" opacity="0.35" />
        </g>
      </g>
      {[0.25, 0.5, 0.75].map(t => <line key={t} x1="18" x2="28" y1={Y + H * (1 - t)} y2={Y + H * (1 - t)} stroke="#64748b" strokeWidth="1.5" />)}
      {minimo != null && minimo > 0 && minimo < 1 && <line x1="18" x2="102" y1={Y + H * (1 - minimo)} y2={Y + H * (1 - minimo)} stroke="#dc2626" strokeWidth="2" strokeDasharray="5 4" />}
      <rect x="48" y="10" width="24" height="12" rx="3" fill="#64748b" />
      <rect x="30" y={Y + H} width="10" height="14" fill="#64748b" /><rect x="80" y={Y + H} width="10" height="14" fill="#64748b" />
      <rect x="18" y={Y} width="84" height={H} rx="10" fill="none" stroke="#475569" strokeWidth="3" />
    </svg>
  )
}
function Filtro({ color }: { color: string }) {
  return (
    <svg viewBox="0 0 100 120" className="w-20 h-24" aria-hidden>
      <rect x="22" y="8" width="56" height="12" rx="3" fill="#475569" />
      <circle cx="50" cy="14" r="4" fill="#cbd5e1" />
      <rect x="18" y="18" width="64" height="94" rx="10" fill={color} />
      {[0, 1, 2, 3, 4, 5].map(i => <line key={i} x1={26 + i * 10} x2={26 + i * 10} y1="22" y2="34" stroke="#000" strokeOpacity="0.25" strokeWidth="3" />)}
      <rect x="18" y="48" width="64" height="30" fill="#fff" opacity="0.85" />
      <rect x="18" y="18" width="64" height="94" rx="10" fill="none" stroke="#1e293b" strokeOpacity="0.4" strokeWidth="2" />
      <rect x="26" y="56" width="48" height="4" rx="2" fill={color} opacity="0.7" /><rect x="32" y="65" width="36" height="4" rx="2" fill={color} opacity="0.5" />
    </svg>
  )
}
function Bateria() {
  return (
    <svg viewBox="0 0 120 100" className="w-24 h-20" aria-hidden>
      <rect x="24" y="10" width="16" height="12" rx="2" fill="#dc2626" /><rect x="80" y="10" width="16" height="12" rx="2" fill="#334155" />
      <rect x="10" y="20" width="100" height="70" rx="8" fill="#1f2937" />
      <rect x="10" y="20" width="100" height="16" rx="8" fill="#374151" />
      <text x="32" y="66" fontSize="26" fontWeight="bold" fill="#f87171" textAnchor="middle">+</text>
      <text x="88" y="66" fontSize="26" fontWeight="bold" fill="#cbd5e1" textAnchor="middle">−</text>
      <rect x="48" y="50" width="24" height="24" rx="3" fill="#facc15" /><path d="M62 53 L54 63 H60 L57 71 L66 60 H60 Z" fill="#1f2937" />
    </svg>
  )
}
function Arranque() {
  return (
    <svg viewBox="0 0 140 100" className="w-28 h-20" aria-hidden>
      <rect x="34" y="12" width="70" height="26" rx="12" fill="#94a3b8" stroke="#475569" strokeWidth="2" />
      <rect x="28" y="36" width="90" height="46" rx="20" fill="#64748b" stroke="#334155" strokeWidth="2" />
      {[0, 1, 2, 3].map(i => <line key={i} x1={58 + i * 12} x2={58 + i * 12} y1="40" y2="78" stroke="#334155" strokeWidth="2" />)}
      <rect x="10" y="50" width="20" height="18" rx="3" fill="#475569" />
      <circle cx="12" cy="59" r="11" fill="none" stroke="#1e293b" strokeWidth="5" strokeDasharray="3 3" />
      <circle cx="12" cy="59" r="5" fill="#1e293b" />
      <circle cx="124" cy="59" r="5" fill="#334155" />
    </svg>
  )
}

// ------------------------------------------------------------------ tarjeta de un artículo
function Tarjeta({ it, saldo, cambio, costos, onAbrir, onCapacidad }: {
  it: Item; saldo: number; cambio?: number; costos: boolean; onAbrir: () => void; onCapacidad: () => void
}) {
  const color = colorDe(it.c.categoria, it.c.subtipo)
  const cap = it.c.capacidad ?? (it.maximo && it.maximo > 0 ? Number(it.maximo) : null)
  const bajo = it.minimo != null && Number(it.minimo) > 0 && saldo < Number(it.minimo)
  const tono = saldo <= 0 ? 'border-red-300 bg-red-50' : bajo ? 'border-amber-300 bg-amber-50' : 'border-slate-200 bg-white'
  const unidad = it.c.unidad || ''
  return (
    <div className={`w-[9.5rem] rounded-2xl border p-3 flex flex-col items-center text-center relative ${tono}`} data-visual-item={it.id}>
      {cambio != null && cambio !== 0 && (
        <span className={`absolute top-2 right-2 text-[11px] font-extrabold px-1.5 rounded-full ${cambio > 0 ? 'bg-emerald-100 text-emerald-700' : 'bg-red-100 text-red-700'}`} data-cambio>
          {cambio > 0 ? '▲ +' : '▼ '}{fN(cambio)}
        </span>
      )}
      <button type="button" onClick={onAbrir} className="flex flex-col items-center w-full" title="Ver kardex del artículo">
        {it.c.categoria === 'fluido' ? <Tanque pct={cap ? saldo / cap : null} color={color} minimo={cap && it.minimo ? Number(it.minimo) / cap : null} />
          : it.c.categoria === 'filtro' ? <Filtro color={color} /> : it.c.categoria === 'bateria' ? <Bateria /> : <Arranque />}
        <div className={`text-2xl font-extrabold leading-none mt-1 ${saldo <= 0 ? 'text-industrial-red' : bajo ? 'text-amber-600' : 'text-industrial-navy'}`} data-stock>
          {fN(saldo)}{unidad && <span className="text-xs font-bold ml-1">{unidad}</span>}
        </div>
        {it.c.categoria === 'fluido' && (cap
          ? <div className="text-[11px] text-slate-500">de {fN(cap)} {unidad} · <b>{fN(Math.max(0, saldo) / cap * 100, 0)} %</b>{!it.c.capacidad && ' (máx. kardex)'}</div>
          : <div className="text-[11px] text-amber-700">sin capacidad del tanque</div>)}
        <div className="text-xs font-bold text-slate-700 mt-1 line-clamp-2 min-h-[2rem]">{it.nombre}</div>
        <div className="text-[11px] text-slate-400">{it.codigo || 's/c'}{costos && it.costo ? ` · ${fM(Math.max(0, saldo) * Number(it.costo))}` : ''}</div>
      </button>
      {saldo <= 0 ? <span className="text-[10px] font-bold text-industrial-red mt-1">SIN STOCK</span> : bajo ? <span className="text-[10px] font-bold text-amber-700 mt-1">BAJO MÍNIMO ({fN(Number(it.minimo))})</span> : null}
      {it.c.categoria === 'fluido' && <button type="button" className="text-[11px] text-industrial-blue font-bold hover:underline mt-1" onClick={onCapacidad} data-capacidad>
        <i className="fa-solid fa-ruler-vertical mr-1" />{it.c.capacidad ? 'Cambiar capacidad' : 'Poner capacidad'}</button>}
    </div>
  )
}

// ------------------------------------------------------------------ pantalla
export default function InventarioVisual({ saldos, q, costos, onAbrir }: { saldos: SaldoArticulo[]; q: string; costos: boolean; onAbrir: (id: string) => void }) {
  const [guardadas, setGuardadas] = useState<Map<string, FilaVisual> | null>(null)
  const [error, setError] = useState('')
  const [fresco, setFresco] = useState<Map<string, number>>(new Map())
  const [cambios, setCambios] = useState<Map<string, number>>(new Map())
  const [cat, setCat] = useState<Categoria | ''>('')
  const [editar, setEditar] = useState<SaldoArticulo | null>(null)
  const [clasificar, setClasificar] = useState(false)
  const anterior = useRef<Map<string, number>>(new Map())

  const cargarGuardadas = () => leerVisual().then(setGuardadas).catch(e => setError((e as Error).message))
  useEffect(() => { void cargarGuardadas() }, [])

  const items: Item[] = useMemo(() => {
    if (!guardadas) return []
    const out: Item[] = []
    for (const a of saldos) {
      if (a.inhabilitado) continue
      const c = clasificacion(a, guardadas)
      if (c && c.categoria !== 'ninguno') out.push({ ...a, c: c as Item['c'] })
    }
    return out.sort((a, b) => a.nombre.localeCompare(b.nombre))
  }, [saldos, guardadas])
  const saldoDe = (it: Item) => fresco.get(it.id) ?? it.saldo

  // Saldos al día: cada 30 s (solo con la pantalla a la vista) se leen los saldos de estos artículos
  const ids = useMemo(() => items.map(i => i.id), [items])
  useEffect(() => {
    if (!ids.length) return
    const base = new Map(items.map(i => [i.id, i.saldo]))
    for (const [k, v] of base) if (!anterior.current.has(k)) anterior.current.set(k, v)
    const leer = () => saldosDe(ids).then(m => {
      const dif = new Map<string, number>()
      for (const [k, v] of m) { const a = anterior.current.get(k); if (a != null && Math.abs(v - a) > 0.0005) dif.set(k, Math.round((v - a) * 1000) / 1000); anterior.current.set(k, v) }
      setFresco(m)
      if (dif.size) { setCambios(c => new Map([...c, ...dif])); setTimeout(() => setCambios(c => { const n = new Map(c); for (const k of dif.keys()) n.delete(k); return n }), 15000) }
    }).catch(() => undefined)
    return cadaVisible(leer, 30000)
  }, [ids.join(',')])

  if (error) return <Aviso tipo="mal">{error}</Aviso>
  if (!guardadas) return <div className="text-sm text-slate-500"><i className="fa-solid fa-spinner fa-spin mr-2" />Cargando…</div>
  const t = norm(q)
  const vis = items.filter(i => (!cat || i.c.categoria === cat) && (!t || norm(`${i.codigo || ''} ${i.nombre}`).includes(t)))

  return (
    <div className="space-y-5" data-inventario-visual>
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-2">
        {CATEGORIAS.map(c => {
          const de = items.filter(i => i.c.categoria === c.k)
          const valor = de.reduce((s, i) => s + Math.max(0, saldoDe(i)) * Number(i.costo || 0), 0)
          const sin = de.filter(i => saldoDe(i) <= 0).length
          return (
            <button key={c.k} type="button" onClick={() => setCat(cat === c.k ? '' : c.k)} data-cat={c.k}
              className={`tarjeta p-3 text-left transition ${cat === c.k ? 'ring-2 ring-industrial-blue' : 'hover:border-slate-400'}`}>
              <div className="text-xs font-bold text-slate-500 uppercase"><i className={`fa-solid ${c.icono} mr-1`} />{c.n}</div>
              <div className="text-xl font-extrabold text-industrial-navy">{de.length} <span className="text-xs font-bold text-slate-500">artículos</span></div>
              <div className="text-[11px] text-slate-500">{sin ? <span className="text-industrial-red font-bold">{sin} sin stock</span> : 'todos con stock'}{costos && valor > 0 ? ` · ${fM(valor)}` : ''}</div>
            </button>
          )
        })}
      </div>
      <div className="flex flex-wrap items-center gap-2 text-xs text-slate-500">
        <span><i className="fa-solid fa-circle-info mr-1" />Se actualiza solo cada 30 segundos: los tanques suben con los ingresos y bajan con las salidas. Toque un dibujo para ver su kardex.</span>
        <button type="button" className="btn-gris ml-auto" onClick={() => setClasificar(true)} data-clasificar><i className="fa-solid fa-tags" />Clasificar artículos</button>
      </div>

      {CATEGORIAS.filter(c => !cat || c.k === cat).map(c => {
        const de = vis.filter(i => i.c.categoria === c.k)
        if (!de.length) return null
        const grupos = SUBTIPOS[c.k].map(s => ({ s, its: de.filter(i => (i.c.subtipo || SUBTIPOS[c.k][SUBTIPOS[c.k].length - 1].k) === s.k || (!SUBTIPOS[c.k].some(x => x.k === i.c.subtipo) && s === SUBTIPOS[c.k][SUBTIPOS[c.k].length - 1])) })).filter(g => g.its.length)
        return (
          <section key={c.k} className="space-y-2" data-seccion={c.k}>
            <h3 className="font-extrabold text-industrial-navy"><i className={`fa-solid ${c.icono} mr-2 text-slate-400`} />{c.n}</h3>
            <div className="flex flex-wrap gap-x-6 gap-y-4">
            {grupos.map(g => (
              <div key={g.s.k} data-grupo={g.s.k}>
                {grupos.length > 1 || c.k === 'fluido' || c.k === 'filtro' ? <div className="text-xs font-bold text-slate-500 uppercase mb-1 flex items-center gap-2">
                  <span className="w-3 h-3 rounded-full inline-block" style={{ background: g.s.color }} />{g.s.n} · {g.its.length}
                  {c.k === 'filtro' && <span className="normal-case font-normal">· {fN(g.its.reduce((s, i) => s + Math.max(0, saldoDe(i)), 0))} en stock</span>}
                </div> : null}
                <div className="flex flex-wrap gap-2">
                  {g.its.map(i => <Tarjeta key={i.id} it={i} saldo={saldoDe(i)} cambio={cambios.get(i.id)} costos={costos} onAbrir={() => onAbrir(i.id)} onCapacidad={() => setEditar(i)} />)}
                </div>
              </div>
            ))}
            </div>
          </section>
        )
      })}
      {!vis.length && <Aviso tipo="info">No hay artículos {cat ? 'de esa categoría ' : ''}{t ? 'con esa búsqueda' : 'clasificados'}. Use «Clasificar artículos» para marcar fluidos, filtros, baterías y motores de arranque.</Aviso>}

      {clasificar && <ModalLista saldos={saldos} guardadas={guardadas} onCerrar={() => { setClasificar(false); void cargarGuardadas() }} onEditar={a => setEditar(a)} />}
      {editar && <ModalClasificar a={editar} guardadas={guardadas} onCerrar={() => setEditar(null)} onListo={() => { setEditar(null); void cargarGuardadas() }} />}
    </div>
  )
}

// ------------------------------------------------------------------ corregir la clasificación de un artículo
function ModalClasificar({ a, guardadas, onCerrar, onListo }: { a: SaldoArticulo; guardadas: Map<string, FilaVisual>; onCerrar: () => void; onListo: () => void }) {
  const actual = clasificacion(a, guardadas)
  const [categoria, setCategoria] = useState<string>(actual?.categoria || 'ninguno')
  const [subtipo, setSubtipo] = useState<string>(actual?.subtipo || '')
  const [capacidad, setCapacidad] = useState(actual?.capacidad != null ? String(actual.capacidad) : '')
  const [unidad, setUnidad] = useState(actual?.unidad || '')
  const [ocupado, setOcupado] = useState(false)
  const toast = useToast()
  const subs = categoria !== 'ninguno' ? SUBTIPOS[categoria as Categoria] : []
  const guardar = async () => {
    const cap = capacidad.trim() ? Number(capacidad.replace(',', '.')) : null
    if (cap != null && !(cap > 0)) { toast('Capacidad no válida', 'Escriba un número mayor que 0 o déjela vacía.', 'alerta'); return }
    setOcupado(true)
    try {
      await guardarVisual({ articulo_id: a.id, categoria: categoria as FilaVisual['categoria'], subtipo: categoria === 'ninguno' ? null : subtipo || subs[0]?.k || null,
        capacidad: categoria === 'fluido' ? cap : null, unidad: categoria === 'fluido' ? (unidad.trim() || null) : null })
      toast('Guardado', a.nombre); onListo()
    } catch (e) { toast('No se pudo guardar', (e as Error).message, 'alerta') } finally { setOcupado(false) }
  }
  return (
    <Modal titulo="Clasificar artículo" icono="fa-tags" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-azul" disabled={ocupado} onClick={() => void guardar()} data-guardar-visual>Guardar</button></>}>
      <div className="space-y-3 text-sm" data-modal-clasificar>
        <div><b>{a.nombre}</b><div className="text-xs text-slate-500">{a.codigo || 's/c'} · saldo {fN(a.saldo)}</div></div>
        <label className="block"><span className="etiqueta">Se muestra como</span>
          <select className="campo-texto" value={categoria} onChange={e => { setCategoria(e.target.value); setSubtipo('') }} data-categoria>
            {CATEGORIAS.map(c => <option key={c.k} value={c.k}>{c.n.replace(/s$/, '').replace('Motores', 'Motor')}</option>)}
            <option value="ninguno">No mostrar en la vista visual</option>
          </select></label>
        {subs.length > 1 && <label className="block"><span className="etiqueta">Tipo</span>
          <select className="campo-texto" value={subtipo || subs[0].k} onChange={e => setSubtipo(e.target.value)} data-subtipo>
            {subs.map(s => <option key={s.k} value={s.k}>{s.n}</option>)}
          </select></label>}
        {categoria === 'fluido' && <div className="grid grid-cols-2 gap-2">
          <label className="block"><span className="etiqueta">Capacidad real del tanque</span>
            <input className="campo-texto" inputMode="decimal" value={capacidad} onChange={e => setCapacidad(e.target.value)} placeholder="ej. 500" data-cap /></label>
          <label className="block"><span className="etiqueta">Unidad (como en el kardex)</span>
            <input className="campo-texto" value={unidad} onChange={e => setUnidad(e.target.value)} placeholder="GL, LT, CANECA…" /></label>
          <p className="col-span-2 text-xs text-slate-500">Escriba cuánto cabe de verdad en el tanque, en la misma unidad en que el kardex lleva este artículo. Si la deja vacía se usa el máximo del kardex.</p>
        </div>}
      </div>
    </Modal>
  )
}

// ------------------------------------------------------------------ lista para clasificar varios
function ModalLista({ saldos, guardadas, onCerrar, onEditar }: { saldos: SaldoArticulo[]; guardadas: Map<string, FilaVisual>; onCerrar: () => void; onEditar: (a: SaldoArticulo) => void }) {
  const [q, setQ] = useState('')
  const [solo, setSolo] = useState<'todos' | 'clasificados' | 'sin'>('clasificados')
  const t = norm(q)
  const filas = saldos.filter(a => !a.inhabilitado).map(a => ({ a, c: clasificacion(a, guardadas) }))
    .filter(x => (solo === 'todos' || (solo === 'clasificados' ? x.c && x.c.categoria !== 'ninguno' : !x.c || x.c.categoria === 'ninguno')) && (!t || norm(`${x.a.codigo || ''} ${x.a.nombre}`).includes(t)))
  return (
    <Modal titulo="Clasificar artículos" icono="fa-tags" ancho="max-w-3xl" onCerrar={onCerrar} pie={<button type="button" className="btn-gris" onClick={onCerrar}>Cerrar</button>}>
      <div className="space-y-3" data-lista-clasificar>
        <p className="text-xs text-slate-500">El sistema clasifica solo por el nombre (empieza con FILTRO, BATERIA, MOTOR DE ARRANQUE, ACEITE, REFRIGERANTE, LIQUIDO DE FRENOS…). Corrija los que estén mal, agregue los que falten o quite los que no deben salir.</p>
        <div className="flex flex-wrap gap-2 items-center">
          <input className="campo-texto max-w-xs" placeholder="Buscar código o artículo…" value={q} onChange={e => setQ(e.target.value)} data-buscar-clasificar />
          <select className="campo-texto w-auto" value={solo} onChange={e => setSolo(e.target.value as typeof solo)}>
            <option value="clasificados">Los que se muestran</option><option value="sin">Los que no se muestran</option><option value="todos">Todos</option>
          </select>
          <span className="text-xs text-slate-500 ml-auto">{filas.length} artículos</span>
        </div>
        <div className="max-h-[55vh] overflow-y-auto border border-slate-200 rounded-xl">
          <table className="w-full text-xs">
            <thead className="bg-slate-50 text-slate-500 uppercase sticky top-0"><tr><th className="text-left p-2">Artículo</th><th className="text-left p-2">Se muestra como</th><th className="p-2" /></tr></thead>
            <tbody>
              {filas.slice(0, 300).map(({ a, c }) => (
                <tr key={a.id} className="border-t border-slate-100">
                  <td className="p-2"><b>{a.nombre}</b><div className="text-slate-400">{a.codigo || 's/c'} · saldo {fN(a.saldo)}</div></td>
                  <td className="p-2">{!c || c.categoria === 'ninguno' ? <span className="text-slate-400">No se muestra</span>
                    : <>{nombreSubtipo(c.categoria as Categoria, c.subtipo)}{c.capacidad ? ` · ${fN(c.capacidad)} ${c.unidad || ''}` : ''}</>}
                    {c?.manual ? <span className="ml-1 text-[10px] text-industrial-blue font-bold">corregido</span> : c ? <span className="ml-1 text-[10px] text-slate-400">por nombre</span> : null}</td>
                  <td className="p-2 text-right"><button type="button" className="text-industrial-blue font-bold hover:underline" onClick={() => onEditar(a)} data-editar-visual={a.codigo || a.id}>Cambiar</button></td>
                </tr>
              ))}
            </tbody>
          </table>
          {filas.length > 300 && <div className="p-2 text-xs text-slate-500">Se muestran los primeros 300: use el buscador.</div>}
        </div>
      </div>
    </Modal>
  )
}

