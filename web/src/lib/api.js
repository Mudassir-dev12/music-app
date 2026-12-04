import { getCached, setCached } from "./cache";

export const API_BASE = "https://music.muhammadrehan-dev.me";

const TOKEN_KEY = "melodia_tokens_v1";

export function getStoredTokens() {
  try {
    const raw = localStorage.getItem(TOKEN_KEY);
    return raw ? JSON.parse(raw) : null;
  } catch (_) {
    return null;
  }
}

export function saveTokens(tokens) {
  if (!tokens) {
    localStorage.removeItem(TOKEN_KEY);
    return;
  }
  localStorage.setItem(TOKEN_KEY, JSON.stringify(tokens));
}

let refreshPromise = null;

async function refreshTokens() {
  if (refreshPromise) return refreshPromise;
  const tokens = getStoredTokens();
  if (!tokens?.refresh_token) return null;

  refreshPromise = (async () => {
    try {
      const resp = await fetch(`${API_BASE}/auth/refresh`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ refresh_token: tokens.refresh_token }),
      });
      if (!resp.ok) {
        saveTokens(null);
        return null;
      }
      const next = await resp.json();
      saveTokens(next);
      return next;
    } catch (_) {
      return null;
    } finally {
      refreshPromise = null;
    }
  })();

  return refreshPromise;
}

export async function apiRequest(path, options = {}, retry = true) {
  const tokens = getStoredTokens();
  const headers = { ...(options.headers || {}) };
  if (options.body && !headers["Content-Type"]) {
    headers["Content-Type"] = "application/json";
  }
  if (tokens?.access_token) {
    headers["Authorization"] = `Bearer ${tokens.access_token}`;
  }

  const resp = await fetch(`${API_BASE}${path}`, { ...options, headers });
  if (resp.status === 401 && retry && tokens?.refresh_token) {
    const next = await refreshTokens();
    if (next?.access_token) {
      return apiRequest(path, options, false);
    }
    throw new Error("AUTH_EXPIRED");
  }
  if (!resp.ok) {
    let detail = `HTTP ${resp.status}`;
    try {
      const err = await resp.json();
      if (err.detail) detail = err.detail;
    } catch (_) {}
    throw new Error(detail);
  }
  if (resp.status === 204) return null;
  return resp.json();
}

export async function apiGetCached(path, cacheKey, maxAgeMs, onUpdate) {
  const cached = getCached(cacheKey, maxAgeMs);
  const netPromise = apiRequest(path).then((fresh) => {
    setCached(cacheKey, fresh);
    if (onUpdate) onUpdate(fresh);
    return fresh;
  });
  if (cached) {
    netPromise.catch(() => {});
    return cached;
  }
  return netPromise;
}

export async function login(email, password) {
  const data = await apiRequest(
    "/auth/login",
    {
      method: "POST",
      body: JSON.stringify({ email, password }),
    },
    false
  );
  saveTokens(data);
  return data;
}

export async function register(email, password, displayName) {
  const data = await apiRequest(
    "/auth/register",
    {
      method: "POST",
      body: JSON.stringify({ email, password, display_name: displayName || undefined }),
    },
    false
  );
  saveTokens(data);
  return data;
}

export async function logout() {
  const tokens = getStoredTokens();
  if (tokens?.refresh_token) {
    try {
      await apiRequest("/auth/logout", {
        method: "POST",
        body: JSON.stringify({ refresh_token: tokens.refresh_token }),
      });
    } catch (_) {}
  }
  saveTokens(null);
}

export async function fetchTicket(videoId) {
  return apiRequest(`/audio/${encodeURIComponent(videoId)}/ticket`, {
    method: "POST",
    body: JSON.stringify({ purpose: "stream" }),
  });
}

export function extractTracksFromShelves(shelves = []) {
  const list = [];
  for (const shelf of shelves) {
    for (const item of shelf.items || []) {
      const t = item.track || (item.kind === "track" ? item : null);
      if (t && (t.video_id || t.id)) {
        list.push({
          video_id: t.video_id || t.id,
          title: t.title || item.title,
          artist: t.artist || item.subtitle || "Unknown Artist",
          thumbnail: t.thumbnail || item.thumbnail || "",
          duration_seconds: t.duration_seconds || null,
          album: t.album || null,
        });
      }
    }
  }
  return list;
}

export async function searchSongs(query) {
  const key = `search:${query.trim().toLowerCase()}`;
  const cached = getCached(key, 10 * 60 * 1000);
  if (cached) return cached;

  const data = await apiRequest(`/search?q=${encodeURIComponent(query)}&filter=songs&limit=25`);
  const tracks = [];
  if (Array.isArray(data.results)) {
    for (const item of data.results) {
      const t = item.track || item;
      if (t?.video_id || t?.id) {
        tracks.push({
          video_id: t.video_id || t.id,
          title: t.title,
          artist: t.artist || t.subtitle || "Unknown Artist",
          thumbnail: t.thumbnail || "",
          duration_seconds: t.duration_seconds || null,
          album: t.album || null,
        });
      }
    }
  } else if (Array.isArray(data.sections)) {
    tracks.push(...extractTracksFromShelves(data.sections));
  }
  setCached(key, tracks);
  return tracks;
}
