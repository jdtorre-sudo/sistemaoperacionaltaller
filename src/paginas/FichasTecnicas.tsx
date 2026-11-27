/* eslint-disable @typescript-eslint/no-explicit-any */
// Flota → Fichas técnicas: litros de aceite y filtros por modelo (los heredan todos sus carros),
// con excepción por carro y carga por plantilla de Excel.
import { useEffect, useMemo, useState } from 'react'
import { Link } from 'react-router-dom'
import { useSesion } from '../lib/sesion'
import { leerSaldos, norm, type SaldoArticulo } from '../lib/inventario'
import { anularFichaModelo, cargarFichas, descargarPlantillaFichas, guardarFichaModelo, guardarFichaVehiculo, leerComponentes, leerFichaVehiculo, leerItemsModelo, leerModelos,
  leerPlantillaFichas, nombreSistemaFicha, textoItem, type Componente, type ItemFicha, type ModeloFicha } from '../lib/fichaTecnica'
import { Aviso, Cargando, Modal, Pildora, useMensaje, useToast } from '../components/ui'
import { ChipsFiltro, Tarjeta } from '../components/TablaKardex'

type R = any
export function usePuedeFichas() {
  const { perfil, tiene } = useSesion()
  return !!perfil && (['maestro', 'gerente', 'supervisor'].includes(perfil.rol) || tiene('bodega') || tiene('editar_catalogos'))
}

// Artículos del kardex para elegir (código · nombre)
function useArticulos() {
  const [arts, setArts] = useState<SaldoArticulo[]>([])
  useEffect(() => { leerSaldos().then(a => setArts(a.filter(x => !x.anulado))).catch(() => setArts([])) }, [])
  const etiqueta = (a: { codigo: string | null; nombre: string }) => `${a.codigo || ''} · ${a.nombre}`
  const porEtiqueta = useMemo(() => new Map(arts.map(a => [etiqueta(a), a])), [arts])
  return { arts, etiqueta, porEtiqueta }
}

export default function FichasTecnicas() {
  const toast = useToast()
  const puede = usePuedeFichas()
  const [lista, setLista] = useState<ModeloFicha[] | null>(null)
  const [ver, setVer] = useState('todos')
  const [q, setQ] = useState('')
  const [ed, setEd] = useState<ModeloFicha | 'nuevo' | null>(null)
  const [carga, setCarga] = useState<{ filas: R[]; avisos: string[] } | null>(null)
  const cargar = () => leerModelos().then(setLista).catch(e => toast('No se pudo leer', (e as Error).message, 'alerta'))
  useEffect(() => { void cargar() }, [])
  if (!lista) return <Cargando />
  const t = norm(q)
  const vis = lista.filter(m => (ver === 'todos' || (ver === 'sin' ? !m.componentes : m.componentes > 0)) && (!t || norm(`${m.marca} ${m.modelo} ${m.codigos}`).includes(t)))
  const conFicha = lista.filter(m => m.componentes > 0)
  const unidades = lista.reduce((s, m) => s + Number(m.unidades), 0), unidadesCon = conFicha.reduce((s, m) => s + Number(m.unidades), 0)
  return (
    <div className="space-y-3" data-fichas>
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-2">
        <Tarjeta k="Modelos en la flota" v={lista.length} />
        <Tarjeta k="Con ficha técnica" v={conFicha.length} tono="ok" />
        <Tarjeta k="Sin ficha" v={lista.length - conFicha.length} tono={lista.length - conFicha.length ? 'alerta' : 'ok'} />
        <Tarjeta k="Unidades cubiertas" v={unidades ? `${Math.round(unidadesCon / unidades * 100)} %` : '—'} s={`${unidadesCon} de ${unidades}`} />
      </div>
      <p className="text-xs text-slate-500">La ficha se llena <b>una vez por marca y modelo</b> y la heredan todos los carros de ese modelo. Si un carro es distinto, se cambia solo ese desde su ficha (Flota → toque la unidad). Con estas fichas, Compras calcula cuánto aceite y cuántos filtros piden los mantenimientos próximos.</p>
      <div className="flex flex-wrap items-center gap-2">
        <ChipsFiltro opciones={[['todos', 'Todos'], ['sin', 'Sin ficha'], ['con', 'Con ficha']]} valor={ver} onChange={setVer} />
        <input className="campo-texto w-auto !py-1.5" placeholder="Buscar marca, modelo, unidad…" value={q} onChange={e => setQ(e.target.value)} />
        <span className="flex-1" />
        {puede && <>
          <button type="button" className="btn-gris" onClick={() => void descargarPlantillaFichas().catch(e => toast('No se pudo', (e as Error).message, 'alerta'))}><i className="fa-solid fa-file-arrow-down" />Descargar plantilla</button>
          <label className="btn-gris cursor-pointer"><i className="fa-solid fa-file-arrow-up" />Cargar plantilla<input type="file" accept=".xlsx,.xls" className="hidden" data-cargar-fichas onChange={async e => {
            const f = e.target.files?.[0]; e.target.value = ''; if (!f) return
            try { setCarga(await leerPlantillaFichas(f)) } catch (x) { toast('No se pudo leer el archivo', (x as Error).message, 'alerta') } }} /></label>
          <button type="button" className="btn-rojo" onClick={() => setEd('nuevo')}><i className="fa-solid fa-plus" />Ficha de un modelo</button>
        </>}
      </div>
      <div className="tarjeta overflow-x-auto"><table className="w-full text-xs" data-modelos>
        <thead className="bg-slate-50 text-[10px] uppercase text-slate-500"><tr><th className="p-2 text-left">Marca</th><th className="p-2 text-left">Modelo</th><th className="p-2 text-right">Unidades</th><th className="p-2 text-left">Ficha</th><th className="p-2 text-left">Unidades</th><th className="p-2" /></tr></thead>
        <tbody className="divide-y divide-slate-100">{vis.map(m => <tr key={m.marca + '|' + m.modelo} data-modelo={`${m.marca} ${m.modelo}`}>
          <td className="p-2 font-bold">{m.marca}</td><td className="p-2 font-bold">{m.modelo}</td><td className="p-2 text-right">{m.unidades}</td>
          <td className="p-2">{m.componentes ? <Pildora tipo="ok">{m.componentes} componente(s)</Pildora> : <Pildora tipo="alerta">Sin ficha</Pildora>}{m.con_excepcion > 0 && <span className="ml-1 text-[10px] text-slate-500">{m.con_excepcion} carro(s) con excepción</span>}</td>
          <td className="p-2 text-slate-500 max-w-[320px] truncate" title={m.codigos || ''}>{m.codigos}</td>
          <td className="p-2 text-right">{puede ? <button type="button" className="text-industrial-blue font-bold hover:underline" onClick={() => setEd(m)}>{m.componentes ? 'Ver / editar' : 'Llenar'}</button>
            : m.ficha_id ? <button type="button" className="text-industrial-blue font-bold hover:underline" onClick={() => setEd(m)}>Ver</button> : null}</td></tr>)}</tbody></table>
        {!vis.length && <p className="p-4 text-xs text-slate-400">Nada con ese filtro. Los modelos salen de la marca y el modelo escritos en cada vehículo (Maestros → Vehículos).</p>}</div>
      {ed && <ModalFichaModelo modelo={ed === 'nuevo' ? null : ed} soloVer={!puede} onCerrar={() => setEd(null)} onGuardado={() => { setEd(null); void cargar() }} />}
      {carga && <ModalCargaFichas carga={carga} onCerrar={() => setCarga(null)} onListo={() => { setCarga(null); void cargar() }} />}
    </div>
  )
}

interface FilaEd { componente_id: string; cantidad: string; especificacion: string; art: string; cantidad_articulo: string; usar?: boolean }
const vacia = (c: Componente): FilaEd => ({ componente_id: c.id, cantidad: '', especificacion: '', art: '', cantidad_articulo: '' })
const numTxt = (x: unknown) => x == null ? '' : String(x).replace('.', ',')

function CamposFila({ c, f, poner, A, deshabilitado }: { c: Componente; f: FilaEd; poner: (k: keyof FilaEd, v: string) => void; A: ReturnType<typeof useArticulos>; deshabilitado?: boolean }) {
  return <>
    <div className="col-span-4 md:col-span-2 flex items-center gap-1"><input aria-label={`Cantidad ${c.nombre}`} className="campo-texto text-right" inputMode="decimal" disabled={deshabilitado} value={f.cantidad} placeholder="—" onChange={e => poner('cantidad', e.target.value)} /><span className="text-[10px] text-slate-500 w-7">{c.unidad}</span></div>
    <input aria-label={`Especificación ${c.nombre}`} className="campo-texto col-span-8 md:col-span-2" disabled={deshabilitado} value={f.especificacion} placeholder={c.tipo === 'liquido' ? 'Ej. 15W40' : 'Ref. / marca'} onChange={e => poner('especificacion', e.target.value)} />
    <input aria-label={`Artículo ${c.nombre}`} className="campo-texto col-span-8 md:col-span-3" list="dl-art-ficha" disabled={deshabilitado} value={f.art} placeholder="Artículo del kardex (opcional)" onChange={e => poner('art', e.target.value)} />
    <input aria-label={`Cantidad kardex ${c.nombre}`} className="campo-texto col-span-4 md:col-span-1 text-right" inputMode="decimal" disabled={deshabilitado || !f.art} title="Cuánto se saca del kardex en la unidad del artículo (ej. 18 L = 4,75 galones). Vacío = igual." value={f.cantidad_articulo} placeholder={f.art ? '= cant.' : ''} onChange={e => poner('cantidad_articulo', e.target.value)} />
  </>
}
function itemDeFila(f: FilaEd, A: ReturnType<typeof useArticulos>): R {
  const a = f.art ? A.porEtiqueta.get(f.art) : null
  return { componente_id: f.componente_id, cantidad: f.cantidad.replace(',', '.'), especificacion: f.especificacion, articulo_id: a?.id || null,
    articulo_codigo: !a && f.art ? f.art.split(' · ')[0] : null, cantidad_articulo: f.cantidad_articulo.replace(',', '.') }
}

export function ModalFichaModelo({ modelo, soloVer, onCerrar, onGuardado }: { modelo: ModeloFicha | null; soloVer?: boolean; onCerrar: () => void; onGuardado: () => void }) {
  const msg = useMensaje()
  const A = useArticulos()
  const [comps, setComps] = useState<Componente[] | null>(null)
  const [filas, setFilas] = useState<Record<string, FilaEd>>({})
  const [v, setV] = useState({ marca: modelo?.marca || '', modelo: modelo?.modelo || '', observacion: modelo?.observacion || '' })
  const [ocupado, setOcupado] = useState(false)
  useEffect(() => {
    Promise.all([leerComponentes(), modelo?.ficha_id ? leerItemsModelo(modelo.ficha_id) : Promise.resolve([])]).then(([cs, its]) => {
      const m: Record<string, FilaEd> = {}
      for (const c of cs) { const i = its.find((x: R) => x.componente_id === c.id); m[c.id] = i ? { componente_id: c.id, cantidad: numTxt(i.cantidad), especificacion: i.especificacion || '', art: i.articulos ? A.etiqueta(i.articulos) : '', cantidad_articulo: numTxt(i.cantidad_articulo) } : vacia(c) }
      setFilas(m); setComps(cs)
    }).catch(e => msg.mal((e as Error).message))
  }, [])
  async function guardar() {
    msg.limpiar()
    if (!v.marca.trim() || !v.modelo.trim()) { msg.mal('Escriba la marca y el modelo, igual que en la ficha de los vehículos.'); return }
    setOcupado(true)
    try { await guardarFichaModelo({ id: modelo?.ficha_id || null, marca: v.marca, modelo: v.modelo, observacion: v.observacion, items: Object.values(filas).map(f => itemDeFila(f, A)) }); onGuardado() }
    catch (e) { msg.mal((e as Error).message) } finally { setOcupado(false) }
  }
  async function anular() {
    const m = window.prompt('¿Por qué se anula la ficha de este modelo? (los carros quedan sin ficha)'); if (!m) return
    try { await anularFichaModelo(modelo!.ficha_id!, m); onGuardado() } catch (e) { msg.mal((e as Error).message) }
  }
  return (
    <Modal titulo={modelo ? `Ficha técnica · ${modelo.marca} ${modelo.modelo}` : 'Ficha técnica de un modelo'} icono="fa-oil-can" ancho="max-w-5xl" onCerrar={onCerrar}
      pie={<>{modelo?.ficha_id && !soloVer && <button type="button" className="btn-gris mr-auto" onClick={() => void anular()}>Anular ficha</button>}<button type="button" className="btn-gris" onClick={onCerrar}>{soloVer ? 'Cerrar' : 'Cancelar'}</button>{!soloVer && <button type="button" className="btn-rojo" disabled={ocupado || !comps} onClick={() => void guardar()}>Guardar ficha</button>}</>}>
      {!modelo && <div className="grid grid-cols-2 gap-3"><label className="text-xs font-bold">Marca<input className="campo-texto" value={v.marca} onChange={e => setV({ ...v, marca: e.target.value })} /></label>
        <label className="text-xs font-bold">Modelo<input className="campo-texto" value={v.modelo} onChange={e => setV({ ...v, modelo: e.target.value })} /></label></div>}
      {modelo && modelo.codigos && <p className="text-xs text-slate-500">La heredan {modelo.unidades} unidad(es): {modelo.codigos}</p>}
      {!comps ? <Cargando /> : <div className="space-y-1.5">
        <datalist id="dl-art-ficha">{A.arts.map(a => <option key={a.id} value={A.etiqueta(a)} />)}</datalist>
        <div className="hidden md:grid grid-cols-12 gap-2 text-[10px] uppercase font-bold text-slate-400"><span className="col-span-4">Componente</span><span className="col-span-2">Cantidad</span><span className="col-span-2">Especificación</span><span className="col-span-3">Artículo del kardex</span><span className="col-span-1">Cant. kardex</span></div>
        {comps.map(c => <div key={c.id} className="grid grid-cols-12 gap-2 items-center border-t border-slate-100 pt-1.5" data-comp={c.nombre}>
          <div className="col-span-12 md:col-span-4"><b className="text-xs">{c.nombre}</b><p className="text-[10px] text-slate-400">{nombreSistemaFicha(c.sistema)}</p></div>
          <CamposFila c={c} f={filas[c.id]} A={A} deshabilitado={soloVer} poner={(k, x) => setFilas(m => ({ ...m, [c.id]: { ...m[c.id], [k]: x } }))} />
        </div>)}
        <label className="text-xs font-bold block pt-2">Observación<input className="campo-texto" disabled={soloVer} value={v.observacion} onChange={e => setV({ ...v, observacion: e.target.value })} placeholder="Ej. capacidad con cambio de filtro" /></label>
        <p className="text-[10px] text-slate-400">Deje vacío lo que no aplica. Escriba 0 si el modelo no lleva ese componente. “Cant. kardex” es cuánto se saca del kardex si el artículo va en otra unidad (ej. 18 L = 4,75 galones).</p>
      </div>}
      {msg.vista}
    </Modal>
  )
}

function ModalCargaFichas({ carga, onCerrar, onListo }: { carga: { filas: R[]; avisos: string[] }; onCerrar: () => void; onListo: () => void }) {
  const toast = useToast()
  const [r, setR] = useState<{ fichas: number; items: number; errores: { fila: number; error: string }[] } | null>(null)
  const [ocupado, setOcupado] = useState(false)
  const modelos = new Set(carga.filas.map(f => norm(f.marca) + '|' + norm(f.modelo)))
  async function cargarYa() {
    setOcupado(true)
    try { const x = await cargarFichas(carga.filas); setR(x); if (!x.errores.length) { toast('Fichas cargadas', `${x.items} línea(s) en ${x.fichas} modelo(s)`); onListo() } }
    catch (e) { toast('No se pudo', (e as Error).message, 'alerta') } finally { setOcupado(false) }
  }
  return (
    <Modal titulo="Cargar fichas técnicas desde Excel" icono="fa-file-arrow-up" ancho="max-w-2xl" onCerrar={r ? onListo : onCerrar}
      pie={r ? <button type="button" className="btn-rojo" onClick={onListo}>Listo</button> : <><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" disabled={ocupado || !carga.filas.length} onClick={() => void cargarYa()}>Cargar {carga.filas.length} línea(s)</button></>}>
      {!r ? <>
        <p className="text-sm">Se van a guardar <b>{carga.filas.length}</b> línea(s) de <b>{modelos.size}</b> modelo(s). Lo que ya esté guardado para ese modelo y componente se reemplaza.</p>
        {carga.avisos.length > 0 && <Aviso tipo="alerta">{carga.avisos.length} fila(s) no se pueden leer y se saltan:<ul className="list-disc ml-5 mt-1">{carga.avisos.slice(0, 15).map((a, i) => <li key={i}>{a}</li>)}</ul></Aviso>}
      </> : <>
        <p className="text-sm">Se guardaron <b>{r.items}</b> línea(s) en <b>{r.fichas}</b> modelo(s).</p>
        {r.errores.length > 0 && <Aviso tipo="alerta">{r.errores.length} fila(s) con error (no se guardaron):<ul className="list-disc ml-5 mt-1">{r.errores.slice(0, 20).map((e, i) => <li key={i}>Fila {e.fila}: {e.error}</li>)}</ul></Aviso>}
      </>}
    </Modal>
  )
}

// ---------------------------------------------------------------- en la ficha del vehículo
export function SeccionFichaTecnica({ vehiculo }: { vehiculo: { id: string; codigo: string; marca: string | null; modelo: string | null } }) {
  const puede = usePuedeFichas()
  const [items, setItems] = useState<ItemFicha[] | null>(null)
  const [ed, setEd] = useState(false)
  const [edModelo, setEdModelo] = useState<ModeloFicha | null>(null)
  const cargar = () => leerFichaVehiculo(vehiculo.id).then(setItems).catch(() => setItems([]))
  useEffect(() => { void cargar() }, [vehiculo.id])
  const abrirModelo = async () => { const ms = await leerModelos(); setEdModelo(ms.find(m => m.marca === norm(vehiculo.marca) && m.modelo === norm(vehiculo.modelo)) || { marca: norm(vehiculo.marca), modelo: norm(vehiculo.modelo), ficha_id: null, observacion: null, unidades: 1, codigos: vehiculo.codigo, componentes: 0, con_excepcion: 0 }) }
  return (
    <div className="tarjeta p-4 space-y-2" data-ficha-tecnica>
      <div className="flex flex-wrap items-center gap-2"><h3 className="font-extrabold text-industrial-navy text-sm"><i className="fa-solid fa-oil-can mr-1.5" />Ficha técnica de mantenimiento</h3><span className="flex-1" />
        {puede && vehiculo.marca && vehiculo.modelo && <button type="button" className="text-industrial-blue text-xs font-bold hover:underline" onClick={() => void abrirModelo()}>Ficha del modelo {vehiculo.marca} {vehiculo.modelo}</button>}
        {puede && <button type="button" className="btn-gris !py-1 text-[11px]" onClick={() => setEd(true)}><i className="fa-solid fa-pen" />Distinto en este carro</button>}</div>
      {!items ? <Cargando /> : !items.length ? <p className="text-xs text-slate-400">{vehiculo.marca && vehiculo.modelo ? `El modelo ${vehiculo.marca} ${vehiculo.modelo} todavía no tiene ficha técnica.` : 'Escriba la marca y el modelo del vehículo en Maestros → Vehículos para que herede la ficha del modelo.'}{' '}<Link to="/flota/v/fichas" className="text-industrial-blue font-bold">Fichas técnicas</Link></p>
        : <div className="grid sm:grid-cols-2 gap-x-6 gap-y-1">{items.map(i => <div key={i.componente_id} className="flex gap-2 text-xs border-t border-slate-100 pt-1" data-item={i.componente}>
          <span className="flex-1 font-semibold text-slate-600">{i.componente}</span><b className={Number(i.cantidad) === 0 ? 'text-slate-400' : ''}>{textoItem(i)}</b>{i.origen === 'vehiculo' && <Pildora tipo="info">solo este carro</Pildora>}</div>)}</div>}
      {ed && <ModalFichaVehiculo vehiculo={vehiculo} items={items || []} onCerrar={() => setEd(false)} onGuardado={() => { setEd(false); void cargar() }} />}
      {edModelo && <ModalFichaModelo modelo={edModelo} onCerrar={() => setEdModelo(null)} onGuardado={() => { setEdModelo(null); void cargar() }} />}
    </div>
  )
}

function ModalFichaVehiculo({ vehiculo, items, onCerrar, onGuardado }: { vehiculo: { id: string; codigo: string }; items: ItemFicha[]; onCerrar: () => void; onGuardado: () => void }) {
  const msg = useMensaje()
  const A = useArticulos()
  const [comps, setComps] = useState<Componente[] | null>(null)
  const [filas, setFilas] = useState<Record<string, FilaEd>>({})
  const [ocupado, setOcupado] = useState(false)
  useEffect(() => {
    leerComponentes().then(cs => {
      const m: Record<string, FilaEd> = {}
      for (const c of cs) { const i = items.find(x => x.componente_id === c.id)
        m[c.id] = i ? { componente_id: c.id, cantidad: numTxt(i.cantidad), especificacion: i.especificacion || '', art: i.articulo_id ? A.etiqueta({ codigo: i.articulo_codigo, nombre: i.articulo_nombre || '' }) : '', cantidad_articulo: i.cantidad_articulo != null && Number(i.cantidad_articulo) !== Number(i.cantidad) ? numTxt(i.cantidad_articulo) : '', usar: i.origen === 'vehiculo' } : { ...vacia(c), usar: false } }
      setFilas(m); setComps(cs)
    }).catch(e => msg.mal((e as Error).message))
  }, [])
  const modeloDe = (id: string) => items.find(x => x.componente_id === id && x.origen === 'modelo')
  async function guardar() {
    setOcupado(true); msg.limpiar()
    try {
      await guardarFichaVehiculo({ vehiculo_id: vehiculo.id, items: Object.values(filas).map(f => f.usar ? itemDeFila(f, A) : { componente_id: f.componente_id, usar_modelo: true }) })
      onGuardado()
    } catch (e) { msg.mal((e as Error).message) } finally { setOcupado(false) }
  }
  return (
    <Modal titulo={`Ficha técnica solo de ${vehiculo.codigo}`} icono="fa-oil-can" ancho="max-w-5xl" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" disabled={ocupado || !comps} onClick={() => void guardar()}>Guardar</button></>}>
      <p className="text-xs text-slate-500">Marque “Distinto” solo en lo que este carro tiene diferente a su modelo. Lo que no marque sigue igual que el modelo (y se actualiza si cambia la ficha del modelo). Cantidad 0 = este carro no lleva ese componente.</p>
      {!comps ? <Cargando /> : <div className="space-y-1.5">
        <datalist id="dl-art-ficha">{A.arts.map(a => <option key={a.id} value={A.etiqueta(a)} />)}</datalist>
        {comps.map(c => { const f = filas[c.id], mo = modeloDe(c.id); return <div key={c.id} className="grid grid-cols-12 gap-2 items-center border-t border-slate-100 pt-1.5" data-comp={c.nombre}>
          <div className="col-span-12 md:col-span-4 flex items-start gap-2"><label className="flex items-center gap-1 text-[11px] font-bold whitespace-nowrap"><input type="checkbox" checked={!!f.usar} onChange={e => setFilas(m => ({ ...m, [c.id]: { ...m[c.id], usar: e.target.checked } }))} />Distinto</label>
            <div><b className="text-xs">{c.nombre}</b><p className="text-[10px] text-slate-400">Modelo: {mo ? textoItem(mo) : 'sin dato'}</p></div></div>
          <CamposFila c={c} f={f} A={A} deshabilitado={!f.usar} poner={(k, x) => setFilas(m => ({ ...m, [c.id]: { ...m[c.id], [k]: x } }))} />
        </div> })}
      </div>}
      {msg.vista}
    </Modal>
  )
}
