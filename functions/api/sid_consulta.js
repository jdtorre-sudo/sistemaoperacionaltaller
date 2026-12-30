// Cloudflare Pages Function (127): API de SOLO LECTURA para que SID consulte el estado real de la flota en Taller.
// No modifica ningún dato ni afecta el funcionamiento actual del taller.
//
// Endpoints (GET /api/sid_consulta):
//   ?recurso=flota      (por defecto) Resumen completo: contadores, OT activas (fases, trabajos, mecánicos, tiempos,
//                       parados), turnos SID (pendientes, programados, rechazados) y OT entregadas recientes.
//                       Filtros opcionales: &codigo=DP050 &estado=en_reparacion &dias_cerradas=7
//   ?recurso=vehiculo&codigo=DP050   Detalle completo de una unidad específica (por código o placa).
//   ?recurso=turnos                  Lista de turnos SID con estado, reagendamientos, rechazos y OT asociada.
//                       Filtros opcionales: &estado=programado &dias=15
//   ?recurso=ping                    Verifica conectividad y autenticación.
//
// Autenticación:
//   Header `Authorization: Bearer <CLAVE>` o `X-Api-Key: <CLAVE>`
//   Compara contra `SID_CONSULTA_API_KEY` (si existe en Cloudflare) o, si no se definió aparte, contra `SID_API_KEY`
//   (o `SID_CRON_CLAVE`). Si ninguna está configurada, rechaza con 500 por seguridad.

const json = (cuerpo, estado = 200) =>
  new Response(JSON.stringify(cuerpo), {
    status: estado,
    headers: {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'no-store'
    }
  })

function claveEsperada(env) {
  return String(env.SID_CONSULTA_API_KEY || env.SID_API_KEY || env.SID_CRON_CLAVE || '').trim()
}

function tiempoConstanteIgual(a, b) {
  if (typeof a !== 'string' || typeof b !== 'string' || a.length !== b.length) return false
  let diff = 0
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i)
  return diff === 0
}

function extraerToken(request) {
  const auth = (request.headers.get('Authorization') || '').trim()
  if (auth.toLowerCase().startsWith('bearer ')) return auth.slice(7).trim()
  const xKey = (request.headers.get('X-Api-Key') || '').trim()
  if (xKey) return xKey
  if (auth) return auth
  return ''
}

async function rpc(env, funcion, cuerpo = {}) {
  const r = await fetch(`${env.SUPABASE_URL}/rest/v1/rpc/${funcion}`, {
    method: 'POST',
    headers: {
      apikey: env.SUPABASE_SERVICE_ROLE_KEY,
      Authorization: `Bearer ${env.SUPABASE_SERVICE_ROLE_KEY}`,
      'Content-Type': 'application/json'
    },
    body: JSON.stringify(cuerpo)
  })
  const texto = await r.text()
  let d = null
  try { d = JSON.parse(texto) } catch { /* sin JSON */ }
  if (!r.ok) throw new Error(`Base (${funcion}): ${d?.message || texto.slice(0, 250)}`)
  return d
}

export async function onRequestGet({ request, env }) {
  if (!env.SUPABASE_URL || !env.SUPABASE_SERVICE_ROLE_KEY) {
    return json({ status: 'error', error: 'Falta configurar SUPABASE_URL y SUPABASE_SERVICE_ROLE_KEY en Cloudflare.' }, 500)
  }

  const esperada = claveEsperada(env)
  if (!esperada) {
    return json({ status: 'error', error: 'Falta configurar SID_CONSULTA_API_KEY (o SID_API_KEY) en Cloudflare.' }, 500)
  }

  const recibida = extraerToken(request)
  if (!recibida || !tiempoConstanteIgual(recibida, esperada)) {
    return json({ status: 'error', error: 'No autorizado. Envía Authorization: Bearer <API_KEY> o X-Api-Key.' }, 401)
  }

  const url = new URL(request.url)
  const recurso = (url.searchParams.get('recurso') || 'flota').trim().toLowerCase()

  try {
    if (recurso === 'ping') {
      return json({ status: 'ok', servicio: 'taller-sid-consulta', version: '127', solo_lectura: true })
    }

    if (recurso === 'vehiculo' || recurso === 'unidad') {
      const identificador = (url.searchParams.get('codigo') || url.searchParams.get('placa') || url.searchParams.get('identificador') || '').trim()
      if (!identificador) {
        return json({ status: 'error', error: 'Falta el parámetro codigo (o placa) para consultar la unidad.' }, 400)
      }
      const res = await rpc(env, 'sid_api_detalle_vehiculo', { p_identificador: identificador })
      return json(res, res?.status === 'error' ? 404 : 200)
    }

    if (recurso === 'turnos') {
      const estado = (url.searchParams.get('estado') || '').trim() || null
      const diasRaw = Number.parseInt(url.searchParams.get('dias') || '15', 10)
      const dias = Number.isFinite(diasRaw) ? Math.max(1, Math.min(90, diasRaw)) : 15
      const res = await rpc(env, 'sid_api_turnos', { p_estado: estado, p_dias: dias })
      return json(res, 200)
    }

    if (recurso === 'flota' || recurso === 'resumen') {
      const codigo = (url.searchParams.get('codigo') || url.searchParams.get('q') || '').trim() || null
      const estado = (url.searchParams.get('estado') || '').trim() || null
      const diasRaw = Number.parseInt(url.searchParams.get('dias_cerradas') || '7', 10)
      const diasCerradas = Number.isFinite(diasRaw) ? Math.max(0, Math.min(60, diasRaw)) : 7
      const res = await rpc(env, 'sid_api_resumen_flota', {
        p_codigo: codigo,
        p_estado: estado,
        p_dias_cerradas: diasCerradas
      })
      return json(res, 200)
    }

    return json({ status: 'error', error: `Recurso "${recurso}" no reconocido. Usa: flota, vehiculo, turnos o ping.` }, 400)
  } catch (e) {
    return json({ status: 'error', error: String(e?.message || e) }, 500)
  }
}

export async function onRequest() {
  return json({ status: 'error', solo_lectura: true, error: 'Este endpoint es solo de consulta (GET).' }, 405)
}
