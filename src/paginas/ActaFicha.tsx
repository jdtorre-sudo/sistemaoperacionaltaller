/* eslint-disable @typescript-eslint/no-explicit-any */
// Ficha de un acta de unidad: datos, accesorios, llantas, daños, novedades, firmas y PDF.
import Fotos from '../components/Fotos'
import { useEffect, useState } from 'react'
import { Link, useParams } from 'react-router-dom'
import { useVolver } from '../lib/navegacion'
import { useSesion } from '../lib/sesion'
import { cargarCatalogos, type Catalogos } from '../lib/catalogos'
import { supabase, ok } from '../lib/supabase'
import { fechaHora, lectura, nombreDano, nombreMotivoActa, nombreResultado } from '../lib/formato'
import { fM } from '../lib/inventario'
import { leerActa, NOMBRE_DESCUENTO, NOMBRE_NOVEDAD } from '../lib/actas'
import { ejesDe, nombreEstadoLlanta, nombrePosicion, todasLasPosiciones } from '../lib/llantas'
import { svgCompleto, COLOR_MARCA, VISTAS } from '../lib/diagramas'
import { printDoc } from '../lib/reportesKardex'
import { empresa, vehiculoDoc, type DocActa } from '../lib/documentos'
import { pdfActa } from '../lib/pdf'
import { compartir, descargar } from '../lib/compartir'
import { subirArchivo } from '../lib/cola'
import { telefonoWhatsApp } from '../lib/formato'
import { Aviso, BotonAnular, Campo, Cargando, Modal, Pildora, TituloSeccion, useMensaje, useToast } from '../components/ui'
import { COMBUSTIBLE } from '../lib/formato'
import { mensajeError } from '../lib/supabase'
import DiagramaLlantas from '../components/Llantas'

/** Días que dura el enlace al PDF que se manda al chofer. */
const DIAS_ENLACE = 30
type Datos = Awaited<ReturnType<typeof leerActa>>
const esc = (v: unknown) => v == null ? '' : String(v).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' } as Record<string, string>)[c])

export default function ActaFicha() {
  const { tipo: t, id } = useParams()
  const tipo = t === 'recepcion' ? 'recepcion' : 'entrega'
  const { tiene, perfil } = useSesion()
  const volver = useVolver('/actas')
  const toast = useToast()
  const [d, setD] = useState<Datos | null>(null)
  const [cat, setCat] = useState<Catalogos | null>(null)
  const [error, setError] = useState('')
  const [enviando, setEnviando] = useState(false)
  const [editar, setEditar] = useState(false)
  const [ediciones, setEdiciones] = useState<any[]>([])
  const cargar = () => Promise.all([leerActa(tipo, id!).then(setD),
    supabase.from('actas_ediciones').select('*, autor:usuarios!actas_ediciones_creado_por_fkey(nombre_completo)').eq('acta_id', id!).order('creado_en', { ascending: false }).then(r => setEdiciones(r.data || []))])
    .catch(e => setError((e as Error).message))
  useEffect(() => { void cargar(); cargarCatalogos().then(setCat).catch(() => undefined) }, [tipo, id])
  if (error) return <Aviso tipo="mal">{error}</Aviso>
  if (!d || !cat) return <Cargando />
  const { a, checklist, danos, llantas, novedades } = d
  const veh = cat.vehiculos.find(v => v.id === a.vehiculo_id), tv = cat.tipos.find(x => x.id === veh?.tipo_vehiculo_id)
  const conf = cat.ejes.find(e => e.id === veh?.configuracion_ejes_id)
  const ejes = ejesDe(conf?.numero_ejes || 2, conf?.numero_llantas || 6)
  const posiciones = [...todasLasPosiciones(ejes), ...Object.keys(llantas).filter(p => !todasLasPosiciones(ejes).includes(p))]
  const rec = tipo === 'recepcion'
  const item = (idItem: string) => cat.items.find(i => i.id === idItem)

  function pdf() {
    const fila = (k: string, v: unknown) => `<tr><th style="width:28%">${esc(k)}</th><td>${esc(v)}</td></tr>`
    const vistas = tv ? VISTAS.filter(v => danos.some(x => x.vista === v.k)).map(v => `<div style="display:inline-block;width:48%;margin:1%">${svgCompleto(tv.diagrama, v.k, danos.filter(x => x.vista === v.k).map(x => ({ n: x.numero_marca, x: Number(x.posicion_x), y: Number(x.posicion_y), color: rec ? COLOR_MARCA.nuevo : COLOR_MARCA.preexistente })))}<div class="mute">${esc(v.n)}</div></div>`).join('') : ''
    const html = `<table>${fila('Unidad', `${a.codigo}${a.placa ? ' · ' + a.placa : ''}`)}${fila('Chofer', `${a.conductor} · C.I. ${a.conductor_cedula || ''}`)}${fila('Fecha', fechaHora(a.fecha_hora))}
      ${fila('Motivo', nombreMotivoActa(a.motivo))}${fila(tv?.unidad_medida === 'horas' ? 'Horómetro' : 'Kilometraje', lectura(a.lectura, tv?.unidad_medida || 'km'))}${fila('Combustible', a.combustible)}${a.proximo_aceite_motor != null ? fila('Próximo cambio aceite de motor', lectura(a.proximo_aceite_motor, tv?.unidad_medida || 'km')) : ''}${a.proximo_aceite_caja != null ? fila('Próximo cambio aceite de caja y corona', lectura(a.proximo_aceite_caja, tv?.unidad_medida || 'km')) : ''}
      ${fila(rec ? 'Recibió' : 'Entregó', a.responsable)}${a.observaciones ? fila('Observaciones', a.observaciones) : ''}${rec && a.referencia ? fila('Comparada con', a.referencia) : ''}</table>
      <h2>Accesorios y documentos</h2><table><thead><tr><th>Ítem</th><th>Estado</th><th>Observación</th></tr></thead><tbody>${checklist.map(c => `<tr><td>${esc(item(c.item_checklist_id)?.nombre)}</td><td>${esc(nombreResultado(c.resultado))}</td><td>${esc(c.observacion)}</td></tr>`).join('')}</tbody></table>
      <h2>Llantas</h2><table><thead><tr><th>Posición</th><th>Estado</th><th>Labrado</th><th>Marca</th><th>Serie</th><th>Observación</th></tr></thead><tbody>${posiciones.filter(p => llantas[p]).map(p => { const l = llantas[p]; return `<tr><td>${esc(nombrePosicion(p))}</td><td>${esc(nombreEstadoLlanta(l.estado))}</td><td>${esc(l.labrado_mm ?? '')}</td><td>${esc(l.marca)}</td><td>${esc(l.serie)}</td><td>${esc(l.observacion)}</td></tr>` }).join('')}</tbody></table>
      <h2>${rec ? 'Daños nuevos' : 'Daños de la unidad'}</h2>${danos.length ? `${vistas}<table><thead><tr><th>#</th><th>Vista</th><th>Tipo</th><th>Descripción</th></tr></thead><tbody>${danos.map(x => `<tr><td>${x.numero_marca}</td><td>${esc(x.vista)}</td><td>${esc(nombreDano(x.tipo_dano))}</td><td>${esc(x.descripcion)}</td></tr>`).join('')}</tbody></table>` : '<p class="mute">Sin daños marcados.</p>'}
      ${rec ? `<h2>Novedades frente a la entrega ${esc(a.referencia || '')}</h2>${novedades.length ? `<table><thead><tr><th>Tipo</th><th>Detalle</th><th>Antes</th><th>Ahora</th><th class="n">Valor</th><th>Descuento</th></tr></thead><tbody>${novedades.map((n: any) => `<tr><td>${esc(NOMBRE_NOVEDAD[n.tipo])}</td><td>${esc(n.descripcion)}</td><td>${esc(n.antes)}</td><td>${esc(n.ahora)}</td><td class="n">${n.valor != null ? esc(fM(n.valor)) : ''}</td><td>${esc(NOMBRE_DESCUENTO[n.descuento]?.[0])}</td></tr>`).join('')}</tbody></table>` : '<p class="mute">Sin novedades.</p>'}` : ''}
      <h2>Firmas</h2><div style="display:flex;gap:30px">${[[a.firma_conductor_png, `Chofer: ${a.conductor}`], [a.firma_responsable_png, `${rec ? 'Recibe' : 'Entrega'} por la empresa: ${a.responsable || ''}`]].map(([img, n]) => `<div style="flex:1;text-align:center">${img ? `<img src="${img}" style="height:90px;max-width:100%">` : '<div style="height:90px"></div>'}<div style="border-top:1px solid #333">${esc(n)}</div></div>`).join('')}</div>
      ${a.anulado ? `<p class="neg"><b>ANULADA:</b> ${esc(a.anulado_motivo)}</p>` : ''}`
    printDoc(`${rec ? 'Acta de recepción' : 'Acta de entrega'} ${a.numero}`, html, perfil?.nombre_completo, 'Actas de entrega y recepción de unidades')
  }

  // Teléfono del chofer: el WhatsApp que manda el sistema de flota o, si no, su celular
  const chofer = cat.conductores.find(c => c.id === a.conductor_id) as (typeof cat.conductores[number] & { telefono_wa?: string | null }) | undefined
  const telChofer = telefonoWhatsApp(chofer?.telefono_wa || chofer?.telefono || a.conductor_telefono)
  const nombreActa = `${rec ? 'Acta de recepción' : 'Acta de entrega'} ${a.numero}`

  /** El PDF del acta (el mismo contenido de la ficha), listo para enviar. */
  async function pdfBlob() {
    const doc: DocActa = {
      tipo, numero: a.numero, fecha_hora: a.fecha_hora, empresa: await empresa(), vehiculo: await vehiculoDoc(a.vehiculo_id),
      conductor: { nombre: a.conductor || '', cedula: a.conductor_cedula || '', telefono: chofer?.telefono || a.conductor_telefono || '' },
      responsable: a.responsable || '', lectura: a.lectura, combustible: a.combustible || '', motivo: a.motivo, observaciones: [a.observaciones, a.anulado ? `ANULADA: ${a.anulado_motivo}` : ''].filter(Boolean).join(' · '),
      checklist: checklist.map(c => ({ nombre: item(c.item_checklist_id)?.nombre || '', grupo: item(c.item_checklist_id)?.grupo || '', resultado: c.resultado, observacion: c.observacion || '' })),
      danos: danos.filter(x => !(x as any).anulado), firmas: { conductor: a.firma_conductor_png || null, responsable: a.firma_responsable_png || null },
      proximoAceite: { motor: a.proximo_aceite_motor ?? null, caja: a.proximo_aceite_caja ?? null },
      llantas: posiciones.filter(p => llantas[p]).map(p => { const l = llantas[p]; return [nombrePosicion(p), nombreEstadoLlanta(l.estado), l.labrado_mm != null ? `${l.labrado_mm} mm` : '', l.marca || '', l.serie || '', l.observacion || ''] }),
      novedades: rec ? novedades.filter((n: any) => !n.anulado).map((n: any) => [NOMBRE_NOVEDAD[n.tipo], n.descripcion || '', n.valor != null ? fM(n.valor) : '', n.tipo === 'accesorio' ? NOMBRE_DESCUENTO[n.descuento]?.[0] || '' : '']) : undefined
    }
    return pdfActa(doc)
  }
  /**
   * Enviar al chofer: guarda el PDF en el almacenamiento privado y abre WhatsApp directo en el chat
   * del chofer con el mensaje y un enlace privado al PDF que vence a los 30 días. Solo falta tocar Enviar.
   * Si no hay internet o no se pudo guardar, cae al método anterior (compartir o descargar el archivo).
   */
  async function enviarChofer() {
    setEnviando(true)
    // La ventana se abre en el mismo toque (si se abre después, el navegador la bloquea)
    const ventana = window.open('', '_blank')
    try {
      const blob = await pdfBlob()
      const texto = `Hola ${a.conductor || ''}, le enviamos el ${nombreActa.toLowerCase()} de la unidad ${a.codigo}${a.placa ? ' (' + a.placa + ')' : ''} del ${fechaHora(a.fecha_hora)}. Distrilógico.`
      let enlace = ''
      try {
        const ruta = `actas_pdf/${id}/${Date.now()}-${crypto.randomUUID().slice(0, 8)}.pdf`
        await subirArchivo(ruta, new Blob([blob], { type: 'application/pdf' }))
        const r = await supabase.storage.from('archivos').createSignedUrl(ruta, DIAS_ENLACE * 86400)
        if (r.error || !r.data?.signedUrl) throw new Error(r.error?.message || 'sin enlace')
        enlace = r.data.signedUrl
      } catch (e) { console.warn('No se pudo guardar el PDF para el enlace', e) }
      if (enlace) {
        const vence = new Date(Date.now() + DIAS_ENLACE * 86400000).toLocaleDateString('es-EC')
        const url = `https://wa.me/${telChofer || ''}?text=${encodeURIComponent(`${texto}\n\nVea o descargue su acta aquí (disponible hasta el ${vence}):\n${enlace}`)}`
        if (ventana) ventana.location.href = url; else window.location.href = url
        if (!telChofer) toast('Elija el contacto', 'El chofer no tiene WhatsApp registrado: elija su contacto en WhatsApp y toque Enviar.')
        return
      }
      ventana?.close()
      const r = await compartir(blob, `${a.numero}.pdf`, 'whatsapp', texto, telChofer)
      if (r === 'descargado') toast('PDF descargado', 'No se pudo crear el enlace (¿sin internet?). Se abrió WhatsApp: adjunte el PDF descargado y envíe.', 'alerta')
    } catch (e) { ventana?.close(); toast('No se pudo preparar el PDF', (e as Error).message, 'alerta') } finally { setEnviando(false) }
  }
  async function bajarPdf() {
    setEnviando(true)
    try { descargar(await pdfBlob(), `${a.numero}.pdf`) } catch (e) { toast('No se pudo preparar el PDF', (e as Error).message, 'alerta') } finally { setEnviando(false) }
  }

  return (
    <section className="space-y-5 max-w-6xl">
      <TituloSeccion icono={rec ? 'fa-truck-ramp-box' : 'fa-key'} titulo={`${rec ? 'Acta de recepción' : 'Acta de entrega'} ${a.numero}`}
        subtitulo={`${a.codigo}${a.placa ? ' · ' + a.placa : ''} · ${a.conductor} · ${fechaHora(a.fecha_hora)}`}>
        <div className="flex gap-2"><button type="button" onClick={volver} className="btn-gris"><i className="fa-solid fa-arrow-left" />Actas</button>
          {!a.anulado && tiene('actas') && <button type="button" className="btn-gris" data-editar-acta onClick={() => setEditar(true)}><i className="fa-solid fa-pen" />Editar</button>}
          <button type="button" className="btn-gris" onClick={pdf}><i className="fa-solid fa-print" />Imprimir</button>
          <button type="button" className="btn-gris" disabled={enviando} onClick={() => void bajarPdf()} data-bajar-pdf><i className="fa-solid fa-file-pdf" />Descargar PDF</button>
          {(tiene('actas') || tiene('operar_ot')) && <button type="button" className="btn-rojo" disabled={enviando} onClick={() => void enviarChofer()} data-enviar-chofer
            title={telChofer ? `WhatsApp del chofer: +${telChofer}` : 'El chofer no tiene WhatsApp registrado'}>
            <i className={`fa-brands fa-whatsapp ${enviando ? 'fa-beat' : ''}`} />Enviar al chofer</button>}</div>
      </TituloSeccion>
      {a.anulado && <Aviso tipo="mal"><b>ANULADA:</b> {a.anulado_motivo}</Aviso>}
      {!telChofer && (tiene('actas') || tiene('operar_ot')) && <Aviso tipo="alerta">{a.conductor} no tiene celular/WhatsApp registrado: al enviar, elija el contacto a mano en WhatsApp. (Se llena solo con la sincronización de flota o en Maestros → Conductores.)</Aviso>}
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-2 text-xs">
        {[['Motivo', nombreMotivoActa(a.motivo)], [tv?.unidad_medida === 'horas' ? 'Horómetro' : 'Kilometraje', lectura(a.lectura, tv?.unidad_medida || 'km')], ['Combustible', a.combustible], [rec ? 'Recibió' : 'Entregó', a.responsable || '—'],
          ...(a.proximo_aceite_motor != null ? [['Próx. cambio aceite motor', lectura(a.proximo_aceite_motor, tv?.unidad_medida || 'km')]] : []),
          ...(a.proximo_aceite_caja != null ? [['Próx. cambio aceite caja y corona', lectura(a.proximo_aceite_caja, tv?.unidad_medida || 'km')]] : [])].map(([k, v]) => (
          <div key={k} className="tarjeta p-3"><p className="text-[10px] font-bold uppercase text-slate-400">{k}</p><p className="font-bold text-slate-800">{v}</p></div>))}
      </div>
      {a.observaciones && <p className="text-xs"><b>Observaciones:</b> {a.observaciones}</p>}

      {rec && <div className="tarjeta p-4 space-y-2" data-novedades-acta>
        <h3 className="font-extrabold text-industrial-navy text-sm">Novedades frente a la entrega {a.referencia || '(no había entrega)'}</h3>
        {!novedades.length ? <p className="text-xs text-slate-400">Sin novedades.</p> : novedades.map((n: any) => (
          <div key={n.id} className={'flex flex-wrap items-center gap-2 text-xs border-b border-slate-100 pb-1 ' + (n.anulado ? 'opacity-50 line-through' : '')}>
            <Pildora tipo={n.tipo === 'accesorio' ? 'mal' : 'alerta'}>{NOMBRE_NOVEDAD[n.tipo]}</Pildora><span className="flex-1">{n.descripcion}</span>
            {n.valor != null && <b>{fM(n.valor)}</b>}{n.tipo === 'accesorio' && <Pildora tipo={NOMBRE_DESCUENTO[n.descuento][1]}>{NOMBRE_DESCUENTO[n.descuento][0]}</Pildora>}
            {n.ot_numero && (tiene('operar_ot') || perfil?.rol === 'coordinador_flota' ? <Link className="text-industrial-blue font-bold" to={`/ot/${n.orden_trabajo_id}`}>{n.ot_numero}</Link> : <span className="text-slate-500">{n.ot_numero}</span>)}
          </div>))}
      </div>}

      <div className="grid lg:grid-cols-2 gap-4">
        <div className="tarjeta p-4 space-y-2"><h3 className="font-extrabold text-industrial-navy text-sm">Accesorios y documentos</h3>
          <div className="grid sm:grid-cols-2 gap-1 text-xs">{checklist.map(c => <p key={c.item_checklist_id} className={c.resultado !== 'ok' ? 'text-industrial-red font-bold' : ''}>{nombreResultado(c.resultado)} · {item(c.item_checklist_id)?.nombre}{c.observacion ? ` (${c.observacion})` : ''}</p>)}</div></div>
        <div className="tarjeta p-4"><DiagramaLlantas ejes={ejes} valores={llantas} titulo="Llantas" /></div>
      </div>
      <div className="tarjeta p-4 space-y-2"><h3 className="font-extrabold text-industrial-navy text-sm">{rec ? 'Daños nuevos' : 'Daños de la unidad'}</h3>
        {!danos.length ? <p className="text-xs text-slate-400">Sin daños marcados.</p> : danos.map(x => <p key={x.numero_marca} className="text-xs"><span className="bg-red-700 text-white rounded-full px-1.5 font-bold mr-1">{x.numero_marca}</span>{nombreDano(x.tipo_dano)} · {x.vista} · {x.descripcion}</p>)}</div>
      <div className="grid sm:grid-cols-2 gap-4">
        {[[a.firma_conductor_png, `Chofer · ${a.conductor}`], [a.firma_responsable_png, `${rec ? 'Recibe' : 'Entrega'} por la empresa · ${a.responsable || ''}`]].map(([img, n]) => (
          <div key={n} className="tarjeta p-3 text-center text-xs">{img ? <img src={img} alt={`Firma ${n}`} className="h-24 mx-auto" /> : <p className="text-slate-400 py-8">Firma en el archivo del sistema anterior</p>}<p className="border-t border-slate-300 pt-1 font-bold">{n}</p></div>))}
      </div>
      <div className="tarjeta p-4 grid sm:grid-cols-2 gap-4" data-fotos-acta>
        <Fotos titulo="Fotos de las llantas" tabla={rec ? 'actas_recepcion' : 'actas_entrega'} registro={a.id} categoria="llantas" carpeta={a.numero} modulo="actas" puedeSubir={!a.anulado && tiene('actas')} />
        <Fotos titulo="Fotos de daños y de la unidad" tabla={rec ? 'actas_recepcion' : 'actas_entrega'} registro={a.id} categoria="unidad" carpeta={a.numero} modulo="actas" puedeSubir={!a.anulado && tiene('actas')} />
      </div>
      {ediciones.length > 0 && <div className="tarjeta p-4 space-y-2" data-ediciones-acta>
        <h3 className="font-extrabold text-industrial-navy text-sm"><i className="fa-solid fa-clock-rotate-left mr-1 text-industrial-red" />Correcciones del acta ({ediciones.length})</h3>
        {ediciones.map(e => <div key={e.id} className="text-xs border-t border-slate-100 pt-2">
          <p className="text-slate-500">{fechaHora(e.creado_en)} · <b className="text-slate-700">{e.autor?.nombre_completo || ''}</b></p>
          <p className="text-slate-800"><b>Observación:</b> {e.observacion}</p>
          <p className="text-slate-500">{cambiosActa(e.antes, e.despues, item)}</p>
        </div>)}
      </div>}
      {editar && <EditarActa tipo={tipo} a={a} checklist={checklist} items={cat.items.filter(i => i.activo || checklist.some(c => c.item_checklist_id === i.id))} unidad={tv?.unidad_medida === 'horas' ? 'Horómetro' : 'Kilometraje'}
        onCerrar={() => setEditar(false)} onGuardado={async () => { setEditar(false); toast('Acta corregida', 'La corrección quedó guardada con su observación.'); await cargar() }} />}
      {!a.anulado && tiene('actas') && <div className="flex justify-end"><BotonAnular texto="Anular acta" onAnular={async m => {
        try { ok(await supabase.from(rec ? 'actas_recepcion' : 'actas_entrega').update({ anulado: true, anulado_motivo: m }).eq('id', a.id)); toast('Acta anulada'); await cargar() } catch (e) { toast('No se pudo', (e as Error).message, 'alerta') }
      }} /></div>}
    </section>
  )
}

/** Resumen en palabras de lo que cambió en una corrección del acta. */
function cambiosActa(antes: any, despues: any, item: (id: string) => { nombre: string } | undefined) {
  const c: string[] = []
  if (Number(antes.lectura) !== Number(despues.lectura)) c.push(`lectura ${antes.lectura} → ${despues.lectura}`)
  if (antes.combustible !== despues.combustible) c.push(`combustible ${antes.combustible} → ${despues.combustible}`)
  if ((antes.observaciones || '') !== (despues.observaciones || '')) c.push('observaciones')
  const ant = new Map<string, any>((antes.checklist || []).map((x: any) => [x.item_checklist_id, x]))
  for (const x of despues.checklist || []) {
    const y = ant.get(x.item_checklist_id)
    if (!y || y.resultado !== x.resultado || (y.observacion || '') !== (x.observacion || '')) c.push(`${item(x.item_checklist_id)?.nombre || 'accesorio'}: ${y ? nombreResultado(y.resultado) : '—'} → ${nombreResultado(x.resultado)}${x.observacion ? ` (${x.observacion})` : ''}`)
  }
  return c.length ? 'Cambió: ' + c.join(' · ') : ''
}

/** 089: editar un acta (km, combustible, observaciones y accesorios) con una observación obligatoria. */
function EditarActa({ tipo, a, checklist, items, unidad, onCerrar, onGuardado }: {
  tipo: 'entrega' | 'recepcion'; a: any; checklist: { item_checklist_id: string; resultado?: string; observacion?: string | null }[]; items: { id: string; nombre: string }[]; unidad: string
  onCerrar: () => void; onGuardado: () => Promise<void>
}) {
  const msg = useMensaje()
  const [v, setV] = useState({ lectura: String(a.lectura ?? ''), combustible: a.combustible || '', observaciones: a.observaciones || '' })
  const [chk, setChk] = useState<Record<string, { resultado: string; observacion: string }>>(() =>
    Object.fromEntries(checklist.map(c => [c.item_checklist_id, { resultado: c.resultado || 'ok', observacion: c.observacion || '' }])))
  const [obs, setObs] = useState('')
  const [ocupado, setOcupado] = useState(false)
  const lista = items.filter(i => chk[i.id])
  async function guardar() {
    if (obs.trim().length < 5) return msg.mal('Escriba la observación: por qué corrige el acta (mínimo 5 letras).')
    const sinObs = Object.entries(chk).find(([, x]) => x.resultado !== 'ok' && !x.observacion.trim())
    if (sinObs) return msg.mal('Escriba una observación en los accesorios marcados como Falta o Dañado.')
    setOcupado(true)
    try {
      const cambiados = checklist.filter(c => { const x = chk[c.item_checklist_id]; return x && (x.resultado !== c.resultado || x.observacion.trim() !== (c.observacion || '')) })
        .map(c => ({ item_checklist_id: c.item_checklist_id, ...chk[c.item_checklist_id], observacion: chk[c.item_checklist_id].observacion.trim() }))
      ok(await supabase.rpc('editar_acta', { p_tipo: tipo, p_id: a.id, p_observacion: obs.trim(),
        p: { lectura: v.lectura.replace(',', '.'), combustible: v.combustible, observaciones: v.observaciones, checklist: cambiados } }))
      await onGuardado()
    } catch (e) { msg.mal(mensajeError(e)) } finally { setOcupado(false) }
  }
  const chip = (on: boolean) => 'py-1.5 px-2.5 border rounded-lg text-xs font-bold ' + (on ? 'bg-industrial-blue text-white border-industrial-blue' : 'bg-slate-50 text-slate-700 border-slate-200')
  return (
    <Modal titulo={`Editar ${a.numero}`} icono="fa-pen" ancho="max-w-2xl" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" disabled={ocupado} data-guardar-edicion onClick={() => void guardar()}>{ocupado ? 'Guardando…' : 'Guardar corrección'}</button></>}>
      <p className="text-xs text-slate-500">Corrija lo que se anotó mal. Las firmas, los daños y las llantas no se cambian. La corrección queda guardada con su observación, quién la hizo y lo que había antes.</p>
      <div className="grid sm:grid-cols-2 gap-3">
        <Campo etiqueta={unidad}><input aria-label="Lectura del acta" className="campo-texto" inputMode="decimal" value={v.lectura} onChange={e => setV({ ...v, lectura: e.target.value })} /></Campo>
        <Campo etiqueta="Combustible"><div className="flex gap-1">{COMBUSTIBLE.map(c => <button key={c} type="button" className={chip(v.combustible === c) + ' flex-1'} onClick={() => setV({ ...v, combustible: c })}>{c}</button>)}</div></Campo>
      </div>
      <Campo etiqueta="Observaciones del acta"><textarea className="campo-texto" rows={2} value={v.observaciones} onChange={e => setV({ ...v, observaciones: e.target.value })} /></Campo>
      {lista.length > 0 && <details className="bg-slate-50 rounded-xl border border-slate-200 p-3" open>
        <summary className="cursor-pointer text-xs font-bold text-slate-700 uppercase">Accesorios y documentos</summary>
        <div className="mt-2 space-y-1.5 max-h-72 overflow-y-auto">{lista.map(i => { const x = chk[i.id]; return (
          <div key={i.id} className="flex flex-wrap items-center gap-1.5 text-xs" data-item-edicion={i.nombre}>
            <span className="flex-1 min-w-[140px] font-semibold">{i.nombre}</span>
            {[['ok', 'Bien'], ['falta', 'Falta'], ['danado', 'Dañado']].map(([k, n]) => <button key={k} type="button" className={chip(x.resultado === k)} onClick={() => setChk({ ...chk, [i.id]: { ...x, resultado: k } })}>{n}</button>)}
            {x.resultado !== 'ok' && <input aria-label={`Observación ${i.nombre}`} className="campo-texto !py-1 w-full sm:w-48" placeholder="Observación" value={x.observacion} onChange={e => setChk({ ...chk, [i.id]: { ...x, observacion: e.target.value } })} />}
          </div>) })}</div>
        {tipo === 'recepcion' && <p className="text-[11px] text-slate-500 mt-2">Si un accesorio que faltaba se marca como Bien, el descuento pendiente de ese accesorio se anula solo.</p>}
      </details>}
      <Campo etiqueta="Observación de la corrección *" ayuda="Obligatoria: explique qué se corrige y por qué."><textarea aria-label="Observación de la corrección" className="campo-texto" rows={2} value={obs} onChange={e => setObs(e.target.value)} placeholder="Ej. El km estaba mal digitado; la radio sí estaba en la unidad." /></Campo>
      {msg.vista}
    </Modal>
  )
}
