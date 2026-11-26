/* eslint-disable @typescript-eslint/no-explicit-any */
// Fase 4 de la OT: trabajos de terceros (segmento 7), control de calidad, acta de entrega,
// cierre de la OT, costos e impresión de la OT y del acta.
import { ModalInvitar } from '../../paginas/CompraDetalle'
import { useEffect, useState } from 'react'
import { supabase, ok, mensajeError } from '../../lib/supabase'
import { useSesion } from '../../lib/sesion'
import { COMBUSTIBLE, fechaHora, nombreEstado, nombreResultado, nombreTaller } from '../../lib/formato'
import { horasTxt, tituloOT, type Trabajo } from '../../lib/ot'
import { fD, fM, fN, pNum } from '../../lib/inventario'
import { printDoc } from '../../lib/reportesKardex'
import type { Catalogos } from '../../lib/catalogos'
import type { FilaChecklist, Taller } from '../../lib/tipos'
import Checklist from '../Checklist'
import FirmaPad from '../FirmaPad'
import { Aviso, BotonAnular, Campo, Modal, Pildora, useMensaje, useToast, type TonoInsignia } from '../ui'

type R = any
const rpc = async (fn: string, args: Record<string, unknown>) => { const r = await supabase.rpc(fn, args); if (r.error) throw new Error(mensajeError(r.error)); return r.data }
const ESTADOS_T: Record<string, [string, TonoInsignia]> = { cotizando: ['Cotizando', 'alerta'], aprobado: ['Aprobado', 'info'], en_taller: ['En taller externo', 'marino'], retornado: ['Retornado', 'ok'], facturado: ['Facturado', 'ok'] }
const esc = (v: unknown) => v == null ? '' : String(v).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' } as Record<string, string>)[c])

// ======================================================================= Segmento 7 · Terceros
export function SegmentoTerceros({ ot, cerrada, trabajos, cat, onCambio }: { ot: R; cerrada: boolean; trabajos: Trabajo[]; cat: Catalogos; onCambio: () => void }) {
  const { tiene, esMaestro } = useSesion()
  const toast = useToast()
  const opera = tiene('operar_ot') && !cerrada
  const [lineas, setLineas] = useState<R[] | null>(null)
  const [proveedores, setProveedores] = useState<R[]>([])
  const [semana, setSemana] = useState<{ n: number; lim: number; monto: number; tol: number; iva: number } | null>(null)
  const [form, setForm] = useState<R | null | undefined>(undefined)
  const [cotizar, setCotizar] = useState<R | null>(null)
  const [seguir, setSeguir] = useState<R | null>(null)
  const [invitar, setInvitar] = useState<R | null>(null)
  const [invs, setInvs] = useState<R[]>([])
  const cargar = async () => {
    supabase.from('proveedor_invitaciones').select('*, proveedores(nombre), ot_terceros!inner(orden_trabajo_id)').eq('ot_terceros.orden_trabajo_id', ot.id).eq('anulado', false).then(r => setInvs((r.data || []) as R[]))
    const [l, p, n] = await Promise.all([
      supabase.from('v_ot_terceros').select('*').eq('orden_trabajo_id', ot.id).order('numero_linea').then(r => ok(r) as R[]),
      supabase.from('proveedores').select('id, nombre, tipo, especialidad, activo').eq('activo', true).order('nombre').then(r => ok(r) as R[]),
      supabase.rpc('terceros_aprobados_semana').then(r => Number(r.data) || 0)
    ])
    setLineas(l); setProveedores(p)
    setSemana({ n, lim: Number(cat.config.limite_terceros_semana || 2), monto: Number(cat.config.limite_aprobacion_jefe || 300), tol: Number(cat.config.tolerancia_factura_pct || 10), iva: Number(cat.config.iva_pct || 15) })
  }
  useEffect(() => { void cargar().catch(() => undefined) // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [ot.id])
  const recargar = async () => { await cargar(); onCambio() }
  async function aprobar(c: R) {
    try { const r = await rpc('aprobar_cotizacion', { p_cotizacion: c.id }) as R; toast('Cotización aprobada', `${c.proveedor} · ${fM(c.total)} · ${r.semana} de ${r.limite} esta semana${r.nivel === 'maestro' ? ' (maestro)' : ''}`); await recargar() }
    catch (e) { toast('No se pudo aprobar', (e as Error).message, 'alerta') }
  }
  return (
    <div className="space-y-3">
      <div className="flex flex-wrap items-center gap-2 justify-between">
        <p className="text-xs text-slate-500">Trabajos enviados a talleres externos. Se aprueban hasta <b>{semana?.lim ?? 2} por semana</b> y hasta <b>{fM(semana?.monto ?? 300)}</b> por el supervisor; lo demás lo aprueba el maestro.
          {semana && <> Esta semana van <b className={semana.n >= semana.lim ? 'text-industrial-red' : ''}>{semana.n} de {semana.lim}</b>.</>}</p>
        {opera && <button type="button" className="btn-rojo" onClick={() => setForm(null)}><i className="fa-solid fa-plus" />Enviar trabajo a tercero</button>}
      </div>
      {lineas && !lineas.length && <p className="text-xs text-slate-400 font-semibold">Sin trabajos de terceros.</p>}
      {(lineas || []).map(l => {
        const [est, tono] = ESTADOS_T[l.estado] || [l.estado, 'neutro']
        const difFactura = l.factura_valor != null && l.monto_aprobado ? (Number(l.factura_valor) - Number(l.monto_aprobado)) / Number(l.monto_aprobado) * 100 : null
        return (
          <div key={l.id} className={'border rounded-xl p-3 space-y-2 ' + (l.anulado ? 'opacity-50 border-slate-200' : 'border-slate-200')}>
            <div className="flex flex-wrap items-center gap-2">
              <span className="w-6 h-6 rounded-md bg-slate-100 text-[11px] font-black flex items-center justify-center">{l.numero_linea}</span>
              <b className="text-slate-800">{l.descripcion}</b>
              <Pildora tipo={l.taller === 'mecanica' ? 'info' : 'mal'}>{nombreTaller(l.taller)}</Pildora>
              {l.anulado ? <Pildora tipo="neutro">ANULADO · {l.anulado_motivo}</Pildora> : <Pildora tipo={tono}>{est}</Pildora>}
              {l.trabajo_linea && <span className="text-xs text-slate-500">Trabajo {l.trabajo_linea}: {l.trabajo_intervencion}</span>}
              <span className="flex-1" />
              {opera && !l.anulado && l.estado === 'cotizando' && <button type="button" className="btn-gris !py-1" onClick={() => setCotizar(l)}><i className="fa-solid fa-plus" />Cotización</button>}
              {(opera || tiene('compras')) && !l.anulado && l.estado === 'cotizando' && <button type="button" className="btn-gris !py-1" onClick={() => setInvitar(l)}><i className="fa-solid fa-paper-plane" />Invitar proveedores</button>}
              {opera && !l.anulado && l.estado !== 'cotizando' && <button type="button" className="btn-gris !py-1" onClick={() => setSeguir(l)}><i className="fa-solid fa-truck-arrow-right" />Seguimiento</button>}
              {opera && !l.anulado && <button type="button" className="btn-gris !py-1" title="Editar" onClick={() => setForm(l)}><i className="fa-solid fa-pen" /></button>}
            </div>
            {l.cotizaciones.length > 0 && (
              <div className="overflow-x-auto"><table className="w-full text-xs">
                <thead className="text-[10px] uppercase text-slate-400"><tr><th className="text-left py-1">Proveedor</th><th className="text-right">Subtotal</th><th className="text-right">IVA</th><th className="text-right">Total</th><th className="text-right">Plazo</th><th className="text-left pl-3">Garantía</th><th /></tr></thead>
                <tbody>{l.cotizaciones.map((c: R, i: number) => (
                  <tr key={c.id} className={'border-t border-slate-100 ' + (c.id === l.cotizacion_id ? 'bg-emerald-50' : i === 0 && l.estado === 'cotizando' ? 'bg-blue-50/50' : '')}>
                    <td className="py-1.5 font-semibold">{c.proveedor}{i === 0 && l.cotizaciones.length > 1 && <span className="text-[10px] text-industrial-blue font-bold"> · MÁS BARATA</span>}{c.id === l.cotizacion_id && <span className="text-[10px] text-emerald-700 font-bold"> · APROBADA</span>}</td>
                    <td className="text-right">{fM(c.subtotal)}</td><td className="text-right">{fN(c.iva_pct)}%</td><td className="text-right font-bold">{fM(c.total)}</td>
                    <td className="text-right">{c.plazo_dias ? c.plazo_dias + ' d' : ''}</td><td className="pl-3">{c.garantia}</td>
                    <td className="text-right">{opera && l.estado === 'cotizando' && !l.anulado && <span className="flex gap-1 justify-end">
                      <button type="button" className="btn-verde !py-1" onClick={() => void aprobar(c)}>Aprobar{!esMaestro && semana && (semana.n >= semana.lim || Number(c.total) > semana.monto) ? ' (maestro)' : ''}</button>
                      <button type="button" className="btn-gris !py-1" title="Anular cotización" onClick={async () => { const m = window.prompt('Motivo de la anulación:'); if (!m) return; try { await rpc('anular_cotizacion', { p_id: c.id, p_motivo: m }); await recargar() } catch (e) { toast('No se pudo', (e as Error).message, 'alerta') } }}><i className="fa-solid fa-xmark" /></button></span>}</td>
                  </tr>
                ))}</tbody>
              </table></div>
            )}
            {l.estado !== 'cotizando' && !l.anulado && (
              <div className="flex flex-wrap gap-x-4 gap-y-1 text-xs text-slate-600">
                <span>Aprobado: <b>{l.monto_aprobado != null ? fM(l.monto_aprobado) : '—'}</b> por {l.aprobado_por} ({l.aprobado_nivel}) · {fechaHora(l.aprobado_en)}</span>
                {l.oc_numero && <span>OC <b>{l.oc_numero}</b></span>}
                {l.fecha_salida && <span>Salida {fD(l.fecha_salida)}</span>}{l.fecha_retorno && <span>Retorno {fD(l.fecha_retorno)}</span>}
                {l.factura_numero && <span>Factura <b>{l.factura_numero}</b> {l.factura_valor != null && fM(l.factura_valor)}</span>}
                {(l.garantia_dias || l.garantia_km) && <span>Garantía {l.garantia_dias ? l.garantia_dias + ' días' : ''}{l.garantia_dias && l.garantia_km ? ' / ' : ''}{l.garantia_km ? fN(l.garantia_km, 0) + ' km' : ''}</span>}
              </div>
            )}
            {difFactura != null && semana && difFactura > semana.tol && <Aviso tipo="alerta">La factura supera lo aprobado en {fN(difFactura, 1)}% (tolerancia {semana.tol}%).</Aviso>}
            {invs.filter(i => i.tercero_id === l.id).length > 0 && <div className="flex flex-wrap gap-1 text-[11px]"><span className="text-slate-500">Portal:</span>{invs.filter(i => i.tercero_id === l.id).map(i =>
              <Pildora key={i.id} tipo={i.cotizacion_tercero_id ? 'ok' : 'neutro'}>{i.proveedores?.nombre}{i.cotizacion_tercero_id ? ' · cotizó' : ' · invitado'}{i.avance !== 'pendiente' ? ` · ${i.avance === 'terminado' ? 'TERMINADO' : 'en proceso'}` : ''}</Pildora>)}</div>}
            {invs.filter(i => i.tercero_id === l.id && i.factura_estado === 'por_revisar').map(i => (
              <div key={i.id} className="border-2 border-amber-300 bg-amber-50 rounded-xl p-2 text-xs flex flex-wrap items-center gap-2">
                <span className="flex-1"><b>{i.proveedores?.nombre}</b> subió su factura <b>{i.factura_numero}</b> por <b>{fM(i.factura_valor)}</b>.</span>
                {tiene('compras') ? <><button type="button" className="btn-verde !py-1" onClick={async () => { const oc = window.prompt('N.º de OC de Alpwin (opcional):') ?? ''; try { await rpc('resolver_factura_proveedor', { p_invitacion: i.id, p_aceptar: true, p_comentario: null, p_oc: oc || null }); toast('Factura aceptada'); await recargar() } catch (e) { toast('No se pudo', (e as Error).message, 'alerta') } }}>Aceptar</button>
                  <button type="button" className="btn-gris !py-1" onClick={async () => { const m = window.prompt('Motivo del rechazo (lo verá el proveedor):'); if (!m) return; try { await rpc('resolver_factura_proveedor', { p_invitacion: i.id, p_aceptar: false, p_comentario: m, p_oc: null }); await recargar() } catch (e) { toast('No se pudo', (e as Error).message, 'alerta') } }}>Rechazar</button></>
                  : <span className="text-slate-500">La revisa compras.</span>}
              </div>))}
            {l.observacion && <p className="text-xs text-slate-500">{l.observacion}</p>}
          </div>
        )
      })}
      {form !== undefined && <FormTercero ot={ot} linea={form} trabajos={trabajos.filter(t => !t.anulado)} proveedores={proveedores} onCerrar={() => setForm(undefined)} onGuardado={recargar} />}
      {cotizar && <FormCotizacion linea={cotizar} proveedores={proveedores} iva={semana?.iva ?? 15} onCerrar={() => setCotizar(null)} onGuardado={recargar} />}
      {invitar && <ModalInvitar tercero={invitar.id} ya={invs.filter(x => x.tercero_id === invitar.id).map(x => x.proveedor_id)} onCerrar={() => setInvitar(null)} onGuardado={async n => { toast('Invitaciones enviadas', `${n} proveedor(es) la verán en su portal.`); await recargar() }} />}
      {seguir && <FormSeguimiento linea={seguir} onCerrar={() => setSeguir(null)} onGuardado={recargar} />}
    </div>
  )
}

function FormTercero({ ot, linea, trabajos, proveedores, onCerrar, onGuardado }: { ot: R; linea: R | null; trabajos: Trabajo[]; proveedores: R[]; onCerrar: () => void; onGuardado: () => Promise<void> }) {
  const msg = useMensaje(); const toast = useToast()
  const [v, setV] = useState<R>(() => linea ? { descripcion: linea.descripcion, taller: linea.taller, trabajo_id: linea.trabajo_id || '', proveedor_id: linea.proveedor_id || '', observacion: linea.observacion || '' } : { descripcion: '', taller: '', trabajo_id: '', proveedor_id: '', observacion: '' })
  const set = (k: string) => (e: React.ChangeEvent<HTMLInputElement | HTMLSelectElement | HTMLTextAreaElement>) => setV({ ...v, [k]: e.target.value })
  const externos = proveedores.filter(p => p.tipo !== 'repuestos')
  async function guardar() {
    try { await rpc('guardar_tercero', { p: { ...v, id: linea?.id, orden_trabajo_id: ot.id } }); toast(linea ? 'Línea actualizada' : 'Trabajo de tercero agregado', 'Agregue las cotizaciones.'); await onGuardado(); onCerrar() }
    catch (e) { msg.mal((e as Error).message) }
  }
  return (
    <Modal titulo={linea ? `Editar línea ${linea.numero_linea}` : 'Enviar trabajo a taller externo'} icono="fa-handshake" onCerrar={onCerrar} ancho="max-w-2xl"
      pie={<>{linea && <BotonAnular texto="Anular línea" onAnular={async m => { try { await rpc('anular_tercero', { p_id: linea.id, p_motivo: m }); await onGuardado(); onCerrar() } catch (e) { msg.mal((e as Error).message) } }} />}
        <span className="flex-1" /><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" onClick={() => void guardar()}>Guardar</button></>}>
      <Campo etiqueta="Trabajo que se envía"><input className="campo-texto" value={v.descripcion} onChange={set('descripcion')} placeholder="Ej.: rectificar volante, reparar bomba de inyección" /></Campo>
      <div className="grid grid-cols-2 gap-3">
        <Campo etiqueta="Trabajo de la OT (opcional)"><select className="campo-texto" value={v.trabajo_id} onChange={set('trabajo_id')}>
          <option value="">— No corresponde a uno —</option>{trabajos.map(t => <option key={t.id} value={t.id}>{t.numero_linea}. [{nombreTaller(t.taller)}] {t.intervencion_nombre}</option>)}</select></Campo>
        <Campo etiqueta="Taller al que se carga">{v.trabajo_id ? <input className="campo-texto" disabled value={nombreTaller(trabajos.find(t => t.id === v.trabajo_id)?.taller)} /> :
          <select className="campo-texto" value={v.taller} onChange={set('taller')}><option value="">— Elija —</option><option value="mecanica">Mecánica</option><option value="soldadura">Soldadura</option></select>}</Campo>
        <Campo etiqueta="Proveedor sugerido (opcional)"><select className="campo-texto" value={v.proveedor_id} onChange={set('proveedor_id')}><option value="" />{externos.map(p => <option key={p.id} value={p.id}>{p.nombre}</option>)}</select></Campo>
        <Campo etiqueta="Observación"><input className="campo-texto" value={v.observacion} onChange={set('observacion')} /></Campo>
      </div>
      {!externos.length && <Aviso tipo="info">No hay proveedores de tipo “taller externo” en Maestros → Proveedores.</Aviso>}
      {msg.vista}
    </Modal>
  )
}

function FormCotizacion({ linea, proveedores, iva, onCerrar, onGuardado }: { linea: R; proveedores: R[]; iva: number; onCerrar: () => void; onGuardado: () => Promise<void> }) {
  const msg = useMensaje(); const toast = useToast()
  const [v, setV] = useState<R>({ proveedor_id: linea.proveedor_id || '', subtotal: '', iva_pct: String(iva), plazo_dias: '', garantia: '', observacion: '' })
  const set = (k: string) => (e: React.ChangeEvent<HTMLInputElement | HTMLSelectElement>) => setV({ ...v, [k]: e.target.value })
  const total = (pNum(v.subtotal) || 0) * (1 + (pNum(v.iva_pct) || 0) / 100)
  async function guardar() {
    try { await rpc('guardar_cotizacion', { p: { ...v, tercero_id: linea.id, subtotal: pNum(v.subtotal), iva_pct: pNum(v.iva_pct), plazo_dias: pNum(v.plazo_dias) } }); toast('Cotización agregada'); await onGuardado(); onCerrar() }
    catch (e) { msg.mal((e as Error).message) }
  }
  return (
    <Modal titulo={`Cotización · ${linea.descripcion}`} icono="fa-file-invoice-dollar" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" onClick={() => void guardar()}>Agregar</button></>}>
      <Campo etiqueta="Proveedor"><select className="campo-texto" value={v.proveedor_id} onChange={set('proveedor_id')}><option value="" />{proveedores.map(p => <option key={p.id} value={p.id}>{p.nombre}</option>)}</select></Campo>
      <div className="grid grid-cols-3 gap-3">
        <Campo etiqueta="Subtotal"><input className="campo-texto" inputMode="decimal" value={v.subtotal} onChange={set('subtotal')} /></Campo>
        <Campo etiqueta="IVA %"><input className="campo-texto" inputMode="decimal" value={v.iva_pct} onChange={set('iva_pct')} /></Campo>
        <Campo etiqueta="Total"><input className="campo-texto" disabled value={fM(total)} /></Campo>
        <Campo etiqueta="Plazo (días)"><input className="campo-texto" inputMode="numeric" value={v.plazo_dias} onChange={set('plazo_dias')} /></Campo>
        <div className="col-span-2"><Campo etiqueta="Garantía ofrecida"><input className="campo-texto" value={v.garantia} onChange={set('garantia')} placeholder="Ej.: 3 meses" /></Campo></div>
      </div>
      <Campo etiqueta="Observación"><input className="campo-texto" value={v.observacion} onChange={set('observacion')} /></Campo>
      {msg.vista}
    </Modal>
  )
}

function FormSeguimiento({ linea, onCerrar, onGuardado }: { linea: R; onCerrar: () => void; onGuardado: () => Promise<void> }) {
  const msg = useMensaje(); const toast = useToast()
  const [v, setV] = useState<R>({ oc_numero: linea.oc_numero || '', fecha_salida: linea.fecha_salida || '', fecha_retorno: linea.fecha_retorno || '', factura_numero: linea.factura_numero || '',
    factura_valor: linea.factura_valor ?? '', garantia_dias: linea.garantia_dias ?? '', garantia_km: linea.garantia_km ?? '', observacion: '' })
  const set = (k: string) => (e: React.ChangeEvent<HTMLInputElement>) => setV({ ...v, [k]: e.target.value })
  async function guardar() {
    try { const e = await rpc('seguimiento_tercero', { p_id: linea.id, p: { ...v, factura_valor: pNum(String(v.factura_valor)), garantia_dias: pNum(String(v.garantia_dias)), garantia_km: pNum(String(v.garantia_km)) } }) as string; toast('Seguimiento guardado', ESTADOS_T[e]?.[0]); await onGuardado(); onCerrar() }
    catch (e) { msg.mal((e as Error).message) }
  }
  return (
    <Modal titulo={`Seguimiento · ${linea.descripcion}`} icono="fa-truck-arrow-right" onCerrar={onCerrar} ancho="max-w-2xl"
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" onClick={() => void guardar()}>Guardar</button></>}>
      <p className="text-slate-600">Aprobado {fM(linea.monto_aprobado)} con {linea.proveedor}. El estado avanza solo: con fecha de salida pasa a <b>En taller externo</b>, con retorno a <b>Retornado</b> y con factura a <b>Facturado</b>.</p>
      <div className="grid grid-cols-2 md:grid-cols-3 gap-3">
        <Campo etiqueta="N.º de OC"><input className="campo-texto" value={v.oc_numero} onChange={set('oc_numero')} /></Campo>
        <Campo etiqueta="Fecha de salida"><input type="date" className="campo-texto" value={v.fecha_salida} onChange={set('fecha_salida')} /></Campo>
        <Campo etiqueta="Fecha de retorno"><input type="date" className="campo-texto" value={v.fecha_retorno} onChange={set('fecha_retorno')} /></Campo>
        <Campo etiqueta="N.º de factura"><input className="campo-texto" value={v.factura_numero} onChange={set('factura_numero')} /></Campo>
        <Campo etiqueta="Valor facturado (total)"><input className="campo-texto" inputMode="decimal" value={v.factura_valor} onChange={set('factura_valor')} /></Campo>
        <div />
        <Campo etiqueta="Garantía (días)"><input className="campo-texto" inputMode="numeric" value={v.garantia_dias} onChange={set('garantia_dias')} /></Campo>
        <Campo etiqueta="Garantía (km)"><input className="campo-texto" inputMode="numeric" value={v.garantia_km} onChange={set('garantia_km')} /></Campo>
      </div>
      <Campo etiqueta="Observación"><input className="campo-texto" value={v.observacion} onChange={set('observacion')} /></Campo>
      {msg.vista}
    </Modal>
  )
}

// ======================================================================= Control de calidad
export function SegmentoCalidad({ ot, cerrada, trabajos, onCambio }: { ot: R; cerrada: boolean; trabajos: Trabajo[]; onCambio: () => void }) {
  const { tiene } = useSesion()
  const toast = useToast()
  const [registros, setRegistros] = useState<R[]>([])
  const [listas, setListas] = useState<R[]>([])
  const [form, setForm] = useState<Taller | null>(null)
  const cargar = async () => {
    const [r, l] = await Promise.all([
      supabase.from('ot_control_calidad').select('*, usuarios:creado_por(nombre_completo)').eq('orden_trabajo_id', ot.id).order('creado_en', { ascending: false }).then(x => ok(x) as R[]),
      supabase.from('listas_valores').select('valor, taller, orden').eq('lista', 'checklist_calidad').eq('activo', true).order('orden').then(x => ok(x) as R[])
    ])
    setRegistros(r); setListas(l)
  }
  useEffect(() => { void cargar().catch(() => undefined) // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [ot.id])
  const talleres = (['mecanica', 'soldadura'] as Taller[]).filter(t => trabajos.some(x => !x.anulado && x.taller === t && x.estado !== 'no_realizado'))
  if (!talleres.length) return <p className="text-xs text-slate-400">No hay trabajos para revisar todavía.</p>
  return (
    <div className="grid md:grid-cols-2 gap-3">
      {talleres.map(t => {
        const ult = registros.find(r => r.taller === t && !r.anulado)
        const abiertos = trabajos.filter(x => !x.anulado && x.taller === t && (x.estado === 'pendiente' || x.estado === 'en_proceso')).length
        const hist = registros.filter(r => r.taller === t && r.resultado === 'rechazado')
        return (
          <div key={t} className="border border-slate-200 rounded-xl p-3 space-y-2" data-qc={t}>
            <div className="flex items-center gap-2"><b>{nombreTaller(t)}</b>
              {ult ? <Pildora tipo={ult.resultado === 'aprobado' ? 'ok' : 'mal'}>{ult.resultado === 'aprobado' ? 'APROBADO' : 'RECHAZADO'}</Pildora> : <Pildora tipo="alerta">PENDIENTE</Pildora>}
              <span className="flex-1" />
              {tiene('operar_ot') && !cerrada && <button type="button" className="btn-marino !py-1" onClick={() => setForm(t)}><i className="fa-solid fa-clipboard-check" />Hacer control</button>}
            </div>
            {abiertos > 0 && <p className="text-[11px] text-amber-700">{abiertos} trabajos pendientes o en proceso: termínelos antes de aprobar.</p>}
            {ult && <p className="text-xs text-slate-600">{fechaHora(ult.creado_en)} · {ult.usuarios?.nombre_completo}{ult.observacion ? ' · ' + ult.observacion : ''}{ult.motivo_rechazo ? ' · Motivo: ' + ult.motivo_rechazo : ''}</p>}
            {hist.length > 0 && <p className="text-[11px] text-slate-500">Reprocesos por control de calidad: <b>{hist.length}</b></p>}
          </div>
        )
      })}
      {form && <FormCalidad ot={ot} taller={form} trabajos={trabajos.filter(x => !x.anulado && x.taller === form)} items={listas.filter(l => !l.taller || l.taller === form).map(l => l.valor)}
        onCerrar={() => setForm(null)} onGuardado={async r => { toast(r === 'aprobado' ? 'Control de calidad aprobado' : 'Control rechazado', r === 'aprobado' ? undefined : 'El trabajo volvió a “En proceso”.', r === 'aprobado' ? 'ok' : 'alerta'); await cargar(); onCambio() }} />}
    </div>
  )
}

function FormCalidad({ ot, taller, trabajos, items, onCerrar, onGuardado }: { ot: R; taller: Taller; trabajos: Trabajo[]; items: string[]; onCerrar: () => void; onGuardado: (r: string) => Promise<void> }) {
  const msg = useMensaje()
  const [res, setRes] = useState<Record<string, { ok: boolean | null; obs: string }>>(() => Object.fromEntries(items.map(i => [i, { ok: null, obs: '' }])))
  const [obs, setObs] = useState(''); const [rechazo, setRechazo] = useState(false); const [trab, setTrab] = useState(''); const [motivo, setMotivo] = useState('')
  async function guardar() {
    const resultado = rechazo ? 'rechazado' : 'aprobado'
    if (!rechazo && Object.values(res).some(r => r.ok !== true)) { msg.mal('Para aprobar, todos los puntos deben estar OK. Si algo falla, use “Rechazar”.'); return }
    try {
      await rpc('registrar_control_calidad', { p: { orden_trabajo_id: ot.id, taller, resultado, observacion: obs, trabajo_id: rechazo ? trab || null : null, motivo,
        items: Object.entries(res).map(([item, r]) => ({ item, ok: r.ok, obs: r.obs || null })) } })
      await onGuardado(resultado); onCerrar()
    } catch (e) { msg.mal((e as Error).message) }
  }
  return (
    <Modal titulo={`Control de calidad · ${nombreTaller(taller)}`} icono="fa-clipboard-check" onCerrar={onCerrar} ancho="max-w-2xl"
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button>
        <button type="button" className={rechazo ? 'btn-rojo' : 'btn-verde'} onClick={() => void guardar()}>{rechazo ? 'Rechazar' : 'Aprobar control'}</button></>}>
      <p className="text-slate-600">Lo hace un usuario distinto de los técnicos que trabajaron en la OT. Checklist de <b>Maestros → Listas → checklist de control de calidad</b>.</p>
      <div className="flex gap-2"><button type="button" className="btn-verde !py-1" onClick={() => setRes(Object.fromEntries(items.map(i => [i, { ok: true, obs: res[i]?.obs || '' }])))}><i className="fa-solid fa-check-double" />Todo OK</button></div>
      <div className="divide-y divide-slate-100 border border-slate-200 rounded-xl">
        {items.map(i => (
          <div key={i} className="flex flex-wrap items-center gap-2 p-2">
            <span className="flex-1 min-w-[180px]">{i}</span>
            <button type="button" className={'px-3 py-1 rounded-lg text-xs font-bold border ' + (res[i]?.ok === true ? 'bg-emerald-600 text-white border-emerald-600' : 'bg-white border-slate-200')} onClick={() => setRes({ ...res, [i]: { ...res[i], ok: true } })}>OK</button>
            <button type="button" className={'px-3 py-1 rounded-lg text-xs font-bold border ' + (res[i]?.ok === false ? 'bg-industrial-red text-white border-industrial-red' : 'bg-white border-slate-200')} onClick={() => { setRes({ ...res, [i]: { ...res[i], ok: false } }); setRechazo(true) }}>No OK</button>
            <input className="border border-slate-200 rounded-md px-2 py-1 text-xs w-48" placeholder="Observación" value={res[i]?.obs || ''} onChange={e => setRes({ ...res, [i]: { ...res[i], obs: e.target.value } })} />
          </div>
        ))}
        {!items.length && <p className="p-3 text-xs text-slate-400">No hay checklist de control de calidad para este taller en Maestros → Listas.</p>}
      </div>
      <Campo etiqueta="Observación general"><input className="campo-texto" value={obs} onChange={e => setObs(e.target.value)} /></Campo>
      <label className="flex items-center gap-2 text-xs font-bold text-industrial-red"><input type="checkbox" checked={rechazo} onChange={e => setRechazo(e.target.checked)} /> Rechazar: el trabajo vuelve a “En proceso” (reproceso)</label>
      {rechazo && <div className="grid grid-cols-2 gap-3">
        <Campo etiqueta="Trabajo que se reabre"><select className="campo-texto" value={trab} onChange={e => setTrab(e.target.value)}><option value="">— Ninguno en particular —</option>{trabajos.map(t => <option key={t.id} value={t.id}>{t.numero_linea}. {t.intervencion_nombre}</option>)}</select></Campo>
        <Campo etiqueta="Motivo del rechazo"><input className="campo-texto" value={motivo} onChange={e => setMotivo(e.target.value)} /></Campo>
      </div>}
      {msg.vista}
    </Modal>
  )
}

// ======================================================================= Acta de entrega
export function SegmentoActa({ ot, cerrada, cat, checklistIngreso, onCambio }: { ot: R; cerrada: boolean; cat: Catalogos; checklistIngreso: FilaChecklist[]; onCambio: () => void }) {
  const { tiene } = useSesion()
  const [acta, setActa] = useState<R | null | undefined>(undefined)
  const [form, setForm] = useState(false)
  const cargar = async () => setActa(ok(await supabase.from('ot_actas_entrega').select('*, usuarios:entregado_por(nombre_completo)').eq('orden_trabajo_id', ot.id).eq('anulado', false).maybeSingle()) as R)
  useEffect(() => { void cargar().catch(() => setActa(null)) // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [ot.id])
  if (!ot.vehiculo_id) return <p className="text-xs text-slate-500">OT de fabricación (sin vehículo): no lleva acta de entrega; se cierra con el control de calidad.</p>
  if (acta === undefined) return null
  return (
    <div className="space-y-3">
      {acta ? (
        <div className="space-y-2">
          <div className="flex flex-wrap items-center gap-2"><Pildora tipo="ok">ACTA FIRMADA</Pildora>
            <span className="text-xs text-slate-600">{fechaHora(acta.fecha_hora)} · km de salida <b>{fN(acta.km_salida, 0)}</b> · combustible <b>{acta.combustible}</b> · recibe <b>{acta.recibe_nombre}</b> · entrega {acta.usuarios?.nombre_completo}</span>
            <span className="flex-1" />
            <button type="button" className="btn-gris" onClick={() => imprimirActa(ot, acta, cat, checklistIngreso)}><i className="fa-solid fa-print" />PDF del acta</button>
            {tiene('operar_ot') && !cerrada && <button type="button" className="btn-gris" onClick={() => setForm(true)}>Rehacer acta</button>}
          </div>
          <div className="flex gap-4">{[['Recibe', acta.firma_recibe], ['Entrega', acta.firma_entrega]].map(([t, f]) => <div key={t} className="text-center"><img src={f} alt={'Firma ' + t} className="h-20 border border-slate-200 rounded-lg bg-white" /><p className="text-[10px] text-slate-500">{t}</p></div>)}</div>
          {acta.observaciones && <p className="text-xs text-slate-600">{acta.observaciones}</p>}
        </div>
      ) : (
        <div className="flex flex-wrap items-center gap-2"><Pildora tipo="alerta">SIN ACTA</Pildora><span className="text-xs text-slate-500">Se firma al entregar el vehículo al chofer.</span>
          {tiene('operar_ot') && !cerrada && <button type="button" className="btn-rojo" onClick={() => setForm(true)}><i className="fa-solid fa-file-signature" />Registrar acta de entrega</button>}</div>
      )}
      {form && <FormActa ot={ot} cat={cat} checklistIngreso={checklistIngreso} onCerrar={() => setForm(false)} onGuardado={async () => { await cargar(); onCambio() }} />}
    </div>
  )
}

function FormActa({ ot, cat, checklistIngreso, onCerrar, onGuardado }: { ot: R; cat: Catalogos; checklistIngreso: FilaChecklist[]; onCerrar: () => void; onGuardado: () => Promise<void> }) {
  const { perfil } = useSesion()
  const msg = useMensaje(); const toast = useToast()
  const veh = cat.vehiculos.find(v => v.id === ot.vehiculo_id)
  const items = cat.items.filter(i => i.activo && (!i.tipo_vehiculo_id || i.tipo_vehiculo_id === veh?.tipo_vehiculo_id))
  const [v, setV] = useState<R>({ km_salida: '', combustible: '', conductor_id: ot.conductor_id || '', recibe_nombre: '', observaciones: '' })
  const [chk, setChk] = useState<FilaChecklist[]>([])
  const [f1, setF1] = useState(''); const [f2, setF2] = useState('')
  const choferes = cat.conductores.filter(c => c.activo)
  useEffect(() => { const c = choferes.find(x => x.id === v.conductor_id); if (c && !v.recibe_nombre) setV((x: R) => ({ ...x, recibe_nombre: `${c.nombres} ${c.apellidos}` })) // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [v.conductor_id])
  async function guardar() {
    try {
      await rpc('registrar_acta_entrega', { p: { ...v, orden_trabajo_id: ot.id, km_salida: pNum(v.km_salida), checklist: chk, firma_recibe: f1, firma_entrega: f2 } })
      toast('Acta de entrega registrada', 'Ya puede cerrar la OT.'); await onGuardado(); onCerrar()
    } catch (e) { msg.mal((e as Error).message) }
  }
  return (
    <Modal titulo={`Acta de entrega · ${ot.numero}`} icono="fa-file-signature" onCerrar={onCerrar} ancho="max-w-3xl"
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" onClick={() => void guardar()}><i className="fa-solid fa-check" />Firmar y guardar</button></>}>
      <div className="grid grid-cols-2 md:grid-cols-3 gap-3">
        <Campo etiqueta={`Km de salida (ingresó con ${fN(ot.lectura, 0)})`}><input className="campo-texto" inputMode="decimal" value={v.km_salida} onChange={e => setV({ ...v, km_salida: e.target.value })} /></Campo>
        <div className="md:col-span-2"><Campo etiqueta="Combustible"><div className="flex gap-1.5">{COMBUSTIBLE.map(c => <button type="button" key={c} onClick={() => setV({ ...v, combustible: c })}
          className={'flex-1 py-2 rounded-xl text-xs font-bold border ' + (v.combustible === c ? 'bg-industrial-blue text-white border-industrial-blue' : 'bg-white border-slate-200')}>{c}</button>)}</div></Campo></div>
        <Campo etiqueta="Chofer que recibe"><select className="campo-texto" value={v.conductor_id} onChange={e => setV({ ...v, conductor_id: e.target.value, recibe_nombre: '' })}><option value="">— Otro —</option>{choferes.map(c => <option key={c.id} value={c.id}>{c.apellidos} {c.nombres}</option>)}</select></Campo>
        <div className="md:col-span-2"><Campo etiqueta="Nombre de quien recibe"><input className="campo-texto" value={v.recibe_nombre} onChange={e => setV({ ...v, recibe_nombre: e.target.value })} /></Campo></div>
      </div>
      <div><p className="etiqueta">Checklist de entrega (comparado con el ingreso)</p><Checklist items={items} valores={chk} onChange={setChk} ingreso={checklistIngreso} /></div>
      <Campo etiqueta="Observaciones"><textarea className="campo-texto" rows={2} value={v.observaciones} onChange={e => setV({ ...v, observaciones: e.target.value })} /></Campo>
      <div className="grid md:grid-cols-2 gap-4">
        <FirmaPad titulo={`Firma de quien recibe${v.recibe_nombre ? ' · ' + v.recibe_nombre : ''}`} valor={f1} onChange={setF1} />
        <FirmaPad titulo={`Firma de quien entrega · ${perfil?.nombre_completo || ''}`} valor={f2} onChange={setF2} />
      </div>
      {msg.vista}
    </Modal>
  )
}

function imprimirActa(ot: R, acta: R, cat: Catalogos, ingreso: FilaChecklist[]) {
  const chk = (acta.checklist || []) as FilaChecklist[]
  const filas = cat.items.filter(i => chk.some(c => c.item_checklist_id === i.id)).map(i => {
    const s = chk.find(c => c.item_checklist_id === i.id), e = ingreso.find(c => c.item_checklist_id === i.id)
    return `<tr><td>${esc(i.grupo)}</td><td>${esc(i.nombre)}</td><td>${esc(nombreResultado(e?.resultado))}</td><td>${esc(nombreResultado(s?.resultado))}</td><td>${esc(s?.observacion || '')}</td></tr>`
  }).join('')
  printDoc(`Acta de entrega · ${ot.numero}`, `
    <table><tr><th>Vehículo</th><td>${esc(tituloOT(ot))}</td><th>OT</th><td>${esc(ot.numero)}</td></tr>
    <tr><th>Fecha y hora</th><td>${esc(fechaHora(acta.fecha_hora))}</td><th>Km ingreso / salida</th><td>${fN(ot.lectura, 0)} / ${fN(acta.km_salida, 0)}</td></tr>
    <tr><th>Combustible</th><td>${esc(acta.combustible)}</td><th>Recibe</th><td>${esc(acta.recibe_nombre)}</td></tr></table>
    <h2>Checklist de entrega</h2><table><thead><tr><th>Grupo</th><th>Ítem</th><th>Ingreso</th><th>Entrega</th><th>Observación</th></tr></thead><tbody>${filas || '<tr><td colspan="5" class="mute">Sin checklist</td></tr>'}</tbody></table>
    ${acta.observaciones ? `<h2>Observaciones</h2><p>${esc(acta.observaciones)}</p>` : ''}
    <div style="display:flex;gap:60px;margin-top:30px">${[['Recibe', acta.firma_recibe, acta.recibe_nombre], ['Entrega', acta.firma_entrega, acta.usuarios?.nombre_completo || '']].map(([t, f, n]) => `<div style="text-align:center"><img src="${f}" style="height:90px"><div style="border-top:1px solid #333;width:220px;margin-top:4px">${esc(t)}: ${esc(n)}</div></div>`).join('')}</div>`)
}

// ======================================================================= Cierre, costos y PDF de la OT
export function PanelCierre({ ot, cerrada, trabajos, onCambio, refresco }: { ot: R; cerrada: boolean; trabajos: Trabajo[]; onCambio: () => void; refresco?: unknown }) {
  const { tiene } = useSesion()
  const toast = useToast()
  const [cond, setCond] = useState<R[]>([])
  const [costos, setCostos] = useState<R | null>(null)
  const [tiempos, setTiempos] = useState<R[]>([])
  const [ocupado, setOcupado] = useState(false)
  const cargar = async () => {
    const [c, k, t] = await Promise.all([rpc('condiciones_cierre_ot', { p_ot: ot.id }), tiene('ver_costos') ? supabase.from('v_ot_costos').select('*').eq('orden_trabajo_id', ot.id).maybeSingle().then(r => r.data) : null, rpc('tiempos_estado_ot', { p_ot: ot.id })])
    setCond((c || []) as R[]); setCostos(k); setTiempos((t || []) as R[])
  }
  useEffect(() => { void cargar().catch(() => undefined) // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [ot.id, ot.estado, trabajos.length, refresco])
  const listo = cond.length > 0 && cond.every(c => c.ok)
  async function cerrar() {
    if (!window.confirm(`¿Cerrar la ${ot.numero}? Después ya no se puede modificar.`)) return
    setOcupado(true)
    try { await rpc('cambiar_estado_ot', { p_ot: ot.id, p_estado: 'entregado', p_comentario: 'Cierre de la OT' }); toast('OT cerrada', ot.numero); onCambio() }
    catch (e) { toast('No se pudo cerrar', (e as Error).message, 'alerta') } finally { setOcupado(false) }
  }
  return (
    <div className="space-y-4">
      <div className="grid lg:grid-cols-2 gap-4">
        <div className="space-y-2">
          <p className="etiqueta">Condiciones para cerrar</p>
          {cond.filter(c => c.aplica !== false).map(c => <div key={c.k} className="flex items-center gap-2 text-xs"><i className={`fa-solid ${c.ok ? 'fa-circle-check text-emerald-600' : 'fa-circle-xmark text-industrial-red'}`} />{c.n}</div>)}
          {!cerrada && tiene('operar_ot') && <button type="button" className="btn-rojo mt-2" disabled={!listo || ocupado} onClick={() => void cerrar()}><i className="fa-solid fa-lock" />Cerrar OT</button>}
          {cerrada && <Aviso tipo="ok">OT cerrada {fechaHora(ot.fecha_cierre)} · vehículo parado {fN(ot.horas_parado, 1)} h.</Aviso>}
        </div>
        <div className="space-y-2">
          <p className="etiqueta">Tiempo en cada estado</p>
          <table className="w-full text-xs"><tbody>{tiempos.map(t => <tr key={t.estado} className="border-t border-slate-100"><td className="py-1">{nombreEstado(t.estado)}</td><td className="text-right font-bold">{fN(t.horas, 1)} h</td></tr>)}</tbody></table>
          <button type="button" className="btn-gris" onClick={() => void imprimirOT(ot, trabajos, costos)}><i className="fa-solid fa-print" />Imprimir OT (PDF)</button>
        </div>
      </div>
      {costos && <Costos k={costos} />}
    </div>
  )
}

function Costos({ k }: { k: R }) {
  const fila = (n: string, m: number, s: number) => <tr className="border-t border-slate-100"><td className="py-1.5">{n}</td><td className="text-right">{fM(m)}</td><td className="text-right">{fM(s)}</td><td className="text-right font-bold">{fM(Number(m) + Number(s))}</td></tr>
  return (
    <div className="border border-slate-200 rounded-xl p-3" data-costos>
      <p className="etiqueta">Costos de la OT</p>
      <table className="w-full text-xs">
        <thead className="text-[10px] uppercase text-slate-400"><tr><th className="text-left">Concepto</th><th className="text-right">Mecánica</th><th className="text-right">Soldadura</th><th className="text-right">Total</th></tr></thead>
        <tbody>
          {fila('Repuestos e insumos', k.repuestos_mecanica, k.repuestos_soldadura)}
          {fila('Trabajos de terceros', k.terceros_mecanica, k.terceros_soldadura)}
          {fila('Mano de obra interna (horas estándar × tarifa)', k.mano_obra_mecanica, k.mano_obra_soldadura)}
          <tr className="border-t-2 border-slate-300 font-black"><td className="py-1.5">Total de la OT</td><td className="text-right">{fM(k.total_mecanica)}</td><td className="text-right">{fM(k.total_soldadura)}</td><td className="text-right text-industrial-navy">{fM(k.total)}</td></tr>
        </tbody>
      </table>
      {Number(k.horas_sin_tarifa) > 0 && <p className="text-[11px] text-amber-700 mt-1">{fN(k.horas_sin_tarifa)} h de técnicos sin tarifa en Maestros → Tarifas: no suman a la mano de obra.</p>}
    </div>
  )
}

async function imprimirOT(ot: R, trabajos: Trabajo[], costos: R | null) {
  const [sols, hall, reps, ters, qc, acta] = await Promise.all([
    supabase.from('ot_solicitudes').select('*').eq('orden_trabajo_id', ot.id).eq('anulado', false).order('numero_linea').then(r => r.data || []),
    supabase.from('ot_hallazgos').select('*').eq('orden_trabajo_id', ot.id).eq('anulado', false).order('numero_linea').then(r => r.data || []),
    supabase.from('v_ot_repuestos').select('*').eq('orden_trabajo_id', ot.id).eq('anulado', false).order('numero_linea').then(r => r.data || []),
    supabase.from('v_ot_terceros').select('*').eq('orden_trabajo_id', ot.id).eq('anulado', false).order('numero_linea').then(r => r.data || []),
    supabase.from('ot_control_calidad').select('*').eq('orden_trabajo_id', ot.id).eq('anulado', false).then(r => r.data || []),
    supabase.from('ot_actas_entrega').select('*').eq('orden_trabajo_id', ot.id).eq('anulado', false).maybeSingle().then(r => r.data)
  ])
  const t = (cab: string[], filas: unknown[][]) => `<table><thead><tr>${cab.map(h => `<th>${esc(h)}</th>`).join('')}</tr></thead><tbody>${filas.map(f => `<tr>${f.map(c => `<td>${c ?? ''}</td>`).join('')}</tr>`).join('') || `<tr><td colspan="${cab.length}" class="mute">Sin registros</td></tr>`}</tbody></table>`
  const act = trabajos.filter(x => !x.anulado)
  let h = `<table><tr><th>Vehículo</th><td>${esc(tituloOT(ot))}</td><th>Estado</th><td>${esc(nombreEstado(ot.estado))}</td></tr>
    <tr><th>Ingreso</th><td>${esc(fechaHora(ot.fecha_apertura))} · ${fN(ot.lectura, 0)} km</td><th>Cierre</th><td>${ot.fecha_cierre ? esc(fechaHora(ot.fecha_cierre)) : '—'}</td></tr></table>`
  h += '<h2>2 · Solicitud del chofer</h2>' + t(['#', 'Descripción', 'Taller', 'Estado'], (sols as R[]).map(s => [s.numero_linea, esc(s.descripcion), esc(nombreTaller(s.taller_sugerido)), esc(s.estado)]))
  h += '<h2>3 · Hallazgos</h2>' + t(['#', 'Descripción', 'Taller', 'Estado'], (hall as R[]).map(s => [s.numero_linea, esc(s.descripcion), esc(nombreTaller(s.taller)), esc(s.estado)]))
  for (const tl of ['mecanica', 'soldadura'] as Taller[]) {
    h += `<h2>${tl === 'mecanica' ? '4 · Trabajos de mecánica' : '5 · Trabajos de soldadura'}</h2>` + t(['#', 'Sistema', 'Intervención', 'Cant.', 'Horas', 'Técnicos', 'Estado'], act.filter(x => x.taller === tl).map(x => [x.numero_linea, esc(x.sistema_nombre), esc(x.intervencion_nombre), fN(x.cantidad), horasTxt(x.horas_estandar), esc(x.tecnicos.map(z => z.codigo).join(', ')), esc(x.estado)]))
  }
  h += '<h2>6 · Repuestos e insumos</h2>' + t(['#', 'Artículo', 'Cantidad', 'Retira', 'Taller', ...(costos ? ['Costo'] : [])], (reps as R[]).map(r => [r.numero_linea, esc(r.articulo), fN(r.neto), esc(r.tecnico_codigo || ''), esc(nombreTaller(r.taller)), ...(costos ? [r.tipo === 'CONTABLE' ? fM(r.costo_total) : 'sin costo'] : [])]))
  h += '<h2>7 · Trabajos de terceros</h2>' + t(['#', 'Trabajo', 'Proveedor', 'Taller', 'Estado', ...(costos ? ['Valor'] : [])], (ters as R[]).map(r => [r.numero_linea, esc(r.descripcion), esc(r.proveedor || ''), esc(nombreTaller(r.taller)), esc(ESTADOS_T[r.estado]?.[0] || r.estado), ...(costos ? [fM(r.factura_valor ?? r.monto_aprobado)] : [])]))
  h += '<h2>Control de calidad</h2>' + t(['Taller', 'Resultado', 'Fecha', 'Observación'], (qc as R[]).map(q => [esc(nombreTaller(q.taller)), esc(q.resultado.toUpperCase()), esc(fechaHora(q.creado_en)), esc(q.observacion || q.motivo_rechazo || '')]))
  if (acta) h += `<h2>Acta de entrega</h2><p>${esc(fechaHora((acta as R).fecha_hora))} · km de salida ${fN((acta as R).km_salida, 0)} · combustible ${esc((acta as R).combustible)} · recibe ${esc((acta as R).recibe_nombre)}</p>`
  if (costos) h += '<h2>Costos</h2>' + t(['Concepto', 'Mecánica', 'Soldadura', 'Total'], [
    ['Repuestos', fM(costos.repuestos_mecanica), fM(costos.repuestos_soldadura), fM(Number(costos.repuestos_mecanica) + Number(costos.repuestos_soldadura))],
    ['Terceros', fM(costos.terceros_mecanica), fM(costos.terceros_soldadura), fM(Number(costos.terceros_mecanica) + Number(costos.terceros_soldadura))],
    ['Mano de obra interna', fM(costos.mano_obra_mecanica), fM(costos.mano_obra_soldadura), fM(Number(costos.mano_obra_mecanica) + Number(costos.mano_obra_soldadura))],
    ['<b>Total</b>', `<b>${fM(costos.total_mecanica)}</b>`, `<b>${fM(costos.total_soldadura)}</b>`, `<b>${fM(costos.total)}</b>`]])
  printDoc(`Orden de trabajo ${ot.numero}`, h)
}

