// Campanita del encabezado (047): avisos de cada usuario y botón para recibirlos en el celular.
import { useEffect, useRef, useState } from 'react'
import { useLocation, useNavigate } from 'react-router-dom'
import { activarCelular, desactivarCelular, estadoCelular, marcarLeidos, useAvisos, type AvisoSistema, type EstadoCelular } from '../lib/avisos'
import { mensajeError } from '../lib/supabase'

const ICONO: Record<string, string> = {
  compra_por_aprobar: 'fa-stamp', compra_aprobada: 'fa-circle-check', compra_devuelta: 'fa-rotate-left', compra_recibida: 'fa-box-open',
  proveedor: 'fa-handshake', invitacion: 'fa-envelope-open-text', adjudicado: 'fa-trophy', factura_revisada: 'fa-file-invoice-dollar',
  chat: 'fa-comment-dots', ot_calidad: 'fa-clipboard-check', bateria_por_revisar: 'fa-car-battery', bateria_no_coincide: 'fa-car-battery'
}

function hace(t: string) {
  const min = Math.round((Date.now() - new Date(t).getTime()) / 60000)
  if (min < 1) return 'ahora'
  if (min < 60) return `hace ${min} min`
  const h = Math.round(min / 60)
  if (h < 24) return `hace ${h} h`
  const d = Math.round(h / 24)
  return d === 1 ? 'ayer' : `hace ${d} días`
}

const TEXTO_CELULAR: Record<EstadoCelular, string> = {
  activo: 'Este equipo recibe los avisos aunque no tenga abierta la página.',
  inactivo: 'Active los avisos para que le suene este celular o computadora aunque no tenga abierta la página.',
  sin_configurar: 'Los avisos al celular todavía no están configurados (el maestro debe poner las claves en Cloudflare).',
  bloqueado: 'Los avisos están bloqueados en este navegador. Ábralos desde el candado junto a la dirección → Notificaciones → Permitir.',
  iphone_instalar: 'En iPhone: toque Compartir → “Agregar a pantalla de inicio”, abra el Taller desde ese ícono y vuelva aquí para activar los avisos.',
  no_soportado: 'Este navegador no permite avisos. Use Chrome o Edge (o Safari con la app instalada en iPhone).'
}

export default function Campanita() {
  const { sin_leer, avisos, revisar } = useAvisos(true)
  const [abierto, setAbierto] = useState(false)
  const [celular, setCelular] = useState<EstadoCelular | null>(null)
  const [ocupado, setOcupado] = useState(false)
  const [error, setError] = useState('')
  const nav = useNavigate()
  const loc = useLocation()
  const caja = useRef<HTMLDivElement>(null)

  // Al entrar a una pantalla, sus avisos quedan leídos
  useEffect(() => {
    if (avisos.some(a => !a.leida_en && a.enlace === loc.pathname)) marcarLeidos(null, loc.pathname).then(revisar).catch(() => undefined)
  }, [loc.pathname, avisos, revisar])
  useEffect(() => { if (abierto) estadoCelular().then(setCelular).catch(() => setCelular('no_soportado')) }, [abierto])
  useEffect(() => {
    if (!abierto) return
    const fuera = (e: MouseEvent) => { if (caja.current && !caja.current.contains(e.target as Node)) setAbierto(false) }
    document.addEventListener('mousedown', fuera)
    return () => document.removeEventListener('mousedown', fuera)
  }, [abierto])

  const abrir = async (a: AvisoSistema) => {
    setAbierto(false)
    if (!a.leida_en) await marcarLeidos([a.id]).catch(() => undefined)
    revisar()
    if (a.enlace) nav(a.enlace)
  }
  const cambiarCelular = async () => {
    setOcupado(true); setError('')
    try {
      if (celular === 'activo') { await desactivarCelular(); setCelular('inactivo') }
      else setCelular(await activarCelular())
    } catch (e) { setError(mensajeError(e)) } finally { setOcupado(false) }
  }

  return (
    <div className="relative" ref={caja}>
      <button type="button" aria-label="Avisos" title="Avisos" onClick={() => setAbierto(!abierto)} data-campanita
        className="relative w-10 h-10 rounded-2xl bg-slate-800/90 border border-slate-700 flex items-center justify-center hover:bg-industrial-red transition">
        <i className="fa-solid fa-bell" />
        {sin_leer > 0 && <span className="absolute -top-1 -right-1 bg-industrial-red text-white text-[10px] font-black rounded-full px-1.5 border-2 border-marca-azul" data-avisos-sin-leer>{sin_leer > 99 ? '99+' : sin_leer}</span>}
      </button>
      {abierto && (
        <div className="fixed sm:absolute left-2 right-2 sm:left-auto sm:right-0 top-16 sm:top-12 sm:w-96 bg-white text-slate-800 rounded-2xl shadow-2xl border border-slate-200 z-50 overflow-hidden" role="dialog" aria-label="Lista de avisos">
          <div className="flex items-center justify-between px-4 py-3 border-b border-slate-100">
            <p className="font-extrabold text-sm text-industrial-navy"><i className="fa-solid fa-bell mr-2 text-industrial-red" />Avisos</p>
            {sin_leer > 0 && <button type="button" className="text-[11px] font-bold text-industrial-blue hover:underline" onClick={() => marcarLeidos().then(revisar).catch(() => undefined)}>Marcar todo como leído</button>}
          </div>
          <div className="max-h-[55vh] overflow-y-auto divide-y divide-slate-100">
            {!avisos.length && <p className="text-xs text-slate-400 p-4">No tiene avisos todavía.</p>}
            {avisos.map(a => (
              <button key={a.id} type="button" onClick={() => abrir(a)} data-aviso={a.tipo}
                className={'w-full text-left px-4 py-3 flex gap-3 hover:bg-slate-50 ' + (a.leida_en ? 'opacity-60' : 'bg-red-50/40')}>
                <span className={'w-8 h-8 rounded-xl flex items-center justify-center shrink-0 ' + (a.leida_en ? 'bg-slate-200 text-slate-500' : 'bg-industrial-navy text-white')}>
                  <i className={`fa-solid ${ICONO[a.tipo] || 'fa-bell'} text-xs`} />
                </span>
                <span className="min-w-0 flex-1">
                  <span className="block text-xs font-bold leading-snug">{a.titulo}</span>
                  {a.texto && <span className="block text-[11px] text-slate-500 leading-snug line-clamp-2">{a.texto}</span>}
                  <span className="block text-[10px] text-slate-400 mt-0.5">{hace(a.actualizado_en || a.creado_en)}</span>
                </span>
                {!a.leida_en && <span className="w-2 h-2 rounded-full bg-industrial-red mt-1.5 shrink-0" />}
              </button>
            ))}
          </div>
          <div className="border-t border-slate-100 p-3 bg-slate-50 space-y-2" data-avisos-celular={celular || ''}>
            <p className="text-[11px] text-slate-600"><i className="fa-solid fa-mobile-screen-button mr-1.5 text-industrial-blue" />{celular ? TEXTO_CELULAR[celular] : 'Revisando este equipo…'}</p>
            {(celular === 'activo' || celular === 'inactivo') && (
              <button type="button" disabled={ocupado} onClick={cambiarCelular} className={(celular === 'activo' ? 'btn-gris' : 'btn-rojo') + ' w-full justify-center text-xs py-2'}>
                <i className={`fa-solid ${celular === 'activo' ? 'fa-bell-slash' : 'fa-bell'}`} />{celular === 'activo' ? 'Dejar de recibir avisos en este equipo' : 'Recibir avisos en este equipo'}
              </button>
            )}
            {error && <p className="text-[11px] text-red-600">{error}</p>}
          </div>
        </div>
      )}
    </div>
  )
}
