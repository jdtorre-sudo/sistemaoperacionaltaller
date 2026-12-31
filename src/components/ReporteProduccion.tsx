/* eslint-disable @typescript-eslint/no-explicit-any */
// Reporte de producción de técnicos como IMAGEN (PNG) para mandar por WhatsApp (108-110).
// Dos imágenes: una de Mecánica y otra de Soldadura. Una fila por técnico, de mejor a peor, con
// sus trabajos y carros en ese taller, barra de utilización y, al final, quién no vino y por qué.
import { useEffect, useState } from 'react'
import { hm } from '../lib/formato'
import { fN } from '../lib/inventario'
import { Cargando, Modal, useToast } from './ui'
import { leer } from '../lib/tableros'
import { C, F, caja, cargarLogo, texto } from './ReporteParados'

type R = any
const ANCHO = 1400 // más ancho: entran los nombres completos y se lee bien en el celular

type Taller = 'mecanica' | 'soldadura'
const TALLERES: { k: Taller; n: string }[] = [{ k: 'mecanica', n: 'Mecánica' }, { k: 'soldadura', n: 'Soldadura' }]
interface DatosTaller { carros_total: number; trabajos_total: number; por_tecnico: Record<string, { trabajos: number; carros: number }> }
/** Lo que devuelve produccion_imagen (SQL 110). */
export interface Extra { talleres: Record<Taller, DatosTaller>; novedades: Record<string, Record<string, number>> }
export interface DatosReporteProduccion { filas: R[]; periodo: string; verde: number; amarillo: number }

const plural = (n: number, s: string, p: string) => `${n} ${n === 1 ? s : p}`
/** Motivos de días no trabajados, en el orden en que se muestran. */
const MOTIVOS: [string, string, string][] = [
  ['vacaciones', 'vacaciones', 'vacaciones'], ['licencia_medica', 'día enfermo', 'días enfermo'], ['dia_libre', 'día libre', 'días libres'],
  ['permiso', 'día de permiso', 'días de permiso'], ['falta', 'falta', 'faltas'], ['no_programado', 'día sin turno', 'días sin turno']]
export function textoNovedades(n: Record<string, number> | undefined): string {
  if (!n) return ''
  return MOTIVOS.filter(([k]) => Number(n[k]) > 0).map(([k, s, p]) => k === 'vacaciones' ? `Vacaciones (${plural(Number(n[k]), 'día', 'días')})` : plural(Number(n[k]), s, p)).join(' · ')
}

const colorDe = (u: number | null, d: DatosReporteProduccion) =>
  u == null ? { fuerte: C.gris, suave: C.grisClaro }
    : u >= d.verde ? { fuerte: C.verde, suave: C.verdeSuave }
      : u >= d.amarillo ? { fuerte: C.ambar, suave: C.ambarSuave }
        : { fuerte: C.rojo, suave: C.rojoSuave }

/** En qué imagen sale el técnico (una sola). */
export function tallerDelTecnico(f: R, extra: Extra | null): Taller {
  if (f.especialidad === 'mecanica' || f.especialidad === 'soldadura') return f.especialidad
  const n = (t: Taller) => extra?.talleres?.[t]?.por_tecnico?.[f.tecnico_id]?.trabajos || 0
  return n('soldadura') > n('mecanica') ? 'soldadura' : 'mecanica'
}

/** Dibuja la imagen de un taller y devuelve el canvas. */
export async function dibujarReporteProduccion(d: DatosReporteProduccion, taller: Taller, extra: Extra | null): Promise<HTMLCanvasElement> {
  try { await document.fonts.ready } catch { /* usa las fuentes del sistema */ }
  const logo = await cargarLogo()
  const nomTaller = TALLERES.find(t => t.k === taller)!.n
  const dt = extra?.talleres?.[taller]
  const cnt = (id: string) => dt?.por_tecnico?.[id] || { trabajos: 0, carros: 0 }
  const util = (f: R) => f.utilizacion == null ? null : Number(f.utilizacion)
  // 128c: cada técnico sale en UNA sola imagen. Mecánico → Mecánica; soldador → Soldadura (aunque haya ayudado
  // en un trabajo del otro taller). «Ambas» o sin especialidad → el taller donde hizo más trabajos (empate: Mecánica).
  const delTaller = d.filas.filter(f => tallerDelTecnico(f, extra) === taller)
  const lista = delTaller.filter(f => util(f) != null).sort((a, b) => (util(b) ?? -1) - (util(a) ?? -1))
  const sinAsist = delTaller.filter(f => util(f) == null)
  const est = lista.reduce((a, f) => a + Number(f.horas_estandar || 0), 0)
  const pres = lista.reduce((a, f) => a + Number(f.horas_presentes || 0), 0)
  const prom = pres > 0 ? est / pres * 100 : null

  const M = 40, FILA = 100, CAB = 60, FILA_SIN = 44
  const alto = 124 + 196 + (lista.length ? CAB + lista.length * FILA + 24 : 100) + (sinAsist.length ? 70 + sinAsist.length * FILA_SIN + 24 : 0) + 130
  const escala = 2
  const cv = document.createElement('canvas'); cv.width = ANCHO * escala; cv.height = alto * escala
  const ctx = cv.getContext('2d')!; ctx.scale(escala, escala)
  ctx.fillStyle = C.fondo; ctx.fillRect(0, 0, ANCHO, alto)

  // Encabezado
  ctx.fillStyle = C.navy; ctx.fillRect(0, 0, ANCHO, 116); ctx.fillStyle = C.rojo; ctx.fillRect(0, 116, ANCHO, 5)
  let xT = M
  if (logo) { const h = 52, w = logo.width * h / logo.height; ctx.drawImage(logo, M, 32, w, h); xT = M + w + 26 }
  texto(ctx, `PRODUCCIÓN · ${nomTaller.toUpperCase()}`, xT, 62, 34, C.blanco, 800)
  texto(ctx, d.periodo, xT, 96, 20, '#cbd5e1', 600)

  // Resumen: promedio + carros atendidos + trabajos terminados
  let y = 148
  const pc = colorDe(prom, d), wP = 470, wq = (ANCHO - M * 2 - wP - 2 * 18) / 2
  caja(ctx, M, y, wP, 168, 18, C.blanco, C.grisClaro)
  texto(ctx, 'PROMEDIO DE UTILIZACIÓN', M + 26, y + 40, 16, C.gris, 800)
  texto(ctx, prom == null ? '—' : fN(prom, 0) + ' %', M + 26, y + 112, 64, pc.fuerte, 800)
  texto(ctx, `${hm(est)} h producidas de ${hm(pres)} h presentes`, M + 26, y + 148, 17, C.gris, 500)
  const cuadros: [string, string, string][] = [
    ['CARROS ATENDIDOS', dt ? String(dt.carros_total) : '—', 'distintos en el período'],
    ['TRABAJOS TERMINADOS', dt ? String(dt.trabajos_total) : '—', `de ${nomTaller.toLowerCase()}`]]
  cuadros.forEach(([t, n, sub], i) => {
    const x = M + wP + 18 + i * (wq + 18)
    caja(ctx, x, y, wq, 168, 18, C.blanco, C.grisClaro)
    texto(ctx, t, x + wq / 2, y + 40, 16, C.gris, 800, 'center')
    texto(ctx, n, x + wq / 2, y + 112, 64, C.navy, 800, 'center')
    texto(ctx, sub, x + wq / 2, y + 148, 17, C.gris, 500, 'center')
  })
  y += 168 + 28

  // Técnicos con asistencia, de mejor a peor
  if (lista.length) {
    const hT = CAB + lista.length * FILA
    caja(ctx, M, y, ANCHO - M * 2, hT, 18, C.blanco, C.grisClaro)
    texto(ctx, 'TÉCNICOS', M + 26, y + 38, 17, C.navy, 800)
    texto(ctx, 'Utilización', ANCHO - M - 26, y + 38, 15, C.gris, 700, 'right')
    const xb = ANCHO - M - 26 - 140 - 330, wb = 330 // barra
    let yf = y + CAB
    lista.forEach((f, i) => {
      const u = util(f), c = colorDe(u, d), k = cnt(f.tecnico_id)
      ctx.fillStyle = C.grisClaro; ctx.fillRect(M + 20, yf, ANCHO - M * 2 - 40, 1)
      caja(ctx, M + 24, yf + 26, 48, 48, 24, c.suave)
      texto(ctx, String(i + 1), M + 48, yf + 58, 21, c.fuerte, 800, 'center')
      // nombre completo (si es muy largo, se achica la letra; nunca se corta)
      const xN = M + 92, espacio = xb - 24 - xN
      const etiqueta = `${plural(k.trabajos, 'trabajo', 'trabajos')} · ${plural(k.carros, 'carro', 'carros')}`
      ctx.font = `700 17px ${F}`; const wEt = ctx.measureText(etiqueta).width + 26
      let tam = 24; ctx.font = `700 ${tam}px ${F}`
      while (tam > 16 && ctx.measureText(String(f.nombres)).width > espacio) { tam--; ctx.font = `700 ${tam}px ${F}` }
      const wNom = ctx.measureText(String(f.nombres)).width
      texto(ctx, String(f.nombres), xN, yf + 44, tam, C.texto, 700)
      // trabajos y carros: al lado del nombre si cabe; si no, en la segunda línea
      const alLado = wNom + 14 + wEt <= espacio
      const xEt = alLado ? xN + wNom + 14 : xN, yEt = alLado ? yf + 21 : yf + 55
      caja(ctx, xEt, yEt, wEt, 32, 16, '#e0ecf3')
      texto(ctx, etiqueta, xEt + 13, yEt + 22, 17, C.azul, 700)
      const extras = [`${hm(Number(f.horas_estandar || 0))} de ${hm(Number(f.horas_presentes || 0))} h`]
      if (f.especialidad === 'ambas') extras.push('mecánica y soldadura')
      const nov = textoNovedades(extra?.novedades?.[f.tecnico_id])
      if (nov) extras.push(nov); else if (Number(f.atrasos)) extras.push(plural(Number(f.atrasos), 'atraso', 'atrasos'))
      const xEx = alLado ? xN : xN + wEt + 14
      texto(ctx, extras.join('  ·  '), xEx, yf + 78, 17, /falta/.test(nov) ? C.rojo : C.gris, 500)
      // barra con la raya de la meta
      caja(ctx, xb, yf + 36, wb, 28, 14, C.fondo)
      if (u != null) caja(ctx, xb, yf + 36, Math.max(28, wb * Math.min(u, 120) / 120), 28, 14, c.fuerte)
      const xm = xb + wb * Math.min(d.verde, 120) / 120
      ctx.fillStyle = C.navy; ctx.fillRect(xm - 1, yf + 28, 2, 44)
      texto(ctx, u == null ? '—' : fN(u, 0) + ' %', ANCHO - M - 26, yf + 62, 32, c.fuerte, 800, 'right')
      yf += FILA
    })
    y += hT + 24
  } else { texto(ctx, 'Ningún técnico con asistencia en el período.', ANCHO / 2, y + 50, 22, C.gris, 600, 'center'); y += 100 }

  // Quién no vino y por qué
  if (sinAsist.length) {
    const hS = 70 + sinAsist.length * FILA_SIN
    caja(ctx, M, y, ANCHO - M * 2, hS, 18, C.blanco, C.grisClaro)
    texto(ctx, `NO TRABAJARON EN EL PERÍODO (${sinAsist.length})`, M + 26, y + 40, 17, C.navy, 800)
    sinAsist.forEach((f, i) => {
      const yy = y + 70 + i * FILA_SIN + 26
      texto(ctx, String(f.nombres), M + 26, yy, 20, C.texto, 700)
      const motivo = textoNovedades(extra?.novedades?.[f.tecnico_id]) || 'Sin registro de asistencia'
      texto(ctx, motivo, ANCHO - M - 26, yy, 19, /falta/.test(motivo) ? C.rojo : C.azul, 700, 'right')
    })
    y += hS + 24
  }

  // Pie
  texto(ctx, `Utilización = horas producidas (tiempo estándar de los trabajos terminados) ÷ horas presentes.  Meta: ${d.verde} % (raya negra).`, M, y + 22, 16, C.gris, 500)
  texto(ctx, `Color de la barra: verde desde ${d.verde} %  ·  amarillo de ${d.amarillo} a ${d.verde} %  ·  rojo menos de ${d.amarillo} %.  Un trabajo hecho entre dos técnicos cuenta para cada uno.`, M, y + 50, 16, C.gris, 500)
  texto(ctx, `Generado ${new Date().toLocaleString('es-EC', { day: '2-digit', month: '2-digit', year: 'numeric', hour: '2-digit', minute: '2-digit' })} · Sistema del taller`, ANCHO - M, y + 90, 14, '#94a3b8', 500, 'right')
  return cv
}

interface Img { taller: Taller; n: string; url: string; blob: Blob; nombre: string }

/** Ventana con las 2 imágenes (Mecánica y Soldadura) y los botones para descargar, copiar o compartir. */
export default function ReporteProduccion({ datos, desde, hasta, onCerrar }: { datos: DatosReporteProduccion; desde: string; hasta: string; onCerrar: () => void }) {
  const toast = useToast()
  const [imgs, setImgs] = useState<Img[] | null>(null)
  // 128: elegir qué técnicos salen en las imágenes (se recuerda en este equipo)
  const CLAVE = 'produccion_whatsapp_ocultos'
  const [ocultos, setOcultos] = useState<Set<string>>(() => { try { return new Set(JSON.parse(localStorage.getItem(CLAVE) || '[]')) } catch { return new Set() } })
  const [extra, setExtra] = useState<Extra | null | undefined>(undefined)
  const [elegir, setElegir] = useState(false)
  const cambiarOcultos = (s: Set<string>) => { setOcultos(s); try { localStorage.setItem(CLAVE, JSON.stringify([...s])) } catch { /* sin espacio */ } }
  const todos = [...datos.filas].sort((a, b) => String(a.nombres).localeCompare(String(b.nombres)))
  const sufijo = datos.periodo.normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/^Periodo\s*/i, '').replace(/[^0-9a-zA-Z]+/g, '_').replace(/^_|_$/g, '')
  useEffect(() => {
    // 110: trabajos, carros y novedades por taller (si falta el SQL, las imágenes salen sin esos datos)
    void leer<Extra>('produccion_imagen', { p_desde: desde, p_hasta: hasta }).catch(() => null).then(setExtra)
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [])
  useEffect(() => {
    if (extra === undefined) return
    let vivo = true
    setImgs(null)
    void (async () => {
      const out: Img[] = []
      const elegidos = { ...datos, filas: datos.filas.filter(f => !ocultos.has(f.tecnico_id)) }
      for (const t of TALLERES) {
        const cv = await dibujarReporteProduccion(elegidos, t.k, extra)
        const blob = await new Promise<Blob | null>(r => cv.toBlob(r, 'image/png'))
        if (blob) out.push({ taller: t.k, n: t.n, blob, url: URL.createObjectURL(blob), nombre: `produccion_${t.k}_${sufijo}.png` })
      }
      if (vivo) setImgs(out)
    })()
    return () => { vivo = false }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [extra, ocultos])
  useEffect(() => () => { imgs?.forEach(i => URL.revokeObjectURL(i.url)) }, [imgs])
  const descargar = (i: Img) => { const a = document.createElement('a'); a.href = i.url; a.download = i.nombre; a.click() }
  const copiar = async (i: Img) => {
    try { await navigator.clipboard.write([new ClipboardItem({ 'image/png': i.blob })]); toast(`Imagen de ${i.n} copiada`, 'Péguela en WhatsApp (Ctrl+V).') }
    catch { toast('No se pudo copiar', 'Su navegador no deja copiar imágenes: use Descargar.', 'alerta') }
  }
  const archivos = (imgs || []).map(i => new File([i.blob], i.nombre, { type: 'image/png' }))
  const puede = (f: File[]) => f.length > 0 && typeof navigator.canShare === 'function' && navigator.canShare({ files: f })
  const compartir = async (f: File[]) => { try { await navigator.share({ files: f, title: 'Producción de técnicos', text: `Producción de técnicos · ${datos.periodo}` }) } catch { /* cancelado */ } }
  return (
    <Modal titulo="Producción de técnicos (imágenes para WhatsApp)" icono="fa-image" ancho="max-w-4xl" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cerrar</button>
        {puede(archivos) && <button type="button" className="btn-rojo" onClick={() => void compartir(archivos)}><i className="fa-brands fa-whatsapp" />Compartir las dos</button>}
        <button type="button" className="btn-rojo" data-descargar-produccion disabled={!imgs} onClick={() => imgs?.forEach(descargar)}><i className="fa-solid fa-download" />Descargar las dos</button></>}>
      <div className="mb-4 rounded-xl border border-slate-200 p-3 text-xs space-y-2" data-elegir-tecnicos>
        <div className="flex flex-wrap items-center gap-2">
          <b className="text-industrial-navy"><i className="fa-solid fa-users mr-1" />Técnicos en el reporte: {todos.length - todos.filter(f => ocultos.has(f.tecnico_id)).length} de {todos.length}</b>
          <span className="flex-1" />
          <button type="button" className="btn-gris !py-1 text-xs" data-boton-elegir onClick={() => setElegir(!elegir)}>{elegir ? 'Listo' : 'Elegir técnicos'}</button>
        </div>
        {elegir && <>
          <div className="flex gap-2"><button type="button" className="text-industrial-blue font-bold hover:underline" onClick={() => cambiarOcultos(new Set())}>Marcar todos</button>
            <button type="button" className="text-industrial-blue font-bold hover:underline" onClick={() => cambiarOcultos(new Set(todos.map(f => f.tecnico_id)))}>Quitar todos</button></div>
          <div className="grid sm:grid-cols-2 md:grid-cols-3 gap-x-4 gap-y-1">
            {todos.map(f => <label key={f.tecnico_id} className="flex items-center gap-2 cursor-pointer" data-tecnico-reporte={f.nombres}>
              <input type="checkbox" checked={!ocultos.has(f.tecnico_id)} onChange={e => { const s = new Set(ocultos); if (e.target.checked) s.delete(f.tecnico_id); else s.add(f.tecnico_id); cambiarOcultos(s) }} />
              <span className={ocultos.has(f.tecnico_id) ? 'text-slate-400 line-through' : ''}>{f.nombres}</span>
              {extra !== undefined && <span className={'text-[10px] font-bold ' + (tallerDelTecnico(f, extra) === 'soldadura' ? 'text-orange-600' : 'text-sky-700')}>{tallerDelTecnico(f, extra) === 'soldadura' ? 'Soldadura' : 'Mecánica'}</span>}</label>)}
          </div>
          <p className="text-[11px] text-slate-500">Lo que quite aquí no sale en las imágenes. Se recuerda en este equipo para la próxima vez. Cada técnico sale en una sola imagen, según su especialidad (Maestros → Técnicos); si es «ambas», donde hizo más trabajos.</p>
        </>}
      </div>
      {!imgs ? <Cargando /> : <div className="space-y-5">
        <p className="text-xs text-slate-500">Son dos imágenes: <b>Mecánica</b> y <b>Soldadura</b>. En el celular toque <b>Compartir</b> y elija WhatsApp; en la PC use <b>Copiar</b> y péguela en WhatsApp Web, o <b>Descargar</b>.</p>
        {imgs.map((i, n) => (
          <div key={i.taller} className="space-y-2">
            <div className="flex flex-wrap items-center gap-2">
              <h4 className="font-extrabold text-industrial-navy text-sm">{n + 1}. {i.n}</h4><span className="flex-1" />
              <button type="button" className="btn-gris !py-1 text-xs" onClick={() => void copiar(i)}><i className="fa-solid fa-copy" />Copiar</button>
              {puede([archivos[n]]) && <button type="button" className="btn-gris !py-1 text-xs" onClick={() => void compartir([archivos[n]])}><i className="fa-brands fa-whatsapp" />Compartir</button>}
              <button type="button" className="btn-gris !py-1 text-xs" data-descargar-taller={i.taller} onClick={() => descargar(i)}><i className="fa-solid fa-download" />Descargar</button>
            </div>
            <img src={i.url} alt={`Producción de ${i.n}`} data-reporte-produccion={i.taller} className="w-full rounded-xl border border-slate-200 shadow-sm" />
          </div>
        ))}
      </div>}
    </Modal>
  )
}
