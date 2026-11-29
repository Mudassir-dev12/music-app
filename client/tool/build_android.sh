#!/usr/bin/env bash
set -euo pipefail

APP_BUNDLE=0
ALLOW_DEBUG_SIGNING=0
DART_DEFINES_FILE="dart_defines.json"

for arg in "$@"; do
  case "$arg" in
    --app-bundle) APP_BUNDLE=1 ;;
    --allow-debug-signing) ALLOW_DEBUG_SIGNING=1 ;;
    --dart-defines=*) DART_DEFINES_FILE="${arg#*=}" ;;
    *)
      echo "Unknown option: $arg" >&2
      exit 1
      ;;
  esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CLIENT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$CLIENT_DIR"

if [[ ! -f "$DART_DEFINES_FILE" ]]; then
  echo "ERROR: Missing $DART_DEFINES_FILE in $CLIENT_DIR." >&2
  exit 1
fi

API_URL=$(python3 -c "import json,sys; d=json.load(open(sys.argv[1])); print(d.get('API_URL',''))" "$DART_DEFINES_FILE")
if [[ -z "$API_URL" ]]; then
  echo "ERROR: API_URL is missing in $DART_DEFINES_FILE." >&2
  exit 1
fi

if [[ "$API_URL" =~ ^https?://(127\.0\.0\.1|localhost|0\.0\.0\.0)(:[0-9]+)?(/|$) ]]; then
  echo "ERROR: API_URL ($API_URL) points to loopback. Use production URL for release." >&2
  exit 1
fi

HAS_FORBIDDEN=$(python3 -c "import json,sys; d=json.load(open(sys.argv[1])); print('1' if any(d.get(k) for k in ('LOCAL_EMAIL','LOCAL_PASSWORD','DEV_LOGIN_EMAIL','DEV_LOGIN_PASSWORD','ALLOW_SILENT_LOGIN_IN_RELEASE')) else '0')" "$DART_DEFINES_FILE")
if [[ "$HAS_FORBIDDEN" == "1" ]]; then
  echo "ERROR: Refusing Android release build with embedded credentials in $DART_DEFINES_FILE." >&2
  exit 1
fi

"$SCRIPT_DIR/check_no_embedded_credentials.sh"

if [[ ! -f "android/key.properties" && "$ALLOW_DEBUG_SIGNING" -eq 0 ]]; then
  echo "ERROR: Missing android/key.properties. See docs/RELEASE.md or pass --allow-debug-signing." >&2
  exit 1
fi

if [[ "$APP_BUNDLE" -eq 1 ]]; then
  flutter build appbundle --release --dart-define-from-file="$DART_DEFINES_FILE"
else
  flutter build apk --release --split-per-abi --dart-define-from-file="$DART_DEFINES_FILE"
  ls -lh build/app/outputs/flutter-apk/*-release.apk
fi
