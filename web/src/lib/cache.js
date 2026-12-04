const memCache = new Map();
const PREFIX = "melodia_cache_v1:";

export function getCached(key, maxAgeMs = 15 * 60 * 1000) {
  const mem = memCache.get(key);
  if (mem && Date.now() - mem.ts < maxAgeMs) {
    return mem.data;
  }
  try {
    const raw = localStorage.getItem(PREFIX + key);
    if (!raw) return null;
    const parsed = JSON.parse(raw);
    if (Date.now() - parsed.ts < maxAgeMs) {
      memCache.set(key, parsed);
      return parsed.data;
    }
    localStorage.removeItem(PREFIX + key);
  } catch (_) {}
  return null;
}

export function setCached(key, data) {
  const entry = { ts: Date.now(), data };
  memCache.set(key, entry);
  try {
    localStorage.setItem(PREFIX + key, JSON.stringify(entry));
  } catch (_) {
    // Prune oldest cache keys if localStorage is full
    try {
      const keys = Object.keys(localStorage).filter((k) => k.startsWith(PREFIX));
      keys.slice(0, Math.ceil(keys.length / 2)).forEach((k) => localStorage.removeItem(k));
      localStorage.setItem(PREFIX + key, JSON.stringify(entry));
    } catch (_) {}
  }
}

export function clearAllCache() {
  memCache.clear();
  try {
    Object.keys(localStorage)
      .filter((k) => k.startsWith(PREFIX))
      .forEach((k) => localStorage.removeItem(k));
  } catch (_) {}
}
