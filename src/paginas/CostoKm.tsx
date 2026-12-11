// Tablero "Costo de mantenimiento vs km" (048): solo el maestro.
// El tablero es el mismo HTML que se usaba suelto (public/costo-km.html), con los mismos cálculos.
// Esta pantalla lo muestra y le da dónde leer y guardar los datos: la base (comprimidos, solo el maestro).
import { useEffect, useRef, useState } from 'react'
import { Link } from 'react-router-dom'
import { supabase } from '../lib/supabase'
import { fechaHora } from '../lib/formato'
import { Aviso, TituloSeccion, useToast } from '../components/ui'

async function comprimir(texto: string): Promise<string> {
  const flujo = new Blob([texto]).stream().pipeThrough(new CompressionStream('gzip'))
  const blob = await new Response(flujo).blob()
  return await new Promise<string>((ok, mal) => { const r = new FileReader(); r.onload = () => ok(String(r.result).split(',')[1] || ''); r.onerror = () => mal(r.error); r.readAsDataURL(blob) })
}
async function descomprimir(b64: string): Promise<string> {
  const bytes = await (await fetch(`data:application/octet-stream;base64,${b64}`)).blob()
  return await new Response(bytes.stream().pipeThrough(new DecompressionStream('gzip'))).text()
}

export async function leerCostoKm(): Promise<{ datos: any; en: string | null; por: string | null } | null> {
  const { data, error } = await supabase.rpc('costo_km_leer')
  if (error) throw error
  if (!data) return null
  return { datos: JSON.parse(await descomprimir((data as any).datos_gz)), en: (data as any).actualizado_en, por: (data as any).actualizado_por }
}
export async function guardarCostoKm(datos: unknown) {
  const texto = JSON.stringify(datos)
  const { error } = await supabase.rpc('costo_km_guardar', { p_datos_gz: await comprimir(texto), p_bytes: texto.length })
  if (error) throw error
}

/** Saca los datos de un HTML del tablero guardado con "Guardar HTML con datos" (o de un respaldo .json). */
/** Códigos de los artículos contables del kardex: lo único que el tablero cuenta como inventario (049). */
export async function codigosInventario(): Promise<string[]> {
  const { data, error } = await supabase.rpc('costo_km_codigos_inventario')
  if (error) throw error
  return (data as string[]) || []
}

export function datosDeArchivo(texto: string): any {
  const m = /<script type="application\/json" id="db">([\s\S]*?)<\/script>/.exec(texto)
  const json = (m ? m[1] : texto).trim()
  if (!json || json.startsWith('/*')) throw new Error('Ese archivo no trae datos del tablero.')
  const d = JSON.parse(json)
  if (!d || typeof d !== 'object' || !('oc' in d || 'edad' in d || 'km' in d)) throw new Error('Ese archivo no parece del tablero de costo por km.')
  return d
}

export default function CostoKm() {
  const toast = useToast()
  const [info, setInfo] = useState<{ en: string | null; por: string | null } | null | 'vacio'>(null)
  const [error, setError] = useState('')
  const [clave, setClave] = useState(0)
  const [ocupado, setOcupado] = useState(false)
  const archivo = useRef<HTMLInputElement>(null)
  const caja = useRef<HTMLDivElement>(null)
  // Pantalla completa: el tablero ocupa toda la ventana (sin menú). Se recuerda la preferencia.
  const [grande, setGrande] = useState(() => { try { return localStorage.getItem('costo_km_grande') !== 'no' } catch { return true } })
  const cambiarGrande = (v: boolean) => { setGrande(v); try { localStorage.setItem('costo_km_grande', v ? 'si' : 'no') } catch { /* sin almacenamiento */ } }
  useEffect(() => {
    if (!grande) return
    const tecla = (e: KeyboardEvent) => { if (e.key === 'Escape' && !document.fullscreenElement) cambiarGrande(false) }
    document.addEventListener('keydown', tecla); document.body.style.overflow = 'hidden'
    return () => { document.removeEventListener('keydown', tecla); document.body.style.overflow = '' }
  }, [grande])
  const monitor = () => { if (document.fullscreenElement) void document.exitFullscreen(); else void caja.current?.requestFullscreen?.().catch(() => undefined) }

  useEffect(() => {
    // El tablero (en el iframe) llama a estas dos funciones de la página que lo contiene
    ;(window as any).costoKm = {
      leer: async () => { try { const r = await leerCostoKm(); setInfo(r ? { en: r.en, por: r.por } : 'vacio'); return r?.datos || null } catch (e) { setError((e as Error).message); throw e } },
      guardar: async (d: unknown) => { await guardarCostoKm(d); setInfo({ en: new Date().toISOString(), por: 'usted' }) },
      codigosInventario
    }
    return () => { delete (window as any).costoKm }
  }, [])

  const cargarArchivo = async (f?: File) => {
    if (!f) return
    setOcupado(true); setError('')
    try {
      const d = datosDeArchivo(await f.text())
      if (info && info !== 'vacio' && !confirm('Esto reemplaza los datos que hoy tiene el tablero por los del archivo. ¿Continuar?')) return
      await guardarCostoKm(d)
      toast('Datos cargados', 'El tablero ya muestra los datos del archivo.')
      setClave(k => k + 1)
    } catch (e) { setError((e as Error).message) } finally { setOcupado(false); if (archivo.current) archivo.current.value = '' }
  }

  const botones = (
    <span className="flex flex-wrap items-center gap-2">
      {info && info !== 'vacio' && <span className={'text-[11px] ' + (grande ? 'text-slate-300' : 'text-slate-500')} data-costo-km-guardado>Guardado: {fechaHora(info.en)}{info.por ? ` · ${info.por}` : ''}</span>}
      <button type="button" className="btn-gris !py-1.5" disabled={ocupado} onClick={() => archivo.current?.click()} title="Use el HTML que guardaba con “Guardar HTML con datos” o un respaldo .json">
        <i className="fa-solid fa-file-import" />Cargar datos desde un HTML</button>
      <input ref={archivo} type="file" accept=".html,.htm,.json" className="hidden" aria-label="Archivo del tablero" onChange={e => void cargarArchivo(e.target.files?.[0])} />
      {grande && <button type="button" className="btn-gris !py-1.5" onClick={monitor} title="Ocupa todo el monitor, como una presentación (Esc para salir)"><i className="fa-solid fa-display" />Todo el monitor</button>}
      <button type="button" className={(grande ? 'btn-rojo' : 'btn-marino') + ' !py-1.5'} data-pantalla-completa={grande ? 'si' : 'no'} onClick={() => cambiarGrande(!grande)}>
        <i className={`fa-solid ${grande ? 'fa-compress' : 'fa-expand'}`} />{grande ? 'Salir de pantalla completa' : 'Pantalla completa'}</button>
    </span>)
  const avisos = <>
    {info === 'vacio' && <Aviso tipo="info">El tablero todavía no tiene datos. Toque <b>Cargar datos desde un HTML</b> y elija el archivo <i>Costo_Mnto_vs_Km.html</i> que usaba (una sola vez). Desde ahí, lo que cargue o cambie en el tablero se guarda solo.</Aviso>}
    {error && <Aviso tipo="mal">{error}</Aviso>}
  </>
  const tablero = <iframe key={clave} src="/costo-km.html" title="Tablero de costo de mantenimiento vs km" data-costo-km className={'w-full bg-white ' + (grande ? 'flex-1 border-0' : 'rounded-2xl border border-slate-200')}
    style={grande ? undefined : { height: 'calc(100vh - 230px)', minHeight: 600 }} />

  if (grande) return (
    <div ref={caja} className="fixed inset-0 z-40 bg-white flex flex-col" data-costo-km-completo>
      <div className="bg-industrial-navy text-white px-4 py-2 flex flex-wrap items-center justify-between gap-2 shrink-0">
        <span className="flex items-center gap-3 font-bold text-sm"><Link to="/" className="text-slate-300 hover:text-white" title="Volver al menú"><i className="fa-solid fa-house" /></Link>
          <i className="fa-solid fa-chart-line text-industrial-red" />Costo de mantenimiento vs km</span>
        {botones}
      </div>
      {(info === 'vacio' || error) && <div className="p-3 shrink-0">{avisos}</div>}
      {tablero}
    </div>)

  return (
    <section className="space-y-3">
      <TituloSeccion icono="fa-chart-line" titulo="Costo de mantenimiento vs km" subtitulo="Solo el maestro. El mismo tablero de siempre; los datos quedan guardados en el sistema (ya no hace falta guardar el HTML).">
        {botones}
      </TituloSeccion>
      {avisos}
      {tablero}
    </section>
  )
}
