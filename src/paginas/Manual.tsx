// Manual del sistema: fichas "fáciles" filtradas por rol (cada usuario ve lo suyo; el maestro elige el rol) y el manual maestro.
import { useMemo, useState } from 'react'
import { Link } from 'react-router-dom'
import { useSesion } from '../lib/sesion'
import { MANUAL, NOMBRE_ROL_MANUAL, ve, type Ficha } from '../lib/manual'
import { esc, imprimirDocumento } from '../lib/imprimir'
import { TituloSeccion } from '../components/ui'
import { ChipsFiltro } from '../components/TablaKardex'
import manualMaestro from '../../docs/MANUAL_MAESTRO.md?raw'

export default function Manual() {
  const { perfil } = useSesion()
  const maestro = perfil?.rol === 'maestro'
  const [rol, setRol] = useState<string>(perfil?.rol || 'tecnico')
  const [vista, setVista] = useState<'usuario' | 'maestro'>('usuario')
  const [q, setQ] = useState('')
  const grupos = useMemo(() => MANUAL.map(g => ({ ...g, fichas: g.fichas.filter(f => (rol === 'todos' || ve(f, rol)) && (!q || `${f.titulo} ${f.para} ${f.pasos.join(' ')}`.toLowerCase().includes(q.toLowerCase()))) })).filter(g => g.fichas.length), [rol, q])
  const nombre = rol === 'todos' ? 'Todos los usuarios' : NOMBRE_ROL_MANUAL[rol]
  return (
    <section className="space-y-5">
      <TituloSeccion icono="fa-book-open" titulo="Manual" subtitulo={vista === 'usuario' ? `Fichas cortas para el ${nombre?.toLowerCase()}: para qué sirve, el camino en dibujo, los pasos y lo que no hay que olvidar.` : 'Toda la lógica del sistema: reglas, fórmulas, roles, parámetros y decisiones.'}>
        <button type="button" className="btn-rojo" onClick={() => vista === 'usuario' ? imprimirManual(grupos, nombre || '') : imprimirMaestro()}><i className="fa-solid fa-print" />Imprimir / PDF</button>
      </TituloSeccion>
      {maestro && <div className="bg-slate-100 p-1.5 rounded-2xl border border-slate-200 flex gap-1 w-fit">
        {([['usuario', 'Manual de usuarios', 'fa-users'], ['maestro', 'Manual maestro', 'fa-crown']] as const).map(([k, n, i]) => <button key={k} type="button" onClick={() => setVista(k)} className={'py-2 px-3 rounded-xl text-xs font-bold flex items-center gap-1.5 ' + (vista === k ? 'bg-industrial-navy text-white shadow-md' : 'text-slate-600 hover:bg-white')}><i className={`fa-solid ${i}`} />{n}</button>)}
      </div>}
      {vista === 'maestro' && maestro ? <div className="tarjeta p-5 md:p-8 max-w-5xl" data-manual-maestro><Markdown texto={manualMaestro} /></div> : <>
        <div className="flex flex-wrap items-center gap-2">
          {maestro && <><span className="text-xs font-bold text-slate-500">Ver el manual de:</span>
            <ChipsFiltro opciones={[['todos', 'Todos'], ...Object.entries(NOMBRE_ROL_MANUAL)]} valor={rol} onChange={setRol} /></>}
          <input className="campo-texto max-w-xs" placeholder="Buscar en el manual…" value={q} onChange={e => setQ(e.target.value)} />
        </div>
        <div className="flex flex-wrap gap-2 text-xs">{grupos.map(g => <a key={g.titulo} href={`#g-${g.titulo}`} onClick={e => { e.preventDefault(); document.getElementById(`g-${g.titulo}`)?.scrollIntoView({ behavior: 'smooth' }) }} className="px-3 py-1.5 rounded-full bg-white border border-slate-200 font-bold text-industrial-navy hover:border-industrial-blue"><i className={`fa-solid ${g.icono} mr-1`} />{g.titulo}</a>)}</div>
        {grupos.map(g => <div key={g.titulo} id={`g-${g.titulo}`} className="space-y-3">
          <h2 className="text-lg font-extrabold text-industrial-navy flex items-center gap-2 border-b-2 border-industrial-red pb-1"><i className={`fa-solid ${g.icono}`} />{g.titulo}</h2>
          <div className="grid lg:grid-cols-2 gap-4">{g.fichas.map(f => <TarjetaFicha key={f.id} f={f} />)}</div>
        </div>)}
        {!grupos.length && <p className="text-sm text-slate-400">No hay fichas con esa búsqueda.</p>}
      </>}
    </section>
  )
}

function TarjetaFicha({ f }: { f: Ficha }) {
  return (
    <article className="tarjeta overflow-hidden" data-ficha-manual={f.id}>
      <header className="bg-marca-azul text-white px-4 py-3 flex items-center gap-3">
        <span className="w-10 h-10 rounded-2xl bg-industrial-red flex items-center justify-center shrink-0"><i className={`fa-solid ${f.icono} text-lg`} /></span>
        <h3 className="font-extrabold flex-1">{f.titulo}</h3>
        {f.ruta && <Link to={f.ruta} className="text-[11px] font-bold bg-white/15 hover:bg-white/25 rounded-lg px-2 py-1">Ir <i className="fa-solid fa-arrow-right" /></Link>}
      </header>
      <div className="p-4 space-y-3 text-sm">
        <p className="font-semibold text-slate-700"><i className="fa-solid fa-circle-question text-industrial-blue mr-1" />{f.para}</p>
        {f.flujo && <div className="flex flex-wrap items-center gap-1" aria-label="Flujo">{f.flujo.map((p, i) => <span key={i} className="flex items-center gap-1">
          <span className="bg-blue-50 border border-blue-200 text-industrial-navy rounded-xl px-2 py-1 text-xs font-bold"><b className="text-industrial-red mr-1">{i + 1}</b>{p}</span>
          {i < f.flujo!.length - 1 && <i className="fa-solid fa-arrow-right text-industrial-red text-xs" />}</span>)}</div>}
        <ol className="space-y-1">{f.pasos.map((p, i) => <li key={i} className="flex gap-2"><span className="w-5 h-5 rounded-full bg-industrial-navy text-white text-[10px] font-bold flex items-center justify-center shrink-0 mt-0.5">{i + 1}</span><span>{p}</span></li>)}</ol>
        {f.ojo && <div className="bg-amber-50 border-l-4 border-amber-400 rounded-r-xl p-2 space-y-1 text-xs">{f.ojo.map((o, i) => <p key={i}><i className="fa-solid fa-lightbulb text-amber-500 mr-1" />{o}</p>)}</div>}
      </div>
    </article>
  )
}

function imprimirManual(grupos: { titulo: string; fichas: Ficha[] }[], nombre: string) {
  const ficha = (f: Ficha) => `<section class="seg"><header><h2>${esc(f.titulo)}</h2></header><div class="cu"><p><b>¿Para qué sirve?</b> ${esc(f.para)}</p>
    ${f.flujo ? `<div class="flujo">${f.flujo.map((p, i) => `<span class="paso"><b>${i + 1}</b> ${esc(p)}</span>`).join('<span class="fl">➜</span>')}</div>` : ''}
    <ol>${f.pasos.map(p => `<li>${esc(p)}</li>`).join('')}</ol>${f.ojo ? `<div class="ojo">${f.ojo.map(o => `<p>💡 ${esc(o)}</p>`).join('')}</div>` : ''}</div></section>`
  imprimirDocumento('Manual de usuario', nombre, `<style>.flujo{display:flex;flex-wrap:wrap;align-items:center;gap:3px;margin:6px 0}.paso{background:#eef4fb;border:1px solid #bcd3ea;border-radius:6px;padding:2px 6px;font-weight:700;color:#224f69}.paso b{color:#e01e4b}.fl{color:#e01e4b;font-weight:800}
    ol{margin:4px 0 4px 18px;padding:0}li{margin:2px 0}.ojo{background:#fff8e6;border-left:3px solid #f5b400;padding:3px 8px;margin-top:4px}.ojo p{margin:2px 0}h1.g{font-size:14px;color:#224f69;border-bottom:2px solid #e01e4b;margin:14px 0 6px}</style>` +
    grupos.map(g => `<h1 class="g">${esc(g.titulo)}</h1>` + g.fichas.map(ficha).join('')).join(''), { subtitulo: `Para: ${nombre}` })
}

function imprimirMaestro() {
  const div = document.querySelector('[data-manual-maestro]')
  imprimirDocumento('Manual maestro del sistema', 'Distrilógico', `<style>h1{font-size:16px;color:#224f69}h2{font-size:13px;color:#224f69;border-bottom:2px solid #e01e4b;margin-top:14px}h3{font-size:11px}pre{background:#f1f5f9;padding:6px;border-radius:6px;white-space:pre-wrap;font-size:9px}code{background:#f1f5f9;padding:0 3px;border-radius:3px}</style>${div?.innerHTML || ''}`)
}

// Lector de Markdown sencillo (títulos, listas, tablas, bloques de código, negritas y código).
function Markdown({ texto }: { texto: string }) {
  const html = useMemo(() => md(texto), [texto])
  return <div className="manual-md text-sm leading-relaxed space-y-2" dangerouslySetInnerHTML={{ __html: html }} />
}
function md(t: string): string {
  const linea = (s: string) => esc(s).replace(/\*\*(.+?)\*\*/g, '<b>$1</b>').replace(/`([^`]+)`/g, '<code class="bg-slate-100 px-1 rounded text-[0.85em]">$1</code>').replace(/\*(.+?)\*/g, '<i>$1</i>')
  const out: string[] = []
  const L = t.split('\n')
  for (let i = 0; i < L.length; i++) {
    const l = L[i]
    if (l.startsWith('```')) { const b: string[] = []; i++; while (i < L.length && !L[i].startsWith('```')) b.push(L[i++]); out.push(`<pre class="bg-slate-100 border border-slate-200 rounded-xl p-3 text-xs overflow-x-auto">${esc(b.join('\n'))}</pre>`); continue }
    if (/^#{1,3} /.test(l)) { const n = l.match(/^#+/)![0].length; const c = n === 1 ? 'text-2xl font-black text-industrial-navy' : n === 2 ? 'text-lg font-extrabold text-industrial-navy border-b-2 border-industrial-red pb-1 mt-6' : 'text-base font-bold text-industrial-navy mt-3'; out.push(`<h${n} class="${c}">${linea(l.replace(/^#+ /, ''))}</h${n}>`); continue }
    if (l.startsWith('|')) { const filas: string[][] = []; while (i < L.length && L[i].startsWith('|')) { if (!/^\|[\s|:-]+\|$/.test(L[i])) filas.push(L[i].split('|').slice(1, -1).map(x => x.trim())); i++ } i--
      out.push(`<div class="overflow-x-auto"><table class="w-full text-xs border border-slate-200"><thead class="bg-slate-50"><tr>${filas[0].map(h => `<th class="p-1.5 text-left border border-slate-200">${linea(h)}</th>`).join('')}</tr></thead><tbody>${filas.slice(1).map(f => `<tr>${f.map(c => `<td class="p-1.5 border border-slate-200 align-top">${linea(c)}</td>`).join('')}</tr>`).join('')}</tbody></table></div>`); continue }
    if (/^\s*(-|\d+\.) /.test(l)) { const ord = /^\s*\d+\./.test(l); const it: string[] = []; while (i < L.length && /^\s*(-|\d+\.) /.test(L[i])) { const ind = L[i].match(/^\s*/)![0].length; it.push(`<li class="${ind ? 'ml-5' : ''}">${linea(L[i].replace(/^\s*(-|\d+\.) /, ''))}</li>`); i++ } i--
      out.push(`<${ord ? 'ol class="list-decimal' : 'ul class="list-disc'} pl-5 space-y-0.5">${it.join('')}</${ord ? 'ol' : 'ul'}>`); continue }
    if (l.trim() === '---') { out.push('<hr class="my-4 border-slate-200">'); continue }
    if (l.trim()) out.push(`<p>${linea(l)}</p>`)
  }
  return out.join('\n')
}
