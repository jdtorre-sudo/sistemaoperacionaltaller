// Segmento 6 de la OT: repuestos e insumos despachados por bodega.
// Cada línea genera sola la salida en el kardex (con la OT, el móvil y el km del segmento 1).
import { useEffect, useMemo, useState } from 'react'
import { supabase, ok, mensajeError } from '../../lib/supabase'
import { useSesion } from '../../lib/sesion'
import { fM, fN, leerListasKardex, leerSaldos, norm, pNum, type SaldoArticulo } from '../../lib/inventario'
import { fechaHora, nombreTaller } from '../../lib/formato'
import type { Trabajo } from '../../lib/ot'
import type { SistemaPreventivo, Taller, Tecnico } from '../../lib/tipos'
import { Aviso, BotonAnular, Campo, Modal, Pildora, useMensaje, useToast } from '../ui'
import { PildoraTipo } from '../TablaKardex'
import Fotos from '../Fotos'
import { subirFoto } from '../../lib/fotos'
import Autocompletar, { opcionesPersonas } from '../Autocompletar'
import RevisarBateria from '../RevisarBateria'
import { ESTADOS_CASCO, enBodega, esBateria, leerInstalacionesOT, limpiarSerie, nombreEstadoBateria, type MovBateria } from '../../lib/baterias'

export interface LineaRepuesto {
  id: string; numero_linea: number; articulo_id: string; codigo: string | null; articulo: string; tipo: string
  cantidad: number; devuelto: number; neto: number; tecnico_id: string | null; tecnico_codigo: string | null; tecnico_nombre: string | null
  trabajo_id: string | null; trabajo_linea: number | null; trabajo_sistema: string | null; trabajo_intervencion: string | null; taller: Taller
  llanta: string | null; llanta_marca?: string | null; llanta_serie?: string | null; motivo_llanta: string | null; kit_embrague: string | null; frenos: string | null; aceite: string | null; inyeccion: string | null
  observacion: string | null; fecha: string; s3: string | null; despachado_por: string; creado_en: string; anulado: boolean; anulado_motivo: string | null
  devoluciones: { cantidad: number; motivo: string; fecha: string }[]; costo_unitario: number | null; costo_total: number | null
}

export async function leerRepuestos(ot: string): Promise<LineaRepuesto[]> {
  return (ok(await supabase.from('v_ot_repuestos').select('*').eq('orden_trabajo_id', ot).order('numero_linea')) as LineaRepuesto[])
    .map(r => ({ ...r, cantidad: Number(r.cantidad), devuelto: Number(r.devuelto), neto: Number(r.neto), costo_total: r.costo_total === null ? null : Number(r.costo_total) }))
}

const CAMPOS_COMP = ['llanta', 'motivo_llanta', 'kit_embrague', 'frenos', 'aceite', 'inyeccion'] as const

/** Sistema preventivo del repuesto: primero por el trabajo (intervención enlazada), si no por el nombre del artículo. */
function detectarSistema(art: SaldoArticulo | null, trabajo: Trabajo | undefined, enlaces: Record<string, string>, prev: SistemaPreventivo[]): { codigo: string; por: string } | null {
  const porId = new Map(prev.map(p => [p.id, p]))
  if (trabajo && enlaces[trabajo.intervencion_id]) { const p = porId.get(enlaces[trabajo.intervencion_id]); if (p) return { codigo: p.codigo, por: 'el trabajo' } }
  if (!art) return null
  const n = norm(art.nombre), lista = (s?: string | null) => String(s || '').split(',').map(x => norm(x)).filter(Boolean)
  for (const p of prev) {
    if (lista(p.excluye).some(w => n.includes(w))) continue
    if (lista(p.incluye).some(w => n.includes(w))) return { codigo: p.codigo, por: 'el nombre del artículo' }
  }
  return null
}
/** Valores sugeridos para los campos de componente del kardex. */
function sugerencia(codigo: string, art: SaldoArticulo | null): Partial<Record<typeof CAMPOS_COMP[number], string>> {
  const n = norm(art?.nombre)
  if (codigo === 'aceite') return { aceite: 'MOTOR' }
  if (codigo === 'caja') return { aceite: /CORONA|DIFERENCIAL/.test(n) && !/CAJA|TRANSMISION/.test(n) ? 'CORONA' : 'CAJA' }
  if (codigo === 'embrague') return { kit_embrague: /PLATO/.test(n) && !/KIT/.test(n) ? 'PLATO' : /VOLANTE/.test(n) ? 'VOLANTE' : 'COMPLETO' }
  if (codigo === 'frenos') return { frenos: 'ZAPATAS COMPLETAS' }
  if (codigo === 'inyeccion') return { inyeccion: /BOMBA/.test(n) && /INYECTOR/.test(n.replace(/BOMBA DE INYECCION|BOMBA INYECCION/g, '')) ? 'BOMBA E INYECTORES' : /BOMBA/.test(n) ? 'BOMBA' : 'INYECTORES' }
  if (codigo === 'llantas') return { llanta: art?.nombre || '' }
  return {}
}

export function SegmentoRepuestos({ ot, otNumero, cerrada, trabajos, tecnicos, preventivos, onCambio }: {
  ot: string; otNumero: string; cerrada: boolean; trabajos: Trabajo[]; tecnicos: Tecnico[]; preventivos: SistemaPreventivo[]; onCambio?: () => void
}) {
  const { tiene } = useSesion()
  const toast = useToast()
  const bodega = tiene('bodega'), costos = tiene('ver_costos')
  const [lineas, setLineas] = useState<LineaRepuesto[] | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [form, setForm] = useState<LineaRepuesto | null | undefined>(undefined)
  const [varios, setVarios] = useState(false)
  const [devolver, setDevolver] = useState<LineaRepuesto | null>(null)
  const [cambios, setCambios] = useState<any[]>([])
  const [bats, setBats] = useState<MovBateria[]>([])

  const cargar = async () => {
    try { setLineas(await leerRepuestos(ot)); setError(null) } catch (e) { setError(mensajeError(e)) }
    leerInstalacionesOT(ot).then(setBats).catch(() => setBats([]))
    supabase.from('v_repuestos_cambios').select('*').eq('orden_trabajo_id', ot).eq('estado', 'pendiente').then(r => setCambios(r.data || []))
  }
  useEffect(() => { void cargar() // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [ot])
  const recargar = async () => { await cargar(); onCambio?.() }

  const vivas = (lineas || []).filter(l => !l.anulado)
  const total = (tl?: Taller) => vivas.filter(l => !tl || l.taller === tl).reduce((a, l) => a + (l.costo_total || 0), 0)
  const puede = bodega && !cerrada

  return (
    <div className="space-y-3">
      {error && <Aviso tipo="mal">{error}</Aviso>}
      <div className="flex flex-wrap items-center gap-2 justify-between">
        <p className="text-xs text-slate-500">Los registra bodega cuando el técnico retira en ventanilla. Cada línea genera la salida en el kardex con la OT, el móvil y el km (S3 se completa después en Inventarios → Movimientos).</p>
        {puede && <div className="flex gap-2"><button type="button" className="btn-gris" onClick={() => setForm(null)}><i className="fa-solid fa-plus" />Un repuesto</button>
          <button type="button" className="btn-rojo" onClick={() => setVarios(true)}><i className="fa-solid fa-layer-group" />Despachar varios</button></div>}
      </div>
      <CambiosPendientes cambios={cambios} onCambio={recargar} />
      {bats.length > 0 && <BateriasOT ot={ot} otNumero={otNumero} cerrada={cerrada} bats={bats} onCambio={recargar} />}
      {lineas && !lineas.length && <p className="text-xs text-slate-400 font-semibold">Todavía no se han despachado repuestos a esta OT.</p>}
      {!!lineas?.length && (
        <div className="overflow-x-auto custom-scrollbar border border-slate-200 rounded-xl">
          <table className="w-full text-xs">
            <thead className="bg-slate-50 text-[10px] uppercase text-slate-500">
              <tr>
                <th className="p-2 text-left">#</th><th className="p-2 text-left">Artículo</th><th className="p-2 text-right">Cantidad</th>
                <th className="p-2 text-left">Retira</th><th className="p-2 text-left">Trabajo / taller</th><th className="p-2 text-left">Componente</th>
                <th className="p-2 text-left">Despacho</th>{costos && <th className="p-2 text-right">Costo</th>}{puede && <th className="p-2" />}
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-100">
              {lineas.map(l => (
                <tr key={l.id} className={l.anulado ? 'opacity-50 line-through' : ''}>
                  <td className="p-2 font-bold text-slate-400">{l.numero_linea}{cambios.some(c => c.repuesto_id === l.id) && <div title="Cambio esperando aprobación"><Pildora tipo="alerta">POR APROBAR</Pildora></div>}</td>
                  <td className="p-2 min-w-[200px]"><div className="font-bold text-slate-800">{l.articulo}</div><div className="flex gap-1 items-center mt-0.5">{l.codigo && <span className="text-slate-400">{l.codigo}</span>}<PildoraTipo tipo={l.tipo} /></div>{l.llanta_marca && <div className="text-[10px] text-slate-500" data-marca-llanta>Llanta {l.llanta_marca}{l.llanta_serie ? ` · serie ${l.llanta_serie}` : ''}</div>}</td>
                  <td className="p-2 text-right whitespace-nowrap"><b>{fN(l.neto)}</b>{l.devuelto > 0 && <div className="text-[10px] text-emerald-600">{fN(l.cantidad)} − {fN(l.devuelto)} devuelto</div>}</td>
                  <td className="p-2">{l.tecnico_codigo && <Pildora tipo="marino">{l.tecnico_codigo}</Pildora>} <span className="text-slate-500">{l.tecnico_nombre}</span></td>
                  <td className="p-2">{l.trabajo_linea ? <>Trabajo {l.trabajo_linea}: {l.trabajo_intervencion}</> : <span className="text-slate-500">Sin trabajo concreto</span>}
                    <div><Pildora tipo={l.taller === 'mecanica' ? 'info' : 'mal'}>{nombreTaller(l.taller)}</Pildora></div></td>
                  <td className="p-2 text-slate-600">{CAMPOS_COMP.map(k => l[k]).filter(Boolean).join(' · ')}</td>
                  <td className="p-2 text-slate-500 whitespace-nowrap">{fechaHora(l.creado_en)}<div>{l.despachado_por}{l.s3 && <> · S3 {l.s3}</>}</div>
                    {l.anulado && <div className="text-industrial-red no-underline">Anulada: {l.anulado_motivo}</div>}</td>
                  {costos && <td className="p-2 text-right whitespace-nowrap">{l.tipo === 'CONTABLE' ? <><b>{fM(l.costo_total)}</b><div className="text-[10px] text-slate-400">{fM(l.costo_unitario)} c/u</div></> : <span className="text-[10px] text-violet-700 font-bold">sin costo (extracontable)</span>}</td>}
                  {puede && <td className="p-2 whitespace-nowrap text-right">{!l.anulado && <>
                    <button type="button" className="btn-gris !px-2.5 !py-1.5" title="Corregir" onClick={() => setForm(l)}><i className="fa-solid fa-pen" /></button>{' '}
                    <button type="button" className="btn-gris !px-2.5 !py-1.5" title="Devolución a bodega" onClick={() => setDevolver(l)} disabled={l.neto <= 0}><i className="fa-solid fa-rotate-left" /></button>
                  </>}</td>}
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
      {costos && vivas.length > 0 && (
        <div className="flex flex-wrap gap-2 justify-end text-xs">
          <span className="tarjeta px-3 py-2">Repuestos mecánica: <b>{fM(total('mecanica'))}</b></span>
          <span className="tarjeta px-3 py-2">Repuestos soldadura: <b>{fM(total('soldadura'))}</b></span>
          <span className="tarjeta px-3 py-2 border-industrial-navy">Total repuestos: <b>{fM(total())}</b></span>
        </div>
      )}
      {vivas.length > 0 && <Fotos key={vivas.length} titulo="Fotos de los repuestos retirados" tabla="ordenes_trabajo" registro={ot} categoria="retirado" carpeta={otNumero} modulo="ot" puedeSubir={puede} />}
      {form !== undefined && <FormRepuesto ot={ot} otNumero={otNumero} linea={form} trabajos={trabajos.filter(t => !t.anulado)} tecnicos={tecnicos} preventivos={preventivos}
        onCerrar={() => setForm(undefined)} onGuardado={async (t, m, alerta) => { toast(t, m, alerta ? 'alerta' : 'ok'); await recargar() }} />}
      {varios && <FormVarios ot={ot} otNumero={otNumero} trabajos={trabajos.filter(t => !t.anulado)} tecnicos={tecnicos} preventivos={preventivos}
        onCerrar={() => setVarios(false)} onGuardado={async (t, m, alerta) => { toast(t, m, alerta ? 'alerta' : 'ok'); await recargar() }} />}
      {devolver && <ModalDevolucion linea={devolver} onCerrar={() => setDevolver(null)} onGuardado={async m => { toast('Devolución registrada', m); await recargar() }} />}
    </div>
  )
}

// --------------------------------------------------------------------------- Despachar / corregir una línea
let cacheArticulos: SaldoArticulo[] | null = null

function FormRepuesto({ ot, otNumero, linea, trabajos, tecnicos, preventivos, onCerrar, onGuardado }: {
  ot: string; otNumero: string; linea: LineaRepuesto | null; trabajos: Trabajo[]; tecnicos: Tecnico[]; preventivos: SistemaPreventivo[]
  onCerrar: () => void; onGuardado: (titulo: string, msg?: string, alerta?: boolean) => Promise<void>
}) {
  const msg = useMensaje()
  const [articulos, setArticulos] = useState<SaldoArticulo[] | null>(cacheArticulos)
  const [listas, setListas] = useState<Record<string, string[]>>({})
  const [enlaces, setEnlaces] = useState<Record<string, string>>({})
  const [buscar, setBuscar] = useState('')
  const [art, setArt] = useState<SaldoArticulo | null>(null)
  const [v, setV] = useState<Record<string, string>>(() => linea ? {
    cantidad: String(linea.cantidad), tecnico_id: linea.tecnico_id || '', trabajo_id: linea.trabajo_id || '', taller: linea.trabajo_id ? '' : linea.taller,
    observacion: linea.observacion || '', llanta_marca: linea.llanta_marca || '', llanta_serie: linea.llanta_serie || '', ...Object.fromEntries(CAMPOS_COMP.map(k => [k, linea[k] || '']))
  } : { cantidad: '1', tecnico_id: '', trabajo_id: trabajos.length === 1 ? trabajos[0].id : '', taller: '', observacion: '' })
  const [tocados, setTocados] = useState<Set<string>>(new Set(linea ? CAMPOS_COMP : []))
  const [ocupado, setOcupado] = useState(false)

  useEffect(() => {
    if (!articulos) leerSaldos().then(a => { cacheArticulos = a; setArticulos(a) }).catch(e => msg.mal(mensajeError(e)))
    leerListasKardex().then(setListas).catch(() => undefined)
    const ids = [...new Set(trabajos.map(t => t.intervencion_id))]
    if (ids.length) supabase.from('intervenciones').select('id, sistema_preventivo_id').in('id', ids)
      .then(r => setEnlaces(Object.fromEntries(((r.data || []) as { id: string; sistema_preventivo_id: string | null }[]).filter(x => x.sistema_preventivo_id).map(x => [x.id, x.sistema_preventivo_id as string]))))
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [])
  useEffect(() => { if (linea && articulos && !art) setArt(articulos.find(a => a.id === linea.articulo_id) || null) }, [articulos, linea, art])

  const trabajo = trabajos.find(t => t.id === v.trabajo_id)
  const sistema = useMemo(() => detectarSistema(art, trabajo, enlaces, preventivos), [art, trabajo, enlaces, preventivos])
  // Autollenado de los campos de componente (sin pisar lo que el bodeguero ya eligió)
  const [auto, setAuto] = useState<string[]>([])
  useEffect(() => {
    if (linea && !art) return
    const s = sistema ? sugerencia(sistema.codigo, art) : {}
    setV(x => {
      const n = { ...x }
      for (const k of auto) if (!tocados.has(k)) n[k] = ''          // quita lo sugerido antes
      for (const [k, val] of Object.entries(s)) if (!tocados.has(k) && !n[k]) n[k] = val as string
      return n
    })
    setAuto(Object.keys(s).filter(k => !tocados.has(k)))
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [sistema?.codigo, art?.id])

  const resultados = useMemo(() => {
    if (!articulos || !buscar.trim() || art) return []
    const q = norm(buscar)
    const exactos = articulos.filter(a => norm(a.codigo) === q)
    const resto = articulos.filter(a => norm(a.codigo) !== q && (norm(a.codigo).includes(q) || norm(a.nombre).includes(q)))
    return [...exactos, ...resto].slice(0, 25)
  }, [articulos, buscar, art])

  // Técnicos: primero los asignados a la OT
  const asignados = new Set(trabajos.flatMap(t => t.tecnicos.map(x => x.tecnico_id)))
  const tecOrden = [...tecnicos.filter(t => t.activo && asignados.has(t.id)), ...tecnicos.filter(t => t.activo && !asignados.has(t.id))]
  const set = (k: string) => (e: React.ChangeEvent<HTMLInputElement | HTMLSelectElement | HTMLTextAreaElement>) => {
    setV({ ...v, [k]: e.target.value }); if ((CAMPOS_COMP as readonly string[]).includes(k)) setTocados(new Set([...tocados, k]))
  }
  const cant = pNum(v.cantidad)
  const saldoDespues = art && cant ? art.saldo - cant + (linea ? linea.cantidad : 0) : null
  const { tiene } = useSesion()
  const aprueba = tiene('aprobar_cambios_bodega')
  const [motivoCambio, setMotivoCambio] = useState('')
  const [fotoRet, setFotoRet] = useState<File | null>(null)

  const esLlanta = sistema?.codigo === 'llantas' || !!(v.llanta || '').trim() || !!v.motivo_llanta
  // 117: batería = serie de la nueva (registrada en bodega) + casco obligatorio (serie, estado y foto)
  const [esBat, setEsBat] = useState(false)
  const [seriesBodega, setSeriesBodega] = useState<{ id: string; serie: string }[]>([])
  // 119: una o varias (el par) con su posición; cada una con su casco y la foto del casco
  type Par = { nueva: string; casco: string; estado: string; posicion: string; foto: File | null }
  const parVacio = (posicion = ''): Par => ({ nueva: '', casco: '', estado: 'casco', posicion, foto: null })
  const [pares, setPares] = useState<Par[]>([parVacio()])
  const [enCarro, setEnCarro] = useState<{ serie: string; posicion: number | null }[]>([])
  const [numBat, setNumBat] = useState(2)
  useEffect(() => {
    if (!art || linea) { setEsBat(false); return }
    let vivo = true
    esBateria(art.id).then(s => { if (!vivo) return; setEsBat(s); if (s) { setV(x => ({ ...x, cantidad: '1' })); enBodega(art.id).then(l => vivo && setSeriesBodega(l)).catch(() => undefined) } }).catch(() => undefined)
    supabase.from('ordenes_trabajo').select('vehiculo_id, vehiculos(num_baterias)').eq('id', ot).single().then(async r => {
      const d = r.data as { vehiculo_id: string | null; vehiculos: { num_baterias: number } | null } | null
      if (!vivo || !d?.vehiculo_id) return
      setNumBat(d.vehiculos?.num_baterias ?? 2)
      const b = await supabase.from('v_baterias').select('serie, posicion').eq('vehiculo_id', d.vehiculo_id).eq('estado', 'instalada').order('posicion')
      if (vivo) setEnCarro((b.data as { serie: string; posicion: number | null }[]) || [])
    })
    return () => { vivo = false }
  }, [art?.id, linea, ot])
  const cambiarPar = (i: number, cambio: Partial<Par>) => setPares(ps => ps.map((x, j) => {
    if (j !== i) return x
    const n = { ...x, ...cambio }
    // al elegir la posición se propone como casco la batería registrada en esa posición
    if (cambio.posicion && !x.casco) n.casco = enCarro.find(b => String(b.posicion) === cambio.posicion)?.serie || ''
    return n
  }))
  const cuantas = (n: number) => {
    setPares(ps => Array.from({ length: n }, (_, i) => {
      const x = ps[i] || parVacio()
      if (n === 1 || x.posicion) return x
      const pos = String(i + 1)
      return { ...x, posicion: pos, casco: x.casco || enCarro.find(b => String(b.posicion) === pos)?.serie || '' }
    }))
    setV(x => ({ ...x, cantidad: String(n) }))
  }
  async function guardar() {
    msg.limpiar()
    if (!art) { msg.mal('Elija el artículo.'); return }
    if (esBat && !linea) {
      for (const [i, x] of pares.entries()) {
        const q = pares.length > 1 ? ` (batería ${i + 1})` : ''
        if (!x.nueva.trim()) { msg.mal('Escriba la serie de la batería nueva' + q + '.'); return }
        if (x.casco.trim() && limpiarSerie(x.casco).length < 4) { msg.mal('La serie del casco' + q + ' es muy corta: revísela o déjela vacía.'); return }
        if (!x.foto) { msg.mal('Tome la foto del casco (la batería vieja)' + q + '.'); return }
      }
      if (pares.length > 1 && pares.some(x => !x.posicion)) { msg.mal('Elija la posición de cada batería (1 o 2).'); return }
      if (cant !== pares.length) { msg.mal('La cantidad debe ser igual al número de baterías que cambia.'); return }
    }
    if (esLlanta && !(v.llanta_marca || '').trim()) { msg.mal('Escriba la marca de la llanta.'); return }
    if (!cant || cant <= 0) { msg.mal('La cantidad debe ser mayor a 0.'); return }
    if (!v.tecnico_id) { msg.mal('Elija el técnico que retira.'); return }
    if (!v.trabajo_id && !v.taller) { msg.mal('Elija el trabajo al que va el repuesto, o el taller si no corresponde a un trabajo concreto.'); return }
    if (saldoDespues !== null && saldoDespues < 0) { msg.mal(`No hay saldo suficiente: hay ${fN(art.saldo + (linea ? linea.cantidad : 0))}. No se despachan artículos sin saldo.`); return }
    if (linea && !aprueba && motivoCambio.trim().length < 3) { msg.mal('Escriba el motivo de la corrección: la aprueba el maestro.'); return }
    const datos = { motivo_cambio: linea && !aprueba ? motivoCambio.trim() : undefined, cantidad: cant, tecnico_id: v.tecnico_id, trabajo_id: v.trabajo_id || null, taller: v.trabajo_id ? null : v.taller, observacion: v.observacion,
      ...Object.fromEntries(CAMPOS_COMP.map(k => [k, v[k] || null])) }
    setOcupado(true)
    try {
      let foto: string | null = null
      if (!linea && fotoRet) foto = await subirFoto(fotoRet, { modulo: 'ot', carpeta: otNumero, categoria: 'retirado', tabla: 'ordenes_trabajo', registro: ot })
      const fotosC: string[] = []
      if (!linea && esBat) for (const x of pares) fotosC.push(await subirFoto(x.foto as File, { modulo: 'ot', carpeta: otNumero, categoria: 'bateria_casco', tabla: 'ordenes_trabajo', registro: ot }))
      const r = linea
        ? await supabase.rpc('editar_repuesto', { p_id: linea.id, p: datos })
        : esBat
          ? await supabase.rpc('despachar_baterias', { p: { ...datos, cantidad: 1, orden_trabajo_id: ot, articulo_id: art.id, foto_retirado: foto,
              pares: pares.map((x, i) => ({ serie_nueva: x.nueva, serie_casco: x.casco, estado_casco: x.estado, posicion: x.posicion || null, foto_casco: fotosC[i], foto_retirado: fotosC[i] })) } })
          : await supabase.rpc('despachar_repuesto', { p: { ...datos, orden_trabajo_id: ot, articulo_id: art.id, foto_retirado: foto } })
      if (r.error) throw new Error(mensajeError(r.error))
      if ((r.data as { pendiente?: boolean }).pendiente) { await onGuardado('Corrección enviada', 'Queda esperando la aprobación del maestro; el kardex no cambia hasta entonces.'); onCerrar(); return }
      const saldo = Number((r.data as { saldo: number }).saldo)
      // 100: marca y serie de la llanta (igual que al registrarla a mano)
      const idLinea = (r.data as { id?: string }).id || linea?.id
      if (idLinea && esLlanta && ((v.llanta_marca || '') !== (linea?.llanta_marca || '') || (v.llanta_serie || '') !== (linea?.llanta_serie || ''))) {
        const m = await supabase.rpc('datos_llanta_repuesto', { p_id: idLinea, p_marca: v.llanta_marca || null, p_serie: v.llanta_serie || null })
        if (m.error) throw new Error('Se despachó, pero no se guardó la marca de la llanta: ' + mensajeError(m.error))
      }
      cacheArticulos = null
      await onGuardado(linea ? 'Línea corregida' : 'Repuesto despachado', `${art.nombre} · saldo ${fN(saldo)}${saldo < 0 ? ' ⚠ NEGATIVO' : ''}`, saldo < 0)
      onCerrar()
    } catch (e) { msg.mal((e as Error).message) } finally { setOcupado(false) }
  }

  const lista = (k: string, h: string, opciones: string[]) => (
    <Campo etiqueta={h}><select className="campo-texto" value={v[k] || ''} onChange={set(k)}>
      <option value="" />{opciones.map(o => <option key={o}>{o}</option>)}{v[k] && !opciones.includes(v[k]) && <option>{v[k]}</option>}
    </select></Campo>
  )

  return (
    <Modal titulo={linea ? `Corregir línea ${linea.numero_linea} · ${otNumero}` : `Despachar repuesto · ${otNumero}`} icono="fa-boxes-stacked" onCerrar={onCerrar} ancho="max-w-3xl"
      pie={<>
        {linea && <BotonAnular texto="Anular línea" onAnular={async m => {
          const r = await supabase.rpc('anular_repuesto', { p_id: linea.id, p_motivo: m }); if (r.error) { msg.mal(mensajeError(r.error)); return }
          cacheArticulos = null
          await onGuardado(aprueba ? 'Línea anulada' : 'Anulación enviada', aprueba ? 'Su salida del kardex también quedó anulada.' : 'Queda esperando la aprobación del maestro.'); onCerrar()
        }} />}
        <span className="flex-1" />
        <button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button>
        <button type="button" className="btn-rojo" data-guardar-repuesto disabled={ocupado || (!!linea && !art)} onClick={() => void guardar()}><i className="fa-solid fa-check" />{linea ? 'Guardar corrección' : 'Despachar'}</button>
      </>}>
      {/* Artículo */}
      {art ? (
        <div className="flex flex-wrap items-center gap-2 bg-slate-50 border border-slate-200 rounded-xl p-3">
          <div className="flex-1 min-w-0"><b className="text-slate-800">{art.nombre}</b> <span className="text-slate-400">{art.codigo}</span>
            <div className="flex gap-2 items-center mt-1"><PildoraTipo tipo={art.tipo} /><span>Saldo actual <b className={art.saldo < 0 ? 'text-industrial-red' : ''}>{fN(art.saldo)}</b></span></div></div>
          {!linea && <button type="button" className="btn-gris" onClick={() => { setArt(null); setTocados(new Set()); setV(x => ({ ...x, ...Object.fromEntries(CAMPOS_COMP.map(k => [k, ''])) })) }}>Cambiar</button>}
        </div>
      ) : (
        <Campo etiqueta="Artículo (código o nombre)">
          <input className="campo-texto" autoFocus placeholder={articulos ? 'Escriba el código o parte del nombre…' : 'Cargando artículos…'} value={buscar} onChange={e => setBuscar(e.target.value)} />
          {resultados.length > 0 && (
            <div className="border border-slate-200 rounded-xl mt-1 max-h-64 overflow-auto custom-scrollbar divide-y divide-slate-100">
              {resultados.map(a => (
                <button key={a.id} type="button" className="w-full text-left px-3 py-2 hover:bg-blue-50 flex items-center gap-2" onClick={() => setArt(a)}>
                  <span className="flex-1 min-w-0"><b>{a.nombre}</b> <span className="text-slate-400">{a.codigo}</span></span>
                  <PildoraTipo tipo={a.tipo} /><span className={'w-16 text-right font-bold ' + (a.saldo <= 0 ? 'text-industrial-red' : '')}>{fN(a.saldo)}</span>
                </button>
              ))}
            </div>
          )}
          {articulos && buscar.trim() && !resultados.length && <p className="text-[11px] text-industrial-red mt-1">No hay artículos con ese código o nombre. Créelo en Inventarios → Saldo actual.</p>}
        </Campo>
      )}

      <div className="grid grid-cols-2 md:grid-cols-3 gap-3">
        <Campo etiqueta="Cantidad" ayuda={saldoDespues !== null ? <span className={saldoDespues < 0 ? 'text-industrial-red font-bold' : ''}>Saldo después: {fN(saldoDespues)}{saldoDespues < 0 && ' ⚠ quedará en negativo'}</span> : undefined}>
          <input className="campo-texto" inputMode="decimal" value={v.cantidad} onChange={set('cantidad')} disabled={esBat && !linea} title={esBat && !linea ? 'Baterías: la cantidad sale de cuántas cambia' : undefined} />
        </Campo>
        <div className="md:col-span-2">
          <Campo etiqueta="Técnico que retira">
            <Autocompletar etiqueta="Técnico que retira" vacio="— Elija —" valor={v.tecnico_id} onChange={x => setV({ ...v, tecnico_id: x })}
              opciones={opcionesPersonas(tecOrden, t => asignados.has(t.id) ? 'asignado a la OT' : '')} />
          </Campo>
        </div>
        <div className="col-span-2">
          <Campo etiqueta="Trabajo al que va">
            <select className="campo-texto" value={v.trabajo_id} onChange={set('trabajo_id')}>
              <option value="">— No corresponde a un trabajo concreto —</option>
              {trabajos.map(t => <option key={t.id} value={t.id}>{t.numero_linea}. [{nombreTaller(t.taller)}] {t.sistema_nombre} · {t.intervencion_nombre}</option>)}
            </select>
          </Campo>
        </div>
        <Campo etiqueta="Taller">
          {v.trabajo_id ? <input className="campo-texto" disabled value={nombreTaller(trabajo?.taller || '')} /> : (
            <select className="campo-texto" value={v.taller} onChange={set('taller')}>
              <option value="">— Elija —</option><option value="mecanica">Mecánica</option><option value="soldadura">Soldadura</option>
            </select>
          )}
        </Campo>
      </div>

      <div className="border border-slate-200 rounded-xl p-3 space-y-2">
        <p className="text-[11px] font-black uppercase tracking-wide text-slate-400">Cambio de componente (alimenta Preventivos)
          {sistema && <span className="normal-case font-semibold text-emerald-700"> · {preventivos.find(p => p.codigo === sistema.codigo)?.nombre || sistema.codigo}, detectado por {sistema.por}</span>}</p>
        <div className="grid grid-cols-2 md:grid-cols-3 gap-3">
          <Campo etiqueta="Descripción llanta"><input className="campo-texto" value={v.llanta || ''} onChange={set('llanta')} /></Campo>
          {esLlanta && <Campo etiqueta="Marca de la llanta *"><input className="campo-texto uppercase" data-llanta-marca value={v.llanta_marca || ''} onChange={e => setV({ ...v, llanta_marca: e.target.value })} /></Campo>}
          {esLlanta && <Campo etiqueta="Serie / DOT (opcional)"><input className="campo-texto uppercase" data-llanta-serie value={v.llanta_serie || ''} onChange={e => setV({ ...v, llanta_serie: e.target.value })} /></Campo>}
          {lista('motivo_llanta', 'Motivo cambio llanta', listas.motivo_llanta || [])}
          {lista('kit_embrague', 'Cambio kit de embrague', listas.kit_embrague || [])}
          {lista('frenos', 'Cambio de frenos', listas.frenos || [])}
          {lista('aceite', 'Cambio de aceite', listas.aceite || [])}
          {lista('inyeccion', 'Trabajo de inyección', listas.inyeccion || [])}
        </div>
      </div>
      {esBat && !linea && <div className="border-2 border-amber-300 bg-amber-50 rounded-xl p-3 space-y-3" data-despacho-bateria>
        <div className="flex flex-wrap items-center gap-2">
          <p className="text-[11px] font-black uppercase tracking-wide text-amber-800 flex-1"><i className="fa-solid fa-car-battery" /> Batería: serie de la nueva obligatoria · casco (la vieja): foto obligatoria</p>
          {numBat > 1 && <div className="flex gap-1 text-xs" data-cuantas-baterias>
            {Array.from({ length: numBat }, (_, i) => i + 1).map(n => <button key={n} type="button" data-cambiar={n}
              className={'px-3 py-1 rounded-lg font-bold border ' + (pares.length === n ? 'bg-amber-600 text-white border-amber-600' : 'bg-white text-amber-800 border-amber-300')}
              onClick={() => cuantas(n)}>{n === 1 ? 'Cambia 1' : n === numBat ? `Cambia las ${n}` : `Cambia ${n}`}</button>)}
          </div>}
        </div>
        <p className="text-[11px] text-amber-900">Este carro lleva <b>{numBat}</b> batería(s). Registradas hoy en el carro: {enCarro.length ? enCarro.map(b => `${b.posicion ? `#${b.posicion} ` : ''}${b.serie}`).join(' · ') : <i>ninguna (el casco se registrará al recibirlo)</i>}</p>
        <datalist id="cascos-carro">{enCarro.map(b => <option key={b.serie} value={b.serie} />)}</datalist>
        {pares.map((x, i) => (
          <div key={i} className={'space-y-2 ' + (pares.length > 1 ? 'border border-amber-300 rounded-xl p-2 bg-white/60' : '')} data-par={i + 1}>
            <div className="grid grid-cols-2 md:grid-cols-4 gap-3">
              <Campo etiqueta={pares.length > 1 ? 'Posición *' : 'Posición'}>
                <select className="campo-texto" value={x.posicion} onChange={e => cambiarPar(i, { posicion: e.target.value })} data-posicion>
                  <option value="">{pares.length > 1 ? '— Elija —' : 'No sé / la del casco'}</option>{Array.from({ length: numBat }, (_, k) => k + 1).map(n => <option key={n} value={String(n)}>Batería {n}</option>)}
                </select>
              </Campo>
              <Campo etiqueta="Serie de la nueva *" ayuda={i === 0 ? (seriesBodega.length ? `Escríbala o elija una de las ${seriesBodega.length} registradas en bodega` : 'Escriba la serie que trae la batería') : undefined}>
                <input className="campo-texto font-mono uppercase" list={`series-bodega-${i}`} value={x.nueva} onChange={e => cambiarPar(i, { nueva: e.target.value.toUpperCase() })} placeholder="Serie de fábrica" data-serie-nueva />
                <datalist id={`series-bodega-${i}`}>{seriesBodega.filter(s => s.serie === x.nueva || !pares.some(o => o.nueva === s.serie)).map(s => <option key={s.id} value={s.serie} />)}</datalist>
              </Campo>
              <Campo etiqueta="Serie del casco (la vieja)" ayuda={i === 0 ? 'Opcional por ahora: si no se lee, déjela vacía' : undefined}><input className="campo-texto font-mono uppercase" list="cascos-carro" value={x.casco} onChange={e => cambiarPar(i, { casco: e.target.value })} placeholder="Opcional" data-serie-casco /></Campo>
              <Campo etiqueta="Qué se hace con el casco">
                <select className="campo-texto" value={x.estado} onChange={e => cambiarPar(i, { estado: e.target.value })} data-estado-casco>
                  {ESTADOS_CASCO.map(k => <option key={k} value={k}>{nombreEstadoBateria(k)}</option>)}
                </select>
              </Campo>
            </div>
            <label className={'border-2 border-dashed rounded-xl p-2 text-xs flex items-center gap-2 cursor-pointer ' + (x.foto ? 'border-emerald-300 bg-emerald-50 text-emerald-800' : 'border-amber-400 text-amber-800')} data-foto-casco>
              <i className="fa-solid fa-camera text-lg" /><span className="flex-1"><b>Foto del casco recibido *</b> · {x.foto ? `lista (${x.foto.name})` : 'tome la foto de la batería vieja (si se ve la serie, mejor)'}</span>
              <input type="file" accept="image/*" capture="environment" className="hidden" aria-label={`Foto del casco ${i + 1}`} onChange={e => cambiarPar(i, { foto: e.target.files?.[0] || null })} /></label>
          </div>))}
        <p className="text-[11px] text-amber-800">Después, el técnico sube la foto de cada batería instalada (con la serie) en esta misma OT y el supervisor revisa que coincida: sin eso la OT no se cierra.{pares.length > 1 && ' Se guardan juntas: si una tiene un error, no se guarda ninguna.'}</p>
      </div>}
      <Campo etiqueta="Observación (opcional)"><input className="campo-texto" value={v.observacion} onChange={set('observacion')} /></Campo>
      {!linea && !esBat && <label className={'border-2 border-dashed rounded-xl p-3 text-xs flex items-center gap-2 cursor-pointer ' + (fotoRet ? 'border-emerald-300 bg-emerald-50 text-emerald-800' : 'border-slate-300 text-slate-500 hover:border-industrial-red')} data-foto-retirado>
        <i className="fa-solid fa-camera text-lg" /><span className="flex-1"><b>Foto del repuesto retirado</b> · {fotoRet ? `lista (${fotoRet.name})` : 'tome la foto de la pieza vieja antes de entregar la nueva'}</span>
        <input type="file" accept="image/*" capture="environment" className="hidden" aria-label="Foto del repuesto retirado" onChange={e => setFotoRet(e.target.files?.[0] || null)} /></label>}
      {linea && !aprueba && <Campo etiqueta="Motivo de la corrección (la aprueba el maestro)"><input className="campo-texto" value={motivoCambio} onChange={e => setMotivoCambio(e.target.value)} /></Campo>}
      {msg.vista}
    </Modal>
  )
}

function ModalDevolucion({ linea, onCerrar, onGuardado }: { linea: LineaRepuesto; onCerrar: () => void; onGuardado: (m: string) => Promise<void> }) {
  const msg = useMensaje()
  const [cant, setCant] = useState(String(linea.neto))
  const [motivo, setMotivo] = useState('')
  const [ocupado, setOcupado] = useState(false)
  async function guardar() {
    const c = pNum(cant)
    if (!c || c <= 0) { msg.mal('La cantidad debe ser mayor a 0.'); return }
    if (c > linea.neto) { msg.mal(`Solo se pueden devolver ${fN(linea.neto)}.`); return }
    if (motivo.trim().length < 3) { msg.mal('Escriba el motivo de la devolución.'); return }
    setOcupado(true)
    try {
      const r = await supabase.rpc('devolver_repuesto', { p_id: linea.id, p_cantidad: c, p_motivo: motivo.trim() })
      if (r.error) throw new Error(mensajeError(r.error))
      cacheArticulos = null
      await onGuardado(`${fN(c)} × ${linea.articulo} · saldo ${fN((r.data as { saldo: number }).saldo)}`); onCerrar()
    } catch (e) { msg.mal((e as Error).message) } finally { setOcupado(false) }
  }
  return (
    <Modal titulo={`Devolución a bodega · línea ${linea.numero_linea}`} icono="fa-rotate-left" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-verde" disabled={ocupado} onClick={() => void guardar()}>Registrar devolución</button></>}>
      <p><b>{linea.articulo}</b> · despachado {fN(linea.cantidad)}{linea.devuelto > 0 && <>, ya devuelto {fN(linea.devuelto)}</>}</p>
      <Campo etiqueta="Cantidad que regresa"><input className="campo-texto" inputMode="decimal" value={cant} onChange={e => setCant(e.target.value)} /></Campo>
      <Campo etiqueta="Motivo"><input className="campo-texto" value={motivo} onChange={e => setMotivo(e.target.value)} placeholder="Ej.: sobró, no era la medida" /></Campo>
      <p className="text-[11px] text-slate-500">Genera una entrada en el kardex enlazada a la misma OT y resta de esta línea.</p>
      {msg.vista}
    </Modal>
  )
}

// --------------------------------------------------------------------------- Cambios de bodega por aprobar
export function CambiosPendientes({ cambios, onCambio }: { cambios: any[]; onCambio: () => Promise<void> | void }) {
  const { tiene } = useSesion()
  const toast = useToast()
  const aprueba = tiene('aprobar_cambios_bodega')
  if (!cambios.length) return null
  const resolver = async (c: any, ok: boolean) => {
    const com = ok ? null : prompt('¿Por qué se rechaza? (lo verá bodega)')
    if (!ok && !com) return
    const r = await supabase.rpc('resolver_cambio_repuesto', { p_id: c.id, p_aprobar: ok, p_comentario: com })
    if (r.error) toast('No se pudo', mensajeError(r.error), 'alerta'); else { toast(ok ? 'Cambio aprobado' : 'Cambio rechazado'); await onCambio() }
  }
  return (
    <div className="border-2 border-amber-300 bg-amber-50/60 rounded-xl p-3 space-y-2 text-xs" data-cambios-pendientes>
      <p className="font-bold text-amber-800"><i className="fa-solid fa-hourglass-half mr-1" />{cambios.length} cambio(s) de bodega esperando aprobación{aprueba ? '' : ' del maestro'}</p>
      {cambios.map(c => (
        <div key={c.id} className="flex flex-wrap items-center gap-2 bg-white rounded-lg p-2 border border-amber-200">
          {c.ot_numero && <b>{c.ot_numero}</b>}<span>Línea {c.numero_linea} · {c.articulo}</span>
          <Pildora tipo={c.tipo === 'anular' ? 'mal' : 'alerta'}>{c.tipo === 'anular' ? 'ANULAR' : `CORREGIR · cantidad ${fN(c.cantidad_actual)} → ${fN(c.datos?.cantidad)}`}</Pildora>
          <span className="flex-1 text-slate-600">{c.motivo} · {c.pedido_por}</span>
          {aprueba && <><button type="button" className="btn-verde !py-1" onClick={() => void resolver(c, true)}>Aprobar</button><button type="button" className="btn-gris !py-1" onClick={() => void resolver(c, false)}>Rechazar</button></>}
        </div>))}
    </div>
  )
}

// --------------------------------------------------------------------------- Despachar varios repuestos en un solo despacho
interface FilaVarios { texto: string; cantidad: string; trabajo_id: string; estado?: string }
const filaVacia = (trabajo = ''): FilaVarios => ({ texto: '', cantidad: '1', trabajo_id: trabajo })

function FormVarios({ ot, otNumero, trabajos, tecnicos, preventivos, onCerrar, onGuardado }: {
  ot: string; otNumero: string; trabajos: Trabajo[]; tecnicos: Tecnico[]; preventivos: SistemaPreventivo[]
  onCerrar: () => void; onGuardado: (t: string, m?: string, alerta?: boolean) => Promise<void>
}) {
  const msg = useMensaje()
  const [articulos, setArticulos] = useState<SaldoArticulo[] | null>(cacheArticulos)
  const [enlaces, setEnlaces] = useState<Record<string, string>>({})
  const [v, setV] = useState({ tecnico_id: '', trabajo_id: trabajos.length === 1 ? trabajos[0].id : '', taller: '', observacion: '' })
  const [filas, setFilas] = useState<FilaVarios[]>([filaVacia(), filaVacia(), filaVacia()])
  const [ocupado, setOcupado] = useState(false)
  useEffect(() => {
    if (!articulos) leerSaldos().then(a => { cacheArticulos = a; setArticulos(a) }).catch(e => msg.mal(mensajeError(e)))
    const ids = [...new Set(trabajos.map(t => t.intervencion_id))]
    if (ids.length) supabase.from('intervenciones').select('id, sistema_preventivo_id').in('id', ids)
      .then(r => setEnlaces(Object.fromEntries(((r.data || []) as { id: string; sistema_preventivo_id: string | null }[]).filter(x => x.sistema_preventivo_id).map(x => [x.id, x.sistema_preventivo_id as string]))))
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [])
  const etiqueta = (a: SaldoArticulo) => `${a.codigo || ''} · ${a.nombre}`
  const porEtiqueta = useMemo(() => new Map((articulos || []).map(a => [etiqueta(a), a])), [articulos])
  const porCodigo = useMemo(() => new Map((articulos || []).filter(a => a.codigo).map(a => [norm(a.codigo), a])), [articulos])
  const artDe = (f: FilaVarios) => porEtiqueta.get(f.texto) || porCodigo.get(norm(f.texto.split(' · ')[0]))
  const asignados = new Set(trabajos.flatMap(t => t.tecnicos.map(x => x.tecnico_id)))
  const tecOrden = [...tecnicos.filter(t => t.activo && asignados.has(t.id)), ...tecnicos.filter(t => t.activo && !asignados.has(t.id))]
  const poner = (i: number, c: Partial<FilaVarios>) => setFilas(fs => { const n = fs.map((f, j) => j === i ? { ...f, ...c } : f); return n[n.length - 1].texto ? [...n, filaVacia()] : n })
  const usadas = filas.filter(f => f.texto.trim())
  async function despachar() {
    msg.limpiar()
    if (!v.tecnico_id) { msg.mal('Elija el técnico que retira.'); return }
    if (!usadas.length) { msg.mal('Escriba al menos un repuesto.'); return }
    for (const f of usadas) {
      const a = artDe(f); const c = pNum(f.cantidad)
      if (!a) { msg.mal(`“${f.texto}” no está en el kardex: elíjalo de la lista.`); return }
      if (!c || c <= 0) { msg.mal(`Cantidad no válida en ${a.nombre}.`); return }
      if (!(f.trabajo_id || v.trabajo_id) && !v.taller) { msg.mal('Elija el trabajo (en la fila o para todos) o el taller.'); return }
      const pedido = usadas.filter(x => artDe(x)?.id === a.id).reduce((s, x) => s + (pNum(x.cantidad) || 0), 0)
      if (pedido > a.saldo) { msg.mal(`No hay saldo de ${a.nombre}: hay ${fN(a.saldo)} y se piden ${fN(pedido)}.`); return }
    }
    setOcupado(true)
    let bien = 0, mal = 0, negativo = false
    const res = [...filas]
    for (let i = 0; i < res.length; i++) {
      const f = res[i]; if (!f.texto.trim() || f.estado === 'ok') continue
      const a = artDe(f)!; const trabajoId = f.trabajo_id || v.trabajo_id
      const trabajo = trabajos.find(t => t.id === trabajoId)
      const sis = detectarSistema(a, trabajo, enlaces, preventivos)
      const comp = sis ? sugerencia(sis.codigo, a) : {}
      const r = await supabase.rpc('despachar_repuesto', { p: { orden_trabajo_id: ot, articulo_id: a.id, cantidad: pNum(f.cantidad), tecnico_id: v.tecnico_id, trabajo_id: trabajoId || null,
        taller: trabajoId ? null : v.taller, observacion: v.observacion, ...Object.fromEntries(CAMPOS_COMP.map(k => [k, (comp as Record<string, string>)[k] || null])) } })
      if (r.error) { res[i] = { ...f, estado: mensajeError(r.error) }; mal++ } else { res[i] = { ...f, estado: 'ok' }; bien++; if (Number((r.data as { saldo: number }).saldo) < 0) negativo = true }
    }
    setFilas(res); setOcupado(false); cacheArticulos = null
    if (bien) await onGuardado(`${bien} repuesto(s) despachados`, mal ? `${mal} con error: revíselos en la lista.` : `${otNumero} · un solo despacho`, negativo || mal > 0)
    if (!mal) onCerrar()
  }
  return (
    <Modal titulo={`Despachar varios repuestos · ${otNumero}`} icono="fa-layer-group" ancho="max-w-4xl" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" disabled={ocupado || !articulos} onClick={() => void despachar()}><i className="fa-solid fa-check" />Despachar {usadas.length} repuesto(s)</button></>}>
      <p className="text-xs text-slate-500">Todo lo que retira el técnico en una sola vez. Cada fila sale del kardex por separado (con la OT, el móvil y el km). El sistema y los campos de componente se ponen solos, como en el despacho de uno.</p>
      <div className="grid sm:grid-cols-3 gap-3">
        <Campo etiqueta="Técnico que retira"><Autocompletar etiqueta="Técnico que retira" vacio="— Elija —" valor={v.tecnico_id} onChange={x => setV({ ...v, tecnico_id: x })}
          opciones={opcionesPersonas(tecOrden, t => asignados.has(t.id) ? 'en la OT' : '')} /></Campo>
        <Campo etiqueta="Trabajo (para todos)"><select aria-label="Trabajo para todos" className="campo-texto" value={v.trabajo_id} onChange={e => setV({ ...v, trabajo_id: e.target.value })}><option value="">— Sin trabajo concreto —</option>
          {trabajos.map(t => <option key={t.id} value={t.id}>{t.numero_linea} · {t.sistema_nombre} · {t.intervencion_nombre}</option>)}</select></Campo>
        <Campo etiqueta="Taller (si no hay trabajo)"><select aria-label="Taller" className="campo-texto" value={v.taller} disabled={!!v.trabajo_id} onChange={e => setV({ ...v, taller: e.target.value })}><option value="">—</option><option value="mecanica">Mecánica</option><option value="soldadura">Soldadura</option></select></Campo>
      </div>
      <datalist id="dl-art-varios">{(articulos || []).map(a => <option key={a.id} value={etiqueta(a)} />)}</datalist>
      <div className="space-y-1.5" data-despacho-varios>
        {filas.map((f, i) => { const a = artDe(f); return (
          <div key={i} className={'grid grid-cols-12 gap-2 items-center ' + (f.estado === 'ok' ? 'opacity-60' : '')} data-fila-despacho={i}>
            <input aria-label={`Repuesto ${i + 1}`} className="campo-texto col-span-12 sm:col-span-6" list="dl-art-varios" disabled={f.estado === 'ok'} placeholder={articulos ? 'Código o nombre del repuesto…' : 'Cargando artículos…'} value={f.texto} onChange={e => poner(i, { texto: e.target.value, estado: undefined })} />
            <input aria-label={`Cantidad ${i + 1}`} className="campo-texto col-span-3 sm:col-span-1 text-right" inputMode="decimal" disabled={f.estado === 'ok'} value={f.cantidad} onChange={e => poner(i, { cantidad: e.target.value })} />
            <select aria-label={`Trabajo ${i + 1}`} className="campo-texto col-span-9 sm:col-span-4 !text-xs" disabled={f.estado === 'ok'} value={f.trabajo_id} onChange={e => poner(i, { trabajo_id: e.target.value })}><option value="">{v.trabajo_id ? 'El de arriba' : '—'}</option>
              {trabajos.map(t => <option key={t.id} value={t.id}>{t.numero_linea} · {t.intervencion_nombre}</option>)}</select>
            <span className="col-span-12 sm:col-span-1 text-[10px] text-right">{f.estado === 'ok' ? <Pildora tipo="ok">Listo</Pildora> : a ? <span className={a.saldo <= 0 ? 'text-industrial-red font-bold' : 'text-slate-500'}>saldo {fN(a.saldo)}</span> : ''}</span>
            {f.estado && f.estado !== 'ok' && <p className="col-span-12 text-[11px] text-industrial-red -mt-1">{f.estado}</p>}
          </div>) })}
      </div>
      <Campo etiqueta="Observación (para todos)"><input className="campo-texto" value={v.observacion} onChange={e => setV({ ...v, observacion: e.target.value })} /></Campo>
      {msg.vista}
    </Modal>
  )
}

// --------------------------------------------------------------------------- 117/118: baterías cambiadas en la OT
function BateriasOT({ otNumero, cerrada, bats, onCambio }: { ot: string; otNumero: string; cerrada: boolean; bats: MovBateria[]; onCambio: () => Promise<void> }) {
  const pendientes = bats.filter(m => !m.foto_instalada || m.rev_instalada !== 'coincide' || m.rev_casco !== 'coincide').length
  return (
    <div className="border border-amber-300 bg-amber-50/60 rounded-xl p-3 space-y-3" data-baterias-ot>
      <p className="text-[11px] font-black uppercase tracking-wide text-amber-800"><i className="fa-solid fa-car-battery" /> Baterías cambiadas en esta OT
        {pendientes > 0 ? <span className="ml-2 normal-case text-industrial-red" data-baterias-pendientes>· {pendientes} por completar o revisar (la OT no cierra)</span> : <span className="ml-2 normal-case text-emerald-700">· todo revisado ✓</span>}</p>
      {bats.map(m => <RevisarBateria key={m.id} m={m} otNumero={otNumero} cerrada={cerrada} onCambio={onCambio} />)}
      <p className="text-[11px] text-amber-800">El técnico sube la foto de la batería ya puesta, con la serie visible. El supervisor, el maestro o el gerente compara cada foto con la serie escrita y marca <b>Coincide</b> o <b>No coincide</b>. La OT no se cierra hasta que las dos fotos coincidan.</p>
    </div>
  )
}
