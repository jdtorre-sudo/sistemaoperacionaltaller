/* eslint-disable @typescript-eslint/no-explicit-any */
// Horas extras (pestaña de Gestión de personal): el supervisor registra (con sugerencias según la
// marcación de salida), el maestro valida. Por defecto 50 %; solo el maestro cambia a 100 %.
import { useEffect, useState } from 'react'
import { useSesion } from '../lib/sesion'
import { supabase } from '../lib/supabase'
import type { Catalogos } from '../lib/catalogos'
import { fecha, hm, hoyISO } from '../lib/formato'
import { pNum } from '../lib/inventario'
import { periodoProduccion, rpc } from '../lib/personal'
import { exportarExcel } from '../lib/tableros'
import { Aviso, Campo, Cargando, Modal, Pildora, useMensaje, useToast } from '../components/ui'
import { ChipsFiltro, Tarjeta } from '../components/TablaKardex'

type R = any
const EST: Record<string, [string, 'alerta' | 'ok' | 'mal']> = { registrada: ['Por validar', 'alerta'], validada: ['Validada', 'ok'], rechazada: ['Rechazada', 'mal'] }

export default function HorasExtras({ cat }: { cat: Catalogos }) {
  const { perfil } = useSesion()
  const maestro = perfil?.rol === 'maestro'
  const toast = useToast()
  const [[desde, hasta], setPer] = useState(periodoProduccion())
  const [lista, setLista] = useState<R[] | null>(null)
  const [sug, setSug] = useState<R[]>([])
  const [ver, setVer] = useState('')
  const [sel, setSel] = useState<string[]>([])
  const [nuevo, setNuevo] = useState<R | null>(null)
  const cargar = async () => {
    const [l, s] = await Promise.all([supabase.from('v_horas_extras').select('*').eq('anulado', false).gte('fecha', desde).lte('fecha', hasta).order('fecha', { ascending: false }),
      rpc('sugerir_horas_extras', { p_desde: desde, p_hasta: hasta }).catch(() => [])])
    setLista((l.data || []) as R[]); setSug((s || []) as R[]); setSel([])
  }
  useEffect(() => { void cargar() }, [desde, hasta])
  if (!lista) return <Cargando />
  const vis = lista.filter(h => !ver || h.estado === ver)
  const tot = (e?: string, r?: number) => lista.filter(h => (!e || h.estado === e) && (!r || h.recargo === r)).reduce((a, h) => a + Number(h.horas), 0)
  const validar = async (ids: string[], ok: boolean, recargo?: number) => {
    let com: string | null = null
    if (!ok) { com = prompt('Motivo del rechazo:'); if (!com) return }
    try { const n = await rpc('validar_horas_extras', { p_ids: ids, p_validar: ok, p_comentario: com, p_recargo: recargo ?? null }); toast(ok ? 'Horas extras validadas' : 'Horas extras rechazadas', `${n} registro(s)`); await cargar() } catch (e) { toast('No se pudo', (e as Error).message, 'alerta') }
  }
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-end gap-2">
        <Campo etiqueta="Desde"><input type="date" className="campo-texto" value={desde} onChange={e => setPer([e.target.value, hasta])} /></Campo>
        <Campo etiqueta="Hasta"><input type="date" className="campo-texto" value={hasta} onChange={e => setPer([desde, e.target.value])} /></Campo>
        <button type="button" className="btn-gris" onClick={() => setPer(periodoProduccion())}>Período de nómina actual</button>
        <span className="flex-1" />
        <button type="button" className="btn-rojo" onClick={() => setNuevo({})}><i className="fa-solid fa-plus" />Registrar horas extras</button>
        <button type="button" className="btn-gris" onClick={() => exportarExcel(`horas_extras_${desde}`, 'HORAS EXTRAS', `${fecha(desde)} al ${fecha(hasta)}`, [], [{ titulo: 'Horas extras', cab: ['Fecha', 'Código', 'Técnico', 'Horas', 'Recargo %', 'Motivo', 'OT', 'Estado', 'Validó'], num: [3, 4],
          filas: lista.map(h => [fecha(h.fecha), h.codigo, h.nombres, Number(h.horas), h.recargo, h.motivo, h.ot_numero || '', EST[h.estado][0], h.validado_por_nombre || '']) }])}><i className="fa-solid fa-file-excel" />Excel</button>
      </div>
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-2">
        <Tarjeta k="Por validar" v={`${hm(tot('registrada'))} h`} s={maestro ? 'valídelas para que entren a la nómina' : 'las valida el maestro'} tono="alerta" />
        <Tarjeta k="Validadas al 50 %" v={`${hm(tot('validada', 50))} h`} tono="ok" />
        <Tarjeta k="Validadas al 100 %" v={`${hm(tot('validada', 100))} h`} />
        <Tarjeta k="Sugeridas por la asistencia" v={sug.length} s="salieron después de su turno" tono="azul" />
      </div>
      {sug.length > 0 && <div className="tarjeta p-4 space-y-2" data-sugerencias><h3 className="font-extrabold text-industrial-navy text-sm">Sugeridas según la marcación de salida</h3>
        <p className="text-[11px] text-slate-500">Técnicos que salieron al menos 15 minutos después del fin de su turno y no tienen horas extras registradas ese día (en cuartos de hora). Confirme con el motivo.</p>
        {sug.map(s => <div key={s.tecnico_id + s.fecha} className="flex flex-wrap items-center gap-2 text-xs border-t border-slate-100 pt-2" data-sugerida={s.codigo}>
          <span className="w-24">{fecha(s.fecha)}</span><b className="w-48">{s.codigo} · {s.nombres}</b><span className="text-slate-500 flex-1">{s.turno}: termina {String(s.fin_turno).slice(0, 5)}, salió {String(s.hora_salida).slice(0, 5)}</span>
          <b>{hm(s.horas)} h</b><button type="button" className="btn-gris !py-1" onClick={() => setNuevo({ tecnico_id: s.tecnico_id, fecha: s.fecha, horas: String(s.horas) })}>Registrar</button></div>)}</div>}
      <div className="flex flex-wrap items-center gap-2">
        <ChipsFiltro opciones={[['', 'Todas'], ['registrada', 'Por validar'], ['validada', 'Validadas'], ['rechazada', 'Rechazadas']]} valor={ver} onChange={setVer} />
        {maestro && sel.length > 0 && <>
          <button type="button" className="btn-rojo !py-1" onClick={() => void validar(sel, true)}>Validar {sel.length} al recargo marcado</button>
          <button type="button" className="btn-gris !py-1" onClick={() => void validar(sel, true, 100)}>Validar {sel.length} al 100 %</button>
          <button type="button" className="btn-gris !py-1" onClick={() => void validar(sel, false)}>Rechazar</button></>}
      </div>
      <div className="tarjeta overflow-x-auto"><table className="w-full text-xs" data-horas-extras>
        <thead className="bg-slate-50 text-[10px] uppercase text-slate-500"><tr>{maestro && <th className="p-2 w-6" />}<th className="p-2 text-left">Fecha</th><th className="p-2 text-left">Técnico</th><th className="p-2 text-right">Horas</th><th className="p-2 text-right">Recargo</th><th className="p-2 text-left">Motivo</th><th className="p-2 text-left">Estado</th><th /></tr></thead>
        <tbody className="divide-y divide-slate-100">{vis.map(h => <tr key={h.id} data-he={h.codigo}>
          {maestro && <td className="p-2">{h.estado === 'registrada' && <input type="checkbox" aria-label={`Elegir ${h.codigo} ${h.fecha}`} checked={sel.includes(h.id)} onChange={e => setSel(e.target.checked ? [...sel, h.id] : sel.filter(x => x !== h.id))} />}</td>}
          <td className="p-2">{fecha(h.fecha)}</td><td className="p-2"><b>{h.codigo}</b> · {h.nombres}</td><td className="p-2 text-right font-bold">{hm(h.horas)}</td><td className="p-2 text-right">{h.recargo} %</td>
          <td className="p-2">{h.motivo}{h.ot_numero && <span className="text-slate-400"> · {h.ot_numero}</span>}</td>
          <td className="p-2"><Pildora tipo={EST[h.estado][1]}>{EST[h.estado][0]}</Pildora>{h.comentario && <div className="text-slate-500">{h.comentario}</div>}</td>
          <td className="p-2 whitespace-nowrap">{maestro && h.estado === 'registrada' && <button type="button" className="btn-rojo !py-0.5 !px-2" onClick={() => void validar([h.id], true)}>Validar</button>}
            {(h.estado !== 'validada' || maestro) && <button type="button" className="btn-gris !py-0.5 !px-2 ml-1" title="Anular" onClick={async () => { const m = prompt('Motivo para anular:'); if (m) { try { await rpc('anular_horas_extras', { p_id: h.id, p_motivo: m }); toast('Anulada'); await cargar() } catch (e) { toast('No se pudo', (e as Error).message, 'alerta') } } }}><i className="fa-solid fa-ban" /></button>}</td></tr>)}
          {!vis.length && <tr><td colSpan={8} className="p-4 text-center text-slate-400">Sin horas extras en el período.</td></tr>}</tbody></table></div>
      {!maestro && <Aviso tipo="info">Las horas extras se registran al 50 %. Solo las que valida el maestro entran a la nómina.</Aviso>}
      {nuevo && <ModalHE inicial={nuevo} cat={cat} maestro={maestro} onCerrar={() => setNuevo(null)} onListo={async () => { toast('Horas extras registradas', maestro ? undefined : 'Quedan por validar del maestro.'); setNuevo(null); await cargar() }} />}
    </div>
  )
}

function ModalHE({ inicial, cat, maestro, onCerrar, onListo }: { inicial: R; cat: Catalogos; maestro: boolean; onCerrar: () => void; onListo: () => Promise<void> }) {
  const msg = useMensaje()
  const [v, setV] = useState({ tecnico_id: inicial.tecnico_id || '', fecha: inicial.fecha || hoyISO(), horas: inicial.horas || '', recargo: '50', motivo: '' })
  async function guardar() {
    try { await rpc('registrar_horas_extras', { p: { ...v, horas: pNum(v.horas), recargo: Number(v.recargo) } }); await onListo() } catch (e) { msg.mal((e as Error).message) }
  }
  return (
    <Modal titulo="Registrar horas extras" icono="fa-business-time" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" onClick={() => void guardar()}>Guardar</button></>}>
      <Campo etiqueta="Técnico"><select aria-label="Técnico" className="campo-texto" value={v.tecnico_id} onChange={e => setV({ ...v, tecnico_id: e.target.value })}><option value="">— Elija —</option>
        {cat.tecnicos.filter(t => t.activo !== false).map(t => <option key={t.id} value={t.id}>{t.codigo} · {t.nombres}</option>)}</select></Campo>
      <div className="grid grid-cols-3 gap-3">
        <Campo etiqueta="Fecha"><input type="date" className="campo-texto" max={hoyISO()} value={v.fecha} onChange={e => setV({ ...v, fecha: e.target.value })} /></Campo>
        <Campo etiqueta="Horas (ej. 1,5 = 1:30)"><input aria-label="Horas extras" className="campo-texto" inputMode="decimal" value={v.horas} onChange={e => setV({ ...v, horas: e.target.value })} /></Campo>
        <Campo etiqueta="Recargo">{maestro ? <select className="campo-texto" value={v.recargo} onChange={e => setV({ ...v, recargo: e.target.value })}><option value="50">50 %</option><option value="100">100 %</option></select>
          : <input className="campo-texto" value="50 %" disabled />}</Campo>
      </div>
      {pNum(v.horas) ? <p className="text-xs text-slate-500">Son <b>{hm(pNum(v.horas))} h</b>.</p> : null}
      <Campo etiqueta="Motivo (qué se hizo)"><input aria-label="Motivo" className="campo-texto" value={v.motivo} onChange={e => setV({ ...v, motivo: e.target.value })} /></Campo>
      {msg.vista}
    </Modal>
  )
}
