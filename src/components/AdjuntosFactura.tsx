// PDF y XML de la factura que sube el proveedor en su portal (tabla facturas_adjuntos, script 034).
import { useEffect, useState } from 'react'
import { rpc } from '../lib/personal'

export interface Adjunto { id: string; invitacion_id: string; tipo: 'pdf' | 'xml'; nombre: string; bytes?: number }

/** Lee un archivo del equipo para mandarlo a la base: el PDF en base64 y el XML como texto. */
export async function leerAdjunto(f: File, tipo: 'pdf' | 'xml'): Promise<{ nombre: string; datos: string; bytes: number }> {
  if (f.size > 3 * 1024 * 1024) throw new Error(`El archivo ${f.name} pesa más de 3 MB.`)
  if (tipo === 'xml') return { nombre: f.name, datos: await f.text(), bytes: f.size }
  if (!/\.pdf$/i.test(f.name) && f.type !== 'application/pdf') throw new Error('Elija un archivo PDF.')
  const b = new Uint8Array(await f.arrayBuffer()); let s = ''
  for (let i = 0; i < b.length; i += 0x8000) s += String.fromCharCode(...b.subarray(i, i + 0x8000))
  return { nombre: f.name, datos: btoa(s), bytes: f.size }
}

/** Abre el PDF en otra pestaña o descarga el XML. */
export async function abrirAdjunto(a: Adjunto, portal = false) {
  const d = await rpc(portal ? 'portal_ver_adjunto' : 'ver_factura_adjunto', { p_id: a.id }) as { nombre: string; tipo: string; datos: string }
  let blob: Blob
  if (d.tipo === 'pdf') { const s = atob(d.datos); const b = new Uint8Array(s.length); for (let i = 0; i < s.length; i++) b[i] = s.charCodeAt(i); blob = new Blob([b], { type: 'application/pdf' }) }
  else blob = new Blob([d.datos], { type: 'application/xml' })
  const url = URL.createObjectURL(blob)
  if (d.tipo === 'pdf') { const w = window.open(url, '_blank'); if (w) return }
  const a2 = document.createElement('a'); a2.href = url; a2.download = d.nombre; document.body.appendChild(a2); a2.click(); a2.remove()
}

export function BotonesAdjuntos({ lista, portal = false }: { lista: Adjunto[]; portal?: boolean }) {
  const [error, setError] = useState('')
  if (!lista.length) return null
  return (
    <span className="inline-flex flex-wrap items-center gap-1" data-adjuntos-factura>
      {lista.map(a => <button key={a.id} type="button" className="btn-gris !py-0.5 !px-2 text-[11px]" title={a.nombre} onClick={() => { setError(''); abrirAdjunto(a, portal).catch(e => setError((e as Error).message)) }}>
        <i className={`fa-solid ${a.tipo === 'pdf' ? 'fa-file-pdf text-industrial-red' : 'fa-file-code text-industrial-blue'}`} />{a.tipo === 'pdf' ? 'Ver PDF' : 'Descargar XML'}</button>)}
      {error && <span className="text-industrial-red text-[11px]">{error}</span>}
    </span>
  )
}

/** Botones “Ver PDF / Descargar XML” de la factura de una invitación (para compras y jefes). */
export default function AdjuntosFactura({ invitacion, antes }: { invitacion: string; antes?: string }) {
  const [lista, setLista] = useState<Adjunto[]>([])
  useEffect(() => { rpc('adjuntos_factura', { p_invitaciones: [invitacion] }).then(r => setLista((r || []) as Adjunto[])).catch(() => setLista([])) }, [invitacion])
  if (!lista.length) return null
  return antes ? <span className="inline-flex flex-wrap items-center gap-2">{antes} <BotonesAdjuntos lista={lista} /></span> : <BotonesAdjuntos lista={lista} />
}
