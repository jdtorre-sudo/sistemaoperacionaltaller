import { useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { useSesion } from '../lib/sesion'
import { Aviso, Campo } from '../components/ui'

/** Pantalla de ingreso con el estilo de las maquetas (cabecera marina y franja roja). */
export default function Ingreso() {
  const { ingresar } = useSesion()
  const nav = useNavigate()
  const [usuario, setUsuario] = useState('')
  const [clave, setClave] = useState('')
  const [error, setError] = useState('')
  const [ocupado, setOcupado] = useState(false)
  return (
    <div className="min-h-screen bg-slate-100 flex flex-col antialiased">
      <header className="bg-marca-azul border-b-4 border-industrial-red h-3" />
      <div className="flex-1 flex items-center justify-center p-4">
        <form className="bg-white rounded-3xl shadow-2xl w-full max-w-md overflow-hidden border border-slate-200" onSubmit={async e => {
          e.preventDefault(); setError(''); setOcupado(true)
          try { await ingresar(usuario, clave); nav('/') } catch (err) { setError((err as Error).message) } finally { setOcupado(false) }
        }}>
          <div className="bg-marca-azul text-white px-6 pt-7 pb-5 border-b-4 border-industrial-red text-center space-y-3">
            <img src="/logo-blanco.png" alt="Distrilógico · Expertos en soluciones integrales" className="h-16 w-auto mx-auto" />
            <h1 className="text-base font-bold tracking-tight">Sistema de Gestión del Taller</h1>
          </div>
          <div className="p-6 space-y-4">
            <p className="text-xs text-slate-500">Mecánica · Soldadura · Bodega · Personal</p>
            <Campo etiqueta="Usuario"><input id="usuario" className="campo-texto" autoComplete="username" autoCapitalize="none" placeholder="Ej. cmora" value={usuario} onChange={e => setUsuario(e.target.value)} required /></Campo>
            <Campo etiqueta="Contraseña"><input id="clave" className="campo-texto" type="password" autoComplete="current-password" value={clave} onChange={e => setClave(e.target.value)} required /></Campo>
            {error && <Aviso tipo="mal">{error}</Aviso>}
            <button className="btn-rojo w-full py-3 text-sm" disabled={ocupado}><i className="fa-solid fa-right-to-bracket" />{ocupado ? 'Ingresando…' : 'Ingresar'}</button>
          </div>
        </form>
      </div>
      <footer className="bg-slate-900 text-slate-400 text-xs py-4 text-center space-y-1"><p>DISTRILÓGICO S.A. © 2026 - Sistema Unificado de Talleres</p><p className="text-slate-500" data-credito>Elaborado por <b className="text-slate-300">Tower Studio</b> · creación de webs y sistemas</p></footer>
    </div>
  )
}
