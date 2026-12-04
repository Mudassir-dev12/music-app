import React, { useEffect, useRef, useState } from "react";
import {
  Heart,
  Home,
  Library,
  LogOut,
  Pause,
  Play,
  Plus,
  Search,
  SkipBack,
  SkipForward,
  Trash2,
  Volume2,
} from "lucide-react";
import {
  apiGetCached,
  apiRequest,
  extractTracksFromShelves,
  getStoredTokens,
  login,
  logout,
  register,
  searchSongs,
} from "./lib/api";
import {
  cacheAudioInBackground,
  clearBrowserAudioCache,
  getBrowserAudioCacheStats,
  getPlayableAudioUrl,
} from "./lib/audioCache";
import { clearAllCache } from "./lib/cache";

function formatTime(secs) {
  if (!secs || Number.isNaN(secs)) return "0:00";
  const m = Math.floor(secs / 60);
  const s = Math.floor(secs % 60);
  return `${m}:${s < 10 ? "0" : ""}${s}`;
}

export default function App() {
  const [tokens, setTokens] = useState(() => getStoredTokens());
  const [authMode, setAuthMode] = useState("login");
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [displayName, setDisplayName] = useState("");
  const [authError, setAuthError] = useState("");
  const [authBusy, setAuthBusy] = useState(false);

  const [tab, setTab] = useState("home");
  const [shelves, setShelves] = useState([]);
  const [loadingHome, setLoadingHome] = useState(false);

  const [searchQuery, setSearchQuery] = useState("");
  const [searchResults, setSearchResults] = useState([]);
  const [searching, setSearching] = useState(false);

  const [likedIds, setLikedIds] = useState(new Set());
  const [likedTracks, setLikedTracks] = useState([]);
  const [recentTracks, setRecentTracks] = useState([]);
  const [playlists, setPlaylists] = useState([]);
  const [activePlaylist, setActivePlaylist] = useState(null);
  const [newPlaylistName, setNewPlaylistName] = useState("");

  // Player state
  const audioRef = useRef(null);
  const [queue, setQueue] = useState([]);
  const [currentIdx, setCurrentIdx] = useState(-1);
  const [isPlaying, setIsPlaying] = useState(false);
  const [isLoadingAudio, setIsLoadingAudio] = useState(false);
  const [fromCache, setFromCache] = useState(false);
  const [position, setPosition] = useState(0);
  const [duration, setDuration] = useState(0);
  const [volume, setVolume] = useState(0.9);
  const [playerError, setPlayerError] = useState("");
  const [cachedCount, setCachedCount] = useState(0);

  const currentTrack = currentIdx >= 0 && currentIdx < queue.length ? queue[currentIdx] : null;

  async function refreshCacheStats() {
    const stats = await getBrowserAudioCacheStats();
    setCachedCount(stats.count);
  }

  async function loadInitialData() {
    setLoadingHome(true);
    try {
      const [homeData, chartsData] = await Promise.all([
        apiGetCached("/discover/home", "discover_home", 15 * 60 * 1000, (fresh) => {
          setShelves((prev) => mergeShelves(fresh.shelves || [], prev));
        }),
        apiGetCached("/discover/charts", "discover_charts", 15 * 60 * 1000),
      ]);
      setShelves(mergeShelves(homeData?.shelves || [], chartsData?.shelves || []));
    } catch (e) {
      if (e.message === "AUTH_EXPIRED") {
        setTokens(null);
      }
    } finally {
      setLoadingHome(false);
    }

    try {
      const [likesData, pls, recents] = await Promise.all([
        apiGetCached("/me/likes/ids", "likes_ids", 5 * 60 * 1000, (d) =>
          setLikedIds(new Set(d.video_ids || []))
        ),
        apiGetCached("/me/playlists", "playlists", 5 * 60 * 1000, setPlaylists),
        apiGetCached("/me/recent?limit=20", "recent_20", 2 * 60 * 1000, setRecentTracks),
      ]);
      setLikedIds(new Set(likesData?.video_ids || []));
      setPlaylists(pls || []);
      setRecentTracks(recents || []);
    } catch (_) {}
    refreshCacheStats();
  }

  function mergeShelves(a, b) {
    const seen = new Set();
    const out = [];
    for (const s of [...a, ...b]) {
      if (!s?.title || seen.has(s.title)) continue;
      seen.add(s.title);
      out.push(s);
    }
    return out;
  }

  useEffect(() => {
    if (tokens?.access_token) {
      loadInitialData();
    }
  }, [tokens]);

  async function handleAuthSubmit(e) {
    e.preventDefault();
    setAuthError("");
    setAuthBusy(true);
    try {
      const t =
        authMode === "login"
          ? await login(email.trim(), password)
          : await register(email.trim(), password, displayName.trim());
      setTokens(t);
    } catch (err) {
      setAuthError(err.message || "Authentication failed");
    } finally {
      setAuthBusy(false);
    }
  }

  async function handleLogout() {
    await logout();
    clearAllCache();
    setTokens(null);
    setQueue([]);
    setCurrentIdx(-1);
    setIsPlaying(false);
  }

  async function handleSearch(e) {
    e.preventDefault();
    const q = searchQuery.trim();
    if (!q) return;
    setTab("search");
    setSearching(true);
    try {
      const res = await searchSongs(q);
      setSearchResults(res);
    } catch (err) {
      setPlayerError(err.message);
    } finally {
      setSearching(false);
    }
  }

  async function playQueueAt(tracks, index) {
    if (!tracks.length || index < 0 || index >= tracks.length) return;
    const track = tracks[index];
    setQueue(tracks);
    setCurrentIdx(index);
    setPlayerError("");
    setIsLoadingAudio(true);

    try {
      const { src, fromBrowserCache } = await getPlayableAudioUrl(track.video_id);
      setFromCache(fromBrowserCache);
      const audio = audioRef.current;
      if (!audio) return;
      audio.src = src;
      audio.volume = volume;
      await audio.play();
      setIsPlaying(true);

      // Record play history (fire-and-forget)
      apiRequest("/me/history", {
        method: "POST",
        body: JSON.stringify({
          video_id: track.video_id,
          title: track.title,
          artist: track.artist,
          thumbnail: track.thumbnail,
          duration_seconds: track.duration_seconds,
          listened_seconds: 0,
        }),
      }).catch(() => {});

      // Prefetch next track in queue into browser Cache Storage
      const nextTrack = tracks[index + 1];
      if (nextTrack) {
        cacheAudioInBackground(nextTrack.video_id).then(refreshCacheStats);
      }
      refreshCacheStats();
    } catch (err) {
      setPlayerError(`Playback failed: ${err.message}`);
      setIsPlaying(false);
    } finally {
      setIsLoadingAudio(false);
    }
  }

  function togglePlayPause() {
    const audio = audioRef.current;
    if (!audio || !currentTrack) return;
    if (audio.paused) {
      audio.play().then(() => setIsPlaying(true)).catch(() => {});
    } else {
      audio.pause();
      setIsPlaying(false);
    }
  }

  function skipNext() {
    if (currentIdx + 1 < queue.length) {
      playQueueAt(queue, currentIdx + 1);
    }
  }

  function skipPrev() {
    if (position > 4 && audioRef.current) {
      audioRef.current.currentTime = 0;
      return;
    }
    if (currentIdx > 0) {
      playQueueAt(queue, currentIdx - 1);
    }
  }

  async function toggleLike(track, e) {
    if (e) e.stopPropagation();
    const vid = track.video_id;
    const currentlyLiked = likedIds.has(vid);
    const next = new Set(likedIds);
    if (currentlyLiked) next.delete(vid);
    else next.add(vid);
    setLikedIds(next);

    try {
      await apiRequest(`/me/likes/${encodeURIComponent(vid)}`, {
        method: currentlyLiked ? "DELETE" : "PUT",
        body: currentlyLiked
          ? undefined
          : JSON.stringify({
              title: track.title,
              artist: track.artist,
              thumbnail: track.thumbnail,
              duration_seconds: track.duration_seconds,
            }),
      });
    } catch (_) {}
  }

  async function openLibrary() {
    setTab("library");
    setActivePlaylist(null);
    try {
      const [likesPage, pls, recents] = await Promise.all([
        apiRequest("/me/likes?limit=50"),
        apiRequest("/me/playlists"),
        apiRequest("/me/recent?limit=25"),
      ]);
      setLikedTracks((likesPage?.items || []).map((i) => i.track || i));
      setPlaylists(pls || []);
      setRecentTracks(recents || []);
    } catch (_) {}
  }

  async function handleCreatePlaylist(e) {
    e.preventDefault();
    if (!newPlaylistName.trim()) return;
    try {
      const pl = await apiRequest("/me/playlists", {
        method: "POST",
        body: JSON.stringify({ name: newPlaylistName.trim() }),
      });
      setPlaylists((prev) => [pl, ...prev]);
      setNewPlaylistName("");
    } catch (_) {}
  }

  async function openPlaylistDetail(pl) {
    try {
      const detail = await apiRequest(`/me/playlists/${encodeURIComponent(pl.id)}`);
      setActivePlaylist(detail);
    } catch (_) {}
  }

  if (!tokens?.access_token) {
    return (
      <div className="auth-screen">
        <div className="auth-card">
          <div className="brand-title">
            <span className="brand-dot" />
            Melodia Web
          </div>
          <p className="muted">
            {authMode === "login"
              ? "Sign in to stream with instant browser + SSD caching."
              : "Create a Melodia account."}
          </p>
          <form className="form-group" onSubmit={handleAuthSubmit}>
            {authError && <div className="error-box">{authError}</div>}
            {authMode === "register" && (
              <input
                className="input"
                type="text"
                placeholder="Display Name"
                value={displayName}
                onChange={(e) => setDisplayName(e.target.value)}
              />
            )}
            <input
              className="input"
              type="email"
              placeholder="Email"
              required
              value={email}
              onChange={(e) => setEmail(e.target.value)}
            />
            <input
              className="input"
              type="password"
              placeholder="Password"
              required
              value={password}
              onChange={(e) => setPassword(e.target.value)}
            />
            <button className="btn-primary" type="submit" disabled={authBusy}>
              {authBusy ? "Please wait..." : authMode === "login" ? "Sign In" : "Create Account"}
            </button>
          </form>
          <div style={{ marginTop: 14, textAlign: "center" }}>
            <button
              className="btn-ghost"
              onClick={() => {
                setAuthError("");
                setAuthMode(authMode === "login" ? "register" : "login");
              }}
            >
              {authMode === "login" ? "Need an account? Register" : "Already have an account? Sign In"}
            </button>
          </div>
        </div>
      </div>
    );
  }

  return (
    <div className="app-shell">
      <aside className="sidebar">
        <div className="brand-title" style={{ marginBottom: 0 }}>
          <span className="brand-dot" />
          Melodia
        </div>
        <nav className="nav-list">
          <button className={`nav-btn ${tab === "home" ? "active" : ""}`} onClick={() => setTab("home")}>
            <Home size={18} /> Home
          </button>
          <button className={`nav-btn ${tab === "search" ? "active" : ""}`} onClick={() => setTab("search")}>
            <Search size={18} /> Search
          </button>
          <button className={`nav-btn ${tab === "library" ? "active" : ""}`} onClick={openLibrary}>
            <Library size={18} /> Library
          </button>
        </nav>

        <div className="sidebar-footer">
          <div className="cache-pill" title="Songs cached locally in browser Cache Storage">
            <span className="cache-dot" />
            Browser Cache: {cachedCount} songs
          </div>
          <button
            className="btn-ghost"
            onClick={async () => {
              await clearBrowserAudioCache();
              clearAllCache();
              refreshCacheStats();
            }}
          >
            <Trash2 size={13} style={{ marginRight: 6, verticalAlign: "middle" }} />
            Clear Cache
          </button>
          <button className="btn-ghost" onClick={handleLogout}>
            <LogOut size={13} style={{ marginRight: 6, verticalAlign: "middle" }} />
            Sign Out
          </button>
        </div>
      </aside>

      <main className="main-content">
        <div className="topbar">
          <form className="search-form" onSubmit={handleSearch}>
            <input
              className="input"
              type="text"
              placeholder="Search songs, artists..."
              value={searchQuery}
              onChange={(e) => setSearchQuery(e.target.value)}
            />
            <button className="btn-primary" type="submit">
              Search
            </button>
          </form>
          {playerError && <div className="error-box">{playerError}</div>}
        </div>

        {tab === "home" && (
          <div>
            {loadingHome && shelves.length === 0 && <p className="muted">Loading music feed...</p>}
            {shelves.map((shelf) => {
              const tracks = extractTracksFromShelves([shelf]);
              if (!tracks.length) return null;
              return (
                <section className="shelf-block" key={shelf.title}>
                  <h2 className="section-title">{shelf.title}</h2>
                  <div className="track-grid">
                    {tracks.slice(0, 12).map((t, i) => (
                      <div
                        key={t.video_id}
                        className={`track-card ${currentTrack?.video_id === t.video_id ? "playing" : ""}`}
                        onClick={() => playQueueAt(tracks, i)}
                      >
                        <div className="cover-wrap">
                          {t.thumbnail && <img className="cover-img" src={t.thumbnail} alt={t.title} loading="lazy" />}
                        </div>
                        <div className="track-title">{t.title}</div>
                        <div className="track-artist">{t.artist}</div>
                      </div>
                    ))}
                  </div>
                </section>
              );
            })}
          </div>
        )}

        {tab === "search" && (
          <div>
            <h2 className="section-title">
              {searching ? "Searching..." : `Results${searchQuery ? ` for "${searchQuery}"` : ""}`}
            </h2>
            <div className="track-rows">
              {searchResults.map((t, i) => (
                <div
                  key={t.video_id}
                  className={`track-row ${currentTrack?.video_id === t.video_id ? "playing" : ""}`}
                  onClick={() => playQueueAt(searchResults, i)}
                >
                  {t.thumbnail && <img className="row-thumb" src={t.thumbnail} alt="" loading="lazy" />}
                  <div className="row-meta">
                    <div className="track-title">{t.title}</div>
                    <div className="track-artist">{t.artist}</div>
                  </div>
                  <span className="muted">{formatTime(t.duration_seconds)}</span>
                  <button
                    className={`icon-btn ${likedIds.has(t.video_id) ? "liked" : ""}`}
                    onClick={(e) => toggleLike(t, e)}
                    aria-label="Like"
                  >
                    <Heart size={18} fill={likedIds.has(t.video_id) ? "currentColor" : "none"} />
                  </button>
                </div>
              ))}
              {!searching && searchResults.length === 0 && (
                <p className="muted">Type a song or artist above to search.</p>
              )}
            </div>
          </div>
        )}

        {tab === "library" && (
          <div>
            <h2 className="section-title">Playlists</h2>
            <form onSubmit={handleCreatePlaylist} style={{ display: "flex", gap: 8, maxWidth: 380, marginBottom: 16 }}>
              <input
                className="input"
                type="text"
                placeholder="New playlist name..."
                value={newPlaylistName}
                onChange={(e) => setNewPlaylistName(e.target.value)}
              />
              <button className="btn-primary" type="submit">
                <Plus size={16} />
              </button>
            </form>

            {activePlaylist ? (
              <div style={{ marginBottom: 24 }}>
                <button className="btn-ghost" onClick={() => setActivePlaylist(null)} style={{ marginBottom: 12 }}>
                  &larr; All Playlists
                </button>
                <h3>{activePlaylist.name}</h3>
                <div className="track-rows">
                  {(activePlaylist.tracks?.items || []).map((item, idx, arr) => {
                    const t = item.track;
                    const list = arr.map((x) => x.track);
                    return (
                      <div key={t.video_id} className="track-row" onClick={() => playQueueAt(list, idx)}>
                        {t.thumbnail && <img className="row-thumb" src={t.thumbnail} alt="" />}
                        <div className="row-meta">
                          <div className="track-title">{t.title}</div>
                          <div className="track-artist">{t.artist}</div>
                        </div>
                      </div>
                    );
                  })}
                </div>
              </div>
            ) : (
              <div className="track-rows" style={{ marginBottom: 28 }}>
                {playlists.map((pl) => (
                  <div key={pl.id} className="track-row" onClick={() => openPlaylistDetail(pl)}>
                    <div className="row-meta">
                      <div className="track-title">{pl.name}</div>
                      <div className="track-artist">{pl.track_count || 0} tracks</div>
                    </div>
                  </div>
                ))}
              </div>
            )}

            <h2 className="section-title">Liked Songs</h2>
            <div className="track-rows" style={{ marginBottom: 28 }}>
              {likedTracks.map((t, i) => (
                <div key={t.video_id} className="track-row" onClick={() => playQueueAt(likedTracks, i)}>
                  {t.thumbnail && <img className="row-thumb" src={t.thumbnail} alt="" />}
                  <div className="row-meta">
                    <div className="track-title">{t.title}</div>
                    <div className="track-artist">{t.artist}</div>
                  </div>
                </div>
              ))}
            </div>

            <h2 className="section-title">Recently Played</h2>
            <div className="track-rows">
              {recentTracks.map((t, i) => (
                <div key={`${t.video_id}-${i}`} className="track-row" onClick={() => playQueueAt(recentTracks, i)}>
                  {t.thumbnail && <img className="row-thumb" src={t.thumbnail} alt="" />}
                  <div className="row-meta">
                    <div className="track-title">{t.title}</div>
                    <div className="track-artist">{t.artist}</div>
                  </div>
                </div>
              ))}
            </div>
          </div>
        )}
      </main>

      <audio
        ref={audioRef}
        onTimeUpdate={(e) => setPosition(e.target.currentTime)}
        onLoadedMetadata={(e) => setDuration(e.target.duration || 0)}
        onEnded={skipNext}
        onPlay={() => setIsPlaying(true)}
        onPause={() => setIsPlaying(false)}
      />

      <footer className="player-bar">
        <div className="player-now">
          {currentTrack?.thumbnail && <img className="row-thumb" src={currentTrack.thumbnail} alt="" />}
          <div className="row-meta">
            <div className="track-title">{currentTrack ? currentTrack.title : "Nothing playing"}</div>
            <div className="track-artist">
              {isLoadingAudio ? "Loading..." : currentTrack ? currentTrack.artist : "Select a song"}
            </div>
          </div>
        </div>

        <div className="player-controls">
          <div className="control-btns">
            <button className="icon-btn" onClick={skipPrev} aria-label="Previous">
              <SkipBack size={20} />
            </button>
            <button className="play-fab" onClick={togglePlayPause} aria-label="Play or Pause">
              {isPlaying ? <Pause size={18} /> : <Play size={18} />}
            </button>
            <button className="icon-btn" onClick={skipNext} aria-label="Next">
              <SkipForward size={20} />
            </button>
          </div>
          <div className="seek-row">
            <span>{formatTime(position)}</span>
            <input
              className="seek-slider"
              type="range"
              min={0}
              max={duration || 1}
              value={position}
              onChange={(e) => {
                const v = Number(e.target.value);
                setPosition(v);
                if (audioRef.current) audioRef.current.currentTime = v;
              }}
            />
            <span>{formatTime(duration)}</span>
          </div>
        </div>

        <div className="player-extra">
          {fromCache && <span className="badge-hit">CACHED</span>}
          <Volume2 size={16} color="#98a1b3" />
          <input
            type="range"
            min={0}
            max={1}
            step={0.05}
            value={volume}
            style={{ width: 85, accentColor: "var(--accent)" }}
            onChange={(e) => {
              const v = Number(e.target.value);
              setVolume(v);
              if (audioRef.current) audioRef.current.volume = v;
            }}
          />
        </div>
      </footer>
    </div>
  );
}
