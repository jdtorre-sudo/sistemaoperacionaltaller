import { useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import { supabase } from '../lib/supabase'
import { useSesion } from '../lib/sesion'
import { PERMISOS_EXTRA, ROLES, nombrePermiso } from '../lib/formato'
import { Kpi, Pildora, TituloSeccion } from '../components/ui'
import Lanzador from '../components/Lanzador'
import { menuDe } from '../lib/menu'

const FASES = [
  { n: 1, t: 'Login, roles y permisos + Maestros', d: 'Técnicos, vehículos, choferes, catálogos de mecánica y soldadura, listas y parámetros.' },
  { n: 2, t: 'OT por segmentos + ambientes Mecánica y Soldadura', d: 'Cápsulas, novedades y observaciones de técnicos.' },
  { n: 3, t: 'Inventarios', d: 'Importar el kardex, verificar saldos, pantalla de bodega, salida automática desde la OT y costos.' },
  { n: 4, t: 'Terceros, control de calidad y cierre', d: 'Cotizaciones, acta de entrega y cierre de OT.' },
  { n: 5, t: 'Gestión de personal', d: 'Asistencia, novedades, días libres y vacaciones.' },
  { n: 6, t: 'Tableros, reportes y portal del técnico', d: 'Producción, indicadores y directorio de contactos.' },
  { n: 7, t: 'Compras', d: 'Solicitudes, cotizaciones, aprobación, OC de Alpwin, recepción al kardex y facturas.' },
  { n: 8, t: 'Actas de unidades y llantas', d: 'Controlista: entrega y recepción con accesorios, llantas y daños; descuentos a choferes; llantas en la OT.' },
  { n: 9, t: 'Rescates, proveedores y ajustes', d: 'Rescates en ruta, portal de proveedores y pendiente por facturar, reparaciones, factura XML, aprobación de cambios de bodega y control de saldo.' },
  { n: 10, t: 'Caja chica', d: 'Dentro de Compras: fondo de $300, tope de $40 por gasto, vales con rendición, repuestos e insumos que entran al kardex y reposición aprobada por el maestro.' },
  { n: 11, t: 'Líder de taller, bodega de soldadura y nómina', d: 'Pestañas en Mecánica y Soldadura, horas en formato 1:20, rol Líder de taller, bodega de soldadura, horas extras, nómina con pisos y costo de la hora hombre, e impresión de la OT por segmentos.' },
  { n: 12, t: 'Ventas, flota, cuadrilla y cartera', d: 'Gerente de mantenimiento, ventas de servicios con márgenes, ficha del vehículo, tabla de parados, cuadrilla y listas para asignación, tablero de atención del día y cartera por pagar con retenciones y plan de pagos.' },
  { n: 13, t: 'Cuánto comprar y ficha técnica', d: 'Análisis de compras (consumo, tendencia, tiempo de entrega real, lo ya pedido, ABC, precios y gasto) con “Pedir lo sugerido”, y ficha técnica de aceite y filtros por modelo con excepción por carro y plantilla de Excel.' },
  { n: 14, t: 'Taller de fricción', d: 'Reconstrucción de zapatas, tambores, discos y embragues: órdenes FR desde la OT o para stock, insumos desde bodega, entrega a la OT o al kardex, técnico con sueldo fijo e indicadores con el ahorro frente a la pieza nueva.' }
]

const contar = async (tabla: string, filtro?: (q: any) => any) => {
  let q = supabase.from(tabla).select('id', { count: 'exact', head: true })
  if (filtro) q = filtro(q)
  return (await q).count ?? 0
}

export default function Inicio() {
  const { perfil, tiene } = useSesion()
  const [n, setN] = useState<Record<string, number>>({})
  const [actasNov, setActasNov] = useState<any[]>([])
  const [descPend, setDescPend] = useState(0)
  useEffect(() => {
    if (tiene('operar_ot') || tiene('gestion_personal')) {
      const desde = new Date(Date.now() - 15 * 864e5).toISOString()
      supabase.from('v_actas').select('id, numero, fecha_hora, codigo, conductor, novedades, descuento, ot_numero, orden_trabajo_id').eq('tipo', 'recepcion').eq('anulado', false)
        .gt('novedades', 0).gte('fecha_hora', desde).order('fecha_hora', { ascending: false }).limit(8).then(r => setActasNov(r.data || []))
      contar('actas_novedades', q => q.eq('tipo', 'accesorio').eq('descuento', 'pendiente').eq('anulado', false)).then(setDescPend).catch(() => undefined)
    }
    if (['maestro', 'gerente', 'supervisor'].includes(perfil?.rol || '')) Promise.all([
      contar('tecnicos', q => q.eq('activo', true)), contar('vehiculos', q => q.eq('estado', 'activo')),
      contar('sistemas', q => q.eq('activo', true).eq('taller', 'soldadura')), contar('sistemas', q => q.eq('activo', true).eq('taller', 'mecanica')),
      contar('intervenciones', q => q.eq('activo', true))
    ]).then(([tec, veh, sol, mec, int]) => setN({ tec, veh, sol, mec, int })).catch(() => undefined)
  }, [])
  if (!perfil) return null
  const extras = perfil.permisos_extra || []
  const jefe = ['maestro', 'gerente', 'supervisor'].includes(perfil.rol)
  return (
    <section className="space-y-6">
      <TituloSeccion icono="fa-house" titulo={`Bienvenido, ${perfil.nombre_completo.split(' ')[0]}`}
        subtitulo={ROLES.find(r => r.k === perfil.rol)?.d}>
        {(perfil.rol === 'maestro' || tiene('editar_catalogos')) && <Link to="/maestros" className="btn-rojo"><i className="fa-solid fa-database" />Ir a Maestros</Link>}
      </TituloSeccion>

      {(actasNov.length > 0 || descPend > 0) && (
        <div className="tarjeta p-4 border-l-4 border-l-industrial-red space-y-2" data-aviso-actas>
          <div className="flex flex-wrap items-center gap-2"><i className="fa-solid fa-file-signature text-industrial-red" /><h3 className="font-extrabold text-industrial-navy text-sm flex-1">Novedades de las actas de recepción (últimos 15 días)</h3>
            {descPend > 0 && <Link to="/actas/descuentos" className="btn-gris !py-1 text-xs">{descPend} descuento(s) pendiente(s)</Link>}</div>
          {actasNov.map(a => (
            <div key={a.id} className="flex flex-wrap items-center gap-2 text-xs">
              <Link to={`/actas/ver/recepcion/${a.id}`} className="font-mono font-bold text-industrial-blue">{a.numero}</Link><b>{a.codigo}</b><span>{a.conductor}</span>
              <span className="text-industrial-red font-bold">{a.novedades} novedad(es)</span>
              {a.ot_numero && <Link to={`/ot/${a.orden_trabajo_id}`} className="text-industrial-blue">→ hallazgos en {a.ot_numero}</Link>}
            </div>))}
        </div>)}

      <Lanzador items={menuDe(perfil, tiene)} />

      {jefe && <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-4">
        <Kpi titulo="Técnicos activos" valor={n.tec ?? '—'} icono="fa-user-gear" />
        <Kpi titulo="Vehículos activos" valor={n.veh ?? '—'} icono="fa-truck-front" tono="verde" />
        <Kpi titulo="Cápsulas sold. / mec." valor={n.sol === undefined ? '—' : `${n.sol} / ${n.mec}`} icono="fa-cubes" tono="rojo" />
        <Kpi titulo="Intervenciones en catálogo" valor={n.int ?? '—'} icono="fa-clock" tono="ambar" />
      </div>}

      <div className="grid grid-cols-1 md:grid-cols-3 gap-6">
        {jefe && <div className="md:col-span-2 bg-slate-50 p-5 rounded-3xl border border-slate-200 space-y-3">
          <h4 className="text-xs font-extrabold text-slate-700 uppercase">Plan de construcción</h4>
          {FASES.map(f => (
            <div key={f.n} className="bg-white p-3.5 rounded-2xl border border-slate-200 flex justify-between items-center gap-3 text-xs">
              <div><p className="font-bold text-slate-800">Fase {f.n}. {f.t}</p><p className="text-[11px] text-slate-500">{f.d}</p></div>
              {f.n <= 6 ? <Pildora tipo="ok">LISTA</Pildora> : f.n >= 7 ? <Pildora tipo="info">EN REVISIÓN</Pildora> : <Pildora tipo="neutro">PENDIENTE</Pildora>}
            </div>
          ))}
        </div>}
        <div className="bg-blue-50/60 p-5 rounded-3xl border border-blue-200 space-y-3 text-xs">
          <h4 className="text-xs font-extrabold text-industrial-blue uppercase">Sus permisos</h4>
          <p><b>Rol:</b> {ROLES.find(r => r.k === perfil.rol)?.n}</p>
          <p className="font-bold text-slate-600">Permisos extra:</p>
          {perfil.rol === 'maestro' ? <p className="text-slate-500">El maestro tiene todos los permisos.</p>
            : extras.length ? <div className="flex flex-wrap gap-1">{extras.map(p => <Pildora key={p} tipo="info">{nombrePermiso(p)}</Pildora>)}</div>
            : <p className="text-slate-500">Ninguno.</p>}
          <p className="text-[11px] text-slate-500">Los permisos se aplican en la base de datos. Los asigna el maestro en Maestros → Usuarios. Disponibles: {PERMISOS_EXTRA.map(p => p.n).join(', ')}.</p>
        </div>
      </div>
    </section>
  )
}
