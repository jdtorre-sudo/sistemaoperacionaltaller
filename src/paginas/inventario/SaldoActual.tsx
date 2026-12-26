// Saldo actual — saldo inicial + movimientos, por artículo.
import { lazy, Suspense, useMemo, useState } from 'react'
import { useSesion } from '../../lib/sesion'
import { fM, fN, norm, type SaldoArticulo } from '../../lib/inventario'
import { exportarKardexExcel } from '../../lib/inventarioExcel'
import { Pildora, useToast } from '../../components/ui'
import { ChipsFiltro, PildoraTipo, TablaKardex, type Col } from '../../components/TablaKardex'
import { useInventario } from '../Inventarios'

const InventarioVisual = lazy(() => import('../../components/InventarioVisual'))

export const pildoraEstado = (e: string) => {
  const t = ({ OK: 'ok', 'SIN STOCK': 'neutro', NEGATIVO: 'mal', 'BAJO MÍNIMO': 'alerta' } as const)[e as 'OK'] || 'neutro'
  return <Pildora tipo={t}>{e === 'NEGATIVO' ? '⚠ NEGATIVO' : e}</Pildora>
}

export default function SaldoActual() {
  const { saldos, abrirArticulo } = useInventario()
  const { tiene } = useSesion()
  const toast = useToast()
  const costos = tiene('ver_costos')
  const [q, setQ] = useState(''); const [tipo, setTipo] = useState(''); const [est, setEst] = useState('')
  const [exportando, setExportando] = useState(false)
  // 112: vista Tabla o Visual (tanques, filtros, baterías, motores de arranque); se recuerda en el equipo
  const [vista, setVistaE] = useState<'tabla' | 'visual'>(() => (localStorage.getItem('sot_vista_saldo') as 'visual') || 'tabla')
  const setVista = (v: 'tabla' | 'visual') => { setVistaE(v); localStorage.setItem('sot_vista_saldo', v) }

  const vis = useMemo(() => saldos.filter(r => (!tipo || r.tipo === tipo) && (!est || (est === 'INHAB' ? r.inhabilitado : r.estado === est)) && (!q || norm(`${r.codigo || ''} ${r.nombre}`).includes(norm(q))))
    .sort((a, b) => a.tipo.localeCompare(b.tipo) || a.nombre.localeCompare(b.nombre)), [saldos, q, tipo, est])
  const valorTotal = vis.reduce((a, r) => a + (r.saldo > 0 && r.valor ? r.valor : 0), 0)

  const cols: Col<SaldoArticulo>[] = [
    { k: 'status_codigo', h: 'Status cod' }, { k: 'codigo', h: 'Código' }, { k: 'nombre', h: 'Artículo', cls: 'min-w-[240px]' },
    { k: 'tipo', h: 'Tipo', render: r => <PildoraTipo tipo={r.tipo} /> },
    { k: 'saldo_inicial', h: 'Saldo inicial', num: true }, { k: 'entradas', h: 'Entradas', num: true }, { k: 'salidas', h: 'Salidas', num: true },
    { k: 'saldo', h: 'Saldo actual', num: true, render: r => <b className={r.saldo < 0 ? 'text-industrial-red' : ''}>{fN(r.saldo)}</b> },
    { k: 'estado', h: 'Estado', render: r => r.inhabilitado ? <span title={r.inhabilitado_motivo || ''}><Pildora tipo="mal">INHABILITADO</Pildora></span> : pildoraEstado(r.estado) },
    { k: 'maximo', h: 'Máximo', num: true }, { k: 'minimo', h: 'Mínimo', num: true },
    ...(costos ? [{ k: 'costo', h: 'Costo', dinero: true }, { k: 'valor', h: 'Valor', dinero: true }] as Col<SaldoArticulo>[] : []),
    { k: 'ultimo_movimiento', h: 'Últ. mov.', fecha: true }
  ]

  async function exportar() {
    setExportando(true)
    try { await exportarKardexExcel(saldos, costos) } catch (e) { toast('No se pudo exportar', (e as Error).message, 'alerta') } finally { setExportando(false) }
  }

  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-start gap-2 justify-between">
        <div>
          <h3 className="font-extrabold text-industrial-navy">Saldo actual — saldo inicial + movimientos</h3>
          <p className="text-xs text-slate-500">Siempre actualizado: conteo inicial (1-ago) + entradas − salidas registradas. Haga clic en un artículo para ver su kardex y editar código, costo, máximo y mínimo, o para inhabilitar el código (queda en rojo, no se borra).</p>
        </div>
        <div className="flex gap-2 flex-wrap">
          <div className="bg-slate-100 p-1 rounded-xl border border-slate-200 flex gap-1" data-vista-saldo>
            {([['tabla', 'fa-table', 'Tabla'], ['visual', 'fa-oil-can', 'Visual']] as const).map(([k, i, n]) => (
              <button key={k} type="button" onClick={() => setVista(k)} data-vista={k}
                className={'px-3 py-1.5 rounded-lg text-xs font-bold ' + (vista === k ? 'bg-industrial-navy text-white shadow' : 'text-slate-600 hover:text-industrial-navy')}><i className={`fa-solid ${i} mr-1`} />{n}</button>
            ))}
          </div>
          <button type="button" className="btn-gris" disabled={exportando} onClick={() => void exportar()}><i className={`fa-solid ${exportando ? 'fa-spinner fa-spin' : 'fa-file-excel'}`} />Exportar Excel</button>
          <button type="button" className="btn-rojo" onClick={() => abrirArticulo(null)}><i className="fa-solid fa-plus" />Nuevo artículo</button>
        </div>
      </div>
      <div className="flex flex-wrap items-center gap-2">
        <input className="campo-texto max-w-xs" placeholder="Buscar código o artículo…" value={q} onChange={e => setQ(e.target.value)} />
        {vista === 'tabla' && <>
        <ChipsFiltro opciones={[['', 'Todos'], ['CONTABLE', 'Contables'], ['EXTRACONTABLE', 'Extracontables']]} valor={tipo} onChange={setTipo} />
        <ChipsFiltro opciones={[['', 'Todos los estados'], ['OK', 'OK'], ['SIN STOCK', 'Sin stock'], ['NEGATIVO', 'Negativos'], ['BAJO MÍNIMO', 'Bajo mínimo'], ['INHAB', 'Inhabilitados']]} valor={est} onChange={setEst} />
        <span className="text-xs text-slate-500 ml-auto">{fN(vis.length, 0)} artículos{costos && <> · Valor (saldo &gt; 0): <b>{fM(valorTotal)}</b></>}</span>
        </>}
      </div>
      {vista === 'visual'
        ? <Suspense fallback={<div className="text-sm text-slate-500">Cargando…</div>}><InventarioVisual saldos={saldos} q={q} costos={costos} onAbrir={id => abrirArticulo(id)} /></Suspense>
        : <TablaKardex cols={cols} filas={vis} onClic={r => abrirArticulo(r.id)} claseFila={r => r.inhabilitado ? '!bg-red-50 text-red-700 font-semibold' : ''} />}
    </div>
  )
}
