// Documento para imprimir o guardar como PDF con la identidad de Distrilógico (cotizaciones, formatos, listados).
export const esc = (v: unknown) => v == null ? '' : String(v).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' } as Record<string, string>)[c])

export function tablaHtml(cab: string[], filas: unknown[][], num: number[] = []) {
  return `<table><thead><tr>${cab.map((h, i) => `<th class="${num.includes(i) ? 'n' : ''}">${esc(h)}</th>`).join('')}</tr></thead><tbody>${
    filas.map(f => `<tr>${f.map((c, i) => `<td class="${num.includes(i) ? 'n' : ''}">${c ?? ''}</td>`).join('')}</tr>`).join('') || `<tr><td colspan="${cab.length}" class="vacio">Sin registros</td></tr>`}</tbody></table>`
}
export const seccionHtml = (titulo: string, cuerpo: string) => `<section class="seg"><header><h2>${esc(titulo)}</h2></header><div class="cu">${cuerpo}</div></section>`
export const datosHtml = (pares: [string, unknown][]) => `<div class="grid">${pares.map(([k, v]) => `<div class="d"><span>${esc(k)}</span><b>${v == null || v === '' ? '—' : esc(v)}</b></div>`).join('')}</div>`

export function imprimirDocumento(titulo: string, numero: string, cuerpo: string, opciones: { subtitulo?: string; horizontal?: boolean; pie?: string; emisor?: { nombre: string; ruc?: string | null } } = {}) {
  const w = window.open('', '_blank')
  if (!w) { alert('El navegador bloqueó la ventana. Permita ventanas emergentes para esta página.'); return }
  w.document.write(`<!doctype html><html lang="es"><head><meta charset="utf-8"><title>${esc(titulo)} ${esc(numero)}</title><style>
    @page{size:A4 ${opciones.horizontal ? 'landscape' : 'portrait'};margin:10mm}*{box-sizing:border-box}body{font:10px/1.35 Inter,"Segoe UI",Arial,sans-serif;color:#1d2433;margin:0;-webkit-print-color-adjust:exact;print-color-adjust:exact}
    .cab{display:flex;align-items:center;justify-content:space-between;gap:10px;border-bottom:3px solid #e01e4b;padding-bottom:8px;margin-bottom:10px}.mute{color:#5d6678}
    .tit{font-weight:800;font-size:15px;letter-spacing:.06em;color:#224f69;text-align:center}.tit small{display:block;font-size:9.5px;font-weight:600;color:#5d6678;letter-spacing:0}
    .nro{border:2px solid #224f69;border-radius:8px;padding:4px 12px;font-weight:800;font-size:14px;text-align:center;color:#224f69}
    .seg{border:1.5px solid #c9d1dc;border-radius:8px;margin:0 0 9px;overflow:hidden;break-inside:avoid}.seg header{background:#224f69;color:#fff;padding:5px 10px}.seg h2{font-size:11px;margin:0;text-transform:uppercase;letter-spacing:.05em}
    .cu{padding:7px 10px}.cu p{margin:5px 0}.grid{display:grid;grid-template-columns:repeat(4,1fr);gap:5px 10px}.d span{display:block;font-size:8px;text-transform:uppercase;color:#5d6678}.d b{font-size:10.5px}
    table{border-collapse:collapse;width:100%}th,td{border:1px solid #dde2e8;padding:3px 5px;text-align:left;vertical-align:top}th{background:#eef2f5;font-size:8.5px;text-transform:uppercase}td.n,th.n{text-align:right}tr{break-inside:avoid}
    .vacio{color:#94a3b8;font-style:italic;text-align:center}.tot{margin-left:auto;width:280px;margin-top:6px}.tot td{border:none;padding:2px 5px}.tot tr.g td{font-weight:800;font-size:12px;border-top:2px solid #224f69}
    .firmas{display:grid;grid-template-columns:repeat(3,1fr);gap:24px;margin-top:36px;break-inside:avoid}.firmas div{border-top:1px solid #1d2433;text-align:center;padding-top:4px;font-size:9px;color:#5d6678}
    .pie{margin-top:10px;font-size:8.5px;color:#94a3b8;text-align:right}.np{margin:10px 0}@media print{.np{display:none}}</style></head><body>
    <div class="np"><button onclick="print()" style="padding:6px 14px;font-size:13px">🖨 Imprimir / Guardar como PDF</button> <span class="mute">En el diálogo elija “Guardar como PDF”.</span></div>
    <div class="cab">${opciones.emisor ? `<div style="max-width:220px"><b style="font-size:13px;color:#224f69">${esc(opciones.emisor.nombre)}</b>${opciones.emisor.ruc ? `<br><span class="mute">RUC ${esc(opciones.emisor.ruc)}</span>` : ''}</div>` : `<img src="${location.origin}/logo.png" alt="Distrilógico" style="height:42px">`}<div class="tit">${esc(titulo.toUpperCase())}${opciones.subtitulo ? `<small>${esc(opciones.subtitulo)}</small>` : ''}</div><div class="nro">${esc(numero)}</div></div>
    ${cuerpo}${opciones.pie || ''}<div class="pie">Generado el ${esc(new Date().toLocaleString('es-EC'))} · ${opciones.emisor ? `${esc(opciones.emisor.nombre)} para Distrilógico S.A. (portal de proveedores)` : 'Distrilógico S.A.'}</div><script>setTimeout(()=>print(),400)<\/script></body></html>`)
  w.document.close()
}
