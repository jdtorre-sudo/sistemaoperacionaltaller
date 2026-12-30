/* eslint-disable @typescript-eslint/no-explicit-any */
// 128: el maestro revisa cuándo ingresó cada usuario del taller y qué hizo (desde la bitácora de auditoría).
import { useEffect, useMemo, useState } from 'react'
import { supabase, mensajeError } from '../lib/supabase'
import { fechaHora, hoyISO, nombreRol } from '../lib/formato'
import { cambiosBitacora } from '../lib/bitacoraCambios'
import { exportarExcel } from '../lib/tableros'
import { Aviso, Cargando, TituloSeccion } from '../components/ui'

const ROLES_TALLER = ['tecnico', 'supervisor', 'lider_taller', 'gerente', 'ventas', 'controlista', 'bodega', 'bodega_soldadura', 'jefe_montacargas', 'compras']
const TABLAS: Record<string, string> = {
  ordenes_trabajo: 'Orden de trabajo', ot_historial_estados: 'Estado de OT', ot_trabajos: 'Trabajo de OT', ot_trabajo_tecnicos: 'Técnico en trabajo', ot_repuestos: 'Repuesto despachado', ot_solicitudes: 'Solicitud del chofer',
  ot_hallazgos: 'Hallazgo', ot_control_calidad: 'Control de calidad', ot_actas_entrega: 'Acta de entrega', ot_cierres_area: 'Cierre de área', movimientos_inventario: 'Kardex',
  compras_solicitudes: 'Solicitud de compra', compras_lineas: 'Línea de compra', compras_recepciones: 'Recepción de compra', compras_recepcion_items: 'Artículo recibido',
  vehiculos: 'Vehículo', actas: 'Acta', asistencia: 'Asistencia', ausencias: 'Ausencia', novedades: 'Novedad', ventas_cotizaciones: 'Cotización de venta',
  soldadura_movimientos: 'Bodega de soldadura', ot_repuestos_devoluciones: 'Devolución de repuesto', ot_repuestos_cambios: 'Cambio de repuesto', usuarios: 'Usuario', tecnicos: 'Técnico'
}
const ACC: Record<string, string> = { crear: 'Creó', insert: 'Creó', modificar: 'Cambió', actualizar: 'Cambió', update: 'Cambió', anular: 'Anuló', delete: 'Borró' }
const nTabla = (t: string) => TABLAS[t] || t.replace(/_/g, ' ')
const masDias = (d: string, n: number) => { const x = new Date(d + 'T12:00:00'); x.setDate(x.getDate() + n); return x.toISOString().slice(0, 10) }

export default function Ingresos() {
  const [desde, setDesde] = useState(masDias(hoyISO(), -6)); const [hasta, setHasta] = useState(hoyISO())
  const [rol, setRol] = useState(''); const [q, setQ] = useState('')
  const [filas, setFilas] = useState<any[] | null>(null); const [error, setError] = useState('')
  const [sel, setSel] = useState<string | null>(null)
  useEffect(() => {
    setFilas(null); setError('')
    void supabase.rpc('actividad_usuarios', { p_desde: desde, p_hasta: hasta }).then(r => { if (r.error) setError(mensajeError(r.error)); else setFilas(r.data || []) })
  }, [desde, hasta])
  const vis = useMemo(() => (filas || []).filter(f => (rol ? f.rol === rol : ROLES_TALLER.includes(f.rol) || f.rol === 'maestro')
    && (!q || f.nombre.toLowerCase().includes(q.toLowerCase()))), [filas, rol, q])
  const nombres = useMemo(() => Object.fromEntries((filas || []).map(f => [f.usuario_id, f.nombre])), [filas])
  const persona = (filas || []).find(f => f.usuario_id === sel)
  return (
    <section className="space-y-4">
      <TituloSeccion icono="fa-user-clock" titulo="Ingresos y actividad" subtitulo="Cuándo entró cada usuario al sistema y qué hizo. Un ingreso cuenta al poner la clave o al volver a abrir el sistema después de 2 horas.">
        <button type="button" className="btn-gris" disabled={!vis.length} onClick={() => exportarExcel(`ingresos_${desde}_${hasta}`, 'Ingresos y actividad', `Del ${desde} al ${hasta}`, [['Usuarios', vis.length], ['Ingresos', vis.reduce((s, f) => s + f.ingresos, 0)]],
          [{ titulo: 'Ingresos', cab: ['Usuario', 'Rol', 'Ingresos', 'Último ingreso', 'Visto por última vez', 'Acciones'], num: [2, 5], filas: vis.map(f => [f.nombre, nombreRol(f.rol), f.ingresos, f.ultimo_ingreso ? fechaHora(f.ultimo_ingreso) : '', f.ultimo_visto ? fechaHora(f.ultimo_visto) : '', f.acciones]) }])}><i className="fa-solid fa-file-excel" />Excel</button>
      </TituloSeccion>
      <div className="flex flex-wrap items-center gap-2 text-xs">
        <label className="flex items-center gap-1">Desde <input type="date" className="campo-texto !py-1 w-auto" value={desde} onChange={e => setDesde(e.target.value)} /></label>
        <label className="flex items-center gap-1">Hasta <input type="date" className="campo-texto !py-1 w-auto" value={hasta} onChange={e => setHasta(e.target.value)} /></label>
        <select aria-label="Rol" className="campo-texto !py-1 !w-auto" value={rol} onChange={e => setRol(e.target.value)}><option value="">Todo el taller</option>{ROLES_TALLER.map(r => <option key={r} value={r}>{nombreRol(r)}</option>)}</select>
        <input className="campo-texto !py-1 w-48" placeholder="Buscar persona…" value={q} onChange={e => setQ(e.target.value)} />
      </div>
      {error && <Aviso tipo="mal">{error}</Aviso>}
      {!filas ? <Cargando /> :
        <div className="tarjeta overflow-x-auto">
          <table className="w-full text-xs" data-tabla-ingresos>
            <thead className="bg-slate-50 text-slate-500"><tr><th className="text-left p-2">Usuario</th><th className="text-left">Rol</th><th className="text-right">Ingresos</th><th className="text-left pl-3">Último ingreso</th><th className="text-left">Visto por última vez</th><th className="text-right pr-3">Acciones</th><th /></tr></thead>
            <tbody>{vis.map(f => (
              <tr key={f.usuario_id} className={'border-t border-slate-100 ' + (sel === f.usuario_id ? 'bg-sky-50' : '')} data-ingreso-usuario={f.nombre}>
                <td className="p-2 font-bold">{f.nombre}{!f.activo && <span className="text-red-600 font-normal"> (inactivo)</span>}</td><td>{nombreRol(f.rol)}</td>
                <td className={'text-right font-bold ' + (f.ingresos ? '' : 'text-slate-300')}>{f.ingresos}</td>
                <td className="pl-3">{f.ultimo_ingreso ? fechaHora(f.ultimo_ingreso) : <span className="text-slate-300">no entró</span>}</td><td>{f.ultimo_visto ? fechaHora(f.ultimo_visto) : ''}</td>
                <td className="text-right pr-3">{f.acciones}</td>
                <td><button type="button" className="text-industrial-blue font-bold hover:underline" data-ver-actividad={f.nombre} onClick={() => setSel(sel === f.usuario_id ? null : f.usuario_id)}>{sel === f.usuario_id ? 'Ocultar' : 'Ver qué hizo'}</button></td>
              </tr>))}</tbody>
          </table>
          {!vis.length && <p className="p-3 text-slate-400 text-xs">Nadie en este filtro.</p>}
        </div>}
      {sel && persona && <DetalleUsuario usuario={persona} desde={desde} hasta={hasta} nombres={nombres} />}
    </section>
  )
}

function DetalleUsuario({ usuario, desde, hasta, nombres }: { usuario: any; desde: string; hasta: string; nombres: Record<string, string> }) {
  const [d, setD] = useState<{ ingresos: any[]; acciones: any[] } | null>(null); const [error, setError] = useState('')
  useEffect(() => {
    setD(null)
    void supabase.rpc('actividad_usuario', { p_usuario: usuario.usuario_id, p_desde: desde, p_hasta: hasta }).then(r => { if (r.error) setError(mensajeError(r.error)); else setD(r.data || { ingresos: [], acciones: [] }) })
  }, [usuario.usuario_id, desde, hasta])
  if (error) return <Aviso tipo="mal">{error}</Aviso>
  if (!d) return <Cargando />
  // agrupa acciones por día
  const porDia: Record<string, any[]> = {}
  for (const a of d.acciones) (porDia[a.fecha_hora.slice(0, 10)] ||= []).push(a)
  return (
    <div className="grid lg:grid-cols-3 gap-4" data-detalle-actividad>
      <div className="tarjeta p-4 space-y-2">
        <h3 className="font-extrabold text-industrial-navy text-sm"><i className="fa-solid fa-right-to-bracket mr-1" />Ingresos de {usuario.nombre}</h3>
        {!d.ingresos.length && <p className="text-xs text-slate-400">No ingresó en estas fechas.</p>}
        {d.ingresos.map((i: any) => <p key={i.inicio} className="text-xs border-b border-slate-100 pb-1"><b>{fechaHora(i.inicio)}</b>{i.ultimo_visto && i.ultimo_visto !== i.inicio ? ` → visto hasta ${fechaHora(i.ultimo_visto).slice(-5)}` : ''}<br /><span className="text-slate-500">{i.tipo === 'clave' ? 'Con clave' : 'Volvió a abrir'}{i.dispositivo ? ` · ${i.dispositivo}` : ''}</span></p>)}
      </div>
      <div className="tarjeta p-4 space-y-3 lg:col-span-2">
        <h3 className="font-extrabold text-industrial-navy text-sm"><i className="fa-solid fa-list-check mr-1" />Qué hizo ({d.acciones.length}{d.acciones.length >= 1000 ? '+, se muestran las últimas 1000' : ''})</h3>
        {!d.acciones.length && <p className="text-xs text-slate-400">Sin acciones registradas en estas fechas.</p>}
        {Object.entries(porDia).map(([dia, lista]) => (
          <div key={dia} className="space-y-1">
            <p className="etiqueta">{dia}</p>
            {lista.map((a: any, k: number) => { const ch = cambiosBitacora(a, nombres)
              return <div key={k} className="text-xs border-l-2 border-slate-200 pl-2" data-accion>
                <span className="font-mono text-slate-400">{fechaHora(a.fecha_hora).slice(-5)}</span> <b>{ACC[a.accion] || a.accion}</b> {nTabla(a.tabla).toLowerCase()}{a.ref ? <span className="text-slate-600"> · {a.ref}</span> : ''}
                {ch.length > 0 && <span className="text-slate-500"> — {ch.slice(0, 4).map(c => `${c.campo}: ${c.antes} → ${c.despues}`).join('; ')}{ch.length > 4 ? '…' : ''}</span>}
              </div> })}
          </div>))}
      </div>
    </div>
  )
}
