export const ZONA = 'America/Guayaquil'

export function fechaHora(t?: string | null): string {
  if (!t) return ''
  return new Date(t).toLocaleString('es-EC', { timeZone: ZONA, day: '2-digit', month: '2-digit', year: 'numeric', hour: '2-digit', minute: '2-digit', hour12: false })
}

export function fecha(t?: string | null): string {
  if (!t) return ''
  const d = t.length === 10 ? new Date(t + 'T12:00:00') : new Date(t)
  return d.toLocaleDateString('es-EC', { timeZone: ZONA, day: '2-digit', month: '2-digit', year: 'numeric' })
}

/** Año y mes en Guayaquil, para las rutas de archivos: ['2026','10'] */
export function anioMes(t: string | Date = new Date()): [string, string] {
  const p = new Intl.DateTimeFormat('en-CA', { timeZone: ZONA, year: 'numeric', month: '2-digit' }).formatToParts(new Date(t))
  return [p.find(x => x.type === 'year')!.value, p.find(x => x.type === 'month')!.value]
}

export function hoyISO(): string {
  return new Intl.DateTimeFormat('en-CA', { timeZone: ZONA }).format(new Date())
}

export function numero(n?: number | string | null, dec = 0): string {
  if (n === null || n === undefined || n === '') return ''
  return Number(n).toLocaleString('es-EC', { minimumFractionDigits: dec, maximumFractionDigits: dec })
}

export function lectura(n: number | string | null | undefined, unidad = 'km'): string {
  if (n === null || n === undefined || n === '') return ''
  return `${numero(n, unidad === 'horas' ? 1 : 0)} ${unidad === 'horas' ? 'h' : 'km'}`
}

/** Horas decimales en formato reloj: 1.333 → "1:20", 0.25 → "0:15", -0.5 → "-0:30". */
export function hm(horas?: number | string | null): string {
  if (horas === null || horas === undefined || horas === '') return ''
  const n = Number(horas); const neg = n < 0
  let m = Math.round(Math.abs(n) * 60); const h = Math.floor(m / 60); m -= h * 60
  return `${neg ? '-' : ''}${h.toLocaleString('es-EC')}:${String(m).padStart(2, '0')}`
}

/** 133: lee un tiempo escrito en horas y minutos: "1:30" → 1.5, "0:20" → 0.333, "2" → 2.
 *  También acepta "1h30", "45m" y, por si acaso, decimales con coma o punto ("1,5"). null si no se entiende. */
export function leerHm(t?: string | number | null): number | null {
  const s = String(t ?? '').trim().toLowerCase().replace(/\s+/g, '')
  if (!s) return null
  let m = s.match(/^(\d+)[:h](\d{1,2})?m?$/)
  if (m) { const min = Number(m[2] || 0); if (min > 59) return null; return Math.round((Number(m[1]) + min / 60) * 1000) / 1000 }
  m = s.match(/^(\d+)m(in)?$/)
  if (m) return Math.round(Number(m[1]) / 60 * 1000) / 1000
  const n = Number(s.replace(',', '.'))
  return isNaN(n) || n < 0 ? null : Math.round(n * 1000) / 1000
}

/** Día (diurno y sábados) o noche (nocturno y domingos): cruza la medianoche o es solo de domingo. */
export function jornadaTurno(t?: { hora_inicio: string; hora_fin: string; dias?: number[] } | null): 'dia' | 'noche' | null {
  if (!t) return null
  const cruza = String(t.hora_fin).slice(0, 5) <= String(t.hora_inicio).slice(0, 5)
  return cruza || (t.dias?.length && t.dias.every(d => d === 7)) ? 'noche' : 'dia'
}
/** Nombre del turno con su marca: "☀ Lunes a viernes" o "🌙 Nocturno". */
export const nombreTurno = (t?: { nombre: string; hora_inicio: string; hora_fin: string; dias?: number[] } | null) => t ? `${jornadaTurno(t) === 'noche' ? '🌙' : '☀'} ${t.nombre}` : ''

export function duracion(horas?: number | string | null): string {
  if (horas === null || horas === undefined) return ''
  const h = Number(horas)
  if (h < 1) return `${Math.max(0, Math.round(h * 60))} min`
  const d = Math.floor(h / 24)
  const r = Math.round(h - d * 24)
  return d > 0 ? `${d} d ${r} h` : `${r} h`
}

export function horasDesde(t?: string | null): number {
  if (!t) return 0
  return (Date.now() - new Date(t).getTime()) / 3600000
}

export const ESTADOS_OT: { k: string; n: string }[] = [
  { k: 'recepcion', n: 'Recepción' },
  { k: 'diagnostico', n: 'Diagnóstico' },
  { k: 'cotizando', n: 'Cotizando' },
  { k: 'esperando_repuestos', n: 'Esperando repuestos' },
  { k: 'en_reparacion', n: 'En reparación' },
  { k: 'control_calidad', n: 'Control de calidad' },
  { k: 'listo_entrega', n: 'Listo para entrega' },
  { k: 'entregado', n: 'Entregado / cerrado' }
]
export const nombreEstado = (k: string) => ESTADOS_OT.find(e => e.k === k)?.n || k

export const ESTADOS_LINEA: { k: string; n: string }[] = [
  { k: 'pendiente', n: 'Pendiente' },
  { k: 'en_proceso', n: 'En proceso' },
  { k: 'esperando_repuestos', n: 'Esperando repuestos' },
  { k: 'en_tercero', n: 'En tercero' },
  { k: 'terminada', n: 'Terminada' }
]
export const nombreEstadoLinea = (k: string) => ESTADOS_LINEA.find(e => e.k === k)?.n || k

export const MOTIVOS: { k: string; n: string }[] = [
  { k: 'preventivo', n: 'Preventivo' },
  { k: 'correctivo', n: 'Correctivo' },
  { k: 'llantas', n: 'Llantas' },
  { k: 'siniestro', n: 'Golpe / siniestro' },
  { k: 'inspeccion', n: 'Inspección' }
]
export const nombreMotivo = (k: string) => MOTIVOS.find(e => e.k === k)?.n || k

export const MOTIVOS_ENTREGA: { k: string; n: string }[] = [
  { k: 'reingreso', n: 'Reingreso (vuelve de libre, vacaciones o permiso)' },
  { k: 'contratacion', n: 'Contratación (chofer nuevo)' },
  { k: 'cambio_unidad', n: 'Cambio de unidad' },
  { k: 'salida_taller', n: 'Salida de taller' },
  { k: 'reemplazo_temporal', n: 'Reemplazo temporal' },
  { k: 'otro', n: 'Otro' }
]
export const MOTIVOS_RECEPCION: { k: string; n: string }[] = [
  { k: 'salida_libre', n: 'Sale libre (franco, vacaciones o permiso)' },
  { k: 'fin_relacion', n: 'Fin de relación o renuncia' },
  { k: 'cambio_unidad', n: 'Cambio de unidad' },
  { k: 'ingreso_taller', n: 'Ingreso a taller' },
  { k: 'siniestro', n: 'Siniestro' },
  { k: 'otro', n: 'Otro' }
]
// Motivos del sistema anterior (solo para mostrar actas antiguas)
const MOTIVOS_ACTA_ANTERIORES: { k: string; n: string }[] = [
  { k: 'asignacion', n: 'Asignación' }, { k: 'cambio_conductor', n: 'Cambio de conductor' }, { k: 'vacaciones_permiso', n: 'Vacaciones / permiso' }
]
export const nombreMotivoActa = (k: string) => [...MOTIVOS_ENTREGA, ...MOTIVOS_RECEPCION, ...MOTIVOS_ACTA_ANTERIORES].find(e => e.k === k)?.n || k

export const COMBUSTIBLE = ['E', '1/4', '1/2', '3/4', 'F']

export const ROLES: { k: string; n: string; d: string }[] = [
  { k: 'maestro', n: 'Maestro', d: 'Todo: crea, edita y anula en todos los módulos; usuarios, maestros y parámetros.' },
  { k: 'gerente', n: 'Gerente de mantenimiento', d: 'Ve y opera todo como el maestro (OT, personal, costos, compras, bodega, ventas, cartera, tableros) y aprueba descuentos de ventas y planes de pago, pero no cambia Maestros, usuarios ni parámetros, ni ve la nómina.' },
  { k: 'supervisor', n: 'Supervisor', d: 'Asesor de servicios / jefe de patio: abre y cierra OT, hallazgos, trabajos, técnicos, imprevistos y asistencia. Las OT de montacargas no las ve: las maneja el jefe de montacargas (salvo que el maestro le dé el permiso Montacargas).' },
  { k: 'lider_taller', n: 'Líder de taller', d: 'Los ojos del supervisor en un taller (mecánica o soldadura): registra trabajos, asigna técnicos, registra novedades (no las aprueba), inspecciones y control de calidad solo de su taller. En soldadura lleva la bodega de soldadura. No abre ni cierra OT ni ve costos.' },
  { k: 'bodega', n: 'Bodega', d: 'OT abiertas, repuestos a la OT, devoluciones e inventarios (sin aprobar ajustes).' },
  { k: 'bodega_soldadura', n: 'Bodeguero de soldadura', d: 'Lleva el kardex de la bodega de soldadura: crea sus artículos con códigos propios, registra ingresos, despachos a las OT y devoluciones, pide compras para su bodega y las recibe. No ve la bodega matriz ni Inventarios.' },
  { k: 'rrhh', n: 'Recursos humanos', d: 'Choferes nuevos por contratación (proceso, agenda, documentos y unidad separada para su ingreso) y consulta de las actas de los controlistas. No crea ni cambia actas.' },
  { k: 'tecnico', n: 'Técnico', d: 'Ve las OT abiertas, escribe su observación donde está asignado, su historial y producción. No ve costos.' },
  { k: 'controlista', n: 'Controlista', d: 'Actas de entrega y recepción de unidades (constancia del vehículo, llantas y accesorios) e historial por unidad y por chofer. No ve OT, bodega ni costos.' },
  { k: 'proveedor', n: 'Proveedor', d: 'Portal de proveedores: ve solo lo que se le pidió cotizar, envía proformas, marca el avance y sube su factura. No ve nada más del sistema.' },
  { k: 'ventas', n: 'Ventas', d: 'Cotizaciones de servicios de mantenimiento a clientes externos con repuestos del kardex y trabajos del catálogo; descuentos hasta el margen mínimo (los aprueba el maestro o el gerente); formato para facturación. No ve costos.' },
  { k: 'coordinador_flota', n: 'Coordinador de flota', d: 'Solo consulta: actas realizadas (y sus alertas), órdenes de trabajo, atención del día y flota. No crea ni modifica nada ni ve costos.' },
  { k: 'jefe_montacargas', n: 'Jefe de montacargas', d: 'Maneja el ambiente de montacargas aparte: abre, opera y cierra SOLO las OT de montacargas, con su propio tempario y los mismos técnicos del taller; tablero, revisiones 360, novedades y operadores por equipo. No ve las OT de camiones.' },
  { k: 'supervisor_montacargas', n: 'Supervisor de montacarguistas', d: 'Solo asigna el operador de cada montacargas (y ve el historial de asignaciones). No ve OT, tablero, revisiones ni costos, y no hace nada más en el sistema.' },
  { k: 'operador_montacargas', n: 'Operador de montacargas', d: 'Hace la revisión 360 (checklist) del montacargas que tiene asignado, desde el celular, y ve sus revisiones. No ve nada más del taller.' },
  { k: 'solumar', n: 'Administrativo Solumar', d: 'Solo ve las revisiones 360 de los montacargas (calificación, puntos con falla u observación y fotos) y las marca como revisadas con un comentario. No ve OT, bodega, compras ni nada más del taller.' },
  { k: 'analista', n: 'Analista de información', d: 'Solo consulta el tablero Costo de mantenimiento vs km (no lo cambia ni carga archivos) y descarga en Excel las OC y S3 del período que elija. No ve OT, bodega, compras ni nada más del taller.' },
  { k: 'compras', n: 'Compras', d: 'Solicitudes de compra: cotiza, aprueba hasta $500 (más, el maestro), registra la OC de Alpwin, recepciones y facturas.' }
]
export const PERMISOS_EXTRA: { k: string; n: string; d: string }[] = [
  { k: 'bodega', n: 'Bodega', d: 'Despachar repuestos y usar Inventarios (ej. supervisor de turno el domingo).' },
  { k: 'bodega_soldadura', n: 'Bodega de soldadura', d: 'Llevar el kardex de la bodega de soldadura y pedir compras para ella.' },
  { k: 'aprobar_ajustes', n: 'Aprobar ajustes', d: 'Aprobar ajustes del kardex con la clave de aprobación.' },
  { k: 'gestion_personal', n: 'Gestión de personal', d: 'Asistencia, novedades, días libres y vacaciones.' },
  { k: 'ver_costos', n: 'Ver costos', d: 'Ver costos de repuestos, mano de obra, tarifas y terceros.' },
  { k: 'editar_catalogos', n: 'Editar catálogos', d: 'Editar vehículos, choferes, clientes, proveedores, listas y el catálogo de trabajos.' },
  { k: 'actas', n: 'Actas de unidades', d: 'Hacer actas de entrega y recepción de unidades (como el controlista).' },
  { k: 'aprobar_cambios_bodega', n: 'Aprobar cambios de bodega', d: 'Aprobar las correcciones y anulaciones de repuestos ya despachados a una OT o a un rescate (el maestro siempre puede).' },
  { k: 'ventas', n: 'Ventas', d: 'Hacer cotizaciones de venta sin tener ese rol.' },
  { k: 'montacargas', n: 'Montacargas', d: 'Usar el módulo de montacargas: tablero, operadores por equipo, revisiones 360 (anular), novedades y OT de montacargas. Recibe los avisos de las revisiones. El gerente y el maestro siempre pueden.' },
  { k: 'lineas_ot', n: 'Líneas libres en la OT', d: 'Agregar y anular líneas libres de ventas en la OT (lo que se cobra al cliente y no está en el tempario). El rol ventas, el gerente y el maestro siempre pueden.' },
  { k: 'cartera', n: 'Cartera por pagar', d: 'Ver la cartera de proveedores y programar pagos (el maestro y el gerente siempre pueden).' },
  { k: 'rrhh', n: 'Recursos humanos', d: 'Usar el módulo de choferes nuevos (como el rol de RRHH).' },
  { k: 'revisiones_360', n: 'Ver revisiones 360 de montacargas', d: 'Solo consultar las revisiones 360 que hacen los operadores (ej. técnicos de montacargas). No las marca como revisadas.' },
  { k: 'compras', n: 'Compras', d: 'Hacer el trabajo de compras (cotizar, aprobar hasta el límite, OC, factura) sin tener ese rol.' },
  { k: 'ot_cuadrilla', n: 'Abrir OT de cuadrilla', d: 'Abrir órdenes de trabajo de tipo CUADRILLA y ver su avance (ej. el controlista de la cuadrilla). No abre otros tipos de OT.' },
  { k: 'cierre_mecanica', n: 'Cerrar mecánica en la OT', d: 'Hacer el cierre de mecánica de la OT como el jefe de patio (bloquea los trabajos de mecánica).' },
  { k: 'cierre_soldadura', n: 'Cerrar soldadura en la OT', d: 'Hacer el cierre de soldadura de la OT (bloquea los trabajos e insumos de soldadura). El líder de soldadura ya puede.' },
  { k: 'cierre_mecanica_montacargas', n: 'Cerrar mecánica en OT de montacargas', d: 'Hacer el cierre de mecánica SOLO en las OT de montacargas (ej. quien gestiona los montacargas). En OT de camiones no puede.' },
  { k: 'ver_ot_montacargas', n: 'Ver OT de montacargas', d: 'Para supervisor o líder de taller: ver las OT de montacargas y trabajar su parte (ej. el líder de soldadura registra y cierra la soldadura). No da el módulo de montacargas.' }
]
export const nombrePermiso = (k: string) => PERMISOS_EXTRA.find(e => e.k === k)?.n || k
export const TALLERES: { k: 'mecanica' | 'soldadura'; n: string }[] = [{ k: 'mecanica', n: 'Mecánica' }, { k: 'soldadura', n: 'Soldadura' }]
export const nombreTaller = (k?: string | null) => TALLERES.find(e => e.k === k)?.n || (k === 'ambas' ? 'Ambas' : k || '')
export const ESPECIALIDADES = [{ k: 'mecanica', n: 'Mecánica' }, { k: 'soldadura', n: 'Soldadura' }, { k: 'ambas', n: 'Ambas' }, { k: 'friccion', n: 'Fricción (sueldo fijo)' }]
export const ESTADOS_VEHICULO = [
  { k: 'activo', n: 'Activo' }, { k: 'disponible', n: 'Disponible para asignación' }, { k: 'parado', n: 'Parado' }, { k: 'venta', n: 'En venta' }, { k: 'tramite', n: 'En trámite' },
  { k: 'inhabilitado', n: 'Inhabilitado' }, { k: 'baja', n: 'Dado de baja' }, { k: 'vendido', n: 'Vendido' }
]
export const LISTAS: { k: string; n: string; porTaller?: boolean; grupo?: 'kardex'; d: string }[] = [
  { k: 'causa_dano', n: 'Causas de daño', d: 'Se eligen en cada trabajo de soldadura.' },
  { k: 'motivo_imprevisto', n: 'Motivos de imprevisto', d: 'El técnico afectado, un motivo de esta lista, texto libre y minutos.' },
  { k: 'motivo_no_realizado', n: 'Motivos de no realizado', d: 'Obligatorio cuando un trabajo o una solicitud del chofer no se realiza.' },
  { k: 'motivo_descarte', n: 'Motivos de descarte', d: 'Al descartar una solicitud del chofer o un hallazgo.' },
  { k: 'tipo_novedad_personal', n: 'Tipos de novedad de personal', d: 'Permiso, capacitación, calamidad, llamado de atención, reconocimiento…' },
  { k: 'categoria_caja_chica', n: 'Categorías de caja chica', d: 'Se eligen en cada gasto de caja chica (Compras → Caja chica).' },
  { k: 'categoria_parado', n: 'Categorías de parados', d: 'Sistema afectado de una unidad parada (motor, frenos, siniestros…).' },
  { k: 'area_parado', n: 'Áreas de parados', d: 'Área de la unidad parada (PL propias, bodega…).' },
  { k: 'locacion_taller', n: 'Locaciones del tablero del día', d: 'Dónde se atiende la unidad: Distrilógico, soldadura, lavadora, taller externo…' },
  { k: 'prioridad_flota', n: 'Prioridades de flota propia', d: 'Prioridad que se marca en el tablero de atención del día.' },
  { k: 'documento_chofer_nuevo', n: 'Documentos del chofer nuevo', d: 'Papeles que Recursos humanos pide a cada chofer nuevo antes de su ingreso (Choferes nuevos).' },
  { k: 'checklist_calidad', n: 'Checklist de control de calidad', porTaller: true, d: 'Puntos que revisa quien aprueba el control de calidad, por taller.' },
  { k: 'motivo_llanta', n: 'Motivo cambio de llanta', grupo: 'kardex', d: 'Lista del kardex. Alimenta el registro de componentes (llantas).' },
  { k: 'kit_embrague', n: 'Cambio de kit de embrague', grupo: 'kardex', d: 'Lista del kardex (embrague).' },
  { k: 'frenos', n: 'Cambio de frenos (zapatas)', grupo: 'kardex', d: 'Lista del kardex (frenos).' },
  { k: 'aceite', n: 'Cambio de aceite', grupo: 'kardex', d: 'Lista del kardex (aceite motor, caja y corona).' },
  { k: 'inyeccion', n: 'Trabajo de inyección', grupo: 'kardex', d: 'Lista del kardex (inyección).' },
  { k: 'criterio', n: 'Criterio a tomar', grupo: 'kardex', d: 'Lista del kardex para conteos y cierre.' },
  { k: 'estado_compra', n: 'Status de compras', grupo: 'kardex', d: 'Lista del kardex (compras).' },
  { k: 'estado_herramienta', n: 'Estado de herramientas', grupo: 'kardex', d: 'Lista del kardex (préstamo de herramientas).' }
]
/** Edad legible a partir del mes de ingreso a la flota (AAAA-MM-DD). */
export function edad(desde?: string | null): string {
  if (!desde) return ''
  const d = new Date(desde + 'T12:00:00'), h = new Date()
  const meses = (h.getFullYear() - d.getFullYear()) * 12 + h.getMonth() - d.getMonth()
  if (meses < 0) return ''
  const a = Math.floor(meses / 12), m = meses % 12
  return a ? `${a} a${m ? ` ${m} m` : ''}` : `${m} m`
}
export const nombreRol = (k: string) => ROLES.find(e => e.k === k)?.n || k

export const TIPOS_DANO: { k: string; n: string }[] = [
  { k: 'golpe', n: 'Golpe' },
  { k: 'rayon', n: 'Rayón' },
  { k: 'rotura', n: 'Rotura' },
  { k: 'oxidacion', n: 'Oxidación' },
  { k: 'otro', n: 'Otro' }
]
export const nombreDano = (k: string) => TIPOS_DANO.find(e => e.k === k)?.n || k

export const ORIGENES: { k: string; n: string }[] = [
  { k: 'bodega_s3', n: 'Bodega (S3)' },
  { k: 'orden_compra', n: 'Orden de compra (OC)' },
  { k: 'tercero', n: 'Tercero' }
]
export const nombreOrigen = (k: string) => ORIGENES.find(e => e.k === k)?.n || k

export const RESULTADOS = [
  { k: 'ok', n: 'OK' },
  { k: 'falta', n: 'Falta' },
  { k: 'danado', n: 'Dañado' }
]
export const nombreResultado = (k?: string) => RESULTADOS.find(e => e.k === k)?.n || '—'

/** Celular ecuatoriano 09XXXXXXXX → 5939XXXXXXXX para WhatsApp */
export function telefonoWhatsApp(t?: string | null): string | null {
  if (!t) return null
  const d = t.replace(/\D/g, '')
  if (d.startsWith('593')) return d
  if (d.startsWith('0') && d.length === 10) return '593' + d.slice(1)
  return d.length >= 9 ? d : null
}

export function uuid(): string {
  return crypto.randomUUID()
}
