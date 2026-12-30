// Conexión con Hunter (XService, script 125): lee el odómetro de todos los carros con «ConsultarActivo».
// Solo LEE: no usa ninguna operación que cambie datos en Hunter (ActualizarOdometro, alias, etiquetas…).
// Variables en Cloudflare Pages > Settings > Variables (tipo Secret):
//   HUNTER_USUARIO, HUNTER_CLAVE   usuario y contraseña de XService que entregó Hunter
//   HUNTER_URL (opcional)          por defecto https://xservice.24hm.net/xws/wsService (Ecuador)

const URL_HUNTER = 'https://xservice.24hm.net/xws/wsService'
const xmlTexto = s => String(s ?? '').replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;').replace(/'/g, '&apos;')
const desescapar = s => s.replace(/&quot;/g, '"').replace(/&apos;/g, "'").replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&#(\d+);/g, (_, n) => String.fromCharCode(+n)).replace(/&amp;/g, '&')

export function sobreConsultarActivo(usuario, clave) {
  return '<?xml version="1.0" encoding="UTF-8"?>' +
    '<soapenv:Envelope xmlns:soapenv="http://schemas.xmlsoap.org/soap/envelope/" xmlns:x="http://x.me.org/"><soapenv:Body>' +
    `<x:ConsultarActivo><Usuario>${xmlTexto(usuario)}</Usuario><Contrasena>${xmlTexto(clave)}</Contrasena></x:ConsultarActivo>` +
    '</soapenv:Body></soapenv:Envelope>'
}

/** Saca la lista de carros de la respuesta SOAP de ConsultarActivo. Devuelve solo lo que el SOT usa (sin ubicación). */
export function leerRespuestaHunter(xml) {
  const falla = xml.match(/<faultstring>([\s\S]*?)<\/faultstring>/)
  if (falla) throw new Error('Hunter respondió con error: ' + desescapar(falla[1]).slice(0, 200))
  const m = xml.match(/<return>([\s\S]*?)<\/return>/)
  if (!m) throw new Error('Respuesta de Hunter sin datos (' + xml.slice(0, 150) + ')')
  let texto = desescapar(m[1]).trim()
  let d
  try { d = JSON.parse(texto) } catch {
    // tolerante: fechas sin comillas y comas sobrantes, como en el ejemplo de la guía
    texto = texto.replace(/:\s*(\d{4}-\d{2}-\d{2}[ T][\d:.]+)\s*([,}\]])/g, ':"$1"$2').replace(/,\s*([}\]])/g, '$1')
    try { d = JSON.parse(texto) } catch { throw new Error('Hunter respondió algo que no se entiende: ' + texto.slice(0, 200)) }
  }
  const buscar = o => {
    if (!o || typeof o !== 'object') return null
    if (Array.isArray(o.Activos)) return o.Activos
    for (const v of Object.values(o)) { const r = buscar(v); if (r) return r }
    return null
  }
  const activos = buscar(d)
  if (!activos) {
    const msg = d?.Error || d?.error || d?.Mensaje || d?.mensaje || d?.Estado || JSON.stringify(d).slice(0, 200)
    throw new Error('Hunter no devolvió carros: ' + (typeof msg === 'string' ? msg : JSON.stringify(msg)))
  }
  return activos.map(a => ({ Alias: a.Alias ?? null, Etiqueta: a.Etiqueta ?? null, Chasis: a.Chasis ?? null, Odometro: a.Odometro ?? null, FechaHora: a.FechaHora ?? null }))
}

/** Pide a Hunter el odómetro de todos los carros. */
export async function consultarHunter(env, fetchFn = fetch) {
  const ctl = new AbortController()
  const t = setTimeout(() => ctl.abort(), 25000)
  try {
    const r = await fetchFn(env.HUNTER_URL || URL_HUNTER, {
      method: 'POST', signal: ctl.signal,
      headers: { 'Content-Type': 'text/xml; charset=utf-8', SOAPAction: '""', 'User-Agent': 'TallerDistrilogico' },
      body: sobreConsultarActivo(env.HUNTER_USUARIO, env.HUNTER_CLAVE)
    })
    const xml = await r.text()
    if (!r.ok && !xml.includes('<return>') && !xml.includes('faultstring')) throw new Error(`Hunter respondió ${r.status}: ${xml.slice(0, 150)}`)
    return leerRespuestaHunter(xml)
  } catch (e) {
    if (e.name === 'AbortError') throw new Error('Hunter no respondió en 25 s')
    throw e
  } finally { clearTimeout(t) }
}

// ---------------------------------------------------------------- 126: link de seguimiento en vivo
// Fecha «ANSI» (AAAA-MM-DD HH:MM:SS). La guía no dice si CrearLinkSeguimiento usa hora de Ecuador o GMT 0:
// «desde» va en hora de Ecuador menos 1 h y «hasta» en GMT 0, así sirve ya y dura al menos lo pedido en los dos casos.
const ansi = d => d.toISOString().replace('T', ' ').slice(0, 19)
const ansiEcuador = d => ansi(new Date(d.getTime() - 5 * 3600e3))

export function sobreCrearLink(usuario, clave, vehiculo, desde, hasta) {
  return '<?xml version="1.0" encoding="UTF-8"?>' +
    '<soapenv:Envelope xmlns:soapenv="http://schemas.xmlsoap.org/soap/envelope/" xmlns:x="http://x.me.org/"><soapenv:Body>' +
    `<x:CrearLinkSeguimiento><Usuario>${xmlTexto(usuario)}</Usuario><Contrasena>${xmlTexto(clave)}</Contrasena>` +
    `<VigenteDesde>${ansiEcuador(desde)}</VigenteDesde><VigenteHasta>${ansi(hasta)}</VigenteHasta><Vehiculo>${xmlTexto(vehiculo)}</Vehiculo></x:CrearLinkSeguimiento>` +
    '</soapenv:Body></soapenv:Envelope>'
}

/** Saca el link de la respuesta de CrearLinkSeguimiento (viene dentro de <return>, como texto o XML). */
export function leerLinkHunter(xml) {
  const falla = xml.match(/<faultstring>([\s\S]*?)<\/faultstring>/)
  if (falla) throw new Error('Hunter respondió con error: ' + desescapar(falla[1]).slice(0, 200))
  const m = xml.match(/<return>([\s\S]*?)<\/return>/)
  const texto = desescapar(m ? m[1] : xml)
  const link = (texto.match(/<LinkSeguimiento>\s*([\s\S]*?)\s*<\/LinkSeguimiento>/)?.[1] || (m ? texto.trim().match(/^https?:\/\/\S+$/)?.[0] : '') || '').replace(/\s+/g, '')
  if (!/^https?:\/\/\S+$/.test(link)) throw new Error('Hunter no devolvió el link: ' + texto.replace(/\s+/g, ' ').slice(0, 200))
  return link
}

/** Pide a Hunter un link en vivo; prueba con placa (con y sin guion), chasis y motor hasta que uno sirva. */
export async function crearLinkHunter(env, datos, horas = 4, fetchFn = fetch) {
  const ahora = new Date(), hasta = new Date(ahora.getTime() + horas * 3600e3)
  const placa = datos.placa ? String(datos.placa).trim().toUpperCase() : ''
  const intentos = [...new Set([placa, placa.replace(/[^A-Z0-9]/g, ''), datos.chasis, datos.motor].filter(Boolean))]
  let ultimo = 'el carro no tiene placa, chasis ni motor'
  for (const vehiculo of intentos) {
    const ctl = new AbortController(); const t = setTimeout(() => ctl.abort(), 20000)
    try {
      const r = await fetchFn(env.HUNTER_URL || URL_HUNTER, {
        method: 'POST', signal: ctl.signal,
        headers: { 'Content-Type': 'text/xml; charset=utf-8', SOAPAction: '""', 'User-Agent': 'TallerDistrilogico' },
        body: sobreCrearLink(env.HUNTER_USUARIO, env.HUNTER_CLAVE, vehiculo, new Date(ahora.getTime() - 3600e3), hasta)
      })
      const xml = await r.text()
      return { link: leerLinkHunter(xml), hasta }
    } catch (e) {
      ultimo = e.name === 'AbortError' ? 'Hunter no respondió en 20 s' : String(e.message || e)
      if (/contrase|usuario|autentic|credencial/i.test(ultimo)) break
    } finally { clearTimeout(t) }
  }
  throw new Error(ultimo)
}
