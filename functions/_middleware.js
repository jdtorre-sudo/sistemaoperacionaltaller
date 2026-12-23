// Responde las direcciones /.well-known/* que necesita el conector de asistentes (MCP, OAuth).
// Está aquí (y no en una carpeta functions/.well-known) porque GitHub web no sube carpetas que empiezan con punto.
// Qué direcciones pasan por las funciones lo decide public/_routes.json (el resto de la app no las toca).
import { metadatosRecurso, metadatosServidor, CORS } from '../lib_servidor/mcp.js'

export async function onRequest({ request, next }) {
  const ruta = new URL(request.url).pathname
  if (ruta.startsWith('/.well-known/')) {
    if (request.method === 'OPTIONS') return new Response(null, { status: 204, headers: CORS })
    if (ruta.startsWith('/.well-known/oauth-protected-resource')) return metadatosRecurso(request)
    if (ruta.startsWith('/.well-known/oauth-authorization-server') || ruta.startsWith('/.well-known/openid-configuration')) return metadatosServidor(request)
  }
  return next()
}
