import { createContext, useContext, useEffect, useState, type ReactNode } from 'react'
import { get, set, del } from 'idb-keyval'
import type { Session } from '@supabase/supabase-js'
import { supabase, mensajeError } from './supabase'
import type { Permiso, Rol, Usuario } from './tipos'

interface Sesion {
  cargando: boolean
  sesion: Session | null
  perfil: Usuario | null
  ingresar: (usuario: string, clave: string) => Promise<void>
  salir: () => Promise<void>
  /** ¿Tiene uno de estos roles? El maestro siempre puede. */
  puede: (...roles: Rol[]) => boolean
  /** ¿Tiene este permiso? Misma regla que tiene_permiso() en la base de datos. */
  tiene: (p: Permiso) => boolean
  esMaestro: boolean
}

/** Permisos que trae cada rol (igual que la función tiene_permiso de la base). */
const POR_ROL: Record<Rol, Permiso[]> = {
  maestro: [], supervisor: ['operar_ot', 'gestion_personal', 'actas'], bodega: ['bodega'], tecnico: [], compras: ['compras'], controlista: ['actas'], proveedor: [], lider_taller: ['operar_ot'],
  gerente: ['operar_ot', 'gestion_personal', 'actas', 'ver_costos', 'aprobar_cambios_bodega', 'ventas', 'cartera', 'bodega', 'bodega_soldadura', 'compras', 'montacargas', 'lineas_ot', 'rrhh'], ventas: ['ventas', 'lineas_ot'], coordinador_flota: [],
  operador_montacargas: [], supervisor_montacargas: [], jefe_montacargas: ['operar_ot', 'montacargas'], analista: [], solumar: [], bodega_soldadura: ['bodega_soldadura'], rrhh: ['rrhh']
}
export function tienePermiso(u: Usuario | null, p: Permiso): boolean {
  if (!u || !u.activo) return false
  if (u.rol === 'maestro') return true
  return POR_ROL[u.rol]?.includes(p) || (u.permisos_extra || []).includes(p as never)
}

const Ctx = createContext<Sesion>(null as unknown as Sesion)
export const useSesion = () => useContext(Ctx)

/** Permite ingresar con "usuario" (sin @): se completa con el dominio interno. */
export const DOMINIO_INTERNO = 'taller.local'
export const correoDeUsuario = (u: string) => (u.includes('@') ? u.trim().toLowerCase() : `${u.trim().toLowerCase()}@${DOMINIO_INTERNO}`)

/** 128: deja constancia del ingreso (con clave, o al volver a abrir el sistema). Si falla, no molesta. */
function dispositivo(): string {
  const ua = navigator.userAgent
  const so = /Android/i.test(ua) ? 'Android' : /iPhone|iPad/i.test(ua) ? 'iPhone/iPad' : /Windows/i.test(ua) ? 'Windows' : /Mac OS/i.test(ua) ? 'Mac' : /Linux/i.test(ua) ? 'Linux' : 'Otro'
  const nav = /Edg\//.test(ua) ? 'Edge' : /Chrome\//.test(ua) ? 'Chrome' : /Firefox\//.test(ua) ? 'Firefox' : /Safari\//.test(ua) ? 'Safari' : ''
  return `${/Mobi/i.test(ua) ? 'Celular' : 'Computadora'} · ${so}${nav ? ' · ' + nav : ''}`
}
export const registrarIngreso = (tipo: 'clave' | 'reanudo') => { if (navigator.onLine) void supabase.rpc('registrar_ingreso', { p_tipo: tipo, p_dispositivo: dispositivo() }).then(() => undefined, () => undefined) }

export function ProveedorSesion({ children }: { children: ReactNode }) {
  const [cargando, setCargando] = useState(true)
  const [sesion, setSesion] = useState<Session | null>(null)
  const [perfil, setPerfil] = useState<Usuario | null>(null)

  async function cargarPerfil(s: Session | null) {
    if (!s) { setPerfil(null); return }
    const r = await supabase.from('usuarios').select('*').eq('id', s.user.id).maybeSingle()
    if (r.data) {
      const u = r.data as Usuario
      // El técnico de fricción ve su taller (no las OT)
      if (u.rol === 'tecnico') { const f = await supabase.rpc('es_tecnico_friccion'); u.friccion = f.data === true }
      setPerfil(u); await set('perfil', u).catch(() => undefined)
    }
    else {
      const guardado = await get<Usuario>('perfil').catch(() => undefined)
      setPerfil(guardado && guardado.id === s.user.id ? guardado : null)
    }
  }

  useEffect(() => {
    supabase.auth.getSession().then(async ({ data }) => {
      setSesion(data.session); await cargarPerfil(data.session); setCargando(false)
      if (data.session) registrarIngreso('reanudo')
    })
    // cada 30 minutos con el sistema abierto se actualiza «visto por última vez»
    const reloj = setInterval(() => { void supabase.auth.getSession().then(({ data }) => { if (data.session && document.visibilityState === 'visible') registrarIngreso('reanudo') }) }, 30 * 60 * 1000)
    const { data } = supabase.auth.onAuthStateChange((_e, s) => {
      setSesion(s)
      if (_e === 'SIGNED_IN' || _e === 'SIGNED_OUT') cargarPerfil(s)
    })
    return () => { data.subscription.unsubscribe(); clearInterval(reloj) }
  }, [])

  const valor: Sesion = {
    cargando, sesion, perfil,
    async ingresar(usuario, clave) {
      const r = await supabase.auth.signInWithPassword({ email: correoDeUsuario(usuario), password: clave })
      if (r.error) throw new Error(mensajeError(r.error))
      registrarIngreso('clave')
    },
    async salir() {
      await supabase.auth.signOut().catch(() => undefined)
      await del('perfil').catch(() => undefined)
      setPerfil(null)
    },
    puede: (...roles) => !!perfil && perfil.activo && (perfil.rol === 'maestro' || roles.includes(perfil.rol)),
    tiene: p => tienePermiso(perfil, p),
    esMaestro: !!perfil && perfil.activo && perfil.rol === 'maestro'
  }
  return <Ctx.Provider value={valor}>{children}</Ctx.Provider>
}
