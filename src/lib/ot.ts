import { hm } from './formato'
// Datos y reglas compartidas de la OT por segmentos (Fase 2).
import { supabase, ok } from './supabase'
import type { Taller } from './tipos'

export const TIPOS_OT = [
  { k: 'preventivo', n: 'Preventivo' }, { k: 'correctivo', n: 'Correctivo' }, { k: 'siniestro', n: 'Golpe / siniestro' },
  { k: 'llantas', n: 'Llantas' }, { k: 'fabricacion', n: 'Fabricación' }, { k: 'renovado', n: 'Renovado' }, { k: 'inspeccion', n: 'Inspección' },
  { k: 'rescate', n: 'Rescate' }, { k: 'reparacion_stock', n: 'Reparación para stock' }, { k: 'cuadrilla', n: 'Cuadrilla' }
]
/** 100: OT sin unidad (fabricación o reparación de repuestos para stock). */
export const otSinUnidad = (motivo?: string | null) => motivo === 'fabricacion' || motivo === 'reparacion_stock'
export const nombreTipoOT = (k?: string | null) => TIPOS_OT.find(t => t.k === k)?.n || k || ''

export const ESTADOS_TRABAJO = [
  { k: 'pendiente', n: 'Pendiente', tono: 'neutro' }, { k: 'en_proceso', n: 'En proceso', tono: 'info' },
  { k: 'terminado', n: 'Terminado', tono: 'ok' }, { k: 'no_realizado', n: 'No realizado', tono: 'mal' }
] as const
export const estadoTrabajo = (k: string) => ESTADOS_TRABAJO.find(e => e.k === k) || ESTADOS_TRABAJO[0]

export const ORIGENES_TRABAJO = [{ k: 'chofer', n: 'Solicitud del chofer' }, { k: 'hallazgo', n: 'Hallazgo' }, { k: 'preventivo', n: 'Preventivo' }]
export const nombreOrigenTrabajo = (k: string) => ORIGENES_TRABAJO.find(o => o.k === k)?.n || k
export const MATERIALES = [{ k: 'hierro_negro', n: 'Hierro negro' }, { k: 'inoxidable', n: 'Inoxidable' }]
export const nombreMaterial = (k?: string | null) => MATERIALES.find(m => m.k === k)?.n || ''

export const ESTADOS_SOLICITUD = { pendiente: 'Pendiente', atendida: 'Atendida', no_realizada: 'No realizada', descartada: 'Descartada' } as Record<string, string>
export const ESTADOS_HALLAZGO = { pendiente: 'Por atender', aprobado: 'Atendido', descartado: 'Descartado' } as Record<string, string>

export interface TecnicoTrabajo { tecnico_id: string; codigo: string; nombre: string; porcentaje: number; horas: number }
export interface Trabajo {
  id: string; orden_trabajo_id: string; numero_linea: number; taller: Taller; sistema_id: string; elemento_id: string | null; intervencion_id: string
  sistema_nombre: string; elemento_nombre: string | null; intervencion_nombre: string; horas_unitarias: number; cantidad: number
  complejidad_id: string | null; complejidad_nombre: string | null; multiplicador: number; horas_estandar: number
  modo_horas?: 'bloques' | 'tempario'; horas_tempario?: number | null
  horas_registradas?: number | null; excede_sin_novedad?: boolean
  estado: string; origen: string; solicitud_id: string | null; hallazgo_id: string | null; causa: string | null; material_base: string | null
  observacion: string | null; motivo_no_realizado: string | null; detalle_no_realizado: string | null; anulado: boolean
  /** 100: día programado del trabajo. */
  fecha_programada?: string | null
  tecnicos: TecnicoTrabajo[]; solicitud_linea: number | null; solicitud_descripcion: string | null; hallazgo_linea: number | null; hallazgo_descripcion: string | null
}
export interface Solicitud { id: string; numero_linea: number; descripcion: string; taller_sugerido: Taller; estado: string; motivo: string | null; comentario: string | null; anulado: boolean }
export interface Hallazgo { id: string; numero_linea: number; descripcion: string; taller: Taller; sistema_id: string | null; estado: string; motivo: string | null; comentario: string | null; anulado: boolean; creado_en: string }
export interface Imprevisto { id: string; trabajo_id: string; tecnico_id: string; motivo: string; detalle: string | null; minutos: number; estado: string; anulado: boolean; creado_en: string }
export interface FilaOT {
  id: string; numero: string; formato: string; estado: string; motivo_ingreso: string; prioridad: string; inmovilizado: boolean
  fecha_apertura: string; fecha_cierre: string | null; lectura: number | null; anulado: boolean; fabricacion_descripcion: string | null
  fabricacion_cantidad: number | null; falla_reportada: string | null; vehiculo_id: string | null; codigo: string | null; placa: string | null
  tipo_vehiculo: string | null; unidad_medida: string | null; propiedad: string | null; cliente: string | null; centro_costo: string | null
  horas_parado_actual: number; trabajos_mecanica: number; trabajos_soldadura: number; trabajos_terminados: number; trabajos_abiertos: number
  horas_estandar: number; solicitudes_pendientes: number; hallazgos_pendientes: number; imprevistos_pendientes: number
  /** 067: la OT es de un montacargas (usa el tempario de montacargas). */
  es_montacargas?: boolean
  /** 100: la unidad está parada (se pinta en rojo y tiene su apartado). */
  unidad_parada?: boolean
}

/** Título corto de la OT: móvil o fabricación. */
export const tituloOT = (o: Pick<FilaOT, 'codigo' | 'placa' | 'fabricacion_descripcion' | 'fabricacion_cantidad'> & { motivo_ingreso?: string | null }) =>
  o.codigo ? `${o.codigo}${o.placa ? ' · ' + o.placa : ''}` : `${o.motivo_ingreso === 'reparacion_stock' ? 'Reparación' : 'Fabricación'}: ${o.fabricacion_cantidad ? o.fabricacion_cantidad + ' × ' : ''}${o.fabricacion_descripcion || ''}`

export const horasTxt = (h: number | string | null | undefined) => `${hm(Number(h || 0))} h`

/** Lista de opciones editable de Maestros (listas_valores). */
export async function leerLista(lista: string, taller?: Taller): Promise<string[]> {
  const r = ok(await supabase.from('listas_valores').select('valor,taller').eq('lista', lista).eq('activo', true).order('orden')) as { valor: string; taller: string | null }[]
  return r.filter(x => !taller || !x.taller || x.taller === taller).map(x => x.valor)
}

export async function leerOTsAbiertas(): Promise<FilaOT[]> {
  return ok(await supabase.from('v_ot_lista').select('*').eq('formato', 'segmentos').eq('anulado', false).neq('estado', 'entregado').order('fecha_apertura')) as FilaOT[]
}

export async function leerTrabajos(ot: string): Promise<Trabajo[]> {
  return ok(await supabase.from('v_ot_trabajos').select('*').eq('orden_trabajo_id', ot).order('numero_linea')) as Trabajo[]
}

/** Tiempo estándar corto para las cápsulas: "1:20h", o en minutos cuando es menos de una hora (15 min, 45 min). */
export function tiempoTxt(h: number | string): string {
  const n = Number(h || 0)
  if (n < 1) return `${Math.round(n * 60)} min`
  return `${hm(n)}h`
}

/** Códigos de las unidades rentadas a clientes, con su cliente (059: colorear sus OT). */
export async function rentados(): Promise<Map<string, string>> {
  const r = await supabase.from('vehiculos').select('codigo, clientes(nombre)').eq('propiedad', 'rentado')
  return new Map(((r.data || []) as unknown as { codigo: string; clientes: { nombre: string } | null }[]).map(v => [v.codigo, v.clientes?.nombre || '']))
}

/** 067: qué OT maneja el usuario. El jefe de montacargas, solo las de montacargas; el supervisor y el líder de taller, solo
 *  las de camiones (salvo que tengan el permiso Montacargas); los demás, todas. La base de datos aplica la misma regla. */
export function ambienteOT(rol: string | undefined, tiene: (p: 'montacargas' | 'ver_ot_montacargas') => boolean): 'montacargas' | 'camiones' | 'todos' {
  if (rol === 'jefe_montacargas') return 'montacargas'
  if ((rol === 'supervisor' || rol === 'lider_taller') && !tiene('montacargas') && !tiene('ver_ot_montacargas')) return 'camiones'  // 131
  return 'todos'
}

// ===================================================================== 091: OT de día o de noche y filtro por fecha
const p2 = (n: number) => String(n).padStart(2, '0')
/** Fecha (AAAA-MM-DD) y hora en Ecuador de un instante. */
export function fechaHoraEcuador(t: string | number | Date) {
  const d = new Date(new Date(t).toLocaleString('en-US', { timeZone: 'America/Guayaquil' }))
  return { fecha: `${d.getFullYear()}-${p2(d.getMonth() + 1)}-${p2(d.getDate())}`, h: d.getHours() }
}
/** La OT es de noche si se abrió desde la hora de inicio de la noche (parámetro, 19) o antes de las 6:00. */
export const turnoOT = (apertura: string, horaNoche = 19): 'dia' | 'noche' => { const h = fechaHoraEcuador(apertura).h; return h >= horaNoche || h < 6 ? 'noche' : 'dia' }
const masDias = (f: string, n: number) => { const d = new Date(f + 'T12:00:00Z'); d.setUTCDate(d.getUTCDate() + n); return d.toISOString().slice(0, 10) }
export const PERIODOS_OT = [['', 'Todas las fechas'], ['hoy', 'Hoy'], ['ayer', 'Ayer'], ['7d', 'Últimos 7 días'], ['mes', 'Este mes'], ['rango', 'Elegir fechas']] as [string, string][]
/** Desde y hasta (fechas de Ecuador, inclusive) de un periodo del filtro. Vacío = sin filtro. */
export function rangoPeriodoOT(p: string, desde = '', hasta = ''): [string, string] | null {
  const hoy = fechaHoraEcuador(Date.now()).fecha
  if (p === 'hoy') return [hoy, hoy]
  if (p === 'ayer') { const a = masDias(hoy, -1); return [a, a] }
  if (p === '7d') return [masDias(hoy, -6), hoy]
  if (p === 'mes') return [hoy.slice(0, 8) + '01', hoy]
  if (p === 'rango' && (desde || hasta)) return [desde || '2000-01-01', hasta || hoy]
  return null
}
