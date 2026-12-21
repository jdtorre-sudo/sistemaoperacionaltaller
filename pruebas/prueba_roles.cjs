// Revisa que la función que crea usuarios (functions/api/usuarios.js) acepte todos los roles del sistema
// (src/lib/formato.ts → ROLES) y los de la base (086_rol_analista.sql → usuarios_rol_check). Uso: node pruebas/prueba_roles.cjs
const fs = require('fs'), path = require('path')
const leer = f => fs.readFileSync(path.join(__dirname, '..', f), 'utf8')
const fn = (leer('functions/api/usuarios.js').match(/const ROLES = \[([^\]]*)\]/) || [])[1] || ''
const enFuncion = [...fn.matchAll(/'([a-z_]+)'/g)].map(m => m[1])
const bloque = leer('src/lib/formato.ts').split(/export const ROLES\b/)[1].split(/\n\]/)[0]
const enPantalla = [...bloque.matchAll(/\{ k: '([a-z_]+)', n: '[^']*', d:/g)].map(m => m[1])
const chk = leer('base_de_datos/086_rol_analista.sql').match(/check \(rol in \(([^)]*)\)\)/)[1]
const enBase = [...chk.matchAll(/'([a-z_]+)'/g)].map(m => m[1])
let mal = 0
for (const r of enPantalla) {
  if (!enFuncion.includes(r)) { console.log('✗ falta en functions/api/usuarios.js:', r); mal++ }
  if (!enBase.includes(r)) { console.log('✗ falta en la base (usuarios_rol_check):', r); mal++ }
}
if (!enPantalla.length) { console.log('✗ no se leyeron los roles de formato.ts'); mal++ }
if (mal) process.exit(1)
console.log('✓ los', enPantalla.length, 'roles se pueden crear')
console.log('PRUEBA ROLES OK')
