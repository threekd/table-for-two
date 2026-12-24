// Only cache the static recovery page. API responses and photos remain private.
const cacheName = "tft-recovery-1";
self.addEventListener("install", (event) =>
  event.waitUntil(
    caches
      .open(cacheName)
      .then((c) => c.add("/offline-draft.html"))
      .then(() => self.skipWaiting()),
  ),
);
self.addEventListener("activate", (event) =>
  event.waitUntil(self.clients.claim()),
);
self.addEventListener("fetch", (event) => {
  const url = new URL(event.request.url);
  if (
    event.request.mode === "navigate" &&
    url.origin === location.origin &&
    url.pathname === "/" &&
    !url.search
  ) {
    event.respondWith(
      fetch(event.request).catch(async () =>
        (await caches.open(cacheName)).match("/offline-draft.html"),
      ),
    );
  }
});
