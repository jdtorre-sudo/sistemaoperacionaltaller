/* eslint-disable @typescript-eslint/no-explicit-any */
// Tablero de turnos de SID (090): cada unidad que pidió turno es un camioncito con lo que manda SID.
// Se arrastra a la hora del día en que debe llegar (una línea roja marca la hora real),
// o a la zona de Reagendar (otro día) o de Rechazar. Funciona con mouse y con el dedo.
import { useEffect, useMemo, useRef, useState } from 'react'
import { supabase } from '../lib/supabase'
import type { TurnoSid } from '../lib/sid'

export type GrupoTurno = { clave: string; ts: TurnoSid[] }
type Soltar = { ids: string[]; iso: string; turno: 'dia' | 'noche'; grupo: GrupoTurno }

const ZONA = 'America/Guayaquil'
const ANCHO = 128                              // ancho de cada hora en el tablero (px)
const HORAS = Array.from({ length: 24 }, (_, h) => h)
const p2 = (n: number) => String(n).padStart(2, '0')
/** Fecha (AAAA-MM-DD), hora y minuto en Ecuador de un instante. */
export function enEcuador(t: string | number | Date) {
  const d = new Date(new Date(t).toLocaleString('en-US', { timeZone: ZONA }))
  return { fecha: `${d.getFullYear()}-${p2(d.getMonth() + 1)}-${p2(d.getDate())}`, h: d.getHours(), m: d.getMinutes() }
}
const sumarDias = (f: string, n: number) => { const d = new Date(f + 'T12:00:00Z'); d.setUTCDate(d.getUTCDate() + n); return d.toISOString().slice(0, 10) }
const diaCorto = (f: string, hoy: string) => f === hoy ? 'Hoy' : f === sumarDias(hoy, 1) ? 'Mañana'
  : new Date(f + 'T12:00:00').toLocaleDateString('es-EC', { weekday: 'short', day: '2-digit', month: '2-digit' })
const abiertos = (g: GrupoTurno) => g.ts.filter(t => ['nuevo', 'programado'].includes(t.estado))
const PRIO: Record<string, number> = { ALTA: 0, MEDIA: 1, BAJA: 2 }

/** Agrupa por unidad (y por hora, si está programada) para que cada camioncito sea una unidad. */
export function agrupar(ts: TurnoSid[]) {
  const m = new Map<string, TurnoSid[]>()
  for (const t of ts) {
    const u = t.vehiculo_id || `?${t.movil_codigo || t.movil_placa || t.id}`
    const k = `${u}|${t.estado === 'nuevo' ? 'nuevo' : `${t.estado}|${t.hora_programada || ''}`}`
    m.set(k, [...(m.get(k) || []), t])
  }
  return [...m.entries()].map(([clave, ts]) => ({ clave, ts }))
}

type Color = { fondo: string; texto: string; borde: string; n: string }
function colorDe(g: GrupoTurno, ahora: number): Color {
  const t = g.ts[0]
  if (t.estado === 'nuevo') {
    const p = g.ts.map(x => x.prioridad || '').sort((a, b) => (PRIO[a] ?? 3) - (PRIO[b] ?? 3))[0]
    return p === 'ALTA' ? { fondo: '#dc2626', texto: '#fff', borde: '#991b1b', n: 'Por programar · prioridad alta' }
      : p === 'MEDIA' ? { fondo: '#f59e0b', texto: '#1f2937', borde: '#b45309', n: 'Por programar · prioridad media' }
      : { fondo: '#ffffff', texto: '#0f172a', borde: '#64748b', n: 'Por programar' }
  }
  if (t.estado === 'programado') return t.hora_programada && Date.parse(t.hora_programada) < ahora - 30 * 60e3
    ? { fondo: '#7c3aed', texto: '#fff', borde: '#4c1d95', n: 'Programado · no ha llegado' }
    : { fondo: '#2563eb', texto: '#fff', borde: '#1e40af', n: 'Programado' }
  if (t.estado === 'en_ot' || t.estado === 'cerrado') return { fondo: '#16a34a', texto: '#fff', borde: '#166534', n: 'Llegó (en OT)' }
  return { fondo: '#cbd5e1', texto: '#334155', borde: '#94a3b8', n: 'Rechazado' }
}

/** Camioncito con los datos de SID dentro del furgón. */
export function CamionTurno({ g, ahora, chico = false }: { g: GrupoTurno; ahora: number; chico?: boolean }) {
  const t = g.ts[0], c = colorDe(g, ahora)
  const codigo = t.vehiculo_codigo || t.movil_codigo || '¿?'
  const fallas = [...new Set(g.ts.flatMap(x => x.fallas))]
  const hora = t.hora_programada ? enEcuador(t.hora_programada) : null
  const chofer = (t.chofer_nombre || '').split(/\s+/).slice(0, 2).join(' ')
  // 091: número de orden en que se llenó la inspección visual ese día (el menor del grupo)
  const ords = g.ts.map(x => x.orden_inspeccion).filter((x): x is number => x != null)
  const orden = ords.length ? Math.min(...ords) : null
  return (
    <div className={'relative pb-2 ' + (chico ? 'w-24' : 'w-[7.5rem]')} title={`${codigo} · ${c.n}${fallas.length ? ' · ' + fallas.join(', ') : ''}`}>
      <div className="flex items-end">
        <div className="flex-1 min-w-0 rounded-md border-2 px-1.5 py-1 leading-tight shadow-sm" style={{ background: c.fondo, color: c.texto, borderColor: c.borde }}>
          <div className="flex items-center justify-between gap-1">
            <span className={'font-black truncate ' + (chico ? 'text-xs' : 'text-sm')}>{codigo}</span>
            {hora && t.estado !== 'rechazado' && <span className="text-[9px] font-bold opacity-90">{hora.h}:{p2(hora.m)}</span>}
          </div>
          {!chico && <div className="text-[9px] truncate opacity-90"><i className="fa-solid fa-user mr-0.5" />{chofer || 'sin chofer'}</div>}
          <div className="text-[9px] truncate font-semibold">{t.para_acta && <span className="bg-white/90 text-industrial-navy rounded px-0.5 mr-0.5 font-black">ACTA</span>}{fallas[0] || t.motivo || 'Sin detalle'}{fallas.length > 1 ? ` +${fallas.length - 1}` : ''}</div>
          {!chico && t.prioridad && <div className="text-[8px] uppercase font-black opacity-80">{t.prioridad}{t.puntaje != null ? ` · ${t.puntaje} pts` : ''}</div>}
        </div>
        <div className="w-4 h-6 border-2 border-l-0 rounded-tr-lg -ml-px" style={{ background: c.fondo, borderColor: c.borde }}>
          <div className="mt-1 mr-0.5 h-2 rounded-tr bg-white/80" />
        </div>
      </div>
      <span className="absolute bottom-0 left-3 w-3.5 h-3.5 rounded-full bg-slate-800 border-2 border-slate-300" />
      <span className="absolute bottom-0 right-2 w-3.5 h-3.5 rounded-full bg-slate-800 border-2 border-slate-300" />
      {g.ts.length > 1 && <span className="absolute -top-1.5 -left-1.5 bg-industrial-navy text-white text-[9px] font-black rounded-full w-4 h-4 grid place-items-center" title={`${g.ts.length} solicitudes`}>{g.ts.length}</span>}
      {t.estado === 'nuevo' && <span data-sin-gestion className="parpadeo absolute -top-2 -right-1.5 bg-industrial-red text-white text-[11px] font-black rounded-full w-5 h-5 grid place-items-center border-2 border-white shadow" title="El taller todavía no lo gestiona">!</span>}
      {orden != null && <span data-orden-inspeccion={orden} className="absolute bottom-0 left-1/2 -translate-x-1/2 bg-white text-industrial-navy border border-industrial-navy text-[8px] font-black rounded-full px-1 leading-[12px]" title={`Fue la inspección visual n.º ${orden} del día`}>{orden}.º</span>}
      {g.ts.some(x => x.reagendado_veces) && t.estado === 'programado' && <span className="absolute -top-1.5 -right-1 bg-amber-400 text-slate-900 text-[8px] font-black rounded px-1" title="Se pasó a otro día">REAG.</span>}
    </div>
  )
}

export default function TableroTurnos({ filas, puede, ocupado, onProgramar, onReagendar, onRechazar, onVer }: {
  filas: TurnoSid[]; puede: boolean; ocupado: boolean
  onProgramar: (s: Soltar) => void
  onReagendar: (ids: string[]) => void
  onRechazar: (ids: string[]) => void
  onVer: (g: GrupoTurno) => void
}) {
  const [ahora, setAhora] = useState(Date.now())
  const hoy = enEcuador(ahora).fecha
  const [dia, setDia] = useState(hoy)
  const [cupos, setCupos] = useState<any[]>([])
  const [noche, setNoche] = useState(19)
  const [aviso, setAviso] = useState('')
  const [drag, setDrag] = useState<null | { g: GrupoTurno; x: number; y: number; sobre: string | null }>(null)
  const inicio = useRef<null | { g: GrupoTurno; x: number; y: number; mov: boolean }>(null)
  const linea = useRef<HTMLDivElement>(null)

  useEffect(() => { const i = setInterval(() => setAhora(Date.now()), 30000); return () => clearInterval(i) }, [])
  useEffect(() => {
    void supabase.rpc('sid_cupos', { p_desde: null, p_dias: 14 }).then(({ data }) => setCupos((data || []) as any[]))
  }, [filas])
  useEffect(() => {
    void supabase.from('configuracion').select('valor').eq('clave', 'hora_inicio_turno_noche').maybeSingle()
      .then(({ data }) => { const n = Number(data?.valor); if (Number.isInteger(n) && n >= 6 && n <= 23) setNoche(n) })
  }, [])
  // Al abrir, el tablero se corre hasta la hora actual
  useEffect(() => { linea.current?.scrollIntoView({ block: 'nearest', inline: 'center' }) }, [dia])

  const grupos = useMemo(() => agrupar(filas), [filas])
  const pendientes = grupos.filter(g => g.ts[0].estado === 'nuevo')
    .sort((a, b) => (PRIO[a.ts[0].prioridad || ''] ?? 3) - (PRIO[b.ts[0].prioridad || ''] ?? 3) || String(a.ts[0].fecha_solicitud).localeCompare(String(b.ts[0].fecha_solicitud)))
  const delDia = grupos.filter(g => ['programado', 'en_ot', 'cerrado'].includes(g.ts[0].estado) && g.ts[0].hora_programada && enEcuador(g.ts[0].hora_programada).fecha === dia)
  const porHora = (h: number) => delDia.filter(g => enEcuador(g.ts[0].hora_programada!).h === h)
    .sort((a, b) => String(a.ts[0].hora_programada).localeCompare(String(b.ts[0].hora_programada)))
  const semana = ahora - 7 * 864e5
  const reagendados = grupos.filter(g => g.ts[0].estado === 'programado' && g.ts.some(t => t.reagendado_en && Date.parse(t.reagendado_en) > semana))
  const rechazados = grupos.filter(g => g.ts[0].estado === 'rechazado' && Date.parse(g.ts[0].cambiado_en || g.ts[0].recibido_en) > semana)
  const esNoche = (h: number) => h >= noche || h < 6
  const ahoraEc = enEcuador(ahora)
  const cupoDia = (f: string) => cupos.find(c => c.fecha === f)
  const dias = Array.from({ length: 8 }, (_, i) => sumarDias(hoy, i))

  // ---------- arrastrar (mouse y dedo)
  const zonaEn = (x: number, y: number) => (document.elementFromPoint(x, y)?.closest('[data-soltar]') as HTMLElement | null)?.dataset.soltar || null
  function bajar(e: React.PointerEvent, g: GrupoTurno) {
    if (e.button !== 0) return
    inicio.current = { g, x: e.clientX, y: e.clientY, mov: false }
    if (puede && abiertos(g).length) (e.currentTarget as HTMLElement).setPointerCapture(e.pointerId)
  }
  function mover(e: React.PointerEvent) {
    const s = inicio.current
    if (!s || !puede || !abiertos(s.g).length) return
    if (!s.mov && Math.hypot(e.clientX - s.x, e.clientY - s.y) < 6) return
    s.mov = true
    setDrag({ g: s.g, x: e.clientX, y: e.clientY, sobre: zonaEn(e.clientX, e.clientY) })
  }
  function subir(e: React.PointerEvent) {
    const s = inicio.current; inicio.current = null
    if (!s) return
    if (!s.mov) { setDrag(null); onVer(s.g); return }
    const z = zonaEn(e.clientX, e.clientY); setDrag(null)
    if (z) soltar(s.g, z)
  }
  function soltar(g: GrupoTurno, z: string) {
    const ids = abiertos(g).map(t => t.id)
    setAviso('')
    if (!ids.length) return
    if (z === 'reagendar') return onReagendar(ids)
    if (z === 'rechazar') return onRechazar(ids)
    if (z.startsWith('h:')) {
      const h = Number(z.slice(2))
      if (dia < hoy || (dia === hoy && h < ahoraEc.h)) { setAviso('Esa hora ya pasó: arrástrelo a una hora que todavía no llega.'); return }
      const t = g.ts[0]
      if (t.estado === 'programado' && t.hora_programada) { const a = enEcuador(t.hora_programada); if (a.fecha === dia && a.h === h) return }
      onProgramar({ ids, iso: `${dia}T${p2(h)}:00:00-05:00`, turno: esNoche(h) ? 'noche' : 'dia', grupo: g })
    }
  }
  const camion = (g: GrupoTurno, chico = false) => {
    const mov = puede && abiertos(g).length > 0
    return <button key={g.clave} type="button" data-camion-turno={g.ts[0].vehiculo_codigo || g.ts[0].movil_codigo} data-estado-turno={g.ts[0].estado}
      onPointerDown={e => bajar(e, g)} onPointerMove={mover} onPointerUp={subir} onPointerCancel={() => { inicio.current = null; setDrag(null) }}
      onKeyDown={e => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); onVer(g) } }}
      className={'rounded-lg p-0.5 text-left focus:outline-none focus:ring-2 focus:ring-industrial-navy ' + (mov ? 'cursor-grab active:cursor-grabbing touch-none' : 'cursor-pointer')
        + (drag?.g.clave === g.clave ? ' opacity-30' : '')} disabled={ocupado}>
      <CamionTurno g={g} ahora={ahora} chico={chico} />
    </button>
  }
  const resalta = (z: string) => drag?.sobre === z ? ' ring-4 ring-industrial-navy ring-offset-1' : ''
  const minLinea = (ahoraEc.h + ahoraEc.m / 60) * ANCHO
  const cuantos = (f: string) => grupos.filter(g => ['programado', 'en_ot', 'cerrado'].includes(g.ts[0].estado) && g.ts[0].hora_programada && enEcuador(g.ts[0].hora_programada).fecha === f).length

  return (
    <div className="space-y-3 select-none" data-tablero-turnos>
      {/* Días */}
      <div className="flex gap-1.5 overflow-x-auto pb-1" data-dias-turnos>
        {dias.map(f => { const c = cupoDia(f), libre = c ? c.dia_cupo - c.dia_usados : null
          return <button key={f} type="button" data-dia={f} onClick={() => setDia(f)} aria-pressed={dia === f}
            className={'shrink-0 rounded-xl border-2 px-3 py-1.5 text-center leading-tight ' + (dia === f ? 'border-industrial-navy bg-industrial-navy text-white' : 'border-slate-200 bg-white text-slate-700')}>
            <div className="text-xs font-extrabold capitalize">{diaCorto(f, hoy)}</div>
            <div className="text-[10px] font-semibold opacity-80">{cuantos(f)} turnos{libre != null ? ` · ${libre <= 0 ? 'lleno' : `${libre} libres`}` : ''}</div></button> })}
        <input type="date" aria-label="Otro día" className="campo-texto !w-auto shrink-0" value={dias.includes(dia) ? '' : dia} onChange={e => e.target.value && setDia(e.target.value)} />
      </div>

      {/* Por programar */}
      <section className="tarjeta p-3 space-y-2" data-por-programar>
        <h3 className="text-sm font-extrabold text-industrial-navy flex flex-wrap items-center gap-2">
          <i className="fa-solid fa-inbox" />Por programar ({pendientes.length})
          {puede && pendientes.length > 0 && <span className="text-[11px] font-normal text-slate-500">Arrastre cada camión a la hora en que debe llegar. Tóquelo para ver todo lo que mandó SID.</span>}
        </h3>
        {pendientes.length ? <div className="flex flex-wrap gap-1.5">{pendientes.map(g => camion(g))}</div>
          : <p className="text-xs text-slate-400">No hay solicitudes nuevas.</p>}
      </section>

      {aviso && <p className="text-xs font-bold text-industrial-red" data-aviso-tablero>{aviso}</p>}

      {/* Horas del día */}
      <section className="tarjeta overflow-hidden" data-linea-tiempo>
        <div className="px-3 py-2 border-b border-slate-200 flex flex-wrap items-center justify-between gap-2 text-xs">
          <b className="text-industrial-navy capitalize">{new Date(dia + 'T12:00:00').toLocaleDateString('es-EC', { weekday: 'long', day: '2-digit', month: 'long' })}</b>
          <span className="text-slate-500">
            <span className="inline-block w-3 h-3 rounded-sm bg-indigo-100 border border-indigo-200 align-middle mr-1" />Turno de noche (desde las {noche}:00 y antes de las 6:00)
            {dia === hoy && <span className="ml-3"><span className="inline-block w-3 h-0.5 bg-red-600 align-middle mr-1" />Hora actual {ahoraEc.h}:{p2(ahoraEc.m)}</span>}
          </span>
        </div>
        <div className="overflow-x-auto">
          <div className="relative flex" style={{ width: 24 * ANCHO }}>
            {HORAS.map(h => { const pasada = dia < hoy || (dia === hoy && h < ahoraEc.h)
              return <div key={h} data-soltar={`h:${h}`} data-hora={h} style={{ width: ANCHO }}
                className={'shrink-0 border-r border-slate-200 min-h-[15rem] flex flex-col ' + (esNoche(h) ? 'bg-indigo-50/70 ' : '') + (pasada ? 'bg-slate-50 ' : '') + resalta(`h:${h}`)}>
                <div className={'text-[11px] font-black px-2 py-1 border-b border-slate-200 ' + (pasada ? 'text-slate-300' : 'text-slate-600')}>
                  {esNoche(h) && <i className="fa-solid fa-moon text-indigo-400 mr-1" />}{h}:00</div>
                <div className="flex-1 p-1 space-y-1">{porHora(h).map(g => camion(g))}</div>
              </div> })}
            {dia === hoy && <div ref={linea} data-hora-actual className="absolute top-0 bottom-0 w-0.5 bg-red-600 pointer-events-none z-10" style={{ left: minLinea }}>
              <span className="absolute -top-0 -left-1.5 w-3.5 h-3.5 rounded-full bg-red-600" /></div>}
          </div>
        </div>
      </section>

      {/* Reagendar y rechazar */}
      <div className="grid md:grid-cols-2 gap-3">
        <section data-soltar="reagendar" className={'rounded-2xl border-2 border-dashed border-amber-400 bg-amber-50 p-3 space-y-2 min-h-[8rem]' + resalta('reagendar')}>
          <h3 className="text-sm font-extrabold text-amber-800"><i className="fa-solid fa-calendar-days mr-1.5" />Reagendar a otro día</h3>
          <p className="text-[11px] text-amber-800">Suelte aquí un camión para pasarlo a otro día. Abajo, los reagendados de los últimos 7 días ({reagendados.length}).</p>
          <div className="flex flex-wrap gap-1" data-lista-reagendados>{reagendados.map(g => camion(g, true))}</div>
        </section>
        <section data-soltar="rechazar" className={'rounded-2xl border-2 border-dashed border-red-400 bg-red-50 p-3 space-y-2 min-h-[8rem]' + resalta('rechazar')}>
          <h3 className="text-sm font-extrabold text-industrial-red"><i className="fa-solid fa-ban mr-1.5" />Rechazar</h3>
          <p className="text-[11px] text-red-800">Suelte aquí un camión para rechazar su solicitud (se pide el motivo y se avisa a SID). Abajo, los rechazados de los últimos 7 días ({rechazados.length}).</p>
          <div className="flex flex-wrap gap-1" data-lista-rechazados>{rechazados.map(g => camion(g, true))}</div>
        </section>
      </div>

      <div className="flex flex-wrap gap-3 text-[11px] text-slate-500" data-leyenda-turnos>
        {[['#dc2626', 'Nueva, prioridad alta'], ['#f59e0b', 'Nueva, prioridad media'], ['#ffffff', 'Nueva'], ['#2563eb', 'Programada'], ['#7c3aed', 'Programada y no llegó'], ['#16a34a', 'Llegó (en OT)'], ['#cbd5e1', 'Rechazada']].map(([c, n]) =>
          <span key={n} className="flex items-center gap-1"><span className="w-3 h-3 rounded-sm border border-slate-400" style={{ background: c }} />{n}</span>)}
        <span className="flex items-center gap-1"><span className="parpadeo bg-industrial-red text-white text-[9px] font-black rounded-full w-3.5 h-3.5 grid place-items-center">!</span>Sin gestión del taller</span>
        <span className="flex items-center gap-1"><span className="bg-white text-industrial-navy border border-industrial-navy text-[8px] font-black rounded-full px-1">1.º</span>Orden en que se llenó la inspección visual del día</span>
        <span className="flex items-center gap-1"><span className="bg-slate-100 text-industrial-navy border rounded px-0.5 text-[8px] font-black">ACTA</span>También va al módulo de actas</span>
      </div>

      {drag && <div className="fixed z-50 pointer-events-none -translate-x-1/2 -translate-y-1/2 rotate-3 drop-shadow-xl" style={{ left: drag.x, top: drag.y }} data-arrastrando>
        <CamionTurno g={drag.g} ahora={ahora} /></div>}
    </div>
  )
}
