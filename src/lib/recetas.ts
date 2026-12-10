// Recetas de mantenimiento preventivo: planes por kilometraje con sus tareas (Excel "Plan Preventivo de plataformas").
import * as XLSX from 'xlsx'
import { supabase, ok } from './supabase'

export interface Plan { id: string; nombre: string; descripcion: string | null; intervalo_km: number; ciclo_km: number; activo: boolean }
export interface TareaPlan { id: string; plan_id: string; orden: number; categoria: string; descripcion: string; intervencion_id: string | null; acciones: Record<string, string>; activo: boolean }

export const ACCIONES: Record<string, { n: string; clase: string }> = {
  C: { n: 'Cambio', clase: 'bg-red-600 text-white' },
  RCS: { n: 'Cambiar si la inspección lo indica', clase: 'bg-amber-400 text-slate-900' },
  A: { n: 'Ajuste', clase: 'bg-sky-600 text-white' },
  I: { n: 'Inspección', clase: 'bg-emerald-600 text-white' }
}

/** Intervalos del plan: 6000, 12000, … hasta el ciclo. */
export const intervalos = (p: Plan) => Array.from({ length: Math.floor(Number(p.ciclo_km) / Number(p.intervalo_km)) }, (_, i) => (i + 1) * Number(p.intervalo_km))
export const claveK = (km: number) => `${Math.round(km / 1000)}K`

/** Intervalo sugerido según la lectura de la unidad (el más cercano dentro del ciclo). */
export function intervaloSugerido(p: Plan, lectura: number | null | undefined): number {
  const paso = Number(p.intervalo_km), ciclo = Number(p.ciclo_km)
  if (!lectura || lectura <= 0) return paso
  const n = Math.round((lectura % ciclo) / paso)
  return n <= 0 ? ciclo : Math.min(n * paso, ciclo)
}

export async function cargarPlanes(): Promise<{ planes: Plan[]; tareas: TareaPlan[] }> {
  const [p, t] = await Promise.all([
    supabase.from('planes_mantenimiento').select('*').eq('activo', true).order('nombre').then(r => ok(r) as Plan[]),
    supabase.from('planes_mantenimiento_tareas').select('*').eq('activo', true).order('orden').then(r => ok(r) as TareaPlan[])
  ])
  return { planes: p, tareas: t }
}

/** Lee un Excel con el mismo formato del plan: fila con "Categoría" y "Descripción" y columnas 6K, 12K, … */
export async function leerExcelPlan(f: File) {
  const libro = XLSX.read(await f.arrayBuffer())
  const ws = libro.Sheets[libro.SheetNames[0]]
  const filas = XLSX.utils.sheet_to_json<unknown[]>(ws, { header: 1, defval: '' })
  const sinTilde = (s: unknown) => String(s ?? '').normalize('NFD').replace(/[̀-ͯ]/g, '').trim().toLowerCase()
  const iCab = filas.findIndex(f => f.some(c => sinTilde(c) === 'descripcion'))
  if (iCab < 0) throw new Error('No encontré la fila de títulos (debe tener “Categoría” y “Descripción”).')
  const cab = filas[iCab].map(sinTilde)
  const iCat = cab.indexOf('categoria'), iDes = cab.indexOf('descripcion')
  const cols = cab.map((c, i) => ({ i, km: /^(\d+(?:[.,]\d+)?)\s*k$/.test(c) ? Math.round(parseFloat(c.replace(',', '.')) * 1000) : 0 })).filter(c => c.km > 0)
  if (!cols.length) throw new Error('No encontré las columnas de kilometraje (6K, 12K, …).')
  const kms = cols.map(c => c.km).sort((a, b) => a - b)
  const intervalo = kms[0], ciclo = kms[kms.length - 1]
  const tareas: { categoria: string; descripcion: string; acciones: Record<string, string> }[] = []
  let cat = ''
  for (const f of filas.slice(iCab + 1)) {
    const d = String(f[iDes] ?? '').trim()
    if (iCat >= 0 && String(f[iCat] ?? '').trim()) cat = String(f[iCat]).trim()
    if (!d) continue
    const acciones: Record<string, string> = {}
    for (const c of cols) { const v = String(f[c.i] ?? '').trim().toUpperCase(); if (ACCIONES[v]) acciones[String(c.km)] = v }
    tareas.push({ categoria: cat || 'GENERAL', descripcion: d, acciones })
  }
  if (!tareas.length) throw new Error('El Excel no tiene tareas.')
  return { intervalo, ciclo, tareas }
}
