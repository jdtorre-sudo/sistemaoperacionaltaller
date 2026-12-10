import { useRef, useState } from 'react'
import { comprimir } from '../lib/fotos'
import { uuid } from '../lib/formato'
import type { FotoPendiente } from '../lib/cola'
import { useToast } from './ui'

const MAXIMO = 15
const aDataUrl = (b: Blob) => new Promise<string>((res, rej) => { const r = new FileReader(); r.onload = () => res(String(r.result)); r.onerror = () => rej(new Error('No se pudo leer la foto.')); r.readAsDataURL(b) })

/**
 * Fotos que el controlista toma mientras hace el acta (059). Quedan guardadas en el equipo con el borrador
 * (sirve sin señal) y se suben solas apenas el acta se guarda.
 */
export default function FotosActa({ categoria, titulo, fotos, onChange }: {
  categoria: FotoPendiente['categoria']; titulo: string; fotos: FotoPendiente[]; onChange: (f: FotoPendiente[]) => void
}) {
  const toast = useToast()
  const input = useRef<HTMLInputElement>(null)
  const [ocupado, setOcupado] = useState(false)
  const mias = fotos.filter(f => f.categoria === categoria)
  return (
    <div className="space-y-2 border-t border-slate-100 pt-3" data-fotos-acta={categoria}>
      <p className="text-[11px] font-bold uppercase tracking-wider text-slate-500">{titulo} <span className="normal-case font-normal">(opcional · se suben al guardar el acta)</span></p>
      <div className="flex flex-wrap gap-2 items-center">
        {mias.map(f => (
          <div key={f.id} className="relative w-24 h-24 rounded-xl overflow-hidden border border-slate-200">
            <img src={f.dato} alt={titulo} className="w-full h-full object-cover" />
            <button type="button" aria-label="Quitar foto" className="absolute top-1 right-1 bg-white/90 rounded-full w-6 h-6 text-industrial-red text-xs"
              onClick={() => onChange(fotos.filter(x => x.id !== f.id))}><i className="fa-solid fa-xmark" /></button>
          </div>
        ))}
        {fotos.length < MAXIMO && <button type="button" disabled={ocupado} onClick={() => input.current?.click()}
          className="w-24 h-24 rounded-xl border-2 border-dashed border-slate-300 hover:border-industrial-red text-slate-400 hover:text-industrial-red flex flex-col items-center justify-center gap-1 text-[10px] font-bold">
          <i className={`fa-solid ${ocupado ? 'fa-spinner fa-spin' : 'fa-camera'} text-lg`} />{ocupado ? 'Procesando…' : 'Tomar foto'}</button>}
      </div>
      <input ref={input} type="file" accept="image/*" capture="environment" multiple className="hidden" aria-label={titulo} onChange={async e => {
        const archivos = [...(e.target.files || [])]; e.target.value = ''
        if (!archivos.length) return
        setOcupado(true)
        try {
          const nuevas: FotoPendiente[] = []
          for (const a of archivos.slice(0, MAXIMO - fotos.length)) nuevas.push({ id: uuid(), categoria, dato: await aDataUrl(await comprimir(a)) })
          onChange([...fotos, ...nuevas])
          if (archivos.length > MAXIMO - fotos.length) toast('Máximo ' + MAXIMO + ' fotos por acta', 'Las demás se pueden agregar después en la ficha del acta.', 'alerta')
        } catch (err) { toast('No se pudo agregar la foto', (err as Error).message, 'alerta') }
        finally { setOcupado(false) }
      }} />
    </div>
  )
}
