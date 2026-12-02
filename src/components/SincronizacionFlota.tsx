/* eslint-disable @typescript-eslint/no-explicit-any */
// Sincronización con el sistema de flota de la empresa: última corrida, resumen y carga manual del archivo de la API.
import { useEffect, useState } from 'react'
import { supabase } from '../lib/supabase'
import { rpc } from '../lib/personal'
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
  const cargar = () => { void supabase.from('flota_sincronizaciones').select('*').order('creado_en', { ascending: false }).limit(5).then(r => setLista((r.data || []) as any[])) }
  useEffect(cargar, [])
  if (!lista) return null
  const u = lista[0]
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
      </summary>
      <div className="mt-2 space-y-2">
        <p className="text-slate-500">Cada hora (6:00 a 22:00) una tarea automática trae del sistema de flota: unidades nuevas, placas, datos, <b>kilometraje</b>, <b>chofer asignado</b> y su WhatsApp, y el <b>estado de flota</b> (informativo). El estado del taller (en taller, parada) lo sigue llevando el taller. Nada se borra.</p>
        {u?.detalle?.nuevas?.length > 0 && <p><b>Nuevas:</b> {u.detalle.nuevas.join(', ')}</p>}
        {u?.detalle?.cambio_chofer?.length > 0 && <p><b>Cambio de chofer:</b> {u.detalle.cambio_chofer.join(', ')}</p>}
        {u?.detalle?.no_vinieron?.length > 0 && <p className="text-industrial-red"><b>Ya no vienen en el sistema de flota:</b> {u.detalle.no_vinieron.join(', ')} (revise si se vendieron o dieron de baja).</p>}
        <table className="w-full"><thead className="text-[10px] uppercase text-slate-400"><tr><th className="text-left">Fecha</th><th className="text-left">Origen</th><th className="text-right">Unidades</th><th className="text-right">Nuevas</th><th className="text-right">Km</th><th className="text-right">Chofer</th></tr></thead>
          <tbody>{lista.map(x => <tr key={x.id} className="border-t border-slate-100"><td className="py-1">{fechaHora(x.creado_en)}</td><td>{x.origen === 'archivo' ? 'Archivo' : 'Automática'}</td><td className="text-right">{x.total}</td><td className="text-right">{x.nuevas}</td><td className="text-right">{x.km_actualizados}</td><td className="text-right">{x.cambios_chofer}</td></tr>)}</tbody></table>
        {perfil?.rol === 'maestro' && <label className="btn-gris w-fit cursor-pointer"><i className={`fa-solid ${ocupado ? 'fa-spinner fa-spin' : 'fa-file-arrow-up'}`} />Cargar a mano el archivo de la API (.json)
          <input type="file" accept=".json,.txt,application/json" className="hidden" aria-label="Archivo de la API de flota" disabled={ocupado} onChange={e => { const f = e.target.files?.[0]; e.target.value = ''; void subir(f) }} /></label>}
      </div>
    </details>
  )
}
