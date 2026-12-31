// Tablero "Costo de mantenimiento vs km" (048): el maestro; el analista de información solo lo consulta (086).
// El tablero es el mismo HTML que se usaba suelto (public/costo-km.html), con los mismos cálculos.
// Esta pantalla lo muestra y le da dónde leer y guardar los datos: la base (comprimidos, solo el maestro).
import { useEffect, useRef, useState } from 'react'
import { Link } from 'react-router-dom'
import * as XLSX from 'xlsx'
import { supabase } from '../lib/supabase'
import { fechaHora, hoyISO } from '../lib/formato'
import { useSesion } from '../lib/sesion'
import { Aviso, Campo, Modal, TituloSeccion, useToast } from '../components/ui'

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
  void pasarKmAlKardex(datos)
}

/** Misma regla que clave_movil() de la base: «DC001» y «DC1» son el mismo carro. */
const claveMovil = (p: string): string => {
  const partes = String(p || '').toUpperCase().trim().replace(/[^A-Z0-9-]/g, '').split(/-+/).filter(Boolean)
  if (!partes.length) return ''
  const m = partes[0].match(/^([A-Z]+)0*(\d+)$/)
  if (m && !/^[A-Z]{3}\d{3,4}$/.test(partes[0])) return m[1] + m[2]
  return partes.join('')
}

/** 129: completa el tablero con el recorrido diario que Hunter da solo (días terminados que el tablero no tiene).
 *  Los días que ya tienen km (del Excel de odómetro) no se tocan. Devuelve cuántos días agregó y el último. */
export async function sumarRecorridoHunter(datos: any): Promise<{ dias: number; ultimo: string | null }> {
  if (!datos || typeof datos !== 'object') return { dias: 0, ultimo: null }
  const { data, error } = await supabase.rpc('recorrido_para_tablero', { p_desde: null })
  if (error || !data) return { dias: 0, ultimo: null }
  const km: Record<string, Record<string, number>> = datos.km || (datos.km = {})
  // nombres que el tablero ya usa para cada carro (así no aparece el mismo carro con dos códigos)
  const nombre = new Map<string, string>()
  for (const dia of Object.values(km)) for (const k of Object.keys(dia || {})) { const c = claveMovil(k); if (c && !nombre.has(c)) nombre.set(c, k) }
  let dias = 0, ultimo: string | null = null
  for (const [fecha, porCarro] of Object.entries(data as Record<string, Record<string, number>>).sort()) {
    const ya = km[fecha]; if (ya && Object.values(ya).some(v => Number(v) > 0)) continue
    const dia: Record<string, number> = {}
    for (const [cod, v] of Object.entries(porCarro)) { const k = nombre.get(claveMovil(cod)) || cod; dia[k] = (dia[k] || 0) + Number(v) }
    if (!Object.keys(dia).length) continue
    km[fecha] = dia; dias++; ultimo = fecha
  }
  return { dias, ultimo }
}

/** 115: los km de Hunter del tablero ({"AAAA-MM-DD": {"DC001": km}}) pasan al Registro de componentes (recorrido_hunter).
 *  Se mandan los días que el registro todavía no tiene y los últimos 60 días del tablero (por si se volvieron a cargar).
 *  Si la base aún no tiene el 115, o falla, no molesta: el tablero se guarda igual. */
export async function pasarKmAlKardex(datos: unknown): Promise<number> {
  try {
    const km = (datos as any)?.km as Record<string, Record<string, number>> | undefined
    const dias = km ? Object.keys(km).filter(f => /^\d{4}-\d{2}-\d{2}$/.test(f)).sort() : []
    if (!dias.length) return 0
    const r = await supabase.rpc('fechas_recorrido_hunter'); if (r.error) return 0
    const ya = new Set(((r.data as string[]) || []).map(f => String(f).slice(0, 10)))
    const desde = dias[Math.max(0, dias.length - 60)]
    const mandar = dias.filter(f => !ya.has(f) || f >= desde)
    let n = 0
    for (let i = 0; i < mandar.length; i += 60) {
      const lote = Object.fromEntries(mandar.slice(i, i + 60).map(f => [f, km![f]]))
      const x = await supabase.rpc('cargar_recorrido_tablero', { p_dias: lote }); if (x.error) break
      n += Number((x.data as any)?.dias || 0)
    }
    return n
  } catch { return 0 }
}

/** Saca los datos de un HTML del tablero guardado con "Guardar HTML con datos" (o de un respaldo .json). */
/** Códigos de los artículos contables del kardex: lo único que el tablero cuenta como inventario (049). */
export async function codigosInventario(): Promise<string[]> {
  const { data, error } = await supabase.rpc('costo_km_codigos_inventario')
  if (error) throw error
  return (data as string[]) || []
}

const COLS_OC = ['Fecha', 'N° OC', 'Centro de costo', 'Código', 'Descripción', 'Proveedor', 'Partida', 'Monto', 'Comentario', 'Cantidad', 'Código proveedor', 'Descripción del ítem', 'Precio unitario', 'Usuario']
const COLS_S3 = ['Fecha', 'N° S3', 'Consumo (unidad / centro)', 'Código', 'Descripción', 'Costo total', 'Concepto', 'Cantidad']
const aFecha = (v: unknown) => { const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(String(v ?? '')); return m ? new Date(Date.UTC(+m[1], +m[2] - 1, +m[3])) : v }
/** Filas de OC y S3 del tablero entre dos fechas (AAAA-MM-DD, las dos incluidas). */
export function filasPeriodo(datos: any, desde: string, hasta: string) {
  const en = (x: unknown) => Array.isArray(x) && String(x[0] ?? '') >= desde && String(x[0] ?? '').slice(0, 10) <= hasta
  const ord = (a: any[], b: any[]) => String(a[0]).localeCompare(String(b[0])) || String(a[1]).localeCompare(String(b[1]))
  return { oc: ((datos?.oc || []) as any[][]).filter(en).sort(ord), s3: ((datos?.s3 || []) as any[][]).filter(en).sort(ord) }
}
/** Excel con una hoja de OC, una de S3 y un resumen. */
export function excelOcS3(datos: any, desde: string, hasta: string) {
  const { oc, s3 } = filasPeriodo(datos, desde, hasta)
  const num = (v: unknown) => Number(v) || 0
  const totOc = oc.reduce((a, x) => a + num(x[7]), 0), totS3 = s3.reduce((a, x) => a + num(x[5]), 0)
  const wb = XLSX.utils.book_new()
  const hoja = (cab: string[], filas: any[][]) => { const ws = XLSX.utils.aoa_to_sheet([cab, ...filas.map(x => cab.map((_, i) => i === 0 ? aFecha(x[i]) : x[i] ?? ''))], { cellDates: true, dateNF: 'dd/mm/yyyy' }); ws['!cols'] = cab.map(c => ({ wch: Math.max(10, c.length + 2) })); return ws }
  XLSX.utils.book_append_sheet(wb, XLSX.utils.aoa_to_sheet([['Reporte de OC y S3'], ['Desde', aFecha(desde)], ['Hasta', aFecha(hasta)], [], ['', 'Líneas', 'Total'],
    ['OC', oc.length, Math.round(totOc * 100) / 100], ['S3', s3.length, Math.round(totS3 * 100) / 100], [], ['Datos del tablero Costo de mantenimiento vs km.']], { cellDates: true, dateNF: 'dd/mm/yyyy' }), 'Resumen')
  XLSX.utils.book_append_sheet(wb, hoja(COLS_OC, oc), 'OC')
  XLSX.utils.book_append_sheet(wb, hoja(COLS_S3, s3), 'S3')
  XLSX.writeFile(wb, `OC_y_S3_${desde}_a_${hasta}.xlsx`)
  return { oc: oc.length, s3: s3.length }
}

function ModalReporte({ datos, onCerrar }: { datos: () => Promise<any>; onCerrar: () => void }) {
  const toast = useToast()
  const hoy = hoyISO()
  const [desde, setDesde] = useState(hoy.slice(0, 8) + '01'); const [hasta, setHasta] = useState(hoy)
  const [ocupado, setOcupado] = useState(false); const [error, setError] = useState('')
  async function descargar() {
    setError('')
    if (!desde || !hasta || desde > hasta) { setError('Revise las fechas: «Desde» debe ser antes de «Hasta».'); return }
    setOcupado(true)
    try {
      const d = await datos()
      if (!d) throw new Error('El tablero todavía no tiene datos.')
      const n = excelOcS3(d, desde, hasta)
      if (!n.oc && !n.s3) toast('Sin datos en esas fechas', 'El Excel salió vacío: no hay OC ni S3 cargados en ese período.', 'alerta')
      else { toast('Reporte descargado', `${n.oc} línea(s) de OC y ${n.s3} de S3`); onCerrar() }
    } catch (e) { setError((e as Error).message) } finally { setOcupado(false) }
  }
  return (
    <Modal titulo="Reporte de OC y S3" icono="fa-file-excel" onCerrar={onCerrar}
      pie={<><span className="flex-1" /><button type="button" className="btn-rojo" data-descargar-oc-s3 disabled={ocupado} onClick={() => void descargar()}><i className="fa-solid fa-download" />Descargar Excel</button></>}>
      <p className="text-xs text-slate-500">Elija el período. Se descarga un Excel con las <b>OC</b> y los <b>S3</b> que tiene cargados el tablero en esas fechas (una hoja cada uno, más un resumen con los totales).</p>
      <div className="grid grid-cols-2 gap-3">
        <Campo etiqueta="Desde"><input type="date" className="campo-texto" aria-label="Desde" value={desde} onChange={e => setDesde(e.target.value)} /></Campo>
        <Campo etiqueta="Hasta"><input type="date" className="campo-texto" aria-label="Hasta" value={hasta} onChange={e => setHasta(e.target.value)} /></Campo>
      </div>
      {error && <Aviso tipo="mal">{error}</Aviso>}
    </Modal>
  )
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
  const { perfil } = useSesion()
  const soloLectura = perfil?.rol !== 'maestro'
  const [reporte, setReporte] = useState(false)
  const ultimos = useRef<any>(null)
  const datosReporte = async () => { const r = await leerCostoKm(); ultimos.current = r?.datos || null; return ultimos.current }
  const [info, setInfo] = useState<{ en: string | null; por: string | null } | null | 'vacio'>(null)
  const [hunter, setHunter] = useState<{ dias: number; ultimo: string | null } | null>(null)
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
      leer: async () => { try { const r = await leerCostoKm(); setInfo(r ? { en: r.en, por: r.por } : 'vacio'); ultimos.current = r?.datos || null
          // 129: el recorrido diario de Hunter entra solo (y el maestro lo deja guardado)
          if (r?.datos) { const h = await sumarRecorridoHunter(r.datos).catch(() => ({ dias: 0, ultimo: null })); setHunter(h)
            if (h.dias > 0 && !soloLectura) { try { await guardarCostoKm(r.datos); setInfo({ en: new Date().toISOString(), por: 'recorrido de Hunter' }) } catch { /* se guarda en el próximo cambio */ } } }
          if (r?.datos && !soloLectura) { try { if (!sessionStorage.getItem('sot_km_tablero')) { sessionStorage.setItem('sot_km_tablero', '1'); void pasarKmAlKardex(r.datos) } } catch { /* */ } }
          return r?.datos || null } catch (e) { setError((e as Error).message); throw e } },
      guardar: async (d: unknown) => { if (soloLectura) throw new Error('Solo lectura'); await guardarCostoKm(d); setInfo({ en: new Date().toISOString(), por: 'usted' }) },
      codigosInventario,
      soloLectura
    }
    return () => { delete (window as any).costoKm }
  }, [soloLectura])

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
      {hunter && <span className={'text-[11px] ' + (grande ? 'text-emerald-300' : 'text-emerald-700')} data-recorrido-hunter title="Cada día terminado, el recorrido de cada carro llega solo desde Hunter. No hace falta subir el Excel de odómetro.">
        <i className="fa-solid fa-satellite-dish mr-1" />{hunter.dias ? `Hunter: ${hunter.dias} día${hunter.dias > 1 ? 's' : ''} de recorrido agregado${hunter.dias > 1 ? 's' : ''} solo${hunter.dias > 1 ? 's' : ''}` : 'Recorrido de Hunter al día'}</span>}
      <button type="button" className="btn-gris !py-1.5" data-reporte-oc-s3 onClick={() => setReporte(true)} title="Excel con las OC y S3 del período que elija"><i className="fa-solid fa-file-excel" />Reporte OC y S3</button>
      {!soloLectura && <button type="button" className="btn-gris !py-1.5" disabled={ocupado} onClick={() => archivo.current?.click()} title="Use el HTML que guardaba con “Guardar HTML con datos” o un respaldo .json">
        <i className="fa-solid fa-file-import" />Cargar datos desde un HTML</button>}
      <input ref={archivo} type="file" accept=".html,.htm,.json" className="hidden" aria-label="Archivo del tablero" onChange={e => void cargarArchivo(e.target.files?.[0])} />
      {grande && <button type="button" className="btn-gris !py-1.5" onClick={monitor} title="Ocupa todo el monitor, como una presentación (Esc para salir)"><i className="fa-solid fa-display" />Todo el monitor</button>}
      <button type="button" className={(grande ? 'btn-rojo' : 'btn-marino') + ' !py-1.5'} data-pantalla-completa={grande ? 'si' : 'no'} onClick={() => cambiarGrande(!grande)}>
        <i className={`fa-solid ${grande ? 'fa-compress' : 'fa-expand'}`} />{grande ? 'Salir de pantalla completa' : 'Pantalla completa'}</button>
    </span>)
  const avisos = <>
    {info === 'vacio' && soloLectura && <Aviso tipo="info">El tablero todavía no tiene datos: los carga el maestro.</Aviso>}
    {info === 'vacio' && !soloLectura && <Aviso tipo="info">El tablero todavía no tiene datos. Toque <b>Cargar datos desde un HTML</b> y elija el archivo <i>Costo_Mnto_vs_Km.html</i> que usaba (una sola vez). Desde ahí, lo que cargue o cambie en el tablero se guarda solo.</Aviso>}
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
      {reporte && <ModalReporte datos={datosReporte} onCerrar={() => setReporte(false)} />}
    </div>)

  return (
    <section className="space-y-3">
      <TituloSeccion icono="fa-chart-line" titulo="Costo de mantenimiento vs km" subtitulo={soloLectura ? 'Solo consulta: lo que cambie aquí no se guarda. Los datos los carga el maestro.' : 'El mismo tablero de siempre; los datos quedan guardados en el sistema (ya no hace falta guardar el HTML). El analista de información lo ve sin poder cambiarlo.'}>
        {botones}
      </TituloSeccion>
      {avisos}
      {tablero}
      {reporte && <ModalReporte datos={datosReporte} onCerrar={() => setReporte(false)} />}
    </section>
  )
}
