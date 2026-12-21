import { Component, type ReactNode } from 'react'

// Si una pantalla falla por un error inesperado, en vez de quedar la página en blanco
// se muestra un aviso con el detalle del error (para enviarlo a soporte) y botones para reintentar.
export default class Protector extends Component<{ children: ReactNode; completo?: boolean }, { error: Error | null }> {
  state = { error: null as Error | null }
  static getDerivedStateFromError(error: Error) { return { error } }
  componentDidCatch(error: Error) { console.error('Pantalla con error:', error) }
  render() {
    const e = this.state.error
    if (!e) return this.props.children
    // Tras una actualización del sistema, el navegador puede tener piezas viejas: recargar lo arregla.
    const vieja = /dynamically imported module|Importing a module script failed|ChunkLoadError|Loading chunk/i.test(String(e?.message))
    return (
      <div data-error-pantalla role="alert" className={`${this.props.completo ? 'm-6' : ''} rounded-2xl border border-red-200 bg-red-50 p-5 text-slate-800`}>
        <h2 className="text-lg font-black text-red-700"><i className="fa-solid fa-triangle-exclamation mr-2" />Esta pantalla tuvo un error</h2>
        <p className="mt-1 text-sm">{vieja
          ? 'El sistema se actualizó. Toque «Recargar la página» para traer la versión nueva.'
          : 'Toque «Recargar la página». Si vuelve a pasar, tome una captura de este recuadro y envíela a soporte.'}</p>
        <pre className="mt-3 whitespace-pre-wrap break-words rounded-xl bg-white border border-red-100 p-3 text-xs text-red-800">{String(e?.message || e)}{'\n'}Pantalla: {location.hash || '#/'}</pre>
        <div className="mt-3 flex flex-wrap gap-2">
          <button onClick={() => location.reload()} className="rounded-xl bg-red-600 px-4 py-2 text-sm font-bold text-white">Recargar la página</button>
          <button onClick={() => { location.hash = '#/'; this.setState({ error: null }) }} className="rounded-xl border border-slate-300 bg-white px-4 py-2 text-sm font-bold">Ir al inicio</button>
        </div>
      </div>
    )
  }
}
