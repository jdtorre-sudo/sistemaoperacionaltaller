/* eslint-disable @typescript-eslint/no-explicit-any */
// Cuadrilla de controlistas: unidades por atacar (sin chofer y no paradas), recorridos, revisión en sitio
// (la misma del acta: accesorios, llantas, daños) y listado de unidades listas para asignación.
import Fotos from '../components/Fotos'
import TableroCamiones from '../components/TableroCamiones'
import { useEffect, useMemo, useState } from 'react'
import { Link } from 'react-router-dom'
import { useFiltroUrl } from '../lib/navegacion'
import { useSesion } from '../lib/sesion'
import { supabase } from '../lib/supabase'
import { cargarCatalogos, invalidarCatalogos, tipoDe, type Catalogos } from '../lib/catalogos'
import { COMBUSTIBLE, ESTADOS_VEHICULO, fecha, fechaHora, hoyISO, uuid } from '../lib/formato'
import { exportarExcel, type Seccion } from '../lib/tableros'
import { rpc } from '../lib/personal'
import { leerLista } from '../lib/ot'
import { borrarBorrador, guardarBorrador, leerBorrador } from '../lib/cola'
import { danosVigentes, llantasActuales } from '../lib/actas'
import { ejesDe, todasLasPosiciones, type FilaLlanta } from '../lib/llantas'
import { esc, imprimirDocumento, tablaHtml } from '../lib/imprimir'
import type { Dano, FilaChecklist } from '../lib/tipos'
import Checklist, { checklistCompleto } from '../components/Checklist'
import DiagramaDanos from '../components/Diagrama'
import DiagramaLlantas from '../components/Llantas'
import { Aviso, Campo, Cargando, Modal, Pildora, Segmentado, useMensaje, useToast } from '../components/ui'
import { ChipsFiltro, Tarjeta } from '../components/TablaKardex'

type R = any
const RES: Record<string, [string, 'ok' | 'alerta' | 'mal']> = { lista: ['LISTA PARA ASIGNACIÓN', 'ok'], observaciones: ['CON OBSERVACIONES', 'alerta'], no_apta: ['NO APTA', 'mal'] }

export default function Cuadrilla() {
  const toast = useToast()
  const { perfil } = useSesion()
  const jefe = !!perfil && ['maestro', 'gerente', 'supervisor'].includes(perfil.rol)
  const [pend, setPend] = useState<R[] | null>(null)
  const [recs, setRecs] = useState<R[]>([])
  const [revs, setRevs] = useState<R[]>([])
  const [listas, setListas] = useState<R[]>([])
  const [ver, setVer] = useFiltroUrl('ver', 'camiones')
  const [recarga, setRecarga] = useState(0)
  const [sel, setSel] = useState<string[]>([])
  const [armar, setArmar] = useState<string[] | null>(null)
  const [revisar, setRevisar] = useState<null | { vehiculo_id: string; codigo: string; recorrido_id?: string }>(null)
  const cargar = async () => {
    const [p, r, v, l] = await Promise.all([supabase.from('v_cuadrilla_pendientes').select('*').order('codigo'),
      supabase.from('cuadrilla_recorridos').select('*, cuadrilla_recorrido_unidades(vehiculo_id, orden, vehiculos(codigo, placa, marca, modelo, estado))').eq('anulado', false).order('fecha', { ascending: false }).limit(30),
      supabase.from('v_cuadrilla_revisiones').select('*').eq('anulado', false).order('fecha_hora', { ascending: false }).limit(200),
      supabase.from('vehiculos').select('id, codigo, placa, marca, modelo, tonelaje, capacidad_bines, estado_desde').eq('estado', 'disponible').order('codigo')])
    setPend((p.data || []) as R[]); setRecs((r.data || []) as R[]); setRevs((v.data || []) as R[]); setListas((l.data || []) as R[])
  }
  useEffect(() => { void cargar() }, [])
  if (!pend) return <Cargando />
  const abiertos = recs.filter(r => r.estado === 'abierto')
  const ultRev = (vid: string, rec?: string) => revs.find(x => x.vehiculo_id === vid && (!rec || x.recorrido_id === rec))
  const imprimirListas = () => imprimirDocumento('Unidades listas para asignación', fecha(hoyISO()), `<p>${listas.length} unidades revisadas por la cuadrilla, sin chofer y operativas.</p>` +
    tablaHtml(['Unidad', 'Placa', 'Marca / modelo', 'Tonelaje', 'Bines', 'Revisada', 'Resultado', 'Observación'], listas.map(v => { const r = ultRev(v.id); return [`<b>${esc(v.codigo)}</b>`, esc(v.placa || ''), esc([v.marca, v.modelo].filter(Boolean).join(' ')), v.tonelaje ?? '', v.capacidad_bines ?? '',
      r ? fechaHora(r.fecha_hora) : '', r ? RES[r.resultado][0] : '', esc(r?.observacion || '')] })))
  const textoWhatsApp = () => `*Unidades listas para asignación · ${fecha(hoyISO())}*\n` + listas.map(v => { const r = ultRev(v.id); return `• ${v.codigo}${v.placa ? ' (' + v.placa + ')' : ''}${r?.resultado === 'observaciones' ? ' ⚠ ' + r.observacion : ''}` }).join('\n')
  return (
    <div className="space-y-3">
      {ver !== 'camiones' && <div className="grid grid-cols-2 lg:grid-cols-4 gap-2">
        <Tarjeta k="Por atacar" v={pend.length} s="sin chofer y no paradas" tono="alerta" />
        <Tarjeta k="Recorridos abiertos" v={abiertos.length} tono="azul" />
        <Tarjeta k="Listas para asignación" v={listas.length} s="revisadas, sin chofer" tono="ok" />
        <Tarjeta k="Revisadas hoy" v={revs.filter(r => String(r.fecha_hora).slice(0, 10) === hoyISO()).length} s={`${revs.filter(r => String(r.fecha_hora).slice(0, 10) === hoyISO() && r.resultado === 'no_apta').length} no aptas → parados`} />
      </div>}
      <ChipsFiltro opciones={[['camiones', 'Camiones'], ['recorridos', 'Recorridos'], ['atacar', `Por atacar (${pend.length})`], ['listas', `Listas para asignación (${listas.length})`], ['revisiones', 'Revisiones'], ['bitacora', 'Bitácora del día']]} valor={ver} onChange={setVer} />

      {ver === 'bitacora' && <Bitacora />}

      {ver === 'camiones' && <TableroCamiones jefe={jefe} recarga={recarga} onRevisar={setRevisar} onArmar={ids => setArmar(ids)} />}

      {ver === 'atacar' && <div className="space-y-2">
        <p className="text-xs text-slate-500">Unidades propias sin chofer que no están paradas, más las que entraron a parados por pasar los días sin chofer. El supervisor, con los controlistas, elige cuáles revisar y arma el recorrido.</p>
        {jefe && <button type="button" className="btn-rojo" disabled={!sel.length} onClick={() => setArmar(sel)}><i className="fa-solid fa-route" />Armar recorrido con {sel.length} unidad(es)</button>}
        <div className="tarjeta overflow-x-auto"><table className="w-full text-xs" data-por-atacar>
          <thead className="bg-slate-50 text-[10px] uppercase text-slate-500"><tr>{jefe && <th className="p-2 w-6"><input type="checkbox" aria-label="Todas" checked={sel.length === pend.length && pend.length > 0} onChange={e => setSel(e.target.checked ? pend.map(p => p.id) : [])} /></th>}<th className="p-2 text-left">Unidad</th><th className="p-2 text-left">Marca</th><th className="p-2 text-left">Estado</th><th className="p-2 text-left">Última revisión</th><th className="p-2 text-left">En taller / recorrido</th><th /></tr></thead>
          <tbody className="divide-y divide-slate-100">{pend.map(p => <tr key={p.id} data-pendiente={p.codigo}>
            {jefe && <td className="p-2"><input type="checkbox" aria-label={`Elegir ${p.codigo}`} checked={sel.includes(p.id)} onChange={e => setSel(e.target.checked ? [...sel, p.id] : sel.filter(x => x !== p.id))} /></td>}
            <td className="p-2"><Link className="font-bold text-industrial-blue" to={`/flota/${p.id}`}>{p.codigo}</Link> <span className="text-slate-400">{p.placa}</span></td><td className="p-2">{p.marca}</td>
            <td className="p-2"><Pildora tipo={p.parado_sin_chofer ? 'mal' : p.estado === 'disponible' ? 'info' : 'neutro'}>{p.parado_sin_chofer ? 'PARADA SIN CHOFER' : p.estado === 'disponible' ? 'DISPONIBLE' : 'SIN CHOFER'}</Pildora></td>
            <td className="p-2">{p.ultima_revision ? <>{fecha(p.ultima_revision)} · <Pildora tipo={RES[p.ultimo_resultado][1]}>{RES[p.ultimo_resultado][0]}</Pildora></> : <span className="text-slate-400">nunca</span>}</td>
            <td className="p-2">{p.en_taller && <Pildora tipo="alerta">OT ABIERTA</Pildora>}{p.en_recorrido && <span className="text-slate-500"> recorrido {fecha(p.en_recorrido)}</span>}</td>
            <td className="p-2"><button type="button" className="btn-gris !py-0.5" onClick={() => setRevisar({ vehiculo_id: p.id, codigo: p.codigo })}>Revisar</button></td></tr>)}
            {!pend.length && <tr><td colSpan={7} className="p-4 text-center text-slate-400">Todas las unidades tienen chofer o están paradas.</td></tr>}</tbody></table></div>
      </div>}

      {ver === 'recorridos' && <div className="space-y-3">
        {!recs.length && <Aviso tipo="info">No hay recorridos. En <b>Por atacar</b> elija las unidades y arme el recorrido.</Aviso>}
        {recs.map(r => { const us = (r.cuadrilla_recorrido_unidades || []).sort((a: R, b: R) => a.orden - b.orden); const hechas = us.filter((u: R) => ultRev(u.vehiculo_id, r.id)).length; return (
          <div key={r.id} className="tarjeta p-3 space-y-2" data-recorrido={r.lugar || r.fecha}>
            <div className="flex flex-wrap items-center gap-2 text-xs"><i className="fa-solid fa-route text-industrial-navy" /><b>{fecha(r.fecha)}</b><span>{r.lugar}</span><span className="text-slate-500">{r.integrantes}</span>
              <Pildora tipo={r.estado === 'abierto' ? 'alerta' : 'ok'}>{r.estado === 'abierto' ? `${hechas} de ${us.length} revisadas` : 'CERRADO'}</Pildora><span className="flex-1" />
              {r.estado === 'abierto' && <button type="button" className="btn-gris !py-1" onClick={async () => { await rpc('cerrar_recorrido', { p_id: r.id }); toast('Recorrido cerrado'); await cargar() }}>Cerrar recorrido</button>}</div>
            <div className="grid sm:grid-cols-2 lg:grid-cols-3 gap-2">{us.map((u: R) => { const rv = ultRev(u.vehiculo_id, r.id); return (
              <div key={u.vehiculo_id} className={'border rounded-xl p-2 text-xs flex items-center gap-2 ' + (rv ? (rv.resultado === 'no_apta' ? 'border-red-200 bg-red-50' : rv.resultado === 'lista' ? 'border-emerald-200 bg-emerald-50' : 'border-amber-200 bg-amber-50') : 'border-slate-200')}>
                <div className="flex-1"><b>{u.vehiculos?.codigo}</b> <span className="text-slate-400">{u.vehiculos?.placa}</span>{rv && <div><Pildora tipo={RES[rv.resultado][1]}>{RES[rv.resultado][0]}</Pildora></div>}</div>
                {!rv && r.estado === 'abierto' && <button type="button" className="btn-rojo !py-1" aria-label={`Revisar ${u.vehiculos?.codigo}`} onClick={() => setRevisar({ vehiculo_id: u.vehiculo_id, codigo: u.vehiculos?.codigo, recorrido_id: r.id })}>Revisar</button>}
              </div>) })}</div>
          </div>) })}
      </div>}

      {ver === 'listas' && <div className="space-y-2">
        <div className="flex flex-wrap gap-2"><button type="button" className="btn-gris" onClick={imprimirListas}><i className="fa-solid fa-print" />Imprimir / PDF</button>
          <a className="btn-gris" target="_blank" rel="noreferrer" href={`https://wa.me/?text=${encodeURIComponent(textoWhatsApp())}`}><i className="fa-brands fa-whatsapp" />Enviar por WhatsApp</a></div>
        <p className="text-xs text-slate-500">Al hacer el acta de entrega a un chofer, la unidad sale de esta lista y pasa a activa.</p>
        <div className="tarjeta overflow-x-auto"><table className="w-full text-xs" data-listas>
          <thead className="bg-slate-50 text-[10px] uppercase text-slate-500"><tr><th className="p-2 text-left">Unidad</th><th className="p-2 text-left">Marca / modelo</th><th className="p-2 text-right">Tonelaje</th><th className="p-2 text-right">Bines</th><th className="p-2 text-left">Revisión</th><th className="p-2 text-left">Observación</th></tr></thead>
          <tbody className="divide-y divide-slate-100">{listas.map(v => { const r = ultRev(v.id); return <tr key={v.id} data-lista={v.codigo}><td className="p-2"><Link className="font-bold text-industrial-blue" to={`/flota/${v.id}`}>{v.codigo}</Link> <span className="text-slate-400">{v.placa}</span></td>
            <td className="p-2">{[v.marca, v.modelo].filter(Boolean).join(' ')}</td><td className="p-2 text-right">{v.tonelaje ?? ''}</td><td className="p-2 text-right">{v.capacidad_bines ?? ''}</td>
            <td className="p-2">{r ? <>{fechaHora(r.fecha_hora)} <Pildora tipo={RES[r.resultado][1]}>{RES[r.resultado][0]}</Pildora></> : '—'}</td><td className="p-2">{r?.observacion}</td></tr> })}
            {!listas.length && <tr><td colSpan={6} className="p-4 text-center text-slate-400">No hay unidades disponibles para asignar.</td></tr>}</tbody></table></div>
      </div>}

      {ver === 'revisiones' && <div className="tarjeta overflow-x-auto"><table className="w-full text-xs">
        <thead className="bg-slate-50 text-[10px] uppercase text-slate-500"><tr><th className="p-2 text-left">Fecha</th><th className="p-2 text-left">Unidad</th><th className="p-2 text-left">Resultado</th><th className="p-2 text-left">Observación</th><th className="p-2 text-right">Accesorios</th><th className="p-2 text-right">Daños</th><th className="p-2 text-left">Revisó</th></tr></thead>
        <tbody className="divide-y divide-slate-100">{revs.map(r => <tr key={r.id}><td className="p-2">{fechaHora(r.fecha_hora)}</td><td className="p-2 font-bold">{r.codigo}</td><td className="p-2"><Pildora tipo={RES[r.resultado][1]}>{RES[r.resultado][0]}</Pildora></td>
          <td className="p-2">{r.observacion}</td><td className="p-2 text-right">{r.accesorios_novedad}</td><td className="p-2 text-right">{r.danos}</td><td className="p-2">{r.revisado_por}</td></tr>)}</tbody></table></div>}

      {armar && <ModalRecorrido ids={armar} pend={pend} onCerrar={() => setArmar(null)} onListo={async () => { toast('Recorrido armado'); setArmar(null); setSel([]); setVer('recorridos'); await cargar() }} />}
      {revisar && <RevisionCuadrilla {...revisar} onCerrar={() => setRevisar(null)} onListo={async (m, t) => { toast(m, undefined, t); setRevisar(null); invalidarCatalogos(); setRecarga(x => x + 1); await cargar() }} />}
    </div>
  )
}

function ModalRecorrido({ ids, pend, onCerrar, onListo }: { ids: string[]; pend: R[]; onCerrar: () => void; onListo: () => Promise<void> }) {
  const msg = useMensaje()
  const [v, setV] = useState({ fecha: hoyISO(), lugar: '', integrantes: '', observacion: '' })
  return (
    <Modal titulo="Armar recorrido de la cuadrilla" icono="fa-route" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" onClick={async () => { try { await rpc('crear_recorrido', { p: { ...v, vehiculos: ids } }); await onListo() } catch (e) { msg.mal((e as Error).message) } }}>Armar recorrido</button></>}>
      <p className="text-xs">{ids.map(id => pend.find(p => p.id === id)?.codigo).join(', ')}</p>
      <div className="grid grid-cols-2 gap-3"><Campo etiqueta="Fecha"><input type="date" className="campo-texto" value={v.fecha} onChange={e => setV({ ...v, fecha: e.target.value })} /></Campo>
        <Campo etiqueta="Lugar"><input aria-label="Lugar" className="campo-texto" placeholder="Ej. Patio norte, Barrio Lindo" value={v.lugar} onChange={e => setV({ ...v, lugar: e.target.value })} /></Campo></div>
      <Campo etiqueta="Controlistas de la cuadrilla"><input className="campo-texto" value={v.integrantes} onChange={e => setV({ ...v, integrantes: e.target.value })} /></Campo>
      <Campo etiqueta="Observación"><input className="campo-texto" value={v.observacion} onChange={e => setV({ ...v, observacion: e.target.value })} /></Campo>
      {msg.vista}
    </Modal>
  )
}

interface Borrador { id_local: string; resultado?: string; observacion?: string; lectura?: string; combustible?: string; checklist: FilaChecklist[]; llantas: Record<string, FilaLlanta>; danos: Dano[]; categoria?: string; tipo_id?: string; repuestos?: string }

function RevisionCuadrilla({ vehiculo_id, codigo, recorrido_id, onCerrar, onListo }: { vehiculo_id: string; codigo: string; recorrido_id?: string; onCerrar: () => void; onListo: (m: string, t?: 'ok' | 'alerta') => Promise<void> }) {
  const msg = useMensaje()
  const clave = 'cuadrilla-' + vehiculo_id
  const [cat, setCat] = useState<Catalogos | null>(null)
  const [b, setB] = useState<Borrador | null>(null)
  const [paso, setPaso] = useState(1)
  const [actuales, setActuales] = useState<Record<string, FilaLlanta>>({})
  const [vigentes, setVigentes] = useState<Dano[]>([])
  const [tipos, setTipos] = useState<R[]>([]), [cats, setCats] = useState<string[]>([])
  const [ocupado, setOcupado] = useState(false)
  useEffect(() => {
    cargarCatalogos().then(setCat)
    leerBorrador<Borrador>(clave).then(d => setB(d?.id_local ? d : { id_local: uuid(), checklist: [], llantas: {}, danos: [] }))
    llantasActuales(vehiculo_id).then(setActuales).catch(() => setActuales({})); danosVigentes(vehiculo_id).then(setVigentes).catch(() => setVigentes([]))
    supabase.from('parados_tipos').select('id, nombre').eq('activo', true).order('orden').then(r => setTipos((r.data || []) as R[])); leerLista('categoria_parado').then(setCats)
  }, [vehiculo_id])
  const cambiar = (c: Partial<Borrador>) => setB(p => { const n = { ...p!, ...c }; void guardarBorrador(clave, n); return n })
  const veh = cat?.vehiculos.find(v => v.id === vehiculo_id)
  const tv = cat ? tipoDe(cat, veh) : undefined
  const conf = cat?.ejes.find(e => e.id === veh?.configuracion_ejes_id)
  const ejes = useMemo(() => ejesDe(conf?.numero_ejes || 2, conf?.numero_llantas || 6), [conf])
  const items = useMemo(() => cat?.items.filter(i => i.activo && (!i.tipo_vehiculo_id || i.tipo_vehiculo_id === veh?.tipo_vehiculo_id)) || [], [cat, veh])
  if (!cat || !b) return <Modal titulo={`Revisión · ${codigo}`} onCerrar={onCerrar}><Cargando /></Modal>
  const PASOS = ['Accesorios', 'Llantas', 'Daños', 'Resultado']
  const posiciones = todasLasPosiciones(ejes)
  const validar = (p: number): string | null => {
    if (p === 1) return checklistCompleto(items, b.checklist)
    if (p === 2) { const f = posiciones.filter(x => !b.llantas[x]); if (f.length) return `Faltan ${f.length} llantas por revisar.` }
    if (p === 3 && b.danos.some(d => !d.descripcion?.trim())) return 'Escriba la descripción de cada daño marcado.'
    if (p === 4) { if (!b.resultado) return 'Elija el resultado.'; if (b.resultado !== 'lista' && !b.observacion?.trim()) return 'Escriba las novedades de la unidad.' }
    return null
  }
  async function guardar() {
    const e = [1, 2, 3, 4].map(validar).find(Boolean); if (e) { msg.mal(e!); return }
    setOcupado(true)
    try {
      const r = await rpc('registrar_revision_cuadrilla', { p: { id_local: b!.id_local, recorrido_id: recorrido_id || null, vehiculo_id, lectura: b!.lectura ? Number(b!.lectura) : null, combustible: b!.combustible || null,
        checklist: b!.checklist, llantas: posiciones.map(p => b!.llantas[p]).filter(Boolean), danos: b!.danos, resultado: b!.resultado, observacion: b!.observacion || null,
        parado: { tipo_id: b!.tipo_id || null, categoria: b!.categoria || null, repuestos_faltantes: b!.repuestos || null } } }) as R
      await borrarBorrador(clave)
      await onListo(r.resultado === 'no_apta' ? `${codigo}: no apta, entró a la tabla de parados` : `${codigo}: ${r.resultado === 'lista' ? 'lista para asignación' : 'con observaciones (disponible)'}`, r.resultado === 'no_apta' ? 'alerta' : 'ok')
    } catch (x) { msg.mal((x as Error).message) }
    setOcupado(false)
  }
  return (
    <Modal titulo={`Revisión en sitio · ${codigo}${veh?.placa ? ' · ' + veh.placa : ''}`} icono="fa-clipboard-check" ancho="max-w-4xl" onCerrar={onCerrar}
      pie={<>{paso > 1 && <button type="button" className="btn-gris" onClick={() => setPaso(paso - 1)}><i className="fa-solid fa-arrow-left" />Atrás</button>}<span className="flex-1" />
        {paso < 4 ? <button type="button" className="btn-rojo" onClick={() => { const e = validar(paso); if (e) msg.mal(e); else { msg.limpiar?.(); setPaso(paso + 1) } }}>Siguiente: {PASOS[paso]}<i className="fa-solid fa-arrow-right" /></button>
          : <button type="button" className="btn-rojo" disabled={ocupado} onClick={() => void guardar()}><i className="fa-solid fa-floppy-disk" />{ocupado ? 'Guardando…' : 'Guardar revisión'}</button>}</>}>
      <div className="flex flex-wrap gap-1">{PASOS.map((p, i) => <span key={p} className={'px-3 py-1 rounded-xl text-xs font-bold border ' + (i + 1 === paso ? 'bg-industrial-navy text-white border-industrial-navy' : i + 1 < paso ? 'bg-emerald-50 text-emerald-700 border-emerald-200' : 'bg-white text-slate-400 border-slate-200')}>{i + 1}. {p}</span>)}</div>
      {paso === 1 && <Checklist items={items} valores={b.checklist} onChange={v => cambiar({ checklist: v })} />}
      {paso === 2 && <DiagramaLlantas ejes={ejes} valores={b.llantas} previos={Object.keys(actuales).length ? actuales : undefined} onChange={v => cambiar({ llantas: v })} titulo="Estado de las llantas" />}
      {paso === 3 && tv && <><p className="text-xs text-slate-500">{vigentes.length ? `En gris, los ${vigentes.length} daños que ya tenía. ` : ''}Toque el dibujo para marcar daños nuevos.</p>
        <DiagramaDanos diagrama={tv.diagrama} danos={b.danos} previos={vigentes} onChange={d => cambiar({ danos: d })} numeroInicial={vigentes.length + 1} />
        <Fotos titulo="Fotos de la revisión (llantas, daños, accesorios)" tabla="vehiculos" registro={vehiculo_id} categoria="revision" carpeta={codigo} modulo="flota" puedeSubir={true} /></>}
      {paso === 4 && <div className="space-y-3">
        <Campo etiqueta="Resultado de la revisión"><Segmentado opciones={[{ k: 'lista', n: '✓ Lista para asignación' }, { k: 'observaciones', n: '⚠ Con observaciones' }, { k: 'no_apta', n: '✗ No apta' }]} valor={b.resultado} onChange={k => cambiar({ resultado: k })} /></Campo>
        <Campo etiqueta={b.resultado === 'lista' ? 'Observación (opcional)' : 'Novedades de la unidad'}><textarea aria-label="Observación de la revisión" className="campo-texto" rows={2} value={b.observacion || ''} onChange={e => cambiar({ observacion: e.target.value })} /></Campo>
        <div className="grid grid-cols-2 gap-3"><Campo etiqueta="Kilometraje (opcional)"><input className="campo-texto" inputMode="decimal" value={b.lectura || ''} onChange={e => cambiar({ lectura: e.target.value.replace(/[^\d.]/g, '') })} /></Campo>
          <Campo etiqueta="Combustible (opcional)"><Segmentado opciones={COMBUSTIBLE.map(c => ({ k: c, n: c }))} valor={b.combustible} onChange={k => cambiar({ combustible: k })} /></Campo></div>
        {b.resultado === 'no_apta' && <div className="border-2 border-industrial-red rounded-2xl p-3 space-y-2"><p className="text-xs font-bold text-industrial-red">La unidad entra a la tabla de parados</p>
          <div className="grid sm:grid-cols-2 gap-3"><Campo etiqueta="Tipo de daño"><select className="campo-texto" value={b.tipo_id || ''} onChange={e => cambiar({ tipo_id: e.target.value })}><option value="">MISCELÁNEA</option>{tipos.map(t => <option key={t.id} value={t.id}>{t.nombre}</option>)}</select></Campo>
            <Campo etiqueta="Categoría"><select className="campo-texto" value={b.categoria || ''} onChange={e => cambiar({ categoria: e.target.value })}><option value="">—</option>{cats.map(c => <option key={c}>{c}</option>)}</select></Campo></div>
          <Campo etiqueta="Repuestos que faltan"><input className="campo-texto" value={b.repuestos || ''} onChange={e => cambiar({ repuestos: e.target.value })} /></Campo></div>}
        {b.resultado === 'lista' && <Aviso tipo="ok">La unidad queda <b>Disponible para asignación</b> y aparece en el listado de listas.</Aviso>}
      </div>}
      {msg.vista}
    </Modal>
  )
}

// ======================================================================= 091: bitácora diaria
const NOMBRE_ESTADO_VEH = Object.fromEntries(ESTADOS_VEHICULO.map(e => [e.k, e.n])) as Record<string, string>
const nEstado = (e?: string | null) => e ? NOMBRE_ESTADO_VEH[e] || e : '—'
const TONO_ESTADO: Record<string, 'ok' | 'alerta' | 'mal' | 'info' | 'neutro'> = { activo: 'ok', disponible: 'info', parado: 'mal', venta: 'neutro', tramite: 'alerta' }

/** Lista del día: cada revisión de la cuadrilla y cada cambio de estado de una unidad, con quién lo hizo. */
function Bitacora() {
  const [dia, setDia] = useState(hoyISO())
  const [filas, setFilas] = useState<R[] | null>(null)
  const [tipo, setTipo] = useState('')
  const [quien, setQuien] = useState('')
  const [error, setError] = useState('')
  useEffect(() => {
    setFilas(null); setError('')
    supabase.rpc('cuadrilla_bitacora', { p_fecha: dia }).then(r => { if (r.error) { setError(r.error.message); setFilas([]) } else setFilas((r.data || []) as R[]) })
  }, [dia])
  const usuarios = useMemo(() => [...new Set((filas || []).map(f => f.usuario as string))].sort(), [filas])
  const vis = (filas || []).filter(f => (!tipo || f.tipo === tipo) && (!quien || f.usuario === quien))
  const porUsuario = usuarios.map(u => { const l = (filas || []).filter(f => f.usuario === u)
    return { u, rev: l.filter(f => f.tipo === 'revision').length, est: l.filter(f => f.tipo === 'estado').length, unidades: new Set(l.map(f => f.codigo)).size } })
  const hora = (h: string) => new Date(h).toLocaleTimeString('es-EC', { timeZone: 'America/Guayaquil', hour: '2-digit', minute: '2-digit', hour12: false })
  const sec = (): Seccion[] => [
    { titulo: 'Por usuario', cab: ['Usuario', 'Revisiones', 'Cambios de estado', 'Unidades'], num: [1, 2, 3], filas: porUsuario.map(x => [x.u, x.rev, x.est, x.unidades]) },
    { titulo: 'Bitácora', cab: ['Hora', 'Qué', 'Unidad', 'Placa', 'Resultado de la revisión', 'Estado anterior', 'Estado de la unidad', 'Detalle', 'Usuario'],
      filas: vis.map(f => [hora(f.hora), f.tipo === 'revision' ? 'Revisión' : 'Cambio de estado', f.codigo, f.placa || '', f.resultado ? RES[f.resultado]?.[0] || f.resultado : '', f.tipo === 'estado' ? nEstado(f.estado_anterior) : '', nEstado(f.estado), f.detalle || '', f.usuario]) }]
  return (
    <div className="space-y-3" data-bitacora>
      <div className="flex flex-wrap items-center gap-2">
        <input type="date" className="campo-texto w-auto !py-1.5" aria-label="Día" value={dia} max={hoyISO()} onChange={e => e.target.value && setDia(e.target.value)} />
        <button type="button" className="btn-gris py-1.5" onClick={() => { const d = new Date(dia + 'T12:00:00Z'); d.setUTCDate(d.getUTCDate() - 1); setDia(d.toISOString().slice(0, 10)) }}><i className="fa-solid fa-chevron-left" />Día anterior</button>
        {dia !== hoyISO() && <button type="button" className="btn-gris py-1.5" onClick={() => setDia(hoyISO())}>Hoy</button>}
        <ChipsFiltro opciones={[['', 'Todo'], ['revision', 'Revisiones'], ['estado', 'Cambios de estado']]} valor={tipo} onChange={setTipo} />
        <select className="campo-texto w-auto !py-1.5" aria-label="Usuario" value={quien} onChange={e => setQuien(e.target.value)}>
          <option value="">Todos los usuarios</option>{usuarios.map(u => <option key={u} value={u}>{u}</option>)}</select>
        <span className="flex-1" />
        <button type="button" className="btn-gris py-1.5" disabled={!filas?.length} onClick={() => exportarExcel(`bitacora_cuadrilla_${dia}`, 'BITÁCORA DE LA CUADRILLA', fecha(dia + 'T12:00:00'), [['Movimientos', vis.length]], sec())}><i className="fa-solid fa-file-excel" />Excel</button>
      </div>
      <p className="text-xs text-slate-500">Todo lo que pasó con las unidades el {fecha(dia + 'T12:00:00')}: quién revisó cada carro y en qué estado quedó, y cada cambio de estado (activo, disponible, parado…) con el usuario que lo hizo. «Sistema» son los cambios automáticos.</p>
      {error && <Aviso tipo="mal">{error}</Aviso>}
      {!filas ? <Cargando /> : !filas.length ? <Aviso tipo="info">No hubo revisiones ni cambios de estado ese día.</Aviso> : <>
        <div className="grid grid-cols-2 lg:grid-cols-4 gap-2" data-bitacora-usuarios>
          {porUsuario.map(x => <button key={x.u} type="button" onClick={() => setQuien(quien === x.u ? '' : x.u)} className={'text-left rounded-2xl border p-3 ' + (quien === x.u ? 'border-industrial-navy ring-2 ring-industrial-navy bg-white' : 'border-slate-200 bg-white')} data-usuario-bitacora={x.u}>
            <div className="text-xs font-extrabold text-industrial-navy truncate"><i className="fa-solid fa-user mr-1" />{x.u}</div>
            <div className="text-[11px] text-slate-500"><b className="text-slate-800">{x.rev}</b> revisiones · <b className="text-slate-800">{x.est}</b> cambios · {x.unidades} unidades</div></button>)}
        </div>
        <div className="tarjeta overflow-x-auto"><table className="w-full text-xs">
          <thead className="bg-slate-50 text-[10px] uppercase text-slate-500"><tr><th className="p-2 text-left">Hora</th><th className="p-2 text-left">Qué</th><th className="p-2 text-left">Unidad</th><th className="p-2 text-left">Resultado / cambio</th><th className="p-2 text-left">Estado de la unidad</th><th className="p-2 text-left">Detalle</th><th className="p-2 text-left">Usuario</th></tr></thead>
          <tbody className="divide-y divide-slate-100">{vis.map((f, i) => <tr key={i} data-fila-bitacora={f.codigo} data-tipo={f.tipo}>
            <td className="p-2 font-mono">{hora(f.hora)}</td>
            <td className="p-2">{f.tipo === 'revision' ? <span className="font-bold text-industrial-blue"><i className="fa-solid fa-clipboard-check mr-1" />Revisión</span> : <span className="font-bold text-slate-600"><i className="fa-solid fa-right-left mr-1" />Cambio de estado</span>}</td>
            <td className="p-2"><Link className="font-bold text-industrial-blue" to={`/flota/${f.vehiculo_id}`}>{f.codigo}</Link> <span className="text-slate-400">{f.placa}</span></td>
            <td className="p-2">{f.tipo === 'revision' ? (RES[f.resultado] ? <Pildora tipo={RES[f.resultado][1]}>{RES[f.resultado][0]}</Pildora> : f.resultado) : f.estado_anterior ? <span>{nEstado(f.estado_anterior)} <i className="fa-solid fa-arrow-right text-slate-400 mx-1" /></span> : <span className="text-slate-400">Primer estado registrado</span>}</td>
            <td className="p-2"><Pildora tipo={TONO_ESTADO[f.estado] || 'neutro'}>{nEstado(f.estado)}</Pildora></td>
            <td className="p-2 text-slate-600">{f.detalle}</td>
            <td className="p-2 font-semibold">{f.usuario}</td></tr>)}
            {!vis.length && <tr><td colSpan={7} className="p-4 text-center text-slate-400">Nada con ese filtro.</td></tr>}</tbody></table></div>
      </>}
    </div>
  )
}
