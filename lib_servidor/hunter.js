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
// Probado con Hunter (30-dic-2026): las fechas van como AAAA-MM-DDTHH:MM:SS (con «T»; con espacio responde
// «Fechas de Seguimiento no Validas») y en hora de Ecuador. El carro se reconoce por el CHASIS (con la placa
// responde «Vehiculo no Existe o no Pertenece a su Usuario»).
const fechaHunter = d => new Date(d.getTime() - 5 * 3600e3).toISOString().slice(0, 19)

export function sobreCrearLink(usuario, clave, vehiculo, desde, hasta) {
  return '<?xml version="1.0" encoding="UTF-8"?>' +
    '<soapenv:Envelope xmlns:soapenv="http://schemas.xmlsoap.org/soap/envelope/" xmlns:x="http://x.me.org/"><soapenv:Body>' +
    `<x:CrearLinkSeguimiento><Usuario>${xmlTexto(usuario)}</Usuario><Contrasena>${xmlTexto(clave)}</Contrasena>` +
    `<VigenteDesde>${fechaHunter(desde)}</VigenteDesde><VigenteHasta>${fechaHunter(hasta)}</VigenteHasta><Vehiculo>${xmlTexto(vehiculo)}</Vehiculo></x:CrearLinkSeguimiento>` +
    '</soapenv:Body></soapenv:Envelope>'
}

const sinEtiquetas = s => s.replace(/<[^>]*>/g, ' ').replace(/\s+/g, ' ').replace(/\s*;\s*$/, '').trim()

/** Saca el link de la respuesta de CrearLinkSeguimiento (viene dentro de <return>, como texto o XML). */
export function leerLinkHunter(xml) {
  const falla = xml.match(/<faultstring>([\s\S]*?)<\/faultstring>/)
  if (falla) throw new Error('Hunter respondió con error: ' + desescapar(falla[1]).slice(0, 200))
  const m = xml.match(/<return>([\s\S]*?)<\/return>/)
  const texto = desescapar(m ? m[1] : xml)
  const link = (texto.match(/<LinkSeguimiento>\s*([\s\S]*?)\s*<\/LinkSeguimiento>/)?.[1] || (m ? texto.trim().match(/^https?:\/\/\S+$/)?.[0] : '') || '').replace(/\s+/g, '')
  if (!/^https?:\/\/\S+$/.test(link)) throw new Error(sinEtiquetas(texto).slice(0, 200) || 'Hunter no devolvió el link')
  return link
}

const solo = s => String(s || '').toUpperCase().replace(/[^A-Z0-9]/g, '')
/** Busca en la lista de Hunter el chasis del carro (por su código al inicio del nombre o por su placa). */
export function chasisEnHunter(activos, datos) {
  const cod = solo(datos.codigo), placa = solo(datos.placa), nombre = solo(datos.nombre_hunter)
  const a = activos.find(x => nombre && solo(x.Alias) === nombre)
    || activos.find(x => cod && solo(String(x.Alias || '').split('-')[0]) === cod)
    || activos.find(x => placa && placa.length >= 6 && solo(x.Alias + ' ' + (x.Etiqueta || '')).includes(placa))
  if (!a?.Chasis) return null
  // Si en Hunter varios carros tienen el mismo chasis (pasa: 8 carros con el mismo), no se usa: abriría otro carro.
  if (activos.filter(x => solo(x.Chasis) === solo(a.Chasis)).length > 1) return { repetido: a.Alias }
  return String(a.Chasis).trim()
}

/** Pide a Hunter un link en vivo. Prueba con el chasis (del SOT y, si no sirve, el que tiene Hunter), luego motor y placa. */
export async function crearLinkHunter(env, datos, horas = 4, fetchFn = fetch) {
  const ahora = new Date(), hasta = new Date(ahora.getTime() + horas * 3600e3)
  const pedir = async vehiculo => {
    const ctl = new AbortController(); const t = setTimeout(() => ctl.abort(), 20000)
    try {
      const r = await fetchFn(env.HUNTER_URL || URL_HUNTER, {
        method: 'POST', signal: ctl.signal,
        headers: { 'Content-Type': 'text/xml; charset=utf-8', SOAPAction: '""', 'User-Agent': 'TallerDistrilogico' },
        body: sobreCrearLink(env.HUNTER_USUARIO, env.HUNTER_CLAVE, vehiculo, new Date(ahora.getTime() - 3600e3), hasta)
      })
      return leerLinkHunter(await r.text())
    } catch (e) { throw e.name === 'AbortError' ? new Error('Hunter no respondió en 20 s') : e } finally { clearTimeout(t) }
  }
  const probados = new Set()
  let ultimo = 'el carro no tiene chasis, motor ni placa'
  const probar = async v => {
    v = String(v || '').trim(); if (!v || probados.has(solo(v))) return null
    probados.add(solo(v))
    try { return await pedir(v) } catch (e) { ultimo = String(e.message || e); if (/no respondi|contrase|autentic|credencial|incorrect/i.test(ultimo)) throw new Error(ultimo); return null }
  }
  let link = await probar(datos.chasis), enLista = null
  if (!link) {
    try {
      const ch = chasisEnHunter(await consultarHunter(env, fetchFn), datos)
      if (ch && typeof ch === 'object') throw new Error(`en Hunter el ${ch.repetido} tiene el mismo chasis que otros carros, así que el link podría mostrar otro carro. Pídale a Hunter que corrija el chasis de ese carro.`)
      enLista = !!ch; link = await probar(ch)
    }
    catch (e) { if (/no respondi|contrase|autentic|credencial|incorrect|mismo chasis/i.test(String(e.message))) throw e }
  }
  for (const v of [datos.motor, datos.placa]) if (!link) link = await probar(v)
  if (!link && enLista === false && /no Existe|no Pertenece/i.test(ultimo)) {
    throw new Error('este carro no está en la cuenta de Hunter de la empresa (no aparece por su chasis, su código ni su placa). Si sí tiene Hunter, pídale a Hunter que lo agregue a la cuenta o revise el chasis en Maestros → Vehículos.')
  }
  if (!link) throw new Error(ultimo)
  return { link, hasta }
}
