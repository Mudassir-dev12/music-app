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

---

## 5. After Phase 7 Measurements (with R8 + Resource Shrinking)
| ABI | Baseline Size | After Phase 7 (R8 + Shrink) | Notes |
|---|---|---|---|
| `armeabi-v7a` | 18.0 MB | 19.16 MB (19.2 MB) | Includes `flutter_local_notifications`, core library desugaring, and brand/splash assets |
| `arm64-v8a` | 20.3 MB | 21.53 MB (21.5 MB) | Includes `flutter_local_notifications`, core library desugaring, and brand/splash assets |
| `x86_64` | 21.8 MB | 23.02 MB (23.0 MB) | Includes `flutter_local_notifications`, core library desugaring, and brand/splash assets |

- **Startup & Performance Improvements:**
  - Bounded `PaintingBinding.instance.imageCache` (`maximumSize = 250`, `maximumSizeBytes = 100 MB`) in `client/lib/main.dart`.
  - Added `memCacheWidth` / `memCacheHeight` (`128`) on `TrackRow` and `MiniPlayer` thumbnails.
  - Fixed `MiniPlayer` height (`minHeight: 64`) and >=44x44 touch targets; verified at 200% text scale.
- **After Phase 7 Test Suite:**
  - **Backend `pytest -q`:** 111 passed
  - **Client `flutter analyze`:** 0 issues
  - **Client `flutter test`:** 160 passed
  - **`tool/check_platform_imports.sh`:** Passed (0 violations)
  - **`tool/check_literals.sh`:** Passed (0 violations)
  - **`flutter build web --release`:** Built (`build\web`)
  - **`flutter build apk --release --split-per-abi`:** Built (`arm64-v8a`, `armeabi-v7a`, `x86_64`)
