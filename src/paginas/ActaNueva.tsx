/* eslint-disable @typescript-eslint/no-explicit-any */
// Acta de entrega o de recepción de una unidad (controlista): unidad y chofer → accesorios → llantas → daños → novedades y firmas.
import { useEffect, useMemo, useState } from 'react'
import BuscadorChofer from '../components/BuscadorChofer'
import { Link, useParams, useSearchParams } from 'react-router-dom'
import { cargarCatalogos, etiquetaVehiculo, invalidarCatalogos, nombreConductor, tipoDe, type Catalogos } from '../lib/catalogos'
import { agregarACola, borrarBorrador, enviarAhora, guardarBorrador, leerBorrador, type FotoPendiente, type ItemCola } from '../lib/cola'
import FotosActa from '../components/FotosActa'
import { useSesion } from '../lib/sesion'
import { COMBUSTIBLE, MOTIVOS_ENTREGA, MOTIVOS_RECEPCION, lectura as fmtLectura, nombreMotivoActa, numero, uuid } from '../lib/formato'
import { fM } from '../lib/inventario'
import { danosVigentes, llantasActuales, ultimaEntrega, type Referencia } from '../lib/actas'
import { ejesDe, gravedad, nombreEstadoLlanta, nombrePosicion, todasLasPosiciones, type FilaLlanta } from '../lib/llantas'
import type { Dano, FilaChecklist, Vehiculo } from '../lib/tipos'
import BuscadorVehiculo from '../components/BuscadorVehiculo'
import Checklist, { checklistCompleto } from '../components/Checklist'
import DiagramaDanos from '../components/Diagrama'
import DiagramaLlantas from '../components/Llantas'
import FirmaPad from '../components/FirmaPad'
import { Aviso, Campo, Cargando, Chips, Segmentado, TituloSeccion } from '../components/ui'

type Tipo = 'entrega' | 'recepcion'
interface Borrador {
  id_local: string; fecha_hora: string; paso: number; ejes_id?: string
  vehiculo_id?: string; conductor_id?: string; lectura?: string; prox_motor?: string; prox_caja?: string; combustible?: string; motivo?: string; observaciones?: string
  checklist: FilaChecklist[]; danos: Dano[]; llantas: Record<string, FilaLlanta>; firmaConductor: string; firmaResponsable: string
  fotos?: FotoPendiente[]
}
const nuevo = (): Borrador => ({ id_local: uuid(), fecha_hora: new Date().toISOString(), paso: 1, checklist: [], danos: [], llantas: {}, firmaConductor: '', firmaResponsable: '' })
const PASOS = ['Unidad y chofer', 'Accesorios', 'Llantas', 'Daños', 'Firmas']

export default function ActaNueva() {
  const { tipo: t } = useParams()
  const [qs] = useSearchParams()  // desde las alertas: ?unidad=…&chofer=…
  const tipo: Tipo = t === 'recepcion' ? 'recepcion' : 'entrega'
  const rec = tipo === 'recepcion'
  const clave = 'acta2-' + tipo
  const { perfil, tiene } = useSesion()
  const [cat, setCat] = useState<Catalogos | null>(null)
  const [b, setB] = useState<Borrador | null>(null)
  const [ref, setRef] = useState<Referencia | null>(null)
  const [actuales, setActuales] = useState<Record<string, FilaLlanta>>({})
  const [vigentes, setVigentes] = useState<Dano[]>([])
  const [error, setError] = useState('')
  const [enviando, setEnviando] = useState(false)
  const [final, setFinal] = useState<ItemCola | null>(null)
  const [recuperado, setRecuperado] = useState(false)

  useEffect(() => {
    setFinal(null); setB(null)
    cargarCatalogos().then(setCat).catch(e => setError(e.message))
    leerBorrador<Borrador>(clave).then(d => { if (d?.vehiculo_id && !qs.get('unidad')) { setB({ ...nuevo(), ...d }); setRecuperado(true) } else setB({ ...nuevo(), vehiculo_id: qs.get('unidad') || undefined, conductor_id: qs.get('chofer') || undefined }) })
  }, [tipo])
  const cambiar = (c: Partial<Borrador>) => setB(prev => { const n = { ...prev!, ...c }; void guardarBorrador(clave, n); return n })
  // Al elegir la unidad: última entrega (para comparar), llantas y daños vigentes
  useEffect(() => {
    if (!b?.vehiculo_id) { setRef(null); setActuales({}); setVigentes([]); return }
    ultimaEntrega(b.vehiculo_id).then(setRef).catch(() => setRef({ acta: null, checklist: [], danos: [], llantas: {} }))
    llantasActuales(b.vehiculo_id).then(setActuales).catch(() => setActuales({}))
    danosVigentes(b.vehiculo_id).then(setVigentes).catch(() => setVigentes([]))
  }, [b?.vehiculo_id])

  const veh: Vehiculo | undefined = cat?.vehiculos.find(v => v.id === b?.vehiculo_id)
  const tv = cat ? tipoDe(cat, veh) : undefined
  const conf = cat?.ejes.find(e => e.id === (b?.ejes_id || veh?.configuracion_ejes_id))
  const ejes = useMemo(() => ejesDe(conf?.numero_ejes || 2, conf?.numero_llantas || 6), [conf])
  const items = useMemo(() => cat?.items.filter(i => i.activo && (!i.tipo_vehiculo_id || i.tipo_vehiculo_id === veh?.tipo_vehiculo_id)) || [], [cat, veh])

  if (!tiene('actas')) return <Aviso tipo="alerta">Las actas de unidades las hace el controlista (o quien tenga el permiso “Actas de unidades”).</Aviso>
  if (!cat || !b) return <Cargando />
  if (final) return <Resultado item={final} tipo={tipo} reiniciar={() => { setFinal(null); setB(nuevo()); setRecuperado(false) }} />

  const titulo = rec ? 'Acta de recepción de la unidad' : 'Acta de entrega de la unidad'
  const lect = Number(b.lectura)
  const asignado = cat.conductores.find(c => c.id === veh?.conductor_asignado_id)
  const conductor = cat.conductores.find(c => c.id === b.conductor_id)
  const previosLlantas = rec ? (ref?.llantas || {}) : actuales
  const posiciones = todasLasPosiciones(ejes)

  // Novedades frente a la última entrega (lo mismo que calcula la base al guardar)
  const nov = rec && ref?.acta ? {
    acc: b.checklist.filter(v => v.resultado && v.resultado !== 'ok' && ref.checklist.find(x => x.item_checklist_id === v.item_checklist_id)?.resultado === 'ok')
      .map(v => ({ v, it: items.find(i => i.id === v.item_checklist_id) })),
    llantas: posiciones.filter(p => b.llantas[p] && ref.llantas[p] && (gravedad(b.llantas[p].estado) > gravedad(ref.llantas[p].estado) || (!!ref.llantas[p].serie && (b.llantas[p].serie || '') !== ref.llantas[p].serie))),
    danos: b.danos.length
  } : null
  const totalDescuento = nov ? nov.acc.reduce((a, x) => a + Number(x.it?.valor_reposicion || 0), 0) : 0

  function validar(paso: number): string | null {
    if (paso === 1) {
      if (!veh) return 'Elija la unidad.'
      if (!b!.conductor_id) return rec ? 'Elija el chofer que deja la unidad.' : 'Elija el chofer que recibe la unidad.'
      if (!b!.lectura || isNaN(lect)) return `Escriba el ${tv?.unidad_medida === 'horas' ? 'horómetro' : 'kilometraje'}.`
      if (lect < Number(veh.lectura_actual)) return `La lectura no puede ser menor a la última registrada (${fmtLectura(veh.lectura_actual, tv?.unidad_medida)}).`
      if (b!.prox_motor && !(Number(b!.prox_motor) > lect)) return 'El próximo cambio de aceite de motor debe ser mayor al kilometraje de hoy.'
      if (b!.prox_caja && !(Number(b!.prox_caja) > lect)) return 'El próximo cambio de aceite de caja y corona debe ser mayor al kilometraje de hoy.'
      if (!b!.combustible) return 'Elija el nivel de combustible.'
      if (!b!.motivo) return 'Elija el motivo.'
    }
    if (paso === 2) return checklistCompleto(items, b!.checklist)
    if (paso === 3) { const f = posiciones.filter(p => !b!.llantas[p]); if (f.length) return `Faltan ${f.length} llantas por revisar (${f.slice(0, 3).map(nombrePosicion).join(', ')}${f.length > 3 ? '…' : ''}).` }
    if (paso === 4 && b!.danos.some(d => !d.descripcion?.trim())) return 'Escriba la descripción de cada daño marcado.'
    if (paso === 5) {
      if (!b!.firmaConductor) return 'Falta la firma del chofer.'
      if (!b!.firmaResponsable) return 'Falta la firma de la empresa.'
    }
    return null
  }
  const avanzar = () => { const e = validar(b.paso); if (e) { setError(e); return } setError(''); cambiar({ paso: b.paso + 1 }); window.scrollTo(0, 0) }

  async function finalizar() {
    const e = [1, 2, 3, 4, 5].map(validar).find(Boolean); if (e) { setError(e!); return }
    setEnviando(true); setError('')
    const item: ItemCola = {
      id_local: b!.id_local, tipo: 'acta_completa', creado: b!.fecha_hora, descripcion: `${rec ? 'Recepción' : 'Entrega'} · ${etiquetaVehiculo(veh)}`,
      carpeta: (veh!.placa || veh!.codigo).replace(/[^A-Za-z0-9-]/g, ''),
      payload: {
        tipo, id_local: b!.id_local, vehiculo_id: veh!.id, conductor_id: b!.conductor_id, fecha_hora: b!.fecha_hora, lectura: lect,
        combustible: b!.combustible, motivo: b!.motivo, observaciones: b!.observaciones || null,
        proximo_aceite_motor: b!.prox_motor ? Number(b!.prox_motor) : null, proximo_aceite_caja: b!.prox_caja ? Number(b!.prox_caja) : null, checklist: b!.checklist, danos: b!.danos,
        llantas: posiciones.map(p => b!.llantas[p]).filter(Boolean), firma_conductor: b!.firmaConductor, firma_responsable: b!.firmaResponsable
      },
      fotos: b!.fotos?.length ? b!.fotos : undefined
    }
    await agregarACola(item)
    await borrarBorrador(clave)
    const r = await enviarAhora(item.id_local)
    invalidarCatalogos()
    setEnviando(false)
    setFinal(r || item)
  }

  return (
    <section className="space-y-5 max-w-5xl">
      <TituloSeccion icono={rec ? 'fa-truck-ramp-box' : 'fa-key'} titulo={titulo}
        subtitulo={rec ? 'El chofer deja la unidad: se revisa y se compara con la última entrega. Lo que falte o empeore queda como novedad del chofer.' : 'El chofer recibe la unidad y queda a su cargo: esta acta es la constancia de cómo se le entregó.'}>
        <Link to="/actas/historial" className="btn-gris"><i className="fa-solid fa-list" />Actas</Link>
      </TituloSeccion>
      <div className="flex flex-wrap gap-1">{PASOS.map((p, i) => (
        <button type="button" key={p} onClick={() => i + 1 < b.paso && cambiar({ paso: i + 1 })}
          className={'px-3 py-1.5 rounded-xl text-xs font-bold border ' + (i + 1 === b.paso ? 'bg-industrial-navy text-white border-industrial-navy' : i + 1 < b.paso ? 'bg-emerald-50 text-emerald-700 border-emerald-200' : 'bg-white text-slate-400 border-slate-200')}>{i + 1}. {p}</button>))}</div>
      {recuperado && b.vehiculo_id && <Aviso tipo="info">Se recuperó el borrador de {etiquetaVehiculo(veh)}. <button type="button" className="underline font-bold" onClick={() => { void borrarBorrador(clave); setB(nuevo()); setRecuperado(false) }}>Empezar de nuevo</button></Aviso>}

      <div className="tarjeta p-4 sm:p-5 space-y-4">
        {b.paso === 1 && <>
          <Campo etiqueta="Unidad (código o placa)">
            <BuscadorVehiculo cat={cat} valor={veh} onChange={v => cambiar({ vehiculo_id: v?.id, conductor_id: rec ? v?.conductor_asignado_id || undefined : undefined, checklist: [], danos: [], llantas: {}, ejes_id: undefined })} />
          </Campo>
          {veh && <p className="text-xs text-slate-500">Chofer asignado ahora: <b>{asignado ? nombreConductor(asignado) : 'ninguno'}</b>
            {rec && <> · Última entrega: <b>{ref?.acta ? `${ref.acta.numero} a ${ref.acta.conductor}` : 'no hay (no se podrá comparar)'}</b></>}</p>}
          {!rec && asignado && <Aviso tipo="alerta">La unidad está asignada a <b>{nombreConductor(asignado)}</b>. Lo correcto es hacer primero su acta de recepción.</Aviso>}
          <Campo etiqueta={rec ? 'Chofer que deja la unidad' : 'Chofer que recibe la unidad'}>
            <BuscadorChofer conductores={cat.conductores} valor={b.conductor_id} onChange={id => cambiar({ conductor_id: id || undefined })} etiqueta={rec ? 'Chofer que deja la unidad' : 'Chofer que recibe la unidad'} />
          </Campo>
          {rec && ref?.acta && b.conductor_id && ref.acta.conductor_id !== b.conductor_id && <Aviso tipo="alerta">La última entrega fue a <b>{ref.acta.conductor}</b>, no a este chofer. Las novedades se comparan igual contra esa entrega.</Aviso>}
          <div className="grid sm:grid-cols-2 gap-4">
            <Campo etiqueta={tv?.unidad_medida === 'horas' ? 'Horómetro (horas)' : 'Kilometraje'} ayuda={veh ? `Última lectura: ${fmtLectura(veh.lectura_actual, tv?.unidad_medida)}` : undefined}
              error={veh && b.lectura && lect < Number(veh.lectura_actual) ? 'Es menor a la última lectura registrada.' : undefined}>
              <input aria-label="Kilometraje" className="campo-texto text-lg font-bold" inputMode="decimal" value={b.lectura || ''} placeholder={veh ? numero(veh.lectura_actual) : ''}
                onChange={e => cambiar({ lectura: e.target.value.replace(',', '.').replace(/[^\d.]/g, '') })} />
            </Campo>
            <Campo etiqueta="Combustible"><Segmentado opciones={COMBUSTIBLE.map(c => ({ k: c, n: c }))} valor={b.combustible} onChange={k => cambiar({ combustible: k })} /></Campo>
          </div>
          <div className="grid sm:grid-cols-2 gap-4" data-proximo-aceite>
            {([['prox_motor', 'Próximo cambio de aceite de motor', 'proximo_aceite_motor'], ['prox_caja', 'Próximo cambio de aceite de caja y corona', 'proximo_aceite_caja']] as const).map(([k, n, col]) => {
              const antes = veh ? (veh as unknown as Record<string, number | null>)[col] : null
              const v = b[k]
              return <Campo key={k} etiqueta={`${n} (${tv?.unidad_medida === 'horas' ? 'horas' : 'km'}, opcional)`} ayuda={antes != null ? `Último anotado: ${fmtLectura(antes, tv?.unidad_medida)}` : 'Lo que dice el sticker o la orden del último cambio.'}
                error={v && b.lectura && !(Number(v) > lect) ? 'Debe ser mayor al kilometraje de hoy.' : undefined}>
                <input aria-label={n} className="campo-texto" inputMode="decimal" value={v || ''}
                  onChange={e => cambiar({ [k]: e.target.value.replace(',', '.').replace(/[^\d.]/g, '') })} />
              </Campo>
            })}
          </div>
          <Campo etiqueta="Motivo"><Chips opciones={rec ? MOTIVOS_RECEPCION : MOTIVOS_ENTREGA} valor={b.motivo} onChange={k => cambiar({ motivo: k })} /></Campo>
          <Campo etiqueta={rec ? 'Lo que reporta el chofer y observaciones (opcional)' : 'Observaciones (opcional)'}>
            <textarea className="campo-texto" rows={2} value={b.observaciones || ''} onChange={e => cambiar({ observaciones: e.target.value })} /></Campo>
        </>}

        {b.paso === 2 && <>
          {rec && ref?.acta && <p className="text-xs text-slate-500">Al lado de cada ítem se ve cómo estaba en la entrega <b>{ref.acta.numero}</b>. Lo que estaba OK y ahora falta o está dañado queda para descuento.</p>}
          <Checklist items={items} valores={b.checklist} onChange={v => cambiar({ checklist: v })} ingreso={rec && ref?.acta ? ref.checklist : undefined} />
        </>}

        {b.paso === 3 && <>
          {!veh?.configuracion_ejes_id && <Campo etiqueta="Configuración de ejes (la unidad no la tiene en Maestros)">
            <select className="campo-texto" value={b.ejes_id || ''} onChange={e => cambiar({ ejes_id: e.target.value, llantas: {} })}><option value="">2 ejes · 6 llantas</option>{cat.ejes.map(e => <option key={e.id} value={e.id}>{e.nombre}</option>)}</select></Campo>}
          <DiagramaLlantas ejes={ejes} valores={b.llantas} previos={Object.keys(previosLlantas).length ? previosLlantas : undefined} onChange={v => cambiar({ llantas: v })}
            titulo={rec ? (ref?.acta ? `Comparado con la entrega ${ref.acta.numero}` : 'Estado de las llantas') : 'Estado de las llantas que se entregan'} />
          <FotosActa categoria="llantas" titulo="Fotos de las llantas" fotos={b.fotos || []} onChange={f => cambiar({ fotos: f })} />
        </>}

        {b.paso === 4 && tv && <>
          <p className="text-xs text-slate-500">{vigentes.length ? `En gris, los ${vigentes.length} daños que ya tenía la unidad. ` : ''}Toque el dibujo para marcar {rec ? 'solo los daños NUEVOS' : 'los daños que tiene la unidad'}.</p>
          <DiagramaDanos diagrama={tv.diagrama} danos={b.danos} previos={vigentes} onChange={d => cambiar({ danos: d })} numeroInicial={vigentes.length + 1} />
          <FotosActa categoria="unidad" titulo="Fotos de daños y de la unidad" fotos={b.fotos || []} onChange={f => cambiar({ fotos: f })} />
        </>}

        {b.paso === 5 && <>
          <div className="bg-slate-50 border border-slate-200 rounded-2xl p-3 text-xs space-y-1">
            <p><b>{etiquetaVehiculo(veh)}</b> · {fmtLectura(lect, tv?.unidad_medida)} · combustible {b.combustible} · {nombreMotivoActa(b.motivo || '')}</p>
            {(b.prox_motor || b.prox_caja) && <p>Próximo cambio de aceite: {b.prox_motor ? <>motor <b>{fmtLectura(Number(b.prox_motor), tv?.unidad_medida)}</b></> : null}{b.prox_motor && b.prox_caja ? ' · ' : ''}{b.prox_caja ? <>caja y corona <b>{fmtLectura(Number(b.prox_caja), tv?.unidad_medida)}</b></> : null}</p>}
            <p className="text-slate-500">{rec ? 'Deja la unidad' : 'Recibe la unidad'}: <b>{nombreConductor(conductor)}</b> · {b.checklist.filter(c => c.resultado !== 'ok').length} accesorios con novedad · {b.danos.length} daños marcados{b.fotos?.length ? ` · ${b.fotos.length} fotos` : ''}</p>
          </div>
          {rec && (nov ? (
            nov.acc.length + nov.llantas.length + nov.danos === 0 ? <Aviso tipo="ok">Sin novedades frente a la entrega <b>{ref!.acta.numero}</b>.</Aviso> : (
              <div className="border-2 border-industrial-red rounded-2xl p-3 space-y-2 text-xs" data-novedades>
                <p className="font-extrabold text-industrial-red">Novedades frente a la entrega {ref!.acta.numero} — quedan a nombre de {nombreConductor(conductor)}</p>
                {nov.acc.map(x => <p key={x.v.item_checklist_id}><i className="fa-solid fa-toolbox mr-1 text-industrial-red" />{x.it?.nombre}: <b>{x.v.resultado === 'falta' ? 'falta' : 'dañado'}</b>{x.it?.valor_reposicion ? ` · descuento ${fM(x.it.valor_reposicion)}` : ' · sin valor en Maestros'}</p>)}
                {nov.llantas.map(p => <p key={p}><i className="fa-solid fa-circle-dot mr-1 text-amber-600" />{nombrePosicion(p)}: {nombreEstadoLlanta(ref!.llantas[p].estado)} → <b>{nombreEstadoLlanta(b.llantas[p].estado)}</b>{ref!.llantas[p].serie && (b.llantas[p].serie || '') !== ref!.llantas[p].serie ? ` · serie ${ref!.llantas[p].serie} → ${b.llantas[p].serie || '(sin serie)'}` : ''}</p>)}
                {nov.danos > 0 && <p><i className="fa-solid fa-car-burst mr-1 text-industrial-red" />{nov.danos} daño(s) nuevo(s)</p>}
                {totalDescuento > 0 && <p className="font-bold">Descuento a revisar por el supervisor: {fM(totalDescuento)}</p>}
                {(nov.llantas.length > 0 || nov.danos > 0) && <p className="text-slate-500">Los daños y las llantas pasan como hallazgos a la OT de la unidad (se abre una si no hay).</p>}
              </div>)
          ) : <Aviso tipo="alerta">La unidad no tiene acta de entrega: no se puede comparar y no se generan novedades.</Aviso>)}
          <div className="grid lg:grid-cols-2 gap-4">
            <FirmaPad titulo={`Chofer · ${nombreConductor(conductor)}`} valor={b.firmaConductor} onChange={v => cambiar({ firmaConductor: v })} />
            <FirmaPad titulo={`${rec ? 'Recibe' : 'Entrega'} por la empresa · ${perfil?.nombre_completo || ''}`} valor={b.firmaResponsable} onChange={v => cambiar({ firmaResponsable: v })} />
          </div>
          <p className="text-[11px] text-slate-500">{rec ? 'Al firmar, el chofer deja de tener asignada la unidad.' : 'Al firmar, la unidad queda asignada a este chofer.'} Si no hay señal, el acta se guarda en el equipo y se envía sola.</p>
        </>}

        {error && <Aviso tipo="mal">{error}</Aviso>}
        <div className="flex justify-between gap-2 pt-2 border-t border-slate-100">
          {b.paso > 1 ? <button type="button" className="btn-gris" onClick={() => { setError(''); cambiar({ paso: b.paso - 1 }) }}><i className="fa-solid fa-arrow-left" />Atrás</button> : <span />}
          {b.paso < 5 && <button type="button" className="btn-rojo" onClick={avanzar}>Siguiente: {PASOS[b.paso]}<i className="fa-solid fa-arrow-right" /></button>}
          {b.paso === 5 && <button type="button" className="btn-rojo" disabled={enviando} onClick={() => void finalizar()}><i className="fa-solid fa-signature" />{enviando ? 'Guardando…' : 'Firmar y guardar el acta'}</button>}
        </div>
      </div>
    </section>
  )
}

function Resultado({ item, tipo, reiniciar }: { item: ItemCola; tipo: Tipo; reiniciar: () => void }) {
  const r = item.resultado as any
  const sinRed = !item.error || /conexión|fetch|network/i.test(item.error)
  return (
    <section className="space-y-4 max-w-3xl">
      {r ? <>
        <Aviso tipo="ok"><b>{r.numero}</b> firmada · {item.descripcion}.</Aviso>
        {!!item.fotos?.length && <Aviso tipo="alerta">Faltan <b>{item.fotos.length}</b> foto(s) por subir{item.error ? ` (${item.error})` : ''}. Quedaron en este equipo y se suben solas cuando haya señal.</Aviso>}
        {tipo === 'recepcion' && (Number(r.accesorios) + Number(r.danos) + Number(r.llantas) > 0 ? (
          <Aviso tipo="alerta">Novedades del chofer: <b>{r.accesorios}</b> accesorio(s){Number(r.descuento) > 0 ? ` (descuento ${fM(r.descuento)})` : ''}, <b>{r.danos}</b> daño(s) nuevo(s) y <b>{r.llantas}</b> llanta(s).
            {r.ot_numero && <> Los daños y llantas quedaron como hallazgos en la <b>{r.ot_numero}</b>.</>}</Aviso>
        ) : r.referencia ? <Aviso tipo="ok">Sin novedades frente a la entrega {r.referencia}.</Aviso> : null)}
        <div className="flex flex-wrap gap-2"><Link className="btn-rojo" to={`/actas/ver/${tipo}/${r.acta_id}`}><i className="fa-solid fa-file-lines" />Ver el acta, PDF y enviar al chofer</Link>
          <button type="button" className="btn-gris" onClick={reiniciar}>Hacer otra {tipo === 'recepcion' ? 'recepción' : 'entrega'}</button><Link className="btn-gris" to="/actas/historial">Todas las actas</Link></div>
      </> : <>
        <Aviso tipo={sinRed ? 'alerta' : 'mal'}>{sinRed ? <>El acta de {item.descripcion} quedó <b>guardada en este equipo</b>. Se enviará sola cuando haya señal y ahí recibirá su número.</> : <>No se pudo registrar el acta: <b>{item.error}</b></>}</Aviso>
        <div className="flex gap-2"><button type="button" className="btn-gris" onClick={reiniciar}>Hacer otra acta</button><Link className="btn-gris" to="/actas/historial">Todas las actas</Link></div>
      </>}
    </section>
  )
}
