/* eslint-disable @typescript-eslint/no-explicit-any */
// Actas de entrega y recepción de unidades: lecturas y comparación con la última entrega.
import { supabase, ok } from './supabase'
import type { Dano, FilaChecklist } from './tipos'
import type { FilaLlanta } from './llantas'

export interface Referencia { acta: any | null; checklist: FilaChecklist[]; danos: Dano[]; llantas: Record<string, FilaLlanta> }
export const aMapa = (filas: any[]): Record<string, FilaLlanta> => Object.fromEntries(filas.map(l => [l.posicion, { posicion: l.posicion, estado: l.estado, labrado_mm: l.labrado_mm, marca: l.marca, serie: l.serie, observacion: l.observacion }]))

/** Última acta de entrega firmada de la unidad: base de la comparación al recibir. */
export async function ultimaEntrega(vehiculoId: string): Promise<Referencia> {
  const acta = (await supabase.from('v_actas').select('*').eq('tipo', 'entrega').eq('vehiculo_id', vehiculoId).eq('anulado', false).order('fecha_hora', { ascending: false }).limit(1)).data?.[0] || null
  if (!acta) return { acta: null, checklist: [], danos: [], llantas: {} }
  const [chk, danos, llantas] = await Promise.all([
    supabase.from('checklist_entrega').select('item_checklist_id, resultado, observacion').eq('acta_entrega_id', acta.id).then(r => ok(r) as FilaChecklist[]),
    supabase.from('danos_vehiculo').select('*').eq('acta_entrega_id', acta.id).eq('anulado', false).then(r => ok(r) as Dano[]),
    supabase.from('llantas_registro').select('*').eq('acta_entrega_id', acta.id).eq('anulado', false).then(r => ok(r) as any[])
  ])
  return { acta, checklist: chk, danos, llantas: aMapa(llantas) }
}
/** Último estado conocido de cada llanta de la unidad (actas y OT). */
export async function llantasActuales(vehiculoId: string) {
  return aMapa(ok(await supabase.from('v_llantas_actual').select('*').eq('vehiculo_id', vehiculoId)) as any[])
}
/** Daños vigentes de la unidad (registrados en actas u OT, sin reparar). */
export async function danosVigentes(vehiculoId: string): Promise<Dano[]> {
  return ok(await supabase.from('danos_vehiculo').select('*').eq('vehiculo_id', vehiculoId).eq('anulado', false).neq('situacion', 'reparado').order('creado_en')) as Dano[]
}
export async function leerActa(tipo: 'entrega' | 'recepcion', id: string) {
  const tabla = tipo === 'entrega' ? 'actas_entrega' : 'actas_recepcion', fk = tipo === 'entrega' ? 'acta_entrega_id' : 'acta_recepcion_id'
  const [base, raw, chk, danos, llantas, novedades] = await Promise.all([
    supabase.from('v_actas').select('*').eq('tipo', tipo).eq('id', id).single().then(r => ok(r) as any),
    supabase.from(tabla).select('firma_conductor_png, firma_responsable_png, proximo_aceite_motor, proximo_aceite_caja').eq('id', id).single().then(r => ok(r) as any),
    supabase.from(tipo === 'entrega' ? 'checklist_entrega' : 'checklist_recepcion').select('item_checklist_id, resultado, observacion').eq(fk, id).then(r => ok(r) as FilaChecklist[]),
    supabase.from('danos_vehiculo').select('*').eq(fk, id).then(r => ok(r) as Dano[]),
    supabase.from('llantas_registro').select('*').eq(fk, id).then(r => ok(r) as any[]),
    tipo === 'recepcion' ? supabase.from('v_actas_novedades').select('*').eq('acta_recepcion_id', id).then(r => (r.data || []) as any[]) : Promise.resolve([] as any[])
  ])
  return { a: { ...base, ...raw }, checklist: chk, danos, llantas: aMapa(llantas), novedades }
}
export const NOMBRE_DESCUENTO: Record<string, [string, 'alerta' | 'ok' | 'neutro' | 'info']> = {
  pendiente: ['Pendiente', 'alerta'], aplicado: ['Descontado', 'ok'], justificado: ['Justificado', 'neutro'], no_aplica: ['—', 'neutro']
}
export const NOMBRE_NOVEDAD: Record<string, string> = { accesorio: 'Accesorio', dano: 'Daño nuevo', llanta: 'Llanta' }
