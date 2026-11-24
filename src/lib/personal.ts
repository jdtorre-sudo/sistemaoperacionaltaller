// Gestión de personal: estados, tipos, períodos y lecturas.
import { supabase, ok, mensajeError } from './supabase'
import { hoyISO } from './formato'

export const ESTADOS_ASIST: { k: string; n: string; tono: 'ok' | 'mal' | 'alerta' | 'info' | 'neutro' | 'marino'; corto: string }[] = [
  { k: 'presente', n: 'Presente', tono: 'ok', corto: 'P' }, { k: 'atraso', n: 'Atraso', tono: 'alerta', corto: 'A' },
  { k: 'falta', n: 'Falta', tono: 'mal', corto: 'F' }, { k: 'permiso', n: 'Permiso', tono: 'info', corto: 'Pe' },
  { k: 'dia_libre', n: 'Día libre', tono: 'marino', corto: 'L' }, { k: 'vacaciones', n: 'Vacaciones', tono: 'marino', corto: 'V' },
  { k: 'licencia_medica', n: 'Licencia médica', tono: 'info', corto: 'LM' }, { k: 'no_programado', n: 'No le toca', tono: 'neutro', corto: '—' }
]
export const nombreAsist = (k: string) => ESTADOS_ASIST.find(e => e.k === k)?.n || k
export const TIPOS_AUSENCIA = [{ k: 'vacaciones', n: 'Vacaciones' }, { k: 'dia_libre', n: 'Día libre' }, { k: 'permiso', n: 'Permiso' }, { k: 'licencia_medica', n: 'Licencia médica' }]
export const nombreAusencia = (k: string) => TIPOS_AUSENCIA.find(e => e.k === k)?.n || nombreAsist(k)
export const ESTADOS_AUSENCIA: Record<string, ['ok' | 'mal' | 'alerta', string]> = { aprobado: ['ok', 'Aprobado'], rechazado: ['mal', 'Rechazado'], solicitado: ['alerta', 'Pendiente'] }

/** Día de la semana ISO (1 = lunes … 7 = domingo) de 'aaaa-mm-dd'. */
export const diaSemana = (f: string) => { const d = new Date(f + 'T12:00:00').getDay(); return d === 0 ? 7 : d }
export const sumar = (f: string, n: number) => { const d = new Date(f + 'T12:00:00'); d.setDate(d.getDate() + n); return d.toISOString().slice(0, 10) }
export const inicioSemana = (f: string) => sumar(f, 1 - diaSemana(f))
/** Período de producción del 24 al 23 del mes siguiente (corte de Parámetros). */
export function periodoProduccion(f = hoyISO(), corte = 24): [string, string] {
  const [y, m, d] = f.split('-').map(Number)
  const ini = d >= corte ? new Date(y, m - 1, corte) : new Date(y, m - 2, corte)
  const fin = new Date(ini.getFullYear(), ini.getMonth() + 1, corte - 1)
  const iso = (x: Date) => `${x.getFullYear()}-${String(x.getMonth() + 1).padStart(2, '0')}-${String(x.getDate()).padStart(2, '0')}`
  return [iso(ini), iso(fin)]
}

export const rpc = async (fn: string, args: Record<string, unknown>) => { const r = await supabase.rpc(fn, args); if (r.error) throw new Error(mensajeError(r.error)); return r.data }

export interface Ausencia { id: string; tecnico_id: string; tipo: string; desde: string; hasta: string; dias: number; motivo: string | null; estado: string; origen: string; resuelto_en: string | null; comentario_resolucion: string | null; anulado: boolean; creado_en: string; tecnicos?: { codigo: string; nombres: string } }
export async function leerAusencias(filtro?: { tecnico?: string; estado?: string }): Promise<Ausencia[]> {
  let q = supabase.from('ausencias').select('*, tecnicos(codigo, nombres)').eq('anulado', false).order('desde', { ascending: false }).limit(500)
  if (filtro?.tecnico) q = q.eq('tecnico_id', filtro.tecnico)
  if (filtro?.estado) q = q.eq('estado', filtro.estado)
  return ok(await q) as Ausencia[]
}
export interface Saldo { tecnico_id: string; codigo: string; nombres: string; especialidad: string; fecha_ingreso: string | null; saldo_vacaciones_inicial: number | null; saldo_vacaciones_fecha: string | null
  vacaciones_ganadas: number; vacaciones_tomadas: number; vacaciones_pendientes: number; libres_ganados: number; libres_tomados: number }
export async function leerSaldos(): Promise<Saldo[]> { return ok(await supabase.from('v_saldos_personal').select('*').order('codigo')) as Saldo[] }
export interface DiaCal { feriados: { fecha: string; nombre: string }[]; max_ausentes: number; ausencias: { fecha: string; tecnico_id: string; codigo: string; nombres: string; especialidad: string; tipo: string; estado: string }[] }
export async function leerCalendario(desde: string, hasta: string): Promise<DiaCal> { return await rpc('calendario_personal', { p_desde: desde, p_hasta: hasta }) as DiaCal }
