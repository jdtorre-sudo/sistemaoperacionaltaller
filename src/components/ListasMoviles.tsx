// Listas de opciones que funcionan en el celular.
// En muchos celulares (sobre todo iPhone) las listas <datalist> del navegador no se despliegan.
// Este componente, montado una sola vez, muestra un desplegable propio para TODOS los campos
// que tienen lista (input con atributo list), mientras se escribe, en pantallas táctiles.
import { useEffect, useRef, useState } from 'react'

interface Opcion { v: string; t: string }
const norm = (s: string) => s.normalize('NFD').replace(/[̀-ͯ]/g, '').toUpperCase().trim()
const tactil = () => typeof window !== 'undefined' && (window.matchMedia?.('(pointer: coarse)').matches || 'ontouchstart' in window)

/** Pone el valor en el campo como si se hubiera escrito (para que React lo registre). */
function ponerValor(el: HTMLInputElement, v: string) {
  const set = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')?.set
  set?.call(el, v)
  el.dispatchEvent(new Event('input', { bubbles: true }))
}

export default function ListasMoviles() {
  const [campo, setCampo] = useState<HTMLInputElement | null>(null)
  const [opciones, setOpciones] = useState<Opcion[]>([])
  const [pos, setPos] = useState<{ top: number; left: number; width: number } | null>(null)
  const [texto, setTexto] = useState('')
  const elegido = useRef(false)

  useEffect(() => {
    if (!tactil()) return
    const leer = (el: HTMLInputElement) => {
      const id = el.dataset.lista || el.getAttribute('list')
      if (!id) return null
      // Se quita la lista nativa (en algunos celulares saldría duplicada) y se recuerda su id
      if (el.getAttribute('list')) { el.dataset.lista = id; el.removeAttribute('list') }
      const dl = document.getElementById(id)
      if (!dl) return []
      return [...dl.querySelectorAll('option')].map(o => ({ v: o.value, t: (o.textContent || '').trim() }))
    }
    const ubicar = (el: HTMLInputElement) => { const r = el.getBoundingClientRect(); setPos({ top: r.bottom + 2, left: r.left, width: Math.max(r.width, 220) }) }
    const alEnfocar = (e: FocusEvent) => {
      const el = e.target as HTMLInputElement
      if (!(el instanceof HTMLInputElement) || !(el.getAttribute('list') || el.dataset.lista)) return
      const ops = leer(el); if (!ops) return
      setCampo(el); setOpciones(ops); setTexto(el.value); ubicar(el)
    }
    const alEscribir = (e: Event) => {
      const el = e.target as HTMLInputElement
      if (!(el instanceof HTMLInputElement) || !el.dataset.lista) return
      if (elegido.current) { elegido.current = false; setCampo(null); return }
      const ops = leer(el) || []
      setCampo(el); setOpciones(ops); setTexto(el.value); ubicar(el)
    }
    const alSalir = (e: FocusEvent) => { if ((e.target as HTMLElement)?.dataset?.lista) setTimeout(() => setCampo(c => (c === e.target ? null : c)), 200) }
    const alMover = () => setCampo(c => { if (c) { const r = c.getBoundingClientRect(); setPos({ top: r.bottom + 2, left: r.left, width: Math.max(r.width, 220) }) } return c })
    document.addEventListener('focusin', alEnfocar)
    document.addEventListener('input', alEscribir, true)
    document.addEventListener('focusout', alSalir)
    window.addEventListener('scroll', alMover, true); window.addEventListener('resize', alMover)
    return () => {
      document.removeEventListener('focusin', alEnfocar); document.removeEventListener('input', alEscribir, true); document.removeEventListener('focusout', alSalir)
      window.removeEventListener('scroll', alMover, true); window.removeEventListener('resize', alMover)
    }
  }, [])

  if (!campo || !pos) return null
  const q = norm(texto)
  const vis = (q ? opciones.filter(o => norm(`${o.v} ${o.t}`).includes(q)) : opciones).slice(0, 40)
  if (!vis.length || (vis.length === 1 && vis[0].v === texto)) return null
  return (
    <div data-lista-movil role="listbox" style={{ position: 'fixed', top: pos.top, left: pos.left, width: pos.width, maxWidth: 'calc(100vw - 16px)', zIndex: 9999 }}
      className="bg-white border border-slate-300 rounded-xl shadow-2xl max-h-64 overflow-y-auto divide-y divide-slate-100">
      {vis.map((o, i) => (
        <button key={o.v + i} type="button" role="option" aria-selected={false} className="w-full text-left px-3 py-2.5 text-sm active:bg-blue-100 hover:bg-blue-50"
          onPointerDown={e => e.preventDefault()}
          onClick={() => { elegido.current = true; ponerValor(campo, o.v); setCampo(null) }}>
          <b>{o.v}</b>{o.t && o.t !== o.v && <span className="text-slate-500"> · {o.t}</span>}
        </button>))}
    </div>
  )
}
