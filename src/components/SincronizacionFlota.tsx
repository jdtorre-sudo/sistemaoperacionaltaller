/* eslint-disable @typescript-eslint/no-explicit-any */
// Sincronización con el sistema de flota de la empresa: última corrida, resumen y carga manual del archivo de la API.
import { useEffect, useRef, useState } from 'react'
import { supabase } from '../lib/supabase'
import { rpc } from '../lib/personal'
import { sincronizarSid } from '../lib/sid'
import { useSesion } from '../lib/sesion'
import { fechaHora } from '../lib/formato'
import { Pildora, useToast } from './ui'

/** Enlace de WhatsApp: usa el número con código de país; si no hay, convierte 09XXXXXXXX → 5939XXXXXXXX. */
export function enlaceWhatsApp(telefono?: string | null, wa?: string | null) {
  const n = String(wa || telefono || '').replace(/\D/g, '')
  if (!n) return null
  return `https://wa.me/${n.startsWith('0') ? '593' + n.slice(1) : n}`
}
export function BotonWhatsApp({ telefono, wa, texto }: { telefono?: string | null; wa?: string | null; texto?: string }) {
  const url = enlaceWhatsApp(telefono, wa)
  if (!url) return null
  return <a href={url} target="_blank" rel="noreferrer" className="inline-flex items-center gap-1 text-emerald-700 hover:underline font-bold" title="Escribir por WhatsApp" data-whatsapp>
    <i className="fa-brands fa-whatsapp text-base" />{texto}</a>
}

export default function SincronizacionFlota({ onListo }: { onListo?: () => void }) {
  const { perfil } = useSesion()
  const toast = useToast()
  const [lista, setLista] = useState<any[] | null>(null)
  const [ocupado, setOcupado] = useState(false)
  const [pc, setPc] = useState<any>(null)
  const [esperando, setEsperando] = useState(false)
  const reloj = useRef<number>()
  const cargar = () => { void supabase.from('flota_sincronizaciones').select('*').order('creado_en', { ascending: false }).limit(5).then(r => setLista((r.data || []) as any[])) }
  const leerPc = () => { rpc('estado_sincronizacion_pc', {}).then(setPc).catch(() => setPc(null)) }
  useEffect(() => { cargar(); leerPc(); return () => window.clearInterval(reloj.current) }, [])
  if (!lista) return null
  const u = lista[0]
  // La PC pregunta cada minuto: si preguntó hace menos de 3 minutos, está prendida
  const pcConectada = pc?.ultima_consulta && Date.now() - new Date(pc.ultima_consulta).getTime() < 3 * 60000
  // 074: Cloudflare trae la flota por internet; si lo hizo en los últimos 30 minutos, la PC ya no hace falta
  const nubeOk = pc?.nube_ultimo_ok && Date.now() - new Date(pc.nube_ultimo_ok).getTime() < 30 * 60000
  const nubeError = pc?.nube_ultimo_error && (!pc.nube_ultimo_ok || new Date(pc.nube_ultimo_error_en) > new Date(pc.nube_ultimo_ok))

  /** Deja un pedido y pide a Cloudflare que traiga la flota ya (074); si no puede, la PC lo ve en menos de 1 minuto. */
  async function sincronizarAhora() {
    try { await rpc('pedir_sincronizacion_flota', {}) } catch (e) { toast('No se pudo pedir', (e as Error).message, 'alerta'); return }
    toast('Sincronizando', 'Trayendo las unidades del sistema de flota. Espere aquí.')
    void sincronizarSid({ forzarFlota: true })
    setEsperando(true)
    const desde = Date.now(), antes = u?.id
    window.clearInterval(reloj.current)
    reloj.current = window.setInterval(async () => {
      const r = await supabase.from('flota_sincronizaciones').select('*').order('creado_en', { ascending: false }).limit(5)
      const nueva = (r.data || [])[0] as any
      if (nueva && nueva.id !== antes) {
        window.clearInterval(reloj.current); setEsperando(false); setLista(r.data as any[]); leerPc(); onListo?.()
        toast('Flota sincronizada', `${nueva.total} unidades · ${nueva.km_actualizados} km · ${nueva.cambios_chofer} cambios de chofer`)
      } else if (Date.now() - desde > 150000) {
        window.clearInterval(reloj.current); setEsperando(false); leerPc()
        toast('No llegaron los datos', 'Revise el recuadro: si dice un error de la API de unidades, avise a sistemas. Si usa la PC de la oficina, revise que esté prendida y con internet.', 'alerta')
      }
    }, 5000)
  }
  async function subir(f?: File) {
    if (!f) return
    setOcupado(true)
    try {
      const datos = JSON.parse(await f.text())
      const r = await rpc('sincronizar_flota', { p: datos, p_origen: 'archivo' }) as any
      toast('Flota sincronizada', `${r.total} unidades · ${r.nuevas} nuevas · ${r.km_actualizados} km · ${r.cambios_chofer} cambios de chofer`)
      cargar(); onListo?.()
    } catch (e) { toast('No se pudo sincronizar', (e as Error).message.includes('JSON') ? 'El archivo no es la respuesta de la API (JSON).' : (e as Error).message, 'alerta') }
    finally { setOcupado(false) }
  }
  return (
    <details className="tarjeta p-3 text-xs" data-sincronizacion-flota>
      <summary className="cursor-pointer flex flex-wrap items-center gap-2">
        <i className="fa-solid fa-rotate text-industrial-blue" /><b className="text-industrial-navy">Sistema de flota de la empresa</b>
        {u ? <><span className="text-slate-500">última sincronización {fechaHora(u.creado_en)}</span>
          <Pildora tipo="info">{u.total} unidades</Pildora>{u.nuevas > 0 && <Pildora tipo="ok">{u.nuevas} nuevas</Pildora>}{u.cambios_chofer > 0 && <Pildora tipo="alerta">{u.cambios_chofer} cambios de chofer</Pildora>}
          {u.no_vinieron > 0 && <Pildora tipo="mal">{u.no_vinieron} ya no vienen</Pildora>}</>
          : <span className="text-slate-400">todavía no se ha sincronizado</span>}
        <button type="button" className="btn-gris py-1 ml-auto" disabled={esperando} data-sincronizar-ahora
          onClick={e => { e.preventDefault(); e.stopPropagation(); void sincronizarAhora() }}>
          <i className={`fa-solid fa-rotate ${esperando ? 'fa-spin' : ''}`} />{esperando ? 'Sincronizando…' : 'Sincronizar ahora'}</button>
      </summary>
      <div className="mt-2 space-y-2">
        {pc && (nubeOk || nubeError) && <p data-estado-nube>{nubeOk
          ? <><Pildora tipo="ok">Por internet (sin PC)</Pildora> <span className="text-slate-500">última vez {fechaHora(pc.nube_ultimo_ok)}</span></>
          : <><Pildora tipo="mal">Error al traer por internet</Pildora> <span className="text-slate-500">{fechaHora(pc.nube_ultimo_error_en)}: {pc.nube_ultimo_error}</span></>}</p>}
        {pc && !nubeOk && <p data-estado-pc>{pcConectada
          ? <><Pildora tipo="ok">PC de la oficina conectada</Pildora> <span className="text-slate-500">revisó por última vez {fechaHora(pc.ultima_consulta)}</span></>
          : <><Pildora tipo="alerta">PC de la oficina sin conexión</Pildora> <span className="text-slate-500">{pc.ultima_consulta ? `última señal ${fechaHora(pc.ultima_consulta)}` : 'todavía no ha dado señal'} · fuera de 06:00 a 23:00 es normal</span></>}</p>}
        <p className="text-slate-500">Cada 5 minutos (6:00 a 23:00) se trae del sistema de flota (por internet desde los scripts 074 y 075; antes, la PC de la oficina): unidades nuevas, placas, datos, <b>kilometraje</b>, <b>chofer asignado</b> y su WhatsApp, y el <b>estado de flota</b> (informativo). El estado del taller (en taller, parada) lo sigue llevando el taller. Nada se borra. Con <b>Sincronizar ahora</b> no hay que esperar.</p>
        {u?.detalle?.nuevas?.length > 0 && <p><b>Nuevas:</b> {u.detalle.nuevas.join(', ')}</p>}
        {u?.detalle?.cambio_chofer?.length > 0 && <p><b>Cambio de chofer:</b> {u.detalle.cambio_chofer.join(', ')}</p>}
        {u?.detalle?.no_vinieron?.length > 0 && <p className="text-industrial-red"><b>Ya no vienen en el sistema de flota:</b> {u.detalle.no_vinieron.join(', ')} (revise si se vendieron o dieron de baja).</p>}
        <table className="w-full"><thead className="text-[10px] uppercase text-slate-400"><tr><th className="text-left">Fecha</th><th className="text-left">Origen</th><th className="text-right">Unidades</th><th className="text-right">Nuevas</th><th className="text-right">Km</th><th className="text-right">Chofer</th></tr></thead>
          <tbody>{lista.map(x => <tr key={x.id} className="border-t border-slate-100"><td className="py-1">{fechaHora(x.creado_en)}</td><td>{x.origen === 'archivo' ? 'Archivo' : x.origen === 'pc' ? 'PC de la oficina' : 'Por internet'}</td><td className="text-right">{x.total}</td><td className="text-right">{x.nuevas}</td><td className="text-right">{x.km_actualizados}</td><td className="text-right">{x.cambios_chofer}</td></tr>)}</tbody></table>
        {perfil?.rol === 'maestro' && <label className="btn-gris w-fit cursor-pointer"><i className={`fa-solid ${ocupado ? 'fa-spinner fa-spin' : 'fa-file-arrow-up'}`} />Cargar a mano el archivo de la API (.json)
          <input type="file" accept=".json,.txt,application/json" className="hidden" aria-label="Archivo de la API de flota" disabled={ocupado} onChange={e => { const f = e.target.files?.[0]; e.target.value = ''; void subir(f) }} /></label>}
        {perfil?.rol === 'maestro' && <ClavePc />}
      </div>
    </details>
  )
}

/** El maestro genera la clave que usa el programa de la PC de la oficina (se muestra una sola vez). */
function ClavePc() {
  const toast = useToast()
  const [est, setEst] = useState<any>(undefined)
  const [clave, setClave] = useState('')
  const leer = () => { rpc('estado_clave_flota_pc', {}).then(setEst).catch(() => setEst(null)) }
  useEffect(leer, [])
  async function generar() {
    if (est && !window.confirm('Se genera una clave nueva y la anterior deja de servir: tendrá que ponerla otra vez en la PC. ¿Seguir?')) return
    try { setClave(String(await rpc('generar_clave_flota_pc', {}))); leer() } catch (e) { toast('No se pudo', (e as Error).message, 'alerta') }
  }
  return (
    <div className="border-t border-slate-100 pt-2 space-y-1" data-clave-pc>
      <p><b className="text-industrial-navy">PC de la oficina</b> (sincroniza cada 10 minutos cuando el sistema de flota no deja entrar a GitHub):{' '}
        {est === undefined ? '…' : est ? <>clave creada el {fechaHora(est.creada_en)} · {est.ultima_vez ? <>último envío <b>{fechaHora(est.ultima_vez)}</b> ({est.usos} envíos)</> : 'todavía no ha enviado datos'}</> : 'sin clave todavía'}</p>
      {clave ? <div className="flex flex-wrap items-center gap-2 bg-amber-50 border border-amber-200 rounded-xl p-2">
          <span>Clave para la PC (cópiela ahora: no se vuelve a mostrar):</span>
          <input readOnly value={clave} aria-label="Clave de la PC" className="campo-texto !w-72 font-mono" onFocus={e => e.target.select()} />
          <button type="button" className="btn-gris" onClick={() => { void navigator.clipboard?.writeText(clave); toast('Clave copiada') }}><i className="fa-solid fa-copy" />Copiar</button></div>
        : <button type="button" className="btn-gris w-fit" onClick={() => void generar()}><i className="fa-solid fa-key" />{est ? 'Generar clave nueva para la PC' : 'Generar clave para la PC'}</button>}
    </div>
  )
}
