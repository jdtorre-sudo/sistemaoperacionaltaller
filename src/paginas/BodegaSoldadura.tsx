/* eslint-disable @typescript-eslint/no-explicit-any */
// Bodega de soldadura (101): kardex propio, aparte del kardex de bodega matriz.
// Artículos con códigos propios; entradas por transferencia de bodega matriz, compra, ingreso o ajuste;
// salidas por despacho a OT, uso general, devolución a bodega matriz o al proveedor.
import { useEffect, useMemo, useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { supabase } from '../lib/supabase'
import { fecha, hoyISO } from '../lib/formato'
import { fM, fN, leerSaldos, norm, pNum, type SaldoArticulo } from '../lib/inventario'
import { rpc } from '../lib/personal'
import { useUnidadesMedida } from '../lib/compras'
import { exportarExcel } from '../lib/tableros'
import { Aviso, BotonAnular, Campo, Cargando, Modal, Pildora, TituloSeccion, useMensaje, useToast } from '../components/ui'
import { ChipsFiltro, Tarjeta } from '../components/TablaKardex'
import { ModalDespachoSoldadura, ModalDevolverSoldadura, ORIGEN_SOLD, PildoraOrigenSold, usePuedeSoldadura } from '../components/ot/SoldaduraOT'

type R = any
type Ventana = null | { t: 'articulo'; art?: R } | { t: 'ingreso'; art?: R } | { t: 'despacho'; art?: R } | { t: 'transferencia' } | { t: 'a_matriz'; art?: R } | { t: 'kardex'; art: R } | { t: 'devolver'; mov: R } | { t: 'anular'; mov: R }

export default function BodegaSoldadura() {
  const toast = useToast()
  const nav = useNavigate()
  const p = usePuedeSoldadura()
  const [saldos, setSaldos] = useState<R[] | null>(null)
  const [movs, setMovs] = useState<R[]>([])
  const [anterior, setAnterior] = useState<R[]>([])
  const [ver, setVer] = useState('saldos')
  const [buscar, setBuscar] = useState('')
  const [v, setV] = useState<Ventana>(null)
  const cargar = async () => {
    const [s, m, a] = await Promise.all([
      supabase.from('v_soldadura_saldos').select('*').order('nombre'),
      supabase.from('v_soldadura_movimientos').select('*').order('creado_en', { ascending: false }).limit(2000),
      supabase.from('v_bodega_soldadura').select('*').order('creado_en', { ascending: false }).limit(1000)])
    setSaldos((s.data || []) as R[]); setMovs((m.data || []) as R[]); setAnterior((a.data || []) as R[])
  }
  useEffect(() => { void cargar() }, [])
  if (!p.jefe && !p.lider && !p.opera && !p.bodegaMatriz) return <Aviso tipo="alerta">La bodega de soldadura es para el bodeguero de soldadura, bodega matriz, el líder de soldadura y los jefes.</Aviso>
  if (!saldos) return <Cargando />
  const q = norm(buscar)
  const visS = saldos.filter(s => (ver === 'saldos' ? Number(s.saldo) > 0 : ver === 'minimo' ? Number(s.minimo) > 0 && Number(s.saldo) < Number(s.minimo) : true) && (!q || norm(`${s.codigo} ${s.nombre} ${s.matriz_codigo || ''}`).includes(q)))
  const visM = movs.filter(m => !q || norm(`${m.codigo} ${m.articulo} ${m.ot_numero || ''} ${m.vehiculo || ''} ${m.observacion || ''} ${m.documento || ''}`).includes(q))
  const mes = hoyISO().slice(0, 7)
  const delMes = movs.filter(m => !m.anulado && String(m.fecha).startsWith(mes))
  const aOT = delMes.filter(m => m.origen === 'despacho_ot')
  const bajo = saldos.filter(s => !s.inhabilitado && Number(s.minimo) > 0 && Number(s.saldo) < Number(s.minimo)).length
  const valor = saldos.reduce((a, s) => a + Number(s.valor || 0), 0)
  const listo = async (m: string) => { toast(m); setV(null); await cargar() }
  const cerrar = () => setV(null)
  return (
    <section className="space-y-5">
      <TituloSeccion icono="fa-fire-burner" titulo="Bodega de soldadura" subtitulo="Kardex propio, aparte de bodega matriz: lo que bodega matriz transfiere entra aquí como ingreso; de aquí sale a las OT, a uso general o de vuelta a bodega matriz." />
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-2">
        <Tarjeta k="Artículos con saldo" v={saldos.filter(s => Number(s.saldo) > 0).length} s={`${saldos.length} artículos en el kardex de soldadura`} tono="azul" />
        <Tarjeta k="A las OT este mes" v={aOT.length} s={`${delMes.filter(m => m.origen === 'consumo').length} de uso general`} tono="alerta" />
        <Tarjeta k="Bajo el mínimo" v={bajo} s="pida compra o transferencia" tono={bajo ? 'mal' : 'ok'} />
        <Tarjeta k="Valor en bodega" v={p.verCostos ? fM(valor) : '—'} s="al costo promedio" />
      </div>
      <div className="flex flex-wrap gap-2">
        {(p.opera || p.jefe) && <button type="button" className="btn-rojo" data-nuevo-articulo-sold onClick={() => setV({ t: 'articulo' })}><i className="fa-solid fa-plus" />Nuevo artículo</button>}
        {(p.opera || p.jefe) && <button type="button" className="btn-gris" data-ingreso-sold onClick={() => setV({ t: 'ingreso' })}><i className="fa-solid fa-arrow-down" />Ingreso o ajuste</button>}
        {p.despacha && <button type="button" className="btn-gris" data-despacho-sold onClick={() => setV({ t: 'despacho' })}><i className="fa-solid fa-fire-flame-curved" />Despachar (OT o uso general)</button>}
        {p.bodegaMatriz && <button type="button" className="btn-gris" data-transferir-sold onClick={() => setV({ t: 'transferencia' })}><i className="fa-solid fa-right-left" />Transferir desde bodega matriz</button>}
        {(p.opera || p.bodegaMatriz || p.lider || p.jefe) && <button type="button" className="btn-gris" onClick={() => setV({ t: 'a_matriz' })}><i className="fa-solid fa-rotate-left" />Devolver a bodega matriz</button>}
        {(p.opera || p.jefe) && <button type="button" className="btn-gris" onClick={() => nav('/compras?nueva=soldadura')}><i className="fa-solid fa-cart-shopping" />Pedir compra</button>}
        <button type="button" className="btn-gris" onClick={() => exportarExcel(`bodega_soldadura_${hoyISO()}`, 'BODEGA DE SOLDADURA', hoyISO(), [], [
          { titulo: 'Saldos', cab: ['Código', 'Artículo', 'Tipo', 'Unidad', 'Código matriz', 'Entradas', 'Salidas', 'Saldo', 'Mínimo', ...(p.verCostos ? ['Costo', 'Valor'] : [])], num: [5, 6, 7, 8, 9, 10],
            filas: saldos.map(s => [s.codigo, s.nombre, s.tipo, s.unidad, s.matriz_codigo || '', Number(s.entradas), Number(s.salidas), Number(s.saldo), Number(s.minimo || 0), ...(p.verCostos ? [Number(s.costo || 0), Number(s.valor || 0)] : [])]) },
          { titulo: 'Movimientos', cab: ['Fecha', 'Movimiento', 'Código', 'Artículo', 'Entrada', 'Salida', 'OT', 'Unidad', 'Técnico', 'Documento', 'Observación', 'Anulado'], num: [4, 5],
            filas: movs.map(m => [fecha(m.fecha), (ORIGEN_SOLD[m.origen] || [m.origen])[0], m.codigo, m.articulo, Number(m.entrada), Number(m.salida), m.ot_numero || '', m.vehiculo || '', m.tecnico || '', m.documento || '', m.observacion || '', m.anulado ? 'SÍ' : '']) }])}><i className="fa-solid fa-file-excel" />Excel</button>
      </div>
      <div className="flex flex-wrap items-center gap-2">
        <ChipsFiltro opciones={[['saldos', 'Con saldo'], ['todos', 'Todos los artículos'], ['minimo', 'Bajo el mínimo'], ['movimientos', 'Movimientos'], ...(anterior.length ? [['anterior', 'Bodega anterior (historial)'] as [string, string]] : [])]} valor={ver} onChange={setVer} />
        <input className="campo-texto max-w-xs" aria-label="Buscar en bodega de soldadura" placeholder="Buscar artículo, OT o documento…" value={buscar} onChange={e => setBuscar(e.target.value)} />
      </div>
      {ver === 'anterior' ? (
        <div className="space-y-2"><Aviso>Movimientos de la bodega de soldadura anterior (antes del kardex propio). Su saldo pasó como «Saldo inicial» al kardex de soldadura. Solo consulta.</Aviso>
          <div className="tarjeta overflow-x-auto"><table className="w-full text-xs"><thead className="bg-slate-50 text-[10px] uppercase text-slate-500"><tr><th className="p-2 text-left">Fecha</th><th className="p-2 text-left">Tipo</th><th className="p-2 text-left">Artículo</th><th className="p-2 text-right">Cantidad</th><th className="p-2 text-left">OT</th></tr></thead>
            <tbody className="divide-y divide-slate-100">{anterior.filter(m => !q || norm(`${m.codigo} ${m.articulo} ${m.ot_numero || ''}`).includes(q)).map(m => <tr key={m.id} className={m.anulado ? 'text-slate-400 line-through' : ''}>
              <td className="p-2">{fecha(m.fecha)}</td><td className="p-2">{m.tipo}</td><td className="p-2"><b>{m.articulo}</b> <span className="text-slate-400">{m.codigo}</span></td><td className="p-2 text-right">{fN(m.cantidad)}</td><td className="p-2">{m.ot_numero || ''}</td></tr>)}</tbody></table></div></div>
      ) : ver !== 'movimientos' ? (
        <div className="tarjeta overflow-x-auto"><table className="w-full text-xs" data-saldos-soldadura>
          <thead className="bg-slate-50 text-[10px] uppercase text-slate-500"><tr><th className="p-2 text-left">Código</th><th className="p-2 text-left">Artículo</th><th className="p-2 text-right">Entradas</th><th className="p-2 text-right">Salidas</th><th className="p-2 text-right">Saldo</th><th className="p-2 text-right">Mínimo</th>{p.verCostos && <th className="p-2 text-right">Costo</th>}<th /></tr></thead>
          <tbody className="divide-y divide-slate-100">{visS.map(s => <tr key={s.id} data-articulo={s.codigo} className={s.inhabilitado ? 'text-slate-400' : ''}>
            <td className="p-2 font-mono">{s.codigo}{s.matriz_codigo && s.matriz_codigo !== s.codigo && <div className="text-[10px] text-slate-400">Matriz: {s.matriz_codigo}</div>}</td>
            <td className="p-2"><button type="button" className="font-bold text-left hover:underline" onClick={() => setV({ t: 'kardex', art: s })}>{s.nombre}</button> <span className="text-slate-400">{s.tipo} · {s.unidad}</span>{s.inhabilitado && <Pildora tipo="neutro">Inhabilitado</Pildora>}</td>
            <td className="p-2 text-right">{fN(s.entradas)}</td><td className="p-2 text-right">{fN(s.salidas)}</td>
            <td className={'p-2 text-right font-extrabold ' + (Number(s.minimo) > 0 && Number(s.saldo) < Number(s.minimo) ? 'text-industrial-red' : 'text-industrial-navy')} data-saldo-sold>{fN(s.saldo)}</td>
            <td className="p-2 text-right text-slate-500">{Number(s.minimo) > 0 ? fN(s.minimo) : ''}</td>
            {p.verCostos && <td className="p-2 text-right">{fM(s.costo || 0)}</td>}
            <td className="p-2 whitespace-nowrap space-x-1">
              <button type="button" className="btn-gris !py-0.5 !px-2" title="Kardex del artículo" onClick={() => setV({ t: 'kardex', art: s })}><i className="fa-solid fa-list" /></button>
              {(p.opera || p.jefe) && <button type="button" className="btn-gris !py-0.5 !px-2" title="Editar" onClick={() => setV({ t: 'articulo', art: s })}><i className="fa-solid fa-pen" /></button>}
              {Number(s.saldo) > 0 && p.despacha && !s.inhabilitado && <button type="button" className="btn-gris !py-0.5 !px-2" onClick={() => setV({ t: 'despacho', art: s })}>Despachar</button>}</td></tr>)}
            {!visS.length && <tr><td colSpan={8} className="p-4 text-center text-slate-400">{ver === 'minimo' ? 'Ningún artículo bajo el mínimo.' : 'Sin artículos. Cree uno con «Nuevo artículo» o pida una transferencia a bodega matriz.'}</td></tr>}</tbody></table></div>
      ) : <TablaMovs movs={visM} p={p} onDevolver={m => setV({ t: 'devolver', mov: m })} onAnular={m => setV({ t: 'anular', mov: m })} />}

      {v?.t === 'articulo' && <ModalArticulo art={v.art} onCerrar={cerrar} onListo={listo} />}
      {v?.t === 'ingreso' && <ModalIngreso saldos={saldos} onCerrar={cerrar} onListo={listo} />}
      {v?.t === 'despacho' && <ModalDespachoSoldadura inicial={v.art} onCerrar={cerrar} onListo={listo} />}
      {v?.t === 'transferencia' && <ModalTransferencia saldos={saldos} onCerrar={cerrar} onListo={listo} />}
      {v?.t === 'a_matriz' && <ModalAMatriz saldos={saldos} onCerrar={cerrar} onListo={listo} />}
      {v?.t === 'devolver' && <ModalDevolverSoldadura desp={v.mov} onCerrar={cerrar} onListo={listo} />}
      {v?.t === 'kardex' && <Modal titulo={`Kardex de soldadura · ${v.art.codigo} ${v.art.nombre}`} icono="fa-list" ancho="max-w-4xl" onCerrar={cerrar}>
        <KardexArticulo art={v.art} movs={movs.filter(m => m.articulo_id === v.art.id)} p={p} /></Modal>}
      {v?.t === 'anular' && <Modal titulo="Anular movimiento de soldadura" icono="fa-ban" onCerrar={cerrar}>
        <p><PildoraOrigenSold o={v.mov.origen} /> <b>{v.mov.articulo}</b> · {Number(v.mov.entrada) > 0 ? `entrada ${fN(v.mov.entrada)}` : `salida ${fN(v.mov.salida)}`} · {fecha(v.mov.fecha)}</p>
        {v.mov.movimiento_matriz_id && <Aviso>También se anula su movimiento en el kardex de bodega matriz.</Aviso>}
        <BotonAnular texto="Anular este movimiento" onAnular={async motivo => { try { await rpc('anular_movimiento_soldadura', { p_id: v.mov.id, p_motivo: motivo }); await listo('Movimiento anulado') } catch (e) { toast('No se pudo', (e as Error).message, 'alerta') } }} />
      </Modal>}
    </section>
  )
}

function TablaMovs({ movs, p, onDevolver, onAnular }: { movs: R[]; p: ReturnType<typeof usePuedeSoldadura>; onDevolver: (m: R) => void; onAnular: (m: R) => void }) {
  const puedeAnular = (m: R) => !m.anulado && !['compra', 'devolucion_proveedor', 'saldo_inicial'].includes(m.origen) &&
    (m.origen === 'transferencia' ? p.bodegaMatriz || p.opera || p.jefe : p.opera || p.jefe || (p.lider && ['despacho_ot', 'consumo', 'devolucion_ot'].includes(m.origen)))
  return (
    <div className="tarjeta overflow-x-auto"><table className="w-full text-xs" data-movimientos-soldadura>
      <thead className="bg-slate-50 text-[10px] uppercase text-slate-500"><tr><th className="p-2 text-left">Fecha</th><th className="p-2 text-left">Movimiento</th><th className="p-2 text-left">Artículo</th><th className="p-2 text-right">Entrada</th><th className="p-2 text-right">Salida</th><th className="p-2 text-left">OT / detalle</th><th className="p-2 text-left">Registró</th><th /></tr></thead>
      <tbody className="divide-y divide-slate-100">{movs.map(m => <tr key={m.id} data-mov-sold={m.origen} className={m.anulado ? 'text-slate-400 line-through' : ''}>
        <td className="p-2">{fecha(m.fecha)}</td><td className="p-2"><PildoraOrigenSold o={m.origen} /></td>
        <td className="p-2"><b>{m.articulo}</b> <span className="text-slate-400">{m.codigo}</span></td>
        <td className="p-2 text-right font-bold text-emerald-600">{Number(m.entrada) > 0 ? fN(m.entrada) : ''}</td><td className="p-2 text-right font-bold text-industrial-red">{Number(m.salida) > 0 ? fN(m.salida) : ''}</td>
        <td className="p-2">{m.ot_numero && <b>{m.ot_numero} · {m.vehiculo || 'sin unidad'}{m.trabajo ? ` · #${m.trabajo_linea} ${m.trabajo}` : ''}</b>}{m.tecnico && <div>{m.tecnico}</div>}
          {Number(m.devuelto) > 0 && <div className="text-emerald-600">Devuelto: {fN(m.devuelto)}</div>}
          {(m.documento || m.proveedor) && <div className="text-slate-500">{[m.proveedor, m.documento].filter(Boolean).join(' · ')}</div>}
          {m.observacion && <div className="text-slate-500">{m.observacion}</div>}{m.anulado && <div>Anulado: {m.anulado_motivo}</div>}</td>
        <td className="p-2 text-slate-500">{m.registrado_por}</td>
        <td className="p-2 whitespace-nowrap space-x-1">
          {!m.anulado && m.origen === 'despacho_ot' && p.despacha && Number(m.salida) > Number(m.devuelto || 0) && <button type="button" className="btn-gris !py-0.5 !px-2" onClick={() => onDevolver(m)}>Devolver</button>}
          {puedeAnular(m) && <button type="button" className="btn-gris !py-0.5 !px-2" title="Anular" data-anular-sold onClick={() => onAnular(m)}><i className="fa-solid fa-ban" /></button>}</td></tr>)}
        {!movs.length && <tr><td colSpan={8} className="p-4 text-center text-slate-400">Sin movimientos.</td></tr>}</tbody></table></div>
  )
}

function KardexArticulo({ art, movs, p }: { art: R; movs: R[]; p: ReturnType<typeof usePuedeSoldadura> }) {
  const filas = useMemo(() => {
    let s = 0
    return [...movs].filter(m => !m.anulado).sort((a, b) => String(a.fecha).localeCompare(String(b.fecha)) || String(a.creado_en).localeCompare(String(b.creado_en)))
      .map(m => { s += Number(m.entrada) - Number(m.salida); return { ...m, acumulado: s } })
  }, [movs])
  return <>
    <div className="flex flex-wrap gap-4 text-xs"><span>Saldo: <b>{fN(art.saldo)} {art.unidad}</b></span>{p.verCostos && <span>Costo promedio: <b>{fM(art.costo || 0)}</b></span>}{art.matriz_codigo && <span>En bodega matriz: <b>{art.matriz_codigo}</b></span>}</div>
    <div className="overflow-x-auto"><table className="w-full text-xs">
      <thead className="bg-slate-50 text-[10px] uppercase text-slate-500"><tr><th className="p-2 text-left">Fecha</th><th className="p-2 text-left">Movimiento</th><th className="p-2 text-right">Entrada</th><th className="p-2 text-right">Salida</th><th className="p-2 text-right">Saldo</th>{p.verCostos && <th className="p-2 text-right">Costo unit.</th>}<th className="p-2 text-left">Detalle</th></tr></thead>
      <tbody className="divide-y divide-slate-100">{filas.map(m => <tr key={m.id}>
        <td className="p-2">{fecha(m.fecha)}</td><td className="p-2"><PildoraOrigenSold o={m.origen} /></td>
        <td className="p-2 text-right">{Number(m.entrada) > 0 ? fN(m.entrada) : ''}</td><td className="p-2 text-right">{Number(m.salida) > 0 ? fN(m.salida) : ''}</td><td className="p-2 text-right font-bold">{fN(m.acumulado)}</td>
        {p.verCostos && <td className="p-2 text-right">{m.costo_unitario != null ? fM(m.costo_unitario) : ''}</td>}
        <td className="p-2 text-slate-500">{[m.ot_numero, m.vehiculo, m.tecnico, m.proveedor, m.documento, m.observacion].filter(Boolean).join(' · ')}</td></tr>)}
        {!filas.length && <tr><td colSpan={7} className="p-4 text-center text-slate-400">Sin movimientos.</td></tr>}</tbody></table></div>
  </>
}

function ModalArticulo({ art, onCerrar, onListo }: { art?: R; onCerrar: () => void; onListo: (m: string) => Promise<void> }) {
  const msg = useMensaje()
  const medidas = useUnidadesMedida()
  const [v, setV] = useState({ codigo: art?.codigo || '', nombre: art?.nombre || '', tipo: art?.tipo || 'INSUMO', unidad: art?.unidad || 'UND', minimo: art?.minimo ? String(art.minimo) : '' })
  const [ocupado, setOcupado] = useState(false)
  async function guardar() {
    setOcupado(true)
    try { await rpc('guardar_articulo_soldadura', { p: { id: art?.id || null, ...v, minimo: pNum(v.minimo) || 0, articulo_matriz_id: art?.articulo_matriz_id || null } }); await onListo(art ? 'Artículo actualizado' : `Artículo ${v.codigo.toUpperCase()} creado`) }
    catch (e) { msg.mal((e as Error).message) }
    setOcupado(false)
  }
  return (
    <Modal titulo={art ? `Editar ${art.codigo}` : 'Nuevo artículo de la bodega de soldadura'} icono="fa-box" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" data-guardar-articulo-sold disabled={ocupado} onClick={() => void guardar()}>Guardar</button></>}>
      <p className="text-slate-500">Código propio de la bodega de soldadura (no se cruza con los códigos de bodega matriz).</p>
      <div className="grid grid-cols-2 gap-3">
        <Campo etiqueta="Código"><input aria-label="Código" className="campo-texto uppercase" value={v.codigo} onChange={e => setV({ ...v, codigo: e.target.value })} /></Campo>
        <Campo etiqueta="Tipo"><select aria-label="Tipo" className="campo-texto" value={v.tipo} onChange={e => setV({ ...v, tipo: e.target.value })}><option value="INSUMO">Insumo</option><option value="REPUESTO">Repuesto</option><option value="HERRAMIENTA">Herramienta</option></select></Campo>
      </div>
      <Campo etiqueta="Nombre"><input aria-label="Nombre" className="campo-texto" value={v.nombre} onChange={e => setV({ ...v, nombre: e.target.value })} /></Campo>
      <div className="grid grid-cols-2 gap-3">
        <Campo etiqueta="Unidad"><select aria-label="Unidad" className="campo-texto" value={v.unidad} onChange={e => setV({ ...v, unidad: e.target.value })}>
          {medidas.map(m => <option key={m.k} value={m.k}>{m.n} ({m.k})</option>)}
          {!medidas.some(m => m.k === String(v.unidad).toUpperCase()) && <option value={v.unidad}>{v.unidad}</option>}</select></Campo>
        <Campo etiqueta="Mínimo (aviso para reponer)"><input aria-label="Mínimo" className="campo-texto" inputMode="decimal" value={v.minimo} onChange={e => setV({ ...v, minimo: e.target.value })} /></Campo>
      </div>
      {art && <div className="border-t border-slate-100 pt-3"><BotonAnular texto={art.inhabilitado ? 'Volver a habilitar' : 'Inhabilitar artículo'} ayuda={art.inhabilitado ? 'Motivo para habilitar' : 'Motivo para inhabilitar (obligatorio)'}
        onAnular={async m => { try { await rpc('inhabilitar_articulo_soldadura', { p_id: art.id, p_inhabilitar: !art.inhabilitado, p_motivo: m }); await onListo(art.inhabilitado ? 'Artículo habilitado' : 'Artículo inhabilitado') } catch (e) { msg.mal((e as Error).message) } }} /></div>}
      {msg.vista}
    </Modal>
  )
}

/** Buscador de artículos (escriba y elija): sirve para la lista de soldadura y la de bodega matriz. */
function BuscarArticulo({ fuente, valor, onElegir, etiqueta, cargando, soloConSaldo }: { fuente: R[]; valor: R | null; onElegir: (a: R | null) => void; etiqueta: string; cargando?: boolean; soloConSaldo?: boolean }) {
  const [b, setB] = useState('')
  const res = useMemo(() => { const q = norm(b); return q ? fuente.filter(a => norm(`${a.codigo} ${a.nombre}`).includes(q)).slice(0, 15) : [] }, [b, fuente])
  if (valor) return <div className="flex items-center gap-2 bg-slate-50 border border-slate-200 rounded-xl p-3 text-xs"><b className="flex-1">{valor.nombre} <span className="text-slate-400">{valor.codigo}</span></b>Saldo <b>{fN(valor.saldo)}</b>
    <button type="button" className="btn-gris !py-1" onClick={() => onElegir(null)}>Cambiar</button></div>
  return (
    <Campo etiqueta={etiqueta}>
      <input aria-label={etiqueta} className="campo-texto" autoFocus placeholder={cargando ? 'Cargando…' : 'Escriba código o nombre…'} value={b} onChange={e => setB(e.target.value)} />
      {res.length > 0 && <div className="border border-slate-200 rounded-xl mt-1 max-h-56 overflow-auto divide-y divide-slate-100">{res.map(a => (
        <button key={a.id} type="button" data-opcion-art={a.codigo} disabled={soloConSaldo && Number(a.saldo) <= 0} className="w-full text-left px-3 py-2 hover:bg-blue-50 flex gap-2 text-xs disabled:opacity-40" onClick={() => onElegir(a)}>
          <span className="flex-1"><b>{a.nombre}</b> <span className="text-slate-400">{a.codigo}</span></span><b>{fN(a.saldo)}</b></button>))}</div>}
    </Campo>
  )
}

function ModalIngreso({ saldos, onCerrar, onListo }: { saldos: R[]; onCerrar: () => void; onListo: (m: string) => Promise<void> }) {
  const msg = useMensaje()
  const [art, setArt] = useState<R | null>(null)
  const [v, setV] = useState({ tipo: 'ingreso', cantidad: '', costo_unitario: '', documento: '', observacion: '', fecha: hoyISO() })
  const [ocupado, setOcupado] = useState(false)
  async function guardar() {
    if (!art) { msg.mal('Elija el artículo.'); return }
    setOcupado(true)
    try { await rpc('ingresar_soldadura', { p: { articulo_id: art.id, ...v, cantidad: pNum(v.cantidad), costo_unitario: pNum(v.costo_unitario) } }); await onListo(`${art.nombre}: ${v.tipo === 'ingreso' ? 'ingreso registrado' : 'ajuste registrado'}`) }
    catch (e) { msg.mal((e as Error).message) }
    setOcupado(false)
  }
  return (
    <Modal titulo="Ingreso o ajuste en la bodega de soldadura" icono="fa-arrow-down" ancho="max-w-xl" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" data-guardar-ingreso-sold disabled={ocupado} onClick={() => void guardar()}>Guardar</button></>}>
      <Aviso>Lo comprado entra solo al recibir la compra en Compras, y lo de bodega matriz con la transferencia. Use esto para lo que llega por otro lado (reparado en taller, sobrante) o para cuadrar un conteo.</Aviso>
      <BuscarArticulo fuente={saldos.filter(s => !s.inhabilitado)} valor={art} onElegir={setArt} etiqueta="Artículo de soldadura" />
      <div className="grid grid-cols-3 gap-3">
        <Campo etiqueta="Tipo"><select aria-label="Tipo de movimiento" className="campo-texto" value={v.tipo} onChange={e => setV({ ...v, tipo: e.target.value })}><option value="ingreso">Ingreso</option><option value="ajuste_entrada">Ajuste: sobra</option><option value="ajuste_salida">Ajuste: falta</option></select></Campo>
        <Campo etiqueta="Cantidad"><input aria-label="Cantidad" className="campo-texto" inputMode="decimal" value={v.cantidad} onChange={e => setV({ ...v, cantidad: e.target.value })} /></Campo>
        <Campo etiqueta="Fecha"><input type="date" className="campo-texto" max={hoyISO()} value={v.fecha} onChange={e => setV({ ...v, fecha: e.target.value })} /></Campo>
      </div>
      {v.tipo !== 'ajuste_salida' && <div className="grid grid-cols-2 gap-3">
        <Campo etiqueta="Costo unitario (opcional)"><input aria-label="Costo unitario" className="campo-texto" inputMode="decimal" value={v.costo_unitario} onChange={e => setV({ ...v, costo_unitario: e.target.value })} /></Campo>
        <Campo etiqueta="Documento (opcional)"><input className="campo-texto" value={v.documento} onChange={e => setV({ ...v, documento: e.target.value })} /></Campo>
      </div>}
      <Campo etiqueta="¿De dónde viene o por qué se ajusta? (obligatorio)"><input aria-label="Observación" className="campo-texto" value={v.observacion} onChange={e => setV({ ...v, observacion: e.target.value })} /></Campo>
      {msg.vista}
    </Modal>
  )
}

function ModalTransferencia({ saldos, onCerrar, onListo }: { saldos: R[]; onCerrar: () => void; onListo: (m: string) => Promise<void> }) {
  const msg = useMensaje()
  const [principal, setPrincipal] = useState<SaldoArticulo[] | null>(null)
  const [art, setArt] = useState<R | null>(null)
  const [destino, setDestino] = useState('')
  const [v, setV] = useState({ cantidad: '1', observacion: '', fecha: hoyISO() })
  const [ocupado, setOcupado] = useState(false)
  useEffect(() => { leerSaldos().then(setPrincipal).catch(() => setPrincipal([])) }, [])
  const ligado = art ? saldos.find(s => s.articulo_matriz_id === art.id) : null
  async function guardar() {
    if (!art) { msg.mal('Elija el artículo de bodega matriz.'); return }
    const c = pNum(v.cantidad); if (!c || c <= 0) { msg.mal('La cantidad debe ser mayor a 0.'); return }
    if (c > Number(art.saldo)) { msg.mal(`En bodega matriz hay ${fN(art.saldo)}.`); return }
    setOcupado(true)
    try { await rpc('transferir_a_soldadura', { p: { articulo_id: art.id, cantidad: c, soldadura_articulo_id: ligado ? ligado.id : destino || null, observacion: v.observacion, fecha: v.fecha } }); await onListo(`${art.nombre}: transferido a la bodega de soldadura`) }
    catch (e) { msg.mal((e as Error).message) }
    setOcupado(false)
  }
  return (
    <Modal titulo="Transferir de bodega matriz a la bodega de soldadura" icono="fa-right-left" ancho="max-w-2xl" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" data-guardar-transferencia-sold disabled={ocupado} onClick={() => void guardar()}>Transferir</button></>}>
      <p className="text-slate-500">Sale del kardex de bodega matriz y entra como ingreso al kardex de soldadura, al costo de bodega matriz.</p>
      <BuscarArticulo fuente={(principal || []).map(a => ({ id: a.id, codigo: a.codigo, nombre: a.nombre, saldo: a.saldo }))} valor={art} onElegir={a => { setArt(a); setDestino('') }} etiqueta="Artículo de bodega matriz" cargando={!principal} soloConSaldo />
      {art && (ligado ? <Aviso tipo="ok">Entra a <b>{ligado.codigo} · {ligado.nombre}</b> de la bodega de soldadura.</Aviso> :
        <Campo etiqueta="¿A qué artículo de soldadura entra?"><select aria-label="Artículo de soldadura destino" className="campo-texto" value={destino} onChange={e => setDestino(e.target.value)}>
          <option value="">Crear uno nuevo con el mismo código ({art.codigo})</option>
          {saldos.filter(s => !s.articulo_matriz_id && !s.inhabilitado).map(s => <option key={s.id} value={s.id}>{s.codigo} · {s.nombre}</option>)}</select></Campo>)}
      <div className="grid grid-cols-2 gap-3">
        <Campo etiqueta="Cantidad"><input aria-label="Cantidad" className="campo-texto" inputMode="decimal" value={v.cantidad} onChange={e => setV({ ...v, cantidad: e.target.value })} /></Campo>
        <Campo etiqueta="Fecha"><input type="date" className="campo-texto" max={hoyISO()} value={v.fecha} onChange={e => setV({ ...v, fecha: e.target.value })} /></Campo>
      </div>
      <Campo etiqueta="Observación"><input className="campo-texto" value={v.observacion} onChange={e => setV({ ...v, observacion: e.target.value })} /></Campo>
      {msg.vista}
    </Modal>
  )
}

function ModalAMatriz({ saldos, onCerrar, onListo }: { saldos: R[]; onCerrar: () => void; onListo: (m: string) => Promise<void> }) {
  const msg = useMensaje()
  const [art, setArt] = useState<R | null>(null)
  const [v, setV] = useState({ cantidad: '1', observacion: '' })
  const [ocupado, setOcupado] = useState(false)
  async function guardar() {
    if (!art) { msg.mal('Elija el artículo.'); return }
    setOcupado(true)
    try { await rpc('devolver_soldadura_a_matriz', { p: { articulo_id: art.id, cantidad: pNum(v.cantidad), observacion: v.observacion } }); await onListo(`${art.nombre}: devuelto a bodega matriz`) }
    catch (e) { msg.mal((e as Error).message) }
    setOcupado(false)
  }
  return (
    <Modal titulo="Devolver de soldadura a bodega matriz" icono="fa-rotate-left" ancho="max-w-xl" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" disabled={ocupado} onClick={() => void guardar()}>Devolver</button></>}>
      <p className="text-slate-500">Solo los artículos que también existen en bodega matriz. Sale de soldadura y vuelve a entrar al kardex de bodega matriz.</p>
      <BuscarArticulo fuente={saldos.filter(s => s.articulo_matriz_id && Number(s.saldo) > 0)} valor={art} onElegir={setArt} etiqueta="Artículo de soldadura" soloConSaldo />
      <div className="grid grid-cols-2 gap-3">
        <Campo etiqueta="Cantidad"><input aria-label="Cantidad" className="campo-texto" inputMode="decimal" value={v.cantidad} onChange={e => setV({ ...v, cantidad: e.target.value })} /></Campo>
        <Campo etiqueta="Observación"><input className="campo-texto" value={v.observacion} onChange={e => setV({ ...v, observacion: e.target.value })} /></Campo>
      </div>
      {msg.vista}
    </Modal>
  )
}
