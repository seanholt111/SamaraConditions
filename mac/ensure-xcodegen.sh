#!/bin/bash
# Put an official XcodeGen release binary in this app's Mac staging folder.
# No system install (no brew, no /usr/local). Safe to re-run; reuses a
# working copy already in the staging folder.
#
# Usage: ensure-xcodegen.sh [staging-dir]
#   staging-dir defaults to MAC_STAGE from app-config.sh in this folder,
#   or $XCODEGEN_STAGE, or ./xcodegen-staging.
# Prints XCODEGEN=/path/to/xcodegen  and  XCODEGEN_SOURCE=staging|path
# Exit 0 if a binary is ready. Exit 1 if neither download nor PATH works.
#
# Download: official xcodegen.zip from
#   https://github.com/yonaskolb/XcodeGen/releases
# Latest by default. Pin with XCODEGEN_VERSION=2.49.0 if needed.
# Fallback: if the download fails, use `xcodegen` already on PATH.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
if [ -f "$HERE/app-config.sh" ]; then
  # shellcheck source=app-config.sh
  . "$HERE/app-config.sh"
fi
STAGE="${1:-${XCODEGEN_STAGE:-${MAC_STAGE:-}}}"
if [ -z "$STAGE" ]; then
  echo "error: pass a staging directory, or set MAC_STAGE / XCODEGEN_STAGE" >&2
  exit 2
fi
DEST="$STAGE/xcodegen"
BIN=""
find_bin() {
  local root="$1" cand
  for cand in "$root/bin/xcodegen" "$root/xcodegen/bin/xcodegen" "$root/xcodegen"; do
    if [ -x "$cand" ] && [ -f "$cand" ]; then
      echo "$cand"
      return 0
    fi
  done
  cand=$(find "$root" -type f -name xcodegen -perm -100 2>/dev/null | head -n 1 || true)
  [ -n "$cand" ] && echo "$cand"
}

if [ -d "$DEST" ]; then
  BIN=$(find_bin "$DEST" || true)
  if [ -n "${BIN:-}" ] && "$BIN" --version >/dev/null 2>&1; then
    echo "XCODEGEN=$BIN"
    echo "XCODEGEN_SOURCE=staging"
    exit 0
  fi
fi

VER="${XCODEGEN_VERSION:-}"
if [ -n "$VER" ]; then
  URL="https://github.com/yonaskolb/XcodeGen/releases/download/$VER/xcodegen.zip"
else
  URL="https://github.com/yonaskolb/XcodeGen/releases/latest/download/xcodegen.zip"
fi

WORK=$(mktemp -d "${TMPDIR:-/tmp}/xcodegen-dl.XXXXXX")
cleanup() { rm -rf "$WORK"; }
trap cleanup EXIT
ZIP="$WORK/xcodegen.zip"
echo "downloading official XcodeGen release: $URL" >&2
if command -v curl >/dev/null 2>&1; then
  curl -fsSL -o "$ZIP" "$URL" || true
elif command -v wget >/dev/null 2>&1; then
  wget -q -O "$ZIP" "$URL" || true
fi

if [ -s "$ZIP" ]; then
  mkdir -p "$WORK/unpacked"
  if unzip -q "$ZIP" -d "$WORK/unpacked" 2>/dev/null; then
    NEW=$(find_bin "$WORK/unpacked" || true)
    if [ -n "${NEW:-}" ]; then
      rm -rf "$DEST"
      mkdir -p "$DEST"
      cp -R "$WORK/unpacked"/. "$DEST/"
      BIN=$(find_bin "$DEST" || true)
    fi
  fi
fi

if [ -n "${BIN:-}" ] && [ -x "$BIN" ]; then
  echo "XCODEGEN=$BIN"
  echo "XCODEGEN_SOURCE=staging"
  exit 0
fi

# Fallback: an xcodegen already on PATH (no system install is performed).
if command -v xcodegen >/dev/null 2>&1; then
  BIN=$(command -v xcodegen)
  echo "XCODEGEN=$BIN"
  echo "XCODEGEN_SOURCE=path"
  echo "NOTE: official download failed or was empty; falling back to PATH $BIN" >&2
  exit 0
fi

echo "error: could not download official XcodeGen into $DEST, and none is on PATH" >&2
exit 1
