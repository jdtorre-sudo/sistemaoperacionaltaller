/* eslint-disable @typescript-eslint/no-explicit-any */
// Hoja de conteo: conteo a ciegas, envío a aprobación y aprobación con clave (como el kardex).
import { useMemo, useState } from 'react'
import { supabase, mensajeError } from '../../lib/supabase'
import { useSesion } from '../../lib/sesion'
import { addDays, r2, saldos, sal0, today, tomaStats } from '../../lib/motor'
import { fD, fM, fN, norm, pNum } from '../../lib/inventario'
import { Aviso, Campo, Modal, Pildora, useMensaje, useToast } from '../../components/ui'
import { ChipsFiltro, PildoraTipo, TablaKardex, Tarjeta, type Col } from '../../components/TablaKardex'
import { PedirClave } from '../../components/KardexComunes'
import { useInventario } from '../Inventarios'

type R = any
const tonoEstado = (e: string) => (({ 'EN CONTEO': 'info', 'POR APROBAR': 'alerta', 'APROBADO': 'ok', 'ANULADO': 'neutro' } as const)[e as 'APROBADO'] || 'neutro')
const rpc = async (fn: string, args: Record<string, unknown>) => { const r = await supabase.rpc(fn, args); if (r.error) throw new Error(mensajeError(r.error)); return r.data }

export default function Conteos() {
  const { foto } = useInventario()
  const [ver, setVer] = useState<string | null>(null)
  const [nuevo, setNuevo] = useState(false)
  if (!foto) return null
  const t = ver ? foto.tomas.find(x => x.id === ver) : null
  if (t) return <HojaConteo toma={t} onVolver={() => setVer(null)} />
  const filas = foto.tomas.map(x => ({ ...x, ...tomaStats(foto, x) })).sort((a, b) => (b.fecha || '').localeCompare(a.fecha || '') || (b.creado_en || '').localeCompare(a.creado_en || ''))
  const cols: Col<R>[] = [
    { k: 'fecha', h: 'Fecha', fecha: true }, { k: 'nombre', h: 'Conteo', cls: 'min-w-[200px]' }, { k: 'responsable', h: 'Responsable' },
    { k: 'estado', h: 'Estado', render: r => <Pildora tipo={tonoEstado(r.estado)}>{r.estado}</Pildora> },
    { k: 'n', h: 'Artículos', num: true }, { k: 'cont', h: 'Contados', num: true }, { k: 'dif', h: 'Con diferencia', num: true, render: r => r.dif ? <b className="text-industrial-red">{r.dif}</b> : '0' },
    { k: 'val', h: 'Valor diferencia (contables)', dinero: true }, { k: 'aprobado_por', h: 'Aprobó' }
  ]
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-start gap-2 justify-between">
        <div>
          <h3 className="font-extrabold text-industrial-navy">Hoja de conteo</h3>
          <p className="text-xs text-slate-500 max-w-4xl">Así se actualizan los saldos sin que cualquiera pueda cambiarlos: (1) se crea un conteo con los artículos a contar, (2) bodega registra lo que cuenta —por defecto <b>a ciegas</b>, sin ver el saldo del kardex—, (3) quien tenga la <b>clave de aprobación</b> revisa las diferencias y aprueba. Solo entonces se generan los ajustes y cambian los saldos. Todo queda registrado: quién contó, quién aprobó y cuándo.</p>
        </div>
        <button type="button" className="btn-rojo" onClick={() => setNuevo(true)}><i className="fa-solid fa-plus" />Nuevo conteo</button>
      </div>
      <TablaKardex cols={cols} filas={filas} onClic={r => setVer(r.id)} vacio="Todavía no hay conteos." />
      {nuevo && <NuevoConteo onCerrar={() => setNuevo(false)} onCreado={id => { setNuevo(false); setVer(id) }} />}
    </div>
  )
}

function NuevoConteo({ onCerrar, onCreado }: { onCerrar: () => void; onCreado: (id: string) => void }) {
  const { foto, recargarFoto } = useInventario()
  const { perfil } = useSesion()
  const msg = useMensaje()
  const [nombre, setNombre] = useState(`Conteo ${fD(today())}`); const [fecha, setFecha] = useState(today()); const [resp, setResp] = useState(perfil?.nombre_completo || '')
  const [sel, setSel] = useState('mov30'); const [n, setN] = useState('30'); const [ciego, setCiego] = useState(true); const [ocupado, setOcupado] = useState(false)
  const lista = useMemo(() => {
    if (!foto) return []
    const S = saldos(foto), items = [...foto.items.values()], hace = (d: number) => addDays(today(), -d)
    const movDesde = (f: string) => { const s = new Set<string>(); for (const m of foto.movs) if (m.fecha >= f && !m.ajuste && !m.ajusteMes) s.add(m.itemId); return s }
    if (sel === 'mov30' || sel === 'mov7') { const s = movDesde(hace(sel === 'mov7' ? 7 : 30)); return items.filter(i => i.tipo === 'CONTABLE' && s.has(i.id)) }
    if (sel === 'cont') return items.filter(i => i.tipo === 'CONTABLE')
    if (sel === 'contStock') return items.filter(i => i.tipo === 'CONTABLE' && (S.get(i.id) || sal0).saldo !== 0)
    if (sel === 'neg') return items.filter(i => (S.get(i.id) || sal0).saldo < 0)
    if (sel === 'extra') { const s = movDesde(hace(30)); return items.filter(i => i.tipo !== 'CONTABLE' && s.has(i.id)) }
    if (sel === 'rand') { const c = items.filter(i => i.tipo === 'CONTABLE'); for (let i = c.length - 1; i > 0; i--) { const j = Math.floor(Math.random() * (i + 1));[c[i], c[j]] = [c[j], c[i]] } return c.slice(0, pNum(n) || 30) }
    return []
  }, [foto, sel, n])
  async function crear() {
    setOcupado(true)
    try {
      const id = await rpc('crear_toma', { p: { nombre, fecha, responsable: resp, ciego, articulos: lista.map(i => i.id) } }) as string
      await recargarFoto(); onCreado(id)
    } catch (e) { msg.mal((e as Error).message) } finally { setOcupado(false) }
  }
  return (
    <Modal titulo="Nuevo conteo" icono="fa-clipboard-check" onCerrar={onCerrar} ancho="max-w-xl"
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" disabled={ocupado} onClick={() => void crear()}>Crear conteo</button></>}>
      <div className="grid grid-cols-2 gap-3">
        <div className="col-span-2"><Campo etiqueta="Nombre del conteo"><input className="campo-texto" value={nombre} onChange={e => setNombre(e.target.value)} /></Campo></div>
        <Campo etiqueta="Fecha"><input type="date" className="campo-texto" value={fecha} onChange={e => setFecha(e.target.value)} /></Campo>
        <Campo etiqueta="Responsable"><input className="campo-texto" value={resp} onChange={e => setResp(e.target.value)} /></Campo>
        <div className="col-span-2"><Campo etiqueta="¿Qué artículos contar?">
          <select className="campo-texto" value={sel} onChange={e => setSel(e.target.value)}>
            <option value="mov30">Contables con movimiento en los últimos 30 días</option><option value="mov7">Contables con movimiento en los últimos 7 días</option>
            <option value="cont">Todos los contables</option><option value="contStock">Contables con saldo distinto de 0</option>
            <option value="neg">Artículos con saldo negativo</option><option value="rand">Muestra aleatoria de contables (conteo cíclico)</option>
            <option value="extra">Todos los extracontables con movimiento en 30 días</option><option value="manual">Elegir uno por uno</option>
          </select>
        </Campo></div>
        {sel === 'rand' && <Campo etiqueta="Cantidad de artículos"><input className="campo-texto" value={n} onChange={e => setN(e.target.value)} /></Campo>}
      </div>
      <label className="flex items-center gap-2 text-xs"><input type="checkbox" checked={ciego} onChange={e => setCiego(e.target.checked)} /> Conteo a ciegas: quien cuenta no ve el saldo del kardex (recomendado)</label>
      <p className="text-xs text-slate-500">{sel === 'manual' ? 'Se crea vacío y se agregan artículos con el buscador.' : `${fN(lista.length, 0)} artículos en este conteo.`}</p>
      {msg.vista}
    </Modal>
  )
}

function HojaConteo({ toma, onVolver }: { toma: R; onVolver: () => void }) {
  const { foto, recargarFoto, recargar } = useInventario()
  const toast = useToast()
  const msg = useMensaje()
  const [q, setQ] = useState(''); const [f, setF] = useState('')
  const [rech, setRech] = useState<Set<string>>(new Set())
  const [pedir, setPedir] = useState(false)
  const [agregar, setAgregar] = useState(false)
  const [valores, setValores] = useState<Record<string, string>>({})
  if (!foto) return null
  const editable = toma.estado === 'EN CONTEO', aprob = toma.estado === 'POR APROBAR'
  const ver = !toma.ciego || !editable
  const S = saldos(foto)
  let L = foto.tomaLineas.filter(l => l.toma_id === toma.id).map(l => {
    const it = foto.items.get(l.articulo_id) || {}
    const calc = l.calculado != null ? Number(l.calculado) : (S.get(l.articulo_id) || sal0).saldo
    const fis = l.fisico == null ? null : Number(l.fisico)
    const dif = fis != null ? r2(fis - calc) : null
    return { ...l, id: l.id, cod: it.cod, art: it.art, tipo: it.tipo, calcV: calc, fis, dif, valor: dif != null ? dif * (it.tipo === 'CONTABLE' ? (it.costo || 0) : 0) : null }
  })
  L = L.filter(r => (f !== 'pend' || r.fis == null) && (f !== 'dif' || (r.dif != null && r.dif !== 0)) && (!q || norm(`${r.cod || ''} ${r.art}`).includes(norm(q))))
    .sort((a, b) => String(a.art).localeCompare(String(b.art)))
  const s = tomaStats(foto, toma)

  async function guardarLinea(l: R, fisTxt: string, obs: string) {
    const v = fisTxt.trim() === '' ? null : pNum(fisTxt)
    if (fisTxt.trim() !== '' && v == null) { toast('Número no válido', undefined, 'alerta'); return }
    try { await rpc('registrar_conteo_toma', { p_linea: l.id, p_fisico: v, p_obs: obs }); await recargarFoto() } catch (e) { toast('No se guardó', (e as Error).message, 'alerta') }
  }
  async function accion(estado: string, confirmar?: string) {
    if (confirmar && !window.confirm(confirmar)) return
    try { await rpc('cambiar_estado_toma', { p_toma: toma.id, p_estado: estado }); await recargarFoto(); toast('Conteo actualizado', estado) } catch (e) { msg.mal((e as Error).message) }
  }
  const cols: Col<R>[] = [
    { k: 'cod', h: 'Código' }, { k: 'art', h: 'Artículo', cls: 'min-w-[220px]' }, { k: 'tipo', h: 'Tipo', render: r => <PildoraTipo tipo={r.tipo} /> },
    ...(ver ? [{ k: 'calcV', h: 'Saldo kardex al contar', num: true }] as Col<R>[] : []),
    { k: 'fis', h: 'Conteo físico', num: true, render: r => editable
      ? <input data-fis={r.id} className="w-24 border border-slate-200 rounded-md px-1.5 py-1 text-right" inputMode="decimal" defaultValue={r.fis ?? ''}
          onChange={e => setValores(v => ({ ...v, [r.id]: e.target.value }))}
          onBlur={e => { const nv = e.target.value; if ((r.fis ?? '') + '' !== nv) void guardarLinea(r, nv, r.observacion || '') }}
          onKeyDown={e => { if (e.key === 'Enter') { e.preventDefault(); const els = [...document.querySelectorAll<HTMLInputElement>('[data-fis]')]; const i = els.indexOf(e.currentTarget); (e.currentTarget as HTMLInputElement).blur(); els[i + 1]?.focus(); els[i + 1]?.select() } }} />
      : fN(r.fis) },
    ...(ver ? [{ k: 'dif', h: 'Diferencia', num: true, cls: (r: R) => r.dif < 0 ? 'text-industrial-red font-bold' : r.dif > 0 ? 'text-emerald-600 font-bold' : '' }, { k: 'valor', h: 'Valor (contables)', dinero: true }] as Col<R>[] : []),
    { k: 'observacion', h: 'Observación', render: r => editable ? <input className="w-44 border border-slate-200 rounded-md px-1.5 py-1" defaultValue={r.observacion || ''} onBlur={e => { if ((r.observacion || '') !== e.target.value) void guardarLinea(r, valores[r.id] ?? (r.fis ?? '') + '', e.target.value) }} /> : r.observacion },
    { k: 'contado_por', h: 'Contó' },
    ...(aprob ? [{ k: 'ok', h: 'Aprobar', render: (r: R) => r.dif ? <input type="checkbox" checked={!rech.has(r.id)} onChange={e => { const n = new Set(rech); if (e.target.checked) n.delete(r.id); else n.add(r.id); setRech(n) }} /> : '' }] as Col<R>[] : []),
    ...(toma.estado === 'APROBADO' ? [{ k: 'ajuste', h: 'Ajuste', render: (r: R) => r.ajuste ? <Pildora tipo={r.ajuste === 'RECHAZADO' ? 'neutro' : 'ok'}>{r.ajuste}</Pildora> : '' }] as Col<R>[] : [])
  ]
  const conDif = L.filter(l => l.dif)
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center gap-2">
        <button type="button" className="btn-gris" onClick={onVolver}><i className="fa-solid fa-arrow-left" />Conteos</button>
        <h3 className="font-extrabold text-industrial-navy">{toma.nombre}</h3><Pildora tipo={tonoEstado(toma.estado)}>{toma.estado}</Pildora>
        <span className="text-xs text-slate-500">{fD(toma.fecha)} · responsable {toma.responsable}{toma.ciego ? ' · a ciegas' : ''}</span>
        <span className="flex-1" />
        {editable && <><button type="button" className="btn-gris" onClick={() => setAgregar(true)}><i className="fa-solid fa-plus" />Agregar artículo</button>
          <button type="button" className="btn-rojo" onClick={() => void accion('POR APROBAR', s.cont < s.n ? `Faltan ${s.n - s.cont} artículos por contar. Los no contados no se ajustarán. ¿Enviar a aprobación igual?` : undefined)}>Terminar y enviar a aprobación</button></>}
        {aprob && <><button type="button" className="btn-gris" onClick={() => void accion('EN CONTEO')}>↩ Volver a conteo</button>
          <button type="button" className="btn-rojo" onClick={() => setPedir(true)}><i className="fa-solid fa-lock" />Aprobar y ajustar saldos</button></>}
        {toma.estado !== 'APROBADO' && toma.estado !== 'ANULADO' && <button type="button" className="btn-peligro" onClick={() => void accion('ANULADO', '¿Anular este conteo? No se ajusta ningún saldo.')}>Anular</button>}
      </div>
      {toma.estado === 'APROBADO' && <Aviso tipo="ok">Aprobado por {toma.aprobado_por} el {fD(toma.aprobado_fecha)} · {toma.n_ajustes || 0} ajustes generados en Movimientos.</Aviso>}
      {msg.vista}
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-2">
        <Tarjeta k="Artículos" v={fN(s.n, 0)} />
        <Tarjeta k="Contados" v={fN(s.cont, 0)} s={s.n ? fN(s.cont / s.n * 100, 0) + '%' : ''} />
        {ver ? <><Tarjeta k="Con diferencia" v={fN(s.dif, 0)} tono={s.dif ? 'alerta' : 'ok'} /><Tarjeta k="Valor de la diferencia" v={fM(s.val)} s="solo contables" tono={s.val < 0 ? 'mal' : undefined} /></>
          : <Tarjeta k="Saldo del kardex" v="oculto" s="conteo a ciegas" />}
      </div>
      <div className="flex flex-wrap items-center gap-2">
        <input className="campo-texto max-w-xs" placeholder="Buscar código o artículo…" value={q} onChange={e => setQ(e.target.value)} />
        <ChipsFiltro opciones={[['', 'Todos'], ['pend', 'Pendientes de contar'], ...(ver ? [['dif', 'Con diferencia']] as [string, string][] : [])]} valor={f} onChange={setF} />
        {editable && <span className="text-xs text-slate-400 ml-auto">Enter = siguiente fila · se guarda solo</span>}
      </div>
      <TablaKardex cols={cols} filas={L} limiteInicial={100000} />
      {pedir && <PedirClave motivo={`Se ajustarán ${conDif.length - [...rech].length} saldos del kardex (y ${[...rech].length} diferencias quedan rechazadas).`} onCerrar={() => setPedir(false)}
        onAprobar={async clave => { const n = await rpc('aprobar_toma', { p_toma: toma.id, p_clave: clave, p_rechazadas: [...rech] }); await recargarFoto(); await recargar(); toast(`${n} saldos ajustados`) }} />}
      {agregar && <AgregarArticulo toma={toma} onCerrar={() => setAgregar(false)} />}
    </div>
  )
}

function AgregarArticulo({ toma, onCerrar }: { toma: R; onCerrar: () => void }) {
  const { foto, recargarFoto } = useInventario()
  const [q, setQ] = useState('')
  const msg = useMensaje()
  const res = useMemo(() => !foto || !q.trim() ? [] : [...foto.items.values()].filter(i => norm(`${i.cod || ''} ${i.art}`).includes(norm(q))).slice(0, 20), [foto, q])
  return (
    <Modal titulo="Agregar artículo al conteo" icono="fa-plus" onCerrar={onCerrar}>
      <input className="campo-texto" autoFocus placeholder="Código o nombre…" value={q} onChange={e => setQ(e.target.value)} />
      <div className="divide-y divide-slate-100 max-h-72 overflow-auto">
        {res.map(i => <button key={i.id} type="button" className="w-full text-left px-2 py-2 hover:bg-blue-50" onClick={async () => {
          try { await rpc('agregar_linea_toma', { p_toma: toma.id, p_articulo: i.id }); await recargarFoto(); onCerrar() } catch (e) { msg.mal((e as Error).message) }
        }}><b>{i.art}</b> <span className="text-slate-400">{i.cod}</span></button>)}
      </div>
      {msg.vista}
    </Modal>
  )
}
