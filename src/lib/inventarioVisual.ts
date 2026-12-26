// 112: vista visual del inventario. Los fluidos se ven como tanques; filtros, baterías y motores de arranque como dibujos.
// El sistema clasifica por el nombre del artículo; bodega corrige lo que haga falta (tabla inventario_visual).
import { ok, supabase } from './supabase'
import { norm, type SaldoArticulo } from './inventario'

export type Categoria = 'fluido' | 'filtro' | 'bateria' | 'arranque'
export interface Clasificacion { categoria: Categoria | 'ninguno'; subtipo: string | null; capacidad: number | null; unidad: string | null; manual: boolean }
export interface FilaVisual { articulo_id: string; categoria: Categoria | 'ninguno'; subtipo: string | null; capacidad: number | null; unidad: string | null }

export const CATEGORIAS: { k: Categoria; n: string; icono: string }[] = [
  { k: 'fluido', n: 'Fluidos', icono: 'fa-oil-can' },
  { k: 'filtro', n: 'Filtros', icono: 'fa-filter' },
  { k: 'bateria', n: 'Baterías', icono: 'fa-car-battery' },
  { k: 'arranque', n: 'Motores de arranque', icono: 'fa-gears' }
]

/** Tipos dentro de cada categoría, con su color en el dibujo. */
export const SUBTIPOS: Record<Categoria, { k: string; n: string; color: string }[]> = {
  fluido: [
    { k: 'motor', n: 'Aceite de motor', color: '#d4a017' },
    { k: 'transmision', n: 'Aceite de caja / transmisión', color: '#a0522d' },
    { k: 'diferencial', n: 'Aceite de diferencial / corona', color: '#7b3f00' },
    { k: 'hidraulico', n: 'Aceite hidráulico', color: '#c0392b' },
    { k: 'atf', n: 'ATF / dirección', color: '#e74c3c' },
    { k: 'refrigerante', n: 'Refrigerante', color: '#27ae60' },
    { k: 'frenos', n: 'Líquido de frenos', color: '#e6c229' },
    { k: 'otro', n: 'Otro fluido', color: '#2980b9' }
  ],
  filtro: [
    { k: 'aceite', n: 'Filtro de aceite', color: '#e67e22' },
    { k: 'combustible', n: 'Filtro de combustible', color: '#2c3e50' },
    { k: 'separador', n: 'Separador / trampa de agua', color: '#2980b9' },
    { k: 'aire', n: 'Filtro de aire', color: '#7f8c8d' },
    { k: 'hidraulico', n: 'Filtro hidráulico', color: '#c0392b' },
    { k: 'transmision', n: 'Filtro de transmisión', color: '#a0522d' },
    { k: 'refrigerante', n: 'Filtro de refrigerante', color: '#27ae60' },
    { k: 'secador', n: 'Secador de aire / frenos', color: '#8e44ad' },
    { k: 'cabina', n: 'Filtro de cabina / A/C', color: '#16a085' },
    { k: 'otro', n: 'Otro filtro', color: '#34495e' }
  ],
  bateria: [{ k: 'bateria', n: 'Batería', color: '#1f2937' }],
  arranque: [{ k: 'arranque', n: 'Motor de arranque', color: '#475569' }]
}
export const colorDe = (c: Categoria, s: string | null) => (SUBTIPOS[c].find(x => x.k === s) || SUBTIPOS[c][SUBTIPOS[c].length - 1]).color
export const nombreSubtipo = (c: Categoria, s: string | null) => (SUBTIPOS[c].find(x => x.k === s) || SUBTIPOS[c][SUBTIPOS[c].length - 1]).n

const VISCOSIDAD = /\b\d{1,2}W-?\d{2,3}\b|\bSAE\b|\bATF\b|\bDEXRON\b|\bISO\s?(VG)?\s?\d{2,3}\b|\bAW\s?\d{2}\b/

/** Clasificación automática por el nombre. Se mira el comienzo del nombre para no confundir
 *  «FILTRO DE ACEITE» o «RETEN DE ACEITE» con un aceite. */
export function clasificarPorNombre(nombre: string): { categoria: Categoria; subtipo: string } | null {
  const n = norm(String(nombre ?? '').normalize('NFD').replace(/[\u0300-\u036f]/g, ''))
  if (/^(FILTRO|ELEMENTO FILTRANTE|CARTUCHO (DE )?FILTRO)/.test(n)) {
    const s = /SEPARADOR|TRAMPA|AGUA|RACOR/.test(n) ? 'separador' : /COMBUSTIBLE|DIESEL|GASOLINA|PETROLEO/.test(n) ? 'combustible'
      : /SECADOR/.test(n) ? 'secador' : /CABINA|A\/?C\b|POLEN|AIRE ACONDICIONADO/.test(n) ? 'cabina' : /AIRE/.test(n) ? 'aire'
      : /HIDRAULIC/.test(n) ? 'hidraulico' : /TRANSMISION|CAJA/.test(n) ? 'transmision' : /REFRIGERANTE|AGUA/.test(n) ? 'refrigerante'
      : /ACEITE|LUBRICANTE/.test(n) ? 'aceite' : 'otro'
    return { categoria: 'filtro', subtipo: s }
  }
  if (/^BATERIA/.test(n)) return { categoria: 'bateria', subtipo: 'bateria' }
  if (/^(MOTOR (DE )?ARRANQUE|ARRANCADOR|MOTOR DE PARTIDA)/.test(n)) return { categoria: 'arranque', subtipo: 'arranque' }
  const esFluido = /^(ACEITE|LUBRICANTE|REFRIGERANTE|ANTICONGELANTE|LIQUIDO (DE )?(FRENO|REFRIGERANTE|DIRECCION|EMBRAGUE)|VALVULINA|COOLANT|ATF)/.test(n)
    || (/ACEITE/.test(n) && VISCOSIDAD.test(n) && !/FILTRO|RETEN|SELLO|BOMBA|TAPA|SENSOR|VARILLA|CARTER|ENFRIADOR|MANGUERA|EMPAQUE/.test(n))
  if (esFluido) {
    const s = /REFRIGERANTE|ANTICONGELANTE|COOLANT/.test(n) ? 'refrigerante' : /FRENO|EMBRAGUE/.test(n) ? 'frenos'
      : /ATF|DEXRON|DIRECCION/.test(n) ? 'atf' : /HIDRAULIC|ISO\s?(VG)?\s?\d|AW\s?\d/.test(n) ? 'hidraulico'
      : /DIFERENCIAL|CORONA|85W-?140|80W-?140|GL-?5/.test(n) ? 'diferencial' : /TRANSMISION|CAJA|VALVULINA|80W-?90|75W-?90|GL-?4/.test(n) ? 'transmision'
      : /MOTOR|\b\d{1,2}W-?\d{2}\b/.test(n) ? 'motor' : 'otro'
    return { categoria: 'fluido', subtipo: s }
  }
  return null
}

export async function leerVisual(): Promise<Map<string, FilaVisual>> {
  const filas = ok(await supabase.from('inventario_visual').select('articulo_id,categoria,subtipo,capacidad,unidad')) as FilaVisual[]
  return new Map(filas.map(f => [f.articulo_id, { ...f, capacidad: f.capacidad == null ? null : Number(f.capacidad) }]))
}
export async function guardarVisual(f: FilaVisual) {
  ok(await supabase.from('inventario_visual').upsert(f, { onConflict: 'articulo_id' }))
}

/** La clasificación que vale para un artículo: la corregida por bodega o la automática. */
export function clasificacion(a: Pick<SaldoArticulo, 'id' | 'nombre'>, guardadas: Map<string, FilaVisual>): Clasificacion | null {
  const g = guardadas.get(a.id)
  if (g) return { categoria: g.categoria, subtipo: g.subtipo, capacidad: g.capacidad, unidad: g.unidad, manual: true }
  const auto = clasificarPorNombre(a.nombre)
  return auto ? { ...auto, capacidad: null, unidad: null, manual: false } : null
}

/** Saldos frescos solo de los artículos que se ven (para que los tanques se muevan sin bajar todo el kardex). */
export async function saldosDe(ids: string[]): Promise<Map<string, number>> {
  const out = new Map<string, number>()
  for (let i = 0; i < ids.length; i += 150) {
    const r = ok(await supabase.from('v_saldos_articulo').select('id,saldo').in('id', ids.slice(i, i + 150))) as { id: string; saldo: number }[]
    for (const x of r) out.set(x.id, Number(x.saldo))
  }
  return out
}
