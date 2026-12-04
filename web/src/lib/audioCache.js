import { API_BASE, fetchTicket } from "./api";

const AUDIO_CACHE_NAME = "melodia-audio-v1";
const ticketMemCache = new Map(); // videoId -> { url, exp }
const blobUrlCache = new Map(); // videoId -> objectUrl
const inflightPrefetch = new Set();

export async function getTicketUrl(videoId) {
  const cached = ticketMemCache.get(videoId);
  if (cached && cached.exp > Date.now() + 30_000) {
    return cached.url;
  }
  const data = await fetchTicket(videoId);
  const fullUrl = data.url.startsWith("http") ? data.url : `${API_BASE}${data.url}`;
  ticketMemCache.set(videoId, {
    url: fullUrl,
    exp: Date.now() + (data.expires_in || 3600) * 1000,
  });
  return fullUrl;
}

export async function isAudioCachedInBrowser(videoId) {
  if (blobUrlCache.has(videoId)) return true;
  if (!("caches" in window)) return false;
  try {
    const cache = await caches.open(AUDIO_CACHE_NAME);
    const match = await cache.match(`https://melodia.cache/${videoId}`);
    return Boolean(match);
  } catch (_) {
    return false;
  }
}

export async function getPlayableAudioUrl(videoId) {
  if (blobUrlCache.has(videoId)) {
    return { src: blobUrlCache.get(videoId), fromBrowserCache: true };
  }

  if ("caches" in window) {
    try {
      const cache = await caches.open(AUDIO_CACHE_NAME);
      const cachedResp = await cache.match(`https://melodia.cache/${videoId}`);
      if (cachedResp) {
        const blob = await cachedResp.blob();
        const objUrl = URL.createObjectURL(blob);
        blobUrlCache.set(videoId, objUrl);
        return { src: objUrl, fromBrowserCache: true };
      }
    } catch (_) {}
  }

  const streamUrl = await getTicketUrl(videoId);
  // Warm browser Cache Storage in background so next play is instant (0 ms)
  cacheAudioInBackground(videoId, streamUrl);
  return { src: streamUrl, fromBrowserCache: false };
}

export async function cacheAudioInBackground(videoId, streamUrl) {
  if (inflightPrefetch.has(videoId)) return;
  if (await isAudioCachedInBrowser(videoId)) return;
  if (!("caches" in window)) return;

  inflightPrefetch.add(videoId);
  try {
    const url = streamUrl || (await getTicketUrl(videoId));
    const resp = await fetch(url);
    if (resp.ok) {
      const cache = await caches.open(AUDIO_CACHE_NAME);
      await cache.put(`https://melodia.cache/${videoId}`, resp);
    }
  } catch (_) {
  } finally {
    inflightPrefetch.delete(videoId);
  }
}

export async function getBrowserAudioCacheStats() {
  if (!("caches" in window)) return { count: 0 };
  try {
    const cache = await caches.open(AUDIO_CACHE_NAME);
    const keys = await cache.keys();
    return { count: keys.length };
  } catch (_) {
    return { count: 0 };
  }
}

export async function clearBrowserAudioCache() {
  for (const url of blobUrlCache.values()) {
    URL.revokeObjectURL(url);
  }
  blobUrlCache.clear();
  if ("caches" in window) {
    await caches.delete(AUDIO_CACHE_NAME);
  }
}
