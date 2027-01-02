#!/bin/bash
# Suggest a verification tier for pass-tier.sh from a git diff.
# Runs on the box (or any git checkout). The highest tier wins.
# Usage: classify-diff.sh [repo] [from-sha] [to-sha]
# Prints: TIER=<0|1|3> REASON=...   (the file list goes to stderr)
#   3  the checked-in Xcode project (<XCODEPROJ>/*, stands in for project.yml),
#      mac/*.sh, mac/*.py, or a release marker (*RELEASE*, *release-notes*)
#   1  <APP_DIR>/*, <KIT>/Sources/*, <KIT>/Package.swift, <UITESTS_DIR>/*, or any
#      other non-doc file
#   0  docs only (*.md, .gitignore, *.txt), <KIT>/Tests/* only, files the app
#      does not ship (pipeline/, data/, fixtures/, site/, screenshots/, docs/
#      incl. the published docs/conditions.json, heartbeat.txt, .github/),
#      or an empty diff
# The caller still declares the tier; this is a helper.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
if [ -f "$HERE/app-config.sh" ]; then
  # shellcheck source=app-config.sh
  . "$HERE/app-config.sh"
fi
APP="${APP:?}"
KIT="${KIT:?}"
UITESTS="${UITESTS:?}"
XCODEPROJ="${XCODEPROJ:?}"
APP_DIR="${APP_DIR:?}"
UITESTS_DIR="${UITESTS_DIR:?}"
REPO="${1:-${BOX_REPO:?}}"
FROM="${2:-}"
TO="${3:-HEAD}"

if [ ! -d "$REPO/.git" ]; then
  echo "error: no git repo at $REPO" >&2
  exit 2
fi

if [ -z "$FROM" ]; then
  if git -C "$REPO" rev-parse --verify HEAD~1 >/dev/null 2>&1; then
    FROM="HEAD~1"
  else
    FROM="$(git -C "$REPO" hash-object -t tree /dev/null)"
  fi
fi

MAP=$(git -C "$REPO" diff --name-only --diff-filter=ACDMR "$FROM" "$TO") || exit 2
if [ -z "$MAP" ]; then
  echo "TIER=0 REASON=empty-diff"
  exit 0
fi

tier=0
reason="docs-or-logic-tests-only"
bump() {
  if [ "$1" -gt "$tier" ]; then
    tier="$1"
    reason="$2"
  fi
}

while IFS= read -r f; do
  [ -z "$f" ] && continue
  case "$f" in
    *RELEASE*|*release-notes*) bump 3 release-marker; continue ;;
    project.yml) bump 3 project-yml; continue ;;
    "$XCODEPROJ"/*) bump 3 xcode-project; continue ;;
    mac/*.sh|mac/*.py) bump 3 mac-scripts; continue ;;
  esac
  case "$f" in
    *.md|.gitignore|*/.gitignore|*.txt) continue ;;
    "$KIT"/Tests/*) continue ;;
    # Not shipped in the app: the Python pipeline and its data, the Pages
    # folder (the morning job commits docs/conditions.json + heartbeat.txt
    # daily; the app fetches it at run time), old screenshots, CI config.
    pipeline/*|data/*|fixtures/*|site/*|screenshots/*|docs/*|heartbeat.txt|.github/*) continue ;;
    "$APP_DIR"/*|"$KIT"/Sources/*|"$KIT"/Package.swift|"$UITESTS_DIR"/*)
      bump 1 app-or-ui-or-kit-source ;;
    *) bump 1 "other-file:$f" ;;
  esac
done <<< "$MAP"

echo "TIER=$tier REASON=$reason"
echo "FROM=$FROM TO=$TO" >&2
echo "$MAP" | sed 's/^/  /' >&2
