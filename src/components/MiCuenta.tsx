// Mi cuenta: datos del usuario, cambiar su propia contraseña (si el maestro lo permite) y salir.
import { useEffect, useState } from 'react'
import { supabase } from '../lib/supabase'
import { useSesion, DOMINIO_INTERNO } from '../lib/sesion'
import { ROLES } from '../lib/formato'
import { Aviso, Campo, Modal, useMensaje, useToast } from './ui'

export async function llamarApiUsuarios(cuerpo: Record<string, unknown>) {
  const { data } = await supabase.auth.getSession()
  const r = await fetch('/api/usuarios', { method: 'POST', headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${data.session?.access_token}` }, body: JSON.stringify(cuerpo) })
  const j = await r.json().catch(() => ({ mensaje: 'El servidor no respondió. ¿Está configurada la función /api/usuarios en Cloudflare?' }))
  if (!r.ok) throw new Error(j.mensaje)
  return j.mensaje as string
}

export default function MiCuenta({ onCerrar }: { onCerrar: () => void }) {
  const { perfil, salir } = useSesion()
  const msg = useMensaje()
  const toast = useToast()
  const [permitido, setPermitido] = useState<boolean | null>(null)
  const [v, setV] = useState({ actual: '', nueva: '', repetir: '' })
  const [ver, setVer] = useState(false)
  const [ocupado, setOcupado] = useState(false)
  useEffect(() => { supabase.rpc('puede_cambiar_mi_clave').then(r => setPermitido(r.data === true)) }, [])
  if (!perfil) return null
  async function cambiar() {
    msg.limpiar()
    if (v.nueva.length < 8) { msg.mal('La contraseña nueva debe tener al menos 8 caracteres.'); return }
    if (v.nueva !== v.repetir) { msg.mal('La contraseña nueva y la repetida no son iguales.'); return }
    setOcupado(true)
    try { toast('Contraseña cambiada', await llamarApiUsuarios({ accion: 'mi_clave', actual: v.actual, nueva: v.nueva })); onCerrar() }
    catch (e) { msg.mal((e as Error).message) } finally { setOcupado(false) }
  }
  const tipo = ver ? 'text' : 'password'
  return (
    <Modal titulo="Mi cuenta" icono="fa-user-shield" ancho="max-w-md" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris mr-auto" onClick={() => void salir()}><i className="fa-solid fa-right-from-bracket" />Salir</button><button type="button" className="btn-gris" onClick={onCerrar}>Cerrar</button></>}>
      <div className="text-xs space-y-1" data-mi-cuenta>
        <p className="font-extrabold text-sm text-industrial-navy">{perfil.nombre_completo}</p>
        <p>Usuario: <b className="font-mono">{perfil.correo.replace('@' + DOMINIO_INTERNO, '')}</b> · {ROLES.find(r => r.k === perfil.rol)?.n}</p>
      </div>
      <div className="border-t border-slate-200 pt-3 space-y-2">
        <p className="etiqueta !mb-0">Cambiar mi contraseña</p>
        {permitido === false ? <Aviso tipo="info">Las contraseñas las pone el maestro. Si necesita cambiar la suya, pídaselo a él.</Aviso> : <>
          <Campo etiqueta="Contraseña actual"><input type={tipo} className="campo-texto" aria-label="Contraseña actual" autoComplete="current-password" value={v.actual} onChange={e => setV({ ...v, actual: e.target.value })} /></Campo>
          <Campo etiqueta="Contraseña nueva (mínimo 8)"><input type={tipo} className="campo-texto" aria-label="Contraseña nueva" autoComplete="new-password" value={v.nueva} onChange={e => setV({ ...v, nueva: e.target.value })} /></Campo>
          <Campo etiqueta="Repetir la nueva"><input type={tipo} className="campo-texto" aria-label="Repetir contraseña nueva" autoComplete="new-password" value={v.repetir} onChange={e => setV({ ...v, repetir: e.target.value })} /></Campo>
          <label className="flex items-center gap-2 text-xs"><input type="checkbox" checked={ver} onChange={e => setVer(e.target.checked)} />Mostrar lo que escribo</label>
          <button type="button" className="btn-rojo w-full justify-center" disabled={ocupado || !v.actual || !v.nueva} onClick={() => void cambiar()}><i className="fa-solid fa-key" />Cambiar contraseña</button>
          <p className="text-[11px] text-slate-500">Nadie puede ver su contraseña, ni el maestro. Si la olvida, el maestro le pone una nueva.</p>
        </>}
        {msg.vista}
      </div>
    </Modal>
  )
}
