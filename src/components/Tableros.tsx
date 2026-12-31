// Piezas comunes de los tableros: selector de período, gráfico de barras y botones de exportación.
import { useState } from 'react'
import { hoyISO } from '../lib/formato'
import { calcularPeriodo, type ModoPeriodo, type Periodo } from '../lib/tableros'
import { ChipsFiltro } from './TablaKardex'

const MODOS: [ModoPeriodo, string][] = [['dia', 'Diario'], ['semana', 'Semanal'], ['periodo', 'Período 24-24'], ['mes', 'Mes'], ['rango', 'Rango']]

export function usePeriodo(inicial: ModoPeriodo = 'periodo', corte = 24) {
  const [modo, setModo] = useState<ModoPeriodo>(inicial)
  const [ref, setRef] = useState(hoyISO())
  const [hasta, setHasta] = useState(hoyISO())
  const p: Periodo = calcularPeriodo(modo, ref, corte, hasta)
  const vista = (
    <div className="flex flex-wrap items-center gap-2" data-periodo>
      <ChipsFiltro opciones={MODOS.map(([k, n]) => [k, n === 'Período 24-24' ? `Período ${corte}-${corte}` : n])} valor={modo} onChange={v => setModo(v as ModoPeriodo)} />
      <input type="date" aria-label={modo === 'rango' ? 'Desde' : 'Fecha'} className="campo-texto w-auto !py-1.5" value={ref} onChange={e => e.target.value && setRef(e.target.value)} />
      {modo === 'rango' && <input type="date" aria-label="Hasta" className="campo-texto w-auto !py-1.5" value={hasta} onChange={e => e.target.value && setHasta(e.target.value)} />}
      <span className="text-xs font-bold text-industrial-navy">{p.label}</span>
    </div>
  )
  return { ...p, modo, vista }
}

export function BotonesExportar({ excel, pdf, deshabilitado }: { excel: () => void; pdf: () => void; deshabilitado?: boolean }) {
  return (
    <div className="flex gap-2">
      <button type="button" className="btn-gris !py-1.5" disabled={deshabilitado} onClick={excel}><i className="fa-solid fa-file-excel text-emerald-600" />Excel</button>
      <button type="button" className="btn-gris !py-1.5" disabled={deshabilitado} onClick={pdf}><i className="fa-solid fa-file-pdf text-industrial-red" />PDF</button>
    </div>
  )
}

/** Gráfico de barras simple (SVG), en el azul institucional como el portal del técnico. */
export function Barras({ datos, unidad = 'h', alto = 220, color = '#1e3a8a' }: { datos: { k: string; v: number; t?: string; c?: string }[]; unidad?: string; alto?: number; color?: string }) {
  if (!datos.length) return <p className="text-xs text-slate-400">Sin datos en el período.</p>
  const W = Math.max(560, datos.length * 34), H = alto, pad = { l: 36, r: 8, t: 14, b: 34 }
  const max = Math.max(1, ...datos.map(d => d.v)), paso = niceStep(max), tope = Math.ceil(max / paso) * paso
  const bw = (W - pad.l - pad.r) / datos.length, y = (v: number) => pad.t + (H - pad.t - pad.b) * (1 - v / tope)
  const marcas: number[] = []; for (let v = 0; v <= tope + 1e-9; v += paso) marcas.push(v)
  return (
    <div className="overflow-x-auto custom-scrollbar">
      <svg viewBox={`0 0 ${W} ${H}`} style={{ width: '100%', minWidth: datos.length * 30 + 50, height: 'auto', display: 'block' }} role="img" aria-label="Gráfico de barras">
        {marcas.map(v => <g key={v}><line x1={pad.l} x2={W - pad.r} y1={y(v)} y2={y(v)} stroke="#f1f5f9" /><text x={pad.l - 6} y={y(v) + 3} fontSize="10" textAnchor="end" fill="#94a3b8">{Math.round(v * 10) / 10}</text></g>)}
        {datos.map((d, i) => {
          const w = Math.min(bw * 0.7, 46), x = pad.l + i * bw + (bw - w) / 2, h = Math.max(0, y(0) - y(d.v))
          return <g key={i}><rect x={x} y={y(d.v)} width={w} height={h} rx={5} fill={d.c || color}><title>{`${d.t || d.k}: ${d.v.toLocaleString('es-EC', { maximumFractionDigits: 2 })} ${unidad}`}</title></rect>
            <text x={x + w / 2} y={H - pad.b + 14} fontSize="9.5" textAnchor="middle" fill="#64748b">{d.k}</text></g>
        })}
      </svg>
    </div>
  )
}
function niceStep(max: number) { const raw = max / 4, p = Math.pow(10, Math.floor(Math.log10(raw))), n = raw / p; return (n <= 1 ? 1 : n <= 2 ? 2 : n <= 5 ? 5 : 10) * p }

/** Barra horizontal con porcentaje (para gasto por causa, zona, etc.). */
export function BarraH({ k, v, max, texto }: { k: string; v: number; max: number; texto: string }) {
  return (
    <div className="text-xs">
      <div className="flex justify-between gap-2"><span className="font-semibold text-slate-700 truncate">{k}</span><b className="text-industrial-navy whitespace-nowrap">{texto}</b></div>
      <div className="h-2 bg-slate-100 rounded-full mt-1"><div className="h-2 bg-industrial-red rounded-full" style={{ width: `${max > 0 ? Math.max(2, v / max * 100) : 0}%` }} /></div>
    </div>
  )
}
