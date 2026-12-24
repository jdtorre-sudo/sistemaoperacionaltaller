import { createClient } from '@supabase/supabase-js'

const url = import.meta.env.VITE_SUPABASE_URL as string
const clave = import.meta.env.VITE_SUPABASE_ANON_KEY as string

export const configurado = Boolean(url && clave)

export const supabase = createClient(url || 'https://sin-configurar.supabase.co', clave || 'sin-clave', {
  auth: { persistSession: true, autoRefreshToken: true }
})

/** Convierte errores técnicos en mensajes claros en español. */
export function mensajeError(e: unknown): string {
  const m = (e as { message?: string })?.message || String(e)
  if (/Failed to fetch|NetworkError|Load failed/i.test(m)) return 'Sin conexión a internet. Intente de nuevo cuando haya señal.'
  if (/Invalid login credentials/i.test(m)) return 'Usuario o contraseña incorrectos.'
  if (/row-level security/i.test(m)) return 'Su usuario no tiene permiso para esta acción.'
  if (/duplicate key.*codigo/i.test(m)) return 'Ya existe un registro con ese código.'
  if (/duplicate key.*placa/i.test(m)) return 'Ya existe un vehículo con esa placa.'
  if (/duplicate key.*cedula/i.test(m)) return 'Ya existe un registro con esa cédula.'
  if (/duplicate key/i.test(m)) return 'Ese registro ya existe.'
  const nulo = /null value in column "(\w+)"/.exec(m)
  if (nulo) return `Falta llenar un campo obligatorio (${nulo[1].replace(/_/g, ' ')}).`
  if (/Could not find the function|schema cache/i.test(m)) return 'La base de datos no está actualizada. El administrador debe ejecutar el último archivo SQL (ver LEEME).'
  if (/JWT expired/i.test(m)) return 'La sesión expiró. Vuelva a ingresar.'
  return m
}

/** Lanza una excepción si la respuesta de Supabase trae error. */
export function ok<T>(r: { data: T; error: unknown }): T {
  if (r.error) throw new Error(mensajeError(r.error))
  return r.data
}

/** Lee todas las filas de una tabla en páginas de 1000. */
export async function leerTodo<T = Record<string, unknown>>(tabla: string, orden = 'id'): Promise<T[]> {
  return leerPaginas<T>(c => supabase.from(tabla).select('*', c).order(orden))
}

/**
 * Lee una consulta completa en páginas de 1000 pidiendo TODAS las páginas a la vez (104): la primera trae
 * cuántas filas hay y el resto se pide junto, en vez de esperar una página tras otra.
 * `armar` recibe las opciones de conteo y devuelve la consulta ya filtrada y ordenada (sin .range).
 */
// eslint-disable-next-line @typescript-eslint/no-explicit-any
export async function leerPaginas<T = Record<string, unknown>>(armar: (c?: { count: 'exact' }) => any, tam = 1000): Promise<T[]> {
  const primera = await armar({ count: 'exact' }).range(0, tam - 1)
  const filas = [...(ok(primera) as T[])]
  if (filas.length < tam) return filas
  const total: number | null = primera.count
  if (total == null) { // sin conteo: como antes, una página tras otra
    for (let d = tam; ; d += tam) { const r = ok(await armar().range(d, d + tam - 1)) as T[]; filas.push(...r); if (r.length < tam) return filas }
  }
  const desdes: number[] = []; for (let d = tam; d < total; d += tam) desdes.push(d)
  const resto = await Promise.all(desdes.map(d => armar().range(d, d + tam - 1).then((r: { data: T[]; error: unknown }) => ok(r))))
  for (const r of resto) filas.push(...r)
  return filas
}
