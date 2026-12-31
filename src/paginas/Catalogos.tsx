import { useEffect, useState } from 'react'
import { TIPOS_CONTRIBUYENTE } from './Cartera'
import { SISTEMAS_FICHA, TIPOS_COMPONENTE } from '../lib/fichaTecnica'
import * as XLSX from 'xlsx'
import { supabase, ok, mensajeError } from '../lib/supabase'
import { cargarCatalogos, invalidarCatalogos, type Catalogos } from '../lib/catalogos'
import { useSesion } from '../lib/sesion'
import { ESPECIALIDADES, ESTADOS_VEHICULO, edad, fecha, hoyISO, lectura, nombreTaller, nombreTurno } from '../lib/formato'
import { TIPOS_COMPRA, nombreTipoCompra } from '../lib/compras'
import { Aviso, Campo, Cargando, Modal, Pildora, useToast } from '../components/ui'

type Fila = Record<string, any>

export interface DefCampo {
  k: string; n: string; tipo?: 'texto' | 'numero' | 'fecha' | 'mes' | 'si_no' | 'seleccion' | 'varios' | 'parrafo'
  opciones?: (c: Catalogos) => { k: string; n: string }[]; requerido?: boolean; mayusculas?: boolean; enLista?: boolean
  mostrar?: (fila: Fila, c: Catalogos) => string
  /** Solo se muestra en el formulario cuando esta función devuelve verdadero. */
  si?: (fila: Fila) => boolean
  ayuda?: string
  /** Ocupa las dos columnas del formulario. */
  ancho?: boolean
}

/** Pantalla genérica de catálogo: tabla con búsqueda, alta y edición en ventana. No se borra: se desactiva. */
export function PantallaCatalogo({ tabla, titulo, subtitulo, campos, orden, permiso = 'editar_catalogos', campoActivo = 'activo', ayuda, filtro, validar, nuevo, plantilla }: {
  tabla: string; titulo: string; subtitulo?: string; campos: DefCampo[]; orden: string
  /** Quién edita: solo el maestro, o también quien tenga el permiso extra "editar_catalogos". */
  permiso?: 'maestro' | 'editar_catalogos'
  campoActivo?: string; ayuda?: string
  /** Filtro fijo (se aplica al leer y se agrega al crear), ej. { lista: 'causa_dano' }. */
  filtro?: Record<string, string>
  /** Validación antes de guardar: devuelve un mensaje si hay un error. */
  validar?: (fila: Fila) => string | null
  /** Valores iniciales de un registro nuevo. */
  nuevo?: Fila
  /** Carga masiva con plantilla de Excel: columnas con las que se reconoce un registro que ya existe (se actualiza en vez de duplicarse). */
  plantilla?: string[]
}) {
  const { tiene, esMaestro } = useSesion()
  const toast = useToast()
  const [cat, setCat] = useState<Catalogos | null>(null)
  const [filas, setFilas] = useState<Fila[] | null>(null)
  const [edit, setEdit] = useState<Fila | null>(null)
  const [texto, setTexto] = useState('')
  const [error, setError] = useState('')
  const [carga, setCarga] = useState<FilaCarga[] | null>(null)
  const puedeEditar = permiso === 'maestro' ? esMaestro : tiene('editar_catalogos')
  const claveFiltro = JSON.stringify(filtro || {})

  async function cargar() {
    try {
      setCat(await cargarCatalogos())
      const todas: Fila[] = []
      for (let desde = 0; ; desde += 1000) {
        let q = supabase.from(tabla).select('*')
        for (const [k, v] of Object.entries(filtro || {})) q = q.eq(k, v)
        const datos = ok(await q.order(orden).range(desde, desde + 999)) as Fila[]
        todas.push(...datos)
        if (datos.length < 1000) break
      }
      setFilas(todas)
    } catch (e) { setError((e as Error).message) }
  }
  useEffect(() => { setFilas(null); setEdit(null); cargar() }, [tabla, claveFiltro])

  async function guardar(e: React.FormEvent) {
    e.preventDefault(); setError('')
    if (!edit) return
    const err = validar?.(edit)
    if (err) { setError(err); return }
    const datos: Fila = { ...(edit.id ? {} : filtro) }
    for (const c of campos) {
      if (c.k.startsWith('_')) continue // columna calculada, solo para mostrar
      if (c.si && !c.si(edit)) { if (edit.id) datos[c.k] = null; continue } // campo oculto = vacío
      let v = edit[c.k]
      if (c.tipo === 'numero') v = v === '' || v === null || v === undefined ? null : Number(String(v).replace(',', '.'))
      else if (c.tipo === 'si_no') v = !!v
      else if (c.tipo === 'varios') v = Array.isArray(v) ? v : [] // varias opciones marcadas (vacío = ninguna)
      else if (c.tipo === 'mes') v = v ? String(v).slice(0, 7) + '-01' : null
      else if (typeof v === 'string') { v = v.trim(); if (c.mayusculas) v = v.toUpperCase(); if (v === '') v = null }
      if (v === null || v === undefined) { if (edit.id) datos[c.k] = null } // en altas, vacío = valor por defecto de la base
      else datos[c.k] = v
    }
    const r = edit.id ? await supabase.from(tabla).update(datos).eq('id', edit.id).select('id') : await supabase.from(tabla).insert(datos).select('id')
    if (r.error) { setError(mensajeError(r.error)); return }
    if (!r.data?.length) { setError('Su usuario no tiene permiso para esta acción.'); return }
    toast('Guardado', `${titulo}: el registro se guardó correctamente.`); setEdit(null); invalidarCatalogos(); cargar()
  }

  if (!filas || !cat) return error ? <Aviso tipo="mal">{error}</Aviso> : <Cargando />
  const valor = (f: Fila, c: DefCampo): string => c.mostrar ? c.mostrar(f, cat)
    : c.tipo === 'seleccion' ? c.opciones!(cat).find(o => o.k === f[c.k])?.n || ''
    : c.tipo === 'si_no' ? (f[c.k] ? 'Sí' : 'No')
    : c.tipo === 'varios' ? (Array.isArray(f[c.k]) ? (f[c.k] as string[]).map(k => c.opciones!(cat).find(o => o.k === k)?.n || k).join(', ') : '')
    : c.tipo === 'fecha' ? fecha(f[c.k])
    : c.tipo === 'mes' ? (f[c.k] ? String(f[c.k]).slice(5, 7) + '/' + String(f[c.k]).slice(0, 4) : '')
    : String(f[c.k] ?? '')

  function exportar() {
    const libro = XLSX.utils.book_new()
    XLSX.utils.book_append_sheet(libro, XLSX.utils.json_to_sheet((filas || []).map(f => Object.fromEntries(campos.map(c => [c.n, valor(f, c)])))), titulo.slice(0, 31))
    XLSX.writeFile(libro, `${tabla}_${hoyISO()}.xlsx`)
  }

  const t = texto.trim().toLowerCase()
  const visibles = filas.filter(f => !t || campos.some(c => valor(f, c).toLowerCase().includes(t)))
  const enLista = campos.filter(c => c.enLista !== false)

  return (
    <div className="space-y-4">
      <div className="flex flex-col sm:flex-row justify-between items-start sm:items-center gap-3">
        <div><h3 className="font-bold text-slate-800 text-sm md:text-base">{titulo}</h3>{subtitulo && <p className="text-xs text-slate-500 mt-0.5">{subtitulo}</p>}</div>
        <div className="flex flex-wrap gap-2">
          <button className="btn-gris" onClick={exportar}><i className="fa-solid fa-file-excel" />Exportar a Excel</button>
          {puedeEditar && plantilla && <>
            <button className="btn-gris" onClick={() => descargarPlantilla(tabla, titulo, campos, cat, campoActivo)}><i className="fa-solid fa-file-arrow-down" />Descargar plantilla</button>
            <button className="btn-gris" title="La plantilla ya llena con lo que hay guardado: corrija en Excel y vuelva a cargarla" onClick={() => descargarPlantilla(tabla, titulo, campos, cat, campoActivo, filas)}><i className="fa-solid fa-file-pen" />Plantilla con los datos actuales</button>
            <label className="btn-gris cursor-pointer"><i className="fa-solid fa-file-arrow-up" />Cargar plantilla
              <input type="file" accept=".xlsx,.xls,.csv" className="hidden" aria-label="Cargar plantilla" onChange={async e => { const f = e.target.files?.[0]; e.target.value = ''; if (!f) return
                try { setCarga(await leerPlantilla(f, campos, cat, filas, plantilla, campoActivo, nuevo, filtro, validar)) } catch (x) { toast('No se pudo leer el archivo', (x as Error).message, 'alerta') } }} /></label></>}
          {puedeEditar && <button className="btn-rojo" onClick={() => { setError(''); setEdit({ ...Object.fromEntries(campos.map(c => [c.k, c.tipo === 'si_no' ? c.k === campoActivo : ''])), ...nuevo }) }}><i className="fa-solid fa-plus" />Nuevo</button>}
        </div>
      </div>
      {ayuda && <Aviso>{ayuda}</Aviso>}
      {error && !edit && <Aviso tipo="mal">{error}</Aviso>}
      <div className="relative max-w-sm">
        <i className="fa-solid fa-magnifying-glass absolute left-3 top-1/2 -translate-y-1/2 text-slate-400 text-xs" />
        <input className="campo-texto pl-8" placeholder="Buscar…" value={texto} onChange={e => setTexto(e.target.value)} />
      </div>
      <div className="bg-white rounded-2xl shadow-sm border border-slate-200 overflow-hidden">
        <div className="overflow-x-auto custom-scrollbar">
          <table className="w-full text-left border-collapse text-xs md:text-sm">
            <thead><tr className="bg-slate-100/80 text-slate-600 uppercase tracking-wider font-semibold border-b border-slate-200 text-[11px]">
              {enLista.map(c => <th key={c.k} className="py-3 px-4 whitespace-nowrap">{c.n}</th>)}
            </tr></thead>
            <tbody className="divide-y divide-slate-100">
              {visibles.map(f => {
                const inactiva = f[campoActivo] === false || f.anulado
                return (
                  <tr key={f.id} className={'transition-colors ' + (puedeEditar ? 'cursor-pointer hover:bg-slate-50 ' : '') + (inactiva ? 'text-slate-400' : '')} onClick={() => { if (puedeEditar) { setError(''); setEdit({ ...f }) } }}>
                    {enLista.map((c, i) => <td key={c.k} className={'py-3 px-4 ' + (i === 0 ? 'font-bold ' + (inactiva ? '' : 'text-slate-800') : 'text-slate-600')}>
                      {c.k === campoActivo ? <Pildora tipo={f[c.k] ? 'ok' : 'neutro'}>{f[c.k] ? 'Activo' : 'Inactivo'}</Pildora> : valor(f, c)}
                    </td>)}
                  </tr>
                )
              })}
            </tbody>
          </table>
        </div>
        {visibles.length === 0 && <div className="py-12 text-center"><i className="fa-solid fa-inbox text-slate-300 text-4xl mb-3" /><h4 className="text-slate-600 font-semibold text-sm">Sin registros</h4></div>}
      </div>
      <p className="text-[11px] text-slate-500">{visibles.length} registros. {puedeEditar ? 'Toque una fila para editarla. Para dar de baja, desmarque “Activo” o cambie el estado: los registros no se borran.' : 'Solo lectura.'}</p>

      {carga && <ModalCarga filas={carga} titulo={titulo} tabla={tabla} onCerrar={() => setCarga(null)} onListo={(n, m) => { setCarga(null); invalidarCatalogos(); cargar(); toast('Plantilla cargada', `${n} registro(s) guardados${m ? ` · ${m} con error` : ''}.`, m ? 'alerta' : 'ok') }} />}

      {edit && (
        <Modal titulo={edit.id ? `Editar · ${titulo}` : `Nuevo · ${titulo}`} icono={edit.id ? 'fa-pen-to-square' : 'fa-plus'} ancho="max-w-2xl" onCerrar={() => setEdit(null)}
          pie={<><button type="button" className="btn-gris" onClick={() => setEdit(null)}>Cancelar</button><button type="submit" form="form-catalogo" className="btn-azul"><i className="fa-solid fa-floppy-disk" />Guardar</button></>}>
          <form id="form-catalogo" onSubmit={guardar} className="grid grid-cols-1 sm:grid-cols-2 gap-4">
            {campos.filter(c => !c.si || c.si(edit)).map(c => (
              <div key={c.k} className={c.ancho || c.tipo === 'parrafo' ? 'sm:col-span-2' : ''}>
                <Campo etiqueta={c.n + (c.requerido ? ' *' : '')} ayuda={c.ayuda}>
                  {c.tipo === 'seleccion' ? (
                    <select className="campo-texto" required={c.requerido} value={edit[c.k] ?? ''} onChange={e => setEdit({ ...edit, [c.k]: e.target.value })}>
                      <option value="">—</option>{c.opciones!(cat).map(o => <option key={o.k} value={o.k}>{o.n}</option>)}
                    </select>
                  ) : c.tipo === 'varios' ? (
                    <div className="flex flex-wrap gap-1.5 py-1" data-varios={c.k}>{c.opciones!(cat).map(o => { const ks: string[] = Array.isArray(edit[c.k]) ? edit[c.k] : [], si = ks.includes(o.k); return (
                      <label key={o.k} className={'text-xs font-bold rounded-full px-2.5 py-1 border cursor-pointer ' + (si ? 'bg-industrial-blue text-white border-industrial-blue' : 'bg-white text-slate-600 border-slate-300')}>
                        <input type="checkbox" className="sr-only" aria-label={o.n} checked={si} onChange={e => setEdit({ ...edit, [c.k]: e.target.checked ? [...ks, o.k] : ks.filter(x => x !== o.k) })} />{si && <i className="fa-solid fa-check mr-1" />}{o.n}</label>) })}</div>
                  ) : c.tipo === 'si_no' ? (
                    <label className="flex items-center gap-2 font-semibold text-slate-700 py-2"><input type="checkbox" className="w-5 h-5 accent-industrial-blue" checked={!!edit[c.k]} onChange={e => setEdit({ ...edit, [c.k]: e.target.checked })} /> {edit[c.k] ? 'Sí' : 'No'}</label>
                  ) : c.tipo === 'parrafo' ? (
                    <textarea className="campo-texto" rows={2} required={c.requerido} value={edit[c.k] ?? ''} onChange={e => setEdit({ ...edit, [c.k]: e.target.value })} />
                  ) : (
                    <input className="campo-texto" required={c.requerido} type={c.tipo === 'fecha' ? 'date' : c.tipo === 'mes' ? 'month' : 'text'} inputMode={c.tipo === 'numero' ? 'decimal' : undefined}
                      value={c.tipo === 'mes' ? String(edit[c.k] ?? '').slice(0, 7) : edit[c.k] ?? ''} onChange={e => setEdit({ ...edit, [c.k]: e.target.value })}
                      style={c.mayusculas ? { textTransform: 'uppercase' } : undefined} />
                  )}
                </Campo>
              </div>
            ))}
            {error && <div className="sm:col-span-2"><Aviso tipo="mal">{error}</Aviso></div>}
          </form>
        </Modal>
      )}
    </div>
  )
}

// ======================================================================= Carga masiva con plantilla de Excel
interface FilaCarga { n: number; id?: string; datos: Fila; clave: string; error?: string }
const nrm = (v: unknown) => String(v ?? '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/^[^\p{L}\p{N}]+/u, '').trim().toLowerCase()
const encabezado = (c: DefCampo) => c.n + (c.requerido && !c.si ? ' *' : '')
const camposPlantilla = (campos: DefCampo[]) => campos.filter(c => !c.k.startsWith('_') && c.k !== 'usuario_id')
const iso = (d: Date) => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`

function comoLlenar(c: DefCampo, cat: Catalogos): string {
  if (c.tipo === 'seleccion') return 'Una de: ' + c.opciones!(cat).map(o => o.n).join(' | ')
  if (c.tipo === 'si_no') return 'SI o NO'
  if (c.tipo === 'varios') return 'Una o varias, separadas por coma: ' + c.opciones!(cat).map(o => o.n).join(' | ')
  if (c.tipo === 'fecha') return 'Fecha: dd/mm/aaaa'
  if (c.tipo === 'mes') return 'Mes y año: mm/aaaa'
  if (c.tipo === 'numero') return 'Número (use coma o punto para decimales)'
  return c.mayusculas ? 'Texto (se pasa a mayúsculas)' : 'Texto'
}

/** Valor de un registro tal como se escribe en la plantilla (para volver a cargarlo igual). */
function valorPlantilla(c: DefCampo, v: unknown, cat: Catalogos): unknown {
  if (v === null || v === undefined || v === '') return ''
  if (c.tipo === 'varios') return Array.isArray(v) ? v.map(k => c.opciones!(cat).find(o => o.k === k)?.n || k).join(', ') : ''
  if (c.tipo === 'seleccion') return c.opciones!(cat).find(o => o.k === v)?.n ?? ''
  if (c.tipo === 'si_no') return v ? 'SI' : 'NO'
  if (c.tipo === 'fecha') { const t = String(v).slice(0, 10).split('-'); return t.length === 3 ? `${t[2]}/${t[1]}/${t[0]}` : '' }
  if (c.tipo === 'mes') { const t = String(v).slice(0, 7).split('-'); return t.length === 2 ? `${t[1]}/${t[0]}` : '' }
  return typeof v === 'number' ? v : String(v)
}

function descargarPlantilla(tabla: string, titulo: string, campos: DefCampo[], cat: Catalogos, campoActivo: string, filas?: Fila[]) {
  const cs = camposPlantilla(campos)
  const libro = XLSX.utils.book_new()
  const ws = XLSX.utils.aoa_to_sheet([cs.map(encabezado), ...(filas || []).map(f => cs.map(c => valorPlantilla(c, f[c.k], cat)))])
  // Texto para que Excel no le quite el cero inicial a cédulas, RUC ni códigos
  for (const [i, c] of cs.entries()) if (!c.tipo || c.tipo === 'texto') for (let r = 1; r <= (filas || []).length; r++) { const ref = XLSX.utils.encode_cell({ r, c: i }); if (ws[ref]) ws[ref].t = 's' }
  ws['!cols'] = cs.map(c => ({ wch: Math.max(14, c.n.length + 4) }))
  XLSX.utils.book_append_sheet(libro, ws, 'Plantilla')
  const ins = XLSX.utils.aoa_to_sheet([
    [`PLANTILLA DE ${titulo.toUpperCase()}`], ['Llene una fila por registro en la hoja “Plantilla”, sin cambiar los títulos. Las columnas con * son obligatorias.'],
    ['Si el registro ya existe (se reconoce por su código, cédula, RUC o nombre), se actualiza en vez de duplicarse. Las celdas vacías no borran lo que ya está guardado.'],
    [filas ? 'Esta plantilla viene con lo que hay guardado: corrija lo que necesite (puede borrar las filas que no cambia) y vuelva a cargarla.' : 'Para corregir muchos registros a la vez use “Plantilla con los datos actuales”.'],
    [`Si no llena “${cs.find(c => c.k === campoActivo)?.n || 'Activo'}”, los registros nuevos quedan activos. Escriba cédulas y RUC como texto para no perder el cero inicial.`], [],
    ['COLUMNA', 'OBLIGATORIA', 'CÓMO LLENARLA', 'AYUDA'], ...cs.map(c => [c.n, c.requerido ? (c.si ? 'SOLO EN ALGUNOS CASOS' : 'SÍ') : '', comoLlenar(c, cat), c.ayuda || ''])])
  ins['!cols'] = [{ wch: 34 }, { wch: 12 }, { wch: 70 }, { wch: 60 }]
  XLSX.utils.book_append_sheet(libro, ins, 'Instrucciones')
  XLSX.writeFile(libro, `plantilla_${tabla}.xlsx`)
}

function convertir(c: DefCampo, v: unknown, cat: Catalogos): { v?: unknown; error?: string } {
  if (v === null || v === undefined || (typeof v === 'string' && v.trim() === '')) return {}
  if (c.tipo === 'seleccion') {
    const t = nrm(v), ops = c.opciones!(cat)
    const o = ops.find(x => nrm(x.n) === t || nrm(x.k) === t) || ops.find(x => nrm(x.n).startsWith(t + ' ·') || nrm(x.n).split(' · ')[0] === t)
    return o ? { v: o.k } : { error: `${c.n}: “${v}” no está en la lista` }
  }
  if (c.tipo === 'varios') {
    const ops = c.opciones!(cat), ks: string[] = []
    for (const t of String(v).split(/[,;|/]+/).map(nrm).filter(Boolean)) {
      const o = ops.find(x => nrm(x.n) === t || nrm(x.k) === t)
      if (!o) return { error: `${c.n}: “${t}” no está en la lista` }
      if (!ks.includes(o.k)) ks.push(o.k)
    }
    return { v: ks }
  }
  if (c.tipo === 'si_no') {
    const t = nrm(v)
    if (['si', 's', 'x', '1', 'true', 'verdadero', 'activo'].includes(t)) return { v: true }
    if (['no', 'n', '0', 'false', 'falso', 'inactivo'].includes(t)) return { v: false }
    return { error: `${c.n}: escriba SI o NO` }
  }
  if (c.tipo === 'fecha' || c.tipo === 'mes') {
    let d: string | null = null
    if (v instanceof Date && !isNaN(v.getTime())) d = iso(v)
    else if (typeof v === 'number') { const p = XLSX.SSF.parse_date_code(v); if (p) d = `${p.y}-${String(p.m).padStart(2, '0')}-${String(p.d).padStart(2, '0')}` }
    else {
      const t = String(v).trim(); let m
      if ((m = t.match(/^(\d{1,2})[/-](\d{1,2})[/-](\d{4})$/))) d = `${m[3]}-${m[2].padStart(2, '0')}-${m[1].padStart(2, '0')}`
      else if ((m = t.match(/^(\d{4})-(\d{1,2})-(\d{1,2})$/))) d = `${m[1]}-${m[2].padStart(2, '0')}-${m[3].padStart(2, '0')}`
      else if (c.tipo === 'mes' && (m = t.match(/^(\d{1,2})[/-](\d{4})$/))) d = `${m[2]}-${m[1].padStart(2, '0')}-01`
    }
    if (!d) return { error: `${c.n}: “${v}” no es una fecha (use dd/mm/aaaa)` }
    return { v: c.tipo === 'mes' ? d.slice(0, 7) + '-01' : d }
  }
  if (c.tipo === 'numero') {
    const n = typeof v === 'number' ? v : Number(String(v).replace(/\s/g, '').replace(',', '.'))
    return isNaN(n) ? { error: `${c.n}: “${v}” no es un número` } : { v: n }
  }
  let t = typeof v === 'number' ? String(v) : String(v).trim()
  // Excel quita el cero inicial de cédulas y RUC escritos como número
  if (typeof v === 'number' && /cedula/.test(c.k) && t.length === 9) t = '0' + t
  if (typeof v === 'number' && c.k === 'ruc' && t.length === 12) t = '0' + t
  if (c.mayusculas) t = t.toUpperCase()
  return { v: t }
}

async function leerPlantilla(f: File, campos: DefCampo[], cat: Catalogos, filas: Fila[], claves: string[], campoActivo: string, nuevo?: Fila, filtro?: Record<string, string>,
  validar?: (fila: Fila) => string | null): Promise<FilaCarga[]> {
  const libro = XLSX.read(await f.arrayBuffer(), { cellDates: true })
  const ws = libro.Sheets['Plantilla'] || libro.Sheets[libro.SheetNames[0]]
  const datos = XLSX.utils.sheet_to_json<Record<string, unknown>>(ws, { defval: '', raw: true })
  if (!datos.length) throw new Error('La hoja “Plantilla” está vacía.')
  const cs = camposPlantilla(campos)
  const cols = Object.keys(datos[0])
  const colDe = (c: DefCampo) => cols.find(h => nrm(h.replace(/\*\s*$/, '')) === nrm(c.n))
  const faltan = cs.filter(c => c.requerido && !colDe(c))
  if (faltan.length) throw new Error('Faltan las columnas: ' + faltan.map(c => c.n).join(', ') + '. Use la plantilla descargada.')
  const vistos = new Map<string, number>()
  const salida: FilaCarga[] = []
  datos.forEach((r, i) => {
    if (Object.values(r).every(v => v === '' || v === null)) return
    const fila: FilaCarga = { n: i + 2, datos: {}, clave: '' }
    const errores: string[] = []
    for (const c of cs) {
      const col = colDe(c); if (!col) continue
      const x = convertir(c, r[col], cat)
      if (x.error) errores.push(x.error); else if (x.v !== undefined) fila.datos[c.k] = x.v
    }
    const kc = claves.find(k => fila.datos[k] !== undefined && fila.datos[k] !== '')
    fila.clave = kc ? String(fila.datos[kc]) : ''
    const existe = claves.map(k => fila.datos[k] !== undefined && fila.datos[k] !== '' ? filas.find(x => nrm(x[k]) === nrm(fila.datos[k])) : undefined).find(Boolean)
    if (existe) fila.id = existe.id
    else {
      Object.assign(fila.datos, { ...(nuevo || {}), ...fila.datos, ...(filtro || {}) })
      for (const c of cs) if (c.requerido && (!c.si || c.si(fila.datos)) && (fila.datos[c.k] === undefined || fila.datos[c.k] === '')) errores.push(`Falta ${c.n}`)
      if (fila.datos[campoActivo] === undefined && cs.some(c => c.k === campoActivo)) fila.datos[campoActivo] = true
    }
    const err = validar?.({ ...(existe || {}), ...fila.datos })
    if (err) errores.push(err)
    if (kc) { const k = kc + ':' + nrm(fila.datos[kc]); if (vistos.has(k)) errores.push(`Repetido con la fila ${vistos.get(k)}`); else vistos.set(k, fila.n) }
    if (errores.length) fila.error = errores.join(' · ')
    salida.push(fila)
  })
  if (!salida.length) throw new Error('La hoja “Plantilla” no tiene filas con datos.')
  return salida
}

function ModalCarga({ filas, titulo, tabla, onCerrar, onListo }: { filas: FilaCarga[]; titulo: string; tabla: string; onCerrar: () => void; onListo: (ok: number, mal: number) => void }) {
  const [estado, setEstado] = useState<Record<number, string>>({})
  const [ocupado, setOcupado] = useState(false)
  const validas = filas.filter(f => !f.error)
  const nuevos = validas.filter(f => !f.id).length, act = validas.length - nuevos
  async function guardar() {
    setOcupado(true)
    let bien = 0, mal = 0
    const est: Record<number, string> = {}
    for (const f of validas) {
      const r = f.id ? await supabase.from(tabla).update(f.datos).eq('id', f.id).select('id') : await supabase.from(tabla).insert(f.datos).select('id')
      if (r.error || !r.data?.length) { mal++; est[f.n] = r.error ? mensajeError(r.error) : 'Sin permiso' } else { bien++; est[f.n] = 'ok' }
      setEstado({ ...est })
    }
    setOcupado(false)
    if (!mal) onListo(bien, 0)
    else setEstado({ ...est })
  }
  const hecho = Object.keys(estado).length > 0 && !ocupado
  return (
    <Modal titulo={`Cargar plantilla · ${titulo}`} icono="fa-file-arrow-up" ancho="max-w-3xl" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={hecho ? () => onListo(Object.values(estado).filter(x => x === 'ok').length, Object.values(estado).filter(x => x !== 'ok').length) : onCerrar}>{hecho ? 'Cerrar' : 'Cancelar'}</button>
        {!hecho && <button type="button" className="btn-rojo" disabled={ocupado || !validas.length} onClick={() => void guardar()}><i className="fa-solid fa-floppy-disk" />{ocupado ? 'Guardando…' : `Guardar ${validas.length}`}</button>}</>}>
      <div className="flex flex-wrap gap-2 text-xs" data-resumen-carga>
        <Pildora tipo="ok">{nuevos} nuevo(s)</Pildora><Pildora tipo="info">{act} se actualiza(n)</Pildora>{filas.length - validas.length > 0 && <Pildora tipo="mal">{filas.length - validas.length} con error (no se guardan)</Pildora>}
      </div>
      <p className="text-xs text-slate-500">Revise antes de guardar. Las filas con error no se guardan: corríjalas en el Excel y vuelva a cargarlo.</p>
      <div className="max-h-[50vh] overflow-auto border border-slate-200 rounded-xl"><table className="w-full text-xs">
        <thead className="bg-slate-50 text-[10px] uppercase text-slate-500 sticky top-0"><tr><th className="p-2 text-left">Fila</th><th className="p-2 text-left">Registro</th><th className="p-2 text-left">Qué pasa</th></tr></thead>
        <tbody className="divide-y divide-slate-100">{filas.map(f => <tr key={f.n} data-fila={f.n}>
          <td className="p-2">{f.n}</td><td className="p-2 font-bold">{f.clave || '—'}</td>
          <td className="p-2">{f.error ? <span className="text-industrial-red">{f.error}</span> : estado[f.n] ? (estado[f.n] === 'ok' ? <Pildora tipo="ok">Guardado</Pildora> : <span className="text-industrial-red">{estado[f.n]}</span>)
            : f.id ? <Pildora tipo="info">Se actualiza</Pildora> : <Pildora tipo="ok">Nuevo</Pildora>}</td></tr>)}</tbody></table></div>
    </Modal>
  )
}

const opcionesTipos = (c: Catalogos) => c.tipos.map(t => ({ k: t.id, n: `${t.prefijo_codigo} · ${t.nombre}` }))
const opcionesEjes = (c: Catalogos) => c.ejes.map(t => ({ k: t.id, n: t.nombre }))
const opcionesConductores = (c: Catalogos) => c.conductores.filter(t => t.activo).map(t => ({ k: t.id, n: `${t.nombres} ${t.apellidos}` }))
const opcionesUsuarios = (c: Catalogos) => c.usuarios.filter(u => u.activo).map(t => ({ k: t.id, n: t.nombre_completo }))
const opcionesClientes = (c: Catalogos) => c.clientes.filter(x => x.activo).map(x => ({ k: x.id, n: x.nombre }))
const opcionesCentros = (c: Catalogos) => c.centros.filter(x => x.activo).map(x => ({ k: x.id, n: `${x.codigo} · ${x.nombre}` }))
const opcionesTecnicos = (c: Catalogos) => c.tecnicos.map(x => ({ k: x.id, n: `${x.codigo} · ${x.nombres}` }))
const opcionesFijas = (l: { k: string; n: string }[]) => () => l

export const Vehiculos = () => <PantallaCatalogo tabla="vehiculos" titulo="Vehículos (flota)" orden="codigo" campoActivo="__" plantilla={['codigo']}
  subtitulo="La flota la usan todos los módulos: OT, bodega, preventivos y reportes."
  nuevo={{ propiedad: 'propio', estado: 'activo' }}
  validar={f => f.propiedad === 'rentado' && !f.cliente_id ? 'Una unidad rentada debe tener su cliente.' : null}
  campos={[
    { k: 'codigo', n: 'Código', requerido: true, mayusculas: true },
    { k: 'placa', n: 'Placa', mayusculas: true },
    { k: 'tipo_vehiculo_id', n: 'Tipo', tipo: 'seleccion', opciones: opcionesTipos, requerido: true },
    { k: 'configuracion_ejes_id', n: 'Configuración', tipo: 'seleccion', opciones: opcionesEjes, enLista: false },
    { k: 'marca', n: 'Marca' }, { k: 'modelo', n: 'Modelo' }, { k: 'anio', n: 'Año modelo', tipo: 'numero', enLista: false },
    { k: 'tonelaje', n: 'Tonelaje (t)', tipo: 'numero', enLista: false }, { k: 'capacidad_bines', n: 'Capacidad de bines', tipo: 'numero', enLista: false },
    { k: 'fecha_ingreso_flota', n: 'Ingreso a la flota (mes y año)', tipo: 'mes', ayuda: 'Sirve para calcular la edad de la unidad.' },
    { k: '_edad', n: 'Edad', si: () => false, mostrar: f => edad(f.fecha_ingreso_flota) },
    { k: 'propiedad', n: 'Propiedad', tipo: 'seleccion', requerido: true, opciones: opcionesFijas([{ k: 'propio', n: 'Propio' }, { k: 'rentado', n: 'Rentado a cliente' }]) },
    { k: 'cliente_id', n: 'Cliente', tipo: 'seleccion', opciones: opcionesClientes, si: f => f.propiedad === 'rentado', requerido: true,
      ayuda: 'El gasto de las unidades rentadas va al centro de costo MNTOPL3RAS y no entra al costo por km.' },
    { k: 'centro_costo_id', n: 'Centro de costo', tipo: 'seleccion', opciones: opcionesCentros, si: f => f.propiedad !== 'rentado' },
    { k: 'nombre_hunter', n: 'Nombre en Hunter', enLista: false, ayuda: 'Como aparece la columna de esta unidad en el reporte de odómetro de Hunter (ej. DC001--GBP1502).' },
    { k: 'numero_chasis', n: 'Chasis', enLista: false }, { k: 'numero_motor', n: 'Motor', enLista: false }, { k: 'color', n: 'Color', enLista: false },
    { k: 'conductor_asignado_id', n: 'Chofer asignado', tipo: 'seleccion', opciones: opcionesConductores, enLista: false },
    { k: 'lectura_actual', n: 'Km / horómetro actual', tipo: 'numero', mostrar: (f, c) => lectura(f.lectura_actual, c.tipos.find(t => t.id === f.tipo_vehiculo_id)?.unidad_medida) },
    { k: 'estado', n: 'Estado', tipo: 'seleccion', requerido: true, opciones: opcionesFijas(ESTADOS_VEHICULO) },
    { k: 'estado_desde', n: 'En ese estado desde', tipo: 'fecha', ayuda: 'Al cambiar el estado, ponga la fecha del cambio (vacío = hoy). Las fechas de parada quedan en el historial.' },
    { k: 'observaciones', n: 'Observaciones', tipo: 'parrafo', enLista: false }
  ]} />

export const Conductores = () => <PantallaCatalogo tabla="conductores" titulo="Choferes" orden="apellidos" plantilla={['cedula']}
  campos={[
    { k: 'cedula', n: 'Cédula', requerido: true }, { k: 'nombres', n: 'Nombres', requerido: true }, { k: 'apellidos', n: 'Apellidos', requerido: true },
    { k: 'telefono', n: 'Celular (WhatsApp)' }, { k: 'correo', n: 'Correo', enLista: false }, { k: 'tipo_licencia', n: 'Licencia' },
    { k: 'licencia_vence', n: 'Licencia vence', tipo: 'fecha' }, { k: 'activo', n: 'Activo', tipo: 'si_no' }
  ]} />

export const Tecnicos = () => <PantallaCatalogo tabla="tecnicos" titulo="Técnicos" orden="codigo" permiso="maestro" plantilla={['codigo', 'cedula']}
  subtitulo="Vincule cada técnico con su usuario para que vea su perfil, sus OT, su historial y su producción."
  nuevo={{ especialidad: 'mecanica', jornada_horas: '8' }}
  campos={[
    { k: 'codigo', n: 'Código', requerido: true, mayusculas: true, ayuda: 'Corto y único, ej. M01 o S03. Sale en sus observaciones y en la producción.' },
    { k: 'nombres', n: 'Nombre completo', requerido: true },
    { k: 'especialidad', n: 'Especialidad', tipo: 'seleccion', requerido: true, opciones: opcionesFijas(ESPECIALIDADES) },
    { k: 'cargo', n: 'Cargo' },
    { k: 'jornada_horas', n: 'Jornada (horas/día)', tipo: 'numero', requerido: true },
    { k: 'cedula', n: 'Cédula', enLista: false }, { k: 'telefono', n: 'Celular' },
    { k: 'contacto_emergencia', n: 'Contacto de emergencia', enLista: false, ayuda: 'El técnico también puede actualizarlo desde su perfil.' },
    { k: 'fecha_ingreso', n: 'Fecha de ingreso', tipo: 'fecha', enLista: false, ayuda: 'Para el saldo de vacaciones.' },
    { k: 'turno_id', n: 'Turno base (lunes a viernes)', tipo: 'seleccion', enLista: false, opciones: c => c.turnos.filter(t => t.activo).map(t => ({ k: t.id, n: nombreTurno(t) })) },
    { k: 'saldo_vacaciones_inicial', n: 'Saldo de vacaciones al arranque (días)', tipo: 'numero', enLista: false, ayuda: 'Días de vacaciones pendientes a la fecha de abajo. Desde ahí se suman 15 días por año y se resta lo tomado.' },
    { k: 'saldo_vacaciones_fecha', n: 'Fecha de ese saldo', tipo: 'fecha', enLista: false },
    { k: 'saldo_libres_inicial', n: 'Días libres a favor al arranque', tipo: 'numero', enLista: false, ayuda: 'Feriados trabajados que todavía no se han devuelto.' },
    { k: 'supervisor_titular', n: 'Supervisor de taller titular', tipo: 'si_no', enLista: false, ayuda: 'Marque a los supervisores titulares (133). El día que uno de ellos está libre, quien lo reemplaza (marcado en la asistencia como «Supervisor de reemplazo») cuenta al 100 % en su productividad.' },
    { k: 'usuario_id', n: 'Usuario vinculado', tipo: 'seleccion', opciones: opcionesUsuarios, mostrar: (f, c) => c.usuarios.find(u => u.id === f.usuario_id)?.nombre_completo || '—' },
    { k: 'activo', n: 'Activo', tipo: 'si_no' }
  ]}
  ayuda="La tarifa interna por hora está en la pestaña Tarifas: solo la ve quien tiene el permiso de ver costos." />

export function Tarifas() {
  const [ver, setVer] = useState(0)
  const [abrir, setAbrir] = useState(false)
  return (
    <div className="space-y-3">
      <div className="flex justify-end"><button type="button" className="btn-gris" onClick={() => setAbrir(true)}><i className="fa-solid fa-users" />Misma tarifa para todos</button></div>
      <TablaTarifas key={ver} />
      {abrir && <ModalTarifaGeneral onCerrar={() => setAbrir(false)} onListo={() => { setAbrir(false); setVer(v => v + 1) }} />}
    </div>
  )
}

/** Pone la misma tarifa a todos los técnicos activos (o a los de una especialidad) desde una fecha. */
function ModalTarifaGeneral({ onCerrar, onListo }: { onCerrar: () => void; onListo: () => void }) {
  const toast = useToast()
  const [v, setV] = useState({ tarifa: '', desde: hoyISO(), esp: '', obs: '' })
  const [tecs, setTecs] = useState<{ id: string; codigo: string; nombres: string; especialidad: string }[] | null>(null)
  const [error, setError] = useState('')
  const [ocupado, setOcupado] = useState(false)
  useEffect(() => { supabase.from('tecnicos').select('id, codigo, nombres, especialidad').eq('activo', true).order('codigo').then(r => setTecs((r.data || []) as { id: string; codigo: string; nombres: string; especialidad: string }[])) }, [])
  const elegidos = (tecs || []).filter(t => !v.esp || t.especialidad === v.esp || (v.esp !== 'friccion' && t.especialidad === 'ambas'))
  async function guardar() {
    setError('')
    const tarifa = Number(v.tarifa.replace(',', '.'))
    if (v.tarifa.trim() === '' || !(tarifa >= 0)) { setError('Escriba la tarifa por hora.'); return }
    if (!v.desde) { setError('Elija desde qué fecha rige.'); return }
    if (!elegidos.length) { setError('No hay técnicos activos con esa especialidad.'); return }
    setOcupado(true)
    try {
      // Si un técnico ya tiene tarifa con esa misma fecha, se corrige; si no, se agrega (el historial anterior no cambia)
      const ya = ok(await supabase.from('tarifas_tecnico').select('id, tecnico_id').eq('vigente_desde', v.desde).eq('anulado', false).in('tecnico_id', elegidos.map(t => t.id))) as { id: string; tecnico_id: string }[]
      const obs = v.obs.trim() || 'Tarifa general'
      for (const x of ya) ok(await supabase.from('tarifas_tecnico').update({ tarifa_hora: tarifa, observacion: obs }).eq('id', x.id))
      const nuevos = elegidos.filter(t => !ya.some(x => x.tecnico_id === t.id)).map(t => ({ tecnico_id: t.id, tarifa_hora: tarifa, vigente_desde: v.desde, observacion: obs }))
      if (nuevos.length) ok(await supabase.from('tarifas_tecnico').insert(nuevos))
      toast('Tarifa puesta', `$${tarifa.toFixed(2)} por hora a ${elegidos.length} técnico(s) desde ${v.desde.split('-').reverse().join('/')}`)
      onListo()
    } catch (e) { setError(mensajeError(e)) } finally { setOcupado(false) }
  }
  return (
    <Modal titulo="Misma tarifa para todos" icono="fa-users" ancho="max-w-lg" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>Cancelar</button><button type="button" className="btn-rojo" disabled={ocupado || !tecs} onClick={() => void guardar()}>Poner a {elegidos.length} técnico(s)</button></>}>
      <div className="grid grid-cols-2 gap-3">
        <Campo etiqueta="Tarifa por hora (USD)"><input className="campo-texto" aria-label="Tarifa general" inputMode="decimal" value={v.tarifa} onChange={e => setV({ ...v, tarifa: e.target.value })} /></Campo>
        <Campo etiqueta="Vigente desde"><input type="date" className="campo-texto" aria-label="Vigente desde" value={v.desde} onChange={e => setV({ ...v, desde: e.target.value })} /></Campo>
      </div>
      <Campo etiqueta="¿A quiénes?"><select className="campo-texto" aria-label="A quiénes" value={v.esp} onChange={e => setV({ ...v, esp: e.target.value })}>
        <option value="">Todos los técnicos activos</option>{ESPECIALIDADES.filter(x => x.k !== 'ambas').map(x => <option key={x.k} value={x.k}>Solo {x.n.replace(' (sueldo fijo)', '').toLowerCase()}</option>)}</select></Campo>
      <Campo etiqueta="Observación"><input className="campo-texto" value={v.obs} onChange={e => setV({ ...v, obs: e.target.value })} placeholder="Ej. Tarifa 2027" /></Campo>
      <p className="text-xs text-slate-500">{tecs ? `${elegidos.length} técnico(s): ${elegidos.map(t => t.codigo).join(', ')}` : 'Cargando técnicos…'}</p>
      <p className="text-[11px] text-slate-500">Se agrega como tarifa nueva desde esa fecha: las OT anteriores conservan su tarifa. Después puede cambiar la de un técnico en particular con Nuevo.</p>
      {error && <Aviso tipo="mal">{error}</Aviso>}
    </Modal>
  )
}

const TablaTarifas = () => <PantallaCatalogo tabla="tarifas_tecnico" titulo="Tarifas internas por hora" orden="vigente_desde" permiso="maestro" campoActivo="__"
  nuevo={{ vigente_desde: hoyISO() }}
  campos={[
    { k: 'tecnico_id', n: 'Técnico', tipo: 'seleccion', requerido: true, opciones: opcionesTecnicos },
    { k: 'tarifa_hora', n: 'Tarifa por hora (USD)', tipo: 'numero', requerido: true },
    { k: 'vigente_desde', n: 'Vigente desde', tipo: 'fecha', requerido: true },
    { k: 'observacion', n: 'Observación' }
  ]}
  ayuda="Cada cambio de tarifa es un registro nuevo con su fecha: así la mano de obra de OT anteriores no cambia. Los técnicos no ven esta pantalla." />

export const Clientes = () => <PantallaCatalogo tabla="clientes" titulo="Clientes" orden="nombre" plantilla={['ruc', 'nombre']} nuevo={{ tipo: 'empresa' }}
  subtitulo="Clientes a los que se rentan unidades. Sus OT salen en el reporte por cliente para conciliar y cobrar."
  campos={[
    { k: 'nombre', n: 'Nombre o razón social', requerido: true }, { k: 'ruc', n: 'RUC o cédula' },
    { k: 'tipo', n: 'Tipo', tipo: 'seleccion', requerido: true, opciones: opcionesFijas([{ k: 'empresa', n: 'Empresa' }, { k: 'particular', n: 'Persona particular' }]) }, { k: 'contacto', n: 'Contacto' },
    { k: 'telefono', n: 'Teléfono' }, { k: 'correo', n: 'Correo', enLista: false }, { k: 'direccion', n: 'Dirección', enLista: false }, { k: 'observaciones', n: 'Observaciones', tipo: 'parrafo', enLista: false },
    { k: 'activo', n: 'Activo', tipo: 'si_no' }
  ]} />

export const CentrosCosto = () => <PantallaCatalogo tabla="centros_costo" titulo="Centros de costo" orden="codigo" permiso="maestro"
  subtitulo="Solo los vehículos de centros marcados “Entra al costo por km” aparecen en el costo por km de mecánica."
  campos={[
    { k: 'codigo', n: 'Código', requerido: true, mayusculas: true }, { k: 'nombre', n: 'Nombre', requerido: true },
    { k: 'costo_por_km', n: 'Entra al costo por km', tipo: 'si_no' },
    { k: 'es_clientes', n: 'Es el centro de clientes', tipo: 'si_no' },
    { k: 'activo', n: 'Activo', tipo: 'si_no' }
  ]} />

export const Proveedores = () => <PantallaCatalogo tabla="proveedores" titulo="Proveedores y talleres externos" orden="nombre" plantilla={['ruc', 'nombre']}
  nuevo={{ tipo: 'repuestos', tipo_contribuyente: 'sociedad', concepto_retencion: 'bienes', dias_credito: '30', criticidad: 'B' }}
  campos={[
    { k: 'nombre', n: 'Razón social', requerido: true }, { k: 'nombre_comercial', n: 'Nombre comercial (como se le conoce)', ayuda: 'Ej. TRUCKING para VERGARA OTTO LUGO. Se puede buscar por este nombre.' }, { k: 'ruc', n: 'RUC' },
    { k: 'tipo', n: 'Tipo', tipo: 'seleccion', requerido: true, opciones: opcionesFijas([{ k: 'repuestos', n: 'Repuestos' }, { k: 'taller_externo', n: 'Taller externo' }, { k: 'ambos', n: 'Ambos' }]) },
    { k: 'especialidad', n: 'Especialidad', tipo: 'seleccion', opciones: opcionesFijas(ESPECIALIDADES), si: f => f.tipo !== 'repuestos', mostrar: f => nombreTaller(f.especialidad) },
    { k: 'vende', n: 'Qué vende', tipo: 'varios', ancho: true, opciones: opcionesFijas(TIPOS_COMPRA), mostrar: f => (f.vende?.length ? (f.vende as string[]).map(nombreTipoCompra).join(', ') : 'Sin clasificar'),
      ayuda: 'Marque lo que le vende (repuestos, insumos, EPP…). Al invitar a cotizar solo aparece para esas líneas. Sin marcar = aparece para todo.' },
    { k: 'contacto', n: 'Contacto' }, { k: 'telefono', n: 'Teléfono' }, { k: 'correo', n: 'Correo', enLista: false },
    { k: 'direccion', n: 'Dirección', enLista: false }, { k: 'observaciones', n: 'Observaciones', tipo: 'parrafo', enLista: false },
    { k: 'tipo_contribuyente', n: 'Tipo de contribuyente (retención)', tipo: 'seleccion', requerido: true, enLista: false, opciones: opcionesFijas(TIPOS_CONTRIBUYENTE), ayuda: 'Define el % de retención en la cartera por pagar.' },
    { k: 'concepto_retencion', n: 'Factura normalmente', tipo: 'seleccion', requerido: true, enLista: false, opciones: opcionesFijas([{ k: 'bienes', n: 'Bienes' }, { k: 'servicios', n: 'Servicios' }]) },
    { k: 'dias_credito', n: 'Días de crédito', tipo: 'numero', enLista: false },
    { k: 'criticidad', n: 'Criticidad de pago', tipo: 'seleccion', requerido: true, opciones: opcionesFijas([{ k: 'A', n: 'A · crítico' }, { k: 'B', n: 'B · normal' }, { k: 'C', n: 'C · puede esperar' }]) },
    { k: 'activo', n: 'Activo', tipo: 'si_no' }
  ]} />

export const Complejidades = () => <PantallaCatalogo tabla="complejidades" titulo="Multiplicadores de complejidad" orden="orden" permiso="maestro"
  subtitulo="Horas del trabajo = horas estándar × cantidad × multiplicador (si el componente aplica complejidad)."
  campos={[
    { k: 'codigo', n: 'Código', requerido: true }, { k: 'nombre', n: 'Nombre', requerido: true },
    { k: 'multiplicador', n: 'Multiplicador', tipo: 'numero', requerido: true, ayuda: 'Ej. 0,8 = el trabajo toma el 80 % del tiempo estándar.' },
    { k: 'orden', n: 'Orden', tipo: 'numero' }, { k: 'activo', n: 'Activo', tipo: 'si_no' }
  ]} />

const MODOS = [{ k: 'km', n: 'Por km' }, { k: 'dias', n: 'Por tiempo (días)' }, { k: 'falla', n: 'Frecuencia de daños' }]
export const SistemasPreventivos = () => <PantallaCatalogo tabla="sistemas_preventivos" titulo="Intervalos preventivos" orden="orden" permiso="maestro"
  subtitulo="Los mismos sistemas y valores del registro de componentes del kardex. Montacarga en 0 = se calcula por tiempo."
  campos={[
    { k: 'nombre', n: 'Sistema', requerido: true }, { k: 'codigo', n: 'Código', requerido: true, enLista: false },
    { k: 'modo', n: 'Se mide', tipo: 'seleccion', requerido: true, opciones: opcionesFijas(MODOS) },
    { k: 'intervalo_cabezal', n: 'Cabezal (DC)', tipo: 'numero', si: f => f.modo !== 'falla' },
    { k: 'intervalo_plataforma', n: 'Plataforma (DP/DR)', tipo: 'numero', si: f => f.modo !== 'falla' },
    { k: 'intervalo_montacarga', n: 'Montacarga', tipo: 'numero', si: f => f.modo !== 'falla' },
    { k: 'dias_sin_km', n: 'Días si no hay km', tipo: 'numero', si: f => f.modo === 'km' },
    { k: 'pct_prematuro', n: '% prematuro', tipo: 'numero', si: f => f.modo !== 'falla', ayuda: 'Se marca prematuro si el cambio se hizo antes de este % del intervalo (0 = no medir).' },
    { k: 'registro_automatico', n: 'Registrar solo al despachar', tipo: 'si_no' },
    { k: 'incluye', n: 'Sugerir si el artículo incluye', tipo: 'parrafo', enLista: false },
    { k: 'excluye', n: '…y no incluye', tipo: 'parrafo', enLista: false },
    { k: 'km_incluye', n: 'Con km, el artículo incluye', tipo: 'parrafo', enLista: false, si: f => f.modo === 'km' },
    { k: 'km_excluye', n: 'Con km, …y no incluye', tipo: 'parrafo', enLista: false, si: f => f.modo === 'km' },
    { k: 'motivos_falla', n: 'Motivos = falla', tipo: 'parrafo', enLista: false, si: f => f.modo === 'dias' },
    { k: 'orden', n: 'Orden', tipo: 'numero', enLista: false }, { k: 'activo', n: 'Activo', tipo: 'si_no' }
  ]} />

export const ItemsChecklist = () => <PantallaCatalogo tabla="items_checklist" titulo="Checklist de accesorios y documentos" orden="orden" permiso="maestro"
  subtitulo="Se revisa al recibir la unidad en la OT y en las actas de entrega y recepción. El valor de reposición es lo que se descuenta al chofer si el accesorio se pierde."
  campos={[{ k: 'nombre', n: 'Elemento', requerido: true },
    { k: 'valor_reposicion', n: 'Valor de reposición $ (descuento si falta)', tipo: 'numero' },
    { k: 'grupo', n: 'Grupo', tipo: 'seleccion', requerido: true, opciones: () => ['Seguridad', 'Documentos', 'Exterior', 'Carga'].map(g => ({ k: g, n: g })) },
    { k: 'tipo_vehiculo_id', n: 'Solo para tipo (vacío = todos)', tipo: 'seleccion', opciones: c => c.tipos.map(t => ({ k: t.id, n: t.nombre })) },
    { k: 'orden', n: 'Orden', tipo: 'numero' }, { k: 'activo', n: 'Activo', tipo: 'si_no' }]} />

export const TiposVehiculo = () => <PantallaCatalogo tabla="tipos_vehiculo" titulo="Tipos de vehículo" orden="prefijo_codigo" permiso="maestro" campoActivo="__"
  campos={[{ k: 'prefijo_codigo', n: 'Prefijo', requerido: true, mayusculas: true }, { k: 'nombre', n: 'Nombre', requerido: true },
    { k: 'unidad_medida', n: 'Se mide en', tipo: 'seleccion', requerido: true, opciones: () => [{ k: 'km', n: 'Kilómetros' }, { k: 'horas', n: 'Horas (horómetro)' }] },
    { k: 'diagrama', n: 'Dibujo de daños', tipo: 'seleccion', requerido: true, opciones: () => ['cabezal', 'plataforma', 'recolector', 'montacargas'].map(d => ({ k: d, n: d })) }]} />

export const ConfiguracionesEjes = () => <PantallaCatalogo tabla="configuraciones_ejes" titulo="Configuraciones" orden="nombre" permiso="maestro" campoActivo="__"
  campos={[{ k: 'nombre', n: 'Nombre', requerido: true }, { k: 'numero_ejes', n: 'Ejes', tipo: 'numero', requerido: true },
    { k: 'numero_llantas', n: 'Llantas (sin repuesto)', tipo: 'numero', requerido: true }, { k: 'descripcion', n: 'Descripción' }]} />

export const Feriados = () => <PantallaCatalogo tabla="feriados" titulo="Feriados" orden="fecha" permiso="maestro"
  subtitulo="El taller trabaja los feriados; a quien trabaja un feriado se le suma un día libre para devolvérselo entre semana."
  campos={[{ k: 'fecha', n: 'Fecha', tipo: 'fecha', requerido: true }, { k: 'nombre', n: 'Feriado', requerido: true }, { k: 'activo', n: 'Activo', tipo: 'si_no' }]} />

export const TiposParado = () => <PantallaCatalogo tabla="parados_tipos" titulo="Tipos de daño de parados" orden="orden" permiso="maestro"
  subtitulo="Cada tipo tiene sus días estándar de reparación: con ellos se calcula el atraso en la tabla de parados."
  campos={[{ k: 'nombre', n: 'Tipo de daño', requerido: true, mayusculas: true }, { k: 'dias_estandar', n: 'Días estándar', tipo: 'numero', requerido: true }, { k: 'orden', n: 'Orden', tipo: 'numero' }, { k: 'activo', n: 'Activo', tipo: 'si_no' }]} />

export const UnidadesMedida = () => <PantallaCatalogo tabla="unidades_medida" titulo="Unidades de medida" orden="orden" permiso="editar_catalogos"
  subtitulo="Las medidas que se pueden elegir en las solicitudes de compra y en los insumos de la bodega de soldadura (UND, LT, GL, KG, M, M2…). No se borran: se desactivan."
  campos={[{ k: 'codigo', n: 'Código', requerido: true, mayusculas: true, ayuda: 'Corto, ej. KG, M2, ROLLO. Es lo que sale en la solicitud.' },
    { k: 'nombre', n: 'Nombre', requerido: true, ayuda: 'Ej. Kilogramo, Metro cuadrado.' }, { k: 'orden', n: 'Orden', tipo: 'numero' }, { k: 'activo', n: 'Activo', tipo: 'si_no' }]}
  nuevo={{ activo: true, orden: '100' }} />

export const ComponentesFicha = () => <PantallaCatalogo tabla="componentes_ficha" titulo="Componentes de la ficha técnica" orden="orden" permiso="maestro"
  subtitulo="Lo que se anota en la ficha técnica de cada modelo (aceites, filtros…). “Se cambia con” une el componente con el mantenimiento preventivo: así Compras sabe cuánto piden los mantenimientos próximos."
  campos={[{ k: 'nombre', n: 'Componente', requerido: true, mayusculas: true }, { k: 'tipo', n: 'Tipo', tipo: 'seleccion', requerido: true, opciones: () => TIPOS_COMPONENTE },
    { k: 'unidad', n: 'Unidad', requerido: true, mayusculas: true, ayuda: 'L para líquidos, UND para filtros' },
    { k: 'sistema', n: 'Se cambia con', tipo: 'seleccion', opciones: () => SISTEMAS_FICHA, ayuda: 'Vacío = solo cuando se necesite' },
    { k: 'orden', n: 'Orden', tipo: 'numero' }, { k: 'activo', n: 'Activo', tipo: 'si_no' }]} nuevo={{ tipo: 'filtro', unidad: 'UND', activo: true }} />
