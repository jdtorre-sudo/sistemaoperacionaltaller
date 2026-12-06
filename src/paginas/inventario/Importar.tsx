// Importar inventario_datos.json del kardex anterior, con reporte de verificación de saldos.
import { useEffect, useMemo, useState } from 'react'
import * as XLSX from 'xlsx'
import { supabase, ok, mensajeError } from '../../lib/supabase'
import { importarKardex, resumenArchivo, saldosKardex, validarArchivo, NOMBRE_COLECCION, type ArchivoKardex, type Verificacion } from '../../lib/kardex'
import { fN, leerSaldos } from '../../lib/inventario'
import { fechaHora } from '../../lib/formato'
import { Aviso, Pildora } from '../../components/ui'
import { ChipsFiltro, TablaKardex, Tarjeta, PildoraTipo } from '../../components/TablaKardex'
import { useInventario } from '../Inventarios'

interface Importacion { id: string; archivo: string | null; guardado_kardex: string | null; guardado_por: string | null; estado: string; verificacion: Verificacion | null; creado_en: string; terminado_en: string | null }
interface FilaVerif { id: string; codigo: string | null; nombre: string; tipo: string; antes: number | null; despues: number | null; ok: boolean }

export default function Importar() {
  const { recargar } = useInventario()
  const [archivo, setArchivo] = useState<{ nombre: string; datos: ArchivoKardex } | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [avance, setAvance] = useState<{ t: string; p: number } | null>(null)
  const [resultado, setResultado] = useState<{ v: Verificacion; filas: FilaVerif[] } | null>(null)
  const [historial, setHistorial] = useState<Importacion[]>([])
  const [ver, setVer] = useState('dif')

  const cargarHistorial = async () => {
    setHistorial(ok(await supabase.from('importaciones_kardex').select('*').order('creado_en', { ascending: false }).limit(20)) as Importacion[])
  }
  useEffect(() => { void cargarHistorial().catch(() => undefined) }, [])

  const resumen = useMemo(() => archivo ? resumenArchivo(archivo.datos) : null, [archivo])

  async function elegir(f: File | undefined) {
    setError(null); setResultado(null); setArchivo(null)
    if (!f) return
    try {
      const d = JSON.parse(await f.text())
      const e = validarArchivo(d); if (e) { setError(e); return }
      setArchivo({ nombre: f.name, datos: d })
    } catch { setError('No se pudo leer el archivo. ¿Es el inventario_datos.json del kardex?') }
  }

  async function importar() {
    if (!archivo) return
    setError(null); setResultado(null); setAvance({ t: 'Empezando…', p: 0 })
    try {
      const rpc = async (fn: string, args: Record<string, unknown>) => {
        const r = await supabase.rpc(fn, args); if (r.error) throw new Error(mensajeError(r.error)); return r.data
      }
      const { verificacion } = await importarKardex(archivo.datos, archivo.nombre, rpc, (t, p) => setAvance({ t, p }))
      // Reporte completo: saldo de cada artículo antes (archivo) y después (base)
      const antes = saldosKardex(archivo.datos)
      const despues = await leerSaldos(true)
      const porId = new Map(despues.filter(s => s.id_kardex).map(s => [s.id_kardex as string, s]))
      const items = new Map((archivo.datos.items as { id: string; cod?: string; art?: string; tipo?: string; del?: boolean }[]).filter(i => !i.del).map(i => [i.id, i]))
      const filas: FilaVerif[] = Object.entries(antes).map(([id, a]) => {
        const d = porId.get(id), it = items.get(id)
        const dv = d ? d.saldo : null
        return { id, codigo: d?.codigo ?? it?.cod ?? null, nombre: d?.nombre ?? it?.art ?? '', tipo: d?.tipo ?? it?.tipo ?? '', antes: a, despues: dv, ok: dv !== null && Math.abs(dv - a) < 0.0005 }
      })
      setResultado({ v: verificacion, filas })
      setVer(filas.some(f => !f.ok) ? 'dif' : 'todos')
      setAvance(null)
      await recargar(); await cargarHistorial()
    } catch (e) { setError((e as Error).message) } finally { setAvance(null) }
  }

  function exportar() {
    if (!resultado) return
    const libro = XLSX.utils.book_new()
    const hoja = XLSX.utils.aoa_to_sheet([['ID KARDEX', 'CÓDIGO', 'ARTÍCULO', 'TIPO', 'SALDO ANTES (KARDEX)', 'SALDO DESPUÉS (SISTEMA)', 'COINCIDE'],
      ...resultado.filas.map(f => [f.id, f.codigo, f.nombre, f.tipo, f.antes, f.despues, f.ok ? 'SÍ' : 'NO'])])
    hoja['!cols'] = [{ wch: 12 }, { wch: 14 }, { wch: 50 }, { wch: 15 }, { wch: 20 }, { wch: 22 }, { wch: 10 }]
    XLSX.utils.book_append_sheet(libro, hoja, 'VERIFICACION SALDOS')
    XLSX.writeFile(libro, `VERIFICACION_IMPORTACION_KARDEX_${new Date().toISOString().slice(0, 10)}.xlsx`)
  }

  const filasVer = resultado ? (ver === 'dif' ? resultado.filas.filter(f => !f.ok) : resultado.filas) : []

  return (
    <div className="space-y-5">
      <div className="tarjeta p-5 space-y-4">
        <h3 className="font-extrabold text-industrial-navy flex items-center gap-2"><i className="fa-solid fa-file-import text-industrial-red" />Importar inventario_datos.json</h3>
        <Aviso tipo="info">
          Use el archivo más reciente del kardex (carpeta de OneDrive). Se puede importar <b>más de una vez</b>: cada artículo y movimiento se reconoce por su número del kardex,
          así que lo que ya existe se actualiza, lo nuevo se agrega y lo que se eliminó en el kardex queda anulado. Al final se compara el saldo de cada artículo
          <b> antes</b> (calculado del archivo, igual que el kardex) y <b>después</b> (en el sistema).
        </Aviso>
        <Aviso tipo="alerta">
          Lo importado reemplaza los datos importados anteriormente. Los movimientos que se registren directamente en este sistema no se tocan.
          La clave de aprobación del kardex no se traspasa: use la de <b>Maestros → Parámetros y clave</b>.
        </Aviso>
        <div className="flex flex-wrap items-center gap-3">
          <label className="btn-marino cursor-pointer">
            <i className="fa-solid fa-folder-open" />Elegir archivo
            <input type="file" accept=".json,application/json" className="hidden" onChange={e => void elegir(e.target.files?.[0])} disabled={!!avance} />
          </label>
          {archivo && <span className="text-xs font-bold text-slate-700"><i className="fa-solid fa-file-code text-slate-400 mr-1" />{archivo.nombre}</span>}
        </div>
        {error && <Aviso tipo="mal">{error}</Aviso>}

        {resumen && (
          <div className="space-y-3">
            <p className="text-xs text-slate-600">
              Guardado en el kardex el <b>{resumen.guardado ? fechaHora(resumen.guardado) : '—'}</b>{resumen.guardadoPor && <> por <b>{resumen.guardadoPor}</b></>}.
            </p>
            <div className="grid grid-cols-2 sm:grid-cols-4 lg:grid-cols-6 gap-2">
              <Tarjeta k="Artículos" v={fN(resumen.colecciones.items, 0)} s={`${fN(resumen.contables, 0)} contables · ${fN(resumen.extracontables, 0)} extracontables`} tono="azul" />
              {Object.entries(resumen.colecciones).filter(([k]) => k !== 'items').map(([k, n]) => (
                <Tarjeta key={k} k={NOMBRE_COLECCION[k] || k} v={fN(n, 0)} />
              ))}
            </div>
            {avance ? (
              <div className="space-y-1.5">
                <div className="h-3 bg-slate-100 rounded-full overflow-hidden border border-slate-200">
                  <div className="h-full bg-industrial-red transition-all" style={{ width: `${Math.round(avance.p * 100)}%` }} />
                </div>
                <p className="text-xs font-bold text-slate-600"><i className="fa-solid fa-spinner fa-spin mr-1.5" />{avance.t}</p>
              </div>
            ) : (
              <button type="button" className="btn-rojo" onClick={() => void importar()}><i className="fa-solid fa-upload" />Importar ahora</button>
            )}
          </div>
        )}
      </div>

      {resultado && (
        <div className="tarjeta p-5 space-y-4">
          <div className="flex flex-wrap items-center gap-2 justify-between">
            <h3 className="font-extrabold text-industrial-navy flex items-center gap-2"><i className="fa-solid fa-scale-balanced text-industrial-red" />Reporte de verificación de saldos</h3>
            <button type="button" className="btn-gris" onClick={exportar}><i className="fa-solid fa-file-excel" />Descargar Excel</button>
          </div>
          {resultado.filas.every(f => f.ok)
            ? <Aviso tipo="ok"><b>Todos los saldos coinciden.</b> Los {fN(resultado.filas.length, 0)} artículos tienen en el sistema exactamente el mismo saldo que en el kardex.</Aviso>
            : <Aviso tipo="mal"><b>{fN(resultado.filas.filter(f => !f.ok).length, 0)} artículos no coinciden.</b> Revíselos abajo antes de usar el inventario.</Aviso>}
          <div className="grid grid-cols-2 sm:grid-cols-4 gap-2">
            <Tarjeta k="Artículos verificados" v={fN(resultado.filas.length, 0)} tono="azul" />
            <Tarjeta k="Coinciden" v={fN(resultado.filas.filter(f => f.ok).length, 0)} tono="ok" />
            <Tarjeta k="Diferencias" v={fN(resultado.filas.filter(f => !f.ok).length, 0)} tono={resultado.filas.some(f => !f.ok) ? 'mal' : 'ok'} />
            <Tarjeta k="Movimientos en el sistema" v={fN(resultado.v.conteos.movimientos as number, 0)} s={`${fN(resultado.v.conteos.saldo_inicial as number, 0)} líneas de saldo inicial`} />
          </div>
          <ChipsFiltro opciones={[['dif', 'Solo diferencias'], ['todos', 'Todos los artículos']]} valor={ver} onChange={setVer} />
          <TablaKardex<FilaVerif> filas={filasVer} alto="55vh" vacio="Ningún artículo con diferencia."
            cols={[
              { k: 'id', h: 'ID kardex' }, { k: 'codigo', h: 'Código' }, { k: 'nombre', h: 'Artículo', cls: 'min-w-[260px]' },
              { k: 'tipo', h: 'Tipo', render: r => <PildoraTipo tipo={r.tipo} /> },
              { k: 'antes', h: 'Saldo antes (kardex)', num: true, dec: 3 }, { k: 'despues', h: 'Saldo después (sistema)', num: true, dec: 3 },
              { k: 'ok', h: 'Coincide', v: r => (r.ok ? 1 : 0), render: r => r.ok ? <Pildora tipo="ok">✓ Sí</Pildora> : <Pildora tipo="mal">✗ No</Pildora> }
            ]} />
        </div>
      )}

      <div className="tarjeta p-5 space-y-3">
        <h3 className="font-extrabold text-industrial-navy text-sm">Importaciones anteriores</h3>
        {!historial.length && <p className="text-xs text-slate-400">Todavía no se ha importado el kardex.</p>}
        {historial.map(h => (
          <div key={h.id} className="flex flex-wrap items-center gap-2 text-xs border-b border-slate-100 pb-2">
            <Pildora tipo={h.estado === 'completa' ? 'ok' : h.estado === 'en curso' ? 'alerta' : 'mal'}>{h.estado === 'en curso' ? 'Incompleta' : h.estado === 'completa' ? 'Saldos coinciden' : 'Con diferencias'}</Pildora>
            <b>{fechaHora(h.creado_en)}</b>
            <span className="text-slate-500">{h.archivo} · guardado en el kardex {h.guardado_kardex ? fechaHora(h.guardado_kardex) : '—'}{h.guardado_por ? ` por ${h.guardado_por}` : ''}</span>
            {h.verificacion && <span className="text-slate-500">· {fN(h.verificacion.coinciden, 0)} de {fN(h.verificacion.articulos, 0)} artículos coinciden</span>}
          </div>
        ))}
      </div>
    </div>
  )
}
