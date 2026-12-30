import { Suspense, lazy, useEffect, useState, type ComponentType } from 'react'
import { Link, NavLink, Navigate, Route, Routes, useLocation } from 'react-router-dom'
import { useSesion } from './lib/sesion'
import { useCola } from './lib/cola'
import { configurado } from './lib/supabase'
import { nombreRol } from './lib/formato'
import { menuDe } from './lib/menu'
import MiCuenta from './components/MiCuenta'
import Campanita from './components/Campanita'
import ListasMoviles from './components/ListasMoviles'
import { Aviso, Cargando } from './components/ui'
import Ingreso from './paginas/Ingreso'
import Protector from './components/Protector'
import { useSinLeer } from './lib/chat'

// Cada pantalla se descarga recién cuando se abre (el sistema abre más rápido y cada actualización baja menos).
// Si falla la descarga (versión vieja guardada tras una actualización), recarga una sola vez para traer la nueva.
function perezosa<T extends ComponentType<any>>(f: () => Promise<{ default: T }>) { // eslint-disable-line @typescript-eslint/no-explicit-any
  return lazy(() => f().then(m => { sessionStorage.removeItem('sot_recargo'); return m }).catch(e => {
    if (!sessionStorage.getItem('sot_recargo')) { sessionStorage.setItem('sot_recargo', '1'); location.reload(); return new Promise<{ default: T }>(() => undefined) }
    throw e
  }))
}

// Las pantallas más usadas se bajan por detrás apenas el usuario entra, para que abran sin esperar
const PRECARGAR = [() => import('./paginas/Inicio'), () => import('./paginas/Ordenes'), () => import('./paginas/OrdenDetalle'),
  () => import('./paginas/ActasModulo'), () => import('./paginas/ActaFicha'), () => import('./paginas/Inventarios'), () => import('./paginas/Bodega')]
function precargarPantallas() {
  const ir = () => { for (const f of PRECARGAR) void f().catch(() => undefined) }
  const w = window as Window & { requestIdleCallback?: (f: () => void) => void }
  if (w.requestIdleCallback) w.requestIdleCallback(ir); else setTimeout(ir, 1500)
}
const Inicio = perezosa(() => import('./paginas/Inicio'))
const Maestros = perezosa(() => import('./paginas/Maestros'))
const MiPerfil = perezosa(() => import('./paginas/MiPerfil'))
const Ordenes = perezosa(() => import('./paginas/Ordenes'))
const NuevaOrden = perezosa(() => import('./paginas/NuevaOrden'))
const OrdenDetalle = perezosa(() => import('./paginas/OrdenDetalle'))
const Ambiente = perezosa(() => import('./paginas/Ambiente'))
const MisTrabajos = perezosa(() => import('./paginas/MisTrabajos'))
const Inventarios = perezosa(() => import('./paginas/Inventarios'))
const Bodega = perezosa(() => import('./paginas/Bodega'))
const Personal = perezosa(() => import('./paginas/Personal'))
const EstadoTecnicos = perezosa(() => import('./paginas/EstadoTecnicos'))
const ChoferesNuevos = perezosa(() => import('./paginas/ChoferesNuevos'))
const MiCalendario = perezosa(() => import('./paginas/MiCalendario'))
const MiProduccion = perezosa(() => import('./paginas/Produccion'))
const MiHistorial = perezosa(() => import('./paginas/Produccion').then(m => ({ default: m.MiHistorial })))
const Tempario = perezosa(() => import('./paginas/Tempario'))
const Contactos = perezosa(() => import('./paginas/Contactos'))
const Mensajes = perezosa(() => import('./paginas/Mensajes'))
const Tableros = perezosa(() => import('./paginas/Tableros'))
const Compras = perezosa(() => import('./paginas/Compras'))
const CompraDetalle = perezosa(() => import('./paginas/CompraDetalle'))
const ActasModulo = perezosa(() => import('./paginas/ActasModulo'))
const ActaNueva = perezosa(() => import('./paginas/ActaNueva'))
const ActaFicha = perezosa(() => import('./paginas/ActaFicha'))
const BodegaSoldadura = perezosa(() => import('./paginas/BodegaSoldadura'))
const Friccion = perezosa(() => import('./paginas/Friccion'))
const BodegaControlistas = perezosa(() => import('./paginas/BodegaControlistas'))
const Nomina = perezosa(() => import('./paginas/Nomina'))
const Ventas = perezosa(() => import('./paginas/Ventas'))
const Flota = perezosa(() => import('./paginas/Flota'))
const TableroDia = perezosa(() => import('./paginas/TableroDia'))
const Cartera = perezosa(() => import('./paginas/Cartera'))
const Manual = perezosa(() => import('./paginas/Manual'))
const Bitacora = perezosa(() => import('./paginas/Bitacora'))
const Ingresos = perezosa(() => import('./paginas/Ingresos'))
const OtCuadrilla = perezosa(() => import('./paginas/OtCuadrilla'))
const Rescates = perezosa(() => import('./paginas/Rescates'))
const PortalProveedor = perezosa(() => import('./paginas/PortalProveedor'))
const CostoKm = perezosa(() => import('./paginas/CostoKm'))
const Montacargas = perezosa(() => import('./paginas/Montacargas'))
const Comisiones = perezosa(() => import('./paginas/Comisiones'))

const iniciales = (n: string) => n.split(/\s+/).filter(Boolean).slice(0, 2).map(p => p[0]).join('').toUpperCase()

export default function App() {
  const { cargando, sesion, perfil, salir, tiene } = useSesion()
  const { pendientes, enLinea } = useCola()
  const [menuAbierto, setMenuAbierto] = useState(false)
  const [cuenta, setCuenta] = useState(false)
  // En computadora el menú lateral se puede ocultar para tener más espacio (se recuerda en este equipo)
  const [lateralOculto, setLateralOculto] = useState(() => { try { return localStorage.getItem('menu_oculto') === 'si' } catch { return false } })
  const cambiarLateral = (v: boolean) => { setLateralOculto(v); try { localStorage.setItem('menu_oculto', v ? 'si' : 'no') } catch { /* sin almacenamiento */ } }
  const loc = useLocation()
  // Globito de mensajes sin leer (todos; los proveedores, con compras)
  const sinLeer = useSinLeer(!!perfil)
  useEffect(() => { if (perfil) precargarPantallas() }, [perfil])

  if (!configurado) return <div className="p-6"><Aviso tipo="mal">Falta configurar la conexión con Supabase (VITE_SUPABASE_URL y VITE_SUPABASE_ANON_KEY). Vea el LEEME.</Aviso></div>
  if (cargando) return <Cargando />
  if (!sesion) return <Ingreso />
  if (!perfil) return (
    <div className="min-h-screen bg-slate-100 flex items-center justify-center p-4">
      <div className="bg-white rounded-3xl p-6 border border-slate-200 max-w-md space-y-4">
        <Aviso tipo="alerta">Su usuario existe pero no tiene ficha activa en el sistema. Pida al maestro que lo active.</Aviso>
        <button className="btn-gris" onClick={salir}>Salir</button>
      </div>
    </div>
  )

  const items = menuDe(perfil, tiene)
  const actual = items.find(m => m.ruta !== '/' && loc.pathname.startsWith(m.ruta)) || items.find(m => m.ruta === loc.pathname)
  const inicio = perfil.rol === 'proveedor' ? '/proveedor' : '/'

  return (
    <div className="bg-slate-100 text-slate-800 min-h-screen flex flex-col antialiased">
      {/* ENCABEZADO INDUSTRIAL (franja roja) */}
      <header className="bg-marca-azul text-white shadow-lg border-b-4 border-industrial-red sticky top-0 z-40">
        <div className="max-w-[1920px] mx-auto px-4 lg:px-6 py-3 flex justify-between items-center gap-3">
          <div className="flex items-center gap-3 min-w-0">
            <button className="md:hidden bg-slate-800/90 border border-slate-700 rounded-xl w-10 h-10 flex items-center justify-center" aria-label="Menú" onClick={() => setMenuAbierto(!menuAbierto)}>
              <i className={`fa-solid ${menuAbierto ? 'fa-xmark' : 'fa-bars'}`} />
            </button>
            {lateralOculto && <button className="hidden md:flex bg-slate-800/90 border border-slate-700 rounded-xl w-10 h-10 items-center justify-center" aria-label="Mostrar el menú" title="Mostrar el menú de cápsulas" onClick={() => cambiarLateral(false)}>
              <i className="fa-solid fa-bars" />
            </button>}
            {inicio === '/' && <Link to="/" className="bg-slate-800/90 border border-slate-700 rounded-xl h-10 px-3 flex items-center justify-center gap-2 text-xs font-bold hover:bg-industrial-red transition" aria-label="Inicio" title="Inicio: todas las cápsulas">
              <i className="fa-solid fa-grip" /><span className="hidden lg:inline">Inicio</span>
            </Link>}
            <div className="bg-industrial-red p-2.5 rounded-2xl shadow-md flex items-center justify-center w-11 h-11 shrink-0">
              <i className={`fa-solid ${actual?.icono || 'fa-truck-front'} text-white text-lg`} />
            </div>
            <div className="min-w-0">
              <div className="flex items-center gap-2">
                <img src="/logo-blanco-marca.png" alt="Distrilógico" className="h-4 md:h-5 w-auto" />
                <span className="hidden sm:inline bg-industrial-red/30 text-red-100 text-[10px] font-bold px-2 py-0.5 rounded-full border border-industrial-red/30 uppercase">{nombreRol(perfil.rol)}</span>
              </div>
              <h1 className="text-base md:text-lg font-bold tracking-tight text-white truncate">{actual?.k === 'inicio' || !actual ? 'Sistema de Gestión del Taller' : actual.n}</h1>
            </div>
          </div>
          <div className="flex items-center gap-3">
            <span title={pendientes.length ? `${pendientes.length} registros guardados en este equipo` : ''}
              className={'hidden sm:flex px-3 py-1.5 rounded-xl font-bold text-[11px] items-center gap-1.5 border ' + (enLinea ? 'bg-emerald-500/20 text-emerald-400 border-emerald-500/40' : 'bg-amber-500/20 text-amber-400 border-amber-500/40')}>
              <span className={'w-2 h-2 rounded-full ' + (enLinea ? 'bg-emerald-400' : 'bg-amber-400 animate-pulse')} />
              {enLinea ? 'EN LÍNEA' : 'SIN SEÑAL'}{pendientes.length ? ` · ${pendientes.length} POR ENVIAR` : ''}
            </span>
            <div className="hidden sm:block text-right">
              <p className="text-xs font-extrabold text-white">{perfil.nombre_completo}</p>
              <p className="text-[10px] text-slate-400">{nombreRol(perfil.rol)}{perfil.permisos_extra?.length ? ' + permisos extra' : ''}</p>
            </div>
            <Campanita />
            {<Link to="/mensajes" aria-label="Mensajes" title={perfil.rol === 'proveedor' ? 'Mensajes con compras' : 'Mensajes del personal'} className="relative w-10 h-10 rounded-2xl bg-slate-800/90 border border-slate-700 flex items-center justify-center hover:bg-industrial-red transition">
              <i className="fa-solid fa-comments" />{sinLeer > 0 && <span className="absolute -top-1 -right-1 bg-industrial-red text-white text-[10px] font-black rounded-full px-1.5 border-2 border-marca-azul">{sinLeer}</span>}
            </Link>}
            <button type="button" onClick={() => setCuenta(true)} title="Mi cuenta: cambiar mi contraseña o salir" aria-label="Mi cuenta" className="w-10 h-10 rounded-2xl bg-industrial-blue border-2 border-industrial-red flex items-center justify-center text-white font-black text-sm shadow hover:scale-105 transition">{iniciales(perfil.nombre_completo)}</button>
          </div>
        </div>
      </header>

      <div className="max-w-[1920px] mx-auto px-4 lg:px-6 py-6 flex-1 w-full flex flex-col md:flex-row gap-6">
        {/* MENÚ LATERAL DE CÁPSULAS */}
        <aside className={'w-full md:w-64 shrink-0 ' + (menuAbierto ? '' : 'hidden ' + (lateralOculto ? '' : 'md:block'))}>
          <div className="bg-industrial-navy text-white rounded-3xl p-4 shadow-xl border border-slate-800 md:sticky md:top-24 md:max-h-[calc(100vh-7.5rem)] md:overflow-y-auto custom-scrollbar">
            <div className="flex items-center justify-between mb-4 px-2"><p className="text-[10px] font-black uppercase tracking-widest text-slate-400">Cápsulas de navegación</p>
              <button type="button" className="hidden md:block text-slate-400 hover:text-white text-xs" title="Ocultar el menú (más espacio para trabajar)" aria-label="Ocultar el menú" onClick={() => cambiarLateral(true)}><i className="fa-solid fa-angles-left" /></button></div>
            <nav className="space-y-2" onClick={() => setMenuAbierto(false)}>
              {items.map(m => (
                <NavLink key={m.k} to={m.ruta} end={m.ruta === '/'}
                  className={({ isActive }) => 'dock-nav w-full flex items-center justify-between p-3.5 text-xs font-bold text-left ' + (isActive ? 'active' : 'text-slate-300 hover:bg-slate-800')}>
                  <span className="flex items-center gap-3"><i className={`fa-solid ${m.icono} text-base w-5 text-center text-slate-300`} /><span>{m.n}</span></span>
                  {m.k === 'mensajes' && sinLeer > 0 && <span className="bg-industrial-red text-white text-[10px] font-black rounded-full px-2 py-0.5" data-sin-leer-menu>{sinLeer}</span>}
                </NavLink>
              ))}
            </nav>
            <div className="border-t border-slate-700 mt-4 pt-3 px-2 flex items-center justify-between gap-2">
              <span className="text-[11px] text-slate-400 truncate sm:hidden">{perfil.nombre_completo}</span>
              <button onClick={salir} className="text-xs font-bold text-slate-300 hover:text-white flex items-center gap-2"><i className="fa-solid fa-right-from-bracket" /> Salir</button>
            </div>
          </div>
        </aside>

        {/* ESPACIO DE TRABAJO */}
        <main className="flex-1 min-w-0 bg-white rounded-3xl p-4 sm:p-6 shadow-sm border border-slate-200" key={loc.pathname.split('/')[1]}>
          <Protector key={loc.pathname}>
          {/* El supervisor de montacarguistas solo asigna operadores (064): cualquier otra pantalla lo lleva a Montacargas */}
          {perfil.rol === 'supervisor_montacargas' && !['montacargas', 'mensajes', 'manual'].includes(loc.pathname.split('/')[1]) ? <Navigate to="/montacargas" replace /> :
          /* El administrativo de Solumar solo ve las revisiones 360 de montacargas (089) */
          perfil.rol === 'solumar' && !['montacargas', 'mensajes', 'manual'].includes(loc.pathname.split('/')[1]) ? <Navigate to="/montacargas" replace /> :
          /* El bodeguero de soldadura (101): su bodega, compras y OT; nunca bodega matriz ni inventarios */
          perfil.rol === 'bodega_soldadura' && !['', 'bodega-soldadura', 'compras', 'ot', 'mensajes', 'manual'].includes(loc.pathname.split('/')[1]) ? <Navigate to="/bodega-soldadura" replace /> :
          /* Recursos humanos (103): choferes nuevos y consulta de actas */
          perfil.rol === 'rrhh' && !['rrhh', 'actas', 'perfil', 'mensajes', 'manual'].includes(loc.pathname.split('/')[1]) ? <Navigate to="/rrhh" replace /> :
          /* El analista de información solo ve el tablero de costo por km (086) */
          perfil.rol === 'analista' && !['costo-km', 'mensajes', 'manual'].includes(loc.pathname.split('/')[1]) ? <Navigate to="/costo-km" replace /> :
          <Suspense fallback={<Cargando />}><Routes>
            <Route path="/" element={perfil.rol === 'proveedor' ? <Navigate to="/proveedor" replace /> : <Inicio />} />
            <Route path="/perfil" element={<MiPerfil />} />
            <Route path="/maestros" element={<Maestros />} />
            <Route path="/maestros/:pestana" element={<Maestros />} />
            <Route path="/ot" element={<Ordenes />} />
            <Route path="/ot/nueva" element={<NuevaOrden />} />
            <Route path="/ot/:id" element={<OrdenDetalle />} />
            <Route path="/ambiente/:taller" element={<Ambiente />} />
            <Route path="/mis-trabajos" element={<MisTrabajos />} />
            <Route path="/inventarios" element={<Inventarios />} />
            <Route path="/bodega" element={<Bodega />} />
            <Route path="/bodega/:id" element={<Bodega />} />
            <Route path="/inventarios/:pestana" element={<Inventarios />} />
            <Route path="/personal" element={<Personal />} />
            <Route path="/tecnicos" element={<EstadoTecnicos />} />
            <Route path="/rrhh" element={<ChoferesNuevos />} />
            <Route path="/rrhh/:pestana" element={<ChoferesNuevos />} />
            <Route path="/personal/:pestana" element={<Personal />} />
            <Route path="/mi-calendario" element={<MiCalendario />} />
            <Route path="/mi-produccion" element={<MiProduccion />} />
            <Route path="/tempario" element={<Tempario />} />
            <Route path="/mi-historial" element={<MiHistorial />} />
            <Route path="/contactos" element={<Contactos />} />
            <Route path="/mensajes" element={<Mensajes />} />
            <Route path="/tableros" element={<Tableros />} />
            <Route path="/tableros/:pestana" element={<Tableros />} />
            <Route path="/compras" element={<Compras />} />
            <Route path="/compras/sc/:id" element={<CompraDetalle />} />
            <Route path="/compras/:pestana" element={<Compras />} />
            <Route path="/actas" element={<ActasModulo />} />
            <Route path="/actas/nueva/:tipo" element={<ActaNueva />} />
            <Route path="/actas/ver/:tipo/:id" element={<ActaFicha />} />
            <Route path="/actas/:pestana" element={<ActasModulo />} />
            <Route path="/rescates" element={<Rescates />} />
            <Route path="/bodega-soldadura" element={<BodegaSoldadura />} />
            <Route path="/bodega-controlistas" element={<BodegaControlistas />} />
            <Route path="/friccion" element={<Friccion />} />
            <Route path="/friccion/:pestana" element={<Friccion />} />
            <Route path="/ventas" element={<Ventas />} />
            <Route path="/ventas/:pestana" element={<Ventas />} />
            <Route path="/flota" element={<Flota />} />
            <Route path="/flota/v/:pestana" element={<Flota />} />
            <Route path="/flota/solicitudes" element={<Navigate to="/flota/v/solicitudes" replace />} />
            <Route path="/flota/:id" element={<Flota />} />
            <Route path="/tablero-dia" element={<TableroDia />} />
            <Route path="/manual" element={<Manual />} />
            <Route path="/ingresos" element={perfil.rol === 'maestro' ? <Ingresos /> : <Navigate to={inicio} replace />} />
            <Route path="/ot-cuadrilla" element={<OtCuadrilla />} />
            <Route path="/bitacora" element={perfil.rol === 'maestro' ? <Bitacora /> : <Navigate to={inicio} replace />} />
            <Route path="/cartera" element={<Cartera />} />
            <Route path="/cartera/:pestana" element={<Cartera />} />
            <Route path="/nomina" element={<Nomina />} />
            <Route path="/nomina/:pestana" element={<Nomina />} />
            <Route path="/rescates/:id" element={<Rescates />} />
            <Route path="/proveedor" element={<PortalProveedor />} />
            <Route path="/montacargas" element={<Montacargas />} />
            <Route path="/montacargas/:pestana" element={<Montacargas />} />
            <Route path="/comisiones" element={<Comisiones />} />
            <Route path="/costo-km" element={perfil.rol === 'maestro' || perfil.rol === 'analista' ? <CostoKm /> : <Navigate to={inicio} replace />} />
            <Route path="*" element={<Navigate to={inicio} replace />} />
          </Routes></Suspense>}
          </Protector>
        </main>
        {cuenta && <MiCuenta onCerrar={() => setCuenta(false)} />}
        <ListasMoviles />
      </div>

      <footer className="bg-slate-900 text-slate-400 text-xs py-4 mt-auto border-t border-slate-800">
        <div className="max-w-[1920px] mx-auto px-4 lg:px-6 flex flex-col sm:flex-row justify-between items-center gap-2">
          <p>DISTRILÓGICO S.A. © 2026 - Sistema Unificado de Talleres (Mecánica y Soldadura)</p>
          <p className="text-slate-500" data-credito>Elaborado por <b className="text-slate-300">Tower Studio</b> · creación de webs y sistemas</p>
        </div>
      </footer>
    </div>
  )
}
