/** «Qué cambió» en una fila de la bitácora de auditoría (sirve para filas completas y compactas del 123). */
const IGNORAR = new Set(['id', 'creado_en', 'creado_por', 'actualizado_en', 'actualizado_por', 'sincronizado_en'])
const NOMBRES: Record<string, string> = {
  lectura_actual: 'km', lectura_actual_fecha: 'fecha del km', conductor_asignado_id: 'chofer', conductor_flota_id: 'chofer (flota)',
  conductor_cambio_en: 'cambio de chofer', estado: 'estado', estado_flota: 'estado en flota', estado_flota_label: 'estado en flota',
  observaciones_flota: 'observación de flota', turno_hoy: 'turno de hoy', nombre_hunter: 'nombre en Hunter', telefono_wa: 'WhatsApp',
  fuera_cuadrilla: 'fuera de cuadrilla', proximo_aceite_motor: 'próximo aceite de motor', proximo_aceite_caja: 'próximo aceite de caja',
  anulado: 'anulado', anulado_motivo: 'motivo de anulación', activo: 'activo', num_baterias: 'baterías',
}
export type Cambio = { campo: string; antes: string; despues: string }

export function cambiosBitacora(b: any, nombres: Record<string, string>): Cambio[] {
  if (b.tabla === 'clave_aprobacion' || b.accion === 'crear') return []
  const a = b.datos_antes || {}, d = b.datos_despues || {}
  // foto del día (compacta = false): el «antes» trae solo lo que cambió
  const claves = b.compacta === false ? Object.keys(a) : Array.from(new Set([...Object.keys(a), ...Object.keys(d)]))
  const out: Cambio[] = []
  for (const k of claves) {
    if (IGNORAR.has(k) || JSON.stringify(a[k] ?? null) === JSON.stringify(d[k] ?? null)) continue
    out.push({ campo: NOMBRES[k] || k.replace(/_id$/, '').replace(/_/g, ' '), antes: valor(a[k], nombres), despues: valor(d[k], nombres) })
  }
  return out
}

function valor(v: any, nombres: Record<string, string>): string {
  if (v == null || v === '') return '—'
  if (typeof v === 'boolean') return v ? 'sí' : 'no'
  if (typeof v === 'number') return v.toLocaleString('es-EC')
  if (typeof v === 'object') return '(cambió)'
  const s = String(v)
  if (/^[0-9a-f]{8}-[0-9a-f]{4}-/.test(s)) return nombres[s] || 'otro'
  if (/^\d{4}-\d{2}-\d{2}T/.test(s)) return s.slice(0, 16).replace('T', ' ')
  if (/^-?\d+(\.\d+)?$/.test(s) && s.length < 12) return Number(s).toLocaleString('es-EC')
  return s.length > 40 ? s.slice(0, 40) + '…' : s
}
