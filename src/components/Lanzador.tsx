// Pantalla de inicio con las cápsulas como botones grandes, agrupadas y con buscador.
import { useState } from 'react'
import { Link } from 'react-router-dom'
import type { ItemMenu } from '../lib/menu'
import { norm } from '../lib/inventario'

const GRUPOS: { n: string; icono: string; k: string[] }[] = [
  { n: 'Operación del taller', icono: 'fa-screwdriver-wrench', k: ['ot', 'mecanica', 'soldadura', 'tareas', 'friccion', 'tablero_dia', 'rescates', 'misrescates'] },
  { n: 'Flota y control', icono: 'fa-truck-fast', k: ['flota', 'actas'] },
  { n: 'Bodega y compras', icono: 'fa-boxes-stacked', k: ['bodega', 'bodega_soldadura', 'bodega_controlistas', 'inventarios', 'compras'] },
  { n: 'Personal', icono: 'fa-users-gear', k: ['perfil', 'produccion', 'tempario', 'historial', 'calendario', 'tecnicos', 'personal', 'rrhh', 'nomina', 'contactos', 'mensajes'] },
  { n: 'Gestión', icono: 'fa-chart-pie', k: ['ventas', 'cartera', 'tableros', 'costo_km'] },
  { n: 'Sistema', icono: 'fa-gear', k: ['portal', 'manual', 'bitacora', 'maestros'] }
]

// Frase corta de cada cápsula (si el menú no trae una)
const DESC: Record<string, string> = {
  ot: 'Abrir, seguir y cerrar las órdenes de trabajo.', mecanica: 'Panel de cápsulas del taller de mecánica.', soldadura: 'Panel de cápsulas del taller de soldadura.',
  tareas: 'Los trabajos que tiene asignados.', friccion: 'Zapatas, tambores, discos y embragues.', tablero_dia: 'Lo que pasa hoy en el taller (televisor).',
  rescates: 'Auxilios a unidades en ruta.', misrescates: 'Los rescates en los que participó.', flota: 'Unidades, parados, cuadrilla y fichas técnicas.',
  actas: 'Entrega y recepción de unidades con firmas.', bodega: 'Despachos de repuestos a las OT abiertas.', bodega_soldadura: 'Insumos de soldadura: transferir, usar y devolver.', bodega_controlistas: 'Lo que llevan los controlistas para atender unidades fuera.',
  inventarios: 'Kardex: saldos, movimientos, conteos y cierre.', compras: 'Solicitudes, cotizaciones, análisis y caja chica.', perfil: 'Sus datos, su historial y su producción.',
  produccion: 'Sus horas estándar del período.', tempario: 'Horas estándar de cada trabajo.', historial: 'Los trabajos que ha hecho.', calendario: 'Vacaciones, días libres y permisos.',
  personal: 'Asistencia, ausencias, horas extras y saldos.', nomina: 'Nómina con pisos y costo de la hora hombre.', contactos: 'Teléfonos del personal del taller.', mensajes: 'Chat interno: General y mensajes privados.',
  costo_km: 'Costo de mantenimiento por km (solo maestro).', ventas: 'Cotizaciones a clientes externos.', cartera: 'Facturas por pagar y plan de pagos.', tableros: 'Indicadores y reportes en Excel o PDF.',
  portal: 'Cotizaciones, proformas y facturas.', manual: 'Cómo usar el sistema, por tipo de usuario.', maestros: 'Catálogos, usuarios y parámetros.'
}

export default function Lanzador({ items }: { items: ItemMenu[] }) {
  const [q, setQ] = useState('')
  const lista = items.filter(m => m.k !== 'inicio')
  const t = norm(q)
  const vis = lista.filter(m => !t || norm(`${m.n} ${DESC[m.k] || m.descripcion || ''}`).includes(t))
  const usados = new Set(GRUPOS.flatMap(g => g.k))
  const grupos = [...GRUPOS, { n: 'Otros', icono: 'fa-circle', k: lista.filter(m => !usados.has(m.k)).map(m => m.k) }]
    .map(g => ({ ...g, items: g.k.map(k => vis.find(m => m.k === k)).filter((m): m is ItemMenu => !!m) })).filter(g => g.items.length)
  return (
    <div className="space-y-5" data-lanzador>
      <div className="flex flex-wrap items-center gap-3">
        <h3 className="font-extrabold text-industrial-navy text-base flex-1"><i className="fa-solid fa-grip mr-2 text-industrial-red" />¿A dónde quiere ir?</h3>
        {lista.length > 6 && <input className="campo-texto w-full sm:w-72" placeholder="Buscar una cápsula…" aria-label="Buscar una cápsula" value={q} onChange={e => setQ(e.target.value)} />}
      </div>
      {grupos.map(g => (
        <div key={g.n} className="space-y-2">
          {grupos.length > 1 && <p className="text-[11px] font-black uppercase tracking-widest text-slate-400"><i className={`fa-solid ${g.icono} mr-1.5`} />{g.n}</p>}
          <div className="grid grid-cols-2 sm:grid-cols-3 lg:grid-cols-4 2xl:grid-cols-5 gap-3">
            {g.items.map(m => (
              <Link key={m.k} to={m.ruta} data-capsula={m.k}
                className="group bg-white border border-slate-200 rounded-2xl p-4 shadow-sm hover:shadow-lg hover:-translate-y-0.5 hover:border-industrial-red transition flex flex-col gap-2 min-h-[120px]">
                <span className="w-11 h-11 rounded-xl bg-industrial-navy group-hover:bg-industrial-red transition flex items-center justify-center shrink-0"><i className={`fa-solid ${m.icono} text-white text-lg`} /></span>
                <span className="font-extrabold text-sm text-slate-800 leading-tight">{m.n}</span>
                <span className="text-[11px] text-slate-500 leading-snug">{DESC[m.k] || m.descripcion || ''}</span>
              </Link>
            ))}
          </div>
        </div>
      ))}
      {!grupos.length && <p className="text-xs text-slate-400">Ninguna cápsula con “{q}”.</p>}
    </div>
  )
}
