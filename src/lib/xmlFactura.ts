// Lectura de la factura electrónica del SRI (XML de la factura o del comprobante autorizado).
export interface DatosFactura { numero: string; fecha: string; total: number; subtotal: number | null; ruc: string; razonSocial: string; claveAcceso: string; xml: string }

const texto = (d: Document | Element, tag: string) => d.getElementsByTagName(tag)[0]?.textContent?.trim() || ''

export function leerXmlFactura(xml: string): DatosFactura {
  let doc = new DOMParser().parseFromString(xml, 'text/xml')
  if (doc.getElementsByTagName('parsererror').length) throw new Error('El archivo no es un XML válido.')
  // Comprobante autorizado: la factura viene dentro de <comprobante> (texto o CDATA)
  if (!doc.getElementsByTagName('infoTributaria').length) {
    const interno = texto(doc, 'comprobante')
    if (interno) doc = new DOMParser().parseFromString(interno, 'text/xml')
  }
  if (!doc.getElementsByTagName('infoTributaria').length) throw new Error('No se encontró una factura electrónica del SRI en el XML.')
  const estab = texto(doc, 'estab'), pto = texto(doc, 'ptoEmi'), sec = texto(doc, 'secuencial')
  const f = texto(doc, 'fechaEmision') // dd/mm/aaaa
  const m = f.match(/^(\d{2})\/(\d{2})\/(\d{4})$/)
  const total = Number(texto(doc, 'importeTotal'))
  if (!sec || !total) throw new Error('El XML no tiene el número o el total de la factura.')
  return {
    numero: [estab, pto, sec].filter(Boolean).join('-'), fecha: m ? `${m[3]}-${m[2]}-${m[1]}` : '', total,
    subtotal: texto(doc, 'totalSinImpuestos') ? Number(texto(doc, 'totalSinImpuestos')) : null,
    ruc: texto(doc, 'ruc'), razonSocial: texto(doc, 'razonSocial'), claveAcceso: texto(doc, 'claveAcceso') || texto(doc, 'numeroAutorizacion'), xml
  }
}

export const leerArchivoTexto = (f: File) => new Promise<string>((ok, mal) => { const r = new FileReader(); r.onload = () => ok(String(r.result)); r.onerror = () => mal(new Error('No se pudo leer el archivo.')); r.readAsText(f) })
