// Retira la caché creada por las versiones anteriores de Flutter Web.
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', event => {
  event.waitUntil((async () => {
    await Promise.all(['flutter-app-cache', 'flutter-temp-cache', 'flutter-app-manifest']
      .map(name => caches.delete(name)));
    await self.registration.unregister();
  })());
});
