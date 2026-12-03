// Avisos (047): la campanita del encabezado y los avisos al celular (Web Push).
// Los avisos los crea la base de datos sola (compras por aprobar, proveedor cotizó, chat privado, OT a calidad…).
import { useCallback, useEffect, useState } from 'react'
import { supabase } from './supabase'

export interface AvisoSistema {
  id: string; tipo: string; titulo: string; texto: string | null; enlace: string | null
  veces: number; creado_en: string; actualizado_en: string | null; leida_en: string | null
}

export async function leerAvisos(limite = 30): Promise<{ sin_leer: number; avisos: AvisoSistema[] }> {
  const { data, error } = await supabase.rpc('mis_avisos', { p_limite: limite })
  if (error) throw error
  return (data || { sin_leer: 0, avisos: [] }) as { sin_leer: number; avisos: AvisoSistema[] }
}

/** Marca leídos: unos avisos, los de una pantalla (enlace) o todos (sin nada). */
export async function marcarLeidos(ids?: string[] | null, enlace?: string | null) {
  const { error } = await supabase.rpc('marcar_avisos_leidos', { p_ids: ids?.length ? ids : null, p_enlace: enlace || null })
  if (error) throw error
}

/** Lista de avisos; se revisa cada minuto y al volver a la ventana. */
export function useAvisos(activo: boolean) {
  const [datos, setDatos] = useState<{ sin_leer: number; avisos: AvisoSistema[] }>({ sin_leer: 0, avisos: [] })
  const revisar = useCallback(() => { leerAvisos().then(setDatos).catch(() => undefined) }, [])
  useEffect(() => {
    if (!activo) return
    revisar()
    const t = window.setInterval(revisar, 60000)
    const alVolver = () => { if (document.visibilityState === 'visible') revisar() }
    document.addEventListener('visibilitychange', alVolver)
    window.addEventListener('chat-leido', revisar)
    return () => { window.clearInterval(t); document.removeEventListener('visibilitychange', alVolver); window.removeEventListener('chat-leido', revisar) }
  }, [activo, revisar])
  return { ...datos, revisar }
}

// ------------------------------------------------------------------ Avisos al celular
export type EstadoCelular = 'no_soportado' | 'iphone_instalar' | 'sin_configurar' | 'bloqueado' | 'activo' | 'inactivo'

const esIphone = () => /iphone|ipad|ipod/i.test(navigator.userAgent)
const instalada = () => window.matchMedia?.('(display-mode: standalone)').matches || (navigator as any).standalone === true

async function clavePublica(): Promise<string | null> {
  try { const r = await fetch('/api/avisos'); if (!r.ok) return null; return (await r.json()).publica || null } catch { return null }
}
const deB64u = (s: string) => { const t = s.replace(/-/g, '+').replace(/_/g, '/'); const b = atob(t + '='.repeat((4 - (t.length % 4)) % 4)); return Uint8Array.from(b, c => c.charCodeAt(0)) }
const aB64u = (b: ArrayBuffer | null) => b ? btoa(String.fromCharCode(...new Uint8Array(b))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '') : ''

async function registro() {
  if (!('serviceWorker' in navigator)) return null
  return (await navigator.serviceWorker.getRegistration()) || null
}

export async function estadoCelular(): Promise<EstadoCelular> {
  if (esIphone() && !instalada()) return 'iphone_instalar'
  if (!('Notification' in window) || !('PushManager' in window) || !('serviceWorker' in navigator)) return 'no_soportado'
  if (Notification.permission === 'denied') return 'bloqueado'
  const reg = await registro()
  const sus = await reg?.pushManager.getSubscription()
  if (sus && Notification.permission === 'granted') return 'activo'
  return (await clavePublica()) ? 'inactivo' : 'sin_configurar'
}

/** Pide permiso y registra este equipo para recibir avisos. */
export async function activarCelular(): Promise<EstadoCelular> {
  const publica = await clavePublica()
  if (!publica) return 'sin_configurar'
  const permiso = await Notification.requestPermission()
  if (permiso !== 'granted') return permiso === 'denied' ? 'bloqueado' : 'inactivo'
  const reg = (await registro()) || (await navigator.serviceWorker.ready)
  const sus = (await reg.pushManager.getSubscription()) || (await reg.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: deB64u(publica) }))
  const { error } = await supabase.rpc('guardar_equipo_avisos', {
    p_endpoint: sus.endpoint, p_p256dh: aB64u(sus.getKey('p256dh')), p_auth: aB64u(sus.getKey('auth')),
    p_equipo: `${esIphone() ? 'iPhone/iPad' : /android/i.test(navigator.userAgent) ? 'Android' : 'Computadora'} · ${navigator.userAgent.slice(0, 120)}`
  })
  if (error) throw error
  return 'activo'
}

export async function desactivarCelular() {
  const sus = await (await registro())?.pushManager.getSubscription()
  if (!sus) return
  await supabase.rpc('quitar_equipo_avisos', { p_endpoint: sus.endpoint })
  await sus.unsubscribe()
}

// ------------------------------------------------------------------ Claves VAPID (solo el maestro, una vez)
/** Genera en este navegador el par de claves para los avisos al celular (no sale del equipo). */
export async function generarClavesAvisos() {
  const par = await crypto.subtle.generateKey({ name: 'ECDSA', namedCurve: 'P-256' }, true, ['sign', 'verify'])
  const jwk = await crypto.subtle.exportKey('jwk', par.privateKey)
  const publica = aB64u(new Uint8Array([4, ...deB64u(jwk.x!), ...deB64u(jwk.y!)]).buffer)
  return { publica, privada: jwk.d! }
}
