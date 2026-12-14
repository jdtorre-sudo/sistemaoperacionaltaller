// Filtros que viven en la dirección (URL) y botón “volver” que regresa a la pantalla exacta de donde se vino.
// Así, al entrar a una ficha (SC, OT, rescate, acta…) y regresar, la lista sigue en la misma pestaña y con la misma búsqueda.
import { useCallback, useMemo } from 'react'
import { useLocation, useNavigate, useSearchParams } from 'react-router-dom'

/** Como useState, pero el valor se guarda en la dirección (?clave=valor). Si es igual al inicial, no se escribe. */
export function useFiltroUrl(clave: string, inicial: string): [string, (v: string) => void] {
  const [params, setParams] = useSearchParams()
  const valor = params.get(clave) ?? inicial
  const poner = useCallback((v: string) => setParams(p => {
    const n = new URLSearchParams(p)
    if (v === inicial || v == null) n.delete(clave); else n.set(clave, v)
    return n
  }, { replace: true }), [clave, inicial, setParams])
  return [valor, poner]
}

type Valor = string | boolean
/** Igual que useFiltroUrl pero para un grupo de filtros (texto o sí/no). */
export function useFiltrosUrl<T extends Record<string, Valor>>(inicial: T): [T, (v: T) => void] {
  const [params, setParams] = useSearchParams()
  const clave = JSON.stringify(inicial)
  const valor = useMemo(() => {
    const o: Record<string, Valor> = { ...inicial }
    for (const k of Object.keys(inicial)) {
      const x = params.get(k)
      if (x != null) o[k] = typeof inicial[k] === 'boolean' ? x === '1' : x
    }
    return o as T
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [params, clave])
  const poner = useCallback((v: T) => setParams(p => {
    const n = new URLSearchParams(p)
    for (const k of Object.keys(inicial)) {
      const x = v[k]
      if (x === inicial[k] || x == null || x === '') n.delete(k)
      else n.set(k, typeof x === 'boolean' ? (x ? '1' : '0') : x)
    }
    return n
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, { replace: true }), [clave, setParams])
  return [valor, poner]
}

/** Regresa a la pantalla anterior (con su pestaña y filtros). Si se entró directo (enlace o aviso), va a `alterno`. */
export function useVolver(alterno: string) {
  const nav = useNavigate()
  const loc = useLocation()
  return useCallback(() => { if (loc.key !== 'default' && window.history.length > 1) nav(-1); else nav(alterno) }, [nav, loc.key, alterno])
}
