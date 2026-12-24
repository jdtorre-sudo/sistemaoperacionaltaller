/* eslint-disable @typescript-eslint/no-explicit-any */
// Compras, préstamo de herramientas y pérdida de insumos (pestañas del kardex).
import { useMemo, useState } from 'react'
import { supabase, ok } from '../../lib/supabase'
import { norm, pNumX, today } from '../../lib/motor'
import { fD, fN, guardarMovimiento } from '../../lib/inventario'
import { Aviso, BotonAnular, Campo, Modal, Pildora, useMensaje, useToast } from '../../components/ui'
import { ChipsFiltro, TablaKardex, type Col } from '../../components/TablaKardex'
import { HojaExcel, type ColHoja, type FilaHoja } from '../../components/HojaExcel'
import { useInventario } from '../Inventarios'

type R = any
interface Campo2 { k: string; h: string; t?: 'num' | 'date' | 'select' | 'area'; opciones?: string[]; lista?: string; ancho?: 1 | 2 | 3 }

/** Guarda una fila de hoja en su tabla (nuevo o actualización). */
async function guardarEn(tabla: string, id: string | undefined, datos: Record<string, unknown>) {
  const limpio = Object.fromEntries(Object.entries(datos).map(([k, v]) => [k, v === '' || v === undefined ? null : v]))
  if (id) { ok(await supabase.from(tabla).update(limpio).eq('id', id)); return id }
  const r = ok(await supabase.from(tabla).insert(limpio).select('id').single()) as { id: string }
  return r.id
}
const numOErr = (v: string | undefined, h: string) => { if (!v || !v.trim()) return null; const n = pNumX(v); if (n == null) throw new Error('Número no válido en ' + h); return n }
const distintos = (filas: R[], k: string, max = 400) => [...new Set(filas.map(r => r[k]).filter(Boolean))].sort().slice(0, max) as string[]

/** Formulario genérico de un registro, con anular (nada se borra). */
function FormRegistro({ titulo, tabla, campos, registro, onCerrar, onGuardado, extra }: {
  titulo: string; tabla: string; campos: Campo2[]; registro: R | null; onCerrar: () => void; onGuardado: () => Promise<void>; extra?: (v: R) => React.ReactNode
}) {
  const msg = useMensaje(); const toast = useToast()
  const [v, setV] = useState<R>(() => registro ? { ...registro } : Object.fromEntries(campos.filter(c => c.t === 'date').map(c => [c.k, today()])))
  const [ocupado, setOcupado] = useState(false)
  async function guardar() {
    setOcupado(true); msg.limpiar()
    try {
      const datos: R = {}; for (const c of campos) datos[c.k] = c.t === 'num' ? numOErr(v[c.k] == null ? '' : String(v[c.k]), c.h) : (v[c.k] ?? null)
      await guardarEn(tabla, registro?.id, datos); toast('Guardado'); await onGuardado(); onCerrar()
    } catch (e) { msg.mal((e as Error).message) } finally { setOcupado(false) }
  }
  return (
    <Modal titulo={(registro ? 'Editar ' : 'Nueva ') + titulo} icono="fa-pen-to-square" onCerrar={onCerrar} ancho="max-w-3xl"
      pie={<>
        {registro && <BotonAnular onAnular={async m => { ok(await supabase.from(tabla).update({ anulado: true, anulado_motivo: m }).eq('id', registro.id)); toast('Anulado'); await onGuardado(); onCerrar() }} />}
        <span className="flex-1" />{extra && extra(v)}
        <button type="button" className="btn-rojo" disabled={ocupado} onClick={() => void guardar()}><i className="fa-solid fa-floppy-disk" />Guardar</button>
      </>}>
      <div className="grid grid-cols-2 md:grid-cols-3 gap-3">
        {campos.map(c => (
          <div key={c.k} className={c.ancho === 3 ? 'col-span-2 md:col-span-3' : c.ancho === 2 ? 'col-span-2' : ''}>
            <Campo etiqueta={c.h}>
              {c.t === 'select' ? <select className="campo-texto" value={v[c.k] ?? ''} onChange={e => setV({ ...v, [c.k]: e.target.value })}><option value="" />{(c.opciones || []).map(o => <option key={o}>{o}</option>)}{v[c.k] && !(c.opciones || []).includes(v[c.k]) && <option>{v[c.k]}</option>}</select>
                : c.t === 'area' ? <textarea className="campo-texto" rows={2} value={v[c.k] ?? ''} onChange={e => setV({ ...v, [c.k]: e.target.value })} />
                  : <input className="campo-texto" type={c.t === 'date' ? 'date' : 'text'} inputMode={c.t === 'num' ? 'decimal' : undefined} list={c.lista} value={v[c.k] ?? ''} onChange={e => setV({ ...v, [c.k]: e.target.value })} />}
            </Campo>
          </div>
        ))}
      </div>
      {registro?.kardex_registro && <p className="text-[11px] text-slate-400">Registrado en el kardex por {registro.kardex_registro}{registro.id_kardex ? ` · ${registro.id_kardex}` : ''}</p>}
      {msg.vista}
    </Modal>
  )
}

// ================================================================== Compras
const dias = (r: R) => { if (!r.fecha_solicitud) return null; const a = new Date(r.fecha_solicitud), b = r.fecha_recibido ? new Date(r.fecha_recibido) : new Date(); return Math.round((b.getTime() - a.getTime()) / 864e5) }

export function Compras() {
  const { foto, recargarFoto } = useInventario()
  const [q, setQ] = useState(''); const [est, setEst] = useState('')
  const [form, setForm] = useState<R | null | undefined>(undefined)
  const [entrada, setEntrada] = useState<R | null>(null)
  if (!foto) return null
  const estados = foto.listas.estado_compra?.length ? foto.listas.estado_compra : ['Pendiente', 'Recibido', 'Anulada']
  const filas = foto.compras.filter(r => (!est || r.estado === est) && (!q || norm([r.rubro, r.destino, r.solicitante, r.proveedor1, r.proveedor2, r.proveedor3, r.observacion].join(' ')).includes(norm(q))))
    .sort((a, b) => (b.fecha_solicitud || '').localeCompare(a.fecha_solicitud || '') || (b.creado_en || '').localeCompare(a.creado_en || ''))
  const provs = [...new Set([...distintos(foto.compras, 'proveedor1'), ...distintos(foto.compras, 'proveedor2')])]
  const CAMPOS: Campo2[] = [
    { k: 'fecha_solicitud', h: 'Fecha solicitud', t: 'date' }, { k: 'rubro', h: 'Rubro', ancho: 2 }, { k: 'cantidad', h: 'Cantidad', t: 'num' }, { k: 'destino', h: 'DP', lista: 'dlDp' },
    { k: 'solicitante', h: 'Solicitante', lista: 'dlSol' }, { k: 'obs_bodega', h: 'Observación bodega' },
    { k: 'proveedor1', h: 'Prov 1', lista: 'dlPv' }, { k: 'precio1', h: 'Precio prov 1', t: 'num' }, { k: 'proveedor2', h: 'Prov 2', lista: 'dlPv' }, { k: 'precio2', h: 'Precio prov 2', t: 'num' },
    { k: 'proveedor3', h: 'Prov 3', lista: 'dlPv' }, { k: 'precio3', h: 'Precio prov 3', t: 'num' },
    { k: 'estado', h: 'Status', t: 'select', opciones: estados }, { k: 'fecha_recibido', h: 'Fecha recibido', t: 'date' }, { k: 'observacion', h: 'Observaciones', ancho: 2 },
    { k: 'costo_aprox', h: 'Costo aprox', t: 'num' }, { k: 'gasto_aprox', h: 'Gasto aprox', t: 'num' }
  ]
  const hojaCols: ColHoja<FilaHoja>[] = [
    { k: 'fecha_solicitud', h: 'Fecha solicitud', t: 'date', w: 128 }, { k: 'rubro', h: 'Rubro', w: 240 }, { k: 'cantidad', h: 'Cantidad', t: 'num', w: 70 }, { k: 'destino', h: 'DP', w: 80, lista: 'dlDp' },
    { k: 'solicitante', h: 'Solicitante', w: 130, lista: 'dlSol' }, { k: 'obs_bodega', h: 'Observación bodega', w: 120 },
    { k: 'proveedor1', h: 'Prov 1', w: 110, lista: 'dlPv' }, { k: 'precio1', h: 'Precio prov 1', t: 'num', w: 80 }, { k: 'proveedor2', h: 'Prov 2', w: 110, lista: 'dlPv' }, { k: 'precio2', h: 'Precio prov 2', t: 'num', w: 80 },
    { k: 'proveedor3', h: 'Prov 3', w: 110, lista: 'dlPv' }, { k: 'precio3', h: 'Precio prov 3', t: 'num', w: 80 },
    { k: 'estado', h: 'Status', t: 'select', opciones: estados }, { k: 'fecha_recibido', h: 'Fecha recibido', t: 'date', w: 128 }, { k: 'observacion', h: 'Observaciones', w: 180 },
    { k: 'dias', h: 'Días', ro: r => { const d = dias({ fecha_solicitud: r.fecha_solicitud, fecha_recibido: r.fecha_recibido }); return d == null ? '' : fN(d, 0) } },
    { k: 'costo_aprox', h: 'Costo aprox', t: 'num', w: 80 }, { k: 'gasto_aprox', h: 'Gasto aprox', t: 'num', w: 80 }
  ]
  const cols: Col<R>[] = [
    { k: 'fecha_solicitud', h: 'Fecha solicitud', fecha: true }, { k: 'rubro', h: 'Rubro', cls: 'min-w-[220px]' }, { k: 'cantidad', h: 'Cantidad', num: true }, { k: 'destino', h: 'DP' },
    { k: 'solicitante', h: 'Solicitante' }, { k: 'obs_bodega', h: 'Observación bodega' }, { k: 'proveedor1', h: 'Prov 1' }, { k: 'precio1', h: 'Precio prov 1', dinero: true, v: r => Number(r.precio1) || null },
    { k: 'proveedor2', h: 'Prov 2' }, { k: 'precio2', h: 'Precio prov 2', dinero: true, v: r => Number(r.precio2) || null }, { k: 'proveedor3', h: 'Prov 3' }, { k: 'precio3', h: 'Precio prov 3', dinero: true, v: r => Number(r.precio3) || null },
    { k: 'estado', h: 'Status', render: r => <Pildora tipo={r.estado === 'Recibido' ? 'ok' : r.estado === 'Anulada' ? 'neutro' : 'alerta'}>{r.estado}</Pildora> },
    { k: 'fecha_recibido', h: 'Fecha recibido', fecha: true }, { k: 'observacion', h: 'Observaciones', cls: 'min-w-[160px]' }, { k: 'dias', h: 'Días desde solicitud', num: true, dec: 0, v: dias },
    { k: 'costo_aprox', h: 'Costo aprox', dinero: true }, { k: 'gasto_aprox', h: 'Gasto aprox', dinero: true }
  ]
  return (
    <div className="space-y-4">
      <Aviso tipo="info">Este es el registro de compras que venía del kardex. Las compras nuevas se hacen en el módulo <b>Compras</b> (menú): con cotizaciones, aprobación, OC de Alpwin y recepción que entra sola al kardex.</Aviso>
      <div className="flex flex-wrap items-center gap-2 justify-between">
        <h3 className="font-extrabold text-industrial-navy">Compras</h3>
        <button type="button" className="btn-gris" onClick={() => setForm(null)}><i className="fa-solid fa-plus" />Con formulario</button>
      </div>
      <datalist id="dlDp">{distintos(foto.compras, 'destino', 300).map(x => <option key={x} value={x} />)}</datalist>
      <datalist id="dlSol">{distintos(foto.compras, 'solicitante', 200).map(x => <option key={x} value={x} />)}</datalist>
      <datalist id="dlPv">{provs.map(x => <option key={x} value={x} />)}</datalist>
      <HojaExcel id="compras" cols={hojaCols} blank={u => ({ fecha_solicitud: u?.fecha_solicitud || today(), estado: 'Pendiente' })}
        vacia={r => !['rubro', 'cantidad', 'destino', 'solicitante', 'obs_bodega', 'proveedor1', 'precio1', 'proveedor2', 'precio2', 'proveedor3', 'precio3', 'observacion', 'costo_aprox', 'gasto_aprox'].some(k => r[k])}
        guardar={async r => {
          if (!r.rubro?.trim()) throw new Error('Falta rubro')
          const d: R = {}; for (const c of CAMPOS) d[c.k] = c.t === 'num' ? numOErr(r[c.k], c.h) : (r[c.k]?.trim() || null)
          d.estado ||= 'Pendiente'; return guardarEn('compras', r._id, d)
        }} onGuardado={() => void recargarFoto(['compras'])} />
      <div className="flex flex-wrap items-center gap-2">
        <input className="campo-texto max-w-xs" placeholder="Buscar rubro, DP, solicitante, proveedor…" value={q} onChange={e => setQ(e.target.value)} />
        <ChipsFiltro opciones={[['', 'Todas'], ...estados.map(s => [s, s] as [string, string])]} valor={est} onChange={setEst} />
        <span className="text-xs text-slate-500 ml-auto">{fN(filas.length, 0)} solicitudes</span>
      </div>
      <TablaKardex cols={cols} filas={filas} onClic={r => setForm(r)} />
      {form !== undefined && <FormRegistro titulo="solicitud de compra" tabla="compras" campos={CAMPOS} registro={form} onCerrar={() => setForm(undefined)} onGuardado={recargarFoto}
        extra={v => <button type="button" className="btn-verde" onClick={() => setEntrada(v)}><i className="fa-solid fa-arrow-down" />Registrar entrada a bodega</button>} />}
      {entrada && <EntradaCompra compra={entrada} onCerrar={() => { setEntrada(null); setForm(undefined) }} />}
    </div>
  )
}

/** Desde una compra: marca recibido y registra la entrada en el kardex. */
function EntradaCompra({ compra, onCerrar }: { compra: R; onCerrar: () => void }) {
  const { foto, recargarFoto, recargar } = useInventario()
  const toast = useToast(); const msg = useMensaje()
  const mejor = [[compra.proveedor1, compra.precio1], [compra.proveedor2, compra.precio2], [compra.proveedor3, compra.precio3]].filter(x => x[0] && Number(x[1])).sort((a, b) => Number(a[1]) - Number(b[1]))[0]
  const [art, setArt] = useState<R | null>(() => foto?.byName.get(norm(compra.rubro)) || null)
  const [q, setQ] = useState(art ? '' : compra.rubro || '')
  const [cant, setCant] = useState(String(compra.cantidad ?? '')); const [prov, setProv] = useState(mejor?.[0] || ''); const [fecha, setFecha] = useState(compra.fecha_recibido || today())
  const res = useMemo(() => !foto || art || !q.trim() ? [] : [...foto.items.values()].filter(i => norm(`${i.cod || ''} ${i.art}`).includes(norm(q))).slice(0, 15), [foto, q, art])
  async function guardar() {
    try {
      if (!art) throw new Error('Elija el artículo.'); const c = pNumX(cant); if (!c || c <= 0) throw new Error('Cantidad no válida.')
      if (compra.id) ok(await supabase.from('compras').update({ estado: 'Recibido', fecha_recibido: compra.fecha_recibido || fecha }).eq('id', compra.id))
      await guardarMovimiento(null, { fecha, articulo_id: art.id, entrada: c, salida: 0, proveedor: prov, observacion: 'Compra: ' + compra.rubro + (compra.destino ? ' · ' + compra.destino : '') })
      toast('Entrada registrada', `${fN(c)} × ${art.art}`); await recargarFoto(['compras']); await recargar(); onCerrar()
    } catch (e) { msg.mal((e as Error).message) }
  }
  return (
    <Modal titulo="Registrar entrada a bodega" icono="fa-arrow-down" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-verde" onClick={() => void guardar()}>Registrar entrada</button></>}>
      <p className="text-slate-600">Compra: <b>{compra.rubro}</b>. La solicitud queda como <b>Recibido</b>.</p>
      {art ? <div className="flex items-center gap-2"><b className="flex-1">{art.art} <span className="text-slate-400">{art.cod}</span></b><button type="button" className="btn-gris" onClick={() => setArt(null)}>Cambiar</button></div> : (
        <Campo etiqueta="Artículo del kardex"><input className="campo-texto" value={q} onChange={e => setQ(e.target.value)} />
          <div className="divide-y divide-slate-100 max-h-48 overflow-auto">{res.map(i => <button key={i.id} type="button" className="w-full text-left px-2 py-1.5 hover:bg-blue-50" onClick={() => setArt(i)}><b>{i.art}</b> <span className="text-slate-400">{i.cod}</span></button>)}</div></Campo>)}
      <div className="grid grid-cols-3 gap-3">
        <Campo etiqueta="Cantidad"><input className="campo-texto" inputMode="decimal" value={cant} onChange={e => setCant(e.target.value)} /></Campo>
        <Campo etiqueta="Proveedor"><input className="campo-texto" value={prov} onChange={e => setProv(e.target.value)} /></Campo>
        <Campo etiqueta="Fecha"><input type="date" className="campo-texto" value={fecha} onChange={e => setFecha(e.target.value)} /></Campo>
      </div>
      {msg.vista}
    </Modal>
  )
}

// ================================================================== Herramientas
export function Herramientas() {
  const { foto, recargarFoto } = useInventario()
  const toast = useToast()
  const [q, setQ] = useState(''); const [est, setEst] = useState('PENDIENTE')
  const [form, setForm] = useState<R | null | undefined>(undefined)
  if (!foto) return null
  const estados = foto.listas.estado_herramienta?.length ? foto.listas.estado_herramienta : ['PENDIENTE', 'RECIBIDO']
  const filas = foto.herr.filter(r => (!est || r.estado === est) && (!q || norm([r.herramienta, r.tecnico, r.comentario].join(' ')).includes(norm(q))))
    .sort((a, b) => (b.fecha || '').localeCompare(a.fecha || '') || (b.creado_en || '').localeCompare(a.creado_en || ''))
  const CAMPOS: Campo2[] = [{ k: 'fecha', h: 'Fecha', t: 'date' }, { k: 'herramienta', h: 'Herramienta prestada', ancho: 2, lista: 'dlHerr' }, { k: 'tecnico', h: 'Técnico', lista: 'dlTec' },
    { k: 'estado', h: 'Estado', t: 'select', opciones: estados }, { k: 'comentario', h: 'Comentario', ancho: 3 }]
  const recibido = async (r: R) => {
    ok(await supabase.from('herramientas_prestamos').update({ estado: 'RECIBIDO', comentario: (r.comentario ? r.comentario + ' · ' : '') + 'Devuelto ' + fD(today()) }).eq('id', r.id))
    toast('Marcado como recibido', r.herramienta); await recargarFoto(['herr'])
  }
  const cols: Col<R>[] = [
    { k: 'fecha', h: 'Fecha', fecha: true }, { k: 'herramienta', h: 'Herramienta prestada', cls: 'min-w-[220px]' }, { k: 'tecnico', h: 'Técnico' },
    { k: 'estado', h: 'Estado', render: r => <Pildora tipo={r.estado === 'RECIBIDO' ? 'ok' : 'alerta'}>{r.estado}</Pildora> }, { k: 'comentario', h: 'Comentario', cls: 'min-w-[200px]' },
    { k: 'dev', h: '', render: r => r.estado !== 'RECIBIDO' ? <button type="button" className="btn-gris !py-1" onClick={e => { e.stopPropagation(); void recibido(r) }}>Marcar recibido</button> : '' }
  ]
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center gap-2 justify-between">
        <h3 className="font-extrabold text-industrial-navy">Herramientas — préstamos a técnicos</h3>
        <button type="button" className="btn-gris" onClick={() => setForm(null)}><i className="fa-solid fa-plus" />Con formulario</button>
      </div>
      <datalist id="dlHerr">{distintos(foto.herr, 'herramienta', 400).map(x => <option key={x} value={x} />)}</datalist>
      <datalist id="dlTec">{distintos(foto.herr, 'tecnico', 150).map(x => <option key={x} value={x} />)}</datalist>
      <HojaExcel id="herr" cols={[{ k: 'fecha', h: 'Fecha', t: 'date', w: 128 }, { k: 'herramienta', h: 'Herramienta prestada', w: 240, lista: 'dlHerr' }, { k: 'tecnico', h: 'Técnico', w: 140, lista: 'dlTec' },
        { k: 'estado', h: 'Estado', t: 'select', opciones: estados }, { k: 'comentario', h: 'Comentario', w: 260 }]}
        blank={u => ({ fecha: u?.fecha || today(), estado: 'PENDIENTE' })} vacia={r => !(r.herramienta || r.tecnico || r.comentario)}
        guardar={async r => {
          if (!r.herramienta?.trim()) throw new Error('Falta herramienta'); if (!r.tecnico?.trim()) throw new Error('Falta técnico')
          return guardarEn('herramientas_prestamos', r._id, { fecha: r.fecha || today(), herramienta: r.herramienta.trim(), tecnico: r.tecnico.trim(), estado: r.estado || 'PENDIENTE', comentario: r.comentario?.trim() })
        }} onGuardado={() => void recargarFoto(['herr'])} />
      <div className="flex flex-wrap items-center gap-2">
        <input className="campo-texto max-w-xs" placeholder="Buscar herramienta o técnico…" value={q} onChange={e => setQ(e.target.value)} />
        <ChipsFiltro opciones={[['PENDIENTE', 'Pendientes'], ['RECIBIDO', 'Recibidos'], ['', 'Todos']]} valor={est} onChange={setEst} />
        <span className="text-xs text-slate-500 ml-auto">{fN(filas.length, 0)} préstamos</span>
      </div>
      <TablaKardex cols={cols} filas={filas} onClic={r => setForm(r)} />
      {form !== undefined && <FormRegistro titulo="préstamo de herramienta" tabla="herramientas_prestamos" campos={CAMPOS} registro={form} onCerrar={() => setForm(undefined)} onGuardado={recargarFoto} />}
    </div>
  )
}

// ================================================================== Pérdida de insumos
export function Perdidas() {
  const { foto, recargarFoto } = useInventario()
  const [q, setQ] = useState('')
  const [form, setForm] = useState<R | null | undefined>(undefined)
  if (!foto) return null
  const filas = foto.perdidas.filter(r => !q || norm([r.unidad, r.solicitante, r.chofer, r.insumo, r.coordinador].join(' ')).includes(norm(q))).sort((a, b) => (b.fecha || '').localeCompare(a.fecha || ''))
  const CAMPOS: Campo2[] = [{ k: 'fecha', h: 'Fecha', t: 'date' }, { k: 'unidad', h: 'Unidad' }, { k: 'solicitante', h: 'Solicitante' }, { k: 'chofer', h: 'Chofer' },
    { k: 'acta', h: 'Acta', t: 'select', opciones: ['SI', 'NO'] }, { k: 'correo', h: 'Correo descuento', ancho: 2 }, { k: 'insumo', h: 'Insumo', ancho: 2 }, { k: 'coordinador', h: 'Nombre coordinador' }]
  const cols: Col<R>[] = [{ k: 'fecha', h: 'Fecha', fecha: true }, { k: 'unidad', h: 'Unidad' }, { k: 'solicitante', h: 'Solicitante' }, { k: 'chofer', h: 'Chofer' }, { k: 'acta', h: 'Acta' },
    { k: 'correo', h: 'Correo dscto', cls: 'min-w-[180px]' }, { k: 'insumo', h: 'Insumo', cls: 'min-w-[200px]' }, { k: 'coordinador', h: 'Nombre coordinador' }]
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center gap-2 justify-between">
        <h3 className="font-extrabold text-industrial-navy">Registro de pérdida de insumos</h3>
        <button type="button" className="btn-gris" onClick={() => setForm(null)}><i className="fa-solid fa-plus" />Con formulario</button>
      </div>
      <HojaExcel id="perdidas" cols={[{ k: 'fecha', h: 'Fecha', t: 'date', w: 128 }, { k: 'unidad', h: 'Unidad', w: 90 }, { k: 'solicitante', h: 'Solicitante', w: 180 }, { k: 'chofer', h: 'Chofer', w: 170 },
        { k: 'acta', h: 'Acta', t: 'select', opciones: ['SI', 'NO'] }, { k: 'correo', h: 'Correo dscto', w: 200 }, { k: 'insumo', h: 'Insumo', w: 240 }, { k: 'coordinador', h: 'Nombre coordinador', w: 160 }]}
        blank={u => ({ fecha: u?.fecha || today() })} vacia={r => !['unidad', 'solicitante', 'chofer', 'acta', 'correo', 'insumo', 'coordinador'].some(k => r[k])}
        guardar={async r => {
          if (!r.insumo?.trim()) throw new Error('Falta insumo')
          return guardarEn('perdidas_insumos', r._id, { fecha: r.fecha || today(), unidad: r.unidad, solicitante: r.solicitante, chofer: r.chofer, acta: r.acta, correo: r.correo, insumo: r.insumo.trim(), coordinador: r.coordinador })
        }} onGuardado={() => void recargarFoto(['perdidas'])} />
      <input className="campo-texto max-w-xs" placeholder="Buscar unidad, chofer, insumo…" value={q} onChange={e => setQ(e.target.value)} />
      <TablaKardex cols={cols} filas={filas} onClic={r => setForm(r)} />
      {form !== undefined && <FormRegistro titulo="pérdida de insumo" tabla="perdidas_insumos" campos={CAMPOS} registro={form} onCerrar={() => setForm(undefined)} onGuardado={recargarFoto} />}
    </div>
  )
}
