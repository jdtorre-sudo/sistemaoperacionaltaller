// Módulo Inventarios: el kardex de bodega con sus mismas pestañas (referencias/kardex_bodega.html).
import { createContext, useCallback, useContext, useEffect, useRef, useState } from 'react'
import { Navigate, useNavigate, useParams } from 'react-router-dom'
import { useSesion } from '../lib/sesion'
import { leerSaldos, type SaldoArticulo } from '../lib/inventario'
import { cargarFoto, fotoGuardada, parteCambiada, type Foto, type ParteFoto } from '../lib/motor'
import { mensajeError } from '../lib/supabase'
import { Aviso, Cargando, TituloSeccion } from '../components/ui'
import Resumen from './inventario/Resumen'
import SaldoInicial from './inventario/SaldoInicial'
import Movimientos from './inventario/Movimientos'
import SaldoActual from './inventario/SaldoActual'
import Importar from './inventario/Importar'
import Componentes from './inventario/Componentes'
import Baterias from './inventario/Baterias'
import Conteos from './inventario/Conteos'
import Cierre from './inventario/Cierre'
import { Compras, Herramientas, Perdidas } from './inventario/Registros'
import ListasAjustes from './inventario/ListasAjustes'
import { FichaArticulo } from './inventario/FichaArticulo'

interface Pestana { k: string; n: string; icono: string; c: () => JSX.Element | null; soloMaestro?: boolean; foto?: boolean }

const PESTANAS: Pestana[] = [
  { k: 'resumen', n: 'Resumen', icono: 'fa-chart-line', c: Resumen, foto: true },
  { k: 'inicial', n: 'Saldo inicial 1-ago', icono: 'fa-calendar-day', c: SaldoInicial },
  { k: 'movimientos', n: 'Movimientos', icono: 'fa-arrow-right-arrow-left', c: Movimientos },
  { k: 'saldo', n: 'Saldo actual', icono: 'fa-boxes-stacked', c: SaldoActual },
  { k: 'componentes', n: 'Registro de componentes', icono: 'fa-gears', c: Componentes, foto: true },
  { k: 'baterias', n: 'Baterías', icono: 'fa-car-battery', c: Baterias }, // 117: control por número de serie
  { k: 'conteos', n: 'Conteos', icono: 'fa-clipboard-check', c: Conteos }, // 105: sin esperar el kardex completo
  { k: 'cierre', n: 'Comparación mensual', icono: 'fa-scale-balanced', c: Cierre, foto: true },
  { k: 'compras', n: 'Compras (histórico kardex)', icono: 'fa-cart-shopping', c: Compras, foto: true },
  { k: 'herramientas', n: 'Herramientas', icono: 'fa-wrench', c: Herramientas, foto: true },
  { k: 'perdidas', n: 'Pérdida de insumos', icono: 'fa-triangle-exclamation', c: Perdidas, foto: true },
  { k: 'ajustes', n: 'Listas y ajustes', icono: 'fa-sliders', c: ListasAjustes, foto: true },
  { k: 'importar', n: 'Importar kardex', icono: 'fa-file-import', c: Importar, soloMaestro: true }
]

// ---------------------------------------------------------------- Datos compartidos entre pestañas
interface Ctx {
  saldos: SaldoArticulo[]; cargando: boolean; error: string | null
  recargar: () => Promise<void>
  abrirArticulo: (id: string | null) => void
  /** Foto completa del kardex para los cálculos (cuadre, componentes, despachos, reportes). */
  foto: Foto | null
  /** Sin partes: todo. Con partes: solo lo que cambió (más rápido). */
  recargarFoto: (partes?: ParteFoto[]) => Promise<void>
  /** Cambia la foto en memoria sin volver a leer todo (después de guardar una celda). */
  parcheFoto: (f: (F: Foto) => void, parte: ParteFoto) => void
}
export const CtxInventario = createContext<Ctx>({
  saldos: [], cargando: true, error: null, recargar: async () => undefined, abrirArticulo: () => undefined,
  foto: null, recargarFoto: async () => undefined, parcheFoto: () => undefined
})
export const useInventario = () => useContext(CtxInventario)

export default function Inventarios() {
  const { pestana } = useParams()
  const nav = useNavigate()
  const { tiene, esMaestro } = useSesion()
  const [saldos, setSaldos] = useState<SaldoArticulo[]>([])
  const [cargando, setCargando] = useState(true)
  const [error, setError] = useState<string | null>(null)
  const [ficha, setFicha] = useState<string | null | undefined>(undefined)
  const [foto, setFoto] = useState<Foto | null>(null)
  const pidiendo = useRef(false)

  const recargar = useCallback(async () => {
    try { setError(null); setSaldos(await leerSaldos(true)) } catch (e) { setError((e as Error).message) } finally { setCargando(false) }
  }, [])
  // 105: cada cambio local sube este contador; si una carga completa empezó antes, se repite para no pisar lo nuevo
  const cambios = useRef(0)
  const recargarFoto = useCallback(async (partes?: ParteFoto[]) => {
    try {
      if (partes) { cambios.current++; setFoto(await cargarFoto(partes)); return }
      for (let i = 0; i < 2; i++) { const antes = cambios.current; const f = await cargarFoto(); if (antes === cambios.current) { setFoto(f); return } }
    } catch (e) { setError(mensajeError(e)) }
  }, [])
  const parcheFoto = useCallback((f: (F: Foto) => void, parte: ParteFoto) => {
    cambios.current++; parteCambiada(parte)
    setFoto(prev => { if (!prev) return prev; const n: Foto = { ...prev, conteos: new Map(prev.conteos), tomaLineas: [...prev.tomaLineas], version: Date.now() }; f(n); return n })
  }, [])
  useEffect(() => { void recargar() }, [recargar])

  const visibles = PESTANAS.filter(p => !p.soloMaestro || esMaestro)
  const actual = visibles.find(p => p.k === pestana)
  useEffect(() => {
    // 105: se muestra al instante la última foto guardada en el equipo y se actualiza por detrás
    if (actual?.foto && !foto && !pidiendo.current) {
      pidiendo.current = true
      void fotoGuardada().then(g => { if (g) setFoto(prev => prev || g) }).then(() => recargarFoto()).finally(() => { pidiendo.current = false })
    }
  }, [actual, foto, recargarFoto])

  if (!esMaestro && !tiene('bodega')) return <Aviso tipo="alerta">Inventarios es para bodega y el maestro.</Aviso>
  if (!actual) return <Navigate to="/inventarios/resumen" replace />
  const Contenido = actual.c
  const listo = actual.k === 'importar' || (!cargando && (!actual.foto || foto))

  // Al guardar algo que mueve saldos, se refrescan los saldos y la foto
  const recargarTodo = async () => { await Promise.all([recargar(), foto ? recargarFoto(['saldos', 'movs']) : null]) } // a la vez: los saldos se bajan una vez

  return (
    <CtxInventario.Provider value={{ saldos, cargando, error, recargar: recargarTodo, abrirArticulo: id => setFicha(id), foto, recargarFoto, parcheFoto }}>
      <section className="space-y-5">
        <TituloSeccion icono="fa-warehouse" titulo="Inventarios · Kardex de bodega"
          subtitulo="Saldo = conteo inicial del 1 de agosto + entradas − salidas. Nada se borra: los movimientos se anulan con motivo." />
        <div className="bg-slate-100 p-1.5 rounded-2xl border border-slate-200 flex flex-nowrap sm:flex-wrap gap-1 overflow-x-auto custom-scrollbar">
          {visibles.map(p => (
            <button key={p.k} onClick={() => nav(`/inventarios/${p.k}`)}
              className={'py-2 px-3 rounded-xl text-xs font-bold transition flex items-center gap-1.5 whitespace-nowrap shrink-0 ' + (p.k === actual.k ? 'bg-industrial-navy text-white shadow-md' : 'text-slate-600 hover:text-slate-900 hover:bg-white')}>
              <i className={`fa-solid ${p.icono}`} />{p.n}
            </button>
          ))}
        </div>
        {error && <Aviso tipo="mal">{error}</Aviso>}
        {listo ? <div key={actual.k}><Contenido /></div> : <Cargando texto={actual.foto ? 'Cargando el kardex completo (movimientos, conteos, componentes y km de Hunter)…' : 'Cargando inventario…'} />}
      </section>
      {ficha !== undefined && <FichaArticulo id={ficha} onCerrar={() => setFicha(undefined)} onGuardado={recargarTodo} />}
    </CtxInventario.Provider>
  )
}
