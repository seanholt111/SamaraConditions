#!/bin/bash
# Compile-only Mac check: pin/swap like pass-tier.sh, swift test on the
# logic package, project check (this app's Xcode project is checked in, so
# the xcodegen step only confirms it is present; USE_XCODEGEN=1 would run
# xcodegen generate), simulator compile (build) and build-for-testing so the
# UI-test code compiles too.
# No UI tests, no screenshots. Simulator compile uses CODE_SIGNING_ALLOWED=NO.
# Archive, export and upload never run here.
#
# Mid-job: the zip comes from a read-only `git archive` of the wrapper clone
# (make-zip.sh on the box). Do not wait for a GitHub push; the wrapper
# pushes only when the job exits. Never checkout or write in that clone.
#
# Usage: compile-first.sh <fullsha> [--dry-run]     (or DRY_RUN=1)
# Results: $MAC_CACHE/pass-<shortsha>/*.log|*.exit
# Last line: COMPILE-END sha=<sha> swift=<rc> xcodegen=<rc> build=<rc> build-for-testing=<rc>
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
if [ -f "$HERE/app-config.sh" ]; then
  # shellcheck source=app-config.sh
  . "$HERE/app-config.sh"
fi
APP="${APP:?}"
KIT="${KIT:?}"
XCODEPROJ="${XCODEPROJ:?}"
SCHEME="${SCHEME:-$APP}"
USE_XCODEGEN="${USE_XCODEGEN:-1}"
MAC_STAGE="${MAC_STAGE:?}"
MAC_PROJ="${MAC_PROJ:?}"
MAC_CACHE="${MAC_CACHE:?}"

SHA="${1:-}"
if [ -z "$SHA" ] || [ "$SHA" = -h ] || [ "$SHA" = --help ]; then
  sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//'
  exit 2
fi
shift
DRY_RUN="${DRY_RUN:-0}"
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY_RUN=1; shift ;;
    *) echo "error: unknown option $1" >&2; exit 2 ;;
  esac
done

S="${SHA:0:7}"
P="$(dirname "$MAC_PROJ")"
STAGE="$MAC_STAGE"
PROJ="$MAC_PROJ"
C="$MAC_CACHE"
if [ "$DRY_RUN" = 1 ]; then
  C=$(mktemp -d "${TMPDIR:-/tmp}/compile-first-dry.XXXXXX")
fi
OUT="$C/pass-$S"
LOCK="$C/pass.lock"
mkdir -p "$OUT"

log(){ echo "[$(date '+%H:%M:%S')] $*" | tee -a "$OUT/compile-first.log"; }
exec 3>&1
dlog(){ echo "[$(date '+%H:%M:%S')] DRY-RUN step: $*" | tee -a "$OUT/compile-first.log" >&3; }
run() {
  if [ "$DRY_RUN" = 1 ]; then
    dlog "$*"
    return 0
  fi
  "$@"
}
[ "$DRY_RUN" = 1 ] && log "DRY-RUN: printing steps only; scratch folder $C"

if [ -f "$LOCK" ]; then
  OLD_PID=$(awk 'NR==1{print $1}' "$LOCK" 2>/dev/null || true)
  if [ -n "${OLD_PID:-}" ] && kill -0 "$OLD_PID" 2>/dev/null; then
    log "PASS RUNNING pid=$OLD_PID; not swapping the project now. Retry later."
    exit 2
  fi
fi
printf '%s %s compile-first\n' "$$" "$SHA" > "$LOCK"
cleanup_lock() { if [ -f "$LOCK" ] && grep -q "^$$ " "$LOCK"; then rm -f "$LOCK"; fi; }
end() {
  log "COMPILE-END sha=$SHA swift=$2 xcodegen=$3 build=$4 build-for-testing=$5"
  cleanup_lock
  exit "$1"
}

log "compile-first start sha=$SHA short=$S upload=no"
run rm -rf "$STAGE/u-$S"
run mkdir -p "$STAGE/u-$S"
run /usr/bin/ditto -x -k "$STAGE/$APP-$S.zip" "$STAGE/u-$S" || { log "unzip FAILED"; end 1 - - - -; }
if [ "$DRY_RUN" = 1 ]; then V="$SHA"; else V=$(cat "$STAGE/u-$S/$APP/VERSION" 2>/dev/null); fi
[ "$V" = "$SHA" ] || { log "VERSION mismatch: ${V:-missing}"; end 1 - - - -; }
log "VERSION ok"
if [ -d "$PROJ" ] || [ "$DRY_RUN" = 1 ]; then
  OLD=$(cat "$PROJ/VERSION" 2>/dev/null | cut -c1-7)
  run rm -rf "$P/.old-$APP-${OLD:-unknown}"
  run mv "$PROJ" "$P/.old-$APP-${OLD:-unknown}"
fi
run mv "$STAGE/u-$S/$APP" "$PROJ"
run rmdir "$STAGE/u-$S" 2>/dev/null || true
if [ "$DRY_RUN" = 1 ]; then
  dlog "cd $PROJ"
  cd "$C" || exit 1
else
  cd "$PROJ" || { log "cd $PROJ FAILED"; end 1 - - - -; }
fi
B="$C/build-$S"

if [ "$USE_XCODEGEN" = 1 ]; then
  # XcodeGen: official binary in this app's staging folder; PATH is a fallback.
  XCODEGEN=xcodegen
  ENSURE="$HERE/ensure-xcodegen.sh"
  [ -f "$ENSURE" ] || ENSURE="$C/bin/ensure-xcodegen.sh"
  if [ "$DRY_RUN" != 1 ]; then
    if [ -f "$ENSURE" ]; then
      ev=$("$ENSURE" "$STAGE" | tee -a "$OUT/xcodegen-ensure.log")
      XCODEGEN=$(printf '%s\n' "$ev" | awk -F= '/^XCODEGEN=/{print $2; exit}')
      SRC=$(printf '%s\n' "$ev" | awk -F= '/^XCODEGEN_SOURCE=/{print $2; exit}')
      log "xcodegen source=${SRC:-unknown} path=$XCODEGEN"
    fi
    if [ -z "$XCODEGEN" ] || ! command -v "$XCODEGEN" >/dev/null 2>&1 && [ ! -x "$XCODEGEN" ]; then
      echo "xcodegen not available (official download failed and none on PATH)" > "$OUT/xcodegen.log"
      echo 127 > "$OUT/xcodegen.exit"
      log "STOP: xcodegen is not available; cannot generate $XCODEPROJ"
      end 1 - 127 - -
    fi
  fi
  run "$XCODEGEN" generate > "$OUT/xcodegen.log" 2>&1
  XG=$?; echo $XG > "$OUT/xcodegen.exit"
  log "xcodegen generate exit $XG"
else
  # Checked-in project (no project.yml): confirm it is in the pinned tree.
  if [ "$DRY_RUN" = 1 ] || [ -f "$XCODEPROJ/project.pbxproj" ]; then
    echo "xcodegen skipped: checked-in project $XCODEPROJ" > "$OUT/xcodegen.log"
    XG=0
  else
    echo "missing $XCODEPROJ/project.pbxproj in the pinned tree" > "$OUT/xcodegen.log"
    XG=1
  fi
  echo $XG > "$OUT/xcodegen.exit"
  log "xcodegen skipped (checked-in $XCODEPROJ) exit $XG"
fi

(
  run swift test --package-path "$KIT" --scratch-path "$B/spm" > "$OUT/swift-test.log" 2>&1
  echo $? > "$OUT/swift-test.exit"
  log "swift test exit $(cat "$OUT/swift-test.exit")"
) &
PA=$!

if [ "$XG" != 0 ]; then
  wait $PA
  end 1 "$(cat "$OUT/swift-test.exit")" "$XG" - -
fi

DD="$C/build-$S-simcompile/DerivedData"
run xcodebuild -project "$XCODEPROJ" -scheme "$SCHEME" -derivedDataPath "$DD" \
  -sdk iphonesimulator -destination "generic/platform=iOS Simulator" CODE_SIGNING_ALLOWED=NO build \
  > "$OUT/sim-compile.log" 2>&1
BR=$?; echo $BR > "$OUT/sim-compile.exit"
log "sim compile exit $BR"
run xcodebuild -project "$XCODEPROJ" -scheme "$SCHEME" -derivedDataPath "$DD" \
  -sdk iphonesimulator -destination "generic/platform=iOS Simulator" CODE_SIGNING_ALLOWED=NO build-for-testing \
  > "$OUT/build-for-testing.log" 2>&1
BFT=$?; echo $BFT > "$OUT/build-for-testing.exit"
log "build-for-testing exit $BFT"

wait $PA
SW=$(cat "$OUT/swift-test.exit" 2>/dev/null || echo missing)
RC=0
for r in "$SW" "$XG" "$BR" "$BFT"; do [ "$r" = 0 ] || RC=1; done
end $RC "$SW" "$XG" "$BR" "$BFT"
