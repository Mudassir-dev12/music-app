#!/usr/bin/env bash
set -euo pipefail

DART_DEFINES_FILE="dart_defines.json"

for arg in "$@"; do
  case "$arg" in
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
  echo "ERROR: Refusing web release build with embedded credentials (LOCAL_* / DEV_LOGIN_* / ALLOW_SILENT_LOGIN_IN_RELEASE) in $DART_DEFINES_FILE." >&2
  exit 1
fi

flutter build web --release --dart-define-from-file="$DART_DEFINES_FILE"
"$SCRIPT_DIR/check_no_embedded_credentials.sh"
echo "Web release built in: $CLIENT_DIR/build/web"
