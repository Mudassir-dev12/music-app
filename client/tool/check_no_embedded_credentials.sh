#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LIB_DIR="$ROOT_DIR/lib"
WEB_JS="$ROOT_DIR/build/web/main.dart.js"

FORBIDDEN_IDENTIFIERS=(
  "ALLOW_SILENT_LOGIN_IN_RELEASE"
  "LOCAL_EMAIL"
  "LOCAL_PASSWORD"
  "LOCAL_INVITE_CODE"
  "service_role"
)

for ident in "${FORBIDDEN_IDENTIFIERS[@]}"; do
  if grep -rn --fixed-strings "$ident" "$LIB_DIR" >/dev/null 2>&1; then
    echo "FAIL: Forbidden credential/flag identifier '$ident' found in $LIB_DIR"
    exit 1
  fi
done

if [[ -f "$WEB_JS" ]]; then
  for ident in "${FORBIDDEN_IDENTIFIERS[@]}"; do
    if grep -q --fixed-strings "$ident" "$WEB_JS"; then
      echo "FAIL: Forbidden identifier '$ident' found in release bundle $WEB_JS"
      exit 1
    fi
  done
  if [[ -n "${DEV_LOGIN_EMAIL:-}" ]] && grep -q --fixed-strings "$DEV_LOGIN_EMAIL" "$WEB_JS"; then
    echo "FAIL: DEV_LOGIN_EMAIL leaked into release bundle $WEB_JS"
    exit 1
  fi
  if [[ -n "${DEV_LOGIN_PASSWORD:-}" ]] && grep -q --fixed-strings "$DEV_LOGIN_PASSWORD" "$WEB_JS"; then
    echo "FAIL: DEV_LOGIN_PASSWORD leaked into release bundle $WEB_JS"
    exit 1
  fi
fi

echo "PASS: No embedded credentials or silent-login flags found."
