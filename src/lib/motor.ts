/* eslint-disable @typescript-eslint/no-explicit-any */
// Motor del kardex: los mismos cálculos de referencias/kardex_bodega.html (saldos, cuadre mensual,
// despachos, componentes y pronóstico con Hunter), sobre una "foto" de los datos leída de la base.
import { del, get, set } from 'idb-keyval'
import { supabase, leerPaginas } from './supabase'
import { leerSaldos } from './inventario'
import { hoyISO } from './formato'

type R = any

// ------------------------------------------------------------------ utilidades (iguales al kardex)
export const r2 = (v: number) => Math.round((v + Number.EPSILON) * 1000) / 1000
export const norm = (s: unknown) => String(s ?? '').trim().replace(/\s+/g, ' ').toUpperCase()
export const today = () => hoyISO()
export function addDays(f: string, n: number) { const d = new Date(f + 'T12:00:00'); d.setDate(d.getDate() + Math.round(n)); return d.toISOString().slice(0, 10) }
export function diffDays(a: string, b: string) { return Math.round((new Date(b + 'T12:00:00').getTime() - new Date(a + 'T12:00:00').getTime()) / 864e5) }
export function monthEnd(m: string) { const [y, mm] = m.split('-').map(Number); return `${m}-${String(new Date(y, mm, 0).getDate()).padStart(2, '0')}` }
export function weekStart(f: string) { const d = new Date(f + 'T12:00:00'); const w = (d.getDay() + 6) % 7; d.setDate(d.getDate() - w); return d.toISOString().slice(0, 10) }
export const curMonth = () => today().slice(0, 7)
const kwl = (s: unknown) => String(s || '').split(',').map(x => norm(x)).filter(Boolean)
export function kmN(v: unknown): number | null { if (v == null || v === '') return null; let n = Number(v); if (isNaN(n) || n <= 0) return null; if (n < 5000) n = n * 1000; return Math.round(n) }
/** Clave de móvil como el kardex: DP0176 → DP176; "DC001-GBP1502" → DC1 */
export function vk(s: unknown) {
  const t = norm(s).replace(/[^A-Z0-9-]/g, ''); const p = t.split(/-+/).filter(Boolean); if (!p.length) return ''
  const m = p[0].match(/^([A-Z]+)0*(\d+)$/); if (m && !/^[A-Z]{3}\d{3,4}$/.test(p[0])) return m[1] + m[2]; return p.join('')
}
export function vsplit(s: unknown) { const t = norm(s).replace(/[^A-Z0-9-]/g, ''); const p = t.split(/-+/).filter(Boolean); return { codigo: p[0] || t, placa: (p.length > 1 && /^[A-Z]{3}\d{3,4}$/.test(p[p.length - 1])) ? p[p.length - 1] : '' } }
export const tipoPref = (k: string) => k.startsWith('DC') ? 'Cabezal' : k.startsWith('MONT') || k.startsWith('MC') ? 'Montacarga' : 'Plataforma'

export const SIS = [
  { id: 'aceite', n: 'Aceite motor', modo: 'km' }, { id: 'caja', n: 'Caja y corona', modo: 'km' }, { id: 'embrague', n: 'Kit de embrague', modo: 'km' },
  { id: 'frenos', n: 'Frenos (zapatas)', modo: 'km' }, { id: 'llantas', n: 'Llantas', modo: 'dias' }, { id: 'radiador', n: 'Radiador', modo: 'falla' },
  { id: 'inyeccion', n: 'Inyección', modo: 'falla' }, { id: 'baterias', n: 'Baterías', modo: 'dias' }
] as const
export const SISN = (id: string) => SIS.find(s => s.id === id)?.n || id
export function sisFromName(v: unknown) {
  const t = norm(v); if (!t) return null
  const s = SIS.find(x => norm(x.n) === t || x.id === t.toLowerCase()); if (s) return s.id
  if (/CAJA|CORONA/.test(t)) return 'caja'; if (/ACEITE/.test(t)) return 'aceite'; if (/EMBRAG/.test(t)) return 'embrague'; if (/FRENO|ZAPATA/.test(t)) return 'frenos'
  if (/LLANTA/.test(t)) return 'llantas'; if (/INYEC|BOMBA/.test(t)) return 'inyeccion'; if (/BATER/.test(t)) return 'baterias'; if (/RADIAD/.test(t)) return 'radiador'; return null
}

// ------------------------------------------------------------------ foto de los datos
export interface Foto {
  items: Map<string, R>; byCod: Map<string, R>; byName: Map<string, R>; ini: Map<string, number>; iniStatus: Map<string, string>
  movs: R[]; conteos: Map<string, R>; cierres: Map<string, R>; cambios: R[]; flota: Map<string, R>; recorrido: R[]; planes: R[]
  tomas: R[]; tomaLineas: R[]; P: R; listas: Record<string, string[]>; compras: R[]; herr: R[]; perdidas: R[]
  /** Lecturas de km por día de cada móvil (odometro_diario, 054): llegan solas del sistema de flota, actas y OT. */
  odo?: Map<string, { f: string; km: number }[]>
  version: number
}

async function paginado(tabla: string, columnas = '*', filtro?: (q: any) => any, orden = 'id'): Promise<R[]> {
  // 104: todas las páginas a la vez; con desempate por id para que ninguna fila se repita ni se pierda entre páginas
  return leerPaginas<R>(c => { let q = supabase.from(tabla).select(columnas, c); if (filtro) q = filtro(q); q = q.order(orden); return orden !== 'id' && /(^|[ ,])id([ ,]|$)|^\*$/.test(columnas) ? q.order('id') : q })
}

const TIPO_VEH: Record<string, string> = { Cabezal: 'Cabezal', Plataforma: 'Plataforma', Recolector: 'Plataforma', Montacargas: 'Montacarga' }
const ESTADO_VEH: Record<string, string> = { activo: 'Activo', parado: 'Parado', venta: 'Venta', tramite: 'Tramite', inhabilitado: 'Inhabilitado', baja: 'Baja', vendido: 'Vendido' }

// 098: todo el kardex en UN viaje (foto_kardex) y después solo lo que cambió. Se guarda en memoria mientras la app
// está abierta; cada 15 minutos se vuelve a bajar completo. Si la base todavía no tiene el 098, se lee como antes.
const COLS_FOTO = ['id', 'fecha', 'articulo_id', 'entrada', 'salida', 'ot_referencia', 'ot_numero', 'orden_trabajo_id', 'movil', 'km', 's3', 'e2',
  'factura', 'proveedor', 'ajuste', 'ajuste_mes', 'kit_embrague', 'frenos', 'aceite', 'motivo_llanta', 'inyeccion', 'llanta', 'observacion',
  'registro', 'modificado_en', 'origen', 'anulado'] as const
// 104: la foto también se guarda en el equipo (del mismo usuario): al volver a abrir la app solo baja lo que cambió.
// Cada 4 horas se vuelve a bajar completa por seguridad.
let cacheKardex: { movs: Map<string, R>; hasta: string; completo: number; uid?: string } | null = null
const CLAVE_KARDEX = 'kardex-foto-v1'
const COMPLETO_CADA = 24 * 3600e3 // 105: una vez al día (lo cambiado llega siempre aparte)
supabase.auth.onAuthStateChange(ev => {
  if (ev === 'SIGNED_OUT' || ev === 'SIGNED_IN') cacheKardex = null
  if (ev === 'SIGNED_OUT') void del(CLAVE_KARDEX).catch(() => undefined) // al salir no queda el kardex en el equipo
})

async function leerKardexRapido(): Promise<{ movs: R[]; odos: R[] } | null> {
  const ahora = Date.now()
  const uid = (await supabase.auth.getSession()).data.session?.user.id
  if (!cacheKardex && uid) {
    const g = await get<{ movs: R[]; hasta: string; completo: number; uid: string }>(CLAVE_KARDEX).catch(() => undefined)
    if (g && g.uid === uid) cacheKardex = { movs: new Map(g.movs.map(m => [m.id as string, m])), hasta: g.hasta, completo: g.completo, uid }
  }
  const c = cacheKardex && cacheKardex.uid === uid && ahora - cacheKardex.completo < COMPLETO_CADA ? cacheKardex : null
  const desde = c ? new Date(new Date(c.hasta).getTime() - 10 * 60e3).toISOString() : null
  const r = await supabase.rpc('foto_kardex', { p_desde: desde })
  if (r.error || !r.data) return null
  const d = r.data as { hasta: string; movs: unknown[][]; odos: unknown[][] }
  const base = c || { movs: new Map<string, R>(), hasta: d.hasta, completo: ahora, uid }
  for (const a of d.movs) {
    const f: R = {}; COLS_FOTO.forEach((k, i) => { f[k] = a[i] })
    if (f.anulado) base.movs.delete(f.id); else base.movs.set(f.id, f)
  }
  base.hasta = d.hasta; cacheKardex = base
  const movs = [...base.movs.values()].sort((x, y) => x.id < y.id ? -1 : x.id > y.id ? 1 : 0)
  if (uid) void set(CLAVE_KARDEX, { movs, hasta: base.hasta, completo: base.completo, uid }).catch(() => undefined)
  return { movs, odos: d.odos.map(([fecha, codigo, km]) => ({ fecha, codigo, km })) }
}

// 105: la foto se arma por partes. Después de guardar algo solo se vuelve a leer la parte que cambió
// (por ejemplo, al contar una línea, solo esa línea), y la última foto queda en el equipo para mostrarse
// al instante al volver a Inventarios mientras se actualiza por detrás.
export type ParteFoto = 'saldos' | 'movs' | 'conteos' | 'cierres' | 'cambios' | 'flota' | 'recorrido' | 'planes' | 'tomas' | 'sist' | 'listas' | 'compras' | 'herr' | 'perdidas'
const CARGAS: Record<ParteFoto, () => Promise<R>> = {
  // 104: los mismos saldos que usa la lista (una sola descarga), en el orden por id de siempre
  saldos: () => leerSaldos(true).then(x => [...x].sort((a, b) => a.id < b.id ? -1 : a.id > b.id ? 1 : 0)),
  movs: async () => {
    const x = await leerKardexRapido().catch(() => null); if (x) return x
    const [movs, odos] = await Promise.all([paginado('v_movimientos_inventario', 'id, fecha, articulo_id, entrada, salida, ot_referencia, ot_numero, orden_trabajo_id, movil, km, s3, e2, factura, proveedor, ajuste, ajuste_mes, kit_embrague, frenos, aceite, motivo_llanta, inyeccion, llanta, observacion, registro, modificado_en, origen', q => q.eq('anulado', false)),
      paginado('v_odometro_diario', 'id, fecha, codigo, km').catch(() => [] as R[])])
    return { movs, odos }
  },
  conteos: () => paginado('inv_conteos_mes'),
  cierres: () => paginado('inv_cierres'),
  cambios: () => paginado('cambios_componentes', '*', q => q.eq('anulado', false)),
  flota: () => paginado('v_vehiculos', 'id, codigo, placa, nombre_hunter, tipo_vehiculo, estado'),
  recorrido: () => paginado('recorrido_hunter', 'fecha, km', undefined, 'fecha'),
  planes: () => paginado('planes_preventivos', '*', q => q.eq('anulado', false)),
  tomas: () => Promise.all([paginado('inv_tomas'), paginado('v_conteo_lineas')]).then(([t, l]) => ({ t, l })),
  sist: () => Promise.all([paginado('sistemas_preventivos'), supabase.from('parametros_preventivos').select('*').maybeSingle().then(r => r.data as R)]).then(([s, p]) => ({ s, p })),
  listas: () => paginado('listas_valores', 'lista, valor, orden, activo', q => q.eq('activo', true), 'orden'),
  compras: () => paginado('compras', '*', q => q.eq('anulado', false)),
  herr: () => paginado('herramientas_prestamos', '*', q => q.eq('anulado', false)),
  perdidas: () => paginado('perdidas_insumos', '*', q => q.eq('anulado', false))
}
const TODAS = Object.keys(CARGAS) as ParteFoto[]
type Crudo = Partial<Record<ParteFoto, R>> & { uid?: string; en: number }
let crudo: Crudo | null = null
const CLAVE_RESTO = 'inventario-foto-v1'
supabase.auth.onAuthStateChange(ev => {
  if (ev === 'SIGNED_OUT' || ev === 'SIGNED_IN') crudo = null
  if (ev === 'SIGNED_OUT') void del(CLAVE_RESTO).catch(() => undefined)
})
// Partes cambiadas a mano en pantalla (sin volver a leerlas): la próxima carga por partes las vuelve a leer
const pendientes = new Set<ParteFoto>()
export function parteCambiada(p: ParteFoto) { pendientes.add(p) }
const uidActual = async () => (await supabase.auth.getSession()).data.session?.user.id

/** Foto completa (sin partes) o solo las partes indicadas, reutilizando lo demás de la última foto. */
export async function cargarFoto(partes?: ParteFoto[]): Promise<Foto> {
  const uid = await uidActual()
  const base = partes && crudo && crudo.uid === uid ? crudo : null
  const pedir = base ? [...new Set([...partes!, ...pendientes])] : TODAS
  pendientes.clear()
  const res = await Promise.all(pedir.map(k => CARGAS[k]()))
  const nuevo: Crudo = { ...(base || {}), uid, en: base ? base.en : Date.now() }
  pedir.forEach((k, i) => { nuevo[k] = res[i] })
  crudo = nuevo
  // En el equipo se guarda todo menos los movimientos (esos ya los guarda la foto del kardex)
  if (uid) void set(CLAVE_RESTO, { ...nuevo, movs: { odos: nuevo.movs?.odos || [] } }).catch(() => undefined)
  return armarFoto(nuevo)
}

/** La última foto de este usuario (memoria o equipo), para mostrarla al instante. Null si no hay o es de hace más de 4 horas. */
export async function fotoGuardada(): Promise<Foto | null> {
  try {
    const uid = await uidActual(); if (!uid) return null
    if (crudo && crudo.uid === uid && Date.now() - crudo.en < COMPLETO_CADA) return armarFoto(crudo)
    const g = await get<Crudo>(CLAVE_RESTO); if (!g || g.uid !== uid || Date.now() - g.en > COMPLETO_CADA) return null
    const k = await get<{ movs: R[]; uid: string }>(CLAVE_KARDEX); if (!k || k.uid !== uid) return null
    crudo = { ...g, movs: { movs: k.movs, odos: g.movs?.odos || [] } }
    return armarFoto(crudo)
  } catch { return null }
}

function armarFoto(c: Crudo): Foto {
  const sal: R[] = c.saldos || [], movs: R[] = c.movs?.movs || [], odos: R[] = c.movs?.odos || []
  const conteos: R[] = c.conteos || [], cierres: R[] = c.cierres || [], cambios: R[] = c.cambios || [], veh: R[] = c.flota || []
  const recorrido: R[] = c.recorrido || [], planes: R[] = c.planes || [], tomas: R[] = c.tomas?.t || [], lineas: R[] = c.tomas?.l || []
  const sist: R[] = c.sist?.s || [], par: R = c.sist?.p, listas: R[] = c.listas || [], compras: R[] = c.compras || [], herr: R[] = c.herr || [], perdidas: R[] = c.perdidas || []
  const items = new Map<string, R>(), byCod = new Map<string, R>(), byName = new Map<string, R>(), ini = new Map<string, number>(), iniStatus = new Map<string, string>()
  for (const s of sal) {
    const it = { id: s.id, cod: s.codigo, art: s.nombre, tipo: s.tipo, costo: s.costo === null ? 0 : Number(s.costo), min: s.minimo === null ? null : Number(s.minimo), max: s.maximo === null ? null : Number(s.maximo), ubic: s.ubicacion }
    items.set(it.id, it); if (it.cod && !byCod.has(norm(it.cod))) byCod.set(norm(it.cod), it); if (!byName.has(norm(it.art))) byName.set(norm(it.art), it)
    ini.set(it.id, Number(s.saldo_inicial) || 0); if (s.status_codigo) iniStatus.set(it.id, s.status_codigo)
  }
  const mv = movs.map(m => ({
    id: m.id, fecha: m.fecha, itemId: m.articulo_id, ent: Number(m.entrada) || 0, sal: Number(m.salida) || 0, ot: m.ot_numero || m.ot_referencia || '', otId: m.orden_trabajo_id,
    movil: m.movil || '', km: m.km, s3: m.s3, e2: m.e2, fact: m.factura, prov: m.proveedor, ajuste: m.ajuste, ajusteMes: m.ajuste_mes, kit: m.kit_embrague, frenos: m.frenos,
    aceite: m.aceite, motivo: m.motivo_llanta, inyeccion: m.inyeccion, llanta: m.llanta, obs: m.observacion, by: m.registro, u: m.modificado_en, origen: m.origen
  }))
  const flota = new Map<string, R>()
  for (const v of veh) {
    const key = vk(v.codigo); if (!key || flota.has(key)) continue
    flota.set(key, { id: key, key, vehiculoId: v.id, codigo: v.codigo, placa: v.placa || '', nombre: v.nombre_hunter || (v.codigo + (v.placa ? '-' + v.placa : '')), tipo: TIPO_VEH[v.tipo_vehiculo] || tipoPref(key), estado: ESTADO_VEH[v.estado] || 'Activo' })
  }
  const sis: R = {}
  for (const s of sist) sis[s.codigo] = {
    cab: num(s.intervalo_cabezal), pla: num(s.intervalo_plataforma), mon: num(s.intervalo_montacarga), dias: num(s.dias_sin_km), pre: num(s.pct_prematuro),
    auto: !!s.registro_automatico, inc: s.incluye || '', exc: s.excluye || '', kmInc: s.km_incluye || '', kmExc: s.km_excluye || '', falla: s.motivos_falla || '', _id: s.id
  }
  for (const s of SIS) sis[s.id] ||= { cab: 0, pla: 0, mon: 0, dias: 0, pre: 0, auto: false, inc: '', exc: '' }
  const P = { ventana: par?.ventana_dias ?? 60, tope: par?.tope_dias ?? 365, prox: par?.proximo_dias ?? 30, sis }
  const L: Record<string, string[]> = {}
  for (const l of listas) (L[l.lista] ||= []).push(l.valor)
  return {
    items, byCod, byName, ini, iniStatus, movs: mv,
    conteos: new Map(conteos.map(c => [c.mes + '|' + c.articulo_id, { id: c.id, mes: c.mes, itemId: c.articulo_id, sist: c.saldo_sistema === null ? null : Number(c.saldo_sistema), fis: c.fisico === null ? null : Number(c.fisico), crit: c.criterio || '', obs: c.observacion || '' }])),
    cierres: new Map(cierres.map(c => [c.mes, c])),
    cambios: cambios.map(c => ({ id: c.id, movil: c.movil, sis: c.sistema, fecha: c.fecha, km: c.km === null ? null : Number(c.km), det: c.detalle, nota: c.nota, origen: c.origen, estado: c.estado, movIds: c.movimientos || [], by: c.kardex_registro, _rec: c })),
    flota, recorrido: combinarRecorrido(recorrido.map(r => ({ fecha: r.fecha, km: r.km })), odos), planes, tomas, tomaLineas: lineas, P, listas: L,
    compras, herr, perdidas, odo: lecturasPorMovil(odos), version: Date.now()
  }
}
/**
 * Recorrido diario por móvil: el reporte de Hunter más el km que llega solo (sincronización de flota,
 * actas, OT) guardado como lectura del día en odometro_diario (054). Km de un día = lectura del día −
 * lectura anterior; si hubo días sin lectura, se reparte en partes iguales. Si Hunter tiene dato para
 * ese día y móvil, manda Hunter. Se ignoran bajas de odómetro y saltos de más de 1.500 km por día.
 */
export function combinarRecorrido(hunter: { fecha: string; km: Record<string, number> }[], odos: { fecha: string; codigo: string; km: number | string }[]) {
  const dias = new Map<string, Record<string, number>>()
  for (const h of hunter) if (h.fecha) dias.set(h.fecha, { ...(h.km || {}) })
  const hunterTiene = (f: string, k: string) => Number(dias.get(f)?.[k]) > 0
  const porMovil = new Map<string, { f: string; km: number }[]>()
  for (const o of odos) { const k = vk(o.codigo); if (!k || !(Number(o.km) > 0)) continue; (porMovil.get(k) || porMovil.set(k, []).get(k)!).push({ f: String(o.fecha).slice(0, 10), km: Number(o.km) }) }
  const extra = new Map<string, Record<string, number>>()
  for (const [k, ls] of porMovil) {
    ls.sort((a, b) => a.f.localeCompare(b.f))
    for (let i = 1; i < ls.length; i++) {
      const n = diffDays(ls[i - 1].f, ls[i].f), d = ls[i].km - ls[i - 1].km
      if (n < 1 || d <= 0 || d / n > 1500) continue
      for (let j = n - 1; j >= 0; j--) { const f = addDays(ls[i].f, -j); if (!hunterTiene(f, k)) (extra.get(f) || extra.set(f, {}).get(f)!)[k] = d / n }
    }
  }
  for (const [f, m] of extra) dias.set(f, { ...(dias.get(f) || {}), ...m })
  return [...dias.entries()].map(([fecha, km]) => ({ fecha, km })).sort((a, b) => a.fecha.localeCompare(b.fecha))
}
function lecturasPorMovil(odos: { fecha: string; codigo: string; km: number | string }[]) {
  const m = new Map<string, { f: string; km: number }[]>()
  for (const o of odos) { const k = vk(o.codigo); if (!k || !(Number(o.km) > 0)) continue; (m.get(k) || m.set(k, []).get(k)!).push({ f: String(o.fecha).slice(0, 10), km: Number(o.km) }) }
  for (const ls of m.values()) ls.sort((a, b) => a.f.localeCompare(b.f))
  return m
}
/**
 * Km que tenía un móvil un día, según las lecturas que llegan solas (sistema de flota cada 5 min, actas, OT).
 * La lectura de ese día; si no hay, se interpola entre la lectura anterior y la siguiente (hasta 15 días de
 * distancia); si solo hay una cerca (hasta 3 días), esa. Null si no hay lecturas cerca.
 */
export function kmDelDia(F: Foto, movil: string, fecha: string): number | null {
  const ls = F.odo?.get(vk(movil)); if (!ls?.length || !fecha) return null
  let a: { f: string; km: number } | null = null, b: { f: string; km: number } | null = null
  for (const l of ls) { if (l.f <= fecha) a = l; else { b = l; break } }
  if (a && a.f === fecha) return a.km
  if (a && b && diffDays(a.f, b.f) <= 15 && b.km >= a.km) return Math.round(a.km + (b.km - a.km) * diffDays(a.f, fecha) / diffDays(a.f, b.f))
  if (a && diffDays(a.f, fecha) <= 3) return a.km
  if (b && diffDays(fecha, b.f) <= 3) return b.km
  return null
}
const num = (v: unknown) => (v === null || v === undefined || v === '' ? 0 : Number(v))

// ------------------------------------------------------------------ saldos y cuadre mensual
const cacheSaldos = new WeakMap<Foto, Map<string, Map<string, R>>>()
/** Saldos hasta una fecha (incluida). excludeAjMes: sin los ajustes generados por el cierre de ese mes. */
export function saldos(F: Foto, hasta?: string, excludeAjMes?: string): Map<string, R> {
  const key = (hasta || '*') + '|' + (excludeAjMes || '')
  let c = cacheSaldos.get(F); if (!c) { c = new Map(); cacheSaldos.set(F, c) }
  if (c.has(key)) return c.get(key)!
  const m = new Map<string, R>()
  const g = (id: string) => { let o = m.get(id); if (!o) { o = { ini: 0, ent: 0, sal: 0, saldo: 0, ult: null }; m.set(id, o) } return o }
  for (const [id, v] of F.ini) g(id).ini += v
  for (const mv of F.movs) {
    if (hasta && mv.fecha > hasta) continue
    if (excludeAjMes && mv.ajusteMes === excludeAjMes) continue
    const o = g(mv.itemId); o.ent += mv.ent; o.sal += mv.sal; if (!o.ult || mv.fecha > o.ult) o.ult = mv.fecha
  }
  for (const o of m.values()) o.saldo = r2(o.ini + o.ent - o.sal)
  c.set(key, m); return m
}
export const sal0 = { ini: 0, ent: 0, sal: 0, saldo: 0 }

export function cierreRows(F: Foto, mes: string) {
  const hasta = monthEnd(mes), S = saldos(F, hasta, mes)
  return [...F.items.values()].map(it => {
    const s = S.get(it.id) || sal0, c = F.conteos.get(mes + '|' + it.id) || {}
    const calc = s.saldo, sist = c.sist ?? null, fis = c.fis ?? null
    const ref = it.tipo === 'CONTABLE' ? sist : calc
    const dif = (fis != null && ref != null) ? r2(fis - ref) : null
    const difCalc = fis != null ? r2(fis - calc) : null
    const estado = fis == null ? 'Pendiente' : (ref == null ? 'Falta saldo sistema' : dif === 0 ? '✅ CUADRA' : dif! > 0 ? '🔵 SOBRA' : '🔴 FALTA')
    let diag = ''
    if (it.tipo === 'CONTABLE' && fis != null && sist != null && dif !== 0) diag = difCalc === 0 ? 'Kardex = físico → falta registrar en SISTEMA' : (r2(sist - calc) === 0 ? 'Sistema = kardex → falta registrar en KARDEX / pérdida' : 'Revisar: físico, sistema y kardex distintos')
    const nota = dif == null ? '' : dif === 0 ? 'CUADRADO' : dif > 0 ? 'MAS EN FISICO QUE EN SISTEMA' : 'MAS EN SISTEMA QUE EN FISICO'
    return { id: it.id, it, cod: it.cod, art: it.art, tipo: it.tipo, calc, sist, fis, dif, difCalc, pct: (dif != null && ref) ? dif / ref : null, estado, diag, costo: it.costo || 0, valor: dif != null ? dif * (it.costo || 0) : null, crit: c.crit || '', obs: c.obs || '', nota, movsMes: s.ent + s.sal }
  })
}
export function cierreStats(F: Foto, mes: string) {
  const rows = cierreRows(F, mes)
  const o = (t: boolean) => {
    const r = rows.filter(x => t ? x.tipo === 'CONTABLE' : x.tipo !== 'CONTABLE'); const c = r.filter(x => x.fis != null)
    return { total: r.length, contados: c.length, cuadra: c.filter(x => x.dif === 0).length, falta: c.filter(x => (x.dif ?? 0) < 0).length, sobra: c.filter(x => (x.dif ?? 0) > 0).length, sinSist: c.filter(x => x.dif == null).length,
      valor: c.reduce((a, x) => a + (x.valor || 0), 0), vFalta: c.reduce((a, x) => a + ((x.valor || 0) < 0 ? x.valor! : 0), 0), vSobra: c.reduce((a, x) => a + ((x.valor || 0) > 0 ? x.valor! : 0), 0) }
  }
  return { rows, C: o(true), E: o(false) }
}
export function monthClosed(F: Foto, fecha: string) { return F.cierres.get((fecha || '').slice(0, 7))?.estado === 'CERRADO' }

// ------------------------------------------------------------------ despachos e insumos
export function salidasReales(F: Foto) { return F.movs.filter(m => m.sal > 0 && !m.ajusteMes && !m.ajuste) }
export function costoLinea(F: Foto, m: R) { const it = F.items.get(m.itemId); return it?.tipo === 'CONTABLE' ? (m.sal || 0) * (it.costo || 0) : 0 }
const dkey = (m: R) => (m.ot || '') + '|' + (m.movil || '')
export function despachosMes(F: Foto, mes: string) {
  const ndays = +monthEnd(mes).slice(8), days: R[] = []
  for (let i = 1; i <= ndays; i++) days.push({ d: mes + '-' + String(i).padStart(2, '0'), desp: new Set(), lin: 0, val: 0, mov: new Set() })
  const moviles = new Map<string, R>(); let lin = 0, val = 0; const desp = new Set<string>()
  for (const m of salidasReales(F)) {
    if (!m.fecha || !m.fecha.startsWith(mes)) continue
    const o = days[+m.fecha.slice(8) - 1]; if (!o) continue
    const k = m.fecha + '|' + dkey(m), c = costoLinea(F, m)
    o.desp.add(k); o.lin++; o.val += c; if (m.movil) o.mov.add(m.movil); desp.add(k); lin++; val += c
    if (m.movil) { let x = moviles.get(m.movil); if (!x) { x = { movil: m.movil, desp: new Set(), lin: 0, val: 0 }; moviles.set(m.movil, x) } x.desp.add(k); x.lin++; x.val += c }
  }
  return { days, lin, val, desp: desp.size, moviles: [...moviles.values()].map(x => ({ ...x, desp: x.desp.size })).sort((a, b) => b.desp - a.desp) }
}
export function repetidos(F: Foto, desde: string, hasta: string, minVeces: number) {
  const g = new Map<string, R>()
  for (const m of salidasReales(F)) {
    if (!m.movil || !m.fecha || m.fecha < desde || m.fecha > hasta) continue
    const k = norm(m.movil) + '|' + m.itemId; let o = g.get(k)
    if (!o) { o = { id: k, movil: norm(m.movil), itemId: m.itemId, fechas: new Set(), ots: new Set(), cant: 0, val: 0 }; g.set(k, o) }
    o.fechas.add(m.fecha); if (m.ot) o.ots.add(m.ot); o.cant += m.sal; o.val += costoLinea(F, m)
  }
  return [...g.values()].filter(o => o.fechas.size >= minVeces).map(o => {
    const f = [...o.fechas].sort() as string[]; let gap = 1e9; for (let i = 1; i < f.length; i++) gap = Math.min(gap, diffDays(f[i - 1], f[i]))
    const it = F.items.get(o.itemId) || {}
    return { ...o, veces: f.length, fechasL: f, gap, cod: it.cod, art: it.art, tipo: it.tipo, ots: [...o.ots] }
  }).sort((a, b) => b.veces - a.veces || b.val - a.val)
}
export function topInsumos(F: Foto, desde: string, hasta: string) {
  const g = new Map<string, R>()
  for (const m of salidasReales(F)) {
    if (m.fecha < desde || m.fecha > hasta) continue
    let o = g.get(m.itemId); if (!o) { o = { it: F.items.get(m.itemId) || {}, q: 0, v: 0, mov: new Set(), d: new Set() }; g.set(m.itemId, o) }
    o.q += m.sal; o.v += costoLinea(F, m); if (m.movil) o.mov.add(norm(m.movil)); o.d.add(m.fecha + '|' + dkey(m))
  }
  return [...g.values()].map(o => ({ ...o, mov: o.mov.size, d: o.d.size }))
}
export function sinMovimiento(F: Foto, dias: number) {
  const S = saldos(F), lim = addDays(today(), -dias), ult = new Map<string, string>()
  for (const m of F.movs) if (m.fecha && (!ult.get(m.itemId) || m.fecha > ult.get(m.itemId)!)) ult.set(m.itemId, m.fecha)
  return [...F.items.values()].filter(it => it.tipo === 'CONTABLE' && (S.get(it.id) || sal0).saldo > 0 && (!ult.get(it.id) || ult.get(it.id)! < lim))
    .map(it => { const s = (S.get(it.id) || sal0).saldo; return { it, saldo: s, valor: s * (it.costo || 0), ult: ult.get(it.id) || null } }).sort((a, b) => b.valor - a.valor)
}
export function tomaStats(F: Foto, t: R) {
  const L = F.tomaLineas.filter(l => l.toma_id === t.id); let cont = 0, dif = 0, val = 0
  for (const l of L) { if (l.fisico == null) continue; cont++; const d = r2(Number(l.fisico) - Number(l.calculado ?? 0)); if (d) { dif++; const i = F.items.get(l.articulo_id); val += i?.tipo === 'CONTABLE' ? d * (i.costo || 0) : 0 } }
  return { n: L.length, cont, dif, val }
}

// ------------------------------------------------------------------ componentes y pronóstico (Hunter)
function flagsOf(m: R): [string, string][] {
  const r: [string, string][] = []
  if (m.aceite) r.push([/CAJA|CORONA/.test(norm(m.aceite)) ? 'caja' : 'aceite', m.aceite]); if (m.kit) r.push(['embrague', m.kit])
  if (m.frenos) r.push(['frenos', m.frenos]); if (m.motivo) r.push(['llantas', m.motivo]); if (m.inyeccion) r.push(['inyeccion', m.inyeccion]); return r
}
function sugSis(it: R, P: R) { const a = norm(it.art); for (const s of SIS) { const r = P.sis[s.id]; if (kwl(r.exc).some(w => a.includes(w))) continue; if (kwl(r.inc).some(w => a.includes(w))) return s.id } return null }
function kmSis(it: R, P: R) { const a = norm(it.art); for (const s of SIS) { const r = P.sis[s.id]; if (!r.kmInc) continue; if (kwl(r.kmExc).some(w => a.includes(w))) continue; if (kwl(r.kmInc).some(w => a.includes(w))) return s.id } return null }
export function detAuto(s: string, art: string) {
  const a = norm(art)
  if (s === 'embrague') return /VOLANTE/.test(a) ? 'COMPLETO' : /KIT/.test(a) ? 'PLATO' : /FORRO/.test(a) ? 'FORRO (REFORRADO)' : /PLATO/.test(a) ? 'PLATO' : /DISCO/.test(a) ? 'DISCO' : ''
  if (s === 'frenos') return /MANO/.test(a) ? 'ZAPATAS FRENO DE MANO' : /DELANT/.test(a) ? 'ZAPATAS DELANTERAS' : /POST/.test(a) ? 'ZAPATAS POSTERIORES' : /REMACHE|FORRO|BANDA/.test(a) ? 'REFORRADO DE ZAPATAS' : 'ZAPATAS'
  if (s === 'baterias') return /2DA|SEGUNDA|RECARG|REPARAD/.test(a) ? 'DE SEGUNDA / RECARGADA' : 'NUEVA'
  return ''
}
export function detOpts(F: Foto, sis: string): string[] {
  return sis === 'aceite' ? [] : sis === 'caja' ? ['CAJA', 'CORONA', 'CAJA Y CORONA'] : sis === 'embrague' ? (F.listas.kit_embrague || []) : sis === 'frenos' ? (F.listas.frenos || [])
    : sis === 'llantas' ? (F.listas.motivo_llanta || []) : sis === 'baterias' ? ['NUEVA', 'DE SEGUNDA / RECARGADA'] : (F.listas.inyeccion || [])
}

const cacheRec = new WeakMap<Foto, R>()
export function recIdx(F: Foto) {
  if (cacheRec.has(F)) return cacheRec.get(F)
  const days = F.recorrido.filter(r => r.fecha && r.km).sort((a, b) => a.fecha.localeCompare(b.fecha))
  const per = new Map<string, { f: string[]; c: number[] }>()
  for (const d of days) for (const [v, km] of Object.entries(d.km as Record<string, number>)) {
    if (!(Number(km) > 0)) continue
    let o = per.get(v); if (!o) { o = { f: [], c: [] }; per.set(v, o) }
    const prev = o.c.length ? o.c[o.c.length - 1] : 0; o.f.push(d.fecha); o.c.push(prev + Number(km))
  }
  const last = days.length ? days[days.length - 1].fecha : null
  const wStart = last ? addDays(last, -(F.P.ventana - 1)) : null
  const wDays = last ? days.filter(d => d.fecha >= wStart!).length : 0
  const R0 = { per, last, first: days[0]?.fecha || null, wStart, wDays, nDays: days.length }
  cacheRec.set(F, R0); return R0
}
function bs(arr: string[], x: string) { let lo = 0, hi = arr.length; while (lo < hi) { const m = (lo + hi) >> 1; if (arr[m] < x) lo = m + 1; else hi = m } return lo }
export function kmDesde(F: Foto, key: string, f: string) { const o = recIdx(F).per.get(key); if (!o) return null; const i = bs(o.f, f); const tot = o.c[o.c.length - 1]; return i === 0 ? tot : tot - o.c[i - 1] }
export function kmEntre(F: Foto, key: string, a: string, b: string) { const o = recIdx(F).per.get(key); if (!o) return null; const i = bs(o.f, a), j = bs(o.f, b); const ca = i === 0 ? 0 : o.c[i - 1], cb = j === 0 ? 0 : o.c[j - 1]; return cb - ca }
export function promDia(F: Foto, key: string) { const R0 = recIdx(F); if (!R0.wDays) return null; const s = kmDesde(F, key, R0.wStart); return s == null ? 0 : s / R0.wDays }
export function vehInfo(key: string, Fl: Map<string, R>) { return Fl.get(key) || { key, id: key, codigo: key, placa: '', tipo: tipoPref(key), estado: 'Activo', implicit: true } }
function intervalo(sp: R, tipo: string) { return tipo === 'Cabezal' ? +sp.cab : tipo === 'Montacarga' ? +(sp.mon || 0) : +sp.pla }

const cachePrev = new WeakMap<Foto, R>()
/** Eventos (cambios) por sistema, matriz con pronóstico y sugerencias por confirmar — igual que el kardex. */
export function prevData(F: Foto) {
  if (cachePrev.has(F)) return cachePrev.get(F)
  const P = F.P, I = F.items, Fl = F.flota, td = today()
  const ev: Record<string, R[]> = {}; SIS.forEach(s => (ev[s.id] = []))
  const byMov = new Map<string, R>(), disc = new Set<string>()
  for (const c of F.cambios) {
    if (c.estado === 'DESCARTADO') { (c.movIds || []).forEach((id: string) => disc.add(id)); continue }
    const key = vk(c.movil); if (!key || !ev[c.sis]) continue
    const e = { id: c.id, rec: c, key, movil: c.movil, sis: c.sis, fecha: c.fecha, km: kmN(c.km), det: c.det || '', nota: c.nota || '', origen: c.origen || 'Manual', stored: true, items: [] as R[], qty: 0, costo: 0, movIds: [] as string[], ots: [] as string[] }
    ev[c.sis].push(e); (c.movIds || []).forEach((id: string) => byMov.set(id, e))
  }
  const attach = (e: R, m: R, det?: string) => { const it = I.get(m.itemId) || {}; e.items.push({ art: it.art, q: m.sal, movId: m.id }); e.qty += m.sal; e.costo += costoLinea(F, m); if (!e.km && kmN(m.km)) e.km = kmN(m.km); if (!e.det && det) e.det = det; e.movIds.push(m.id); if (m.ot && !e.ots.includes(m.ot)) e.ots.push(m.ot) }
  const near = (sis: string, key: string, f: string) => ev[sis].find(e => e.key === key && e.fecha && Math.abs(diffDays(e.fecha, f)) <= 3)
  const sal = salidasReales(F).filter(m => m.movil && m.fecha).sort((a, b) => a.fecha.localeCompare(b.fecha))
  const cands: R[] = [], kmPend: R[] = []
  for (const m of sal) {
    const key = vk(m.movil); if (!key) continue
    if (byMov.has(m.id)) { attach(byMov.get(m.id), m); continue }
    if (!Fl.has(key) && !/^[A-Z]{1,5}\d+$/.test(key) && !/^[A-Z]{3}\d{3,4}$/.test(key)) continue
    const fl = flagsOf(m)
    if (fl.length) { for (const [s, det] of fl) { let e = near(s, key, m.fecha); if (!e) { e = { id: 'K|' + s + '|' + key + '|' + m.fecha, key, movil: m.movil, sis: s, fecha: m.fecha, km: null, det: '', nota: '', origen: m.origen === 'ot' ? 'OT' : 'Kardex', stored: false, items: [], qty: 0, costo: 0, movIds: [], ots: [] }; ev[s].push(e) } attach(e, m, det) } continue }
    const it = I.get(m.itemId); if (!it) continue
    const ks = kmSis(it, P)
    if (ks) {
      if (kmN(m.km)) { let e = near(ks, key, m.fecha); if (!e) { e = { id: 'KM|' + ks + '|' + key + '|' + m.fecha, key, movil: m.movil, sis: ks, fecha: m.fecha, km: null, det: '', nota: '', origen: 'Kardex (km registrado)', stored: false, auto: true, items: [], qty: 0, costo: 0, movIds: [], ots: [] }; ev[ks].push(e) } attach(e, m, ks === 'caja' ? (/CORONA/.test(norm(it.art)) ? 'CORONA' : 'CAJA') : ''); continue }
      else kmPend.push([m, key, ks, it])
    }
    if (disc.has(m.id)) continue
    const s = sugSis(it, P); if (!s) continue
    if (P.sis[s].auto) { let e = near(s, key, m.fecha); if (!e) { e = { id: 'A|' + s + '|' + key + '|' + m.fecha, key, movil: m.movil, sis: s, fecha: m.fecha, km: null, det: '', nota: '', origen: 'Kardex (automático)', stored: false, auto: true, items: [], qty: 0, costo: 0, movIds: [], ots: [] }; ev[s].push(e) } attach(e, m, detAuto(s, it.art)); continue }
    cands.push([m, key, s])
  }
  const pendUsed = new Set<string>()
  for (const [m, key, ks] of kmPend) { const e = near(ks, key, m.fecha); if (e && !e.movIds.includes(m.id)) { attach(e, m); pendUsed.add(m.id) } }
  for (let i = cands.length - 1; i >= 0; i--) if (pendUsed.has(cands[i][0].id)) cands.splice(i, 1)
  const sug = new Map<string, R>()
  for (const [m, key, s] of cands) {
    const e = near(s, key, m.fecha); if (e) { attach(e, m); continue }
    const id = 'S|' + s + '|' + key + '|' + m.fecha; let g = sug.get(id)
    if (!g) { g = { id, key, movil: m.movil, sis: s, fecha: m.fecha, km: null, items: [], qty: 0, costo: 0, movIds: [], ots: [] }; sug.set(id, g) }
    attach(g, m)
  }
  for (const e of ev.inyeccion) {
    if (e.det && !e.auto) continue
    const a = e.items.map((i: R) => norm(i.art)).join(' ')
    const b = /BOMBA DE INYEC|BOMBA INYEC/.test(a), i = /INYECTOR/.test(a.replace(/BOMBA DE INYECCION|BOMBA INYECCION/g, ''))
    if (b || i) e.det = b && i ? 'BOMBA E INYECTORES' : b ? 'BOMBA' : 'INYECTORES'
  }
  const mat: Record<string, R[]> = {}, allEv: R[] = []
  for (const s of SIS) {
    const sp = P.sis[s.id], list = ev[s.id].filter(e => e.fecha).sort((a, b) => a.fecha.localeCompare(b.fecha)), byKey = new Map<string, R[]>()
    for (const e of list) { let a = byKey.get(e.key); if (!a) { a = []; byKey.set(e.key, a) } a.push(e) }
    const rows: R[] = []; const keys = new Set([...Fl.keys(), ...byKey.keys()])
    const fal = kwl(sp.falla)
    for (const key of keys) {
      const v = vehInfo(key, Fl), evs = byKey.get(key) || []
      if (v.implicit && !evs.length) continue
      const tipo = v.tipo || tipoPref(key), intv = intervalo(sp, tipo)
      let prev: R = null
      for (const e of evs) {
        e.tipo = tipo; e.falla = fal.length && fal.some(w => norm(e.det).includes(w))
        if (prev) {
          e.dDias = diffDays(prev.fecha, e.fecha); e.rec = kmEntre(F, key, prev.fecha, e.fecha)
          if (e.km && prev.km && e.km < prev.km) e.kmErr = true
          e.dKm = (e.km && prev.kmUse && !e.kmErr) ? e.km - prev.kmUse : (e.rec || null)
          let pct = null; if (s.modo === 'km' && intv > 0 && e.dKm) pct = e.dKm / intv * 100; else if (+sp.dias > 0) pct = e.dDias / (+sp.dias) * 100
          e.pct = pct; e.prem = (+sp.pre > 0) && pct != null && pct < (+sp.pre)
        }
        if (!e.km) { const o = kmDelDia(F, key, e.fecha); if (o) { e.kmEst = o; e.kmFlota = true } else if (prev && prev.kmUse && e.rec != null) e.kmEst = prev.kmUse + e.rec }
        e.kmUse = e.km || e.kmEst || null; prev = e; allEv.push(e)
      }
      const last = evs[evs.length - 1]
      const r: R = { id: key, key, codigo: v.codigo, placa: v.placa, tipo, estadoVeh: v.estado || 'Activo', n: evs.length, evs, last, intv, costo: evs.reduce((a, e) => a + e.costo, 0), prem: evs.filter(e => e.prem).length, kmErr: evs.filter(e => e.kmErr).length, fallas: evs.filter(e => e.falla).length, uds: evs.reduce((a, e) => a + e.qty, 0) }
      const ints = evs.filter(e => e.dDias != null).map(e => e.dDias), kints = evs.filter(e => e.dKm > 0).map(e => e.dKm)
      r.avgD = ints.length ? ints.reduce((a, b) => a + b, 0) / ints.length : null; r.avgK = kints.length ? kints.reduce((a, b) => a + b, 0) / kints.length : null
      r.prom = promDia(F, key); r.hasKm = recIdx(F).per.has(key)
      if (last) {
        r.fechaUlt = last.fecha; r.kmUlt = last.kmUse; r.detUlt = last.det; r.recorrido = r.hasKm ? kmDesde(F, key, last.fecha) : null
        // 123: km actual = odómetro real (flota, acta u OT) si hay lectura de los últimos 3 días posterior al cambio;
        // si no, se estima con km del cambio + recorrido (Hunter). Hunter sigue dando el promedio diario (fecha estimada).
        const ls = F.odo?.get(key), lect = ls?.length ? ls[ls.length - 1] : null
        const odoOk = !!lect && last.kmUse != null && lect.f >= last.fecha && diffDays(lect.f, td) <= 3 && lect.km >= last.kmUse
        if (s.modo === 'km' && intv > 0 && (r.hasKm || odoOk)) {
          if (odoOk) { r.recorrido = lect!.km - last.kmUse; r.kmActOdo = true; r.kmActFecha = lect!.f }
          r.kmProx = r.kmUlt != null ? r.kmUlt + intv : null; r.kmAct = r.kmUlt != null ? r.kmUlt + r.recorrido : null; r.faltan = intv - r.recorrido
          if (r.prom >= 1 && r.faltan / r.prom <= P.tope) { r.dias = Math.round(r.faltan / r.prom); r.fechaProy = addDays(td, r.dias) } else if (r.faltan >= 0) r.bajo = true
          r.metodo = 'Km'
        } else if (s.modo === 'falla') {
          r.metodo = 'Frecuencia'; if (r.avgD) { r.fechaProy = addDays(last.fecha, r.avgD); r.dias = diffDays(td, r.fechaProy) }
        } else {
          const d = s.modo === 'dias' ? intervalo(sp, tipo) || +sp.dias : +sp.dias
          if (d > 0) { r.fechaProy = addDays(last.fecha, d); r.dias = diffDays(td, r.fechaProy) } r.metodo = s.modo === 'dias' ? 'Tiempo' : 'Tiempo (sin km)'
        }
      }
      const ev2 = r.estadoVeh && r.estadoVeh !== 'Activo'
      r.estado = ev2 ? norm(r.estadoVeh) : !last ? 'SIN REGISTRO' : s.modo === 'falla' ? (r.n >= 2 ? 'REINCIDENTE' : '1 DAÑO') : (r.faltan != null && r.faltan < 0) || (r.faltan == null && r.dias != null && r.dias < 0) ? 'VENCIDO' : r.bajo ? 'BAJO USO' : (r.dias != null && r.dias <= P.prox) ? 'PRÓXIMO' : r.dias == null ? 'SIN DATO' : 'OK'
      rows.push(r)
    }
    mat[s.id] = rows
  }
  const sugL = [...sug.values()].map(g => {
    const evs = (mat[g.sis].find(r => r.key === g.key)?.evs || []).filter((e: R) => e.fecha < g.fecha); const lp = evs[evs.length - 1]
    const intv = intervalo(P.sis[g.sis], vehInfo(g.key, Fl).tipo)
    return { ...g, prevFecha: lp?.fecha, prevKm: lp?.kmUse, rec: lp ? kmEntre(F, g.key, lp.fecha, g.fecha) : null, dDias: lp ? diffDays(lp.fecha, g.fecha) : null, intv, pct: lp && intv ? ((kmEntre(F, g.key, lp.fecha, g.fecha) || 0) / intv * 100) : null }
  }).sort((a, b) => b.fecha.localeCompare(a.fecha))
  const D = { mat, allEv, sug: sugL, P, F: Fl }
  cachePrev.set(F, D); return D
}
export function compPeriodo(F: Foto, desde: string, hasta: string, sisSel?: string[]) { const D = prevData(F); return D.allEv.filter((e: R) => e.fecha >= desde && e.fecha <= hasta && (!sisSel || sisSel.includes(e.sis))) }
export const estPrevTono = (e: string) => (({ 'VENCIDO': 'mal', 'PRÓXIMO': 'alerta', 'OK': 'ok', 'BAJO USO': 'info', 'REINCIDENTE': 'mal', '1 DAÑO': 'alerta' } as Record<string, string>)[e] || 'neutro')
export const valTxt = (e: R) => e.prem ? 'PREMATURO' : e.kmErr ? 'KM MENOR AL ANTERIOR' : e.falla ? 'FALLA (NO DESGASTE)' : e.dDias == null ? 'PRIMER REGISTRO' : 'OK'

// ------------------------------------------------------------------ datos de los reportes
export function repInvData(F: Foto, p: { desde: string; hasta: string }) {
  const I = F.items, S = saldos(F, p.hasta), movs = F.movs.filter(m => m.fecha >= p.desde && m.fecha <= p.hasta)
  const real = movs.filter(m => !m.ajuste && !m.ajusteMes), ent = real.filter(m => m.ent > 0), sal = real.filter(m => m.sal > 0), aj = movs.filter(m => m.ajuste || m.ajusteMes)
  const vC = (m: R) => { const it = I.get(m.itemId); return it?.tipo === 'CONTABLE' ? (it.costo || 0) : 0 }
  const sinS3 = sal.filter(m => I.get(m.itemId)?.tipo === 'CONTABLE' && !m.s3)
  const k = { entL: ent.length, entU: ent.reduce((a, m) => a + m.ent, 0), entV: ent.reduce((a, m) => a + m.ent * vC(m), 0), salL: sal.length, salU: sal.reduce((a, m) => a + m.sal, 0), salV: sal.reduce((a, m) => a + m.sal * vC(m), 0),
    desp: new Set(sal.map(m => m.fecha + '|' + dkey(m))).size, mov: new Set(sal.filter(m => m.movil).map(m => norm(m.movil))).size, sinS3, sinS3V: sinS3.reduce((a, m) => a + m.sal * vC(m), 0),
    ajN: aj.length, ajV: aj.reduce((a, m) => a + ((m.ent || 0) - (m.sal || 0)) * vC(m), 0) }
  const items = [...I.values()]; let valor = 0; const neg: R[] = [], bajo: R[] = [], saldoV: R[] = []
  for (const it of items) { const s = (S.get(it.id) || sal0).saldo; if (it.tipo === 'CONTABLE') { saldoV.push({ it, s, v: s * (it.costo || 0) }); if (s > 0) valor += s * (it.costo || 0) } if (s < 0) neg.push({ it, s }); if (it.min != null && s < it.min) bajo.push({ it, s }) }
  const top = topInsumos(F, p.desde, p.hasta)
  const pm = new Map<string, R>(); for (const m of sal) { if (!m.movil) continue; const kk = norm(m.movil); let o = pm.get(kk); if (!o) { o = { m: kk, d: new Set(), l: 0, v: 0 }; pm.set(kk, o) } o.d.add(m.fecha + '|' + dkey(m)); o.l++; o.v += m.sal * vC(m) }
  const porMovil = [...pm.values()].map(o => ({ ...o, d: o.d.size })).sort((a, b) => b.v - a.v)
  const sm = sinMovimiento(F, 60)
  const meses: string[] = []; { let [y, m] = [2026, 8]; const [cy, cm] = p.hasta.split('-').map(Number); while (y < cy || (y === cy && m <= cm)) { meses.push(`${y}-${String(m).padStart(2, '0')}`); m++; if (m > 12) { m = 1; y++ } } }
  const cierres = meses.filter(m => m + '-01' <= p.hasta && monthEnd(m) >= p.desde).map(m => ({ m, st: cierreStats(F, m), c: F.cierres.get(m) }))
  const tomas = F.tomas.filter(t => t.fecha >= p.desde && t.fecha <= p.hasta).map(t => ({ t, s: tomaStats(F, t) }))
  return { k, valor, neg: neg.sort((a, b) => a.s - b.s), bajo, saldoV: saldoV.sort((a, b) => b.v - a.v), top, porMovil, sm, cierres, tomas, movs, aj, items }
}
export function repCompData(F: Foto, p: { desde: string; hasta: string; sis?: string[]; movil?: string }) {
  const D = prevData(F), sis = p.sis && p.sis.length ? p.sis : SIS.map(s => s.id)
  const evs = compPeriodo(F, p.desde, p.hasta, sis).filter((e: R) => !p.movil || e.key === p.movil).sort((a: R, b: R) => a.fecha.localeCompare(b.fecha) || a.key.localeCompare(b.key))
  const res = SIS.filter(s => sis.includes(s.id)).map(s => {
    const e = evs.filter((x: R) => x.sis === s.id), i = e.filter((x: R) => x.dDias != null).map((x: R) => x.dDias), k = e.filter((x: R) => x.dKm > 0).map((x: R) => x.dKm)
    return { s, n: e.length, mov: new Set(e.map((x: R) => x.key)).size, uds: e.reduce((a: number, x: R) => a + x.qty, 0), costo: e.reduce((a: number, x: R) => a + x.costo, 0), avgD: i.length ? i.reduce((a: number, b: number) => a + b, 0) / i.length : null, avgK: k.length ? k.reduce((a: number, b: number) => a + b, 0) / k.length : null, prem: e.filter((x: R) => x.prem).length, falla: e.filter((x: R) => x.falla).length }
  })
  const piv = new Map<string, R>()
  for (const e of evs) { let o = piv.get(e.key); if (!o) { const v = vehInfo(e.key, D.F); o = { key: e.key, codigo: v.codigo, placa: v.placa, c: {}, costo: 0, n: 0 }; piv.set(e.key, o) } o.c[e.sis] = (o.c[e.sis] || 0) + 1; o.costo += e.costo; o.n++ }
  const pivL = [...piv.values()].sort((a, b) => b.n - a.n)
  const estado: R[] = []
  for (const s of SIS.filter(x => sis.includes(x.id) && x.modo !== 'falla')) for (const r of D.mat[s.id]) { if (p.movil && r.key !== p.movil) continue; if (!r.n) continue; estado.push({ s, r }) }
  return { evs, res, pivL, estado, sisL: SIS.filter(s => sis.includes(s.id)) }
}

// ------------------------------------------------------------------ lectores de archivos (Hunter y kardex del sistema)
export function pNumX(v: unknown): number | null {
  if (v === null || v === undefined) return null
  if (typeof v === 'number') return v
  let s = String(v).trim(); if (s === '') return null; s = s.replace(/\s|\$/g, '')
  if (s.includes(',') && s.includes('.')) { s = s.lastIndexOf(',') > s.lastIndexOf('.') ? s.replace(/\./g, '').replace(',', '.') : s.replace(/,/g, '') } else if (s.includes(',')) s = s.replace(',', '.')
  const n = Number(s); return isNaN(n) ? null : n
}
function pDateX(v: unknown) {
  const s = String(v || '').trim(); if (!s) return ''
  let m = s.match(/^(\d{4})-(\d{1,2})-(\d{1,2})/); if (m) return `${m[1]}-${m[2].padStart(2, '0')}-${m[3].padStart(2, '0')}`
  m = s.match(/^(\d{1,2})[/\-.](\d{1,2})[/\-.](\d{2,4})$/); if (m) return `${m[3].length === 2 ? '20' + m[3] : m[3]}-${m[2].padStart(2, '0')}-${m[1].padStart(2, '0')}`
  if (/^\d{5}$/.test(s)) return new Date(Date.UTC(1899, 11, 30) + Number(s) * 864e5).toISOString().slice(0, 10)
  return ''
}
/** Reporte de odómetro de Hunter (filas con Año, Mes, Dia o Fecha y una columna por móvil). */
export function parseHunter(F: Foto, aoa0: unknown[][]) {
  const aoa = (aoa0 || []).map(r => (r || []).map(c => c instanceof Date ? c : String(c ?? '').trim()))
  let hi = -1, iy = -1, im = -1, id = -1, ifc = -1
  for (let r = 0; r < Math.min(aoa.length, 30); r++) {
    const H = aoa[r].map(x => norm(x instanceof Date ? '' : x))
    const y = H.findIndex(h => /^A(Ñ|N)O$/.test(h)), m = H.findIndex(h => h === 'MES'), d = H.findIndex(h => /^D(I|Í)A$/.test(h)), f = H.findIndex(h => h === 'FECHA')
    if ((y >= 0 && m >= 0 && d >= 0) || f >= 0) { hi = r; iy = y; im = m; id = d; ifc = (y >= 0 && m >= 0 && d >= 0) ? -1 : f; break }
  }
  if (hi < 0) return { err: 'No encuentro la fila de encabezados con Año, Mes y Dia (o Fecha). Revise que sea el reporte de odómetro de Hunter.' } as const
  const H = aoa[hi].map(x => String(x)); const fixed = [iy, im, id, ifc].filter(i => i >= 0)
  const byPlaca = new Map([...F.flota.values()].filter(v => v.placa).map(v => [v.placa, v.id]))
  const byNombre = new Map([...F.flota.values()].filter(v => v.nombre).map(v => [norm(v.nombre), v.id]))
  const cols = new Map<string, R>(), nuevos: R[] = []
  H.forEach((h, i) => {
    if (fixed.includes(i) || !h || /CHASIS|^S\/?P$|CONSUMO|^A(Ñ|N)O$|^MES$|^D(I|Í)A$|^FECHA$/i.test(h.trim())) return
    const sp = vsplit(h); const key = byNombre.get(norm(h)) || (sp.placa && byPlaca.get(sp.placa)) || vk(h); if (!key) return
    const prev = cols.get(key); if (prev && prev.placa && !sp.placa) return
    cols.set(key, { i, placa: sp.placa, h }); if (!F.flota.has(key) && sp.placa && !nuevos.find(n => n.key === key)) nuevos.push({ key, h, sp })
  })
  const days: { f: string; km: Record<string, number> }[] = []
  for (const c of aoa.slice(hi + 1)) {
    let f: string | null = null
    if (ifc >= 0) { const v = c[ifc]; f = v instanceof Date ? v.toISOString().slice(0, 10) : pDateX(v) }
    else { const y = +c[iy], m = +c[im], d = +c[id]; if (y > 2000 && m >= 1 && m <= 12 && d >= 1 && d <= 31) f = y + '-' + String(m).padStart(2, '0') + '-' + String(d).padStart(2, '0') }
    if (!f) continue
    const km: Record<string, number> = {}; for (const [key, o] of cols) { const v = pNumX(c[o.i]); if (v && v > 0) km[key] = v } days.push({ f, km })
  }
  days.sort((a, b) => a.f.localeCompare(b.f))
  return { days, cols, nuevos }
}
/** Reporte de kardex del sistema contable (columnas no_parte, costopmd, saldo…). */
export function parseKardexSistema(aoa: unknown[][]) {
  let hi = -1
  for (let r = 0; r < Math.min(aoa.length, 20); r++) { const H = (aoa[r] || []).map(x => String(x).trim().toLowerCase()); if (H.includes('no_parte') && (H.includes('costopmd') || H.includes('costou'))) { hi = r; break } }
  if (hi < 0) return { err: 'No encuentro las columnas del kardex del sistema (no_parte, costopmd, saldo…). Use el reporte de kardex tal como sale del sistema.' } as const
  const H = (aoa[hi] as unknown[]).map(x => String(x).trim().toLowerCase()), c = (k: string) => H.indexOf(k)
  const iT = c('tipo'), iN = c('numero'), iF = c('fecha_tra'), iC = c('no_parte'), iD = c('nopartedes'), iS = c('servicio'), iP = c('costopmd'), iU = c('costou'), iSA = c('saldoant'), iSF = c('saldo'), iCA = c('costosant'), iL = c('linea')
  const num2 = (v: unknown) => { const n = typeof v === 'number' ? v : pNumX(v); return n == null || isNaN(n) ? 0 : n }
  const fnum = (v: unknown) => v instanceof Date ? v.getTime() / 864e5 + 25569 : num2(v)
  const per = new Map<string, R[]>(); let maxF = 0
  for (const r of aoa.slice(hi + 1) as R[]) { if (!r) continue; let cod = r[iC]; if (cod === '' || cod == null) continue; cod = String(cod).trim(); if (!cod) continue; const f = fnum(r[iF]); if (String(r[iT]).trim() !== '.' && f > maxF) maxF = f; let a = per.get(cod); if (!a) { a = []; per.set(cod, a) } a.push(r) }
  const out = new Map<string, { saldo: number; costo: number; nombre: string }>()
  for (const [cod, rows] of per) {
    rows.sort((a, b) => fnum(a[iF]) - fnum(b[iF]) || String(a[iN]).localeCompare(String(b[iN])) || num2(a[iL]) - num2(b[iL]))
    const last = rows[rows.length - 1], t = String(last[iT]).trim(); let saldo: number, costo: number
    if (t === '.' || t === '') { saldo = num2(last[iSA]); costo = saldo ? num2(last[iCA]) / saldo : 0 } else { saldo = num2(last[iSF]); costo = num2(last[iP]) || num2(last[iU]) }
    if (!costo) for (let i = rows.length - 1; i >= 0; i--) { const x = num2(rows[i][iP]) || num2(rows[i][iU]); if (x) { costo = x; break } }
    out.set(cod, { saldo: r2(saldo), costo: Math.round(costo * 1e6) / 1e6, nombre: String(last[iD] || last[iS] || '').trim() })
  }
  const corte = maxF ? new Date((maxF - 25569) * 864e5).toISOString().slice(0, 10) : null
  return { codes: out, corte }
}
