// Conexión con SID (flota), 073: ayudas para las pantallas.
import { supabase } from './supabase'

export type TurnoSid = {
  id: string; sid_id: number; origen: string; origen_texto: string | null; prioridad: string | null; motivo: string | null
  fecha_solicitud: string | null; movil_codigo: string | null; movil_placa: string | null; vehiculo_id: string | null; vehiculo_codigo: string | null
  propiedad: string | null; chofer_nombre: string | null; chofer_telefono: string | null; conductor_id: string | null; solicitante: string | null
  puntaje: number | null; km_inspeccion: number | null; fallas: string[]; fallas_conductor: string[]; accesorios: string | null
  fotos: { campo?: string; url: string }[]; estado_sid: string | null; fase_sid: string | null; estado: string
  hora_programada: string | null; programado_en: string | null; observacion: string | null; rechazo_motivo: string | null
  orden_trabajo_id: string | null; ot_numero: string | null; ot_estado: string | null; ot_abierta_id: string | null; ot_abierta_numero: string | null
  avisos_pendientes: number; ultimo_error: string | null; recibido_en: string; turno?: 'dia' | 'noche'
  reagendado_veces?: number; reagendado_en?: string | null; hora_anterior?: string | null; cambiado_en?: string | null   // 090
  para_acta?: 'liberado' | 'mantenimiento' | 'acta' | null; acta_resuelta?: boolean; acta_numero?: string | null; acta_tipo?: 'entrega' | 'recepcion' | null   // 091
  acta_id?: string | null; acta_resuelta_en?: string | null; acta_nota?: string | null; acta_resuelta_por?: string | null; orden_inspeccion?: number | null
}

export const ESTADOS_SID: Record<string, { n: string; tono: 'info' | 'ok' | 'alerta' | 'mal' | 'neutro' }> = {
  nuevo: { n: 'Nueva', tono: 'mal' }, programado: { n: 'Programada', tono: 'alerta' }, en_ot: { n: 'En OT', tono: 'info' },
  cerrado: { n: 'Cerrada', tono: 'ok' }, rechazado: { n: 'Rechazada', tono: 'neutro' }, cancelado: { n: 'Cancelada en SID', tono: 'neutro' }
}
export const ORIGEN_SID: Record<string, string> = {
  INSPECCION_REPROBADA: 'Inspección reprobada', COORDINADOR: 'Coordinador de flota', CHOFER: 'Chofer', TALLER_DIRECTO: 'Taller'
}

/** Taller sugerido para una falla (igual que en la base: _sid_taller). */
export const tallerFalla = (t: string) => /(soldad|carrocer|compuerta|baranda|plataforma|piso del|furg|chapa)/i.test(t) ? 'soldadura' : 'mecanica'

/** Pide a Cloudflare que mande los avisos pendientes a SID y traiga turnos nuevos. No falla nunca (es de fondo). */
export async function sincronizarSid(opc: { forzar?: boolean; soloAvisos?: boolean; forzarFlota?: boolean } = {}): Promise<{ ok: boolean; mensaje?: string; turnos?: { nuevos?: number; error?: string }; flota?: { error?: string; unidades?: number } }> {
  try {
    const { data } = await supabase.auth.getSession()
    if (!data.session) return { ok: false }
    const r = await fetch('/api/sid', { method: 'POST', headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${data.session.access_token}` },
      body: JSON.stringify({ forzar: !!opc.forzar, solo_avisos: !!opc.soloAvisos, forzar_flota: !!opc.forzarFlota }) })
    const d = await r.json().catch(() => ({}))
    return { ok: r.ok, ...d }
  } catch { return { ok: false, mensaje: 'Sin conexión con el servidor.' } }
}

/** Enlace de WhatsApp con el mensaje ya escrito (el asesor solo toca Enviar). */
export function enlaceWaTexto(telefono: string | null | undefined, texto: string) {
  const n = String(telefono || '').replace(/\D/g, '')
  if (!n) return null
  return `https://wa.me/${n.startsWith('0') ? '593' + n.slice(1) : n}?text=${encodeURIComponent(texto)}`
}
const fechaLarga = (t: string) => new Date(t).toLocaleString('es-EC', { timeZone: 'America/Guayaquil', weekday: 'long', day: '2-digit', month: '2-digit', hour: '2-digit', minute: '2-digit', hour12: false })

/** Mensaje al chofer cuando se le aprueba el turno (076). Si se cambió la hora (090), dice de cuándo a cuándo. */
export function mensajeTurno(ts: Pick<TurnoSid, 'chofer_nombre' | 'vehiculo_codigo' | 'movil_codigo' | 'hora_programada' | 'turno' | 'fallas' | 'observacion'>[], antes?: string | null) {
  const t = ts[0]
  const fallas = [...new Set(ts.flatMap(x => x.fallas))]
  const cambio = antes && t.hora_programada && antes !== t.hora_programada
  return [`Hola ${t.chofer_nombre || ''}`.trim() + ',',
    cambio
      ? `su turno en el taller Distrilógico para la unidad ${t.vehiculo_codigo || t.movil_codigo} se cambió del ${fechaLarga(antes!)} al ${fechaLarga(t.hora_programada!)}${t.turno === 'noche' ? ' (turno nocturno)' : ''}.`
      : `la unidad ${t.vehiculo_codigo || t.movil_codigo} tiene turno en el taller Distrilógico el ${t.hora_programada ? fechaLarga(t.hora_programada) : ''}${t.turno === 'noche' ? ' (turno nocturno)' : ''}.`,
    fallas.length ? `Se revisará: ${fallas.join(', ')}.` : '',
    t.observacion ? `Nota: ${t.observacion}` : '',
    'Por favor llegue puntual con la unidad.'].filter(Boolean).join('\n')
}

/** Mensaje al chofer cuando el taller rechaza la solicitud de turno (090). */
export function mensajeRechazo(ts: Pick<TurnoSid, 'chofer_nombre' | 'vehiculo_codigo' | 'movil_codigo' | 'fallas' | 'rechazo_motivo'>[]) {
  const t = ts[0]
  const fallas = [...new Set(ts.flatMap(x => x.fallas))]
  return [`Hola ${t.chofer_nombre || ''}`.trim() + ',',
    `el taller Distrilógico no aceptó la solicitud de turno de la unidad ${t.vehiculo_codigo || t.movil_codigo}${fallas.length ? ` (${fallas.join(', ')})` : ''}.`,
    t.rechazo_motivo ? `Motivo: ${t.rechazo_motivo}` : '',
    'Si tiene dudas, comuníquese con el taller.'].filter(Boolean).join('\n')
}
