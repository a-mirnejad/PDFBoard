// Keeps a copy of the app so it opens without internet. The page itself is asked for first, so updates show at once.
const NAME = 'pdf-board-17';
const FILES = ['./', 'pdf.min.js', 'pdf.worker.min.js', 'pdf-lib.min.js', 'geist.woff2', 'manifest.json', 'favicon.ico', 'pb-icon-180.png', 'pb-icon-192.png', 'pb-icon-512.png'];
self.addEventListener('install', e => e.waitUntil(caches.open(NAME).then(c => c.addAll(FILES.map(f => new Request(f, { cache: 'reload' })))).then(() => self.skipWaiting())));
self.addEventListener('activate', e => e.waitUntil(caches.keys().then(ks => Promise.all(ks.filter(k => k !== NAME).map(k => caches.delete(k)))).then(() => self.clients.claim())));
self.addEventListener('fetch', e => {
  if (e.request.method !== 'GET' || new URL(e.request.url).origin !== location.origin) return;
  e.respondWith(caches.open(NAME).then(async c => {
    const page = e.request.mode === 'navigate', kept = await c.match(page ? './' : e.request, { ignoreSearch: true });
    const fresh = fetch(e.request).then(r => { if (r.ok && !r.redirected) c.put(page ? './' : e.request, r.clone()); return r; });
    if (!kept) return fresh;
    e.waitUntil(fresh.catch(() => {}));
    if (!page) return kept;
    return Promise.race([fresh.then(r => r.ok ? r : kept, () => kept), new Promise(r => setTimeout(() => r(kept), 2500))]);
  }));
});
