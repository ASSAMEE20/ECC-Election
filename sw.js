// ════════════════════════════════════════════════════════════════════
//  Service Worker — Election PWA  v3.1
//  Strategy:
//    • Supabase API    → Network-only + Background Sync (ถ้า offline)
//    • Google Fonts    → Cache-first (stale-while-revalidate)
//    • Static assets   → Cache-first, fallback network
//    • Vote requests   → Background Sync queue ถ้า offline
// ════════════════════════════════════════════════════════════════════

const CACHE_VERSION = 'election-v4';
const VOTE_QUEUE    = 'vote-sync-queue';   // IndexedDB key สำหรับ offline votes

const STATIC_ASSETS = [
  './admin.html',
  './vote.html',
  './lobby.html',
  './dashboard.html',
  './index.html',
  'https://cdnjs.cloudflare.com/ajax/libs/xlsx/0.18.5/xlsx.full.min.js',
];

// ── Install ──────────────────────────────────────────────────────────
self.addEventListener('install', e => {
  e.waitUntil(
    caches.open(CACHE_VERSION)
      .then(cache => cache.addAll(STATIC_ASSETS).catch(() => {}))
      .then(() => self.skipWaiting())
  );
});

// ── Activate: clear old caches ───────────────────────────────────────
self.addEventListener('activate', e => {
  e.waitUntil(
    caches.keys()
      .then(keys => Promise.all(
        keys.filter(k => k !== CACHE_VERSION).map(k => caches.delete(k))
      ))
      .then(() => self.clients.claim())
  );
});

// ── Fetch ────────────────────────────────────────────────────────────
self.addEventListener('fetch', e => {
  const { request } = e;
  const url = request.url;

  // ── POST /rpc/submit_vote → network + offline queue ────────────────
  if (url.includes('supabase.co') && url.includes('submit_vote') && request.method === 'POST') {
    e.respondWith(handleVoteRequest(request));
    return;
  }

  // ── Supabase REST API → Network-only (real-time data) ──────────────
  if (url.includes('supabase.co') || url.includes('googleapis.com/maps')) {
    e.respondWith(
      fetch(request).catch(() =>
        new Response(JSON.stringify({ error: 'offline', message: 'ไม่มีการเชื่อมต่ออินเทอร์เน็ต' }), {
          status: 503,
          headers: { 'Content-Type': 'application/json' }
        })
      )
    );
    return;
  }

  // ── Google Fonts → Stale-while-revalidate ──────────────────────────
  if (url.includes('fonts.googleapis.com') || url.includes('fonts.gstatic.com')) {
    e.respondWith(
      caches.match(request).then(cached => {
        const fetchAndCache = fetch(request).then(res => {
          if (res && res.status === 200) {
            const clone = res.clone();
            caches.open(CACHE_VERSION).then(c => c.put(request, clone));
          }
          return res;
        }).catch(() => cached); // fallback ถ้า network ล้มเหลว
        return cached || fetchAndCache;
      })
    );
    return;
  }

  // ── CDN scripts (bootstrap, sweetalert, chart.js) → Cache-first ───
  if (url.includes('cdnjs.cloudflare.com') || url.includes('cdn.jsdelivr.net')) {
    e.respondWith(
      caches.match(request).then(cached => {
        if (cached) return cached;
        return fetch(request).then(res => {
          if (res && res.status === 200 && res.type !== 'opaque') {
            const clone = res.clone();
            caches.open(CACHE_VERSION).then(c => c.put(request, clone));
          }
          return res;
        });
      })
    );
    return;
  }

  // ── Local static files → Cache-first + network fallback ───────────
  e.respondWith(
    caches.match(request).then(cached => {
      if (cached) return cached;
      return fetch(request).then(res => {
        if (!res || res.status !== 200 || res.type === 'opaque') return res;
        const clone = res.clone();
        caches.open(CACHE_VERSION).then(c => c.put(request, clone));
        return res;
      }).catch(() => {
        // fallback HTML สำหรับ navigation requests
        if (request.destination === 'document') {
          return caches.match('./vote.html');
        }
      });
    })
  );
});

// ── Background Sync: ส่ง vote ที่ค้างอยู่เมื่อ online ───────────────
self.addEventListener('sync', e => {
  if (e.tag === VOTE_QUEUE) {
    e.waitUntil(flushVoteQueue());
  }
});

// ── Push notification support ────────────────────────────────────────
self.addEventListener('push', e => {
  const data = e.data ? e.data.json() : {};
  e.waitUntil(
    self.registration.showNotification(data.title || 'ระบบเลือกตั้ง', {
      body: data.body || '',
      icon: './icons/icon-192x192.png',
      badge: './icons/icon-72x72.png',
    })
  );
});

// ════════════════════════════════════════════════════════════════════
//  HELPERS
// ════════════════════════════════════════════════════════════════════

async function handleVoteRequest(request) {
  try {
    const res = await fetch(request.clone());
    return res;
  } catch {
    // Network failed → queue vote for background sync
    try {
      const body = await request.clone().json();
      await queueVote(body);
      // ลงทะเบียน background sync
      if (self.registration.sync) {
        await self.registration.sync.register(VOTE_QUEUE);
      }
      return new Response(JSON.stringify({
        status: 'queued',
        message: 'ไม่มีอินเทอร์เน็ต — คะแนนของท่านจะถูกส่งอัตโนมัติเมื่อกลับมาออนไลน์'
      }), {
        status: 202,
        headers: { 'Content-Type': 'application/json' }
      });
    } catch (queueErr) {
      return new Response(JSON.stringify({
        status: 'error',
        message: 'ไม่สามารถส่งคะแนนได้ กรุณาตรวจสอบอินเทอร์เน็ต'
      }), {
        status: 503,
        headers: { 'Content-Type': 'application/json' }
      });
    }
  }
}

// ── Simple IDB queue using Cache API as storage ──────────────────────
async function queueVote(payload) {
  const cache = await caches.open(VOTE_QUEUE);
  const key = `vote-${Date.now()}-${Math.random().toString(36).slice(2)}`;
  await cache.put(new Request(key), new Response(JSON.stringify(payload)));
}

async function flushVoteQueue() {
  const cache = await caches.open(VOTE_QUEUE);
  const keys = await cache.keys();
  for (const req of keys) {
    try {
      const body = await (await cache.match(req)).json();
      const SB  = 'https://bpnzstkbeltpxpyolczo.supabase.co';
      const KEY = 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImJwbnpzdGtiZWx0cHhweW9sY3pvIiwicm9sZSI6ImFub24iLCJpYXQiOjE3Nzg2NDI1MTgsImV4cCI6MjA5NDIxODUxOH0.gaGgXws0ZGy5DWJ99jCu3drZH3_Owee0pBphmlFTonE';
      const res = await fetch(SB + '/rest/v1/rpc/submit_vote', {
        method: 'POST',
        headers: { 'apikey': KEY, 'Authorization': 'Bearer ' + KEY, 'Content-Type': 'application/json' },
        body: JSON.stringify(body)
      });
      if (res.ok) {
        await cache.delete(req);
        // แจ้ง client ว่าส่งสำเร็จ
        const clients = await self.clients.matchAll();
        clients.forEach(c => c.postMessage({ type: 'VOTE_SYNCED', payload: body }));
      }
    } catch {
      // ยังไม่ online — ลองครั้งหน้า
    }
  }
}
