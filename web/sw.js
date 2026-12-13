// Uygulama kabuğunu önbelleğe alır; yapay zekâ istekleri (başka alan adları) hiç önbelleğe alınmaz.
const CACHE = 'linguapath-v8';
const SHELL = ['./', './index.html', './styles.css', './js/app.js', './js/ai.js', './js/data.js', './js/i18n.js', './js/icons.js', './js/sfx.js', './js/cloud.js', './js/firebase-config.js',
  './manifest.webmanifest', './icons/icon-192.png', './icons/icon-512.png', './icons/icon-180.png'];

self.addEventListener('install', e => {
  e.waitUntil(caches.open(CACHE).then(c => c.addAll(SHELL)).then(() => self.skipWaiting()));
});

self.addEventListener('activate', e => {
  e.waitUntil(caches.keys().then(keys => Promise.all(keys.filter(k => k !== CACHE).map(k => caches.delete(k)))).then(() => self.clients.claim()));
});

// Önce ağ, olmazsa önbellek: güncellemeler hemen gelir, çevrimdışı da açılır.
self.addEventListener('fetch', e => {
  const url = new URL(e.request.url);
  if (e.request.method !== 'GET' || url.origin !== location.origin) return;
  e.respondWith(
    fetch(e.request)
      .then(res => { const copy = res.clone(); caches.open(CACHE).then(c => c.put(e.request, copy)); return res; })
      .catch(() => caches.match(e.request).then(r => r || caches.match('./index.html')))
  );
});
