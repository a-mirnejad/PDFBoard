// Keeps a copy of the app so it opens without internet. A new version is fetched in the background and used next time.
const NAME = 'pdf-board-2';
const FILES = ['./', 'pdf.min.js', 'pdf.worker.min.js', 'pdf-lib.min.js', 'geist.woff2', 'manifest.json', 'icon-180.png', 'icon-192.png', 'icon-512.png'];
self.addEventListener('install', e => e.waitUntil(caches.open(NAME).then(c => c.addAll(FILES)).then(() => self.skipWaiting())));
self.addEventListener('activate', e => e.waitUntil(caches.keys().then(ks => Promise.all(ks.filter(k => k !== NAME).map(k => caches.delete(k)))).then(() => self.clients.claim())));
self.addEventListener('fetch', e => {
  if (e.request.method !== 'GET' || new URL(e.request.url).origin !== location.origin) return;
  e.respondWith(caches.open(NAME).then(async c => {
    const kept = await c.match(e.request, { ignoreSearch: true });
    const fresh = fetch(e.request).then(r => { if (r.ok && !r.redirected) c.put(e.request, r.clone()); return r; });
    if (kept) { e.waitUntil(fresh.catch(() => {})); return kept; }
    return fresh;
  }));
});
