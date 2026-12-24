/* eslint-disable @typescript-eslint/no-explicit-any */
// Reporte de parados para gerencia como IMAGEN (PNG): se dibuja en un canvas y se descarga, copia o comparte por WhatsApp.
import { useEffect, useState } from 'react'
import { fecha } from '../lib/formato'
import { fM, fN } from '../lib/inventario'
import { Cargando, Modal, useToast } from './ui'

type R = any
export const C = { navy: '#0f172a', azul: '#224f69', rojo: '#dc2626', rojoSuave: '#fee2e2', ambar: '#d97706', ambarSuave: '#fef3c7', verde: '#059669', verdeSuave: '#d1fae5',
  gris: '#64748b', grisClaro: '#e2e8f0', fondo: '#f1f5f9', blanco: '#ffffff', texto: '#0f172a' }
export const F = 'Inter, "Segoe UI", Arial, sans-serif'
const ANCHO = 1500

/** Datos que entran al reporte (las unidades paradas en este momento). */
export interface DatosReporteParados { paradas: R[]; entran: number; salen: number; hoy: string }

const semaforo = (p: R) => p.atraso > 0 ? C.rojo : p.atraso >= -1 ? C.ambar : C.verde

/** Parte el texto en líneas que caben en el ancho; si sobra, la última termina en “…”. */
export function cortar(ctx: CanvasRenderingContext2D, t: string, ancho: number, lineas: number): string[] {
  const palabras = (t || '').replace(/\s+/g, ' ').trim().split(' ').filter(Boolean); const out: string[] = []; let l = ''; let sobra = false
  for (const w of palabras) {
    const prueba = l ? l + ' ' + w : w
    if (ctx.measureText(prueba).width <= ancho || !l) { l = prueba; continue }
    out.push(l); l = w
    if (out.length === lineas) { sobra = true; break }
  }
  if (!sobra && l) out.push(l)
  if (sobra || ctx.measureText(out[out.length - 1] || '').width > ancho) {
    let u = out[out.length - 1] || ''; while (u && ctx.measureText(u + '…').width > ancho) u = u.slice(0, -1); out[out.length - 1] = u + '…'
  }
  return out
}

export function caja(ctx: CanvasRenderingContext2D, x: number, y: number, w: number, h: number, r: number, relleno: string, borde?: string) {
  ctx.beginPath(); ctx.moveTo(x + r, y); ctx.arcTo(x + w, y, x + w, y + h, r); ctx.arcTo(x + w, y + h, x, y + h, r); ctx.arcTo(x, y + h, x, y, r); ctx.arcTo(x, y, x + w, y, r); ctx.closePath()
  ctx.fillStyle = relleno; ctx.fill(); if (borde) { ctx.strokeStyle = borde; ctx.lineWidth = 1; ctx.stroke() }
}

export function texto(ctx: CanvasRenderingContext2D, t: string, x: number, y: number, tam: number, color = C.texto, peso = 400, alin: CanvasTextAlign = 'left') {
  ctx.font = `${peso} ${tam}px ${F}`; ctx.fillStyle = color; ctx.textAlign = alin; ctx.textBaseline = 'alphabetic'; ctx.fillText(t, x, y)
}

export async function cargarLogo(): Promise<HTMLImageElement | null> {
  return new Promise(res => { const i = new Image(); i.onload = () => res(i); i.onerror = () => res(null); i.src = (import.meta.env.BASE_URL || '/') + 'logo-blanco.png' })
}

/** Dibuja el reporte y devuelve el canvas. */
export async function dibujarReporteParados(d: DatosReporteParados): Promise<HTMLCanvasElement> {
  try { await document.fonts.ready } catch { /* sin fuentes: usa las del sistema */ }
  const logo = await cargarLogo()
  const lista = [...d.paradas].sort((a, b) => (b.atraso - a.atraso) || (b.dias_parado - a.dias_parado))
  const lucro = lista.reduce((a, p) => a + Number(p.lucro_cesante || 0), 0)
  const atrasados = lista.filter(p => p.atraso > 0)
  const prom = lista.length ? lista.reduce((a, p) => a + Number(p.dias_parado || 0), 0) / lista.length : 0
  const sinPron = lista.filter(p => !p.pronostico_actual).length
  const agrupar = (k: string) => { const m = new Map<string, { n: number; lucro: number; atraso: number }>()
    for (const p of lista) { const c = p[k] || 'Sin dato'; const x = m.get(c) || { n: 0, lucro: 0, atraso: 0 }; x.n++; x.lucro += Number(p.lucro_cesante || 0); if (p.atraso > 0) x.atraso++; m.set(c, x) }
    return [...m.entries()].sort((a, b) => b[1].n - a[1].n) }
  const porTipo = agrupar('tipo_dano').slice(0, 6), porResp = agrupar('responsable').slice(0, 6)

  // Medidas
  const M = 40, FILA = 58, CAB_T = 44
  const altoBarras = 60 + Math.max(porTipo.length, porResp.length, 1) * 40
  const alto = 130 + 150 + altoBarras + 40 + CAB_T + Math.max(lista.length, 1) * FILA + 110
  const escala = 2
  const cv = document.createElement('canvas'); cv.width = ANCHO * escala; cv.height = alto * escala
  const ctx = cv.getContext('2d')!; ctx.scale(escala, escala)
  ctx.fillStyle = C.fondo; ctx.fillRect(0, 0, ANCHO, alto)

  // Encabezado
  ctx.fillStyle = C.navy; ctx.fillRect(0, 0, ANCHO, 110); ctx.fillStyle = C.rojo; ctx.fillRect(0, 110, ANCHO, 5)
  let xT = M
  if (logo) { const h = 54, w = logo.width * h / logo.height; ctx.drawImage(logo, M, 28, w, h); xT = M + w + 24 }
  texto(ctx, 'UNIDADES PARADAS', xT, 58, 30, C.blanco, 800)
  texto(ctx, 'Reporte para gerencia · flota propia', xT, 86, 16, '#cbd5e1', 500)
  const ahora = new Date()
  texto(ctx, fecha(d.hoy), ANCHO - M, 58, 26, C.blanco, 800, 'right')
  texto(ctx, `Corte: ${ahora.toLocaleTimeString('es-EC', { hour: '2-digit', minute: '2-digit' })}`, ANCHO - M, 86, 16, '#cbd5e1', 500, 'right')

  // Indicadores
  let y = 140
  const kpis: [string, string, string, string][] = [
    ['Unidades paradas', String(lista.length), sinPron ? `${sinPron} sin pronóstico de salida` : 'todas con pronóstico', C.navy],
    ['Con atraso', String(atrasados.length), lista.length ? `${fN(atrasados.length / lista.length * 100, 0)} % del total` : '—', atrasados.length ? C.rojo : C.verde],
    ['Días promedio parado', lista.length ? fN(prom, 1) : '—', `máximo ${lista.length ? Math.max(...lista.map(p => p.dias_parado)) : 0} días`, C.azul],
    ['Lucro cesante acumulado', fM(lucro), 'días parado × valor por día', C.ambar],
    ['Hoy', `+${d.entran} / −${d.salen}`, 'entran / salen', C.azul]]
  const wk = (ANCHO - 2 * M - 4 * 16) / 5
  kpis.forEach(([k, v, s, col], i) => {
    const x = M + i * (wk + 16); caja(ctx, x, y, wk, 124, 16, C.blanco, C.grisClaro); ctx.fillStyle = col; ctx.fillRect(x, y + 16, 6, 92)
    texto(ctx, k.toUpperCase(), x + 24, y + 34, 13, C.gris, 700)
    ctx.font = `800 40px ${F}`; let tam = 40; while (ctx.measureText(v).width > wk - 44 && tam > 20) { tam -= 2; ctx.font = `800 ${tam}px ${F}` }
    texto(ctx, v, x + 24, y + 82, tam, col, 800); texto(ctx, s, x + 24, y + 108, 13, C.gris, 500)
  })
  y += 150

  // Barras: por tipo de daño y por responsable
  const wb = (ANCHO - 2 * M - 20) / 2
  const barras = (titulo: string, datos: [string, { n: number; lucro: number; atraso: number }][], x: number) => {
    caja(ctx, x, y, wb, altoBarras, 16, C.blanco, C.grisClaro); texto(ctx, titulo.toUpperCase(), x + 22, y + 34, 14, C.navy, 800)
    const max = Math.max(1, ...datos.map(z => z[1].n)); const xb = x + 230, anchoB = wb - 230 - 150
    datos.forEach(([nom, z], i) => {
      const yy = y + 62 + i * 40; ctx.font = `600 14px ${F}`
      texto(ctx, cortar(ctx, nom, 200, 1)[0] || '', x + 22, yy + 15, 14, C.texto, 600)
      caja(ctx, xb, yy, anchoB, 22, 6, C.fondo)
      const w1 = anchoB * z.n / max, w2 = anchoB * z.atraso / max
      if (w1 > 0) caja(ctx, xb, yy, Math.max(w1, 12), 22, 6, '#94a3b8')
      if (w2 > 0) caja(ctx, xb, yy, Math.max(w2, 12), 22, 6, C.rojo)
      texto(ctx, `${z.n}${z.atraso ? ` (${z.atraso} con atraso)` : ''}`, xb + anchoB + 12, yy + 16, 14, C.texto, 700)
    })
    if (!datos.length) texto(ctx, 'Sin unidades paradas', x + 22, y + 80, 14, C.gris)
  }
  barras('Por tipo de daño', porTipo, M); barras('Por responsable', porResp, M + wb + 20)
  y += altoBarras + 16
  // Leyenda de las barras
  caja(ctx, M, y + 4, 14, 14, 3, '#94a3b8'); texto(ctx, 'Unidades', M + 20, y + 16, 12, C.gris, 600)
  caja(ctx, M + 100, y + 4, 14, 14, 3, C.rojo); texto(ctx, 'Con atraso', M + 120, y + 16, 12, C.gris, 600)
  y += 24

  // Tabla (ordenada por atraso)
  const cols: [string, number, CanvasTextAlign][] = [['', 18, 'left'], ['UNIDAD', 130, 'left'], ['TIPO · CATEGORÍA', 190, 'left'], ['DESDE', 100, 'left'], ['DÍAS', 120, 'left'], ['ATRASO', 80, 'right'],
    ['SALIDA PREVISTA', 130, 'left'], ['RESPONSABLE', 150, 'left'], ['SITUACIÓN · REPUESTOS', 0, 'left'], ['LUCRO', 110, 'right']]
  const fijo = cols.reduce((a, c) => a + c[1], 0); cols[8][1] = ANCHO - 2 * M - fijo - 20
  caja(ctx, M, y, ANCHO - 2 * M, CAB_T + Math.max(lista.length, 1) * FILA + 8, 16, C.blanco, C.grisClaro)
  ctx.save(); ctx.beginPath(); ctx.rect(M, y, ANCHO - 2 * M, CAB_T); ctx.clip(); caja(ctx, M, y, ANCHO - 2 * M, CAB_T + 20, 16, C.navy); ctx.restore()
  let x = M + 10
  const xs = cols.map(c => { const r = x; x += c[1]; return r })
  cols.forEach(([n, w, a], i) => texto(ctx, n, a === 'right' ? xs[i] + w - 8 : xs[i] + 4, y + 28, 12, C.blanco, 700, a))
  y += CAB_T
  lista.forEach((p, i) => {
    const yy = y + i * FILA
    if (i % 2) { ctx.fillStyle = '#f8fafc'; ctx.fillRect(M + 1, yy, ANCHO - 2 * M - 2, FILA) }
    if (p.atraso > 0) { ctx.fillStyle = 'rgba(220,38,38,0.05)'; ctx.fillRect(M + 1, yy, ANCHO - 2 * M - 2, FILA) }
    ctx.fillStyle = semaforo(p); ctx.beginPath(); ctx.arc(xs[0] + 9, yy + FILA / 2, 7, 0, Math.PI * 2); ctx.fill()
    texto(ctx, p.codigo || '', xs[1] + 4, yy + 25, 16, C.navy, 800); texto(ctx, cortar(ctx, p.marca || '', 120, 1)[0] || '', xs[1] + 4, yy + 44, 12, C.gris, 500)
    ctx.font = `700 13px ${F}`; texto(ctx, cortar(ctx, p.tipo_dano || '', 180, 1)[0] || '', xs[2] + 4, yy + 25, 13, C.texto, 700)
    ctx.font = `400 12px ${F}`; texto(ctx, cortar(ctx, p.categoria || '', 180, 1)[0] || '', xs[2] + 4, yy + 44, 12, C.gris)
    texto(ctx, fecha(p.fecha_parada), xs[3] + 4, yy + 34, 13, C.texto, 500)
    // Días con barra contra el estándar
    const est = Number(p.dias_estandar || 0), dias = Number(p.dias_parado || 0)
    texto(ctx, `${dias} de ${est || '—'}`, xs[4] + 4, yy + 24, 14, C.texto, 700)
    caja(ctx, xs[4] + 4, yy + 34, 100, 8, 4, C.grisClaro)
    if (dias > 0) caja(ctx, xs[4] + 4, yy + 34, Math.min(100, est ? 100 * dias / est : 100), 8, 4, semaforo(p))
    const at = Number(p.atraso || 0)
    if (at > 0) { caja(ctx, xs[5] + 80 - 8 - 56, yy + 16, 56, 26, 13, C.rojoSuave); texto(ctx, `+${at}`, xs[5] + 80 - 8 - 28, yy + 34, 15, C.rojo, 800, 'center') }
    else texto(ctx, String(at), xs[5] + 80 - 8, yy + 34, 14, C.verde, 700, 'right')
    if (p.pronostico_actual) {
      texto(ctx, fecha(p.pronostico_actual), xs[6] + 4, yy + 26, 13, C.texto, 600)
      if (p.pronostico_inicial && p.pronostico_inicial !== p.pronostico_actual) texto(ctx, `antes ${fecha(p.pronostico_inicial)}`, xs[6] + 4, yy + 44, 11, C.gris)
    } else { caja(ctx, xs[6] + 4, yy + 16, 112, 26, 13, C.rojoSuave); texto(ctx, 'POR DEFINIR', xs[6] + 60, yy + 34, 12, C.rojo, 800, 'center') }
    ctx.font = `600 13px ${F}`; texto(ctx, cortar(ctx, p.responsable || '—', 140, 1)[0] || '', xs[7] + 4, yy + 26, 13, C.texto, 600)
    if (p.taller_externo) { ctx.font = `400 11px ${F}`; texto(ctx, cortar(ctx, 'Ext.: ' + p.taller_externo, 140, 1)[0] || '', xs[7] + 4, yy + 44, 11, C.gris) }
    const sit = p.observacion || p.ultimo_seguimiento || ''; const rep = [p.repuestos_faltantes, p.compras_pendientes].filter(Boolean).join(' · ')
    ctx.font = `400 13px ${F}`; const l1 = cortar(ctx, sit || '—', cols[8][1] - 10, rep ? 1 : 2)
    l1.forEach((t, k) => texto(ctx, t, xs[8] + 4, yy + 24 + k * 18, 13, C.texto))
    if (rep) { ctx.font = `600 12px ${F}`; texto(ctx, cortar(ctx, '▣ ' + rep, cols[8][1] - 10, 1)[0] || '', xs[8] + 4, yy + 44, 12, C.ambar, 600) }
    texto(ctx, fM(p.lucro_cesante), xs[9] + 110 - 8, yy + 34, 13, C.texto, 700, 'right')
    ctx.fillStyle = C.grisClaro; ctx.fillRect(M + 10, yy + FILA - 1, ANCHO - 2 * M - 20, 1)
  })
  if (!lista.length) texto(ctx, '¡No hay unidades paradas!', ANCHO / 2, y + 36, 18, C.verde, 700, 'center')
  y += Math.max(lista.length, 1) * FILA + 30

  // Pie
  const leyenda: [string, string][] = [[C.rojo, 'Pasó los días estándar'], [C.ambar, 'Por cumplirlos'], [C.verde, 'A tiempo']]
  let xl = M
  for (const [col, t] of leyenda) { ctx.fillStyle = col; ctx.beginPath(); ctx.arc(xl + 7, y + 10, 7, 0, Math.PI * 2); ctx.fill(); texto(ctx, t, xl + 20, y + 15, 13, C.gris, 600); ctx.font = `600 13px ${F}`; xl += 40 + ctx.measureText(t).width }
  texto(ctx, 'Ordenado por días de atraso. Los días, el atraso y el lucro cesante se calculan solos desde la tabla de parados.', M, y + 42, 12, C.gris)
  texto(ctx, 'Sistema de Gestión del Taller · Distrilógico', ANCHO - M, y + 42, 12, C.gris, 700, 'right')
  return cv
}

/** Ventana con la vista previa de la imagen y los botones para descargarla, copiarla o compartirla. */
export default function ReporteParados({ datos, onCerrar }: { datos: DatosReporteParados; onCerrar: () => void }) {
  const toast = useToast()
  const [img, setImg] = useState<{ url: string; blob: Blob } | null>(null)
  const nombre = `parados_${datos.hoy}.png`
  useEffect(() => {
    let vivo = true
    dibujarReporteParados(datos).then(cv => cv.toBlob(b => { if (b && vivo) setImg({ url: URL.createObjectURL(b), blob: b }) }, 'image/png'))
    return () => { vivo = false }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []) // se dibuja una vez, con los datos del momento en que se abrió
  useEffect(() => () => { if (img) URL.revokeObjectURL(img.url) }, [img])
  const descargar = () => { if (!img) return; const a = document.createElement('a'); a.href = img.url; a.download = nombre; a.click() }
  const copiar = async () => {
    try { await navigator.clipboard.write([new ClipboardItem({ 'image/png': img!.blob })]); toast('Imagen copiada', 'Péguela en WhatsApp o en el correo (Ctrl+V).') }
    catch { toast('No se pudo copiar', 'Su navegador no deja copiar imágenes: use Descargar.', 'alerta') }
  }
  const archivo = img ? new File([img.blob], nombre, { type: 'image/png' }) : null
  const puedeCompartir = !!archivo && typeof navigator.canShare === 'function' && navigator.canShare({ files: [archivo] })
  const compartir = async () => { try { await navigator.share({ files: [archivo!], title: 'Unidades paradas', text: `Unidades paradas al ${fecha(datos.hoy)}` }) } catch { /* cancelado */ } }
  return (
    <Modal titulo="Reporte de parados para gerencia (imagen)" icono="fa-image" ancho="max-w-6xl" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cerrar</button>
        <button type="button" className="btn-gris" disabled={!img} onClick={() => void copiar()}><i className="fa-solid fa-copy" />Copiar imagen</button>
        {puedeCompartir && <button type="button" className="btn-gris" onClick={() => void compartir()}><i className="fa-brands fa-whatsapp" />Compartir</button>}
        <button type="button" className="btn-rojo" data-descargar-reporte disabled={!img} onClick={descargar}><i className="fa-solid fa-download" />Descargar imagen</button></>}>
      {!img ? <Cargando /> : <div className="space-y-2">
        <p className="text-xs text-slate-500">Así se verá la imagen. Descárguela o cópiela y péguela en WhatsApp o en el correo para gerencia. Salen las unidades paradas en este momento, ordenadas por atraso.</p>
        <img src={img.url} alt="Reporte de unidades paradas" data-reporte-parados className="w-full rounded-xl border border-slate-200 shadow-sm" />
      </div>}
    </Modal>
  )
}
