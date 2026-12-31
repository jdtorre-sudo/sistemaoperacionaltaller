// 133: catálogo de trabajos (tempario) activo, leído una sola vez. Lo usan «Agregar trabajo» y «Cambiar trabajo» en la OT.
import { supabase, ok } from './supabase'
import type { Elemento, Intervencion, Sistema } from './tipos'

export interface Catalogo { sistemas: Sistema[]; elementos: Elemento[]; intervenciones: Intervencion[] }
let memoria: Catalogo | null = null

export async function leerCatalogo(): Promise<Catalogo> {
  if (memoria) return memoria
  const sistemas = ok(await supabase.from('sistemas').select('*').eq('activo', true).order('orden').order('nombre')) as Sistema[]
  const ids = sistemas.map(s => s.id)
  const [el, iv] = await Promise.all([
    supabase.from('elementos').select('*').in('sistema_id', ids).eq('activo', true).order('orden').order('nombre'),
    supabase.from('intervenciones').select('*').in('sistema_id', ids).eq('activo', true).order('orden').order('nombre')
  ])
  memoria = { sistemas, elementos: ok(el) as Elemento[], intervenciones: ok(iv) as Intervencion[] }
  return memoria
}

