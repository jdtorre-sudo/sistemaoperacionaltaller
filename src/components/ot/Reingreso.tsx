// 120 · Reingresos: un carro que vuelve por el MISMO SISTEMA dentro de 15 días de terminado el trabajo anterior.
// Se carga a los técnicos del trabajo anterior. El supervisor, el maestro o el gerente puede descartarlo con motivo.
import { useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import { supabase, ok, mensajeError } from '../../lib/supabase'
import { useSesion } from '../../lib/sesion'
import { fecha } from '../../lib/formato'
import { Campo, Modal, useToast } from '../ui'

export type Reingreso = {
  orden_trabajo_id: string; ot_numero: string; fecha_apertura: string; vehiculo: string; sistema_id: string; sistema: string; taller: string
  trabajo_nuevo: string; ot_anterior_id: string; ot_anterior: string; trabajo_anterior: string; terminado_en: string; dias: number
  tecnicos: string | null; descarte_id: string | null; descarte_motivo: string | null; descartado_por: string | null
}
export const ROLES_DESCARTAN_REINGRESO = ['maestro', 'supervisor', 'gerente']

/** Botón Descartar / Volver a contar de un reingreso (solo supervisor, maestro y gerente). */
export function BotonDescarte({ r, onListo }: { r: Reingreso; onListo: () => void }) {
  const { perfil } = useSesion()
  const toast = useToast()
  const [abierto, setAbierto] = useState(false)
  const [motivo, setMotivo] = useState('')
  const [enviando, setEnviando] = useState(false)
  if (!ROLES_DESCARTAN_REINGRESO.includes(perfil?.rol || '')) return null
  const guardar = async () => {
    setEnviando(true)
    try {
      if (r.descarte_id) ok(await supabase.rpc('anular_descarte_reingreso', { p_id: r.descarte_id, p_motivo: motivo }))
      else ok(await supabase.rpc('descartar_reingreso', { p_ot: r.orden_trabajo_id, p_sistema: r.sistema_id, p_motivo: motivo }))
      toast(r.descarte_id ? 'El reingreso vuelve a contar' : 'Reingreso descartado', undefined, 'ok')
      setAbierto(false); setMotivo(''); onListo()
    } catch (e) { toast('No se guardó', mensajeError(e), 'alerta') } finally { setEnviando(false) }
  }
  return <>
    <button type="button" data-descartar-reingreso className="btn-gris !py-1 !px-2 text-[11px]" onClick={() => setAbierto(true)}>
      <i className={`fa-solid ${r.descarte_id ? 'fa-rotate-left' : 'fa-ban'}`} />{r.descarte_id ? 'Volver a contar' : 'Descartar'}
    </button>
    {abierto && <Modal titulo={r.descarte_id ? 'Volver a contar el reingreso' : 'Descartar el reingreso'} icono="fa-rotate-left" onCerrar={() => setAbierto(false)}
      pie={<><button type="button" className="btn-gris" onClick={() => setAbierto(false)}>Cancelar</button>
        <button type="button" className="btn-rojo" data-confirmar-descarte disabled={enviando || motivo.trim().length < 5} onClick={guardar}>Guardar</button></>}>
      <p className="text-xs text-slate-600 mb-2">{r.vehiculo} · {r.sistema}: {r.ot_anterior} → {r.ot_numero} ({r.dias} días).
        {r.descarte_id ? ' Volverá a contar para los técnicos del trabajo anterior.' : ' No contará para los técnicos ni para el taller. Use esto si la falla no es culpa del taller (mal uso, choque, otra causa).'}</p>
      <Campo etiqueta="Motivo (mínimo 5 letras)"><textarea aria-label="Motivo del descarte" className="campo-texto" rows={3} value={motivo} onChange={e => setMotivo(e.target.value)} /></Campo>
    </Modal>}
  </>
}

/** Aviso arriba de la OT cuando el carro volvió por lo mismo. */
export function AvisoReingreso({ otId, clave }: { otId: string; clave: unknown }) {
  const [lista, setLista] = useState<Reingreso[]>([])
  const [n, setN] = useState(0)
  useEffect(() => {
    supabase.rpc('reingresos_ot', { p_ot: otId }).then(r => setLista(r.error ? [] : (r.data as Reingreso[]) || []))
  }, [otId, clave, n])
  if (!lista.length) return null
  return (
    <div className="bg-amber-50 border-b border-amber-300 px-4 py-2 space-y-1.5" data-aviso-reingreso>
      {lista.map(r => (
        <div key={r.sistema_id} className={'flex flex-wrap items-center gap-2 text-xs ' + (r.descarte_id ? 'text-slate-500' : 'text-amber-900')}>
          <i className="fa-solid fa-rotate-left text-amber-600" />
          <b>{r.descarte_id ? 'Reingreso descartado:' : 'REINGRESO:'}</b>
          <span>el carro vuelve por <b>{r.sistema}</b> a los {r.dias} días de la <Link className="underline font-bold" to={`/ot/${r.ot_anterior_id}`}>{r.ot_anterior}</Link>
            {' '}(terminado el {fecha(r.terminado_en)}: {r.trabajo_anterior}{r.tecnicos ? ` · técnicos ${r.tecnicos}` : ''}).</span>
          {r.descarte_id && <span className="italic">Motivo: {r.descarte_motivo}{r.descartado_por ? ` (${r.descartado_por})` : ''}</span>}
          <span className="flex-1" />
          <BotonDescarte r={r} onListo={() => setN(n + 1)} />
        </div>
      ))}
    </div>
  )
}
