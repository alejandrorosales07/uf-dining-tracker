const SHELL_CACHE = 'uf-dining-shell-v2';
const MENU_CACHE = 'uf-dining-json-v1';
const SCOPE = new URL(self.registration.scope);
const DATA_PATH = new URL('./data/', SCOPE).pathname;
const PUBLISHED_DATA = 'https://raw.githubusercontent.com/alejandrorosales07/uf-dining-tracker/menu-data/data/';
const SHELL_FILES = ['./', './index.html', './app.js', './manifest.json', './icon-192.png', './icon-512.png'];

self.addEventListener('install', event => {
    event.waitUntil(caches.open(SHELL_CACHE).then(cache =>
        cache.addAll(SHELL_FILES.map(path => new URL(path, SCOPE))).then(() => self.skipWaiting())));
});

self.addEventListener('activate', event => {
    event.waitUntil((async () => {
        const names = await caches.keys();
        await Promise.all(names
            .filter(name => name === 'uf-dining-v1' || (name.startsWith('uf-dining-shell-') && name !== SHELL_CACHE))
            .map(name => caches.delete(name)));
        await self.clients.claim();
    })());
});

async function networkFirst(request, cacheName, fallback) {
    const cache = await caches.open(cacheName);
    try {
        const response = await fetch(request);
        if (response.ok) {
            try {
                await cache.put(request, response.clone());
                if (cacheName === MENU_CACHE) {
                    const entries = await cache.keys();
                    await Promise.all(entries.slice(0, Math.max(0, entries.length - 24)).map(entry => cache.delete(entry)));
                }
            } catch {
                // A full or disabled cache should never prevent loading the network response.
            }
            return response;
        }
        return (await cache.match(request)) ?? response;
    } catch {
        return (await cache.match(request)) ?? (fallback && await cache.match(fallback)) ?? Response.error();
    }
}

self.addEventListener('fetch', event => {
    const request = event.request;
    if (request.method !== 'GET') return;
    const url = new URL(request.url);
    const local = url.origin === SCOPE.origin && url.pathname.startsWith(SCOPE.pathname);
    const menu = (local && url.pathname.startsWith(DATA_PATH)) || url.href.startsWith(PUBLISHED_DATA);
    if (menu) {
        event.respondWith(networkFirst(request, MENU_CACHE));
    } else if (local) {
        const fallback = request.mode === 'navigate' ? new URL('./index.html', SCOPE) : undefined;
        event.respondWith(networkFirst(request, SHELL_CACHE, fallback));
    }
});
