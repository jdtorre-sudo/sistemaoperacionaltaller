// Avisos al celular: lo carga el service worker de la app (vite.config.ts → workbox.importScripts).
// Muestra el aviso que manda functions/api/avisos.js y, al tocarlo, abre la pantalla correspondiente.
self.addEventListener('push', (e) => {
  let d = {}
  try { d = e.data ? e.data.json() : {} } catch { d = { titulo: 'Taller Distrilógico', texto: e.data ? e.data.text() : '' } }
  e.waitUntil(self.registration.showNotification(d.titulo || 'Taller Distrilógico', {
    body: d.texto || '', icon: '/icono-192.png', badge: '/icono-192.png', lang: 'es',
    tag: d.id || undefined, data: { enlace: d.enlace || '/' }
  }))
})
self.addEventListener('notificationclick', (e) => {
  e.notification.close()
  const destino = new URL('/#' + (e.notification.data && e.notification.data.enlace || '/'), self.location.origin).href
  e.waitUntil(self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then((ventanas) => {
    for (const v of ventanas) { if ('focus' in v) { v.navigate(destino).catch(() => undefined); return v.focus() } }
    return self.clients.openWindow(destino)
  }))
})
