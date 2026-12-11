import { useEffect, useState } from 'react'
import { supabase, ok, mensajeError } from '../lib/supabase'
import { useSesion, DOMINIO_INTERNO, tienePermiso } from '../lib/sesion'
import { invalidarCatalogos } from '../lib/catalogos'
import { PERMISOS_EXTRA, ROLES } from '../lib/formato'
import type { PermisoExtra, Usuario } from '../lib/tipos'
import { Aviso, Campo, Cargando, Modal, Pildora, useToast } from '../components/ui'
import * as XLSX from 'xlsx'
import { llamarApiUsuarios } from '../components/MiCuenta'

const llamarApi = llamarApiUsuarios

/** Elegir un permiso y marcar a qué usuarios se les da (067). Los que lo tienen por su rol salen marcados y fijos. */
function PermisoAVarios({ lista, yo, onCerrar, onListo }: { lista: Usuario[]; yo?: string; onCerrar: () => void; onListo: () => void }) {
  const toast = useToast()
  const [perm, setPerm] = useState<PermisoExtra>('lineas_ot')
  const [q, setQ] = useState('')
  const usuarios = lista.filter(u => u.activo && u.rol !== 'proveedor')
  const porRol = (u: Usuario) => tienePermiso({ ...u, permisos_extra: [] }, perm)
  const [marcados, setMarcados] = useState<Set<string>>(new Set())
  useEffect(() => { setMarcados(new Set(usuarios.filter(u => (u.permisos_extra || []).includes(perm)).map(u => u.id))) }, [perm, lista])
  const cambios = usuarios.filter(u => !porRol(u) && marcados.has(u.id) !== (u.permisos_extra || []).includes(perm))
  const [guardando, setGuardando] = useState(false)
  const info = PERMISOS_EXTRA.find(p => p.k === perm)
  const t = sinTilde(q)
  async function guardar() {
    setGuardando(true)
    try {
      for (const u of cambios) {
        const ext = (u.permisos_extra || []).filter(x => x !== perm)
        ok(await supabase.from('usuarios').update({ permisos_extra: marcados.has(u.id) ? [...ext, perm] : ext }).eq('id', u.id))
      }
      toast('Permisos guardados', `“${info?.n}”: ${cambios.length} usuario(s) cambiado(s).`); onListo()
    } catch (e) { toast('No se pudo guardar', mensajeError(e), 'alerta') } finally { setGuardando(false) }
  }
  return (
    <Modal titulo="Dar un permiso a varios usuarios" icono="fa-user-check" ancho="max-w-2xl" onCerrar={onCerrar}
      pie={<><button className="btn-gris" onClick={onCerrar}>Cancelar</button>
        <button className="btn-azul" data-guardar-permiso-varios disabled={!cambios.length || guardando} onClick={guardar}><i className="fa-solid fa-floppy-disk" />{guardando ? 'Guardando…' : `Guardar (${cambios.length} cambio(s))`}</button></>}>
      <div className="space-y-3 text-xs" data-permiso-varios-ventana>
        <Campo etiqueta="Permiso">
          <select className="campo-texto" aria-label="Permiso a dar" value={perm} onChange={e => setPerm(e.target.value as PermisoExtra)}>
            {PERMISOS_EXTRA.map(p => <option key={p.k} value={p.k}>{p.n}</option>)}</select>
        </Campo>
        {info && <p className="text-slate-500">{info.d}</p>}
        <input className="campo-texto" aria-label="Buscar en la lista" placeholder="Buscar usuario…" value={q} onChange={e => setQ(e.target.value)} />
        <div className="max-h-[45vh] overflow-y-auto divide-y divide-slate-100 border border-slate-200 rounded-2xl">
          {usuarios.filter(u => !t || sinTilde(`${u.nombre_completo} ${ROLES.find(r => r.k === u.rol)?.n || ''}`).includes(t)).map(u => { const fijo = porRol(u)
            return <label key={u.id} className={'flex items-center gap-2 px-3 py-2 ' + (fijo ? 'text-slate-400' : 'cursor-pointer hover:bg-slate-50')} data-usuario-permiso={u.nombre_completo}>
              <input type="checkbox" disabled={fijo} checked={fijo || marcados.has(u.id)} onChange={e => { const m = new Set(marcados); if (e.target.checked) m.add(u.id); else m.delete(u.id); setMarcados(m) }} />
              <span className="flex-1 font-bold text-slate-700">{u.nombre_completo}{u.id === yo ? ' (usted)' : ''}</span>
              <span className="text-[10px]">{ROLES.find(r => r.k === u.rol)?.n}{fijo ? ' · lo tiene por su rol' : ''}</span>
            </label> })}
        </div>
      </div>
    </Modal>
  )
}

/** Usuarios, roles y permisos extra (sección 2). Solo el maestro. */
export default function Usuarios() {
  const { perfil } = useSesion()
  const toast = useToast()
  const [lista, setLista] = useState<Usuario[] | null>(null)
  const [nuevo, setNuevo] = useState<{ usuario: string; nombre_completo: string; rol: string; clave: string; telefono: string; proveedor_id?: string; taller?: string } | null>(null)
  const [provs, setProvs] = useState<{ id: string; nombre: string; ruc: string | null }[]>([])
  const [clave, setClave] = useState<{ u: Usuario; clave: string } | null>(null)
  const [error, setError] = useState('')
  const [carga, setCarga] = useState<FilaUsuario[] | null>(null)
  const [q, setQ] = useState('')
  const [rolF, setRolF] = useState('')
  const [estF, setEstF] = useState<'todos' | 'activos' | 'inactivos'>('todos')
  const [varios, setVarios] = useState(false)

  const cargar = async () => setLista(ok(await supabase.from('usuarios').select('*').order('nombre_completo')) as Usuario[])
  useEffect(() => { cargar(); supabase.from('proveedores').select('id, nombre, ruc').eq('activo', true).order('nombre').then(r => setProvs((r.data || []) as any)) }, [])
  if (!lista) return <Cargando />
  const t = sinTilde(q)
  const vis = lista.filter(u => (!rolF || u.rol === rolF) && (estF === 'todos' || (estF === 'activos') === u.activo)
    && (!t || sinTilde(`${u.nombre_completo} ${u.correo.replace('@' + DOMINIO_INTERNO, '')} ${u.telefono || ''} ${provs.find(p => p.id === u.proveedor_id)?.nombre || ''} ${ROLES.find(r => r.k === u.rol)?.n || ''}`).includes(t)))

  async function actualizar(u: Usuario, c: Partial<Usuario>, texto: string) {
    setError('')
    if (u.id === perfil?.id && ((c.rol && c.rol !== 'maestro') || c.activo === false)) { setError('No puede quitarse a sí mismo el rol de maestro ni desactivarse.'); return }
    const r = await supabase.from('usuarios').update(c).eq('id', u.id)
    if (r.error) setError(mensajeError(r.error)); else { toast('Usuario actualizado', texto); invalidarCatalogos(); cargar() }
  }
  const alternarPermiso = (u: Usuario, p: PermisoExtra) => {
    const tiene = (u.permisos_extra || []).includes(p)
    const permisos = tiene ? u.permisos_extra.filter(x => x !== p) : [...(u.permisos_extra || []), p]
    actualizar(u, { permisos_extra: permisos }, `${u.nombre_completo}: ${tiene ? 'se quitó' : 'se agregó'} el permiso “${PERMISOS_EXTRA.find(x => x.k === p)?.n}”.`)
  }

  return (
    <div className="space-y-4">
      <div className="flex flex-col sm:flex-row justify-between items-start sm:items-center gap-3">
        <div><h3 className="font-bold text-slate-800 text-sm md:text-base">Usuarios y roles</h3>
          <p className="text-xs text-slate-500 mt-0.5">Cada persona entra con su usuario y contraseña. El permiso se aplica en la base de datos, no solo en la pantalla.</p></div>
        <div className="flex flex-wrap gap-2">
          <button className="btn-gris" onClick={descargarPlantillaUsuarios}><i className="fa-solid fa-file-arrow-down" />Descargar plantilla</button>
          {perfil?.rol === 'maestro' && <button className="btn-gris" data-descargar-usuarios onClick={() => descargarUsuariosActuales(lista, provs)} title="Excel con todos los usuarios y sus datos actuales. Las contraseñas no se pueden leer (se guardan cifradas): escriba una en “Contraseña nueva” y vuelva a cargar el archivo para cambiarla."><i className="fa-solid fa-users-viewfinder" />Descargar usuarios actuales</button>}
          <label className="btn-gris cursor-pointer"><i className="fa-solid fa-file-arrow-up" />Cargar plantilla
            <input type="file" accept=".xlsx,.xls" className="hidden" aria-label="Cargar plantilla de usuarios" onChange={async e => { const f = e.target.files?.[0]; e.target.value = ''; if (!f) return
              try { setCarga(await leerPlantillaUsuarios(f, lista, provs)) } catch (x) { toast('No se pudo leer el archivo', (x as Error).message, 'alerta') } }} /></label>
          {perfil?.rol === 'maestro' && <button className="btn-gris" data-permiso-varios onClick={() => setVarios(true)}><i className="fa-solid fa-user-check" />Dar un permiso a varios</button>}
          <button className="btn-rojo" onClick={() => { setError(''); setNuevo({ usuario: '', nombre_completo: '', rol: 'tecnico', clave: '', telefono: '' }) }}><i className="fa-solid fa-user-plus" />Nuevo usuario</button>
        </div>
      </div>

      <details className="bg-slate-50 rounded-2xl border border-slate-200 text-xs">
        <summary className="px-3 py-2 font-bold text-industrial-navy cursor-pointer">¿Qué hace cada rol?</summary>
        <div className="grid grid-cols-1 md:grid-cols-2 xl:grid-cols-3 gap-3 p-3 pt-0">
          {ROLES.map(r => <div key={r.k} className="bg-white p-3 rounded-2xl border border-slate-200"><p className="font-extrabold text-industrial-navy">{r.n}</p><p className="text-slate-500 text-[11px]">{r.d}</p></div>)}
        </div>
      </details>
      {error && <Aviso tipo="mal">{error}</Aviso>}
      {varios && <PermisoAVarios lista={lista} yo={perfil?.id} onCerrar={() => setVarios(false)} onListo={() => { setVarios(false); invalidarCatalogos(); cargar() }} />}

      <div className="flex flex-wrap items-center gap-2" data-filtros-usuarios>
        <input className="campo-texto w-full sm:w-80" aria-label="Buscar usuario" placeholder="Buscar por nombre, usuario, RUC o proveedor…" value={q} onChange={e => setQ(e.target.value)} />
        <select className="campo-texto w-auto" aria-label="Filtrar por rol" value={rolF} onChange={e => setRolF(e.target.value)}>
          <option value="">Todos los roles ({lista.length})</option>
          {ROLES.map(r => <option key={r.k} value={r.k}>{r.n} ({lista.filter(u => u.rol === r.k).length})</option>)}
        </select>
        <select className="campo-texto w-auto" aria-label="Filtrar por estado" value={estF} onChange={e => setEstF(e.target.value as typeof estF)}>
          <option value="todos">Activos e inactivos</option><option value="activos">Solo activos</option><option value="inactivos">Solo inactivos</option>
        </select>
        <span className="text-xs text-slate-500">{vis.length} de {lista.length}</span>
        {(q || rolF || estF !== 'todos') && <button type="button" className="text-industrial-blue text-xs font-bold hover:underline" onClick={() => { setQ(''); setRolF(''); setEstF('todos') }}>Quitar filtros</button>}
      </div>

      <div className="bg-white rounded-2xl shadow-sm border border-slate-200 overflow-hidden">
        <div className="overflow-x-auto custom-scrollbar">
          <table className="w-full text-left border-collapse text-xs md:text-sm">
            <thead><tr className="bg-slate-100/80 text-slate-600 uppercase tracking-wider font-semibold border-b border-slate-200 text-[11px]">
              <th className="py-3 px-4">Nombre</th><th className="py-3 px-4">Usuario</th><th className="py-3 px-4">Rol</th><th className="py-3 px-4">Permisos extra</th><th className="py-3 px-4">Estado</th><th className="py-3 px-4 text-center">Acciones</th>
            </tr></thead>
            <tbody className="divide-y divide-slate-100">
              {vis.map(u => (
                <tr key={u.id} className={'hover:bg-slate-50 ' + (u.activo ? '' : 'text-slate-400')}>
                  <td className="py-3 px-4 font-bold">{u.nombre_completo}</td>
                  <td className="py-3 px-4 font-mono text-[11px]">{u.correo.replace('@' + DOMINIO_INTERNO, '')}
                    {(u as any).clave_cambiada_en && <span data-clave-cambiada className={'block font-sans text-[10px] ' + ((u as any).clave_cambiada_por === 'usuario' ? 'text-amber-700 font-bold' : 'text-slate-400')}>
                      <i className="fa-solid fa-key mr-1" />{(u as any).clave_cambiada_por === 'usuario' ? 'La cambió la persona' : 'La puso el maestro'} · {new Date((u as any).clave_cambiada_en).toLocaleDateString('es-EC')}</span>}</td>
                  <td className="py-3 px-4">
                    <select aria-label={`Rol de ${u.nombre_completo}`} className="bg-white border border-slate-300 rounded-xl px-2 py-1.5 text-xs font-bold" value={u.rol}
                      onChange={e => actualizar(u, { rol: e.target.value as Usuario['rol'], ...(e.target.value === 'lider_taller' ? { taller: u.taller || 'soldadura' } : {}) }, `${u.nombre_completo} ahora es ${ROLES.find(r => r.k === e.target.value)?.n}.`)}>
                      {ROLES.map(r => <option key={r.k} value={r.k}>{r.n}</option>)}
                    </select>
                    {u.rol === 'lider_taller' && <select aria-label={`Taller de ${u.nombre_completo}`} className="mt-1 block bg-white border border-slate-300 rounded-xl px-2 py-1 text-[11px]" value={u.taller || 'soldadura'}
                      onChange={e => actualizar(u, { taller: e.target.value as Usuario['taller'] }, `${u.nombre_completo} es líder de ${e.target.value === 'mecanica' ? 'mecánica' : 'soldadura'}.`)}>
                      <option value="soldadura">Taller de soldadura</option><option value="mecanica">Taller de mecánica</option></select>}
                    {u.rol === 'proveedor' && <select aria-label={`Proveedor de ${u.nombre_completo}`} className="mt-1 block bg-white border border-slate-300 rounded-xl px-2 py-1 text-[11px]" value={u.proveedor_id || ''}
                      onChange={e => actualizar(u, { proveedor_id: e.target.value || null }, `${u.nombre_completo} representa a ${provs.find(p => p.id === e.target.value)?.nombre || '—'}.`)}>
                      <option value="">— Proveedor —</option>{provs.map(p => <option key={p.id} value={p.id}>{p.nombre}</option>)}</select>}
                  </td>
                  <td className="py-3 px-4">
                    {u.rol === 'maestro' ? <span className="text-[11px] text-slate-400">Todos (maestro)</span> : (
                      <div className="flex flex-wrap gap-1">
                        {PERMISOS_EXTRA.map(p => {
                          const on = (u.permisos_extra || []).includes(p.k as PermisoExtra)
                          return <button key={p.k} title={p.d} onClick={() => alternarPermiso(u, p.k as PermisoExtra)}
                            className={'px-2 py-0.5 rounded-full text-[10px] font-bold border transition ' + (on ? 'bg-industrial-blue text-white border-industrial-blue' : 'bg-white text-slate-400 border-slate-200 hover:border-slate-400')}>
                            {on ? '✓ ' : '+ '}{p.n}</button>
                        })}
                      </div>
                    )}
                  </td>
                  <td className="py-3 px-4"><button onClick={() => actualizar(u, { activo: !u.activo }, `${u.nombre_completo} quedó ${u.activo ? 'inactivo' : 'activo'}.`)}><Pildora tipo={u.activo ? 'ok' : 'neutro'}>{u.activo ? 'Activo' : 'Inactivo'}</Pildora></button></td>
                  <td className="py-3 px-4 text-center">
                    <button className="p-1.5 bg-blue-50 text-industrial-blue hover:bg-blue-100 rounded-lg" title="Cambiar contraseña" onClick={() => setClave({ u, clave: '' })}><i className="fa-solid fa-key" /></button>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </div>
      <p className="text-[11px] text-slate-500">Toque un permiso para sumarlo o quitarlo. Desactivar un usuario le impide ingresar; su historial se conserva. Si el usuario no lleva “@”, internamente se usa usuario@{DOMINIO_INTERNO}.</p>

      {nuevo && (
        <Modal titulo="Nuevo usuario" icono="fa-user-plus" onCerrar={() => setNuevo(null)}
          pie={<><button className="btn-gris" onClick={() => setNuevo(null)}>Cancelar</button><button className="btn-azul" type="submit" form="form-usuario">Crear usuario</button></>}>
          <form id="form-usuario" className="space-y-3" onSubmit={async e => {
            e.preventDefault(); setError('')
            try { toast('Usuario creado', await llamarApi({ accion: 'crear', ...nuevo })); setNuevo(null); cargar() } catch (err) { setError((err as Error).message) }
          }}>
            <Campo etiqueta="Usuario (ej. cmora) o correo"><input required className="campo-texto" autoCapitalize="none" value={nuevo.usuario} onChange={e => setNuevo({ ...nuevo, usuario: e.target.value })} /></Campo>
            <Campo etiqueta="Nombre completo"><input required className="campo-texto" value={nuevo.nombre_completo} onChange={e => setNuevo({ ...nuevo, nombre_completo: e.target.value })} /></Campo>
            <Campo etiqueta="Rol"><select className="campo-texto" value={nuevo.rol} onChange={e => setNuevo({ ...nuevo, rol: e.target.value })}>{ROLES.map(r => <option key={r.k} value={r.k}>{r.n}</option>)}</select></Campo>
            {nuevo.rol === 'lider_taller' && <Campo etiqueta="Taller que supervisa"><select className="campo-texto" value={nuevo.taller || 'soldadura'} onChange={e => setNuevo({ ...nuevo, taller: e.target.value })}>
              <option value="soldadura">Taller de soldadura</option><option value="mecanica">Taller de mecánica</option></select></Campo>}
            {nuevo.rol === 'proveedor' && <Campo etiqueta="Proveedor al que representa"><select required className="campo-texto" value={nuevo.proveedor_id || ''} onChange={e => setNuevo({ ...nuevo, proveedor_id: e.target.value })}>
              <option value="">— Elija —</option>{provs.map(p => <option key={p.id} value={p.id}>{p.nombre}</option>)}</select></Campo>}
            <Campo etiqueta="Celular"><input className="campo-texto" value={nuevo.telefono} onChange={e => setNuevo({ ...nuevo, telefono: e.target.value })} /></Campo>
            <Campo etiqueta="Contraseña inicial (mínimo 8)" ayuda="Entréguela en persona. Los permisos extra se suman después en la tabla."><input required minLength={8} className="campo-texto" value={nuevo.clave} onChange={e => setNuevo({ ...nuevo, clave: e.target.value })} /></Campo>
            {error && <Aviso tipo="mal">{error}</Aviso>}
          </form>
        </Modal>
      )}
      {carga && <ModalCargaUsuarios filas={carga} onCerrar={() => { setCarga(null); invalidarCatalogos(); cargar() }} />}
      {clave && (
        <Modal titulo={`Cambiar contraseña · ${clave.u.nombre_completo}`} icono="fa-key" onCerrar={() => setClave(null)}
          pie={<><button className="btn-gris" onClick={() => setClave(null)}>Cancelar</button>
            <button className="btn-azul" disabled={clave.clave.length < 8} onClick={async () => { setError(''); try { toast('Contraseña cambiada', await llamarApi({ accion: 'clave', id: clave.u.id, clave: clave.clave })); setClave(null); void cargar() } catch (err) { setError((err as Error).message) } }}>Guardar</button></>}>
          <Campo etiqueta="Nueva contraseña (mínimo 8)"><input className="campo-texto" minLength={8} value={clave.clave} onChange={e => setClave({ ...clave, clave: e.target.value })} /></Campo>
          {error && <Aviso tipo="mal">{error}</Aviso>}
        </Modal>
      )}
    </div>
  )
}

// ======================================================================= Usuarios con plantilla de Excel
interface FilaUsuario { n: number; datos: Record<string, string>; tecnico?: string; proveedor?: string; error?: string; existente?: string; sinCambio?: boolean }
const COLS = ['Usuario *', 'Nombre completo *', 'Rol *', 'Contraseña inicial *', 'Celular', 'Taller (líder de taller)', 'Proveedor (rol proveedor)', 'Código de técnico (para vincular)']
const sinTilde = (v: unknown) => String(v ?? '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').trim().toLowerCase()

function descargarPlantillaUsuarios() {
  const libro = XLSX.utils.book_new()
  const ws = XLSX.utils.aoa_to_sheet([COLS]); ws['!cols'] = COLS.map(c => ({ wch: Math.max(16, c.length + 2) }))
  XLSX.utils.book_append_sheet(libro, ws, 'Plantilla')
  const ins = XLSX.utils.aoa_to_sheet([['PLANTILLA DE USUARIOS'], ['Una fila por persona. Las columnas con * son obligatorias. Los usuarios que ya existen no se tocan.'],
    ['Entregue la contraseña inicial en persona. Los permisos extra se suman después en la tabla de usuarios.'], [],
    ['COLUMNA', 'CÓMO LLENARLA'], ['Usuario', 'Sin espacios, ej. cmora (o un correo)'], ['Nombre completo', 'Como debe aparecer en el sistema'],
    ['Rol', 'Uno de: ' + ROLES.map(r => r.n).join(' | ')], ['Contraseña inicial', 'Mínimo 8 caracteres'], ['Celular', 'Opcional'],
    ['Taller (líder de taller)', 'Solo para el rol Líder de taller: Mecánica o Soldadura'], ['Proveedor (rol proveedor)', 'Solo para el rol Proveedor: el nombre o el RUC del proveedor (debe existir en Maestros → Proveedores). Si lo deja vacío, se busca por el usuario (si es el RUC) o por el nombre completo.'],
    ['Código de técnico (para vincular)', 'Opcional, para el rol Técnico: el código de su ficha (ej. M01). Queda vinculado y puede escribir observaciones.']])
  ins['!cols'] = [{ wch: 34 }, { wch: 110 }]
  XLSX.utils.book_append_sheet(libro, ins, 'Instrucciones')
  XLSX.writeFile(libro, 'plantilla_usuarios.xlsx')
}

/** Usuarios actuales (solo el maestro): sus datos de hoy en el mismo formato de la plantilla.
 *  Las contraseñas NO se pueden descargar: el sistema las guarda cifradas y nadie puede leerlas.
 *  La columna “Contraseña nueva” va vacía: lo que escriba ahí se pone como nueva contraseña al volver a cargar el archivo. */
function descargarUsuariosActuales(lista: Usuario[], provs: { id: string; nombre: string; ruc: string | null }[]) {
  const cab = ['Usuario *', 'Nombre completo *', 'Rol *', 'Contraseña nueva', 'Celular', 'Taller (líder de taller)', 'Proveedor (rol proveedor)', 'Código de técnico (para vincular)', 'Activo', 'Permisos extra', 'Contraseña cambiada']
  const filas = lista.map(u => {
    const x = u as Usuario & { clave_cambiada_en?: string; clave_cambiada_por?: string }
    return [u.correo.endsWith('@' + DOMINIO_INTERNO) ? u.correo.replace('@' + DOMINIO_INTERNO, '') : u.correo, u.nombre_completo, ROLES.find(r => r.k === u.rol)?.n || u.rol, '',
      u.telefono || '', u.taller === 'mecanica' ? 'Mecánica' : u.taller === 'soldadura' ? 'Soldadura' : '', provs.find(p => p.id === u.proveedor_id)?.nombre || '', '',
      u.activo ? 'Sí' : 'No', (u.permisos_extra || []).map(k => PERMISOS_EXTRA.find(p => p.k === k)?.n || k).join(', '),
      x.clave_cambiada_en ? `${new Date(x.clave_cambiada_en).toLocaleDateString('es-EC')} (${x.clave_cambiada_por === 'usuario' ? 'la persona' : 'el maestro'})` : '']
  })
  const libro = XLSX.utils.book_new()
  const ws = XLSX.utils.aoa_to_sheet([cab, ...filas]); ws['!cols'] = cab.map(c => ({ wch: Math.max(16, c.length + 2) }))
  XLSX.utils.book_append_sheet(libro, ws, 'Plantilla')
  const ins = XLSX.utils.aoa_to_sheet([['USUARIOS ACTUALES'], ['Datos de hoy de cada usuario. Las contraseñas no se pueden descargar: el sistema las guarda cifradas y nadie puede leerlas (ni el maestro).'],
    ['Para cambiar contraseñas: escriba la nueva (mínimo 8) en la columna “Contraseña nueva” solo en las filas que quiera, y cargue este mismo archivo con “Cargar plantilla”.'],
    ['Las filas sin contraseña nueva no se tocan. Para crear personas nuevas, agregue filas al final con su contraseña.'],
    ['Guarde este archivo en un lugar seguro y bórrelo después si escribió contraseñas.']])
  ins['!cols'] = [{ wch: 130 }]
  XLSX.utils.book_append_sheet(libro, ins, 'Instrucciones')
  XLSX.writeFile(libro, `usuarios_actuales_${new Date().toISOString().slice(0, 10)}.xlsx`)
}

// Busca el proveedor por RUC o por nombre (sin tildes, mayúsculas ni puntos: “CIA. LTDA.” = “CIA LTDA”).
const soloLetras = (v: unknown) => sinTilde(v).replace(/[^a-z0-9]/g, '')
function buscarProveedor(provs: { id: string; nombre: string; ruc: string | null }[], texto: string) {
  const t = String(texto || '').trim(); if (!t) return undefined
  const dig = t.replace(/\D/g, ''), ruc = dig.length === 12 ? '0' + dig : dig
  if (ruc.length >= 10 && ruc.length === t.replace(/[\s.-]/g, '').length) { const p = provs.find(x => (x.ruc || '').replace(/\D/g, '') === ruc); if (p) return p }
  return provs.find(x => soloLetras(x.nombre) === soloLetras(t))
}

async function leerPlantillaUsuarios(f: File, lista: Usuario[], provs: { id: string; nombre: string; ruc: string | null }[]): Promise<FilaUsuario[]> {
  const libro = XLSX.read(await f.arrayBuffer())
  const ws = libro.Sheets['Plantilla'] || libro.Sheets[libro.SheetNames[0]]
  const filas = XLSX.utils.sheet_to_json<Record<string, unknown>>(ws, { defval: '', raw: false })
  if (!filas.length) throw new Error('La hoja “Plantilla” está vacía.')
  const tecs = ((await supabase.from('tecnicos').select('id, codigo, usuario_id')).data || []) as { id: string; codigo: string; usuario_id: string | null }[]
  // La columna de contraseña puede llamarse “Contraseña inicial” (plantilla) o “Contraseña nueva” (usuarios actuales)
  const nombres = (i: number) => i === 3 ? ['contrasena inicial', 'contrasena nueva', 'clave nueva'] : [sinTilde(COLS[i].replace(/\*\s*$/, ''))]
  const col = (r: Record<string, unknown>, i: number) => { const k = Object.keys(r).find(h => nombres(i).includes(sinTilde(h.replace(/\*\s*$/, '')))); return k ? String(r[k] ?? '').trim() : '' }
  // Solo el archivo “usuarios actuales” (columna Contraseña nueva) cambia contraseñas de usuarios existentes;
  // en la plantilla en blanco un usuario existente sigue siendo un error (para no cambiar claves por accidente).
  const conClaveNueva = Object.keys(filas[0] || {}).some(h => sinTilde(h) === 'contrasena nueva')
  const vistos = new Set<string>()
  const salida: FilaUsuario[] = []
  filas.forEach((r, i) => {
    if (Object.values(r).every(v => String(v).trim() === '')) return
    const e: string[] = []
    const usuario = col(r, 0).toLowerCase(), nombre = col(r, 1), rolTxt = col(r, 2), clave = col(r, 3)
    const correo = usuario.includes('@') ? usuario : `${usuario}@${DOMINIO_INTERNO}`
    // Usuario que ya existe: solo se le cambia la contraseña si escribió una nueva (lo demás se cambia en la tabla)
    const ya = lista.find(u => u.correo.toLowerCase() === correo)
    if (ya && !conClaveNueva) e.push('Ese usuario ya existe')
    else if (ya) {
      if (vistos.has(correo)) { salida.push({ n: i + 2, datos: { usuario, nombre_completo: ya.nombre_completo, rol: ya.rol }, error: 'Usuario repetido en el archivo' }); return }
      vistos.add(correo)
      salida.push({ n: i + 2, datos: { usuario, nombre_completo: ya.nombre_completo, rol: ya.rol, clave }, existente: ya.id, sinCambio: !clave,
        error: clave && clave.length < 8 ? 'Contraseña nueva de menos de 8 caracteres' : undefined })
      return
    }
    const rol = ROLES.find(x => sinTilde(x.n) === sinTilde(rolTxt) || x.k === sinTilde(rolTxt).replace(/ /g, '_'))
    if (!usuario || /\s/.test(usuario)) e.push('Usuario vacío o con espacios')
    if (!nombre) e.push('Falta el nombre')
    if (!rol) e.push(`Rol “${rolTxt}” no existe`)
    if (clave.length < 8) e.push('Contraseña de menos de 8 caracteres')
    if (vistos.has(correo)) e.push('Usuario repetido en el archivo'); vistos.add(correo)
    const datos: Record<string, string> = { usuario, nombre_completo: nombre, rol: rol?.k || '', clave, telefono: col(r, 4) }
    if (rol?.k === 'lider_taller') { const t = sinTilde(col(r, 5)); if (t.startsWith('mec')) datos.taller = 'mecanica'; else if (!t || t.startsWith('sol')) datos.taller = 'soldadura'; else e.push('Taller: Mecánica o Soldadura') }
    let prov: string | undefined
    if (rol?.k === 'proveedor') {
      // Columna Proveedor (nombre o RUC); si está vacía, el RUC del usuario o el nombre completo
      const p = buscarProveedor(provs, col(r, 6)) || (!col(r, 6) ? buscarProveedor(provs, usuario) || buscarProveedor(provs, nombre) : undefined)
      if (p) { datos.proveedor_id = p.id; prov = p.nombre }
      else e.push(col(r, 6) ? `Proveedor “${col(r, 6)}” no está en Maestros → Proveedores` : 'No se encontró el proveedor: créelo primero en Maestros → Proveedores (con su RUC) o escriba su nombre o RUC en la columna Proveedor')
    }
    let tecnico: string | undefined
    if (col(r, 7)) { const t = tecs.find(x => sinTilde(x.codigo) === sinTilde(col(r, 7))); if (!t) e.push(`Técnico ${col(r, 7)} no existe`); else if (t.usuario_id) e.push(`El técnico ${t.codigo} ya tiene usuario`); else tecnico = t.id }
    salida.push({ n: i + 2, datos, tecnico, proveedor: prov, error: e.length ? e.join(' · ') : undefined })
  })
  if (!salida.length) throw new Error('La hoja “Plantilla” no tiene filas con datos.')
  return salida
}

function ModalCargaUsuarios({ filas, onCerrar }: { filas: FilaUsuario[]; onCerrar: () => void }) {
  const [estado, setEstado] = useState<Record<number, string>>({})
  const [ocupado, setOcupado] = useState(false)
  const validas = filas.filter(f => !f.error && !f.sinCambio)
  const nuevos = validas.filter(f => !f.existente).length, claves = validas.filter(f => f.existente).length
  const hecho = Object.keys(estado).length > 0 && !ocupado
  async function crear() {
    setOcupado(true)
    const est: Record<number, string> = {}
    for (const f of validas) {
      try {
        if (f.existente) { await llamarApi({ accion: 'clave', id: f.existente, clave: f.datos.clave }); est[f.n] = 'ok'; setEstado({ ...est }); continue }
        await llamarApi({ accion: 'crear', ...f.datos })
        if (f.tecnico) {
          const correo = f.datos.usuario.includes('@') ? f.datos.usuario : `${f.datos.usuario}@${DOMINIO_INTERNO}`
          const u = (await supabase.from('usuarios').select('id').eq('correo', correo).maybeSingle()).data as { id: string } | null
          if (u) await supabase.from('tecnicos').update({ usuario_id: u.id }).eq('id', f.tecnico)
        }
        est[f.n] = 'ok'
      } catch (e) { est[f.n] = (e as Error).message }
      setEstado({ ...est })
    }
    setOcupado(false)
  }
  return (
    <Modal titulo="Cargar plantilla · Usuarios" icono="fa-users" ancho="max-w-3xl" onCerrar={onCerrar}
      pie={<><button type="button" className="btn-gris" onClick={onCerrar}>{hecho ? 'Cerrar' : 'Cancelar'}</button>
        {!hecho && <button type="button" className="btn-rojo" disabled={ocupado || !validas.length} onClick={() => void crear()}><i className="fa-solid fa-user-plus" />{ocupado ? `Guardando… ${Object.keys(estado).length} de ${validas.length}` : [nuevos ? `Crear ${nuevos} usuario(s)` : '', claves ? `Cambiar ${claves} contraseña(s)` : ''].filter(Boolean).join(' y ') || 'Nada que hacer'}</button>}</>}>
      <div className="flex flex-wrap gap-2 text-xs" data-resumen-carga>{nuevos > 0 && <Pildora tipo="ok">{nuevos} usuario(s) nuevo(s)</Pildora>}{claves > 0 && <Pildora tipo="info">{claves} contraseña(s) por cambiar</Pildora>}{filas.some(f => f.sinCambio) && <Pildora tipo="neutro">{filas.filter(f => f.sinCambio).length} sin cambios</Pildora>}{filas.some(f => f.error) && <Pildora tipo="mal">{filas.filter(f => f.error).length} con error (no se tocan)</Pildora>}</div>
      <p className="text-xs text-slate-500">Revise antes de crear. Las filas con error no se crean: corríjalas en el Excel y vuelva a cargarlo.</p>
      <div className="max-h-[50vh] overflow-auto border border-slate-200 rounded-xl"><table className="w-full text-xs">
        <thead className="bg-slate-50 text-[10px] uppercase text-slate-500 sticky top-0"><tr><th className="p-2 text-left">Fila</th><th className="p-2 text-left">Usuario</th><th className="p-2 text-left">Nombre</th><th className="p-2 text-left">Rol</th><th className="p-2 text-left">Qué pasa</th></tr></thead>
        <tbody className="divide-y divide-slate-100">{filas.map(f => <tr key={f.n} data-fila={f.n}>
          <td className="p-2">{f.n}</td><td className="p-2 font-mono">{f.datos.usuario}</td><td className="p-2">{f.datos.nombre_completo}</td><td className="p-2">{ROLES.find(r => r.k === f.datos.rol)?.n || ''}{f.tecnico ? ' · se vincula' : ''}{f.proveedor ? <span className="block text-[10px] text-emerald-700">→ {f.proveedor}</span> : null}</td>
          <td className="p-2">{f.error ? <span className="text-industrial-red">{f.error}</span> : estado[f.n] ? (estado[f.n] === 'ok' ? <Pildora tipo="ok">{f.existente ? 'Contraseña cambiada' : 'Creado'}</Pildora> : <span className="text-industrial-red">{estado[f.n]}</span>) : f.sinCambio ? <span className="text-slate-400">Ya existe · sin cambios</span> : f.existente ? <Pildora tipo="info">Se cambia la contraseña</Pildora> : <Pildora tipo="info">Se crea</Pildora>}</td></tr>)}</tbody></table></div>
    </Modal>
  )
}
