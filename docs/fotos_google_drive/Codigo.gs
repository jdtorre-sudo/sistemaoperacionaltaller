/**
 * Servicio de fotos del Sistema de Taller Distrilógico en Google Drive (gratis, sin tarjeta).
 * Se pega en script.google.com con la cuenta de Gmail del taller y se implementa como "Aplicación web".
 * Guarda cada foto en la carpeta "Fotos Taller Distrilogico" ordenada por módulo / año / mes / documento.
 *
 * 1. Cambie la CLAVE de abajo por una clave larga (la misma que pondrá en Cloudflare como FOTOS_DRIVE_CLAVE).
 * 2. Implementar → Nueva implementación → Tipo: Aplicación web → Ejecutar como: Yo → Quién tiene acceso: Cualquier usuario.
 * 3. Copie la URL que termina en /exec y póngala en Cloudflare como FOTOS_DRIVE_URL.
 */
const CLAVE = 'CAMBIE-ESTA-CLAVE-POR-UNA-LARGA';
const CARPETA_RAIZ = 'Fotos Taller Distrilogico';

function doGet() {
  return salida({ ok: true, mensaje: 'Servicio de fotos del taller activo.' });
}

function doPost(e) {
  try {
    const d = JSON.parse(e.postData.contents);
    if (d.clave !== CLAVE) return salida({ ok: false, mensaje: 'Clave no válida.' });
    if (!/^[a-z_]+\/\d{4}\/\d{2}\/[\w.\- ]+\/[\w-]+\/[\w-]+\.jpg$/.test(d.ruta || '') && d.accion !== 'probar') return salida({ ok: false, mensaje: 'Ruta no válida.' });
    if (d.accion === 'probar') return salida({ ok: true, mensaje: 'Conexión correcta.', usado_mb: Math.round(DriveApp.getStorageUsed() / 1048576), limite_mb: Math.round(DriveApp.getStorageLimit() / 1048576) });
    const nombre = d.ruta.split('/').pop();
    if (d.accion === 'subir') {
      const carpeta = carpetaDe(d.ruta, true);
      const blob = Utilities.newBlob(Utilities.base64Decode(d.datos), 'image/jpeg', nombre);
      const f = carpeta.createFile(blob);
      CacheService.getScriptCache().put('f:' + d.ruta, f.getId(), 21600);
      return salida({ ok: true, id: f.getId() });
    }
    if (d.accion === 'leer') {
      const cache = CacheService.getScriptCache();
      let id = cache.get('f:' + d.ruta);
      if (!id) {
        const carpeta = carpetaDe(d.ruta, false);
        if (!carpeta) return salida({ ok: false, mensaje: 'Foto no encontrada.' });
        const it = carpeta.getFilesByName(nombre);
        if (!it.hasNext()) return salida({ ok: false, mensaje: 'Foto no encontrada.' });
        id = it.next().getId();
        cache.put('f:' + d.ruta, id, 21600);
      }
      return salida({ ok: true, datos: Utilities.base64Encode(DriveApp.getFileById(id).getBlob().getBytes()) });
    }
    return salida({ ok: false, mensaje: 'Acción no válida.' });
  } catch (err) {
    return salida({ ok: false, mensaje: String(err) });
  }
}

// Busca (o crea) la carpeta de la ruta: raíz / módulo / año / mes / documento / categoría
function carpetaDe(ruta, crear) {
  const cache = CacheService.getScriptCache();
  const partes = ruta.split('/'); partes.pop();
  let carpeta = raiz();
  let camino = '';
  for (const p of partes) {
    camino += '/' + p;
    const enCache = cache.get('c:' + camino);
    if (enCache) { carpeta = DriveApp.getFolderById(enCache); continue; }
    const it = carpeta.getFoldersByName(p);
    if (it.hasNext()) carpeta = it.next();
    else if (crear) carpeta = carpeta.createFolder(p);
    else return null;
    cache.put('c:' + camino, carpeta.getId(), 21600);
  }
  return carpeta;
}

function raiz() {
  const it = DriveApp.getFoldersByName(CARPETA_RAIZ);
  return it.hasNext() ? it.next() : DriveApp.createFolder(CARPETA_RAIZ);
}

function salida(o) {
  return ContentService.createTextOutput(JSON.stringify(o)).setMimeType(ContentService.MimeType.JSON);
}
