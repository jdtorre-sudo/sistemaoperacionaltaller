// Diagrama de llantas (vista desde arriba): un toque en cada llanta para marcar su estado.
import { useState } from 'react'
import { ACCIONES_LLANTA, ESTADOS_LLANTA, estadoLlanta, gravedad, nombreEstadoLlanta, nombrePosicion, REPUESTOS, type Eje, type FilaLlanta } from '../lib/llantas'

interface Props {
  ejes: Eje[]
  valores: Record<string, FilaLlanta>
  previos?: Record<string, FilaLlanta>      // estado anterior (última entrega o último registro), para comparar
  onChange?: (v: Record<string, FilaLlanta>) => void
  conAccion?: boolean                        // novedades de la OT: acción (cambio, reparación…)
  titulo?: string
}

export default function DiagramaLlantas({ ejes, valores, previos, onChange, conAccion, titulo }: Props) {
  const [sel, setSel] = useState<string | null>(null)
  const ed = !!onChange
  const poner = (p: string, c: Partial<FilaLlanta>) => onChange?.({ ...valores, [p]: { ...(valores[p] || { posicion: p, estado: 'ok' }), posicion: p, ...c } })
  const empeoro = (p: string) => !!previos?.[p] && !!valores[p] && (gravedad(valores[p].estado) > gravedad(previos[p].estado) || (!!previos[p].serie && (valores[p].serie || '') !== previos[p].serie))
  const Llanta = ({ p }: { p: string }) => {
    const v = valores[p], e = estadoLlanta(v?.estado)
    return (
      <button type="button" data-llanta={p} title={`${nombrePosicion(p)}: ${v ? nombreEstadoLlanta(v.estado) : 'sin revisar'}`}
        onClick={() => setSel(sel === p ? null : p)}
        className={'w-9 h-16 sm:w-10 sm:h-[4.5rem] rounded-lg border-2 flex items-end justify-center pb-1 text-[9px] font-black text-white transition ' +
          (v ? `${e?.color} ${e?.borde}` : 'bg-slate-200 border-slate-300 text-slate-500') + (sel === p ? ' ring-4 ring-industrial-blue/40 scale-105' : '') + (empeoro(p) ? ' outline outline-2 outline-offset-2 outline-industrial-red' : '')}>
        {p.replace(/^E\d+-/, '')}
      </button>
    )
  }
  const s = sel ? valores[sel] : null
  return (
    <div className="space-y-3" data-llantas>
      <div className="flex flex-wrap items-center gap-2">
        {titulo && <p className="etiqueta !mb-0">{titulo}</p>}
        <span className="flex-1" />
        {ed && <button type="button" className="btn-verde !py-1 text-xs" onClick={() => {
          const n = { ...valores }; for (const p of [...ejes.flatMap(e => e.posiciones), ...REPUESTOS]) if (!n[p]) n[p] = { posicion: p, estado: 'ok', serie: previos?.[p]?.serie || null, marca: previos?.[p]?.marca || null }
          onChange!(n)
        }}><i className="fa-solid fa-check-double" />Las demás OK</button>}
      </div>
      <div className="flex flex-col lg:flex-row gap-4">
        {/* Camión visto desde arriba */}
        <div className="bg-slate-50 border border-slate-200 rounded-2xl p-3 flex flex-col items-center gap-3 shrink-0">
          <span className="text-[9px] font-bold uppercase text-slate-400">Frente</span>
          {ejes.map(e => {
            const izq = e.posiciones.filter(p => /-(I|IE|II)$/.test(p)), der = e.posiciones.filter(p => /-(D|DI|DE)$/.test(p))
            return (
              <div key={e.n} className="flex items-center gap-1">
                <div className="flex gap-1">{izq.map(p => <Llanta key={p} p={p} />)}</div>
                <div className="w-20 sm:w-28 h-3 bg-slate-400 rounded-full relative"><span className="absolute -top-4 left-1/2 -translate-x-1/2 text-[9px] font-bold text-slate-500">Eje {e.n}</span></div>
                <div className="flex gap-1">{der.map(p => <Llanta key={p} p={p} />)}</div>
              </div>
            )
          })}
          <div className="flex items-center gap-2 pt-1 border-t border-slate-200 w-full justify-center"><span className="text-[9px] font-bold uppercase text-slate-400">Emergencia</span>{REPUESTOS.map(p => <Llanta key={p} p={p} />)}</div>
        </div>
        {/* Detalle de la llanta elegida */}
        <div className="flex-1 min-w-0">
          {!sel ? <p className="text-xs text-slate-500">Toque una llanta para {ed ? 'marcar su estado' : 'ver su detalle'}. {ed && 'Las que quedan en gris no se han revisado.'}</p> : (
            <div className="border border-slate-200 rounded-2xl p-3 space-y-3 text-xs" data-detalle-llanta={sel}>
              <div className="flex items-center gap-2"><b className="text-industrial-navy">{nombrePosicion(sel)}</b><span className="text-slate-400">({sel})</span><span className="flex-1" />
                <button type="button" className="text-slate-400 hover:text-slate-700" aria-label="Cerrar" onClick={() => setSel(null)}><i className="fa-solid fa-xmark" /></button></div>
              {previos?.[sel] && <p className="text-slate-500">Antes: <b>{nombreEstadoLlanta(previos[sel].estado)}</b>{previos[sel].serie ? ` · serie ${previos[sel].serie}` : ''}{previos[sel].labrado_mm != null && previos[sel].labrado_mm !== '' ? ` · ${previos[sel].labrado_mm} mm` : ''}</p>}
              {ed ? <>
                <div className="flex flex-wrap gap-1">{ESTADOS_LLANTA.map(e => (
                  <button key={e.k} type="button" onClick={() => poner(sel, { estado: e.k })}
                    className={'px-2.5 py-1.5 rounded-lg border text-[11px] font-bold ' + (s?.estado === e.k ? 'bg-industrial-navy text-white border-industrial-navy' : 'bg-white border-slate-200 text-slate-600')}>{e.n}</button>))}</div>
                {conAccion && <div className="flex flex-wrap gap-1">{ACCIONES_LLANTA.map(a => (
                  <button key={a.k} type="button" onClick={() => poner(sel, { accion: a.k })}
                    className={'px-2.5 py-1.5 rounded-lg border text-[11px] font-bold ' + ((s?.accion || 'ninguna') === a.k ? 'bg-industrial-red text-white border-industrial-red' : 'bg-white border-slate-200 text-slate-600')}>{a.n}</button>))}</div>}
                <div className="grid grid-cols-3 gap-2">
                  <label className="space-y-1"><span className="etiqueta">Labrado (mm)</span><input aria-label="Labrado" className="campo-texto !py-1.5" inputMode="decimal" value={s?.labrado_mm ?? ''} onChange={e => poner(sel, { labrado_mm: e.target.value })} /></label>
                  <label className="space-y-1"><span className="etiqueta">Marca</span><input aria-label="Marca" className="campo-texto !py-1.5" value={s?.marca ?? ''} onChange={e => poner(sel, { marca: e.target.value })} /></label>
                  <label className="space-y-1"><span className="etiqueta">Serie (n.º de fuego)</span><input aria-label="Serie" className="campo-texto !py-1.5" value={s?.serie ?? ''} onChange={e => poner(sel, { serie: e.target.value.toUpperCase() })} /></label>
                </div>
                <label className="space-y-1 block"><span className="etiqueta">Observación</span><input aria-label="Observación de la llanta" className="campo-texto !py-1.5" value={s?.observacion ?? ''} onChange={e => poner(sel, { observacion: e.target.value })} /></label>
              </> : s ? <p><b>{nombreEstadoLlanta(s.estado)}</b>{s.labrado_mm != null && s.labrado_mm !== '' ? ` · ${s.labrado_mm} mm` : ''}{s.marca ? ` · ${s.marca}` : ''}{s.serie ? ` · serie ${s.serie}` : ''}{s.observacion ? ` · ${s.observacion}` : ''}</p> : <p className="text-slate-400">Sin registro.</p>}
            </div>
          )}
          <div className="flex flex-wrap gap-2 mt-3">{ESTADOS_LLANTA.map(e => <span key={e.k} className="flex items-center gap-1 text-[10px] text-slate-500"><span className={`w-3 h-3 rounded ${e.color}`} />{e.n}</span>)}
            {previos && <span className="flex items-center gap-1 text-[10px] text-industrial-red font-bold"><span className="w-3 h-3 rounded outline outline-2 outline-industrial-red" />Empeoró o cambió la serie</span>}</div>
        </div>
      </div>
    </div>
  )
}
