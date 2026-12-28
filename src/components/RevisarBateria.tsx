// 118: las dos fotos de un cambio de batería (instalada y casco) junto a su serie escrita, para que el supervisor,
// el maestro o el gerente marque si la serie de la foto COINCIDE. También permite subir o cambiar la foto.
import { useState } from 'react'
import { supabase, mensajeError } from '../lib/supabase'
import { subirFoto } from '../lib/fotos'
import { useSesion } from '../lib/sesion'
import { fechaHora } from '../lib/formato'
import { ROLES_REVISAN_BATERIAS, type MovBateria } from '../lib/baterias'
import { Pildora, useToast } from './ui'
import { Miniatura } from './Fotos'

const fotoDe = (ruta: string) => ({ id: ruta, ruta, categoria: '', registro_origen_id: '', creado_en: '' })

export default function RevisarBateria({ m, otNumero, cerrada, onCambio }: { m: MovBateria; otNumero: string; cerrada?: boolean; onCambio: () => Promise<unknown> }) {
  const { perfil, tiene, esMaestro } = useSesion()
  const revisa = ROLES_REVISAN_BATERIAS.includes(perfil?.rol || '')
  const subeInstalada = !cerrada && (tiene('bodega') || tiene('operar_ot') || ['tecnico', 'lider_taller'].includes(perfil?.rol || '') || esMaestro)
  const subeCasco = !cerrada && (tiene('bodega') || esMaestro)
  return (
    <div className="grid md:grid-cols-2 gap-2" data-revisar-bateria={m.serie}>
      <Lado m={m} cual="instalada" titulo="Batería nueva instalada" serie={m.serie} ruta={m.foto_instalada} rev={m.rev_instalada} por={m.rev_instalada_por} en={m.rev_instalada_en}
        mia={m.instalada_es_mia && !esMaestro} revisa={revisa} sube={subeInstalada} otNumero={otNumero} onCambio={onCambio} />
      <Lado m={m} cual="casco" titulo="Casco recibido (la vieja)" serie={!m.casco_serie || m.casco_serie.startsWith('SINSERIE') ? 'sin serie (revise que sea una batería vieja)' : m.casco_serie} ruta={m.foto_casco} rev={m.rev_casco} por={m.rev_casco_por} en={m.rev_casco_en}
        mia={m.casco_es_mia && !esMaestro} revisa={revisa} sube={subeCasco} otNumero={otNumero} onCambio={onCambio} />
      {m.rev_obs && (m.rev_instalada === 'no_coincide' || m.rev_casco === 'no_coincide') && <p className="md:col-span-2 text-xs text-industrial-red font-bold">No coincide: {m.rev_obs}</p>}
    </div>
  )
}

function Lado({ m, cual, titulo, serie, ruta, rev, por, en, mia, revisa, sube, otNumero, onCambio }: {
  m: MovBateria; cual: 'instalada' | 'casco'; titulo: string; serie: string; ruta: string | null; rev: string | null; por: string | null; en: string | null
  mia: boolean; revisa: boolean; sube: boolean; otNumero: string; onCambio: () => Promise<unknown>
}) {
  const { esMaestro } = useSesion()
  const toast = useToast()
  const [ocupado, setOcupado] = useState(false)
  const [noCoincide, setNoCoincide] = useState(false)
  const [obs, setObs] = useState('')
  async function marcar(resultado: 'coincide' | 'no_coincide') {
    setOcupado(true)
    const r = await supabase.rpc('revisar_foto_bateria', { p_movimiento: m.id, p_foto: cual, p_resultado: resultado, p_obs: resultado === 'no_coincide' ? obs : null })
    setOcupado(false)
    if (r.error) { toast('No se guardó la revisión', mensajeError(r.error), 'alerta'); return }
    toast(resultado === 'coincide' ? 'Serie revisada: coincide' : 'Marcada: NO coincide (se avisó al maestro)', undefined, resultado === 'coincide' ? 'ok' : 'alerta')
    setNoCoincide(false); await onCambio()
  }
  async function subir(f: File) {
    setOcupado(true)
    try {
      const nueva = await subirFoto(f, { modulo: 'ot', carpeta: otNumero, categoria: cual === 'casco' ? 'bateria_casco' : 'bateria_instalada', tabla: 'ordenes_trabajo', registro: m.orden_trabajo_id || '' })
      const r = await supabase.rpc(cual === 'casco' ? 'foto_casco_bateria' : 'foto_bateria_instalada', { p_movimiento: m.id, p_ruta: nueva })
      if (r.error) throw new Error(mensajeError(r.error))
      toast('Foto guardada', 'Queda por revisar.'); await onCambio()
    } catch (e) { toast('No se guardó la foto', (e as Error).message, 'alerta') } finally { setOcupado(false) }
  }
  const borde = rev === 'coincide' ? 'border-emerald-300 bg-emerald-50/60' : rev === 'no_coincide' ? 'border-red-300 bg-red-50' : 'border-slate-200 bg-white'
  return (
    <div className={'border rounded-xl p-2 text-xs flex gap-3 ' + borde} data-lado={cual} data-rev={rev || 'pendiente'}>
      <div className="w-24 shrink-0">{ruta ? <Miniatura f={fotoDe(ruta)} /> : <div className="h-24 rounded-lg border-2 border-dashed border-red-300 flex items-center justify-center text-center text-[10px] text-industrial-red font-bold p-1">Falta la foto</div>}</div>
      <div className="flex-1 min-w-0 space-y-1">
        <p className="text-[10px] uppercase font-black text-slate-400">{titulo}</p>
        <p>Serie escrita: <b className="font-mono text-sm text-industrial-navy">{serie}</b></p>
        {rev === 'coincide' && <Pildora tipo="ok">✓ Coincide</Pildora>}
        {rev === 'no_coincide' && <Pildora tipo="mal">✗ No coincide</Pildora>}
        {!rev && ruta && <Pildora tipo="alerta">Por revisar</Pildora>}
        {rev && <p className="text-[10px] text-slate-500">{por}{en ? ` · ${fechaHora(en)}` : ''}</p>}
        {rev === 'no_coincide' && !esMaestro && <p className="text-[10px] text-industrial-red">Suba una foto nueva donde se lea la serie (o que lo revise el maestro).</p>}
        {ruta && (!rev || (rev === 'no_coincide' && esMaestro)) && revisa && (mia
          ? <p className="text-[10px] text-slate-500">Usted subió esta foto: la revisa otra persona.</p>
          : noCoincide
            ? <div className="space-y-1">
                <input className="campo-texto !py-1 text-xs" placeholder="¿Qué serie se ve en la foto?" value={obs} onChange={e => setObs(e.target.value)} data-obs-no-coincide />
                <div className="flex gap-1"><button type="button" className="btn-rojo !py-1" disabled={ocupado} onClick={() => void marcar('no_coincide')} data-confirmar-no-coincide>Guardar</button>
                  <button type="button" className="btn-gris !py-1" onClick={() => setNoCoincide(false)}>Cancelar</button></div>
              </div>
            : <div className="flex flex-wrap gap-1">
                <button type="button" className="btn-verde !py-1 !px-2" disabled={ocupado} onClick={() => void marcar('coincide')} data-coincide><i className="fa-solid fa-check" /> Coincide</button>
                <button type="button" className="btn-rojo !py-1 !px-2" disabled={ocupado} onClick={() => setNoCoincide(true)} data-no-coincide><i className="fa-solid fa-xmark" /> No coincide</button>
              </div>)}
        {sube && rev !== 'coincide' && <label className="inline-flex items-center gap-1 text-industrial-blue font-bold cursor-pointer underline" data-subir-foto={cual}>
          <i className="fa-solid fa-camera" />{ocupado ? 'Subiendo…' : ruta ? 'Cambiar foto' : 'Subir foto'}
          <input type="file" accept="image/*" capture="environment" className="hidden" aria-label={`Foto ${titulo}`} disabled={ocupado} onChange={e => { const f = e.target.files?.[0]; if (f) void subir(f) }} /></label>}
      </div>
    </div>
  )
}
