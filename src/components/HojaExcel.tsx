// Ingreso rápido "como en Excel" (igual que las hojas del kardex): Tab / Enter / flechas,
// Ctrl+D copia la celda de arriba, se pueden pegar varias filas copiadas de Excel y cada
// fila se guarda sola al pasar a otra fila.
import { useRef, useState } from 'react'
import { Pildora, useToast } from './ui'

export interface ColHoja<F> {
  k: string; h: string; w?: number; t?: 'num' | 'date' | 'select'; lista?: string
  opciones?: string[]; ro?: (r: F) => React.ReactNode
}
export type FilaHoja = Record<string, string | undefined> & { _id?: string; _st?: '' | 'ok' | 'warn' | 'edit'; _msg?: string }

function pDate(v: string) {
  const s = v.trim(); if (!s) return ''
  let m = s.match(/^(\d{4})-(\d{1,2})-(\d{1,2})/); if (m) return `${m[1]}-${m[2].padStart(2, '0')}-${m[3].padStart(2, '0')}`
  m = s.match(/^(\d{1,2})[/\-.](\d{1,2})[/\-.](\d{2,4})$/); if (m) return `${m[3].length === 2 ? '20' + m[3] : m[3]}-${m[2].padStart(2, '0')}-${m[1].padStart(2, '0')}`
  if (/^\d{5}$/.test(s)) return new Date(Date.UTC(1899, 11, 30) + Number(s) * 864e5).toISOString().slice(0, 10)
  return ''
}

export function HojaExcel({ id, titulo, cols, blank, vacia, guardar, onGuardado }: {
  id: string; titulo?: string; cols: ColHoja<FilaHoja>[]
  blank: (ultima?: FilaHoja) => FilaHoja
  vacia: (r: FilaHoja) => boolean
  /** Guarda la fila; devuelve su id o lanza un error con el aviso. */
  guardar: (r: FilaHoja) => Promise<string>
  onGuardado?: () => void
}) {
  const toast = useToast()
  const [abierta, setAbierta] = useState(() => { try { return localStorage.getItem('hoja_' + id) !== '0' } catch { return true } })
  const asegurar = (fs: FilaHoja[]) => {
    let finales = 0; for (let i = fs.length - 1; i >= 0 && vacia(fs[i]); i--) finales++
    const ult = [...fs].reverse().find(r => !vacia(r)); const out = [...fs]
    while (finales < 6) { out.push(blank(ult)); finales++ }
    return out
  }
  const [filas, setFilas] = useState<FilaHoja[]>(() => asegurar([]))
  const ref = useRef(filas); ref.current = filas
  const tabla = useRef<HTMLTableSectionElement>(null)

  const cambiar = (i: number, k: string, v: string) => setFilas(fs => asegurar(fs.map((r, j) => j === i ? { ...r, [k]: v, _st: 'edit' as const } : r)))
  const marcar = (i: number, p: Partial<FilaHoja>) => setFilas(fs => fs.map((x, j) => j === i ? { ...x, ...p } : x))

  async function guardarFila(i: number) {
    const r = ref.current[i]; if (!r || vacia(r) || r._st !== 'edit') return
    try { const nid = await guardar(r); marcar(i, { _id: nid, _st: 'ok', _msg: '' }); onGuardado?.() }
    catch (e) { marcar(i, { _st: 'warn', _msg: (e as Error).message }) }
  }
  const enfocar = (fila: number, k: string) => {
    const el = tabla.current?.querySelector<HTMLInputElement>(`tr[data-r="${fila}"] [data-k="${k}"]`)
    if (el) { el.focus(); if (el.type === 'text') el.select(); el.scrollIntoView({ block: 'nearest', inline: 'nearest' }) }
  }
  function teclas(e: React.KeyboardEvent, i: number, k: string) {
    const el = e.target as HTMLInputElement
    if ((e.ctrlKey || e.metaKey) && (e.key === 'd' || e.key === 'D')) { e.preventDefault(); if (i > 0) cambiar(i, k, ref.current[i - 1][k] ?? ''); return }
    if (e.key === 'Enter') { e.preventDefault(); setTimeout(() => enfocar(i + 1, k), 0); return }
    if (el.tagName === 'SELECT' || el.type === 'date' || el.list) return
    if (e.key === 'ArrowDown') { e.preventDefault(); enfocar(i + 1, k) } else if (e.key === 'ArrowUp') { e.preventDefault(); enfocar(i - 1, k) }
  }
  function pegar(e: React.ClipboardEvent, i0: number, k: string) {
    let t = e.clipboardData.getData('text'); t = t.replace(/\r/g, '').replace(/\n+$/, '')
    if (!/[\t\n]/.test(t)) return
    e.preventDefault()
    const lineas = t.split('\n').map(l => l.split('\t')); const c0 = cols.findIndex(c => c.k === k)
    const nuevas = [...ref.current]
    lineas.forEach((celdas, li) => {
      const i = i0 + li; while (nuevas.length <= i) nuevas.push(blank(nuevas[nuevas.length - 1]))
      const r: FilaHoja = { ...nuevas[i] }
      celdas.forEach((v, ci) => { const c = cols[c0 + ci]; if (!c || c.ro) return; v = v.trim(); r[c.k] = c.t === 'date' ? (pDate(v) || r[c.k]) : v })
      r._st = 'edit'; nuevas[i] = r
    })
    const fs = asegurar(nuevas); ref.current = fs; setFilas(fs)
    void (async () => {
      for (let i = i0; i < i0 + lineas.length; i++) await guardarFila(i)
      const n = ref.current.slice(i0, i0 + lineas.length).filter(r => r._st === 'ok').length
      toast(`Pegadas ${lineas.length} filas · ${n} guardadas`, n < lineas.length ? `${lineas.length - n} con aviso (revise la columna Estado)` : undefined, n < lineas.length ? 'alerta' : 'ok')
    })()
  }
  const estado = (r: FilaHoja) => r._st === 'ok' ? <Pildora tipo="ok">✓ Guardado</Pildora> : r._st === 'warn' ? <Pildora tipo="mal">⚠ {r._msg}</Pildora> : r._st === 'edit' ? <Pildora tipo="neutro">sin guardar</Pildora> : null

  return (
    <details className="tarjeta p-3" open={abierta} onToggle={e => { const o = (e.target as HTMLDetailsElement).open; setAbierta(o); try { localStorage.setItem('hoja_' + id, o ? '1' : '0') } catch { /* */ } }}>
      <summary className="cursor-pointer text-xs"><b className="text-industrial-navy">✏️ {titulo || 'Ingreso rápido — escriba como en Excel'}</b>
        <span className="text-slate-500"> · Tab → siguiente columna · Enter ↓ fila de abajo · Ctrl+D copia la celda de arriba · puede pegar filas copiadas de Excel · cada fila se guarda sola al pasar a otra fila</span></summary>
      <div className="flex justify-end my-2"><button type="button" className="btn-gris" onClick={() => setFilas(fs => asegurar(fs.filter(r => r._st !== 'ok' && !vacia(r))))}>Limpiar filas ya guardadas</button></div>
      <div className="overflow-auto custom-scrollbar max-h-[45vh] border border-slate-200 rounded-xl">
        <table className="text-xs">
          <thead className="bg-slate-50 text-[10px] uppercase text-slate-500 sticky top-0 z-10">
            <tr><th className="p-1.5">#</th><th className="p-1.5 text-left">Estado</th>{cols.map(c => <th key={c.k} className="p-1.5 text-left whitespace-nowrap">{c.h}</th>)}</tr>
          </thead>
          <tbody ref={tabla}>
            {filas.map((r, i) => (
              <tr key={i} data-r={i} className={r._st === 'ok' ? 'bg-emerald-50/50' : r._st === 'warn' ? 'bg-red-50/50' : ''}
                onBlur={e => { const tr = e.currentTarget; setTimeout(() => { if (!tr.contains(document.activeElement)) void guardarFila(i) }, 0) }}>
                <td className="p-1 text-slate-400 text-right">{i + 1}</td>
                <td className="p-1 min-w-[100px]">{estado(r)}</td>
                {cols.map(c => {
                  if (c.ro) return <td key={c.k} className="p-1 text-right">{c.ro(r)}</td>
                  const comun = { 'data-k': c.k, value: r[c.k] ?? '', onKeyDown: (e: React.KeyboardEvent) => teclas(e, i, c.k), onPaste: (e: React.ClipboardEvent) => pegar(e, i, c.k) }
                  if (c.t === 'select') return (
                    <td key={c.k} className="p-1"><select {...comun} className="border border-slate-200 rounded-md px-1 py-1 text-xs bg-white" onChange={e => cambiar(i, c.k, e.target.value)}>
                      <option />{(c.opciones || []).map(o => <option key={o}>{o}</option>)}{r[c.k] && !(c.opciones || []).includes(r[c.k] as string) && <option>{r[c.k]}</option>}
                    </select></td>
                  )
                  return (
                    <td key={c.k} className="p-1"><input {...comun} type={c.t === 'date' ? 'date' : 'text'} inputMode={c.t === 'num' ? 'decimal' : undefined} list={c.lista} autoComplete="off"
                      className={'border border-slate-200 rounded-md px-1.5 py-1 text-xs bg-white focus:outline-none focus:border-industrial-blue ' + (c.t === 'num' ? 'text-right' : '')}
                      style={{ width: c.w || 110 }} onChange={e => cambiar(i, c.k, e.target.value)} /></td>
                  )
                })}
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </details>
  )
}
