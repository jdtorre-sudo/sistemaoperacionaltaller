// Importa un inventario_datos.json en la base local (PostgREST) con el mismo código que usa la app
// y muestra el reporte de verificación. Uso: node pruebas/prueba_importar_kardex.mjs <ruta_json> [veces]
import fs from 'node:fs'
import { execSync } from 'node:child_process'
import crypto from 'node:crypto'
const b64 = o => Buffer.from(JSON.stringify(o)).toString('base64url')
const firmar = c => { const h = b64({ alg: 'HS256', typ: 'JWT' }) + '.' + b64(c); return h + '.' + crypto.createHmac('sha256', 'secreto-de-pruebas-local-de-al-menos-32-caracteres').update(h).digest('base64url') }
const ruta = process.argv[2], veces = Number(process.argv[3] || 1)
const salida = '/tmp/kardex_lib.mjs'
execSync(`npx esbuild src/lib/kardex.ts --format=esm --outfile=${salida} --log-level=warning`)
const { importarKardex, saldosKardex } = await import(salida + '?' + Date.now())
const PGRST = process.env.PGRST || 'http://127.0.0.1:3001'
const token = firmar({ sub: '00000000-0000-0000-0000-0000000000a1', role: 'authenticated', exp: Math.floor(Date.now() / 1000) + 3600 })
const rpc = async (fn, args) => {
  const t1 = Date.now()
  const r = await fetch(`${PGRST}/rpc/${fn}`, { method: 'POST', headers: { 'Content-Type': 'application/json', Authorization: 'Bearer ' + token }, body: JSON.stringify(args) })
  const t = await r.text(); const ms = Date.now() - t1; if (ms > 1500) console.log('  lento', fn, args.p_coleccion || '', ms + ' ms'); if (!r.ok) throw new Error(fn + ': ' + t); return t ? JSON.parse(t) : null
}
const d = JSON.parse(fs.readFileSync(ruta, 'utf8'))
for (let i = 1; i <= veces; i++) {
  const t0 = Date.now()
  const { verificacion: v } = await importarKardex(d, 'inventario_datos.json', rpc)
  console.log(`Importación ${i}: ${((Date.now() - t0) / 1000).toFixed(1)} s · artículos ${v.articulos} · coinciden ${v.coinciden} · diferencias ${v.diferencias.length}`)
  console.log(JSON.stringify(v.conteos))
  if (v.diferencias.length) console.log(v.diferencias.slice(0, 10))
}
const s = saldosKardex(d); console.log('Artículos en archivo:', Object.keys(s).length, '· negativos:', Object.values(s).filter(x => x < 0).length)
