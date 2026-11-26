// Llantas por posición: estados, acciones y posiciones según la configuración de ejes.
export const ESTADOS_LLANTA = [
  { k: 'ok', n: 'OK', color: 'bg-emerald-500', borde: 'border-emerald-600' },
  { k: 'presion_baja', n: 'Presión baja', color: 'bg-sky-400', borde: 'border-sky-600' },
  { k: 'desgaste', n: 'Desgaste', color: 'bg-amber-400', borde: 'border-amber-600' },
  { k: 'corte', n: 'Corte / chichón', color: 'bg-orange-500', borde: 'border-orange-700' },
  { k: 'perforada', n: 'Perforada', color: 'bg-red-500', borde: 'border-red-700' },
  { k: 'reventada', n: 'Reventada', color: 'bg-red-700', borde: 'border-red-900' },
  { k: 'falta', n: 'Falta', color: 'bg-slate-900', borde: 'border-black' }
] as const
export const estadoLlanta = (k?: string | null) => ESTADOS_LLANTA.find(e => e.k === k)
export const nombreEstadoLlanta = (k?: string | null) => estadoLlanta(k)?.n || k || '—'
export const gravedad = (k?: string | null) => Math.max(0, ESTADOS_LLANTA.findIndex(e => e.k === k))
export const ACCIONES_LLANTA = [
  { k: 'ninguna', n: 'Solo novedad' }, { k: 'cambio', n: 'Cambio' }, { k: 'reparacion', n: 'Reparación' },
  { k: 'rotacion', n: 'Rotación' }, { k: 'calibracion', n: 'Calibración' }
]
export const nombreAccionLlanta = (k?: string | null) => ACCIONES_LLANTA.find(e => e.k === k)?.n || k || ''

export interface FilaLlanta { posicion: string; estado: string; labrado_mm?: string | number | null; marca?: string | null; serie?: string | null; observacion?: string | null; accion?: string; ot_repuesto_id?: string | null }
export interface Eje { n: number; doble: boolean; posiciones: string[] }

/**
 * Posiciones según la configuración de ejes: el eje 1 (direccional) es simple;
 * los demás son dobles mientras alcancen las llantas (ej. 3 ejes / 10 llantas → 2 + 4 + 4).
 */
export function ejesDe(numeroEjes = 2, numeroLlantas = 6): Eje[] {
  const ejes: Eje[] = []
  let dobles = Math.max(0, Math.min(numeroEjes - 1, Math.round((numeroLlantas - 2 * numeroEjes) / 2)))
  for (let n = 1; n <= numeroEjes; n++) {
    const doble = n > 1 && dobles-- > 0
    ejes.push({ n, doble, posiciones: doble ? [`E${n}-IE`, `E${n}-II`, `E${n}-DI`, `E${n}-DE`] : [`E${n}-I`, `E${n}-D`] })
  }
  return ejes
}
export const REPUESTOS = ['R1']
export const todasLasPosiciones = (ejes: Eje[]) => [...ejes.flatMap(e => e.posiciones), ...REPUESTOS]

const LADO: Record<string, string> = { I: 'izquierda', D: 'derecha', IE: 'izquierda exterior', II: 'izquierda interior', DI: 'derecha interior', DE: 'derecha exterior' }
export function nombrePosicion(p: string) {
  if (/^R\d/.test(p)) return `Emergencia ${p.slice(1)}`
  const m = p.match(/^E(\d+)-(\w+)$/)
  return m ? `Eje ${m[1]} ${LADO[m[2]] || m[2]}` : p
}
