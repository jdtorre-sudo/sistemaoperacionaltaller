// Personitas (102): cada persona del taller como una figura con su foto (o una silueta) y un anillo de color
// que dice su estado: verde, amarillo, rojo, azul o gris. Se usa en el estado de los técnicos, en producción
// por técnico y en las pantallas de personal, en vez de listados largos.
import { useEffect, useRef, useState, type ReactNode } from 'react'
import { supabase } from '../lib/supabase'
import { subirFoto, urlFoto } from '../lib/fotos'
import { useToast } from './ui'

export type ColorPersona = 'verde' | 'amarillo' | 'rojo' | 'azul' | 'gris' | 'naranja' | 'violeta'
export const COLOR_PERSONA: Record<ColorPersona, { anillo: string; fondo: string; texto: string; chip: string }> = {
  verde: { anillo: '#16a34a', fondo: '#dcfce7', texto: '#166534', chip: 'bg-green-600 text-white border-green-700' },
  amarillo: { anillo: '#eab308', fondo: '#fef9c3', texto: '#854d0e', chip: 'bg-yellow-400 text-slate-900 border-yellow-500' },
  rojo: { anillo: '#dc2626', fondo: '#fee2e2', texto: '#991b1b', chip: 'bg-red-600 text-white border-red-700' },
  azul: { anillo: '#2563eb', fondo: '#dbeafe', texto: '#1e3a8a', chip: 'bg-blue-600 text-white border-blue-700' },
  naranja: { anillo: '#f97316', fondo: '#ffedd5', texto: '#9a3412', chip: 'bg-orange-500 text-white border-orange-600' },
  violeta: { anillo: '#7c3aed', fondo: '#ede9fe', texto: '#5b21b6', chip: 'bg-violet-600 text-white border-violet-700' },
  gris: { anillo: '#94a3b8', fondo: '#f1f5f9', texto: '#475569', chip: 'bg-slate-400 text-white border-slate-500' },
}

/** Nombre corto para debajo de la personita: primer nombre y primer apellido. */
export const nombreCorto = (n: string) => { const p = String(n || '').trim().split(/\s+/); return p.length >= 3 ? `${p[0]} ${p[2]}` : p.join(' ') }

/** Fotos de perfil de varias personas a la vez (la última foto «perfil» de cada una). */
export function useFotosPerfil(ids: string[]) {
  const [fotos, setFotos] = useState<Record<string, string>>({})
  const clave = [...ids].sort().join(',')
  const [vuelta, setVuelta] = useState(0)
  useEffect(() => {
    if (!ids.length) return
    supabase.from('archivos').select('ruta, registro_origen_id, creado_en').eq('tipo', 'foto').eq('tabla_origen', 'tecnicos').eq('categoria', 'perfil')
      .eq('anulado', false).in('registro_origen_id', ids).order('creado_en').then(r => {
        const m: Record<string, string> = {}
        for (const f of (r.data || []) as { ruta: string; registro_origen_id: string }[]) m[f.registro_origen_id] = f.ruta
        setFotos(m)
      })
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [clave, vuelta])
  return { fotos, recargar: () => setVuelta(x => x + 1) }
}

/** Cara de la persona: su foto o, si no hay, una silueta del color de su estado. */
export function Cara({ foto, color, tam = 64, iniciales }: { foto?: string | null; color: ColorPersona; tam?: number; iniciales?: string }) {
  const c = COLOR_PERSONA[color]
  const [url, setUrl] = useState<string | null>(null)
  useEffect(() => { setUrl(null); if (foto) urlFoto(foto).then(setUrl).catch(() => setUrl(null)) }, [foto])
  return (
    <div className="rounded-full overflow-hidden flex items-center justify-center shrink-0" style={{ width: tam, height: tam, boxShadow: `0 0 0 4px ${c.anillo}`, background: c.fondo }}>
      {url ? <img src={url} alt="" className="w-full h-full object-cover" /> : (
        <svg viewBox="0 0 64 64" className="w-full h-full" aria-hidden>
          <circle cx="32" cy="24" r="12" fill={c.anillo} />
          <path d="M10 62 C10 44 20 38 32 38 C44 38 54 44 54 62 Z" fill={c.anillo} />
          {iniciales && <text x="32" y="25" textAnchor="middle" dominantBaseline="central" fontSize="10" fontWeight="900" fill="#fff" fontFamily="system-ui, sans-serif">{iniciales}</text>}
        </svg>)}
    </div>
  )
}

/** Una personita con su nombre, código, una línea de detalle y una insignia (ej. el %). */
export function Personita({ nombre, codigo, foto, color, detalle, insignia, onClick, marcada, dato, children }: {
  nombre: string; codigo?: string | null; foto?: string | null; color: ColorPersona; detalle?: ReactNode; insignia?: ReactNode
  onClick?: () => void; marcada?: boolean; dato?: string; children?: ReactNode
}) {
  const c = COLOR_PERSONA[color]
  const ini = String(nombre || '').split(/\s+/).filter(Boolean).slice(0, 2).map(x => x[0]).join('').toUpperCase()
  const cuerpo = <>
    <div className="relative">
      <Cara foto={foto} color={color} iniciales={ini} />
      {insignia != null && <span className="absolute -bottom-2 left-1/2 -translate-x-1/2 px-1.5 py-0.5 rounded-full text-[10px] font-black whitespace-nowrap border-2 border-white" style={{ background: c.anillo, color: color === 'amarillo' ? '#1e293b' : '#fff' }}>{insignia}</span>}
    </div>
    <div className="mt-3 text-center leading-tight w-full">
      {codigo && <div className="text-[10px] font-black text-slate-400">{codigo}</div>}
      <div className="text-[11px] font-extrabold text-slate-800 truncate" title={nombre}>{nombreCorto(nombre)}</div>
      {detalle && <div className="text-[10px] mt-0.5 font-bold truncate" style={{ color: c.texto }}>{detalle}</div>}
    </div>
    {children}
  </>
  const clase = 'flex flex-col items-center p-2 pt-3 rounded-2xl border-2 bg-white transition w-full ' + (marcada ? 'border-industrial-navy shadow-md' : 'border-transparent hover:border-slate-200 hover:shadow-sm')
  return onClick ? <button type="button" data-personita={codigo || nombre} data-color={color} className={clase} onClick={onClick}>{cuerpo}</button>
    : <div data-personita={codigo || nombre} data-color={color} className={clase}>{cuerpo}</div>
}

/** Rejilla de personitas (se acomoda sola al ancho de la pantalla). */
export const RejillaPersonas = ({ children, vacio }: { children: ReactNode; vacio?: string }) => (
  <div className="grid grid-cols-3 sm:grid-cols-5 md:grid-cols-6 lg:grid-cols-8 xl:grid-cols-10 gap-2" data-rejilla-personas>
    {children}
    {vacio && <p className="col-span-full text-xs text-slate-400 text-center py-6">{vacio}</p>}
  </div>
)

/** Leyenda de colores. */
export const Leyenda = ({ items }: { items: [ColorPersona, string][] }) => (
  <div className="flex flex-wrap gap-3 text-[11px] text-slate-600">{items.map(([c, t]) => <span key={c} className="flex items-center gap-1"><span className="w-3 h-3 rounded-full" style={{ background: COLOR_PERSONA[c].anillo }} />{t}</span>)}</div>
)

/** Semáforo de producción: verde desde el parámetro verde, amarillo desde el amarillo; debajo rojo; sin dato gris. */
export function colorSemaforo(pct: number | null | undefined, config: Record<string, string>): ColorPersona {
  if (pct == null || Number.isNaN(Number(pct))) return 'gris'
  const v = Number(config.semaforo_utilizacion_verde || 85), a = Number(config.semaforo_utilizacion_amarillo || 70)
  return Number(pct) >= v ? 'verde' : Number(pct) >= a ? 'amarillo' : 'rojo'
}

/** Botón para poner o cambiar la foto de una persona (queda en «archivos», categoría perfil). */
export function BotonFotoPerfil({ persona, onListo }: { persona: { id: string; codigo?: string | null }; onListo: () => void }) {
  const toast = useToast()
  const input = useRef<HTMLInputElement>(null)
  const [subiendo, setSubiendo] = useState(false)
  return <>
    <button type="button" className="btn-gris !py-1 text-xs" disabled={subiendo} data-cambiar-foto onClick={() => input.current?.click()}>
      <i className={`fa-solid ${subiendo ? 'fa-spinner fa-spin' : 'fa-camera'}`} />{subiendo ? 'Subiendo…' : 'Poner o cambiar foto'}</button>
    <input ref={input} type="file" accept="image/*" capture="user" className="hidden" onChange={async e => {
      const f = e.target.files?.[0]; e.target.value = ''
      if (!f) return
      setSubiendo(true)
      try { await subirFoto(f, { carpeta: persona.codigo || 'personal', categoria: 'perfil', tabla: 'tecnicos', registro: persona.id, modulo: 'personal' }); toast('Foto guardada'); onListo() }
      catch (x) { toast('No se pudo subir la foto', (x as Error).message, 'alerta') } finally { setSubiendo(false) }
    }} />
  </>
}
