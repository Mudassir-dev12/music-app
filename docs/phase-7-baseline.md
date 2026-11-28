# Phase 7 Baseline Measurements

Recorded on branch `phase-7-polish` before Phase 7 changes.

## 1. Environment & Detection
- **Phase 5 Downloads:** Present (`client/lib/downloads/`)
- **Performance Work:** Present (`AudioCache`, `PrefetchCoordinator`, `PlaybackMetrics`, buffering constants)
- **Connected Android Device/Emulator:** None available during baseline run (Windows desktop only)

## 2. APK Size Baseline (`flutter build apk --release --split-per-abi`)
| ABI | Baseline Size |
|---|---|
| `armeabi-v7a` | 18.0 MB |
| `arm64-v8a` | 20.3 MB |
| `x86_64` | 21.8 MB |

*(Built without R8 minification or resource shrinking enabled yet.)*

## 3. Startup & Frame Jank Baseline
- **Cold start (profile mode):** Not measured (no Android device or emulator connected).
- **Scrolling jank frames (profile mode):** Not measured (no Android device or emulator connected).
- **Pre-change code audit notes:**
  - `main.dart` / `app.dart` runs `AudioCache.init()` and `DownloadManager.init()` eagerly on provider creation; we will defer non-critical initialization until after the first frame (`WidgetsBinding.instance.addPostFrameCallback`).
  - Image decoding and list rebuilding will be audited for `cacheWidth` / `memCacheWidth` and scoped Riverpod `select` usage.

## 4. Test Suite Baseline
- **Backend `pytest -q`:** 111 passed
- **Client `flutter test`:** 138 passed
