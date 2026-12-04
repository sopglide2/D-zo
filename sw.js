// Service worker mínimo: permite instalar PayPos como app.
// No guarda nada en caché: siempre carga la versión más nueva del sistema.
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (e) => e.waitUntil(self.clients.claim()));
self.addEventListener('fetch', () => {});
