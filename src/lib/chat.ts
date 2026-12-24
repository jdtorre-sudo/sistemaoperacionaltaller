// Chat interno (042): un canal "General" para todo el personal y conversaciones privadas de dos.
// Los proveedores solo conversan con compras, gerente y maestro (043). Nada se borra: quitar un mensaje lo deja como "(mensaje quitado)".
import { useEffect, useState } from 'react'
import { cadaVisible } from './visible'
import { supabase } from './supabase'

export interface Conversacion {
  canal: string; persona_id: string | null; nombre: string; rol: string | null; empresa?: string | null
  ultimo: { texto: string; en: string; autor_id: string } | null; sin_leer: number
}
export interface MensajeChat { id: string; canal: string; autor_id: string; autor: string; autor_rol: string; texto: string | null; anulado: boolean; creado_en: string }

export async function leerConversaciones(): Promise<Conversacion[]> {
  const { data, error } = await supabase.rpc('chat_conversaciones')
  if (error) throw error
  return (data || []) as Conversacion[]
}

/** Total de mensajes sin leer (para el globito del menú). Se revisa cada minuto. */
export function useSinLeer(activo: boolean) {
  const [n, setN] = useState(0)
  useEffect(() => {
    if (!activo) return
    let vivo = true
    const revisar = () => leerConversaciones().then(l => { if (vivo) setN(l.reduce((a, c) => a + Number(c.sin_leer || 0), 0)) }).catch(() => undefined)
    revisar()
    const parar = cadaVisible(revisar, 60000) // 107: solo con la pantalla a la vista
    const alVolver = () => revisar()
    window.addEventListener('chat-leido', alVolver)
    return () => { vivo = false; parar(); window.removeEventListener('chat-leido', alVolver) }
  }, [activo])
  return n
}
