# Melodia Release Guide

This document covers creating signed Android release builds, web release builds, versioning, verification, and iOS signing outlines.

---

## 1. Android Signing Setup (One-Time)

> [!CAUTION]
> **Back up your keystore immediately.** If you lose your upload keystore or its passwords, you cannot ship updates over an existing installed APK or Play Store listing. Never commit `*.jks`, `*.keystore`, or `key.properties` to git.

### Generate the upload keystore (Windows PowerShell)

```powershell
keytool -genkey -v `
  -keystore client\android\app\upload-keystore.jks `
  -storetype JKS `
  -keyalg RSA -keysize 2048 -validity 10000 `
  -alias upload
```

### Create `client/android/key.properties` (gitignored)

Create `client/android/key.properties` with your chosen passwords:

```properties
storePassword=YOUR_STORE_PASSWORD
keyPassword=YOUR_KEY_PASSWORD
keyAlias=upload
storeFile=app/upload-keystore.jks
```

If `key.properties` is absent, `client/android/app/build.gradle.kts` prints a warning and falls back to the debug signing key so local builds still succeed.

---

## 2. Production `dart_defines.json`

Ensure `client/dart_defines.json` (gitignored) points `API_URL` to your HTTPS production server and does **not** use `127.0.0.1` or `localhost`:

```json
{
  "API_URL": "https://music.example.com",
  "APP_NAME": "Melodia"
}
```

> [!WARNING]
> For **Web** release builds, never include `LOCAL_EMAIL` or `LOCAL_PASSWORD` in `dart_defines.json` — `--dart-define` values are compiled directly into the public JavaScript bundle. `tool/build_web.ps1` refuses to build if those keys are present unless `-AllowSilentLogin` is explicitly passed.

---

## 3. Building Releases

### Android (Split-per-ABI APKs or App Bundle)

```powershell
cd client
.\tool\build_android.ps1
# Or App Bundle (.aab):
.\tool\build_android.ps1 -AppBundle
# Or local unsigned/debug-signed test without key.properties:
.\tool\build_android.ps1 -AllowDebugSigning
```

### Verify APK Signature

```powershell
# Using Android SDK build-tools apksigner:
apksigner verify --print-certs client\build\app\outputs\flutter-apk\app-arm64-v8a-release.apk
```

### Web Release

```powershell
cd client
.\tool\build_web.ps1
```

---

## 4. Installing on a Phone (Android)

Via ADB (with USB debugging enabled):

```powershell
adb install -r client\build\app\outputs\flutter-apk\app-arm64-v8a-release.apk
```

Or copy `app-arm64-v8a-release.apk` (for modern 64-bit phones) to your phone and open it to install.

---

## 5. Versioning Rule

Update `version: x.y.z+N` in `client/pubspec.yaml` before every release:
- `x.y.z` is the user-visible `versionName`.
- `+N` is the monotonic integer `versionCode` (increment `+N` on every build; Flutter's `--split-per-abi` automatically adds the ABI offset).

---

## 6. Release Verification Checklist

Run these checks on a physical Android device before distributing a release build:

1. **Playback & Lock Screen:** Play a track, lock the screen, verify artwork, title, artist, play/pause/next/previous, and the heart (like) action on the media notification.
2. **Audio Focus & Headphones:** Unplug wired/Bluetooth headphones (playback pauses); start another media app or receive a phone call (ducks or pauses, then resumes cleanly if paused by a transient interruption).
3. **Sleep Timer:** Start a 15m or End-of-Song timer from Now Playing or track `...` menu; verify moon indicator in Mini Player and 5-second fadeout on completion.
4. **Background Downloads:** Queue multiple tracks on Android, background the app or lock the screen, verify the persistent download notification updates progress and finishes all tracks.
5. **Offline & Session Restore:** Toggle airplane mode, verify downloaded tracks play; swipe-kill the app and reopen, verify the last queue and position restore.
6. **Diagnostics:** Open **Settings -> Report a problem**, verify no tokens/passwords/query strings appear in any logged entries, and test **Copy report**.

---

## 7. iOS Signing Outline (macOS / Xcode)

1. Open `client/ios/Runner.xcworkspace` in Xcode.
2. Under **Runner -> Signing & Capabilities**, select your Apple Developer **Team** and unique **Bundle Identifier**.
3. Confirm **Background Modes** includes **Audio, AirPlay, and Picture in Picture**.
4. Build the release archive:
   ```bash
   cd client
   flutter build ipa --release --dart-define-from-file=dart_defines.json
   ```
5. Note: iOS does not keep in-app Dart download loops running indefinitely in the background; keep the app open while downloading large queues on iOS.
