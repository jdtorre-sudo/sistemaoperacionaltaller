// Módulo Inventarios: el kardex de bodega con sus mismas pestañas (referencias/kardex_bodega.html).
import { createContext, useCallback, useContext, useEffect, useState } from 'react'
import { Navigate, useNavigate, useParams } from 'react-router-dom'
import { useSesion } from '../lib/sesion'
import { leerSaldos, type SaldoArticulo } from '../lib/inventario'
import { Aviso, Cargando, TituloSeccion } from '../components/ui'
import Resumen from './inventario/Resumen'
import SaldoInicial from './inventario/SaldoInicial'
import Movimientos from './inventario/Movimientos'
import SaldoActual from './inventario/SaldoActual'
import Importar from './inventario/Importar'
import { FichaArticulo } from './inventario/FichaArticulo'

interface Pestana { k: string; n: string; icono: string; c?: () => JSX.Element; proxima?: string; soloMaestro?: boolean }

const PESTANAS: Pestana[] = [
  { k: 'resumen', n: 'Resumen', icono: 'fa-chart-line', c: Resumen },
  { k: 'inicial', n: 'Saldo inicial 1-ago', icono: 'fa-calendar-day', c: SaldoInicial },
  { k: 'movimientos', n: 'Movimientos', icono: 'fa-arrow-right-arrow-left', c: Movimientos },
  { k: 'saldo', n: 'Saldo actual', icono: 'fa-boxes-stacked', c: SaldoActual },
  { k: 'componentes', n: 'Registro de componentes', icono: 'fa-gears', proxima: 'Cambios de componentes y pronóstico con los km de Hunter (aceite, caja y corona, embrague, frenos, llantas, radiador, inyección y baterías).' },
  { k: 'conteos', n: 'Conteos', icono: 'fa-clipboard-check', proxima: 'Hojas de conteo a ciegas con aprobación por clave. Los conteos del kardex ya quedan guardados al importar y aparecerán aquí.' },
  { k: 'cierre', n: 'Comparación mensual', icono: 'fa-scale-balanced', proxima: 'Físico vs sistema, carga del kardex del sistema contable (costo promedio), ajustes y cierre de mes.' },
  { k: 'compras', n: 'Compras', icono: 'fa-cart-shopping', proxima: 'Solicitudes de compra con proveedores y precios. Las compras del kardex ya quedan guardadas al importar.' },
  { k: 'herramientas', n: 'Herramientas', icono: 'fa-wrench', proxima: 'Préstamo de herramientas a técnicos. Los préstamos del kardex ya quedan guardados al importar.' },
  { k: 'perdidas', n: 'Pérdida de insumos', icono: 'fa-triangle-exclamation', proxima: 'Registro de pérdidas de insumos por unidad y chofer.' },
  { k: 'ajustes', n: 'Listas y ajustes', icono: 'fa-sliders', proxima: 'Listas desplegables, intervalos de mantenimiento y carga del reporte de Hunter. Al importar, las listas del kardex se suman a Maestros → Listas.' },
  { k: 'importar', n: 'Importar kardex', icono: 'fa-file-import', c: Importar, soloMaestro: true }
]

// ---------------------------------------------------------------- Datos compartidos entre pestañas
interface Ctx {
  saldos: SaldoArticulo[]; cargando: boolean; error: string | null
  recargar: () => Promise<void>
  abrirArticulo: (id: string | null) => void
}
const CtxInventario = createContext<Ctx>({ saldos: [], cargando: true, error: null, recargar: async () => undefined, abrirArticulo: () => undefined })
export const useInventario = () => useContext(CtxInventario)

export default function Inventarios() {
  const { pestana } = useParams()
  const nav = useNavigate()
  const { tiene, esMaestro } = useSesion()
  const [saldos, setSaldos] = useState<SaldoArticulo[]>([])
  const [cargando, setCargando] = useState(true)
  const [error, setError] = useState<string | null>(null)
  const [ficha, setFicha] = useState<string | null | undefined>(undefined)

  const recargar = useCallback(async () => {
    try { setError(null); setSaldos(await leerSaldos()) } catch (e) { setError((e as Error).message) } finally { setCargando(false) }
  }, [])
  useEffect(() => { void recargar() }, [recargar])

  if (!esMaestro && !tiene('bodega')) return <Aviso tipo="alerta">Inventarios es para bodega y el maestro.</Aviso>
  const visibles = PESTANAS.filter(p => !p.soloMaestro || esMaestro)
  const actual = visibles.find(p => p.k === pestana)
  if (!actual) return <Navigate to="/inventarios/resumen" replace />
  const Contenido = actual.c

  return (
    <CtxInventario.Provider value={{ saldos, cargando, error, recargar, abrirArticulo: id => setFicha(id) }}>
      <section className="space-y-5">
        <TituloSeccion icono="fa-warehouse" titulo="Inventarios · Kardex de bodega"
          subtitulo="Saldo = conteo inicial del 1 de agosto + entradas − salidas. Nada se borra: los movimientos se anulan con motivo." />
        <div className="bg-slate-100 p-1.5 rounded-2xl border border-slate-200 flex flex-nowrap sm:flex-wrap gap-1 overflow-x-auto custom-scrollbar">
          {visibles.map(p => (
            <button key={p.k} onClick={() => nav(`/inventarios/${p.k}`)}
              className={'py-2 px-3 rounded-xl text-xs font-bold transition flex items-center gap-1.5 whitespace-nowrap shrink-0 ' + (p.k === actual.k ? 'bg-industrial-navy text-white shadow-md' : 'text-slate-600 hover:text-slate-900 hover:bg-white')}>
              <i className={`fa-solid ${p.icono}`} />{p.n}
              {p.proxima && <span className="text-[9px] font-black bg-slate-300/70 text-slate-600 rounded px-1">3c</span>}
            </button>
          ))}
        </div>
        {error && <Aviso tipo="mal">{error}</Aviso>}
        {Contenido
          ? (cargando && actual.k !== 'importar' ? <Cargando texto="Cargando inventario…" /> : <div key={actual.k}><Contenido /></div>)
          : (
            <div className="tarjeta p-8 text-center space-y-2">
              <i className={`fa-solid ${actual.icono} text-3xl text-slate-300`} />
              <h3 className="font-extrabold text-industrial-navy">{actual.n}</h3>
              <p className="text-xs text-slate-500 max-w-lg mx-auto">{actual.proxima}</p>
              <p className="text-[11px] font-bold text-slate-400 uppercase">Llega en la entrega 3c</p>
            </div>
          )}
      </section>
      {ficha !== undefined && <FichaArticulo id={ficha} onCerrar={() => setFicha(undefined)} onGuardado={recargar} />}
    </CtxInventario.Provider>
  )
}
