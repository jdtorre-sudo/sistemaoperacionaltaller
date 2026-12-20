/* eslint-disable @typescript-eslint/no-explicit-any */
// Tablero de camiones de la cuadrilla (079): cada unidad es un camioncito con su número, pintado según su estado.
// Verde = con chofer · Blanco = sin chofer, revisada (vigente) · Naranja = hay que revisarla · Rojo = parada · Azul = en taller.
import { useEffect, useMemo, useState } from 'react'
import { Link } from 'react-router-dom'
import { supabase } from '../lib/supabase'
import { rpc } from '../lib/personal'
import { fecha } from '../lib/formato'
import { Cargando, Modal } from './ui'

type R = any
export type ColorCamion = 'naranja' | 'rojo' | 'blanco' | 'azul' | 'verde'
export const COLORES: { k: ColorCamion; n: string; que: string; fondo: string; borde: string; texto: string; chip: string }[] = [
  { k: 'naranja', n: 'Por revisar', que: 'Sin chofer y sin revisión vigente: la cuadrilla debe ir a revisarla.', fondo: '#f97316', borde: '#c2410c', texto: '#ffffff', chip: 'bg-orange-500 text-white border-orange-600' },
  { k: 'rojo', n: 'Parados', que: 'Está en la tabla de parados.', fondo: '#dc2626', borde: '#991b1b', texto: '#ffffff', chip: 'bg-red-600 text-white border-red-700' },
  { k: 'blanco', n: 'Listos sin chofer', que: 'Revisada por la cuadrilla y lista: espera chofer.', fondo: '#ffffff', borde: '#64748b', texto: '#0f172a', chip: 'bg-white text-slate-800 border-slate-400' },
  { k: 'azul', n: 'En taller', que: 'Tiene una OT abierta en el taller.', fondo: '#2563eb', borde: '#1e40af', texto: '#ffffff', chip: 'bg-blue-600 text-white border-blue-700' },
  { k: 'verde', n: 'Trabajando', que: 'Operativa y con chofer asignado.', fondo: '#16a34a', borde: '#166534', texto: '#ffffff', chip: 'bg-green-600 text-white border-green-700' }
]
const DEF = Object.fromEntries(COLORES.map(c => [c.k, c])) as Record<ColorCamion, (typeof COLORES)[number]>

// Camioncito de lado con el número de la unidad en el furgón
export function Camion({ codigo, color, marca }: { codigo: string; color: ColorCamion; marca?: 'revisar' | 'taller' | null }) {
  const c = DEF[color]
  const t = String(codigo)
  const tam = Math.min(21, 52 / Math.max(1, t.length * 0.64))
  return (
    <svg viewBox="0 0 100 62" className="w-full h-auto" role="img" aria-label={`Unidad ${codigo}: ${c.n}`}>
      <rect x="2" y="6" width="62" height="38" rx="4" fill={c.fondo} stroke={c.borde} strokeWidth="2.5" />
      <path d="M66 18 h17 l12 13 v13 h-29 z" fill={c.fondo} stroke={c.borde} strokeWidth="2.5" strokeLinejoin="round" />
      <path d="M70 22 h11 l8 9 h-19 z" fill={color === 'blanco' ? '#e2e8f0' : '#ffffff'} opacity="0.85" />
      <circle cx="20" cy="50" r="8" fill="#1e293b" /><circle cx="20" cy="50" r="3" fill="#cbd5e1" />
      <circle cx="80" cy="50" r="8" fill="#1e293b" /><circle cx="80" cy="50" r="3" fill="#cbd5e1" />
      <text x="33" y="25" textAnchor="middle" dominantBaseline="central" fontSize={tam} fontWeight="900" fill={c.texto} fontFamily="system-ui, sans-serif">{t}</text>
      {marca === 'revisar' && <g><circle cx="90" cy="9" r="8" fill="#f97316" stroke="#ffffff" strokeWidth="2" /><text x="90" y="9.5" textAnchor="middle" dominantBaseline="central" fontSize="11" fontWeight="900" fill="#fff">!</text></g>}
      {marca === 'taller' && <g><circle cx="90" cy="9" r="8" fill="#2563eb" stroke="#ffffff" strokeWidth="2" /><text x="90" y="9.5" textAnchor="middle" dominantBaseline="central" fontSize="9" fontWeight="900" fill="#fff">OT</text></g>}
    </svg>
  )
}

const hoy = () => new Date(new Date().toLocaleString('en-US', { timeZone: 'America/Guayaquil' })).toISOString().slice(0, 10)
const diasEntre = (a: string, b: string) => Math.round((Date.parse(b) - Date.parse(a)) / 86400000)
const porNumero = (a: R, b: R) => String(a.codigo).localeCompare(String(b.codigo), 'es', { numeric: true })

export default function TableroCamiones({ jefe, onRevisar, onArmar, recarga }: {
  jefe: boolean; recarga: number
  onRevisar: (v: { vehiculo_id: string; codigo: string }) => void
  onArmar: (ids: string[]) => void
}) {
  const [filas, setFilas] = useState<R[] | null>(null)
  const [filtro, setFiltro] = useState<ColorCamion | ''>('')
  const [q, setQ] = useState('')
  const [abierto, setAbierto] = useState<R | null>(null)
  const [fuera, setFuera] = useState<R[]>([])
  const [verFuera, setVerFuera] = useState(false)
  const [otra, setOtra] = useState(0)
  useEffect(() => {
    let vivo = true
    ;(async () => {
      try { await rpc('cuadrilla_aplicar_regla_dias', {}) } catch { /* la regla también la corre el reloj de 5 minutos */ }
      const [{ data }, fu] = await Promise.all([supabase.from('v_tablero_cuadrilla').select('*').order('codigo'), supabase.from('v_fuera_cuadrilla').select('*').order('codigo')])
      if (vivo) { setFilas((data || []) as R[]); setFuera((fu.data || []) as R[]) }
    })()
    return () => { vivo = false }
  }, [recarga, otra])
  const cuenta = useMemo(() => { const c: Record<string, number> = {}; (filas || []).forEach(f => { c[f.color] = (c[f.color] || 0) + 1 }); return c }, [filas])
  if (!filas) return <Cargando />
  const t = q.trim().toUpperCase()
  const vis = filas.filter(f => (!filtro || f.color === filtro) && (!t || String(f.codigo).toUpperCase().includes(t) || String(f.placa || '').toUpperCase().includes(t)))
  const porRevisar = filas.filter(f => f.color === 'naranja' || (f.color === 'rojo' && f.parado_origen === 'sin_chofer'))
  const marca = (f: R) => f.color === 'rojo' && f.parado_origen === 'sin_chofer' ? 'revisar' as const : f.color === 'rojo' && f.ot_id ? 'taller' as const : null
  return (
    <div className="space-y-3" data-tablero-camiones>
      <div className="grid grid-cols-3 sm:grid-cols-6 gap-2">
        <button type="button" data-color-filtro="" onClick={() => setFiltro('')}
          className={'rounded-2xl border-2 p-2 text-center ' + (!filtro ? 'border-industrial-navy bg-industrial-navy text-white' : 'border-slate-200 bg-white text-slate-700')}>
          <div className="text-2xl font-black leading-none">{filas.length}</div><div className="text-[11px] font-bold mt-1">Todas</div></button>
        {COLORES.map(c => <button key={c.k} type="button" data-color-filtro={c.k} aria-pressed={filtro === c.k} onClick={() => setFiltro(filtro === c.k ? '' : c.k)}
          className={'rounded-2xl border-2 p-2 text-center ' + c.chip + (filtro === c.k ? ' ring-4 ring-offset-1 ring-industrial-navy' : '')}>
          <div className="text-2xl font-black leading-none" data-cuenta={c.k}>{cuenta[c.k] || 0}</div><div className="text-[11px] font-bold mt-1">{c.n}</div></button>)}
      </div>
      <div className="flex flex-wrap gap-2 items-center">
        <div className="relative flex-1 min-w-[10rem]"><i className="fa-solid fa-magnifying-glass absolute left-3 top-1/2 -translate-y-1/2 text-slate-400" />
          <input className="campo-texto !pl-9 !text-base" inputMode="search" aria-label="Buscar unidad por número o placa" placeholder="Número o placa…" value={q} onChange={e => setQ(e.target.value)} /></div>
        {jefe && porRevisar.length > 0 && <button type="button" className="btn-rojo" data-armar-naranjas onClick={() => onArmar(porRevisar.map(f => f.id))}><i className="fa-solid fa-route" />Armar recorrido con las {porRevisar.length} por revisar</button>}
      </div>
      {filtro && <p className="text-sm text-slate-600"><b>{DEF[filtro].n}:</b> {DEF[filtro].que}</p>}
      {COLORES.filter(c => !filtro || c.k === filtro).map(c => { const g = vis.filter(f => f.color === c.k).sort(porNumero); if (!g.length) return null; return (
        <section key={c.k} className="space-y-2" data-grupo={c.k}>
          <h3 className="flex items-center gap-2 text-sm font-extrabold text-industrial-navy"><span className="inline-block w-4 h-4 rounded border-2" style={{ background: c.fondo, borderColor: c.borde }} />{c.n} ({g.length})</h3>
          <div className="grid grid-cols-3 sm:grid-cols-5 md:grid-cols-7 lg:grid-cols-10 gap-2">
            {g.map(f => <button key={f.id} type="button" data-camion={f.codigo} data-color={f.color} onClick={() => setAbierto(f)}
              className="rounded-xl p-1 hover:bg-slate-100 active:scale-95 transition focus:outline-none focus:ring-2 focus:ring-industrial-navy">
              <Camion codigo={f.codigo} color={f.color} marca={marca(f)} />
              {f.color === 'blanco' && f.vence_revision && <div className="text-[10px] font-bold text-slate-500 leading-tight">quedan {Math.max(0, diasEntre(hoy(), f.vence_revision))} d</div>}
            </button>)}
          </div>
        </section>) })}
      {!vis.length && <p className="text-center text-slate-400 py-6">No hay unidades con ese filtro.</p>}
      {fuera.length > 0 && <div className="pt-2 border-t border-slate-100">
        <button type="button" className="text-xs font-bold text-slate-500 underline" data-ver-fuera onClick={() => setVerFuera(!verFuera)}>Unidades que no son de la empresa, fuera del tablero ({fuera.length})</button>
        {verFuera && <div className="mt-2 grid sm:grid-cols-2 lg:grid-cols-3 gap-1 text-xs" data-lista-fuera>{fuera.map(v => <div key={v.id} className="flex items-center gap-2 border border-slate-200 rounded-lg px-2 py-1" data-fuera={v.codigo}>
          <b>{v.codigo}</b><span className="flex-1 text-slate-500 truncate" title={v.motivo}>{v.motivo}</span>
          {jefe && <button type="button" className="btn-gris !py-0.5 !text-[11px]" onClick={async () => { await rpc('marcar_fuera_cuadrilla', { p_vehiculo: v.id, p_fuera: false }); setOtra(x => x + 1) }}>Volver a poner</button>}</div>)}</div>}
      </div>}
      {abierto && <FichaCamion f={abierto} jefe={jefe} onSacada={() => { setAbierto(null); setOtra(x => x + 1) }} onCerrar={() => setAbierto(null)} onRevisar={() => { setAbierto(null); onRevisar({ vehiculo_id: abierto.id, codigo: abierto.codigo }) }} />}
    </div>
  )
}

function FichaCamion({ f, jefe, onCerrar, onRevisar, onSacada }: { f: R; jefe: boolean; onCerrar: () => void; onRevisar: () => void; onSacada: () => void }) {
  const [sacar, setSacar] = useState(false)
  const [motivo, setMotivo] = useState('No es de la empresa')
  const [error, setError] = useState('')
  const c = DEF[f.color as ColorCamion]
  const sinChofer = f.color === 'rojo' && f.parado_origen === 'sin_chofer'
  const puedeRevisar = f.color === 'naranja' || f.color === 'blanco' || sinChofer
  const quedan = f.vence_revision ? diasEntre(hoy(), f.vence_revision) : null
  const consejo = f.color === 'naranja' ? 'Vaya a revisarla con la cuadrilla y toque «Revisar ahora».'
    : sinChofer ? 'Entró a parados porque pasaron los días sin chofer. Revísela otra vez: si queda lista, sale sola de parados.'
    : f.color === 'blanco' ? `Lista para asignar. ${quedan !== null ? (quedan > 0 ? `Si no recibe chofer hasta el ${fecha(f.vence_revision)} (${quedan} día(s)), pasa sola a parados.` : 'Hoy es su último día: si no recibe chofer, mañana pasa a parados.') : ''}`
    : f.color === 'rojo' ? 'La maneja el supervisor en la tabla de parados.'
    : f.color === 'azul' ? 'Está en el taller. Cuando entreguen la OT vuelve a su color.'
    : 'Todo bien: trabajando con su chofer.'
  return (
    <Modal titulo={<span className="flex items-center gap-2">Unidad {f.codigo}</span>} icono="fa-truck" onCerrar={onCerrar}
      pie={<><Link className="btn-gris" to={`/flota/${f.id}`}><i className="fa-solid fa-id-card" />Ver ficha</Link>
        {f.ot_id && <Link className="btn-gris" to={`/ot/${f.ot_id}`}><i className="fa-solid fa-wrench" />Ver OT</Link>}
        {puedeRevisar && <button type="button" className="btn-rojo" data-revisar-ahora onClick={onRevisar}><i className="fa-solid fa-clipboard-check" />Revisar ahora</button>}</>}>
      <div className="flex items-center gap-3" data-ficha-camion={f.codigo}>
        <div className="w-28 shrink-0"><Camion codigo={f.codigo} color={f.color} /></div>
        <div className="text-sm"><div className={'inline-block px-2 py-0.5 rounded-lg border-2 font-extrabold text-xs ' + c.chip}>{c.n}</div>
          <div className="text-slate-600 mt-1">{f.placa} · {f.marca}</div></div>
      </div>
      <p className="text-base font-bold text-industrial-navy" data-consejo>{consejo}</p>
      <dl className="text-sm grid grid-cols-[auto,1fr] gap-x-3 gap-y-1">
        <dt className="text-slate-500">Chofer</dt><dd>{f.chofer || <span className="text-slate-400">sin chofer</span>}{f.chofer_telefono && <> · <a className="text-industrial-blue" href={`tel:${f.chofer_telefono}`}>{f.chofer_telefono}</a></>}</dd>
        <dt className="text-slate-500">Última revisión</dt><dd>{f.ultima_revision ? `${fecha(f.ultima_revision)} · ${f.ultimo_resultado === 'lista' ? 'lista' : f.ultimo_resultado === 'observaciones' ? 'con observaciones' : 'no apta'}` : 'nunca'}{f.ultima_observacion && <div className="text-slate-500">{f.ultima_observacion}</div>}</dd>
        {f.parado_id && <><dt className="text-slate-500">Parada</dt><dd>desde {fecha(f.fecha_parada)} ({f.dias_parado} días) · {f.parado_tipo}{f.parado_observacion && <div className="text-slate-500">{f.parado_observacion}</div>}</dd></>}
        {f.ot_id && <><dt className="text-slate-500">OT</dt><dd>{f.ot_numero} · {String(f.ot_estado).replace(/_/g, ' ')}</dd></>}
        {f.en_recorrido && <><dt className="text-slate-500">Recorrido</dt><dd>en el recorrido del {fecha(f.en_recorrido)}</dd></>}
      </dl>
      {jefe && !sacar && <button type="button" className="text-xs font-bold text-slate-500 underline" data-sacar-tablero onClick={() => setSacar(true)}>¿No es de la empresa? Sacarla del tablero</button>}
      {jefe && sacar && <div className="border border-slate-200 rounded-xl p-2 space-y-2 bg-slate-50">
        <label className="text-xs font-bold text-slate-600 block">Por qué la saca del tablero<input aria-label="Motivo para sacarla del tablero" className="campo-texto mt-1" value={motivo} onChange={e => setMotivo(e.target.value)} /></label>
        <p className="text-[11px] text-slate-500">No sale más en el tablero ni le aplica la regla de los días sin chofer. Se puede volver a poner abajo, en «Unidades que no son de la empresa».</p>
        {error && <p className="text-xs text-red-600">{error}</p>}
        <div className="flex gap-2"><button type="button" className="btn-gris" onClick={() => setSacar(false)}>Cancelar</button>
          <button type="button" className="btn-rojo" data-confirmar-sacar onClick={async () => { try { await rpc('marcar_fuera_cuadrilla', { p_vehiculo: f.id, p_fuera: true, p_motivo: motivo }); onSacada() } catch (e) { setError((e as Error).message) } }}>Sacar del tablero</button></div>
      </div>}
    </Modal>
  )
}
