// 117: Inventarios → Baterías. Cada batería por su número de serie: en bodega, instalada en qué carro, cascos
// devueltos y qué se hizo con ellos. Control contra el saldo del kardex y fotos pendientes.
import { useEffect, useMemo, useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { supabase, mensajeError } from '../../lib/supabase'
import { useSesion } from '../../lib/sesion'
import { fechaHora, fecha } from '../../lib/formato'
import { fN, norm } from '../../lib/inventario'
import { ESTADOS_BATERIA, controlBaterias, controlBateriasVehiculos, type CarroBaterias, leerBaterias, leerMovsBateria, limpiarSerie, nombreEstadoBateria, pareceBateria, type Bateria, type MovBateria } from '../../lib/baterias'
import { Aviso, Campo, Cargando, Modal, Pildora, useMensaje, useToast, type TonoInsignia } from '../../components/ui'
import { ChipsFiltro, Tarjeta } from '../../components/TablaKardex'
import { Miniatura } from '../../components/Fotos'
import RevisarBateria from '../../components/RevisarBateria'
import { useInventario } from '../Inventarios'

const tono = (e: string) => (ESTADOS_BATERIA.find(x => x.k === e)?.tono || 'neutro') as TonoInsignia
const fotoDe = (ruta: string) => ({ id: ruta, ruta, categoria: '', registro_origen_id: '', creado_en: '' })

export default function Baterias() {
  const { tiene, esMaestro } = useSesion()
  const puede = tiene('bodega') || esMaestro
  const [lista, setLista] = useState<Bateria[] | null>(null)
  const [control, setControl] = useState<{ articulo_id: string; codigo: string; nombre: string; saldo: number; con_serie: number }[]>([])
  const [error, setError] = useState<string | null>(null)
  const [est, setEst] = useState('')
  const [q, setQ] = useState('')
  const [nuevas, setNuevas] = useState(false)
  const [instalada, setInstalada] = useState(false)
  const [ver, setVer] = useState<Bateria | null>(null)
  const [carros, setCarros] = useState<CarroBaterias[]>([])
  const [vista, setVista] = useState<'baterias' | 'carros'>('baterias')
  const [vehInicial, setVehInicial] = useState('')

  const cargar = () => Promise.all([leerBaterias(), controlBaterias(), controlBateriasVehiculos()]).then(([l, c, v]) => { setLista(l); setControl(c); setCarros(v); setError(null) }).catch(e => setError(mensajeError(e)))
  useEffect(() => { void cargar() }, [])

  const filas = useMemo(() => (lista || []).filter(b => (!est || (est === 'foto' ? b.falta_foto : est === 'revisar' ? b.por_revisar : est === 'no_coincide' ? b.no_coincide : b.estado === est))
    && (!q || norm(`${b.serie} ${b.vehiculo_codigo || ''} ${b.vehiculo_placa || ''} ${b.articulo_codigo || ''} ${b.articulo_nombre || ''} ${b.ultima_ot || ''}`).includes(norm(q)))), [lista, est, q])
  if (error) return <Aviso tipo="mal">{error}</Aviso>
  if (!lista) return <Cargando texto="Cargando baterías…" />
  const n = (e: string) => lista.filter(b => b.estado === e).length
  const sinFoto = lista.filter(b => b.falta_foto).length
  const porRevisar = lista.filter(b => b.por_revisar).length, noCoinciden = lista.filter(b => b.no_coincide).length
  const descuadre = control.filter(c => Number(c.saldo || 0) !== Number(c.con_serie || 0))
  const faltan = carros.filter(c => c.registradas < c.lleva).length, sobran = carros.filter(c => c.registradas > c.lleva).length

  return (
    <div className="space-y-4" data-baterias>
      <div className="flex flex-wrap items-center gap-2">
        <h3 className="font-extrabold text-industrial-navy">Baterías por número de serie</h3>
        <span className="flex-1" />
        {puede && <button type="button" className="btn-rojo" data-registrar-baterias onClick={() => setNuevas(true)}><i className="fa-solid fa-plus" />Registrar baterías nuevas</button>}
        {puede && <button type="button" className="btn-gris" data-registrar-instalada onClick={() => { setVehInicial(''); setInstalada(true) }}><i className="fa-solid fa-truck" />Registrar batería ya puesta en un carro</button>}
      </div>
      <Aviso tipo="info">
        <b>Cómo funciona:</b> (1) al llegar, bodega registra la serie de cada batería; (2) en la OT, al despachar una batería se escribe su serie y se <b>recibe la vieja (casco)</b> con su serie y su foto: sin casco no sale la nueva;
        (3) el técnico sube la <b>foto de la batería instalada</b> donde se vea la serie: sin esa foto la OT no se cierra; (4) el casco queda aquí con su estado (reclamo, recargar, chatarra o salida).
      </Aviso>
      <div className="grid grid-cols-2 lg:grid-cols-6 gap-2">
        <Tarjeta k="En bodega (nuevas)" v={<span data-n-bodega>{fN(n('bodega'), 0)}</span>} tono="ok" />
        <Tarjeta k="Instaladas en carros" v={fN(n('instalada'), 0)} tono="azul" />
        <Tarjeta k="Cascos en bodega" v={<span data-n-cascos>{fN(n('casco') + n('reclamo') + n('recargar'), 0)}</span>} s={`${n('casco')} por decidir · ${n('reclamo')} reclamo · ${n('recargar')} recargar`} tono={n('casco') ? 'alerta' : undefined} />
        <Tarjeta k="Fotos instaladas pendientes" v={<span data-n-sin-foto>{fN(sinFoto, 0)}</span>} s="la OT no cierra sin ellas" tono={sinFoto ? 'mal' : 'ok'} />
        <Tarjeta k="Fotos por revisar" v={<button type="button" className="underline" onClick={() => setEst('revisar')} data-n-por-revisar>{fN(porRevisar, 0)}</button>} s="supervisor, maestro o gerente" tono={porRevisar ? 'alerta' : 'ok'} />
        <Tarjeta k="Serie NO coincide" v={<button type="button" className="underline" onClick={() => setEst('no_coincide')} data-n-no-coincide>{fN(noCoinciden, 0)}</button>} s="la foto muestra otra serie" tono={noCoinciden ? 'mal' : 'ok'} />
      </div>
      {descuadre.length > 0 && <Aviso tipo="alerta">
        <b>El kardex y las series no cuadran</b> (saldo del kardex ≠ baterías con serie en bodega): {descuadre.map(c => `${c.codigo} ${c.nombre}: kardex ${fN(c.saldo, 0)}, con serie ${fN(c.con_serie, 0)}`).join(' · ')}.
        Registre las series que faltan o revise el kardex.
      </Aviso>}
      {sobran > 0 && <Aviso tipo="mal"><b>{sobran} carro(s) con más baterías registradas de las que lleva.</b> Revise en «Por carro».</Aviso>}
      <div className="flex flex-wrap gap-2" data-vista-baterias>
        <button type="button" className={vista === 'baterias' ? 'btn-rojo' : 'btn-gris'} onClick={() => setVista('baterias')}><i className="fa-solid fa-car-battery" />Por batería</button>
        <button type="button" className={vista === 'carros' ? 'btn-rojo' : 'btn-gris'} onClick={() => setVista('carros')} data-ver-carros><i className="fa-solid fa-truck" />Por carro
          {(faltan + sobran) > 0 && <span className="ml-1 bg-white text-industrial-red rounded px-1" data-carros-no-cuadran>{faltan + sobran}</span>}</button>
      </div>
      {vista === 'carros' ? <PorCarro carros={carros} puede={puede} onRegistrar={id => { setVehInicial(id); setInstalada(true) }} onCambio={cargar} /> : <>
      <div className="flex flex-wrap items-center gap-2">
        <ChipsFiltro opciones={[['', 'Todas'], ...ESTADOS_BATERIA.map(e => [e.k, e.n] as [string, string]), ['foto', 'Sin foto instalada'], ['revisar', 'Fotos por revisar'], ['no_coincide', 'Serie no coincide']]} valor={est} onChange={setEst} />
        <input className="campo-texto max-w-xs" placeholder="Buscar serie, carro u OT…" value={q} onChange={e => setQ(e.target.value)} data-buscar-bateria />
      </div>
      <div className="tarjeta overflow-auto">
        <table className="w-full text-xs">
          <thead className="text-slate-500 uppercase"><tr className="[&>th]:p-2 [&>th]:text-left"><th>Serie</th><th>Artículo</th><th>Estado</th><th>Carro</th><th>Pos.</th><th>Desde</th><th>Días en uso</th><th>Última OT</th><th>Origen</th></tr></thead>
          <tbody>{filas.map(b => (
            <tr key={b.id} className="border-t border-slate-100 [&>td]:p-2 hover:bg-blue-50/50 cursor-pointer" onClick={() => setVer(b)} data-bateria={b.serie}>
              <td className="font-mono font-bold">{b.serie}{b.falta_foto && <span className="ml-1 text-[10px] text-white bg-industrial-red rounded px-1" title="Falta la foto de la batería instalada">SIN FOTO</span>}
                {b.no_coincide && <span className="ml-1 text-[10px] text-white bg-industrial-red rounded px-1" data-no-coincide-fila>NO COINCIDE</span>}
                {b.por_revisar && <span className="ml-1 text-[10px] text-amber-900 bg-amber-200 rounded px-1">POR REVISAR</span>}</td>
              <td>{b.articulo_codigo ? <>{b.articulo_codigo} <span className="text-slate-400">{b.articulo_nombre}</span></> : <span className="text-slate-400">— (registrada al retirarla)</span>}</td>
              <td><Pildora tipo={tono(b.estado)}>{nombreEstadoBateria(b.estado)}</Pildora></td>
              <td>{b.vehiculo_codigo ? <b>{b.vehiculo_codigo}</b> : '—'} {b.vehiculo_placa && <span className="text-slate-400">{b.vehiculo_placa}</span>}</td>
              <td>{b.posicion ? `#${b.posicion}` : '—'}</td>
              <td>{b.estado === 'instalada' && b.instalada_en ? fecha(b.instalada_en) : fecha(b.fecha_ingreso)}</td>
              <td>{b.dias_uso != null ? fN(b.dias_uso, 0) : '—'}</td>
              <td>{b.ultima_ot || '—'}</td>
              <td>{b.origen === 'compra' ? 'Compra' : 'Ya estaba en un carro'}</td>
            </tr>))}</tbody>
        </table>
        {!filas.length && <div className="p-4 text-sm text-slate-500">No hay baterías con ese filtro.</div>}
      </div></>}
      {nuevas && <ModalNuevas onCerrar={() => setNuevas(false)} onListo={cargar} />}
      {instalada && <ModalInstalada vehiculoInicial={vehInicial} carros={carros} onCerrar={() => setInstalada(false)} onListo={cargar} />}
      {ver && <ModalHistoria b={ver} puede={puede} onCerrar={() => { setVer(null); void cargar() }} onCambio={async () => { await cargar(); setVer(null) }} />}
    </div>
  )
}

function ModalNuevas({ onCerrar, onListo }: { onCerrar: () => void; onListo: () => Promise<unknown> }) {
  const { saldos } = useInventario()
  const toast = useToast(); const msg = useMensaje()
  const arts = useMemo(() => saldos.filter(s => pareceBateria(s.nombre)), [saldos])
  const [art, setArt] = useState(''); const [txt, setTxt] = useState(''); const [obs, setObs] = useState(''); const [ocupado, setOcupado] = useState(false)
  const series = txt.split(/[\n,;]+/).map(limpiarSerie).filter(Boolean)
  async function guardar() {
    msg.limpiar()
    if (!art) { msg.mal('Elija el artículo de la batería.'); return }
    if (!series.length) { msg.mal('Escriba al menos una serie.'); return }
    setOcupado(true)
    const r = await supabase.rpc('registrar_baterias', { p_articulo: art, p_series: series, p_observacion: obs || null })
    setOcupado(false)
    if (r.error) { msg.mal(mensajeError(r.error)); return }
    toast(`${r.data} batería(s) registradas en bodega`); await onListo(); onCerrar()
  }
  return (
    <Modal titulo="Registrar baterías nuevas en bodega" icono="fa-car-battery" onCerrar={onCerrar} ancho="max-w-lg"
      pie={<><span className="flex-1" /><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button>
        <button type="button" className="btn-rojo" disabled={ocupado} onClick={() => void guardar()} data-guardar-baterias><i className="fa-solid fa-check" />Registrar {series.length || ''}</button></>}>
      {msg.vista}
      <Campo etiqueta="Artículo del kardex">
        <select className="campo-texto" value={art} onChange={e => setArt(e.target.value)} data-articulo-bateria>
          <option value="">— Elija —</option>{arts.map(a => <option key={a.id} value={a.id}>{a.codigo} · {a.nombre} (saldo {fN(a.saldo, 0)})</option>)}
        </select>
      </Campo>
      <Campo etiqueta="Números de serie (uno por línea)" ayuda={series.length ? `${series.length} serie(s): ${series.slice(0, 6).join(', ')}${series.length > 6 ? '…' : ''}` : 'Escriba o escanee la serie de fábrica de cada batería.'}>
        <textarea className="campo-texto font-mono uppercase" rows={6} value={txt} onChange={e => setTxt(e.target.value)} data-series-baterias />
      </Campo>
      <Campo etiqueta="Observación (factura, proveedor…)"><input className="campo-texto" value={obs} onChange={e => setObs(e.target.value)} /></Campo>
    </Modal>
  )
}

function ModalInstalada({ vehiculoInicial, carros, onCerrar, onListo }: { vehiculoInicial: string; carros: CarroBaterias[]; onCerrar: () => void; onListo: () => Promise<unknown> }) {
  const { saldos } = useInventario()
  const toast = useToast(); const msg = useMensaje()
  const arts = useMemo(() => saldos.filter(s => pareceBateria(s.nombre)), [saldos])
  const [vehs, setVehs] = useState<{ id: string; codigo: string; placa: string | null }[]>([])
  const [v, setV] = useState({ serie: '', vehiculo: vehiculoInicial, articulo: '', obs: '', posicion: '' }); const [ocupado, setOcupado] = useState(false)
  const carro = carros.find(c => c.vehiculo_id === v.vehiculo)
  const ocupadas = new Set((carro?.series || []).map(s => s.posicion).filter(Boolean))
  useEffect(() => { supabase.from('vehiculos').select('id, codigo, placa').not('estado', 'in', '(baja,vendido)').order('codigo').then(r => setVehs((r.data as never[]) || [])) }, [])
  async function guardar() {
    msg.limpiar(); setOcupado(true)
    const r = await supabase.rpc('registrar_bateria_instalada', { p_serie: v.serie, p_vehiculo: v.vehiculo || null, p_articulo: v.articulo || null, p_observacion: v.obs || null, p_posicion: v.posicion ? Number(v.posicion) : null })
    setOcupado(false)
    if (r.error) { msg.mal(mensajeError(r.error)); return }
    toast('Batería registrada en el carro'); await onListo(); onCerrar()
  }
  return (
    <Modal titulo="Batería que ya está puesta en un carro" icono="fa-truck" onCerrar={onCerrar} ancho="max-w-lg"
      pie={<><span className="flex-1" /><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button>
        <button type="button" className="btn-rojo" disabled={ocupado} onClick={() => void guardar()} data-guardar-instalada><i className="fa-solid fa-check" />Registrar</button></>}>
      {msg.vista}
      <p className="text-xs text-slate-500">Para el inventario inicial: las baterías que ya están en los carros. Así, cuando se cambien, el casco ya tendrá su historia.</p>
      <Campo etiqueta="Serie"><input className="campo-texto font-mono uppercase" value={v.serie} onChange={e => setV({ ...v, serie: e.target.value })} data-serie-instalada /></Campo>
      <Campo etiqueta="Carro">
        <select className="campo-texto" value={v.vehiculo} onChange={e => setV({ ...v, vehiculo: e.target.value })} data-vehiculo-instalada>
          <option value="">— Elija —</option>{vehs.map(x => <option key={x.id} value={x.id}>{x.codigo} {x.placa || ''}</option>)}
        </select>
      </Campo>
      {carro && <p className="text-[11px] text-slate-500" data-info-carro>Lleva {carro.lleva} · registradas {carro.registradas}{carro.series.length ? `: ${carro.series.map(x => `${x.posicion ? '#' + x.posicion + ' ' : ''}${x.serie}`).join(', ')}` : ''}</p>}
      <Campo etiqueta="Posición en el carro">
        <select className="campo-texto" value={v.posicion} onChange={e => setV({ ...v, posicion: e.target.value })} data-posicion-instalada>
          <option value="">— No sé —</option>{Array.from({ length: Math.max(carro?.lleva ?? 2, 1) }, (_, k) => k + 1).map(n => <option key={n} value={String(n)} disabled={ocupadas.has(n)}>Batería {n}{ocupadas.has(n) ? ' (ya registrada)' : ''}</option>)}
        </select>
      </Campo>
      <Campo etiqueta="Artículo (si se sabe)">
        <select className="campo-texto" value={v.articulo} onChange={e => setV({ ...v, articulo: e.target.value })}>
          <option value="">— No se sabe —</option>{arts.map(a => <option key={a.id} value={a.id}>{a.codigo} · {a.nombre}</option>)}
        </select>
      </Campo>
      <Campo etiqueta="Observación (opcional)"><input className="campo-texto" value={v.obs} onChange={e => setV({ ...v, obs: e.target.value })} /></Campo>
    </Modal>
  )
}

const TIPO_MOV: Record<string, string> = { ingreso: 'Ingreso a bodega', inventario: 'Inventario inicial', instalacion: 'Instalada', retiro: 'Retirada (casco)', estado: 'Cambio de estado' }

function ModalHistoria({ b, puede, onCerrar, onCambio }: { b: Bateria; puede: boolean; onCerrar: () => void; onCambio: () => Promise<void> }) {
  const nav = useNavigate()
  const toast = useToast(); const msg = useMensaje()
  const [movs, setMovs] = useState<MovBateria[] | null>(null)
  const [nuevo, setNuevo] = useState(''); const [obs, setObs] = useState(''); const [ocupado, setOcupado] = useState(false)
  useEffect(() => { leerMovsBateria(b.id).then(setMovs).catch(e => msg.mal(mensajeError(e))) /* eslint-disable-next-line react-hooks/exhaustive-deps */ }, [b.id])
  const opciones = b.estado === 'instalada' ? [] : (b.estado === 'recargar' ? ['bodega', 'casco', 'reclamo', 'chatarra', 'salida'] : ['casco', 'reclamo', 'recargar', 'chatarra', 'salida']).filter(x => x !== b.estado)
  async function cambiar() {
    msg.limpiar(); setOcupado(true)
    const r = await supabase.rpc('cambiar_estado_bateria', { p_id: b.id, p_estado: nuevo, p_observacion: obs })
    setOcupado(false)
    if (r.error) { msg.mal(mensajeError(r.error)); return }
    toast('Estado cambiado'); await onCambio()
  }
  return (
    <Modal titulo={`Batería ${b.serie}`} icono="fa-car-battery" onCerrar={onCerrar} ancho="max-w-3xl"
      pie={<><span className="flex-1" /><button type="button" className="btn-gris" onClick={onCerrar}>Cerrar</button></>}>
      {msg.vista}
      <div className="flex flex-wrap gap-2 items-center text-sm">
        <Pildora tipo={tono(b.estado)}>{nombreEstadoBateria(b.estado)}</Pildora>
        {b.vehiculo_codigo && <span>en <b>{b.vehiculo_codigo}</b> {b.vehiculo_placa}</span>}
        <span className="text-slate-500">{b.articulo_codigo ? `${b.articulo_codigo} · ${b.articulo_nombre}` : 'sin artículo (registrada al retirarla)'}</span>
      </div>
      {puede && opciones.length > 0 && <div className="border border-slate-200 rounded-xl p-3 grid md:grid-cols-[1fr_2fr_auto] gap-2 items-end" data-cambiar-estado>
        <Campo etiqueta="Nuevo estado">
          <select className="campo-texto" value={nuevo} onChange={e => setNuevo(e.target.value)} data-nuevo-estado>
            <option value="">— Elija —</option>{opciones.map(o => <option key={o} value={o}>{o === 'bodega' ? 'Vuelve a bodega (recargada, para usarse)' : nombreEstadoBateria(o)}</option>)}
          </select>
        </Campo>
        <Campo etiqueta={nuevo === 'salida' ? 'A quién se entregó y por qué *' : nuevo === 'chatarra' || nuevo === 'bodega' ? 'Detalle *' : 'Observación'}><input className="campo-texto" value={obs} onChange={e => setObs(e.target.value)} data-obs-estado /></Campo>
        <button type="button" className="btn-rojo" disabled={!nuevo || ocupado} onClick={() => void cambiar()} data-guardar-estado><i className="fa-solid fa-check" />Cambiar</button>
      </div>}
      {!movs ? <Cargando /> : <div className="space-y-2">{movs.map(m => (
        <div key={m.id} className={'border rounded-xl p-3 text-xs ' + (m.anulado ? 'opacity-50 line-through border-slate-200' : 'border-slate-200')}>
          <div className="flex flex-wrap gap-2 items-center">
            <b className="text-industrial-navy">{TIPO_MOV[m.tipo] || m.tipo}</b>
            {m.estado_despues && <Pildora tipo={tono(m.estado_despues)}>{nombreEstadoBateria(m.estado_despues)}</Pildora>}
            {m.vehiculo_codigo && <span>carro <b>{m.vehiculo_codigo}</b></span>}
            {m.ot_numero && <button type="button" className="text-industrial-blue underline" onClick={() => nav(`/ot/${m.orden_trabajo_id}`)}>{m.ot_numero}</button>}
            {m.casco_serie && <span>casco <b className="font-mono">{m.casco_serie}</b></span>}
            <span className="flex-1" /><span className="text-slate-400">{fechaHora(m.creado_en)}{m.usuario ? ` · ${m.usuario}` : ''}</span>
          </div>
          {m.observacion && <p className="text-slate-600 mt-1">{m.observacion}</p>}
          {m.anulado && <p className="text-industrial-red mt-1">Anulado: {m.anulado_motivo}</p>}
          {m.tipo === 'instalacion' && !m.anulado && <div className="mt-2"><RevisarBateria m={m} otNumero={m.ot_numero || 'baterias'} onCambio={async () => { setMovs(await leerMovsBateria(b.id)) }} /></div>}
          {m.tipo !== 'instalacion' && m.foto_casco && <div className="flex gap-3 mt-2">
            {m.foto_casco && <div className="w-28"><p className="text-[10px] text-slate-500">Casco recibido</p><Miniatura f={fotoDe(m.foto_casco)} /></div>}
          </div>}
        </div>))}</div>}
    </Modal>
  )
}

// 119: control por carro: cuántas lleva vs. cuántas tiene registradas
function PorCarro({ carros, puede, onRegistrar, onCambio }: { carros: CarroBaterias[]; puede: boolean; onRegistrar: (vehiculo: string) => void; onCambio: () => Promise<unknown> }) {
  const { esMaestro } = useSesion()
  const toast = useToast()
  const [filtro, setFiltro] = useState('no')
  const [q, setQ] = useState('')
  const filas = carros.filter(c => (filtro === 'todos' || (filtro === 'no' ? c.registradas !== c.lleva : filtro === 'faltan' ? c.registradas < c.lleva : c.registradas > c.lleva))
    && (!q || norm(`${c.codigo} ${c.placa || ''} ${c.series.map(s => s.serie).join(' ')}`).includes(norm(q))))
  async function fijar(c: CarroBaterias, n: number) {
    const r = await supabase.rpc('fijar_num_baterias', { p_vehiculo: c.vehiculo_id, p_num: n })
    if (r.error) { toast('No se cambió', mensajeError(r.error), 'alerta'); return }
    toast(`${c.codigo}: lleva ${n} batería(s)`); await onCambio()
  }
  const faltan = carros.filter(c => c.registradas < c.lleva).length, sobran = carros.filter(c => c.registradas > c.lleva).length
  return (
    <div className="space-y-3" data-por-carro>
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-2">
        <Tarjeta k="Carros" v={fN(carros.length, 0)} tono="azul" />
        <Tarjeta k="Cuadran" v={fN(carros.length - faltan - sobran, 0)} tono="ok" />
        <Tarjeta k="Faltan registrar" v={<span data-n-faltan>{fN(faltan, 0)}</span>} s="registre las que tienen puestas" tono={faltan ? 'alerta' : 'ok'} />
        <Tarjeta k="Más de las que lleva" v={<span data-n-sobran>{fN(sobran, 0)}</span>} s="revise: algo está mal" tono={sobran ? 'mal' : 'ok'} />
      </div>
      <div className="flex flex-wrap items-center gap-2">
        <ChipsFiltro opciones={[['no', 'No cuadran'], ['faltan', 'Faltan'], ['sobran', 'Sobran'], ['todos', 'Todos']]} valor={filtro} onChange={setFiltro} />
        <input className="campo-texto max-w-xs" placeholder="Buscar carro o serie…" value={q} onChange={e => setQ(e.target.value)} />
      </div>
      <div className="tarjeta overflow-auto">
        <table className="w-full text-xs">
          <thead className="text-slate-500 uppercase"><tr className="[&>th]:p-2 [&>th]:text-left"><th>Carro</th><th>Lleva</th><th>Registradas</th><th>Series (posición)</th><th>Situación</th><th /></tr></thead>
          <tbody>{filas.map(c => {
            const dif = c.registradas - c.lleva
            return (
              <tr key={c.vehiculo_id} className={'border-t border-slate-100 [&>td]:p-2 ' + (dif > 0 ? 'bg-red-50' : '')} data-carro={c.codigo}>
                <td><b>{c.codigo}</b> <span className="text-slate-400">{c.placa}</span></td>
                <td>{esMaestro
                  ? <select className="campo-texto !py-0.5 !w-16" value={c.lleva} onChange={e => void fijar(c, Number(e.target.value))} data-lleva>{[0, 1, 2, 3, 4].map(n => <option key={n}>{n}</option>)}</select>
                  : c.lleva}</td>
                <td className="font-bold">{c.registradas}</td>
                <td className="font-mono">{c.series.map(s => `${s.posicion ? '#' + s.posicion + ' ' : ''}${s.serie}`).join(' · ') || '—'}</td>
                <td>{dif === 0 ? <Pildora tipo="ok">Cuadra</Pildora> : dif < 0 ? <Pildora tipo="alerta">Faltan {-dif}</Pildora> : <Pildora tipo="mal">Sobran {dif}</Pildora>}</td>
                <td>{puede && dif < 0 && <button type="button" className="btn-gris !py-1" onClick={() => onRegistrar(c.vehiculo_id)} data-registrar-en-carro><i className="fa-solid fa-plus" />Registrar</button>}</td>
              </tr>)
          })}</tbody>
        </table>
        {!filas.length && <div className="p-4 text-sm text-slate-500">No hay carros con ese filtro.</div>}
      </div>
      <p className="text-[11px] text-slate-500">Cada carro lleva 2 baterías salvo que el maestro diga otra cosa (columna «Lleva»). No se cuentan los carros dados de baja ni vendidos.</p>
    </div>
  )
}
