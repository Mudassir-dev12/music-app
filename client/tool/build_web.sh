#!/usr/bin/env bash
set -euo pipefail

ALLOW_SILENT_LOGIN=0
DART_DEFINES_FILE="dart_defines.json"

for arg in "$@"; do
  case "$arg" in
    --allow-silent-login) ALLOW_SILENT_LOGIN=1 ;;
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

HAS_SILENT=$(python3 -c "import json,sys; d=json.load(open(sys.argv[1])); print('1' if d.get('LOCAL_EMAIL') or d.get('LOCAL_PASSWORD') else '0')" "$DART_DEFINES_FILE")
if [[ "$HAS_SILENT" == "1" ]]; then
  echo "WARNING: LOCAL_EMAIL / LOCAL_PASSWORD are set in $DART_DEFINES_FILE and will be baked into public JS!" >&2
  if [[ "$ALLOW_SILENT_LOGIN" -eq 0 ]]; then
    echo "ERROR: Refusing web release build. Remove credentials or pass --allow-silent-login." >&2
    exit 1
  fi
fi

flutter build web --release --dart-define-from-file="$DART_DEFINES_FILE"
echo "Web release built in: $CLIENT_DIR/build/web"
