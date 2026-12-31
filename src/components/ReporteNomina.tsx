/* eslint-disable @typescript-eslint/no-explicit-any */
// 136: reporte de la nómina para RRHH como IMAGEN (PNG): resumen + parte operativa + parte administrativa.
// Se descarga o se copia para pegarla en el correo; junto con el Excel del detalle (horas extras, producción, asistencia).
import { useEffect, useState } from 'react'
import { fecha, hm, nombreTaller } from '../lib/formato'
import { fM, fN } from '../lib/inventario'
import { Cargando, Modal, useToast } from './ui'
import { C, F, caja, cargarLogo, cortar, texto } from './ReporteParados'

type R = any
const ANCHO = 1500

export interface DatosReporteNomina { nom: R; res: R; operativa: R[]; administrativa: R[] }

const piso = (l: R) => l.piso_manual || l.piso_calculado

type Col = [string, number, CanvasTextAlign, (l: R) => string, ((l: R) => string)?]

/** Dibuja una tabla con cabecera azul; devuelve la nueva altura. */
function tabla(ctx: CanvasRenderingContext2D, titulo: string, sub: string, cols: Col[], filas: R[], y: number, M: number, FILA: number, total: string[]) {
  texto(ctx, titulo, M, y + 26, 22, C.navy, 800); texto(ctx, sub, M, y + 48, 14, C.gris, 500); y += 62
  const CAB = 40, alto = CAB + Math.max(filas.length, 1) * FILA + FILA
  caja(ctx, M, y, ANCHO - 2 * M, alto, 14, C.blanco, C.grisClaro)
  ctx.save(); ctx.beginPath(); ctx.rect(M, y, ANCHO - 2 * M, CAB); ctx.clip(); caja(ctx, M, y, ANCHO - 2 * M, CAB + 20, 14, C.navy); ctx.restore()
  const fijo = cols.reduce((a, c) => a + c[1], 0); const flex = cols.findIndex(c => c[1] === 0)
  if (flex >= 0) cols[flex][1] = ANCHO - 2 * M - 20 - fijo
  let x = M + 10; const xs = cols.map(c => { const r = x; x += c[1]; return r })
  cols.forEach(([n, w, a], i) => texto(ctx, n, a === 'right' ? xs[i] + w - 8 : a === 'center' ? xs[i] + w / 2 : xs[i] + 4, y + 26, 12, C.blanco, 700, a))
  y += CAB
  filas.forEach((l, k) => {
    const yy = y + k * FILA
    if (k % 2) { ctx.fillStyle = '#f8fafc'; ctx.fillRect(M + 1, yy, ANCHO - 2 * M - 2, FILA) }
    cols.forEach(([, w, a, f, sub2], i) => {
      const v = f(l); const xx = a === 'right' ? xs[i] + w - 8 : a === 'center' ? xs[i] + w / 2 : xs[i] + 4
      const conSub = !!sub2 && !!sub2(l)
      if (!conSub) { ctx.font = `${i === 0 ? 700 : 500} 14px ${F}`; texto(ctx, a === 'left' ? cortar(ctx, v, w - 10, 1)[0] || '' : v, xx, yy + 29, 14, i === 0 ? C.navy : C.texto, i === 0 ? 700 : 500, a) }
      else if (i === 0) { ctx.font = `700 14px ${F}`; texto(ctx, cortar(ctx, v, w - 10, 1)[0] || '', xx, yy + 22, 14, C.navy, 700, a) }
      else { ctx.font = `600 14px ${F}`; texto(ctx, cortar(ctx, v, w - 10, 1)[0] || '', xx, yy + 22, 14, C.texto, 600, a) }
      if (conSub) { ctx.font = `400 11px ${F}`; texto(ctx, cortar(ctx, sub2(l), w - 10, 1)[0] || '', xx, yy + 39, 11, C.gris, 400, a) }
    })
    ctx.fillStyle = C.grisClaro; ctx.fillRect(M + 10, yy + FILA - 1, ANCHO - 2 * M - 20, 1)
  })
  if (!filas.length) texto(ctx, 'Sin personas en esta parte.', ANCHO / 2, y + 30, 15, C.gris, 600, 'center')
  const yt = y + Math.max(filas.length, 1) * FILA
  ctx.fillStyle = C.fondo; ctx.fillRect(M + 1, yt, ANCHO - 2 * M - 2, FILA - 1)
  total.forEach((t, i) => { if (t) texto(ctx, t, cols[i][2] === 'right' ? xs[i] + cols[i][1] - 8 : xs[i] + 4, yt + 30, 14, C.navy, 800, cols[i][2]) })
  return yt + FILA + 24
}

export async function dibujarReporteNomina(d: DatosReporteNomina): Promise<HTMLCanvasElement> {
  try { await document.fonts.ready } catch { /* sin fuentes */ }
  const logo = await cargarLogo()
  const { nom, res, operativa: op, administrativa: ad } = d
  const adm = res.administrativa || {}
  const M = 40, FILA = 52
  const alto = 130 + 150 + 2 * (62 + 40 + FILA + 24) + (Math.max(op.length, 1) + Math.max(ad.length, 1)) * FILA + 80
  const escala = 2
  const cv = document.createElement('canvas'); cv.width = ANCHO * escala; cv.height = alto * escala
  const ctx = cv.getContext('2d')!; ctx.scale(escala, escala)
  ctx.fillStyle = C.fondo; ctx.fillRect(0, 0, ANCHO, alto)

  // Encabezado
  ctx.fillStyle = C.navy; ctx.fillRect(0, 0, ANCHO, 110); ctx.fillStyle = C.rojo; ctx.fillRect(0, 110, ANCHO, 5)
  let xT = M
  if (logo) { const h = 54, w = logo.width * h / logo.height; ctx.drawImage(logo, M, 28, w, h); xT = M + w + 24 }
  texto(ctx, 'NÓMINA DEL PERÍODO', xT, 58, 30, C.blanco, 800)
  texto(ctx, 'Reporte para RRHH · parte operativa y parte administrativa', xT, 86, 16, '#cbd5e1', 500)
  texto(ctx, `${fecha(nom.desde)} al ${fecha(nom.hasta)}`, ANCHO - M, 58, 26, C.blanco, 800, 'right')
  texto(ctx, nom.estado === 'cerrada' ? 'CERRADA' : 'BORRADOR (puede cambiar)', ANCHO - M, 86, 16, nom.estado === 'cerrada' ? '#86efac' : '#fcd34d', 700, 'right')

  // Indicadores
  let y = 140
  const kpis: [string, string, string, string][] = [
    ['Total nómina', fM(res.total_general), `${res.personas_general} persona(s)`, C.navy],
    ['Operativa (técnicos)', fM(res.total), `${res.personas} técnico(s) · variable ${fM(res.variable)}`, C.azul],
    ['Administrativa', fM(adm.total || 0), `${adm.personas || 0} persona(s)`, C.verde],
    ['Horas extras', fM(res.horas_extras_general), `${hm(res.horas_extras_h)} h validadas`, C.ambar],
    ['Costo hora hombre', res.costo_hora_hombre == null ? '—' : fM(res.costo_hora_hombre), 'operativa ÷ horas presentes', C.azul]]
  const wk = (ANCHO - 2 * M - 4 * 16) / 5
  kpis.forEach(([k, v, s, col], i) => {
    const x = M + i * (wk + 16); caja(ctx, x, y, wk, 124, 16, C.blanco, C.grisClaro); ctx.fillStyle = col; ctx.fillRect(x, y + 16, 6, 92)
    texto(ctx, k.toUpperCase(), x + 24, y + 34, 13, C.gris, 700)
    ctx.font = `800 36px ${F}`; let tam = 36; while (ctx.measureText(v).width > wk - 44 && tam > 18) { tam -= 2; ctx.font = `800 ${tam}px ${F}` }
    texto(ctx, v, x + 24, y + 80, tam, col, 800); ctx.font = `500 13px ${F}`; texto(ctx, cortar(ctx, s, wk - 40, 1)[0] || '', x + 24, y + 106, 13, C.gris, 500)
  })
  y += 150

  const dias = (l: R) => `${l.dias_presente} días${Number(l.atrasos) ? ` · ${l.atrasos} atraso(s)` : ''}`
  const novedades = (l: R) => [Number(l.faltas) ? `${l.faltas} falta(s)` : '', Number(l.dias_vacaciones) ? `${l.dias_vacaciones} vacac.` : '', Number(l.dias_licencia) ? `${l.dias_licencia} licencia` : ''].filter(Boolean).join(' · ') || 'sin novedades'
  const hx = (l: R) => Number(l.horas_extras_50) + Number(l.horas_extras_100)
  const otros = (l: R) => Number(l.incentivo_noche) + Number(l.ajuste)

  y = tabla(ctx, 'PARTE OPERATIVA · TÉCNICOS', 'Base + variable por el piso alcanzado (indicador de tiempo estándar) + horas extras + incentivo y ajuste.', [
    ['COLABORADOR', 0, 'left', l => `${l.codigo} · ${l.nombres}`, l => `${l.cargo || ''} ${nombreTaller(l.especialidad || '')}`.trim()],
    ['ASISTENCIA', 180, 'left', dias, novedades],
    ['H. PRESENTES', 110, 'right', l => hm(l.horas_presentes)],
    ['INDICADOR', 100, 'right', l => l.indicador == null ? '—' : `${fN(l.indicador, 1)} %`],
    ['PISO', 100, 'center', piso],
    ['BASE', 100, 'right', l => fM(l.sueldo_base)],
    ['VARIABLE', 100, 'right', l => fM(l.variable)],
    ['H. EXTRAS', 110, 'right', l => fM(l.valor_horas_extras), l => hx(l) ? `${hm(hx(l))} h` : ''],
    ['INC. / AJUSTE', 110, 'right', l => fM(otros(l))],
    ['TOTAL', 120, 'right', l => fM(l.total)]], op, y, M, FILA,
    ['TOTAL OPERATIVA', '', hm(res.horas_presentes), '', '', fM(res.base), fM(res.variable), fM(res.horas_extras), fM(Number(res.incentivos) + Number(res.ajustes)), fM(res.total)])

  y = tabla(ctx, 'PARTE ADMINISTRATIVA', 'Controlistas, bodega y oficina: sueldo base + horas extras + incentivo y ajuste (sin pisos).', [
    ['COLABORADOR', 0, 'left', l => `${l.codigo} · ${l.nombres}`, l => l.cargo || ''],
    ['ASISTENCIA', 200, 'left', dias, novedades],
    ['H. PRESENTES', 120, 'right', l => hm(l.horas_presentes)],
    ['BASE', 120, 'right', l => fM(l.sueldo_base)],
    ['H. EXTRAS', 130, 'right', l => fM(l.valor_horas_extras), l => hx(l) ? `${hm(hx(l))} h` : ''],
    ['INC. / AJUSTE', 130, 'right', l => fM(otros(l))],
    ['TOTAL', 130, 'right', l => fM(l.total)]], ad, y, M, FILA,
    ['TOTAL ADMINISTRATIVA', '', hm(adm.horas_presentes || 0), fM(adm.base || 0), fM(adm.horas_extras || 0), fM(Number(adm.incentivos || 0) + Number(adm.ajustes || 0)), fM(adm.total || 0)])

  texto(ctx, 'El detalle (horas extras una por una, producción por OT, imprevistos y asistencia día por día) va en el Excel adjunto.', M, y + 6, 12, C.gris)
  texto(ctx, `Generado ${new Date().toLocaleString('es-EC')} · Sistema de Gestión del Taller · Distrilógico`, ANCHO - M, y + 6, 12, C.gris, 700, 'right')
  return cv
}

/** Ventana: vista previa de la imagen, copiar/descargar, descargar el Excel y escribir el correo a RRHH. */
export default function ReporteNomina({ datos, correo, onExcel, onCerrar }: { datos: DatosReporteNomina; correo: string; onExcel: () => Promise<void>; onCerrar: () => void }) {
  const toast = useToast()
  const [img, setImg] = useState<{ url: string; blob: Blob } | null>(null)
  const [para, setPara] = useState(correo)
  const { nom, res } = datos
  const nombre = `nomina_${nom.desde}_${nom.hasta}.png`
  useEffect(() => {
    let vivo = true
    dibujarReporteNomina(datos).then(cv => cv.toBlob(b => { if (b && vivo) setImg({ url: URL.createObjectURL(b), blob: b }) }, 'image/png'))
    return () => { vivo = false }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [])
  useEffect(() => () => { if (img) URL.revokeObjectURL(img.url) }, [img])
  const descargar = () => { if (!img) return; const a = document.createElement('a'); a.href = img.url; a.download = nombre; a.click() }
  const copiar = async () => {
    try { await navigator.clipboard.write([new ClipboardItem({ 'image/png': img!.blob })]); toast('Imagen copiada', 'Péguela en el cuerpo del correo (Ctrl+V).') }
    catch { toast('No se pudo copiar', 'Su navegador no deja copiar imágenes: use Descargar imagen y adjúntela.', 'alerta') }
  }
  const periodo = `${fecha(nom.desde)} al ${fecha(nom.hasta)}`
  const correoTxt = () => {
    const asunto = `Nómina del taller ${periodo}${nom.estado === 'cerrada' ? '' : ' (borrador)'}`
    const cuerpo = [`Buen día,`, '', `Envío la nómina del taller del ${periodo}.`, '',
      `Total: ${fM(res.total_general)} (${res.personas_general} personas)`,
      `· Operativa (técnicos): ${fM(res.total)} — ${res.personas} técnicos`,
      `· Administrativa: ${fM(res.administrativa?.total || 0)} — ${res.administrativa?.personas || 0} personas`,
      `· Horas extras: ${fM(res.horas_extras_general)} (${hm(res.horas_extras_h)} h validadas)`, '',
      'Adjunto la imagen del resumen y el Excel con el detalle de horas extras, producción, imprevistos y asistencia.', '', 'Saludos.']
    return `mailto:${encodeURIComponent(para.trim()).replace(/%2C/g, ',').replace(/%40/g, '@')}?subject=${encodeURIComponent(asunto)}&body=${encodeURIComponent(cuerpo.join('\n'))}`
  }
  return (
    <Modal titulo="Reporte de la nómina para RRHH" icono="fa-envelope" ancho="max-w-6xl" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cerrar</button>
        <button type="button" className="btn-gris" disabled={!img} onClick={() => void copiar()}><i className="fa-solid fa-copy" />Copiar imagen</button>
        <button type="button" className="btn-gris" disabled={!img} data-descargar-imagen-nomina onClick={descargar}><i className="fa-solid fa-image" />Descargar imagen</button>
        <button type="button" className="btn-gris" data-excel-rrhh onClick={() => void onExcel()}><i className="fa-solid fa-file-excel" />Descargar Excel</button>
        <a className="btn-rojo" data-correo-rrhh href={correoTxt()}><i className="fa-solid fa-envelope" />Escribir el correo</a></>}>
      {!img ? <Cargando /> : <div className="space-y-3">
        <div className="text-xs text-slate-600 bg-slate-50 border border-slate-200 rounded-xl p-3 space-y-1">
          <b className="text-industrial-navy">Cómo enviarlo:</b>
          <ol className="list-decimal pl-5 space-y-0.5">
            <li><b>Descargar Excel</b> (detalle de horas extras, producción, imprevistos y asistencia día por día).</li>
            <li><b>Copiar imagen</b> (o Descargar imagen).</li>
            <li><b>Escribir el correo</b>: se abre su correo con el asunto y el texto listos. Pegue la imagen (Ctrl+V) y adjunte el Excel.</li>
          </ol>
          <label className="flex items-center gap-2 pt-1"><span className="font-bold">Para:</span>
            <input className="campo-texto !py-1 flex-1" aria-label="Correo de RRHH" placeholder="correo de RRHH (Maestros → Parámetros: correo_rrhh)" value={para} onChange={e => setPara(e.target.value)} /></label>
        </div>
        <img src={img.url} alt="Reporte de la nómina" data-reporte-nomina className="w-full rounded-xl border border-slate-200 shadow-sm" />
      </div>}
    </Modal>
  )
}
