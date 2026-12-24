/* eslint-disable @typescript-eslint/no-explicit-any */
// Módulo de montacargas (061): revisión 360 del operador, asignación de operadores, tablero con
// novedades y responsables, historial de revisiones, OT de montacargas y lista del checklist.
import { useEffect, useMemo, useState } from 'react'
import { Link, Navigate, useNavigate, useParams } from 'react-router-dom'
import { useSesion } from '../lib/sesion'
import { supabase, ok, mensajeError } from '../lib/supabase'
import { fecha, fechaHora, nombreEstado } from '../lib/formato'
import { fN } from '../lib/inventario'
import { exportarExcel, exportarPDF } from '../lib/tableros'
import { Aviso, Campo, Cargando, Kpi, Modal, Pildora, TituloSeccion, useToast } from '../components/ui'
import { BotonesExportar } from '../components/Tableros'
import Fotos, { Miniatura } from '../components/Fotos'
import { leerFotos, subirFoto, type Foto } from '../lib/fotos'

type R = any
export const RESULTADO: Record<string, { n: string; tono: 'ok' | 'alerta' | 'mal' }> = {
  apto: { n: 'APTO', tono: 'ok' }, observado: { n: 'CON NOVEDADES', tono: 'alerta' }, no_apto: { n: 'NO APTO', tono: 'mal' }
}
const ESTADOS = [{ k: 'bien', n: 'Bien', i: 'fa-check', c: 'bg-emerald-600 text-white border-emerald-600' }, { k: 'observacion', n: 'Observación', i: 'fa-eye', c: 'bg-amber-500 text-white border-amber-500' },
  { k: 'falla', n: 'Falla', i: 'fa-xmark', c: 'bg-industrial-red text-white border-industrial-red' }, { k: 'na', n: 'No aplica', i: 'fa-minus', c: 'bg-slate-500 text-white border-slate-500' }]
/** En el detalle, primero lo que falló y lo observado. */
const ORDEN_ESTADO = (e: string) => ({ falla: 0, observacion: 1, bien: 2, na: 3 } as Record<string, number>)[e] ?? 4
const pNum = (s: string) => { const n = Number(String(s).replace(',', '.')); return Number.isFinite(n) ? n : NaN }

/** Calificación sobre 100: crítico pesa 2, normal 1; observación vale la mitad; "no aplica" no cuenta. */
export function calificar(items: { critico: boolean }[], resp: Record<string, string>, ids: string[]) {
  let pts = 0, max = 0, crit = 0, fallas = 0, obs = 0
  items.forEach((it, i) => {
    const e = resp[ids[i]]; const w = it.critico ? 2 : 1
    if (!e || e === 'na') return
    max += w; pts += w * (e === 'bien' ? 1 : e === 'observacion' ? 0.5 : 0)
    if (e === 'falla') { fallas++; if (it.critico) crit++ }
    if (e === 'observacion') obs++
  })
  const cal = max ? Math.round(pts / max * 1000) / 10 : 100
  return { cal, resultado: crit ? 'no_apto' : fallas + obs ? 'observado' : 'apto', fallas, obs, crit }
}

export default function Montacargas() {
  const { pestana } = useParams()
  const nav = useNavigate()
  const { perfil, tiene } = useSesion()
  if (!perfil) return null
  const esOperador = perfil.rol === 'operador_montacargas'
  // El supervisor de montacarguistas SOLO asigna operadores (064): no ve tablero, revisiones, OT ni checklist
  const soloAsigna = perfil.rol === 'supervisor_montacargas'
  const sup = tiene('montacargas')
  // 089: el administrativo de Solumar solo ve y revisa las revisiones 360
  const solumar = perfil.rol === 'solumar'
  // 103: permiso «Ver revisiones 360» (técnicos de montacargas): solo consulta las revisiones
  const soloVer = !esOperador && !sup && !soloAsigna && !solumar && tiene('revisiones_360')
  if (!esOperador && !sup && !soloAsigna && !solumar && !soloVer) return <Aviso tipo="alerta">El módulo de montacargas es para los operadores, el supervisor de montacarguistas y la supervisión del taller.</Aviso>
  const PEST = esOperador
    ? [{ k: 'mis', n: 'Mis equipos', i: 'fa-dolly' }, { k: 'revisiones', n: 'Mis revisiones', i: 'fa-list-check' }]
    : soloAsigna ? [{ k: 'asignar', n: 'Operadores por equipo', i: 'fa-user-gear' }]
    : solumar || soloVer ? [{ k: 'revisiones', n: 'Revisiones 360', i: 'fa-list-check' }]
    : [{ k: 'tablero', n: 'Tablero', i: 'fa-gauge-high' }, { k: 'asignar', n: 'Operadores por equipo', i: 'fa-user-gear' }, { k: 'revisiones', n: 'Revisiones 360', i: 'fa-list-check' },
       { k: 'ot', n: 'Órdenes de trabajo', i: 'fa-clipboard-list' }, { k: 'checklist', n: 'Checklist', i: 'fa-clipboard-check' }]
  const actual = PEST.find(p => p.k === (pestana || PEST[0].k))
  if (!actual) return <Navigate to="/montacargas" replace />
  return (
    <section className="space-y-5" data-montacargas>
      <TituloSeccion icono="fa-dolly" titulo="Montacargas" subtitulo={esOperador ? 'Antes de operar su montacargas, haga la revisión 360 punto por punto.' : solumar ? 'Revisiones 360 de los montacargas: ábrala, mire los puntos y las fotos, y márquela como revisada.' : soloVer ? 'Revisiones 360 que hacen los operadores: ábralas para ver los puntos con falla, las observaciones y las fotos (solo consulta).' : soloAsigna ? 'Asigne el operador de cada montacargas. Cada operador hace la revisión 360 del equipo que tiene asignado.' : 'Revisiones 360 con calificación, operador de cada equipo, novedades con su responsable y OT de montacargas.'} />
      <div className="bg-slate-100 p-1.5 rounded-2xl border border-slate-200 flex flex-nowrap sm:flex-wrap gap-1 overflow-x-auto custom-scrollbar">
        {PEST.map(p => <button key={p.k} onClick={() => nav(p.k === PEST[0].k ? '/montacargas' : `/montacargas/${p.k}`)} data-pestana-mc={p.k}
          className={'py-2 px-3 rounded-xl text-xs font-bold flex items-center gap-1.5 whitespace-nowrap shrink-0 ' + (p.k === actual.k ? 'bg-industrial-navy text-white shadow-md' : 'text-slate-600 hover:bg-white')}><i className={`fa-solid ${p.i}`} />{p.n}</button>)}
      </div>
      <div key={actual.k}>
        {actual.k === 'mis' && <MisEquipos />}
        {actual.k === 'tablero' && <Tablero />}
        {actual.k === 'asignar' && <Asignar />}
        {actual.k === 'revisiones' && <Revisiones />}
        {actual.k === 'ot' && <OTMontacargas />}
        {actual.k === 'checklist' && <Checklist />}
      </div>
    </section>
  )
}

// ======================================================================= Operador
function MisEquipos() {
  const [eq, setEq] = useState<R[] | null>(null)
  const [revisar, setRevisar] = useState<R | null>(null)
  const cargar = () => supabase.rpc('mis_montacargas').then(r => setEq(ok(r) as R[]), () => setEq([]))
  useEffect(() => { void cargar() }, [])
  if (!eq) return <Cargando />
  if (revisar) return <Revision equipo={revisar} onCerrar={() => { setRevisar(null); void cargar() }} />
  if (!eq.length) return <Aviso tipo="alerta">No tiene montacargas asignado. Pida a su supervisor que le asigne un equipo.</Aviso>
  const hoy = new Date().toDateString()
  return (
    <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
      {eq.map(e => {
        const hecha = e.ultima && new Date(e.ultima.fecha).toDateString() === hoy
        return (
          <div key={e.id} className="tarjeta p-4 space-y-3" data-mi-equipo={e.codigo}>
            <div className="flex justify-between items-center"><b className="text-lg text-industrial-navy"><i className="fa-solid fa-dolly mr-2" />{e.codigo}</b>
              {hecha ? <Pildora tipo={RESULTADO[e.ultima.resultado].tono}>Hoy: {RESULTADO[e.ultima.resultado].n}</Pildora> : <Pildora tipo="alerta">Falta la revisión de hoy</Pildora>}</div>
            <p className="text-xs text-slate-500">{[e.marca, e.modelo].filter(Boolean).join(' ')} · Horómetro {fN(e.horometro, 1)}</p>
            {e.ultima && <p className="text-xs">Última: {fechaHora(e.ultima.fecha)} · <b>{fN(e.ultima.calificacion, 1)}/100</b></p>}
            <button className="btn-rojo w-full justify-center !py-3" data-revisar={e.codigo} onClick={() => setRevisar(e)}><i className="fa-solid fa-clipboard-check" />Hacer revisión 360</button>
          </div>)
      })}
    </div>
  )
}

/** 078: fotos que se toman durante la revisión; se suben al guardar (la revisión todavía no existe). */
function FotosPorSubir({ fotos, onChange, texto, chico }: { fotos: File[]; onChange: (f: File[]) => void; texto: string; chico?: boolean }) {
  const urls = useMemo(() => fotos.map(f => URL.createObjectURL(f)), [fotos])
  useEffect(() => () => urls.forEach(u => URL.revokeObjectURL(u)), [urls])
  const lado = chico ? 'w-14 h-14' : 'w-20 h-20'
  return (
    <div className="flex flex-wrap gap-2 items-center" data-fotos-por-subir>
      {urls.map((u, i) => <div key={u} className={`relative ${lado}`}><img src={u} alt="foto" className={`${lado} object-cover rounded-xl border border-slate-200`} />
        <button type="button" aria-label="Quitar foto" onClick={() => onChange(fotos.filter((_, j) => j !== i))} className="absolute -top-1.5 -right-1.5 w-5 h-5 rounded-full bg-industrial-red text-white text-[10px]"><i className="fa-solid fa-xmark" /></button></div>)}
      <label className={`${lado} rounded-xl border-2 border-dashed border-slate-300 hover:border-industrial-red text-slate-400 hover:text-industrial-red flex flex-col items-center justify-center gap-0.5 text-[10px] font-bold cursor-pointer text-center`}>
        <i className="fa-solid fa-camera text-base" />{texto}
        <input type="file" accept="image/*" capture="environment" multiple className="hidden" onChange={e => { const a = [...(e.target.files || [])]; e.target.value = ''; if (a.length) onChange([...fotos, ...a]) }} />
      </label>
    </div>)
}

/** Formulario de la revisión 360 (pensado para el celular). */
function Revision({ equipo, onCerrar }: { equipo: R; onCerrar: () => void }) {
  const toast = useToast()
  const [items, setItems] = useState<R[] | null>(null)
  const [resp, setResp] = useState<Record<string, string>>({})
  const [com, setCom] = useState<Record<string, string>>({})
  const [hor, setHor] = useState('')
  const [turno, setTurno] = useState('')
  const [coment, setComent] = useState('')
  const [hecho, setHecho] = useState<R | null>(null)
  const [ocupado, setOcupado] = useState(false)
  const [fotosPunto, setFotosPunto] = useState<Record<string, File[]>>({})
  const [fotosGen, setFotosGen] = useState<File[]>([])
  const [subidas, setSubidas] = useState<{ ok: number; mal: number } | null>(null)
  useEffect(() => { supabase.from('mc_checklist_items').select('*').eq('activo', true).order('orden').then(r => setItems(ok(r) as R[]), () => setItems([])) }, [])
  const grupos = useMemo(() => { const g: Record<string, R[]> = {}; (items || []).forEach(i => { (g[i.grupo] ||= []).push(i) }); return g }, [items])
  if (!items) return <Cargando />
  const faltan = items.filter(i => !resp[i.id]).length
  const sinExplicar = items.filter(i => resp[i.id] === 'falla' && !(com[i.id] || '').trim()).length
  const c = calificar(items, resp, items.map(i => i.id))
  async function guardar() {
    setOcupado(true)
    try {
      const r = ok(await supabase.rpc('registrar_inspeccion_mc', { p: { vehiculo_id: equipo.id, horometro: pNum(hor), turno, comentario: coment,
        items: items!.map(i => ({ item_id: i.id, estado: resp[i.id], comentario: com[i.id] || '' })) } })) as R
      setHecho(r); toast('Revisión guardada', `${equipo.codigo}: ${r.calificacion}/100`)
      // 078: sube las fotos (las del equipo a la revisión; las de cada punto a ese punto). Si alguna falla, la revisión ya quedó guardada.
      const puntos = Object.entries(fotosPunto).filter(([id, f]) => f.length && (resp[id] === 'falla' || resp[id] === 'observacion'))
      if (fotosGen.length || puntos.length) {
        let bien = 0, mal = 0
        const filas = puntos.length ? ok(await supabase.from('mc_inspeccion_items').select('id,item_id').eq('inspeccion_id', r.id)) as R[] : []
        const sube = async (f: File, tabla: string, registro: string, categoria: string) => {
          try { await subirFoto(f, { carpeta: `${equipo.codigo}`, categoria, tabla, registro, modulo: 'montacargas' }); bien++ } catch { mal++ }
        }
        for (const f of fotosGen) await sube(f, 'mc_inspecciones', r.id, 'revision360')
        for (const [id, fs] of puntos) { const fila = filas.find(x => x.item_id === id); if (fila) for (const f of fs) await sube(f, 'mc_inspeccion_items', fila.id, 'punto') }
        setSubidas({ ok: bien, mal })
        if (mal) toast('Algunas fotos no se subieron', `${mal} foto(s). Agréguelas de nuevo abajo.`, 'alerta')
      }
    } catch (e) { toast('No se pudo guardar', mensajeError(e), 'alerta') } finally { setOcupado(false) }
  }
  if (hecho) return (
    <div className="tarjeta p-6 text-center space-y-3" data-resultado-revision={hecho.resultado}>
      <i className={'fa-solid text-5xl ' + (hecho.resultado === 'apto' ? 'fa-circle-check text-emerald-600' : hecho.resultado === 'no_apto' ? 'fa-circle-xmark text-industrial-red' : 'fa-triangle-exclamation text-amber-500')} />
      <h3 className="text-2xl font-black">{RESULTADO[hecho.resultado].n}</h3>
      <p className="text-lg"><b data-calificacion>{fN(hecho.calificacion, 1)}</b> / 100</p>
      {hecho.resultado === 'no_apto' && <Aviso tipo="mal">No opere el equipo. Ya se avisó a su supervisor y al taller.</Aviso>}
      {hecho.resultado === 'observado' && <Aviso tipo="alerta">Puede operar con cuidado. Su supervisor ya tiene las novedades.</Aviso>}
      {subidas && <p className="text-xs text-slate-500" data-fotos-subidas={subidas.ok}><i className="fa-solid fa-camera mr-1" />{subidas.ok} foto(s) guardada(s){subidas.mal ? ` · ${subidas.mal} no se subieron` : ''}.</p>}
      <div className="text-left border-t border-slate-100 pt-3"><Fotos key={subidas ? 'con' : 'sin'} titulo="Fotos del equipo (puede agregar más)" tabla="mc_inspecciones" registro={hecho.id} categoria="revision360" carpeta={equipo.codigo} modulo="montacargas" puedeSubir /></div>
      <button className="btn-marino" onClick={onCerrar}>Volver a mis equipos</button>
    </div>)
  return (
    <div className="space-y-4" data-revision-360>
      <div className="tarjeta p-4 space-y-3">
        <div className="flex justify-between items-center"><b className="text-industrial-navy"><i className="fa-solid fa-dolly mr-1" />Revisión 360 · {equipo.codigo}</b>
          <button className="btn-gris !py-1" onClick={onCerrar}>Cancelar</button></div>
        <div className="grid grid-cols-2 gap-3">
          <Campo etiqueta="Horómetro"><input className="campo-texto" aria-label="Horómetro" inputMode="decimal" value={hor} onChange={e => setHor(e.target.value)} placeholder={equipo.horometro ? String(equipo.horometro) : ''} /></Campo>
          <Campo etiqueta="Turno"><select className="campo-texto" aria-label="Turno" value={turno} onChange={e => setTurno(e.target.value)}><option value="">—</option><option>Mañana</option><option>Tarde</option><option>Noche</option></select></Campo>
        </div>
        <p className="text-[11px] text-slate-500">Marque cada punto. Los puntos con <i className="fa-solid fa-triangle-exclamation text-industrial-red" /> son críticos: si fallan, el equipo queda NO APTO.</p>
      </div>
      {Object.entries(grupos).map(([g, its]) => (
        <div key={g} className="tarjeta p-4 space-y-3">
          <div className="flex justify-between items-center gap-2"><h4 className="font-extrabold text-sm text-industrial-navy">{g}</h4>
            <button className="btn-gris !py-1 text-[11px]" data-todo-bien={g} onClick={() => setResp(r => ({ ...r, ...Object.fromEntries(its.filter(i => !r[i.id]).map(i => [i.id, 'bien'])) }))}><i className="fa-solid fa-check-double" />Lo que falta, bien</button></div>
          {its.map(i => (
            <div key={i.id} className="border-t border-slate-100 pt-2 space-y-2" data-punto={i.descripcion}>
              <p className="text-xs font-bold">{i.critico && <i className="fa-solid fa-triangle-exclamation text-industrial-red mr-1" title="Crítico" />}{i.descripcion}</p>
              <div className="grid grid-cols-4 gap-1">
                {ESTADOS.map(e => <button key={e.k} type="button" data-estado={e.k} onClick={() => setResp(r => ({ ...r, [i.id]: e.k }))}
                  className={'py-2 rounded-xl border text-[11px] font-bold flex flex-col items-center gap-0.5 ' + (resp[i.id] === e.k ? e.c : 'bg-white text-slate-600 border-slate-200')}><i className={`fa-solid ${e.i}`} />{e.n}</button>)}
              </div>
              {(resp[i.id] === 'falla' || resp[i.id] === 'observacion') && <input className="campo-texto" aria-label={`Detalle de ${i.descripcion}`} placeholder={resp[i.id] === 'falla' ? '¿Qué falla? (obligatorio)' : '¿Qué observó?'}
                value={com[i.id] || ''} onChange={e => setCom(c => ({ ...c, [i.id]: e.target.value }))} />}
              {(resp[i.id] === 'falla' || resp[i.id] === 'observacion') && <FotosPorSubir chico texto="Foto" fotos={fotosPunto[i.id] || []} onChange={f => setFotosPunto(x => ({ ...x, [i.id]: f }))} />}
            </div>))}
        </div>))}
      <div className="tarjeta p-4 space-y-3 sticky bottom-2 border-2 border-industrial-navy">
        <Campo etiqueta="Comentario general (opcional)"><input className="campo-texto" value={coment} onChange={e => setComent(e.target.value)} /></Campo>
        <div className="space-y-1"><p className="text-[11px] font-bold uppercase text-slate-500">Fotos del equipo (opcional)</p>
          <FotosPorSubir texto="Agregar foto" fotos={fotosGen} onChange={setFotosGen} /></div>
        <div className="flex flex-wrap items-center gap-2 text-xs">
          <span>Calificación: <b data-calificacion-previa>{fN(c.cal, 1)}</b>/100</span>
          {!faltan && <Pildora tipo={RESULTADO[c.resultado].tono}>{RESULTADO[c.resultado].n}</Pildora>}
          {faltan > 0 && <Pildora tipo="neutro">Faltan {faltan} punto(s)</Pildora>}
          {sinExplicar > 0 && <Pildora tipo="mal">Explique {sinExplicar} falla(s)</Pildora>}
        </div>
        <button className="btn-rojo w-full justify-center !py-3" data-guardar-revision disabled={ocupado || faltan > 0 || sinExplicar > 0 || !(pNum(hor) >= 0) || hor === ''} onClick={guardar}>
          <i className="fa-solid fa-floppy-disk" />{ocupado && (fotosGen.length || Object.values(fotosPunto).some(f => f.length)) ? 'Guardando y subiendo fotos…' : 'Guardar revisión'}</button>
      </div>
    </div>
  )
}

// ======================================================================= Tablero
function Tablero() {
  const { tiene, perfil } = useSesion()
  const toast = useToast()
  const [t, setT] = useState<R | null>(null)
  const [dias, setDias] = useState(30)
  const [atender, setAtender] = useState<R | null>(null)
  const [revisar, setRevisar] = useState<R | null>(null)
  const cargar = () => supabase.rpc('tablero_montacargas', { p_dias: dias }).then(r => setT(ok(r) as R), e => toast('No se pudo cargar', mensajeError(e), 'alerta'))
  useEffect(() => { setT(null); void cargar() }, [dias])
  if (revisar) return <Revision equipo={revisar} onCerrar={() => { setRevisar(null); void cargar() }} />
  if (!t) return <Cargando />
  const r = t.resumen
  const secciones = () => [
    { titulo: 'Equipos', cab: ['Equipo', 'Operador', 'Última revisión', 'Calificación', 'Resultado', 'Revisado hoy', 'Novedades'], num: [3, 6],
      filas: t.equipos.map((e: R) => [e.codigo, e.operador || 'SIN OPERADOR', e.ultima_fecha ? fechaHora(e.ultima_fecha) : '—', e.ultima_calificacion, e.ultimo_resultado ? RESULTADO[e.ultimo_resultado].n : '—', e.revisado_hoy ? 'SÍ' : 'NO', e.novedades]) },
    { titulo: 'Novedades abiertas', cab: ['Equipo', 'Punto', 'Tipo', 'Detalle', 'Fecha', 'Reportó', 'Operador asignado', 'OT abierta'],
      filas: t.novedades.map((n: R) => [n.codigo, n.descripcion, (n.estado === 'falla' ? 'FALLA' : 'OBSERVACIÓN') + (n.critico ? ' CRÍTICA' : ''), n.comentario, fechaHora(n.fecha), n.reportado_por, n.asignado, n.ot_abierta]) },
    { titulo: 'Operadores', cab: ['Operador', 'Equipos', 'Revisiones', 'Días con revisión', 'Promedio', 'NO APTO', 'Falta hoy'], num: [2, 3, 4, 5],
      filas: t.operadores.map((o: R) => [o.nombre, o.equipos, o.revisiones, o.dias_con_revision, o.promedio, o.no_aptos, o.pendiente_hoy ? 'SÍ' : 'NO']) }]
  const kpis: [string, number][] = [['Equipos', r.equipos], ['Revisados hoy', r.revisados_hoy], ['NO APTO', r.no_aptos], ['Novedades abiertas', r.novedades], ['Fallas críticas', r.criticas], ['Promedio', r.promedio]]
  return (
    <div className="space-y-5" data-tablero-mc>
      <div className="grid grid-cols-2 lg:grid-cols-5 gap-3">
        <Kpi titulo="Revisados hoy" valor={<span data-kpi-revisados>{r.revisados_hoy}/{r.equipos}</span>} icono="fa-clipboard-check" tono="verde" />
        <Kpi titulo="NO APTO" valor={<span data-kpi-noapto>{r.no_aptos}</span>} icono="fa-ban" tono="rojo" />
        <Kpi titulo="Novedades abiertas" valor={<span data-kpi-novedades>{r.novedades}</span>} icono="fa-triangle-exclamation" tono="ambar" />
        <Kpi titulo="Sin operador" valor={r.sin_operador} icono="fa-user-slash" />
        <Kpi titulo={`Promedio ${t.dias} días`} valor={r.promedio == null ? '—' : fN(r.promedio, 1)} icono="fa-star-half-stroke" />
      </div>
      <div className="flex flex-wrap gap-2 items-center justify-between">
        <select className="campo-texto !w-auto" aria-label="Días" value={dias} onChange={e => setDias(Number(e.target.value))}><option value={7}>Últimos 7 días</option><option value={30}>Últimos 30 días</option><option value={90}>Últimos 90 días</option></select>
        <BotonesExportar excel={() => exportarExcel('montacargas', 'Tablero de montacargas', `Últimos ${t.dias} días`, kpis, secciones())} pdf={() => exportarPDF('Tablero de montacargas', `Últimos ${t.dias} días`, kpis, secciones(), perfil?.nombre_completo)} />
      </div>

      <div className="tarjeta p-4 space-y-3">
        <h4 className="font-extrabold text-sm text-industrial-navy"><i className="fa-solid fa-triangle-exclamation text-amber-500 mr-1" />Novedades abiertas y responsables</h4>
        {!t.novedades.length ? <p className="text-xs text-slate-400 italic">Sin novedades abiertas.</p> : (
          <div className="overflow-x-auto"><table className="w-full text-xs">
            <thead><tr className="text-left text-slate-500 bg-slate-50"><th className="p-2">Equipo</th><th className="p-2">Punto</th><th className="p-2">Detalle</th><th className="p-2">Reportó</th><th className="p-2">Responsable del equipo</th><th className="p-2">OT</th><th className="p-2" /></tr></thead>
            <tbody>{t.novedades.map((n: R) => (
              <tr key={n.id} className="border-t border-slate-100" data-novedad-mc={n.descripcion}>
                <td className="p-2 font-bold">{n.codigo}</td>
                <td className="p-2">{n.critico && n.estado === 'falla' && <Pildora tipo="mal">CRÍTICA</Pildora>} <Pildora tipo={n.estado === 'falla' ? 'mal' : 'alerta'}>{n.estado === 'falla' ? 'Falla' : 'Observación'}</Pildora> {n.descripcion}</td>
                <td className="p-2">{n.comentario}<span className="block text-[10px] text-slate-400">{fechaHora(n.fecha)} · {fN(n.calificacion, 1)}/100</span></td>
                <td className="p-2">{n.reportado_por}</td>
                <td className="p-2 font-bold" data-responsable>{n.asignado || <span className="text-industrial-red">Sin operador</span>}</td>
                <td className="p-2">{n.ot_abierta_id ? <Link className="text-industrial-blue font-bold" to={`/ot/${n.ot_abierta_id}`}>{n.ot_abierta}</Link> : '—'}</td>
                <td className="p-2 text-right"><button className="btn-azul !py-1" data-atender={n.descripcion} onClick={() => setAtender(n)}>Atender</button></td>
              </tr>))}</tbody></table></div>)}
      </div>

      <div className="tarjeta p-4 space-y-3">
        <h4 className="font-extrabold text-sm text-industrial-navy"><i className="fa-solid fa-dolly mr-1" />Equipos</h4>
        <div className="grid grid-cols-1 md:grid-cols-2 xl:grid-cols-3 gap-3">
          {t.equipos.map((e: R) => (
            <div key={e.id} data-equipo-mc={e.codigo} className={'p-3 rounded-2xl border text-xs space-y-1 ' + (e.ultimo_resultado === 'no_apto' ? 'bg-red-50 border-red-300' : !e.revisado_hoy ? 'bg-amber-50 border-amber-200' : 'bg-slate-50 border-slate-200')}>
              <div className="flex justify-between items-center gap-2"><b className="text-sm">{e.codigo}</b>
                {e.ultimo_resultado ? <Pildora tipo={RESULTADO[e.ultimo_resultado].tono}>{RESULTADO[e.ultimo_resultado].n}</Pildora> : <Pildora tipo="neutro">Sin revisiones</Pildora>}</div>
              <p><b>Operador:</b> {e.operador || <span className="text-industrial-red font-bold">sin asignar</span>}</p>
              <p><b>Última:</b> {e.ultima_fecha ? `${fechaHora(e.ultima_fecha)} · ${fN(e.ultima_calificacion, 1)}/100 · ${e.ultimo_inspector}` : '—'}</p>
              <div className="flex flex-wrap gap-1 items-center">{!e.revisado_hoy && <Pildora tipo="alerta">Falta la revisión de hoy</Pildora>}{e.novedades > 0 && <Pildora tipo="mal">{e.novedades} novedad(es)</Pildora>}
                <button className="btn-gris !py-0.5 text-[11px] ml-auto" onClick={() => setRevisar(e)}><i className="fa-solid fa-clipboard-check" />Revisar</button></div>
            </div>))}
        </div>
      </div>

      <div className="tarjeta p-4 space-y-3">
        <h4 className="font-extrabold text-sm text-industrial-navy"><i className="fa-solid fa-users mr-1" />Cumplimiento por operador ({t.dias} días)</h4>
        {!t.operadores.length ? <p className="text-xs text-slate-400 italic">No hay usuarios con rol Operador de montacargas.</p> : (
          <div className="overflow-x-auto"><table className="w-full text-xs">
            <thead><tr className="text-left text-slate-500 bg-slate-50"><th className="p-2">Operador</th><th className="p-2">Equipos</th><th className="p-2 text-right">Revisiones</th><th className="p-2 text-right">Días con revisión</th><th className="p-2 text-right">Promedio</th><th className="p-2 text-right">NO APTO</th><th className="p-2">Hoy</th></tr></thead>
            <tbody>{t.operadores.map((o: R) => <tr key={o.id} className="border-t border-slate-100" data-operador-mc={o.nombre}>
              <td className="p-2 font-bold">{o.nombre}</td><td className="p-2">{o.equipos || '—'}</td><td className="p-2 text-right">{o.revisiones}</td><td className="p-2 text-right">{o.dias_con_revision}</td>
              <td className="p-2 text-right">{o.promedio == null ? '—' : fN(o.promedio, 1)}</td><td className="p-2 text-right">{o.no_aptos}</td>
              <td className="p-2">{o.equipos ? (o.pendiente_hoy ? <Pildora tipo="alerta">Falta</Pildora> : <Pildora tipo="ok">Al día</Pildora>) : '—'}</td></tr>)}</tbody></table></div>)}
      </div>
      {atender && <AtenderNovedad n={atender} puedeOT={tiene('operar_ot')} onCerrar={() => setAtender(null)} onListo={() => { setAtender(null); void cargar() }} />}
    </div>
  )
}

function AtenderNovedad({ n, puedeOT, onCerrar, onListo }: { n: R; puedeOT: boolean; onCerrar: () => void; onListo: () => void }) {
  const toast = useToast()
  const [txt, setTxt] = useState('')
  const [conOT, setConOT] = useState(!!n.ot_abierta_id)
  async function guardar() {
    try { ok(await supabase.rpc('atender_novedad_mc', { p_id: n.id, p_atencion: txt, p_ot: conOT ? n.ot_abierta_id : null })); toast('Novedad atendida', `${n.codigo} · ${n.descripcion}`); onListo() }
    catch (e) { toast('No se pudo guardar', mensajeError(e), 'alerta') }
  }
  return (
    <Modal titulo={`Atender novedad · ${n.codigo}`} icono="fa-wrench" onCerrar={onCerrar}
      pie={<><button className="btn-gris" onClick={onCerrar}>Cancelar</button><button className="btn-azul" data-guardar-atencion disabled={txt.trim().length < 3} onClick={guardar}>Guardar</button></>}>
      <p><b>{n.descripcion}</b> · {n.comentario}</p>
      <Fotos tabla="mc_inspeccion_items" registro={n.id} categoria="punto" carpeta={n.codigo} modulo="montacargas" puedeSubir={false} titulo="Fotos del operador" />
      <p className="text-slate-500">Reportó {n.reportado_por} · responsable del equipo: {n.asignado || 'sin operador'}</p>
      <Campo etiqueta="¿Qué se hizo?"><input className="campo-texto" aria-label="Qué se hizo" value={txt} onChange={e => setTxt(e.target.value)} placeholder="Ej. Se ajustó el espejo / se envió al taller" /></Campo>
      {n.ot_abierta_id ? <label className="flex items-center gap-2"><input type="checkbox" checked={conOT} onChange={e => setConOT(e.target.checked)} />Vincular a la OT abierta {n.ot_abierta}</label>
        : puedeOT && <Link className="text-industrial-blue font-bold" to="/ot/nueva"><i className="fa-solid fa-plus" /> Abrir una OT para este equipo</Link>}
    </Modal>
  )
}

// ======================================================================= Asignar operadores
function Asignar() {
  const { perfil } = useSesion()
  const toast = useToast()
  const puede = ['supervisor_montacargas', 'jefe_montacargas', 'maestro', 'gerente'].includes(perfil?.rol || '')
  const [t, setT] = useState<{ equipos: R[] } | null>(null)
  const [ops, setOps] = useState<R[]>([])
  const [hist, setHist] = useState<R[]>([])
  const [sel, setSel] = useState<Record<string, string>>({})
  const cargar = () => Promise.all([
    supabase.rpc('equipos_montacargas_asignar').then(r => setT({ equipos: (ok(r) || []) as R[] })),
    supabase.from('usuarios').select('id, nombre_completo').eq('rol', 'operador_montacargas').eq('activo', true).order('nombre_completo').then(r => setOps(ok(r) as R[])),
    supabase.from('mc_asignaciones').select('id, desde, hasta, motivo, vehiculos(codigo), operador:usuarios!mc_asignaciones_operador_id_fkey(nombre_completo)').order('desde', { ascending: false }).limit(50).then(r => setHist((r.data || []) as R[]))
  ]).catch(e => toast('No se pudo cargar', mensajeError(e), 'alerta'))
  useEffect(() => { void cargar() }, [])
  if (!t) return <Cargando />
  async function asignar(e: R) {
    const op = sel[e.id] ?? ''
    try { ok(await supabase.rpc('asignar_operador_mc', { p_vehiculo: e.id, p_operador: op || null, p_motivo: null })); toast(op ? 'Operador asignado' : 'Operador quitado', e.codigo); setSel(s => ({ ...s, [e.id]: undefined as never })); await cargar() }
    catch (x) { toast('No se pudo asignar', mensajeError(x), 'alerta') }
  }
  return (
    <div className="space-y-4">
      {!puede && <Aviso tipo="info">Solo el supervisor de montacarguistas (o gerencia) asigna operadores. Aquí puede ver quién tiene cada equipo.</Aviso>}
      {!ops.length && <Aviso tipo="alerta">No hay usuarios con rol “Operador de montacargas”. El maestro los crea en Maestros → Usuarios.</Aviso>}
      <div className="grid grid-cols-1 md:grid-cols-2 gap-3">
        {t.equipos.map((e: R) => {
          const v = sel[e.id] ?? (e.operador_id || '')
          return (
            <div key={e.id} className="tarjeta p-3 space-y-2 text-xs" data-asignar-equipo={e.codigo}>
              <div className="flex justify-between"><b className="text-sm">{e.codigo}</b><span className="text-slate-500">{e.asignado_desde ? `desde ${fecha(e.asignado_desde)}` : 'sin operador'}</span></div>
              <div className="flex gap-2">
                <select className="campo-texto flex-1" aria-label={`Operador de ${e.codigo}`} disabled={!puede} value={v} onChange={x => setSel(s => ({ ...s, [e.id]: x.target.value }))}>
                  <option value="">— Sin operador —</option>{ops.map(o => <option key={o.id} value={o.id}>{o.nombre_completo}</option>)}</select>
                {puede && <button className="btn-azul" data-guardar-asignacion={e.codigo} disabled={v === (e.operador_id || '')} onClick={() => asignar(e)}>Guardar</button>}
              </div>
            </div>)
        })}
      </div>
      <div className="tarjeta p-4 space-y-2">
        <h4 className="font-extrabold text-sm text-industrial-navy">Historial de asignaciones</h4>
        {!hist.length ? <p className="text-xs text-slate-400 italic">Sin asignaciones.</p> : <table className="w-full text-xs"><tbody>{hist.map(h => <tr key={h.id} className="border-t border-slate-100">
          <td className="p-1.5 font-bold">{h.vehiculos?.codigo}</td><td className="p-1.5">{h.operador?.nombre_completo}</td><td className="p-1.5">{fechaHora(h.desde)} → {h.hasta ? fechaHora(h.hasta) : <Pildora tipo="ok">vigente</Pildora>}</td><td className="p-1.5 text-slate-500">{h.motivo}</td></tr>)}</tbody></table>}
      </div>
    </div>
  )
}

// ======================================================================= Revisiones
function Revisiones() {
  const toast = useToast()
  const [l, setL] = useState<R[] | null>(null)
  const [ver, setVer] = useState<R | null>(null)
  const [det, setDet] = useState<R[] | null>(null)
  const [anular, setAnular] = useState('')
  const { tiene, perfil } = useSesion()
  const puedeAnular = tiene('montacargas')
  const puedeRevisar = tiene('montacargas') || perfil?.rol === 'solumar'
  const [comentRev, setComentRev] = useState('')
  const [soloSinRevisar, setSoloSinRevisar] = useState(perfil?.rol === 'solumar')
  // 078: fotos de cada revisión (del equipo y de los puntos con falla u observación)
  const [nFotos, setNFotos] = useState<Record<string, number>>({})
  const [conFotos, setConFotos] = useState(false)
  const [fotosItems, setFotosItems] = useState<Foto[]>([])
  useEffect(() => {
    if (!l?.length) return
    const ids = l.map(i => i.id)
    void (async () => {
      const gen = await leerFotos('mc_inspecciones', ids).catch(() => [] as Foto[])
      const its = (await supabase.from('mc_inspeccion_items').select('id,inspeccion_id').in('inspeccion_id', ids).in('estado', ['falla', 'observacion'])).data || []
      const fi = await leerFotos('mc_inspeccion_items', its.map((x: R) => x.id)).catch(() => [] as Foto[])
      const c: Record<string, number> = {}
      gen.forEach(f => { c[f.registro_origen_id] = (c[f.registro_origen_id] || 0) + 1 })
      fi.forEach(f => { const i = its.find((x: R) => x.id === f.registro_origen_id); if (i) c[i.inspeccion_id] = (c[i.inspeccion_id] || 0) + 1 })
      setNFotos(c)
    })()
  }, [l])
  useEffect(() => { setFotosItems([]); if (det?.length) void leerFotos('mc_inspeccion_items', det.map(d => d.id)).then(setFotosItems).catch(() => undefined) }, [det])
  const cargar = () => supabase.from('mc_inspecciones').select('*, vehiculos(codigo), operador:usuarios!mc_inspecciones_operador_id_fkey(nombre_completo), asignado:usuarios!mc_inspecciones_asignado_id_fkey(nombre_completo), revisor:usuarios!mc_inspecciones_revisada_por_fkey(nombre_completo)')
    .order('fecha', { ascending: false }).limit(300).then(r => setL(ok(r) as R[]), e => { toast('No se pudo cargar', mensajeError(e), 'alerta'); setL([]) })
  useEffect(() => { void cargar() }, [])
  useEffect(() => { setDet(null); setAnular(''); setComentRev(''); if (ver) supabase.from('mc_inspeccion_items').select('*').eq('inspeccion_id', ver.id).order('creado_en').then(r => setDet(ok(r) as R[])) }, [ver])
  if (!l) return <Cargando />
  async function marcarRevisada() {
    try { ok(await supabase.rpc('revisar_inspeccion_mc', { p_id: ver.id, p_comentario: comentRev })); toast('Revisión marcada como revisada', ver.vehiculos?.codigo); setVer(null); await cargar() }
    catch (e) { toast('No se pudo', mensajeError(e), 'alerta') }
  }
  async function hacerAnular() {
    try { ok(await supabase.rpc('anular_inspeccion_mc', { p_id: ver.id, p_motivo: anular })); toast('Revisión anulada', ver.vehiculos?.codigo); setVer(null); await cargar() }
    catch (e) { toast('No se pudo anular', mensajeError(e), 'alerta') }
  }
  return (
    <div className="space-y-2">
      <label className="flex items-center gap-2 text-xs font-bold text-slate-600"><input type="checkbox" data-solo-fotos checked={conFotos} onChange={e => setConFotos(e.target.checked)} />
        <i className="fa-solid fa-camera" />Solo las revisiones con fotos ({l.filter(i => nFotos[i.id]).length})</label>
      {puedeRevisar && <label className="flex items-center gap-2 text-xs font-bold text-slate-600"><input type="checkbox" data-sin-revisar checked={soloSinRevisar} onChange={e => setSoloSinRevisar(e.target.checked)} />
        <i className="fa-solid fa-eye" />Solo las que faltan revisar ({l.filter(i => !i.anulado && !i.revisada_en).length})</label>}
      {!l.length ? <p className="text-xs text-slate-400 italic">Sin revisiones.</p> : l.filter(i => (!conFotos || nFotos[i.id]) && (!soloSinRevisar || (!i.anulado && !i.revisada_en))).map(i => (
        <button key={i.id} onClick={() => setVer(i)} data-revision-fila={i.vehiculos?.codigo} className={'w-full text-left tarjeta p-3 flex flex-wrap items-center gap-x-3 gap-y-1 text-xs hover:shadow-md ' + (i.anulado ? 'opacity-50' : '')}>
          <b className="text-sm">{i.vehiculos?.codigo}</b><span className="text-slate-500">{fechaHora(i.fecha)}{i.turno ? ` · ${i.turno}` : ''}</span>
          <Pildora tipo={RESULTADO[i.resultado].tono}>{RESULTADO[i.resultado].n}</Pildora>{i.anulado && <Pildora tipo="neutro">ANULADA</Pildora>}
          <b>{fN(i.calificacion, 1)}/100</b><span>{i.operador?.nombre_completo}</span>
          <span className="text-slate-500 flex-1">Horómetro {fN(i.horometro, 1)}</span>
          {i.fallas + i.observaciones > 0 && <Pildora tipo="alerta">{i.fallas} falla(s) · {i.observaciones} obs.</Pildora>}
          {i.revisada_en ? <Pildora tipo="ok"><span data-revisada><i className="fa-solid fa-check-double mr-1" />REVISADA</span></Pildora> : !i.anulado && <Pildora tipo="neutro">Por revisar</Pildora>}
          {nFotos[i.id] > 0 && <Pildora tipo="info"><span data-n-fotos={nFotos[i.id]}><i className="fa-solid fa-camera mr-1" />{nFotos[i.id]}</span></Pildora>}
        </button>))}
      {ver && <Modal titulo={`Revisión 360 · ${ver.vehiculos?.codigo}`} icono="fa-clipboard-check" ancho="max-w-2xl" onCerrar={() => setVer(null)}>
        <p>{fechaHora(ver.fecha)} · <b>{fN(ver.calificacion, 1)}/100</b> · <Pildora tipo={RESULTADO[ver.resultado].tono}>{RESULTADO[ver.resultado].n}</Pildora></p>
        <p>Hizo: <b>{ver.operador?.nombre_completo}</b> · Operador asignado: <b>{ver.asignado?.nombre_completo || '—'}</b> · Horómetro {fN(ver.horometro, 1)}</p>
        {ver.comentario && <p className="italic">“{ver.comentario}”</p>}
        {ver.anulado && <Aviso tipo="alerta">Anulada: {ver.anulado_motivo}</Aviso>}
        <div className="border-y border-slate-100 py-3" data-fotos-revision><Fotos titulo="Fotos del equipo" tabla="mc_inspecciones" registro={ver.id} categoria="revision360" carpeta={ver.vehiculos?.codigo || 'montacargas'} modulo="montacargas"
          puedeSubir={!ver.anulado && (puedeAnular || ver.operador_id === perfil?.id)} /></div>
        <p className="text-[10px] text-slate-400">Toque una foto para verla en grande.</p>
        {!det ? <Cargando /> : <table className="w-full text-xs"><tbody>{[...det].sort((x, y) => ORDEN_ESTADO(x.estado) - ORDEN_ESTADO(y.estado)).map(d => <tr key={d.id} className="border-t border-slate-100">
          <td className="p-1.5">{d.critico && <i className="fa-solid fa-triangle-exclamation text-industrial-red mr-1" />}{d.descripcion}<span className="block text-[10px] text-slate-400">{d.grupo}</span></td>
          <td className="p-1.5"><Pildora tipo={d.estado === 'bien' ? 'ok' : d.estado === 'falla' ? 'mal' : d.estado === 'observacion' ? 'alerta' : 'neutro'}>{ESTADOS.find(e => e.k === d.estado)?.n}</Pildora></td>
          <td className="p-1.5">{d.comentario}{d.atendida && <span className="block text-emerald-700">✔ {d.atencion}</span>}
            {fotosItems.some(f => f.registro_origen_id === d.id) && <div className="flex flex-wrap gap-1.5 mt-1" data-fotos-punto>{fotosItems.filter(f => f.registro_origen_id === d.id).map(f => <Miniatura key={f.id} f={f} />)}</div>}</td></tr>)}</tbody></table>}

        {ver.revisada_en && <Aviso tipo="ok"><span data-revisada-detalle>Revisada el {fechaHora(ver.revisada_en)}{ver.revisor?.nombre_completo ? ` por ${ver.revisor.nombre_completo}` : ''}{ver.revision_comentario ? `: “${ver.revision_comentario}”` : '.'}</span></Aviso>}
        {puedeRevisar && !ver.anulado && !ver.revisada_en && <div className="flex flex-wrap gap-2 border-t border-slate-100 pt-3" data-marcar-revisada>
          <input aria-label="Comentario de la revisión" className="campo-texto flex-1 min-w-[200px]" placeholder="Comentario (opcional)" value={comentRev} onChange={e => setComentRev(e.target.value)} />
          <button className="btn-verde" onClick={() => void marcarRevisada()}><i className="fa-solid fa-check-double" />Marcar como revisada</button></div>}
        {puedeAnular && !ver.anulado && <div className="flex gap-2"><input className="campo-texto flex-1" placeholder="Motivo para anular" value={anular} onChange={e => setAnular(e.target.value)} />
          <button className="btn-peligro" disabled={anular.trim().length < 3} onClick={hacerAnular}>Anular</button></div>}
      </Modal>}
    </div>
  )
}

// ======================================================================= OT de montacargas
function OTMontacargas() {
  const [l, setL] = useState<R[] | null>(null)
  useEffect(() => {
    supabase.from('v_ot_lista').select('*').eq('es_montacargas', true).order('fecha_apertura', { ascending: false }).limit(200).then(r => setL(ok(r) as R[]), () => setL([]))
  }, [])
  if (!l) return <Cargando />
  const abiertas = l.filter(o => !o.anulado && o.estado !== 'entregado')
  return (
    <div className="space-y-3">
      <p className="text-xs text-slate-500">Órdenes de trabajo de montacargas ({abiertas.length} abiertas). En <Link className="text-industrial-blue font-bold" to="/ot?equipo=montacargas">Órdenes de trabajo</Link> también se filtran con “Montacargas”.</p>
      {!l.length ? <p className="text-xs text-slate-400 italic">No hay OT de montacargas.</p> : (
        <div className="grid grid-cols-1 md:grid-cols-2 xl:grid-cols-3 gap-3">{l.map(o => (
          <Link key={o.id} to={`/ot/${o.id}`} data-ot-mc={o.numero} className={'p-3 rounded-2xl border text-xs space-y-1 hover:shadow-md ' + (o.anulado ? 'opacity-50 bg-slate-50' : 'bg-amber-50 border-amber-300')}>
            <div className="flex justify-between"><b className="text-sm">{o.codigo}</b><span className="font-mono font-bold">{o.numero}</span></div>
            <p>{fecha(o.fecha_apertura)} · {o.anulado ? 'Anulada' : nombreEstado(o.estado)}</p>
            <p className="text-slate-500">{o.trabajos_mecanica} mecánica · {o.trabajos_soldadura} soldadura</p>
          </Link>))}</div>)}
    </div>
  )
}

// ======================================================================= Checklist (puntos)
function Checklist() {
  const { perfil } = useSesion()
  const toast = useToast()
  const puede = perfil?.rol === 'maestro'
  const [l, setL] = useState<R[] | null>(null)
  const [ed, setEd] = useState<R | null>(null)
  const cargar = () => supabase.from('mc_checklist_items').select('*').order('orden').then(r => setL(ok(r) as R[]))
  useEffect(() => { void cargar() }, [])
  if (!l) return <Cargando />
  async function guardar() {
    try { ok(await supabase.rpc('guardar_item_checklist_mc', { p: ed })); toast('Punto guardado', ed.descripcion); setEd(null); await cargar() }
    catch (e) { toast('No se pudo guardar', mensajeError(e), 'alerta') }
  }
  const grupos = [...new Set(l.map(i => i.grupo))]
  return (
    <div className="space-y-3">
      <div className="flex justify-between items-center gap-2"><p className="text-xs text-slate-500">{l.filter(i => i.activo).length} puntos activos. Crítico = si falla, el equipo queda NO APTO. Los puntos no se borran: se desactivan.</p>
        {puede && <button className="btn-azul" data-nuevo-punto onClick={() => setEd({ grupo: grupos[0] || '', descripcion: '', critico: false })}><i className="fa-solid fa-plus" />Nuevo punto</button>}</div>
      <div className="tarjeta overflow-x-auto"><table className="w-full text-xs">
        <thead><tr className="text-left text-slate-500 bg-slate-50"><th className="p-2">#</th><th className="p-2">Grupo</th><th className="p-2">Punto</th><th className="p-2">Crítico</th><th className="p-2">Estado</th><th className="p-2" /></tr></thead>
        <tbody>{l.map(i => <tr key={i.id} className={'border-t border-slate-100 ' + (i.activo ? '' : 'opacity-50')} data-item-checklist={i.descripcion}>
          <td className="p-2">{i.orden}</td><td className="p-2">{i.grupo}</td><td className="p-2 font-bold">{i.descripcion}</td>
          <td className="p-2">{i.critico ? <Pildora tipo="mal">Crítico</Pildora> : '—'}</td><td className="p-2">{i.activo ? 'Activo' : 'Inactivo'}</td>
          <td className="p-2 text-right">{puede && <button className="btn-gris !py-1" onClick={() => setEd({ id: i.id, grupo: i.grupo, descripcion: i.descripcion, critico: i.critico, orden: i.orden, activo: i.activo })}>Editar</button>}</td></tr>)}</tbody>
      </table></div>
      {ed && <Modal titulo={ed.id ? 'Editar punto' : 'Nuevo punto'} icono="fa-clipboard-check" onCerrar={() => setEd(null)}
        pie={<><button className="btn-gris" onClick={() => setEd(null)}>Cancelar</button><button className="btn-azul" data-guardar-punto disabled={ed.descripcion.trim().length < 3 || !ed.grupo.trim()} onClick={guardar}>Guardar</button></>}>
        <Campo etiqueta="Grupo"><input className="campo-texto" list="grupos-mc" value={ed.grupo} onChange={e => setEd({ ...ed, grupo: e.target.value })} /><datalist id="grupos-mc">{grupos.map(g => <option key={g} value={g} />)}</datalist></Campo>
        <Campo etiqueta="Punto a revisar"><input className="campo-texto" aria-label="Punto a revisar" value={ed.descripcion} onChange={e => setEd({ ...ed, descripcion: e.target.value })} /></Campo>
        <label className="flex items-center gap-2"><input type="checkbox" checked={!!ed.critico} onChange={e => setEd({ ...ed, critico: e.target.checked })} />Crítico (si falla, NO APTO)</label>
        {ed.id && <label className="flex items-center gap-2"><input type="checkbox" checked={ed.activo !== false} onChange={e => setEd({ ...ed, activo: e.target.checked })} />Activo</label>}
      </Modal>}
    </div>
  )
}
