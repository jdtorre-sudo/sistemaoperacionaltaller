// Cloudflare Pages Function: crea usuarios y cambia contraseñas.
// Usa la clave "service_role" de Supabase, que vive SOLO aquí (variable
// secreta de Cloudflare) y nunca llega al navegador.
// Variables necesarias en Cloudflare Pages > Settings > Variables:
//   SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY

const DOMINIO = 'taller.local'
const ROLES = ['maestro', 'supervisor', 'bodega', 'tecnico', 'compras', 'controlista', 'proveedor', 'lider_taller', 'gerente', 'ventas']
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
  const error = await verificarMaestro(env, token)
  if (error) return json({ mensaje: error }, 403)

  const d = await request.json().catch(() => ({}))
  const cab = admin(env)

  if (d.accion === 'crear') {
    const usuario = String(d.usuario || '').trim().toLowerCase()
    if (!usuario || !d.nombre_completo || !ROLES.includes(d.rol)) return json({ mensaje: 'Complete usuario, nombre y rol.' }, 400)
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
    if (!a.ok) return json({ mensaje: 'El usuario se creó pero no se pudo activar. Actívelo y póngale el rol en la lista de usuarios.' }, 500)
    return json({ mensaje: `Usuario "${usuario}" creado. Ya puede ingresar con la contraseña indicada.` })
  }

  if (d.accion === 'clave') {
    if (String(d.clave || '').length < 8) return json({ mensaje: 'La contraseña debe tener al menos 8 caracteres.' }, 400)
    const r = await fetch(`${env.SUPABASE_URL}/auth/v1/admin/users/${d.id}`, { method: 'PUT', headers: cab, body: JSON.stringify({ password: d.clave }) })
    if (!r.ok) return json({ mensaje: `No se pudo cambiar la contraseña (código ${r.status}).` }, 400)
    return json({ mensaje: 'Contraseña cambiada.' })
  }
  return json({ mensaje: 'Acción no válida.' }, 400)
}
