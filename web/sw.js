const SW_VERSION = 'v167.2';
const CACHE_NAME = 'nutrifresh-v167.2';
const CDN_CACHE_NAME = 'nutrifresh-cdn-static-v1580';
const CACHEABLE_CDN_HOSTS = [
  'cdn.tailwindcss.com',
  'cdnjs.cloudflare.com',
  'fonts.googleapis.com',
  'fonts.gstatic.com',
  'esm.sh',
  'unpkg.com',
  'cdn.jsdelivr.net'
];
const CORE_ASSETS = [
  '/',
  '/pos-classic.html',
  '/office-classic.html',
  '/staff.html',
  '/download.html',
  '/export-download.html',
  '/download-staff.html',
  '/download-owner.html',
  '/bio.html',
  '/assets/bio-bg.jpg',
  '/assets/alan-fruits-3d.png',
  '/vendor/tailwind.min.css',
  '/vendor/supabase.min.js',
  '/vendor/qrcode.min.js',
  '/vendor/fa/css/all.min.css',
  '/vendor/fa/webfonts/fa-solid-900.woff2',
  '/vendor/fa/webfonts/fa-regular-400.woff2',
  '/vendor/fa/webfonts/fa-brands-400.woff2',
  '/supabase-adapter.js',
  '/pos-ops-suite.js',
  '/nutri-theme.css',
  '/nf-customer-flutter-skin.css',
  '/nf-motion.css',
  '/nf-motion.js',
  '/native-bridge.js',
  '/manifest-staff.json',
  '/manifest-pos.json',
  '/manifest-office.json',
  '/icon-pos.png',
  '/icon-staff.png',
  '/icon-office.png',
  '/manifest.json',
  '/icon.png',
  '/logo.png',
  '/iconP.png'
];

// Hapus flag `redirected: true` (misal 308 Pretty URL Cloudflare Pages: /pos.html -> /pos)
// agar Chrome tidak menolak respons navigasi dengan error ERR_FAILED.
async function toCleanResponse(response) {
  if (!response) return response;
  if (!response.redirected) return response;
  try {
    const body = await response.clone().arrayBuffer();
    const headers = new Headers(response.headers);
    return new Response(body, {
      status: response.status,
      statusText: response.statusText,
      headers
    });
  } catch (err) {
    console.warn('[SW] Gagal bersihkan redirect response:', err?.message || err);
    return response;
  }
}

function getCanonicalCacheKey(pathname) {
  const p = String(pathname || '/').replace(/\/+$/, '') || '/';
  if (p === '/' || p === '/index' || p === '/index.html') return '/';
  if (p === '/pos-classic' || p === '/pos-classic.html') return '/pos-classic.html';
  if (p === '/pos' || p === '/pos.html') return '/pos.html';
  if (p === '/office-classic' || p === '/office-classic.html') return '/office-classic.html';
  if (p === '/office' || p === '/office.html') return '/office.html';
  if (p === '/staff' || p === '/staff.html') return '/staff.html';
  if (p === '/download' || p === '/download.html') return '/download.html';
  if (p === '/export-download' || p === '/export-download.html') return '/export-download.html';
  if (p === '/download-staff' || p === '/download-staff.html') return '/download-staff.html';
  if (p === '/download-owner' || p === '/download-owner.html') return '/download-owner.html';
  if (p === '/bio' || p === '/bio.html') return '/bio.html';
  return pathname;
}

async function precacheAssetClean(cache, assetPath) {
  try {
    const bustUrl = /\.(?:js|css)$/i.test(assetPath)
      ? `${assetPath}${assetPath.includes('?') ? '&' : '?'}v=${encodeURIComponent(SW_VERSION.replace(/^v/i, ''))}`
      : assetPath;
    const res = await fetch(bustUrl, { redirect: 'follow', credentials: 'same-origin', cache: 'no-cache' });
    if (res && res.status === 200) {
      const clean = await toCleanResponse(res);
      await cache.put(getCanonicalCacheKey(assetPath), clean);
    }
  } catch (err) {
    console.warn('[SW] Skip precache:', assetPath, err?.message || err);
  }
}

self.addEventListener('install', (event) => {
  event.waitUntil(
    caches.open(CACHE_NAME)
      .then((cache) => Promise.allSettled(CORE_ASSETS.map((asset) => precacheAssetClean(cache, asset))))
      .then(() => self.skipWaiting())
  );
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys()
      .then((keys) => Promise.all(keys.filter((k) => k !== CACHE_NAME && k !== CDN_CACHE_NAME).map((k) => caches.delete(k))))
      .then(() => self.clients.claim())
  );
});

self.addEventListener('message', (event) => {
  if (!event.data) return;
  if (event.data.type === 'SKIP_WAITING') {
    self.skipWaiting();
  } else if (event.data.type === 'GET_VERSION') {
    if (event.ports && event.ports[0]) {
      event.ports[0].postMessage({ version: SW_VERSION, cacheName: CACHE_NAME });
    }
  }
});

self.addEventListener('sync', (event) => {
  if (event.tag === 'nutrifresh-sync') {
    event.waitUntil(
      self.clients.matchAll({ includeUncontrolled: true, type: 'window' }).then((clients) => {
        clients.forEach((client) => client.postMessage({ type: 'TRIGGER_CLOUD_SYNC' }));
      })
    );
  }
});

self.addEventListener('periodicsync', (event) => {
  if (event.tag === 'nutrifresh-periodic-sync') {
    event.waitUntil(
      caches.open(CACHE_NAME).then((cache) =>
        Promise.allSettled(CORE_ASSETS.map((asset) => precacheAssetClean(cache, asset)))
      )
    );
  }
});

self.addEventListener('fetch', (event) => {
  if (event.request.method !== 'GET') return;
  const url = new URL(event.request.url);
  // Cache-first khusus CDN tampilan (Tailwind, FontAwesome, Google Fonts) agar POS tetap rapi 100% saat dibuka offline!
  if (url.origin !== self.location.origin) {
    const isUiCdn = CACHEABLE_CDN_HOSTS.some((h) => url.hostname === h || url.hostname.endsWith('.' + h));
    if (!isUiCdn) return;
    event.respondWith(
      caches.open(CDN_CACHE_NAME).then(async (cache) => {
        const cached = await cache.match(event.request);
        const netFetch = fetch(event.request)
          .then((res) => {
            if (res && (res.status === 200 || res.type === 'opaque')) {
              cache.put(event.request, res.clone()).catch(() => {});
            }
            return res;
          })
          .catch(() => cached);
        return cached || netFetch;
      })
    );
    return;
  }

  // Lewati cache SW untuk bundle runtime Flutter Web (Customer, POS /pos/ & Office /office/) agar tidak pernah timeout / basi di iOS Safari
  if (
    url.pathname === '/pos' ||
    url.pathname === '/pos.html' ||
    url.pathname === '/pos/' ||
    url.pathname.startsWith('/pos/') ||
    url.pathname === '/office' ||
    url.pathname === '/office.html' ||
    url.pathname === '/office/' ||
    url.pathname.startsWith('/office/') ||
    url.pathname === '/main.dart.js' ||
    url.pathname === '/flutter.js' ||
    url.pathname === '/flutter_bootstrap.js' ||
    url.pathname === '/version.json' ||
    url.pathname === '/nf-map-frame' ||
    url.pathname === '/nf-map-frame.html' ||
    url.pathname.startsWith('/canvaskit/') ||
    url.pathname.startsWith('/assets/fonts/') ||
    url.pathname.startsWith('/assets/packages/') ||
    url.pathname.startsWith('/assets/assets/') ||
    url.pathname.startsWith('/assets/shaders/') ||
    url.pathname.startsWith('/assets/AssetManifest') ||
    url.pathname === '/assets/FontManifest.json' ||
    url.pathname === '/assets/NOTICES'
  ) {
    return;
  }

  const isNav = event.request.mode === 'navigate';
  const isCodeFile = isNav || url.pathname.endsWith('.html') || url.pathname.endsWith('.js') || url.pathname.endsWith('.css');
  const cacheKey = isNav ? getCanonicalCacheKey(url.pathname) : event.request;

  // NETWORK-FIRST untuk halaman HTML & JS (dengan timeout 3.5 detik -> fallback cache offline)
  // Supaya HP tidak pernah terjebak di versi cache HTML lama saat ada update!
  if (isCodeFile) {
    event.respondWith(
      caches.open(CACHE_NAME).then(async (cache) => {
        const cachedRaw = await cache.match(cacheKey, { ignoreSearch: true });
        const cached = (cachedRaw && cachedRaw.redirected) ? await toCleanResponse(cachedRaw) : cachedRaw;

        const controller = new AbortController();
        const timer = setTimeout(() => controller.abort(), 3500);

        try {
          const networkResponse = await fetch(event.request.url, {
            redirect: 'follow',
            credentials: 'same-origin',
            cache: 'no-cache',
            signal: controller.signal
          });
          clearTimeout(timer);
          if (networkResponse) {
            const cleanRes = await toCleanResponse(networkResponse);
            if (cleanRes && cleanRes.status === 200) {
              await cache.put(cacheKey, cleanRes.clone());
            }
            return cleanRes;
          }
        } catch (err) {
          clearTimeout(timer);
          console.warn('[SW] Network-first fallback to cache:', url.pathname, err?.message || err);
        }

        if (cached) return cached;
        if (isNav) {
          const fallbackHome = await cache.match('/');
          if (fallbackHome) return await toCleanResponse(fallbackHome);
        }
        return new Response('Offline', { status: 503, headers: { 'Content-Type': 'text/plain' } });
      })
    );
    return;
  }

  // CACHE-FIRST + background refresh untuk aset gambar/ikon/manifest (anti-cache HTML fallback!)
  const isImageReq = /\.(?:jpg|jpeg|png|webp|gif|svg|ico)$/i.test(url.pathname);
  const isValidAssetRes = (res) => {
    if (!res || res.status !== 200) return false;
    if (!isImageReq) return true;
    const ct = (res.headers.get('content-type') || '').toLowerCase();
    return ct.startsWith('image/');
  };

  let finishBg = () => {};
  const bgPromise = new Promise((resolve) => { finishBg = resolve; });
  event.waitUntil(bgPromise);

  event.respondWith(
    caches.open(CACHE_NAME).then(async (cache) => {
      let cached = await cache.match(cacheKey, { ignoreSearch: true });
      if (cached && cached.redirected) cached = await toCleanResponse(cached);
      if (cached && !isValidAssetRes(cached)) {
        await cache.delete(cacheKey, { ignoreSearch: true }).catch(() => {});
        cached = undefined;
      }

      const networkFetch = fetch(event.request.url, {
        redirect: 'follow',
        credentials: 'same-origin'
      })
        .then(async (networkResponse) => {
          if (!networkResponse) return networkResponse;
          const cleanRes = await toCleanResponse(networkResponse);
          if (isValidAssetRes(cleanRes)) {
            await cache.put(cacheKey, cleanRes.clone());
          }
          return cleanRes;
        })
        .catch((err) => {
          console.warn('[SW] Static asset offline:', url.pathname, err?.message || err);
          if (cached) return cached;
          throw err;
        });

      if (cached) {
        networkFetch.catch(() => {}).finally(() => finishBg());
        return cached;
      }

      try {
        return await networkFetch;
      } finally {
        finishBg();
      }
    })
  );
});

self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  event.waitUntil(
    self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then((clients) => {
      for (const c of clients) {
        if ('focus' in c) return c.focus();
      }
      if (self.clients.openWindow) return self.clients.openWindow('/');
    })
  );
});
