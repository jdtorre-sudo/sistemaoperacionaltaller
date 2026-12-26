// 117: control de baterías por número de serie (bodega → carro → casco → reclamo / recarga / chatarra / salida).
import { supabase, ok } from './supabase'

export type EstadoBateria = 'bodega' | 'instalada' | 'casco' | 'reclamo' | 'recargar' | 'chatarra' | 'salida'
export const ESTADOS_BATERIA: { k: EstadoBateria; n: string; tono: 'ok' | 'info' | 'alerta' | 'mal' | 'neutro' }[] = [
  { k: 'bodega', n: 'En bodega (nueva)', tono: 'ok' },
  { k: 'instalada', n: 'Instalada', tono: 'info' },
  { k: 'casco', n: 'Casco por decidir', tono: 'alerta' },
  { k: 'reclamo', n: 'Para reclamo de garantía', tono: 'alerta' },
  { k: 'recargar', n: 'Para recargar', tono: 'alerta' },
  { k: 'chatarra', n: 'Chatarra', tono: 'neutro' },
  { k: 'salida', n: 'Salió (vendida / al proveedor)', tono: 'neutro' }
]
export const nombreEstadoBateria = (k: string) => ESTADOS_BATERIA.find(e => e.k === k)?.n || k
/** Estados que puede tener el casco al recibirlo */
export const ESTADOS_CASCO: EstadoBateria[] = ['casco', 'reclamo', 'recargar', 'chatarra']

export interface Bateria {
  id: string; serie: string; estado: EstadoBateria; origen: 'compra' | 'existente'; fecha_ingreso: string; instalada_en: string | null; observacion: string | null; creado_en: string
  articulo_id: string | null; articulo_codigo: string | null; articulo_nombre: string | null
  vehiculo_id: string | null; vehiculo_codigo: string | null; vehiculo_placa: string | null
  instalaciones: number; ultima_ot_id: string | null; ultima_ot: string | null; falta_foto: boolean
  /** 118: tiene una foto sin revisar / una foto que no coincide con la serie */
  por_revisar: boolean; no_coincide: boolean
  /** 119: posición en el carro (1 o 2), cuándo se retiró y días en uso */
  posicion: number | null; retirada_en: string | null; dias_uso: number | null
}
/** 119: cuántas baterías lleva cada carro y cuántas tiene registradas */
export interface CarroBaterias { vehiculo_id: string; codigo: string; placa: string | null; estado: string | null; lleva: number; registradas: number; series: { serie: string; posicion: number | null }[] }
export const controlBateriasVehiculos = async () => ok(await supabase.rpc('control_baterias_vehiculos')) as CarroBaterias[]
export interface MovBateria {
  id: string; bateria_id: string; serie: string; tipo: string; estado_antes: string | null; estado_despues: string | null
  foto_instalada: string | null; foto_casco: string | null; observacion: string | null; creado_en: string; anulado: boolean; anulado_motivo: string | null
  vehiculo_id: string | null; vehiculo_codigo: string | null; orden_trabajo_id: string | null; ot_numero: string | null; ot_repuesto_id: string | null
  casco_id: string | null; casco_serie: string | null; usuario: string | null
  /** 118: revisión de las fotos contra la serie escrita */
  rev_instalada: 'coincide' | 'no_coincide' | null; rev_instalada_por: string | null; rev_instalada_en: string | null
  rev_casco: 'coincide' | 'no_coincide' | null; rev_casco_por: string | null; rev_casco_en: string | null; rev_obs: string | null
  instalada_es_mia: boolean; casco_es_mia: boolean
}
/** 118: quién revisa que la serie de la foto coincida */
export const ROLES_REVISAN_BATERIAS = ['maestro', 'supervisor', 'gerente']

export const limpiarSerie = (s: string) => s.toUpperCase().replace(/[^A-Z0-9]/g, '')
/** Mismo criterio que la base (es_bateria): clasificada como batería o nombre que empieza con BATERÍA */
export const pareceBateria = (nombre: string) => /^BATER[IÍ]A/i.test(nombre.trim())

export async function leerBaterias(): Promise<Bateria[]> {
  const out: Bateria[] = []
  for (let i = 0; ; i += 1000) {
    const r = ok(await supabase.from('v_baterias').select('*').order('serie').range(i, i + 999)) as Bateria[]
    out.push(...r); if (r.length < 1000) break
  }
  return out
}
export const leerMovsBateria = async (id: string) => ok(await supabase.from('v_baterias_movimientos').select('*').eq('bateria_id', id).order('creado_en', { ascending: false })) as MovBateria[]
export const leerInstalacionesOT = async (ot: string) => ok(await supabase.from('v_baterias_movimientos').select('*').eq('orden_trabajo_id', ot).eq('tipo', 'instalacion').eq('anulado', false)) as MovBateria[]
export const enBodega = async (articulo: string) => ok(await supabase.from('v_baterias').select('id, serie').eq('articulo_id', articulo).eq('estado', 'bodega').order('serie')) as { id: string; serie: string }[]
export const esBateria = async (articulo: string) => Boolean(ok(await supabase.rpc('es_bateria', { p_articulo: articulo })))
export const controlBaterias = async () => ok(await supabase.rpc('control_baterias')) as { articulo_id: string; codigo: string; nombre: string; saldo: number; con_serie: number }[]
