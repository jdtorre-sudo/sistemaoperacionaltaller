// Cloudflare Pages Function: crea usuarios y cambia contraseñas (el maestro a cualquiera; cada usuario la suya).
// Usa la clave "service_role" de Supabase, que vive SOLO aquí (variable
// secreta de Cloudflare) y nunca llega al navegador.
// Variables necesarias en Cloudflare Pages > Settings > Variables:
//   SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY

const DOMINIO = 'taller.local'
const ROLES = ['maestro', 'supervisor', 'bodega', 'tecnico', 'compras', 'controlista', 'proveedor', 'lider_taller', 'gerente', 'ventas', 'coordinador_flota', 'operador_montacargas', 'supervisor_montacargas', 'jefe_montacargas', 'analista', 'solumar', 'bodega_soldadura', 'rrhh']
const json = (cuerpo, estado = 200) => new Response(JSON.stringify(cuerpo), { status: estado, headers: { 'Content-Type': 'application/json' } })

// Las consultas "como el usuario" van con la clave pública y el token de su sesión:
// así se aplican las mismas reglas que en la app (sirve con las claves nuevas sb_publishable / sb_secret).
const clavePublica = env => env.VITE_SUPABASE_ANON_KEY || env.SUPABASE_ANON_KEY || env.SUPABASE_SERVICE_ROLE_KEY
const comoUsuario = (env, token, ruta, init = {}) => fetch(`${env.SUPABASE_URL}${ruta}`, {
  ...init, headers: { apikey: clavePublica(env), Authorization: `Bearer ${token}`, 'Content-Type': 'application/json', ...(init.headers || {}) }
})
// Llamadas de administrador (crear usuario, cambiar contraseña): clave secreta en apikey y Authorization.
const admin = env => ({ apikey: env.SUPABASE_SERVICE_ROLE_KEY, Authorization: `Bearer ${env.SUPABASE_SERVICE_ROLE_KEY}`, 'Content-Type': 'application/json' })

async function verificarMaestro(env, token) {
  if (!token) return 'Sesión no válida. Salga y vuelva a ingresar.'
  const r = await comoUsuario(env, token, '/rest/v1/rpc/es_maestro', { method: 'POST', body: '{}' })
  if (!r.ok) return `No se pudo verificar su sesión (código ${r.status}). Salga y vuelva a ingresar.`
  return (await r.json()) === true ? null : 'Solo el maestro puede hacer esto.'
}

export async function onRequestPost({ request, env }) {
  if (!env.SUPABASE_URL || !env.SUPABASE_SERVICE_ROLE_KEY) return json({ mensaje: 'Falta configurar SUPABASE_URL y SUPABASE_SERVICE_ROLE_KEY en Cloudflare.' }, 500)
  const token = (request.headers.get('Authorization') || '').replace('Bearer ', '')
  const d = await request.json().catch(() => ({}))
  const cab = admin(env)

  // Cada usuario cambia SU contraseña: comprueba la actual y que el maestro lo permita.
  if (d.accion === 'mi_clave') {
    if (!token) return json({ mensaje: 'Sesión no válida. Salga y vuelva a ingresar.' }, 401)
    const u = await fetch(`${env.SUPABASE_URL}/auth/v1/user`, { headers: { apikey: clavePublica(env), Authorization: `Bearer ${token}` } })
    if (!u.ok) return json({ mensaje: 'Sesión no válida. Salga y vuelva a ingresar.' }, 401)
    const yo = await u.json()
    const p = await comoUsuario(env, token, '/rest/v1/rpc/puede_cambiar_mi_clave', { method: 'POST', body: '{}' })
    if (!p.ok || (await p.json()) !== true) return json({ mensaje: 'El maestro no permite cambiar la contraseña por su cuenta. Pídale a él que se la cambie.' }, 403)
    if (String(d.nueva || '').length < 8) return json({ mensaje: 'La contraseña nueva debe tener al menos 8 caracteres.' }, 400)
    if (d.nueva === d.actual) return json({ mensaje: 'La contraseña nueva debe ser distinta de la actual.' }, 400)
    const v = await fetch(`${env.SUPABASE_URL}/auth/v1/token?grant_type=password`, {
      method: 'POST', headers: { apikey: clavePublica(env), 'Content-Type': 'application/json' }, body: JSON.stringify({ email: yo.email, password: String(d.actual || '') })
    })
    if (!v.ok) return json({ mensaje: 'La contraseña actual no es correcta.' }, 400)
    const r = await fetch(`${env.SUPABASE_URL}/auth/v1/admin/users/${yo.id}`, { method: 'PUT', headers: cab, body: JSON.stringify({ password: d.nueva }) })
    if (!r.ok) return json({ mensaje: `No se pudo cambiar la contraseña (código ${r.status}).` }, 400)
    await comoUsuario(env, token, '/rest/v1/rpc/registrar_cambio_clave', { method: 'POST', body: '{}' })
    return json({ mensaje: 'Contraseña cambiada. Úsela la próxima vez que ingrese.' })
  }

  const error = await verificarMaestro(env, token)
  if (error) return json({ mensaje: error }, 403)

  if (d.accion === 'crear') {
    const usuario = String(d.usuario || '').trim().toLowerCase()
    if (!usuario || !d.nombre_completo || !d.rol) return json({ mensaje: 'Complete usuario, nombre y rol.' }, 400)
    if (!ROLES.includes(d.rol)) return json({ mensaje: `El rol «${d.rol}» todavía no está habilitado para crear usuarios. Avise a soporte.` }, 400)
    if (String(d.clave || '').length < 8) return json({ mensaje: 'La contraseña debe tener al menos 8 caracteres.' }, 400)
    if (d.rol === 'proveedor' && !d.proveedor_id) return json({ mensaje: 'Elija a qué proveedor representa el usuario.' }, 400)
    const correo = usuario.includes('@') ? usuario : `${usuario}@${DOMINIO}`
    const r = await fetch(`${env.SUPABASE_URL}/auth/v1/admin/users`, {
      method: 'POST', headers: cab,
      body: JSON.stringify({ email: correo, password: d.clave, email_confirm: true, user_metadata: { nombre_completo: d.nombre_completo, rol: d.rol, telefono: d.telefono || null } })
    })
    const j = await r.json()
    if (!r.ok) return json({ mensaje: /already|registered|exists/i.test(j.msg || j.message || j.error_description || '') ? 'Ese usuario ya existe.' : `No se pudo crear el usuario: ${j.msg || j.message || j.error_description || r.status}` }, 400)
    // La ficha nace inactiva (ver 005_supabase.sql): el maestro la activa con el rol elegido (con su propia sesión).
    const a = await comoUsuario(env, token, `/rest/v1/usuarios?id=eq.${j.id || j.user?.id}`, {
      method: 'PATCH', headers: { Prefer: 'return=minimal' },
      body: JSON.stringify({ rol: d.rol, activo: true, nombre_completo: d.nombre_completo, telefono: d.telefono || null, proveedor_id: d.rol === 'proveedor' ? d.proveedor_id : null, taller: d.rol === 'lider_taller' ? (d.taller === 'mecanica' ? 'mecanica' : 'soldadura') : null })
    })
    if (!a.ok) {
      const det = await a.text().catch(() => '')
      const rol = /usuarios_rol_check/.test(det) ? ` La base todavía no acepta el rol «${d.rol}»: falta correr en Supabase el SQL que crea ese rol.` : det ? ` Detalle: ${det.slice(0, 200)}` : ''
      return json({ mensaje: `El usuario se creó pero no se pudo activar.${rol} Luego actívelo y póngale el rol en la lista de usuarios.` }, 500)
    }
    return json({ mensaje: `Usuario "${usuario}" creado. Ya puede ingresar con la contraseña indicada.` })
  }

  if (d.accion === 'clave') {
    if (String(d.clave || '').length < 8) return json({ mensaje: 'La contraseña debe tener al menos 8 caracteres.' }, 400)
    const r = await fetch(`${env.SUPABASE_URL}/auth/v1/admin/users/${d.id}`, { method: 'PUT', headers: cab, body: JSON.stringify({ password: d.clave }) })
    if (!r.ok) return json({ mensaje: `No se pudo cambiar la contraseña (código ${r.status}).` }, 400)
    await comoUsuario(env, token, '/rest/v1/rpc/registrar_cambio_clave', { method: 'POST', body: JSON.stringify({ p_id: d.id }) })
    return json({ mensaje: 'Contraseña cambiada.' })
  }
  return json({ mensaje: 'Acción no válida.' }, 400)
}
