/* eslint-disable @typescript-eslint/no-explicit-any */
// Comisiones (061, solo maestro): vendedores con la tabla por venta y margen, técnicos por la mano de obra
// que hicieron y jefe administrativo por la utilidad del mes. Sobre lo facturado.
import { useEffect, useState } from 'react'
import { useSesion } from '../lib/sesion'
import { supabase, ok, mensajeError } from '../lib/supabase'
import { fecha } from '../lib/formato'
import { fM, fN } from '../lib/inventario'
import { exportarExcel, exportarPDF } from '../lib/tableros'
import { Aviso, Campo, Cargando, Kpi, Modal, Pildora, TituloSeccion, useToast } from '../components/ui'
import { BotonesExportar } from '../components/Tableros'

type R = any
const mesActual = () => new Date().toISOString().slice(0, 7)
const PARAMS: { k: string; n: string; u: string }[] = [
  { k: 'comision_venta_minima', n: 'Venta mínima del mes para cobrar', u: '$' }, { k: 'comision_venta_alta', n: 'Venta alta: más de', u: '$' },
  { k: 'comision_pct_venta_media', n: 'Bono por venta media', u: '%' }, { k: 'comision_pct_venta_alta', n: 'Bono por venta alta', u: '%' },
  { k: 'comision_margen_minimo', n: 'Margen mínimo (debajo no paga)', u: '%' }, { k: 'comision_margen_alto', n: 'Margen alto desde', u: '%' },
  { k: 'comision_pct_margen_medio', n: 'Bono por margen medio', u: '%' }, { k: 'comision_pct_margen_alto', n: 'Bono por margen alto', u: '%' },
  { k: 'comision_tecnico_pct_mo', n: 'Técnico: % de su mano de obra facturada', u: '%' }, { k: 'comision_jefe_pct_utilidad', n: 'Jefe adm.: % de la utilidad bruta del mes', u: '%' }]

export default function Comisiones() {
  const { perfil } = useSesion()
  const toast = useToast()
  const [mes, setMes] = useState(mesActual())
  const [d, setD] = useState<R | null>(null)
  const [error, setError] = useState('')
  const [param, setParam] = useState<R | null>(null)
  const [usuarios, setUsuarios] = useState<R[]>([])
  const cargar = () => { setD(null); setError(''); supabase.rpc('comisiones_mes', { p_mes: mes + '-01' }).then(r => setD(ok(r) as R), e => setError(mensajeError(e))) }
  useEffect(() => { cargar() }, [mes])
  useEffect(() => { supabase.from('usuarios').select('id, nombre_completo, rol').eq('activo', true).neq('rol', 'proveedor').order('nombre_completo').then(r => setUsuarios((r.data || []) as R[])) }, [])
  if (perfil?.rol !== 'maestro') return <Aviso tipo="alerta">Las comisiones solo las ve el maestro.</Aviso>

  async function guardarParam() {
    try {
      const p: R = { comision_jefe_usuario: param.comision_jefe_usuario || '' }
      PARAMS.forEach(x => { p[x.k] = Number(String(param[x.k]).replace(',', '.')) })
      ok(await supabase.rpc('guardar_parametros_comisiones', { p })); toast('Parámetros guardados', 'Comisiones recalculadas'); setParam(null); cargar()
    } catch (e) { toast('No se pudo guardar', mensajeError(e), 'alerta') }
  }
  const secciones = () => !d ? [] : [
    { titulo: 'Vendedores', cab: ['Vendedor', 'Facturas', 'Venta', 'Costo', 'Utilidad', 'Margen %', 'Bono venta %', 'Bono margen %', 'Total %', 'Comisión', 'Explicación'], num: [1, 2, 3, 4, 5, 6, 7, 8, 9],
      filas: d.vendedores.map((v: R) => [v.nombre, v.ventas, v.venta, v.costo, v.utilidad, v.margen_pct, v.pct_venta, v.pct_margen, v.pct_total, v.comision, v.explicacion]) },
    { titulo: 'Técnicos', cab: ['Técnico', 'Mano de obra facturada', '%', 'Comisión'], num: [1, 2, 3], filas: d.tecnicos.map((t: R) => [t.nombre, t.venta_mo, t.pct, t.comision]) },
    { titulo: 'Jefe administrativo', cab: ['Jefe', 'Venta del mes', 'Utilidad bruta', 'Margen %', '%', 'Comisión', 'Explicación'], num: [1, 2, 3, 4, 5],
      filas: [[d.jefe.nombre || '—', d.jefe.venta, d.jefe.utilidad, d.jefe.margen_pct, d.jefe.pct, d.jefe.comision, d.jefe.explicacion]] },
    { titulo: 'Facturas del mes', cab: ['Cotización', 'Factura', 'Fecha', 'Vendedor', 'Cliente', 'OT', 'Venta', 'Costo', 'Mano de obra'], num: [6, 7, 8],
      filas: d.facturas.map((f: R) => [f.numero, f.factura, fecha(f.fecha), f.vendedor, f.cliente, f.ot, f.venta, f.costo, f.venta_mo]) }]
  const kpis = (): [string, number][] => !d ? [] : [['Venta facturada', d.jefe.venta], ['Utilidad bruta', d.jefe.utilidad], ['Margen %', d.jefe.margen_pct], ['Total comisiones', d.total]]

  return (
    <section className="space-y-5" data-comisiones>
      <TituloSeccion icono="fa-sack-dollar" titulo="Comisiones" subtitulo="Sobre lo facturado del mes (cotizaciones facturadas o finalizadas, por fecha de factura). Valores sin IVA.">
        <input type="month" className="campo-texto !w-auto" aria-label="Mes" value={mes} onChange={e => setMes(e.target.value)} />
        <button className="btn-gris" data-parametros-comisiones disabled={!d} onClick={() => setParam({ ...d.parametros, comision_jefe_usuario: d.parametros.comision_jefe_usuario || '' })}><i className="fa-solid fa-sliders" />Parámetros</button>
        <BotonesExportar deshabilitado={!d} excel={() => exportarExcel(`comisiones_${mes}`, 'Comisiones', mes, kpis(), secciones())} pdf={() => exportarPDF('Comisiones', mes, kpis(), secciones(), perfil?.nombre_completo)} />
      </TituloSeccion>
      {error && <Aviso tipo="mal">{error}</Aviso>}
      {!d ? !error && <Cargando /> : <>
        <div className="grid grid-cols-2 lg:grid-cols-4 gap-3">
          <Kpi titulo="Venta facturada" valor={fM(d.jefe.venta)} icono="fa-file-invoice-dollar" />
          <Kpi titulo="Utilidad bruta" valor={fM(d.jefe.utilidad)} icono="fa-chart-line" tono="verde" />
          <Kpi titulo="Margen del mes" valor={d.jefe.margen_pct == null ? '—' : `${fN(d.jefe.margen_pct, 1)} %`} icono="fa-percent" tono="ambar" />
          <Kpi titulo="Total comisiones" valor={<span data-total-comisiones>{fM(d.total)}</span>} icono="fa-sack-dollar" tono="rojo" />
        </div>

        <div className="tarjeta p-4 space-y-3">
          <h4 className="font-extrabold text-sm text-industrial-navy"><i className="fa-solid fa-user-tie mr-1" />Vendedores</h4>
          {!d.vendedores.length ? <p className="text-xs text-slate-400 italic">Sin facturas en el mes.</p> : <div className="overflow-x-auto"><table className="w-full text-xs">
            <thead><tr className="text-left text-slate-500 bg-slate-50"><th className="p-2">Vendedor</th><th className="p-2 text-right">Venta</th><th className="p-2 text-right">Utilidad</th><th className="p-2 text-right">Margen</th><th className="p-2 text-right">Bono venta</th><th className="p-2 text-right">Bono margen</th><th className="p-2 text-right">Total</th><th className="p-2 text-right">Comisión</th><th className="p-2">Explicación</th></tr></thead>
            <tbody>{d.vendedores.map((v: R) => <tr key={v.vendedor_id || 'x'} className="border-t border-slate-100" data-vendedor={v.nombre}>
              <td className="p-2 font-bold">{v.nombre}<span className="block text-[10px] text-slate-400">{v.ventas} factura(s)</span></td>
              <td className="p-2 text-right">{fM(v.venta)}</td><td className="p-2 text-right">{fM(v.utilidad)}</td><td className="p-2 text-right">{v.margen_pct == null ? '—' : `${fN(v.margen_pct, 1)} %`}</td>
              <td className="p-2 text-right">{fN(v.pct_venta, 1)} %</td><td className="p-2 text-right">{fN(v.pct_margen, 1)} %</td><td className="p-2 text-right font-bold">{fN(v.pct_total, 1)} %</td>
              <td className="p-2 text-right font-black text-industrial-navy" data-comision>{fM(v.comision)}</td>
              <td className="p-2"><Pildora tipo={Number(v.comision) > 0 ? 'ok' : 'neutro'}>{v.explicacion}</Pildora></td></tr>)}</tbody></table></div>}
        </div>

        <div className="grid grid-cols-1 lg:grid-cols-2 gap-4">
          <div className="tarjeta p-4 space-y-3">
            <h4 className="font-extrabold text-sm text-industrial-navy"><i className="fa-solid fa-screwdriver-wrench mr-1" />Técnicos ({fN(d.parametros.comision_tecnico_pct_mo, 1)} % de su mano de obra facturada)</h4>
            {!d.tecnicos.length ? <p className="text-xs text-slate-400 italic">Sin mano de obra facturada con técnico.</p> : <table className="w-full text-xs"><tbody>{d.tecnicos.map((t: R) => <tr key={t.tecnico_id} className="border-t border-slate-100" data-tecnico-comision={t.nombre}>
              <td className="p-2 font-bold">{t.nombre}</td><td className="p-2 text-right">{fM(t.venta_mo)}</td><td className="p-2 text-right font-black text-industrial-navy">{fM(t.comision)}</td></tr>)}</tbody></table>}
            {Number(d.mo_sin_tecnico) > 0 && <Aviso tipo="alerta">{fM(d.mo_sin_tecnico)} de mano de obra facturada no tiene técnico (cotización sin OT o OT sin técnicos asignados): no genera comisión.</Aviso>}
            <p className="text-[11px] text-slate-500">La mano de obra de cada cotización se reparte entre los técnicos de su OT según sus horas.</p>
          </div>
          <div className="tarjeta p-4 space-y-2 text-xs" data-jefe-comision>
            <h4 className="font-extrabold text-sm text-industrial-navy"><i className="fa-solid fa-user-shield mr-1" />Jefe administrativo</h4>
            <p><b>{d.jefe.nombre || 'Sin elegir'}</b> · {fN(d.jefe.pct, 1)} % de la utilidad bruta ({fM(d.jefe.utilidad)})</p>
            <p className="text-2xl font-black text-industrial-navy">{fM(d.jefe.comision)}</p>
            <Pildora tipo={Number(d.jefe.comision) > 0 ? 'ok' : 'neutro'}>{d.jefe.explicacion}</Pildora>
          </div>
        </div>

        <div className="tarjeta p-4 space-y-2">
          <h4 className="font-extrabold text-sm text-industrial-navy">Facturas del mes ({d.facturas.length})</h4>
          {!d.facturas.length ? <p className="text-xs text-slate-400 italic">Sin facturas.</p> : <div className="overflow-x-auto"><table className="w-full text-xs">
            <thead><tr className="text-left text-slate-500 bg-slate-50"><th className="p-2">Cotización</th><th className="p-2">Factura</th><th className="p-2">Vendedor</th><th className="p-2">Cliente</th><th className="p-2">OT</th><th className="p-2 text-right">Venta</th><th className="p-2 text-right">Costo</th><th className="p-2 text-right">Mano de obra</th></tr></thead>
            <tbody>{d.facturas.map((f: R) => <tr key={f.id} className="border-t border-slate-100"><td className="p-2 font-bold">{f.numero}</td>
              <td className="p-2">{f.factura} · {fecha(f.fecha)}</td><td className="p-2">{f.vendedor}</td><td className="p-2">{f.cliente}</td><td className="p-2">{f.ot || '—'}</td>
              <td className="p-2 text-right">{fM(f.venta)}</td><td className="p-2 text-right">{fM(f.costo)}</td><td className="p-2 text-right">{fM(f.venta_mo)}</td></tr>)}</tbody></table></div>}
        </div>
      </>}

      {param && <Modal titulo="Parámetros de comisiones" icono="fa-sliders" onCerrar={() => setParam(null)}
        pie={<><button className="btn-gris" onClick={() => setParam(null)}>Cancelar</button><button className="btn-azul" data-guardar-parametros onClick={guardarParam}>Guardar</button></>}>
        <Campo etiqueta="Jefe administrativo"><select className="campo-texto" aria-label="Jefe administrativo" value={param.comision_jefe_usuario} onChange={e => setParam({ ...param, comision_jefe_usuario: e.target.value })}>
          <option value="">— Sin elegir —</option>{usuarios.map(u => <option key={u.id} value={u.id}>{u.nombre_completo}</option>)}</select></Campo>
        <div className="grid grid-cols-2 gap-3">{PARAMS.map(x => <Campo key={x.k} etiqueta={`${x.n} (${x.u})`}>
          <input className="campo-texto" aria-label={x.n} inputMode="decimal" value={param[x.k] ?? ''} onChange={e => setParam({ ...param, [x.k]: e.target.value })} /></Campo>)}</div>
        <p className="text-[11px] text-slate-500">Regla de vendedores: si la venta del mes es menor al mínimo o el margen es menor al mínimo, no hay bono. Si no: bono por venta (media o alta) + bono por margen (medio o alto), sobre toda la venta del mes.</p>
      </Modal>}
    </section>
  )
}
