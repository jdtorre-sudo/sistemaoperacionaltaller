// Mensajes: chat interno del personal. Los proveedores conversan solo con compras, gerente y maestro (043).
// Izquierda: General y una conversación con cada compañero (con lo no leído). Derecha: los mensajes.
import { useEffect, useMemo, useRef, useState } from 'react'
import { cadaVisible } from '../lib/visible'
import { useSesion } from '../lib/sesion'
import { supabase, ok } from '../lib/supabase'
import { leerConversaciones, type Conversacion, type MensajeChat } from '../lib/chat'
import { fechaHora } from '../lib/formato'
import { nombreRol } from '../lib/formato'
import { norm } from '../lib/inventario'
import { Aviso, Cargando, TituloSeccion, useToast } from '../components/ui'

const iniciales = (n: string) => n.split(/\s+/).filter(Boolean).slice(0, 2).map(x => x[0]).join('').toUpperCase()

export default function Mensajes() {
  const { perfil } = useSesion()
  const toast = useToast()
  const [convs, setConvs] = useState<Conversacion[] | null>(null)
  const [canal, setCanal] = useState('general')
  const [msgs, setMsgs] = useState<MensajeChat[]>([])
  const [texto, setTexto] = useState('')
  const [q, setQ] = useState('')
  const [enviando, setEnviando] = useState(false)
  const [error, setError] = useState('')
  const fin = useRef<HTMLDivElement>(null)

  const prov = perfil?.rol === 'proveedor'
  // El proveedor no tiene General: abre su primera conversación
  const cargarConvs = () => leerConversaciones().then(l => { setConvs(l); if (!l.some(c => c.canal === 'general')) setCanal(x => l.some(c => c.canal === x) ? x : l[0]?.canal || '') }).catch(e => setError((e as Error).message))
  const cargarMsgs = async (c: string) => {
    const l = ok(await supabase.from('v_chat_mensajes').select('*').eq('canal', c).order('creado_en', { ascending: false }).limit(200)) as MensajeChat[]
    setMsgs(l.reverse())
    await supabase.rpc('chat_marcar_leido', { p_canal: c })
    window.dispatchEvent(new Event('chat-leido'))
  }
  useEffect(() => { void cargarConvs() }, [])
  useEffect(() => {
    if (!canal || (convs && !convs.some(c => c.canal === canal))) return
    void cargarMsgs(canal).then(() => cargarConvs()).catch(() => undefined)
    // Se refresca solo cada 10 segundos mientras la pantalla está a la vista (107)
    return cadaVisible(() => { void cargarMsgs(canal).catch(() => undefined); void cargarConvs() }, 10000)
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [canal])
  useEffect(() => { fin.current?.scrollIntoView({ block: 'end' }) }, [msgs.length, canal])

  const t = norm(q)
  const lista = useMemo(() => (convs || []).filter(c => !t || norm(`${c.nombre} ${c.empresa || ''} ${nombreRol(c.rol || '')}`).includes(t))
    // Primero General, luego las conversaciones con mensajes (las más recientes arriba), luego el resto por nombre
    .sort((a, b) => (a.canal === 'general' ? -1 : b.canal === 'general' ? 1 : 0) || (b.ultimo?.en || '').localeCompare(a.ultimo?.en || '') || a.nombre.localeCompare(b.nombre)), [convs, t])
  const actual = convs?.find(c => c.canal === canal)

  async function enviar() {
    if (!texto.trim()) return
    setEnviando(true)
    try {
      const { error: e } = await supabase.rpc('chat_enviar', { p_canal: canal, p_texto: texto })
      if (e) throw e
      setTexto(''); await cargarMsgs(canal); void cargarConvs()
    } catch (e) { toast('No se envió', (e as Error).message, 'alerta') } finally { setEnviando(false) }
  }
  async function quitar(m: MensajeChat) {
    if (!window.confirm('¿Quitar este mensaje? Quedará como "(mensaje quitado)".')) return
    const { error: e } = await supabase.rpc('chat_anular', { p_id: m.id })
    if (e) toast('No se pudo', e.message, 'alerta'); else void cargarMsgs(canal)
  }

  if (error) return <Aviso tipo="mal">{error}</Aviso>
  if (!convs) return <Cargando />
  return (
    <section className="space-y-4">
      <TituloSeccion icono="fa-comments" titulo="Mensajes" subtitulo={prov ? 'Escriba a compras sobre sus pedidos, proformas y facturas. Solo lo leen usted y la persona con la que conversa.' : 'Chat interno del personal. General lo leen todos; las conversaciones privadas solo las dos personas. Los proveedores solo pueden escribir a compras.'} />
      <div className="grid md:grid-cols-[18rem_1fr] gap-4">
        <div className="bg-white rounded-3xl border border-slate-200 p-3 space-y-2 md:max-h-[70vh] md:overflow-y-auto">
          <input className="campo-texto" placeholder="Buscar persona o área…" aria-label="Buscar conversación" value={q} onChange={e => setQ(e.target.value)} />
          {lista.map(c => (
            <button key={c.canal} type="button" data-conversacion={c.canal === 'general' ? 'general' : c.nombre} onClick={() => setCanal(c.canal)}
              className={'w-full flex items-center gap-2 p-2 rounded-2xl text-left text-xs ' + (c.canal === canal ? 'bg-industrial-navy text-white' : 'hover:bg-slate-100')}>
              <span className={'w-9 h-9 shrink-0 rounded-full flex items-center justify-center font-black text-[11px] ' + (c.canal === 'general' ? 'bg-industrial-red text-white' : 'bg-slate-200 text-slate-700')}>
                {c.canal === 'general' ? <i className="fa-solid fa-users" /> : iniciales(c.nombre)}</span>
              <span className="min-w-0 flex-1">
                <span className="block font-bold truncate">{c.nombre}</span>{c.empresa && <span className={'block truncate text-[10px] font-bold ' + (c.canal === canal ? 'text-amber-200' : 'text-amber-700')}><i className="fa-solid fa-handshake mr-1" />{c.empresa}</span>}
                <span className={'block truncate text-[10px] ' + (c.canal === canal ? 'text-slate-300' : 'text-slate-400')}>{c.ultimo ? c.ultimo.texto : c.rol ? nombreRol(c.rol) : ''}</span>
              </span>
              {Number(c.sin_leer) > 0 && <span className="bg-industrial-red text-white text-[10px] font-black rounded-full px-1.5 min-w-[1.25rem] text-center" data-sin-leer>{c.sin_leer}</span>}
            </button>
          ))}
        </div>
        <div className="bg-white rounded-3xl border border-slate-200 flex flex-col min-h-[60vh] md:max-h-[70vh]">
          <div className="px-4 py-3 border-b border-slate-200">
            <p className="font-extrabold text-sm text-industrial-navy">{actual?.nombre || (canal === 'general' ? 'General' : '')}{actual?.empresa ? ` · ${actual.empresa}` : ''}</p>
            <p className="text-[10px] text-slate-400">{canal === 'general' ? 'Lo leen todos los usuarios internos.' : actual?.rol === 'proveedor' ? 'Conversación con el proveedor (solo la ven ustedes dos).' : `Conversación privada${actual?.rol ? ' · ' + nombreRol(actual.rol) : ''}.`}</p>
          </div>
          <div className="flex-1 overflow-y-auto p-4 space-y-2 bg-slate-50" data-mensajes>
            {!msgs.length && <p className="text-center text-xs text-slate-400 py-10">Todavía no hay mensajes. Escriba el primero.</p>}
            {msgs.map(m => {
              const mio = m.autor_id === perfil?.id
              return (
                <div key={m.id} className={'flex ' + (mio ? 'justify-end' : 'justify-start')}>
                  <div className={'max-w-[80%] rounded-2xl px-3 py-2 text-xs shadow-sm ' + (mio ? 'bg-industrial-blue text-white' : 'bg-white border border-slate-200')}>
                    {!mio && canal === 'general' && <p className="text-[10px] font-bold text-industrial-red">{m.autor} · {nombreRol(m.autor_rol)}</p>}
                    <p className={'whitespace-pre-wrap break-words ' + (m.anulado ? 'italic opacity-60' : '')}>{m.anulado ? '(mensaje quitado)' : m.texto}</p>
                    <p className={'text-[9px] mt-0.5 flex gap-2 justify-end ' + (mio ? 'text-blue-100' : 'text-slate-400')}>{fechaHora(m.creado_en)}
                      {(mio || perfil?.rol === 'maestro') && !m.anulado && <button type="button" className="underline" onClick={() => void quitar(m)}>quitar</button>}</p>
                  </div>
                </div>
              )
            })}
            <div ref={fin} />
          </div>
          <div className="p-3 border-t border-slate-200 flex gap-2">
            <textarea className="campo-texto flex-1" rows={2} maxLength={2000} placeholder="Escriba su mensaje… (Enter envía, Shift+Enter nueva línea)" aria-label="Mensaje" value={texto}
              onChange={e => setTexto(e.target.value)} onKeyDown={e => { if (e.key === 'Enter' && !e.shiftKey) { e.preventDefault(); void enviar() } }} />
            <button type="button" className="btn-rojo self-end" disabled={enviando || !texto.trim()} onClick={() => void enviar()}><i className="fa-solid fa-paper-plane" />Enviar</button>
          </div>
        </div>
      </div>
    </section>
  )
}
