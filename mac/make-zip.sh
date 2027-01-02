#!/bin/bash
# Build <APP>-<shortsha>.zip from a git repo: top folder <APP>/ holds a
# `git archive` of that SHA plus a root <APP>/VERSION file with the full SHA
# (the layout pass-tier.sh and compile-first.sh expect).
#
# Usage: make-zip.sh <fullsha> [repo] [outdir]
#   repo   default: BOX_REPO from app-config.sh
#   outdir default: BOX_OUTDIR from app-config.sh
#
# Safe to run while a coding job is in flight: read-only (`git archive`,
# `git cat-file`, `git rev-parse`). Never checkout, edit, stage or commit
# in the wrapper clone. Mid-job compile checks use this on the wrapper
# clone because the wrapper pushes only when the job exits.
#
# Uses `zip` when present, else python3 zipfile (keeps the executable bit).
# Never runs on the Mac. Never includes .git.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
if [ -f "$HERE/app-config.sh" ]; then
  # shellcheck source=app-config.sh
  . "$HERE/app-config.sh"
fi
APP="${APP:?app-config.sh must set APP}"
SHA="${1:?usage: make-zip.sh <fullsha> [repo] [outdir]}"
REPO="${2:-${BOX_REPO:?}}"
OUTDIR="${3:-${BOX_OUTDIR:?}}"
S="${SHA:0:7}"
if [ ! -d "$REPO/.git" ]; then
  echo "error: no git repo at $REPO" >&2
  exit 2
fi
git -C "$REPO" cat-file -e "$SHA^{commit}" 2>/dev/null || {
  echo "error: $SHA is not a commit in $REPO" >&2
  exit 2
}
FULL=$(git -C "$REPO" rev-parse "$SHA^{commit}")
if [ "$FULL" != "$SHA" ]; then
  echo "error: pass the full 40-char SHA ($SHA resolves to $FULL)" >&2
  exit 2
fi
WORK=$(mktemp -d "${TMPDIR:-/tmp}/${APP}-zip-XXXXXX")
trap 'rm -rf "$WORK"' EXIT
git -C "$REPO" archive --format=tar --prefix="$APP/" "$SHA" | tar -x -C "$WORK"
printf '%s\n' "$SHA" > "$WORK/$APP/VERSION"
mkdir -p "$OUTDIR"
OUTDIR=$(cd "$OUTDIR" && pwd)
ZIP="$OUTDIR/$APP-$S.zip"
rm -f "$ZIP"
if command -v zip >/dev/null 2>&1; then
  ( cd "$WORK" && zip -qr "$ZIP" "$APP" )
else
  python3 - "$WORK" "$ZIP" "$APP" <<'ZIPPY'
import os, stat, sys, zipfile
root, dest, app = sys.argv[1], sys.argv[2], sys.argv[3]
with zipfile.ZipFile(dest, "w", zipfile.ZIP_DEFLATED) as zf:
    for dirpath, dirnames, filenames in os.walk(os.path.join(root, app)):
        dirnames.sort()
        rel = os.path.relpath(dirpath, root)
        zi = zipfile.ZipInfo(rel + "/")
        zi.external_attr = ((stat.S_IFDIR | 0o755) << 16) | 0x10
        zf.writestr(zi, "")
        for name in sorted(filenames):
            path = os.path.join(dirpath, name)
            mode = os.lstat(path).st_mode
            zi = zipfile.ZipInfo.from_file(path, os.path.join(rel, name))
            zi.compress_type = zipfile.ZIP_DEFLATED
            zi.external_attr = (stat.S_IFREG | (0o755 if mode & 0o111 else 0o644)) << 16
            with open(path, "rb") as f:
                zf.writestr(zi, f.read())
ZIPPY
fi
echo "ZIP=$ZIP"
echo "SHA=$SHA"
echo "SHORT=$S"
echo "BYTES=$(wc -c < "$ZIP" | tr -d ' ')"
unzip -p "$ZIP" "$APP/VERSION" | grep -qx "$SHA" || {
  echo "error: VERSION inside zip does not match $SHA" >&2
  exit 1
}
echo "VERSION ok"
