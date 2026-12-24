// Listas y ajustes del kardex: listas desplegables, clave de aprobación y datos de la base.
import { useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import { supabase, ok, mensajeError } from '../../lib/supabase'
import { useSesion } from '../../lib/sesion'
import { curMonth } from '../../lib/motor'
import { fechaHora } from '../../lib/formato'
import { fN } from '../../lib/inventario'
import { exportarTodo } from '../../lib/reportesKardex'
import { Aviso, Campo, Pildora, useToast } from '../../components/ui'
import { useInventario } from '../Inventarios'

const LISTAS: [string, string][] = [['motivo_llanta', 'Motivo cambio llantas'], ['kit_embrague', 'Cambio de kit embrague'], ['frenos', 'Cambio de frenos (zapatas)'],
  ['aceite', 'Cambio de aceite'], ['inyeccion', 'Trabajo de inyección'], ['criterio', 'Criterio a tomar'], ['estado_compra', 'Status de compras'], ['estado_herramienta', 'Estado herramientas']]

export default function ListasAjustes() {
  const { foto, recargarFoto } = useInventario()
  const { esMaestro, tiene } = useSesion()
  const toast = useToast()
  const puede = esMaestro || tiene('editar_catalogos')
  const [txt, setTxt] = useState<Record<string, string>>(() => Object.fromEntries(LISTAS.map(([k]) => [k, (foto?.listas[k] || []).join('\n')])))
  const [clave, setClave] = useState<{ definida: boolean; por?: string; en?: string } | null>(null)
  const [imp, setImp] = useState<{ creado_en: string; archivo: string; guardado_kardex: string | null; guardado_por: string | null; estado: string } | null>(null)
  const [exportando, setExportando] = useState(false)
  useEffect(() => {
    supabase.rpc('estado_clave_aprobacion').then(r => setClave(r.data as typeof clave))
    supabase.from('importaciones_kardex').select('creado_en, archivo, guardado_kardex, guardado_por, estado').order('creado_en', { ascending: false }).limit(1).maybeSingle().then(r => setImp(r.data as typeof imp))
  }, [])
  if (!foto) return null

  async function guardar() {
    try {
      for (const [lista] of LISTAS) {
        const nuevas = txt[lista].split('\n').map(x => x.trim()).filter(Boolean)
        const actuales = ok(await supabase.from('listas_valores').select('id, valor, activo').eq('lista', lista)) as { id: string; valor: string; activo: boolean }[]
        for (const [i, v] of nuevas.entries()) {
          const ya = actuales.find(a => a.valor.toUpperCase() === v.toUpperCase())
          if (ya) ok(await supabase.from('listas_valores').update({ valor: v, orden: i + 1, activo: true }).eq('id', ya.id))
          else ok(await supabase.from('listas_valores').insert({ lista, valor: v, orden: i + 1 }))
        }
        for (const a of actuales) if (a.activo && !nuevas.some(v => v.toUpperCase() === a.valor.toUpperCase())) ok(await supabase.from('listas_valores').update({ activo: false }).eq('id', a.id))
      }
      toast('Listas guardadas'); await recargarFoto(['listas'])
    } catch (e) { toast('No se pudo guardar', mensajeError(e), 'alerta') }
  }

  return (
    <div className="grid lg:grid-cols-2 gap-4">
      <div className="tarjeta p-4 space-y-3">
        <h3 className="font-extrabold text-industrial-navy">Listas desplegables</h3>
        <p className="text-xs text-slate-500">Una opción por línea. Son las mismas de Maestros → Listas{puede ? '' : ' (solo las cambia el maestro o quien tenga el permiso Editar catálogos)'}.</p>
        <div className="grid sm:grid-cols-2 gap-3">
          {LISTAS.map(([k, h]) => <Campo key={k} etiqueta={h}><textarea className="campo-texto text-xs" rows={5} disabled={!puede} value={txt[k]} onChange={e => setTxt({ ...txt, [k]: e.target.value })} /></Campo>)}
        </div>
        {puede && <button type="button" className="btn-rojo" onClick={() => void guardar()}><i className="fa-solid fa-floppy-disk" />Guardar listas</button>}
      </div>
      <div className="space-y-4">
        <div className="tarjeta p-4 space-y-2">
          <h3 className="font-extrabold text-industrial-navy"><i className="fa-solid fa-lock text-industrial-red mr-1" />Clave de aprobación</h3>
          {clave?.definida ? <p className="text-xs text-slate-600"><Pildora tipo="ok">Definida</Pildora> {clave.por && <>por {clave.por}</>} {clave.en && <>· {fechaHora(clave.en)}</>}. Se pide para aprobar conteos, ajustar el kardex al físico, cerrar o reabrir meses y modificar ajustes.</p>
            : <Aviso tipo="mal"><b>No definida.</b> Mientras no exista, nadie puede aprobar ajustes de saldo.</Aviso>}
          <p className="text-xs text-slate-500">La clave la define o cambia el maestro en <Link className="text-industrial-blue font-bold" to="/maestros/parametros">Maestros → Parámetros y clave</Link>. Quien apruebe necesita además el permiso <b>Aprobar ajustes</b> (Maestros → Usuarios).</p>
        </div>
        <div className="tarjeta p-4 space-y-2">
          <h3 className="font-extrabold text-industrial-navy">Base de datos</h3>
          <p className="text-xs text-slate-600">Los datos están en la base del sistema (ya no en el archivo de OneDrive). Varias personas pueden trabajar a la vez; cada cambio queda con quién lo hizo y cuándo.</p>
          {imp && <p className="text-xs text-slate-600">Última importación del kardex anterior: <b>{fechaHora(imp.creado_en)}</b> · {imp.archivo} (guardado en el kardex {imp.guardado_kardex ? fechaHora(imp.guardado_kardex) : '—'}{imp.guardado_por ? ' por ' + imp.guardado_por : ''}) · <Pildora tipo={imp.estado === 'completa' ? 'ok' : 'alerta'}>{imp.estado}</Pildora></p>}
          <p className="text-xs text-slate-500">Registros: artículos {fN(foto.items.size, 0)} · movimientos {fN(foto.movs.length, 0)} · conteos mensuales {fN(foto.conteos.size, 0)} · hojas de conteo {fN(foto.tomas.length, 0)} · compras {fN(foto.compras.length, 0)} · herramientas {fN(foto.herr.length, 0)} · pérdidas {fN(foto.perdidas.length, 0)} · cambios {fN(foto.cambios.length, 0)} · días Hunter {fN(foto.recorrido.length, 0)} · móviles {fN(foto.flota.size, 0)}</p>
          <button type="button" className="btn-gris" disabled={exportando} onClick={async () => { setExportando(true); try { await exportarTodo(foto, curMonth(), curMonth(), tiene('ver_costos')) } finally { setExportando(false) } }}>
            <i className={`fa-solid ${exportando ? 'fa-spinner fa-spin' : 'fa-file-excel'}`} />Descargar el kardex completo (Excel)</button>
          <p className="text-[11px] text-slate-400">Los respaldos completos de la base se hacen desde Maestros → Exportación y bitácora.</p>
        </div>
      </div>
    </div>
  )
}
