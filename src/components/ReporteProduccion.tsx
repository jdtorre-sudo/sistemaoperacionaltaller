/* eslint-disable @typescript-eslint/no-explicit-any */
// Reporte de producción de técnicos como IMAGEN (PNG) para mandar por WhatsApp (108).
// Una fila por técnico, ordenados de mejor a peor, con barra de color (verde / amarillo / rojo).
import { useEffect, useState } from 'react'
import { hm, nombreTaller } from '../lib/formato'
import { fN } from '../lib/inventario'
import { Cargando, Modal, useToast } from './ui'
import { leer } from '../lib/tableros'
import { C, F, caja, cargarLogo, cortar, texto } from './ReporteParados'

type R = any
const ANCHO = 1080 // ancho cómodo para ver en el celular sin hacer zoom

export interface Conteos { carros_total: number; trabajos_total: number; por_tecnico: Record<string, { trabajos: number; carros: number }> }
export interface DatosReporteProduccion { filas: R[]; periodo: string; verde: number; amarillo: number; conteos: Conteos | null }
const plural = (n: number, s: string, p: string) => `${n} ${n === 1 ? s : p}`

const colorDe = (u: number | null, d: DatosReporteProduccion) =>
  u == null ? { fuerte: C.gris, suave: C.grisClaro, txt: 'Sin asistencia' }
    : u >= d.verde ? { fuerte: C.verde, suave: C.verdeSuave, txt: 'Bien' }
      : u >= d.amarillo ? { fuerte: C.ambar, suave: C.ambarSuave, txt: 'Debe mejorar' }
        : { fuerte: C.rojo, suave: C.rojoSuave, txt: 'Bajo' }

/** Dibuja el reporte y devuelve el canvas. */
export async function dibujarReporteProduccion(d: DatosReporteProduccion): Promise<HTMLCanvasElement> {
  try { await document.fonts.ready } catch { /* usa las fuentes del sistema */ }
  const logo = await cargarLogo()
  const util = (f: R) => f.utilizacion == null ? null : Number(f.utilizacion)
  // agrupados por taller (mecánica, soldadura…) y de mejor a peor
  const talleres = new Map<string, R[]>()
  const sinAsist = d.filas.filter(f => util(f) == null)
  for (const f of d.filas.filter(f => util(f) != null)) { const k = f.especialidad || 'otro'; talleres.set(k, [...(talleres.get(k) || []), f]) }
  const orden = (k: string) => ({ mecanica: 0, soldadura: 1, ambas: 2 } as Record<string, number>)[k] ?? 3
  const grupos = [...talleres.entries()].sort((a, b) => orden(a[0]) - orden(b[0]))
    .map(([k, l]) => [k, [...l].sort((a, b) => (util(b) ?? -1) - (util(a) ?? -1))] as const)
  const conDato = d.filas.filter(f => util(f) != null)
  const est = conDato.reduce((a, f) => a + Number(f.horas_estandar || 0), 0)
  const pres = conDato.reduce((a, f) => a + Number(f.horas_presentes || 0), 0)
  const prom = pres > 0 ? est / pres * 100 : null
  const cnt = (id: string) => d.conteos?.por_tecnico?.[id] || { trabajos: 0, carros: 0 }

  const M = 36, FILA = 92, CAB_G = 56
  const medir = document.createElement('canvas').getContext('2d')!; medir.font = `500 17px ${F}`
  const lineasSin = sinAsist.length ? cortar(medir, sinAsist.map(f => f.nombres).join(', '), ANCHO - M * 2 - 48, 4) : []
  const altoSin = lineasSin.length ? 60 + lineasSin.length * 26 + 18 : 0
  const alto = 120 + 190 + grupos.reduce((a, [, l]) => a + CAB_G + l.length * FILA + 18, 0) + (grupos.length ? 0 : 80) + altoSin + 120
  const escala = 2
  const cv = document.createElement('canvas'); cv.width = ANCHO * escala; cv.height = alto * escala
  const ctx = cv.getContext('2d')!; ctx.scale(escala, escala)
  ctx.fillStyle = C.fondo; ctx.fillRect(0, 0, ANCHO, alto)

  // Encabezado
  ctx.fillStyle = C.navy; ctx.fillRect(0, 0, ANCHO, 112); ctx.fillStyle = C.rojo; ctx.fillRect(0, 112, ANCHO, 5)
  let xT = M
  if (logo) { const h = 50, w = logo.width * h / logo.height; ctx.drawImage(logo, M, 30, w, h); xT = M + w + 22 }
  texto(ctx, 'PRODUCCIÓN DE TÉCNICOS', xT, 58, 30, C.blanco, 800)
  texto(ctx, d.periodo, xT, 90, 19, '#cbd5e1', 600)

  // Resumen: promedio + carros atendidos + trabajos terminados
  let y = 140
  const pc = colorDe(prom, d)
  caja(ctx, M, y, 400, 160, 18, C.blanco, C.grisClaro)
  texto(ctx, 'PROMEDIO DEL TALLER', M + 24, y + 38, 15, C.gris, 800)
  texto(ctx, prom == null ? '—' : fN(prom, 0) + ' %', M + 24, y + 106, 60, pc.fuerte, 800)
  texto(ctx, `${hm(est)} h producidas de ${hm(pres)} h presentes`, M + 24, y + 140, 15, C.gris, 500)
  const cuadros: [string, string, string][] = [
    ['CARROS ATENDIDOS', d.conteos ? String(d.conteos.carros_total) : '—', 'distintos en el período'],
    ['TRABAJOS TERMINADOS', d.conteos ? String(d.conteos.trabajos_total) : '—', 'por todo el taller']]
  const wq = (ANCHO - M * 2 - 400 - 2 * 16) / 2
  cuadros.forEach(([t, n, sub], i) => {
    const x = M + 400 + 16 + i * (wq + 16)
    caja(ctx, x, y, wq, 160, 18, C.blanco, C.grisClaro)
    texto(ctx, t, x + wq / 2, y + 38, 15, C.gris, 800, 'center')
    texto(ctx, n, x + wq / 2, y + 106, 60, C.navy, 800, 'center')
    texto(ctx, sub, x + wq / 2, y + 140, 15, C.gris, 500, 'center')
  })
  y += 160 + 30

  // Una tarjeta por taller
  for (const [taller, lista] of grupos) {
    const hGrupo = CAB_G + lista.length * FILA
    caja(ctx, M, y, ANCHO - M * 2, hGrupo, 18, C.blanco, C.grisClaro)
    texto(ctx, (taller === 'ambas' ? 'Mecánica y soldadura' : nombreTaller(taller)).toUpperCase(), M + 24, y + 36, 17, C.navy, 800)
    texto(ctx, `${lista.length} técnico${lista.length === 1 ? '' : 's'}`, ANCHO - M - 24, y + 36, 15, C.gris, 600, 'right')
    let yf = y + CAB_G
    lista.forEach((f, i) => {
      const u = util(f), c = colorDe(u, d)
      ctx.fillStyle = C.grisClaro; ctx.fillRect(M + 20, yf, ANCHO - M * 2 - 40, 1)
      // puesto
      caja(ctx, M + 22, yf + 22, 46, 46, 23, c.suave)
      texto(ctx, String(i + 1), M + 45, yf + 53, 20, c.fuerte, 800, 'center')
      // nombre y, a su lado, trabajos y carros
      const k = cnt(f.tecnico_id)
      const etiqueta = `${plural(k.trabajos, 'trabajo', 'trabajos')} · ${plural(k.carros, 'carro', 'carros')}`
      ctx.font = `700 16px ${F}`; const wEt = ctx.measureText(etiqueta).width + 24
      const xFin = M + 520 - 16
      ctx.font = `700 22px ${F}`
      const nom = cortar(ctx, String(f.nombres || ''), Math.max(150, xFin - (M + 86) - wEt - 12), 1)[0]
      texto(ctx, nom, M + 86, yf + 42, 22, C.texto, 700)
      ctx.font = `700 22px ${F}`; const xEt = M + 86 + ctx.measureText(nom).width + 12
      caja(ctx, xEt, yf + 20, wEt, 30, 15, '#e0ecf3')
      texto(ctx, etiqueta, xEt + 12, yf + 41, 16, C.azul, 700)
      const extras = [`${hm(Number(f.horas_estandar || 0))} de ${hm(Number(f.horas_presentes || 0))} h`]
      if (Number(f.faltas)) extras.push(`${f.faltas} falta${Number(f.faltas) > 1 ? 's' : ''}`)
      if (Number(f.atrasos)) extras.push(`${f.atrasos} atraso${Number(f.atrasos) > 1 ? 's' : ''}`)
      texto(ctx, extras.join('  ·  '), M + 86, yf + 70, 16, Number(f.faltas) ? C.rojo : C.gris, 500)
      // barra
      const xb = M + 520, wb = ANCHO - M - 24 - 130 - xb
      caja(ctx, xb, yf + 32, wb, 26, 13, C.fondo)
      if (u != null) caja(ctx, xb, yf + 32, Math.max(26, wb * Math.min(u, 120) / 120), 26, 13, c.fuerte)
      // marca de la meta (verde)
      const xm = xb + wb * Math.min(d.verde, 120) / 120
      ctx.fillStyle = C.navy; ctx.fillRect(xm - 1, yf + 24, 2, 42)
      texto(ctx, u == null ? '—' : fN(u, 0) + ' %', ANCHO - M - 24, yf + 56, 30, c.fuerte, 800, 'right')
      yf += FILA
    })
    y += hGrupo + 18
  }
  if (!grupos.length) { texto(ctx, 'Sin técnicos con asistencia en el período.', ANCHO / 2, y + 40, 20, C.gris, 600, 'center'); y += 80 }
  if (lineasSin.length) {
    caja(ctx, M, y, ANCHO - M * 2, altoSin - 18, 18, C.blanco, C.grisClaro)
    texto(ctx, `SIN ASISTENCIA EN EL PERÍODO (${sinAsist.length})`, M + 24, y + 36, 15, C.gris, 800)
    lineasSin.forEach((l, i) => texto(ctx, l, M + 24, y + 66 + i * 26, 17, C.texto, 500))
    y += altoSin
  }

  // Pie: cómo leerlo
  y += 10
  texto(ctx, `Utilización = horas producidas (tiempo estándar de los trabajos) ÷ horas presentes.  Meta: ${d.verde} % (raya negra).`, M, y + 20, 15, C.gris, 500)
  texto(ctx, `Verde desde ${d.verde} %  ·  amarillo de ${d.amarillo} a ${d.verde} %  ·  rojo menos de ${d.amarillo} %`, M, y + 46, 15, C.gris, 500)
  texto(ctx, `Generado ${new Date().toLocaleString('es-EC', { day: '2-digit', month: '2-digit', year: 'numeric', hour: '2-digit', minute: '2-digit' })} · Sistema del taller`, ANCHO - M, y + 82, 13, '#94a3b8', 500, 'right')
  return cv
}

/** Ventana con la vista previa y los botones para descargar, copiar o compartir por WhatsApp. */
export default function ReporteProduccion({ datos, desde, hasta, onCerrar }: { datos: DatosReporteProduccion; desde: string; hasta: string; onCerrar: () => void }) {
  const toast = useToast()
  const [img, setImg] = useState<{ url: string; blob: Blob } | null>(null)
  const nombre = `produccion_tecnicos_${datos.periodo.normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/^Periodo\s*/i, '').replace(/[^0-9a-zA-Z]+/g, '_').replace(/^_|_$/g, '')}.png`
  useEffect(() => {
    let vivo = true
    // 109: trabajos y carros atendidos (si falta el SQL 109, la imagen sale igual, sin esos números)
    leer<Conteos>('produccion_trabajos_carros', { p_desde: desde, p_hasta: hasta }).catch(() => null)
      .then(conteos => dibujarReporteProduccion({ ...datos, conteos }))
      .then(cv => cv.toBlob(b => { if (b && vivo) setImg({ url: URL.createObjectURL(b), blob: b }) }, 'image/png'))
    return () => { vivo = false }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [])
  useEffect(() => () => { if (img) URL.revokeObjectURL(img.url) }, [img])
  const descargar = () => { if (!img) return; const a = document.createElement('a'); a.href = img.url; a.download = nombre; a.click() }
  const copiar = async () => {
    try { await navigator.clipboard.write([new ClipboardItem({ 'image/png': img!.blob })]); toast('Imagen copiada', 'Péguela en WhatsApp (Ctrl+V).') }
    catch { toast('No se pudo copiar', 'Su navegador no deja copiar imágenes: use Descargar.', 'alerta') }
  }
  const archivo = img ? new File([img.blob], nombre, { type: 'image/png' }) : null
  const puedeCompartir = !!archivo && typeof navigator.canShare === 'function' && navigator.canShare({ files: [archivo] })
  const compartir = async () => { try { await navigator.share({ files: [archivo!], title: 'Producción de técnicos', text: `Producción de técnicos · ${datos.periodo}` }) } catch { /* cancelado */ } }
  return (
    <Modal titulo="Producción de técnicos (imagen para WhatsApp)" icono="fa-image" ancho="max-w-3xl" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cerrar</button>
        <button type="button" className="btn-gris" disabled={!img} onClick={() => void copiar()}><i className="fa-solid fa-copy" />Copiar imagen</button>
        {puedeCompartir && <button type="button" className="btn-gris" onClick={() => void compartir()}><i className="fa-brands fa-whatsapp" />Compartir</button>}
        <button type="button" className="btn-rojo" data-descargar-produccion disabled={!img} onClick={descargar}><i className="fa-solid fa-download" />Descargar imagen</button></>}>
      {!img ? <Cargando /> : <div className="space-y-2">
        <p className="text-xs text-slate-500">Así se verá la imagen. En el celular toque <b>Compartir</b> y elija WhatsApp; en la PC use <b>Copiar imagen</b> y péguela en WhatsApp Web, o <b>Descargar</b>.</p>
        <img src={img.url} alt="Reporte de producción de técnicos" data-reporte-produccion className="w-full rounded-xl border border-slate-200 shadow-sm" />
      </div>}
    </Modal>
  )
}
