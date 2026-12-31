/* eslint-disable @typescript-eslint/no-explicit-any */
// Módulo de compras: estados, tipos y lecturas.
import { useEffect, useState } from 'react'
import { supabase, ok } from './supabase'
import { rpc } from './personal'

export type Tono = 'ok' | 'mal' | 'alerta' | 'info' | 'neutro' | 'marino'
export const ESTADOS_COMPRA: { k: string; n: string; tono: Tono }[] = [
  { k: 'solicitado', n: 'Solicitado', tono: 'neutro' }, { k: 'cotizando', n: 'Cotizando', tono: 'info' },
  { k: 'por_aprobar', n: 'Por aprobar', tono: 'alerta' }, { k: 'aprobado', n: 'Aprobado', tono: 'marino' },
  { k: 'ordenado', n: 'OC emitida', tono: 'marino' }, { k: 'recibido_parcial', n: 'Recibido parcial', tono: 'alerta' },
  { k: 'recibido', n: 'Recibido', tono: 'ok' }, { k: 'facturado', n: 'Facturado', tono: 'ok' }
]
export const estadoCompra = (k: string) => ESTADOS_COMPRA.find(e => e.k === k) || { k, n: k, tono: 'neutro' as Tono }
export const TIPOS_COMPRA = [
  { k: 'repuesto', n: 'Repuesto' }, { k: 'insumo', n: 'Insumo' }, { k: 'herramienta', n: 'Herramienta' },
  { k: 'epp', n: 'EPP (protección personal)' }, { k: 'servicio', n: 'Servicio' }, { k: 'reparacion', n: 'Servicio de reparación (repuesto para stock)' }, { k: 'otro', n: 'Otro' }
]
/** Medida de lo que se pide en una línea (050): unidades, litros o galones. */
export const MEDIDAS_COMPRA = [{ k: 'UND', n: 'Unidades' }, { k: 'LT', n: 'Litros' }, { k: 'GL', n: 'Galones' }]
/** 133: unidades de medida activas de Maestros → Unidades de medida (si no se pueden leer, las tres de siempre). */
let unidadesMemoria: { k: string; n: string }[] | null = null
export function useUnidadesMedida() {
  const [u, setU] = useState<{ k: string; n: string }[]>(unidadesMemoria || MEDIDAS_COMPRA)
  useEffect(() => {
    if (unidadesMemoria) return
    supabase.from('unidades_medida').select('codigo, nombre').eq('activo', true).order('orden').order('codigo').then(r => {
      const l = (r.data || []).map(x => ({ k: String(x.codigo).toUpperCase(), n: x.nombre }))
      if (l.length) { unidadesMemoria = l; setU(l) }
    })
  }, [])
  return u
}
/** Lleva una medida escrita a mano (UNIDAD, LITROS, GAL…) a UND, LT o GL; si no se reconoce, la deja como está. */
export function medidaCompra(t?: string | null) {
  const x = String(t || '').trim().toUpperCase().normalize('NFD').replace(/[\u0300-\u036f.]/g, '')
  if (!x || /^(U|UN|UND|UNDS|UNID|UNIDAD|UNIDADES)$/.test(x)) return 'UND'
  if (/^(L|LT|LTS|LTR|LITRO|LITROS)$/.test(x)) return 'LT'
  if (/^(GL|GLS|GAL|GALON|GALONES)$/.test(x)) return 'GL'
  if (/^(KG|KGS|KILO|KILOS|KILOGRAMO|KILOGRAMOS)$/.test(x)) return 'KG'
  if (/^(M|MT|MTS|METRO|METROS)$/.test(x)) return 'M'
  if (/^(M2|M²|MT2|METRO CUADRADO|METROS CUADRADOS)$/.test(x)) return 'M2'
  return x
}
export const nombreTipoCompra = (k: string) => TIPOS_COMPRA.find(e => e.k === k)?.n || k
export const PRIORIDADES = [{ k: 'alta', n: 'Alta' }, { k: 'media', n: 'Media' }, { k: 'baja', n: 'Baja' }]
export const ORIGENES: Record<string, string> = { ot: 'Desde la OT', bodega: 'Bodega', manual: 'Manual' }

export interface Compra {
  id: string; numero: string; fecha: string; origen: string; bodega_destino?: 'matriz' | 'soldadura'; orden_trabajo_id: string | null; ot_numero: string | null; vehiculo_id: string | null; vehiculo: string | null
  taller: string | null; tipo: string; prioridad: string; justificacion: string | null; estado: string; anulado: boolean; oc_numero: string | null; oc_fecha: string | null
  fecha_entrega_estimada: string | null; factura_numero: string | null; factura_fecha: string | null; aprobado_nivel: string | null; aprobado_en: string | null
  comentario_aprobacion: string | null; creado_en: string; solicitante: string | null; aprobado_por_nombre: string | null; proveedor: string | null; cotizacion_id: string | null
  monto_aprobado: number | null; factura_valor: number | null; total_propuesto: number | null; lineas: number; detalle: string | null; cotizaciones: number
  ultima_recepcion: string | null; vehiculo_parado: boolean; dias_abierta: number; creado_por?: string
}
export interface LineaCompra { id: string; solicitud_id: string; numero_linea: number; articulo_id: string | null; articulo_codigo: string | null; descripcion: string; cantidad: number; unidad: string; observacion: string | null; recibido: number; pendiente: number; cancelado?: number; cancelado_motivo?: string | null; devuelto?: number; tipo?: string; vehiculo_codigo?: string | null; soldadura_articulo_id?: string | null; soldadura_codigo?: string | null }

export async function leerCompras(filtro?: { ot?: string }): Promise<Compra[]> {
  let q = supabase.from('v_compras').select('*').eq('anulado', false).order('fecha', { ascending: false }).order('numero', { ascending: false }).limit(1000)
  if (filtro?.ot) q = q.eq('orden_trabajo_id', filtro.ot)
  return ok(await q) as Compra[]
}
export async function leerCompra(id: string) {
  const [c, lineas, cots, items, recs, ritems, sol, invs, devs, hijas] = await Promise.all([
    supabase.from('v_compras').select('*').eq('id', id).single().then(r => ok(r) as Compra),
    supabase.from('v_compras_lineas').select('*').eq('solicitud_id', id).order('numero_linea').then(r => ok(r) as LineaCompra[]),
    supabase.from('compras_cotizaciones').select('*, proveedores(nombre)').eq('solicitud_id', id).eq('anulado', false).order('total').then(r => (r.data || []) as any[]),
    supabase.from('compras_cotizacion_items').select('*, compras_cotizaciones!inner(solicitud_id)').eq('compras_cotizaciones.solicitud_id', id).then(r => (r.data || []) as any[]),
    supabase.from('compras_recepciones').select('*').eq('solicitud_id', id).order('fecha').then(r => ok(r) as any[]),
    supabase.from('compras_recepcion_items').select('*, compras_recepciones!inner(solicitud_id)').eq('compras_recepciones.solicitud_id', id).then(r => ok(r) as any[]),
    supabase.from('compras_solicitudes').select('creado_por, envio_fecha, envio_guia, factura_clave_acceso, factura_ruc, solicitud_origen_id, origen:solicitud_origen_id(numero)').eq('id', id).single().then(r => r.data as any),
    supabase.from('proveedor_invitaciones').select('*, proveedores(nombre)').eq('solicitud_id', id).eq('anulado', false).then(r => (r.data || []) as any[]),
    supabase.from('compras_devoluciones').select('*').eq('solicitud_id', id).order('fecha').then(r => (r.data || []) as any[]),
    supabase.from('compras_solicitudes').select('id, numero').eq('solicitud_origen_id', id).eq('anulado', false).order('numero').then(r => (r.data || []) as { id: string; numero: string }[])
  ])
  return { c: { ...c, ...sol, numero_origen: sol?.origen?.numero || null }, lineas, cots, items, recs, ritems, invs, devs, hijas }
}
export const leerProveedores = async () => ok(await supabase.from('proveedores').select('id, nombre, nombre_comercial, ruc, tipo, vende').eq('activo', true).order('nombre')) as ProveedorInvitable[]
// vende: tipos de compra que ofrece (vacío = sin clasificar, aparece para todo)
export interface ProveedorInvitable { id: string; nombre: string; nombre_comercial: string | null; ruc: string | null; tipo: string; vende: string[] | null }
export const accion = (fn: string, args: Record<string, unknown>) => rpc(fn, args)
