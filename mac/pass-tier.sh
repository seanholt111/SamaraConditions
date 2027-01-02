#!/bin/bash
# Tiered Mac pass for SamaraConditions (adapted from the generic template).
# Upload is off by default (opt-in only).
#
# Usage:
#   pass-tier.sh <fullsha> <tier> [options]
#
# Tiers:
#   0  logic/test-only or docs: swift test only (no Xcode build);
#      reuse the last UI results
#   1  small app, kit-source or UI-test change: project check, simulator
#      compile, smoke set + any --only-testing + previous failures, all screenshots
#   2  accepted; runs like tier 3 (this app adds no render or capture step)
#   3  full pass: all UI tests (skip the screenshot class), all screenshots
#   Tiers 1-3 run the UI tests and the screenshots on every UI_DEVICES key
#   (iPhone 17 and iPhone SE (3rd generation)); AX3 is a launch argument.
#
# Options:
#   --only-testing id[,id]    Tier 1: extra UI tests on top of the smoke set
#   --shots-only-testing id   Subset of ScreenshotTests (default: SHOTS_CLASS)
#   --ui-workers N            -parallel-testing-worker-count per device (default 3)
#   --reuse-ui SHA            Tier 0: reuse this SHA's UI results (default: newest green)
#   --dry-run                 Print every step without running it (also DRY_RUN=1)
#   --no-upload               Default. No archive, export or upload.
#   --late-upload             After every required check is green. Needs
#                             UPLOAD_ALLOWED=1 and --build N.
#   --early-upload            After compile, unit tests and targeted UI tests
#                             (fix loop only, after a green full pass, with
#                             the standing OK). Needs UPLOAD_ALLOWED=1 and --build N.
#   --build N                 Build number, required for any upload.
#
# UI tests use -retry-tests-on-failure -test-iterations 2 (one retry).
# Screenshots run in parallel on their own simulator. Only simulators whose
# name starts with $SIM_PREFIX are created or booted. Simulator xcodebuild
# uses CODE_SIGNING_ALLOWED=NO. Stops early on a decisive failure.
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
SCHEME="${SCHEME:-$APP}"
USE_XCODEGEN="${USE_XCODEGEN:-1}"
UI_DEVICES="${UI_DEVICES:?}"
SHOTS_CLASS="${SHOTS_CLASS:?}"
SIM_PREFIX="${SIM_PREFIX:?}"
MAC_STAGE="${MAC_STAGE:?}"
MAC_PROJ="${MAC_PROJ:?}"
MAC_CACHE="${MAC_CACHE:?}"
SHOTS_DIR="${SHOTS_DIR:?}"
UPLOAD_ALLOWED="${UPLOAD_ALLOWED:-0}"
UPLOAD_DEFAULT="${UPLOAD_DEFAULT:-no}"

SHA=""
TIER=""
ONLY_TESTING=""
SHOTS_ONLY="$SHOTS_CLASS"
UI_WORKERS="${UI_WORKERS:-3}"
REUSE_UI=""
DRY_RUN="${DRY_RUN:-0}"
BN=""
UPLOAD_MODE="${UPLOAD_DEFAULT}"

usage() { sed -n '2,36p' "$0" | sed 's/^# \{0,1\}//'; }

if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ] || [ $# -lt 2 ]; then
  usage
  exit 2
fi
SHA="$1"; shift
TIER="$1"; shift
case "$TIER" in
  0|1|2|3) ;;
  *) echo "error: tier must be 0, 1, 2 or 3 (got $TIER)" >&2; exit 2 ;;
esac

while [ $# -gt 0 ]; do
  case "$1" in
    --only-testing) ONLY_TESTING="${2:?}"; shift 2 ;;
    --shots-only-testing) SHOTS_ONLY="${2:?}"; shift 2 ;;
    --ui-workers) UI_WORKERS="${2:?}"; shift 2 ;;
    --reuse-ui) REUSE_UI="${2:?}"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    --no-upload) UPLOAD_MODE=no; shift ;;
    --late-upload) UPLOAD_MODE=late; shift ;;
    --early-upload) UPLOAD_MODE=early; shift ;;
    --build) BN="${2:?}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "error: unknown option $1" >&2; usage; exit 2 ;;
  esac
done

if [ "$UPLOAD_MODE" != no ]; then
  if [ "$UPLOAD_ALLOWED" != 1 ]; then
    echo "error: upload is opt-in; set UPLOAD_ALLOWED=1 in app-config.sh only after the owner has approved TestFlight for this app" >&2
    exit 2
  fi
  if [ -z "$BN" ]; then
    echo "error: --build N is required for --late-upload or --early-upload" >&2
    exit 2
  fi
  if [ -z "${KEY_ID:-}" ] || [ -z "${ISSUER_ID:-}" ]; then
    echo "error: KEY_ID and ISSUER_ID must be set when upload is enabled" >&2
    exit 2
  fi
fi
# Tier 0 never uploads.
if [ "$TIER" = 0 ]; then
  UPLOAD_MODE=no
fi

S="${SHA:0:7}"
P="$(dirname "$MAC_PROJ")"
STAGE="$MAC_STAGE"
PROJ="$MAC_PROJ"
C="$MAC_CACHE"
OUT="$C/pass-$S"
SHOTS="$SHOTS_DIR/$S"
LOCK="$C/pass.lock"
QUEUE="$C/pass.queue"
BIN_FALLBACK="$C/bin"
if [ "$DRY_RUN" = 1 ]; then
  C=$(mktemp -d "${TMPDIR:-/tmp}/pass-tier-dry.XXXXXX")
  OUT="$C/pass-$S"
  SHOTS="$C/shots-$S"
  LOCK="$C/pass.lock"
  QUEUE="$C/pass.queue"
fi
mkdir -p "$OUT" "$C"

log(){ echo "[$(date '+%H:%M:%S')] $*" | tee -a "$OUT/pass-tier.log"; }
exec 3>&1
dlog(){ echo "[$(date '+%H:%M:%S')] DRY-RUN step: $*" | tee -a "$OUT/pass-tier.log" >&3; }
run() {
  if [ "$DRY_RUN" = 1 ]; then
    dlog "$*"
    return 0
  fi
  "$@"
}
[ "$DRY_RUN" = 1 ] && log "DRY-RUN: printing steps only; scratch folder $C"

SMOKE="$SMOKE_TESTS"
if [ "$TIER" = 1 ] && [ -z "$SMOKE" ]; then
  log "WARNING: SMOKE_TESTS is empty in app-config.sh; tier 1 will only run --only-testing and last failures"
fi

# --- lock / queue-newest-commit ---
if [ -f "$LOCK" ]; then
  OLD_PID=$(awk 'NR==1{print $1}' "$LOCK" 2>/dev/null || true)
  if [ -n "${OLD_PID:-}" ] && kill -0 "$OLD_PID" 2>/dev/null; then
    log "PASS RUNNING pid=$OLD_PID ($(tr '\n' ' ' < "$LOCK")); queueing $SHA tier $TIER"
    printf 'SHA=%s TIER=%s TS=%s\n' "$SHA" "$TIER" "$(date '+%F %T %Z')" > "$QUEUE"
    exit 2
  fi
  log "stale lock (pid ${OLD_PID:-?} dead); taking over"
fi
printf '%s %s tier=%s\n' "$$" "$SHA" "$TIER" > "$LOCK"
if [ -f "$QUEUE" ] && grep -q "SHA=$SHA" "$QUEUE"; then
  rm -f "$QUEUE"
fi
cleanup_lock() {
  if [ -f "$LOCK" ] && grep -q "^$$ " "$LOCK"; then
    rm -f "$LOCK"
  fi
}

PIDS=""
kill_kids() {
  local pid
  for pid in $PIDS; do
    if kill -0 "$pid" 2>/dev/null; then
      kill "$pid" 2>/dev/null || true
    fi
  done
}

stop_early() {
  log "STOP EARLY: $1"
  kill_kids
  echo 1 > "$OUT/verify.exit"
}

# --- pin / swap ---
log "pass-tier start sha=$SHA short=$S tier=$TIER workers=$UI_WORKERS upload=$UPLOAD_MODE"
run rm -rf "$STAGE/u-$S"
run mkdir -p "$STAGE/u-$S"
if ! run /usr/bin/ditto -x -k "$STAGE/$APP-$S.zip" "$STAGE/u-$S"; then
  log "unzip FAILED"
  cleanup_lock
  exit 1
fi
if [ "$DRY_RUN" = 1 ]; then V="$SHA"; else V=$(cat "$STAGE/u-$S/$APP/VERSION" 2>/dev/null); fi
if [ "$V" != "$SHA" ]; then
  log "VERSION mismatch: ${V:-missing}"
  echo 1 > "$OUT/verify.exit"
  cleanup_lock
  exit 1
fi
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
  cd "$PROJ" || { log "cd $PROJ FAILED"; cleanup_lock; exit 1; }
fi
B="$C/build-$S"

# --- project: checked in here (USE_XCODEGEN=0), so the xcodegen step only
# confirms the project is in the pinned tree. With USE_XCODEGEN=1 this is the
# template step: official binary in the staging folder; PATH is a fallback.
# Tier 0 is swift test only and needs no Xcode project, so it skips this.
XCODEGEN=xcodegen
if [ "$TIER" != 0 ] && [ "$USE_XCODEGEN" != 1 ]; then
  if [ "$DRY_RUN" = 1 ] || [ -f "$XCODEPROJ/project.pbxproj" ]; then
    echo "xcodegen skipped: checked-in project $XCODEPROJ" > "$OUT/xcodegen.log"
    echo 0 > "$OUT/xcodegen.exit"
  else
    echo "missing $XCODEPROJ/project.pbxproj in the pinned tree" > "$OUT/xcodegen.log"
    echo 1 > "$OUT/xcodegen.exit"
  fi
  log "xcodegen skipped (checked-in $XCODEPROJ) exit $(cat "$OUT/xcodegen.exit")"
  if [ "$(cat "$OUT/xcodegen.exit")" != 0 ]; then
    stop_early "Xcode project $XCODEPROJ missing from the zip"
    cleanup_lock
    exit 1
  fi
elif [ "$TIER" != 0 ]; then
  ENSURE="$HERE/ensure-xcodegen.sh"
  [ -f "$ENSURE" ] || ENSURE="$BIN_FALLBACK/ensure-xcodegen.sh"
  if [ "$DRY_RUN" != 1 ]; then
    if [ -f "$ENSURE" ]; then
      ev=$("$ENSURE" "$STAGE" | tee -a "$OUT/xcodegen-ensure.log")
      XCODEGEN=$(printf '%s\n' "$ev" | awk -F= '/^XCODEGEN=/{print $2; exit}')
      SRC=$(printf '%s\n' "$ev" | awk -F= '/^XCODEGEN_SOURCE=/{print $2; exit}')
      log "xcodegen source=${SRC:-unknown} path=$XCODEGEN"
    fi
    if [ -z "$XCODEGEN" ] || { ! command -v "$XCODEGEN" >/dev/null 2>&1 && [ ! -x "$XCODEGEN" ]; }; then
      echo "xcodegen not available (official download failed and none on PATH)" > "$OUT/xcodegen.log"
      echo 127 > "$OUT/xcodegen.exit"
      stop_early "xcodegen is not available; cannot generate $XCODEPROJ"
      cleanup_lock
      exit 1
    fi
  fi
  run "$XCODEGEN" generate > "$OUT/xcodegen.log" 2>&1
  echo $? > "$OUT/xcodegen.exit"
  log "xcodegen generate exit $(cat "$OUT/xcodegen.exit")"
  if [ "$(cat "$OUT/xcodegen.exit")" != 0 ]; then
    stop_early "xcodegen generate failed"
    cleanup_lock
    exit 1
  fi
fi

# --- background tracks: swift test (all tiers), simulator compile (tier 1-3) ---
( run swift test --package-path "$KIT" --scratch-path "$B/spm" > "$OUT/swift-test.log" 2>&1
  echo $? > "$OUT/swift-test.exit"
  log "swift test exit $(cat "$OUT/swift-test.exit")"
) &
PA=$!; PIDS="$PIDS $PA"

PC=""
if [ "$TIER" != 0 ]; then
  ( run xcodebuild -project "$XCODEPROJ" -scheme "$SCHEME" \
      -derivedDataPath "$C/build-$S-simcompile/DerivedData" -sdk iphonesimulator \
      -destination "generic/platform=iOS Simulator" CODE_SIGNING_ALLOWED=NO build \
      > "$OUT/sim-compile.log" 2>&1
    echo $? > "$OUT/sim-compile.exit"
    log "sim compile exit $(cat "$OUT/sim-compile.exit")"
  ) &
  PC=$!; PIDS="$PIDS $PC"
fi

# Optional device archive, only when upload was opted in.
PAARCH=""
if [ "$UPLOAD_MODE" != no ]; then
  KP="/Users/${MAC_USER}/.appstoreconnect/private_keys/AuthKey_${KEY_ID}.p8"
  mkdir -p "$C/archives"
  ARCH="$C/archives/$APP-$S-b$BN.xcarchive"
  ( run xcodebuild -project "$XCODEPROJ" -scheme "$SCHEME" \
      -destination "generic/platform=iOS" -archivePath "$ARCH" \
      -allowProvisioningUpdates -authenticationKeyPath "$KP" \
      -authenticationKeyID "$KEY_ID" -authenticationKeyIssuerID "$ISSUER_ID" \
      archive 2>&1 | sed -e "s/$KEY_ID/<KEYID>/g" -e "s#$KP#<KEYPATH>#g" > "$OUT/archive.log"
    echo ${PIPESTATUS[0]} > "$OUT/archive.exit"
    log "archive exit $(cat "$OUT/archive.exit")"
  ) &
  PAARCH=$!; PIDS="$PIDS $PAARCH"
fi

reuse_last_ui() {
  local src="" cand
  if [ -n "$REUSE_UI" ]; then
    cand="$C/pass-${REUSE_UI:0:7}"
    if [ "$(cat "$cand/ui-tests.exit" 2>/dev/null)" = 0 ]; then
      src="$cand"
    fi
  fi
  if [ -z "$src" ]; then
    src=$(ls -1dt "$C"/pass-* 2>/dev/null | while read -r d; do
      [ "$(basename "$d")" = "pass-$S" ] && continue
      [ "$(cat "$d/ui-tests.exit" 2>/dev/null)" = 0 ] && { echo "$d"; break; }
    done)
  fi
  if [ -z "$src" ] || [ ! -d "$src" ]; then
    log "tier 0: no prior green UI results to reuse"
    echo "none" > "$OUT/ui-tests.reused-from"
    echo 0 > "$OUT/ui-tests.exit"
    echo 0 > "$OUT/screenshots.exit"
    return 0
  fi
  log "tier 0: reusing UI results from $(basename "$src")"
  basename "$src" > "$OUT/ui-tests.reused-from"
  cp "$src/ui-tests.exit" "$OUT/ui-tests.exit" 2>/dev/null || echo 0 > "$OUT/ui-tests.exit"
  cp "$src/ui-tests.log" "$OUT/ui-tests.log" 2>/dev/null || true
  cp "$src/screenshots.exit" "$OUT/screenshots.exit" 2>/dev/null || echo 0 > "$OUT/screenshots.exit"
}

if [ "$TIER" = 0 ]; then
  wait $PA || true
  if [ "$(cat "$OUT/swift-test.exit")" != 0 ]; then
    log "tier 0 swift test FAILED"
    echo 1 > "$OUT/verify.exit"
    cleanup_lock
    exit 1
  fi
  reuse_last_ui
  echo 0 > "$OUT/verify.exit"
  log "verify exit 0"
  log "PASS-END tier=0 sha=$SHA swift=$(cat "$OUT/swift-test.exit") reused=$(cat "$OUT/ui-tests.reused-from") upload=no"
  cleanup_lock
  exit 0
fi

# --- UI simulator ---
LIBSIM="$HERE/lib-sim.sh"
[ -f "$LIBSIM" ] || LIBSIM="$BIN_FALLBACK/lib-sim.sh"
if [ ! -f "$LIBSIM" ]; then
  echo 1 > "$OUT/sim.exit"
  stop_early "lib-sim.sh not found next to pass-tier.sh or in $BIN_FALLBACK"
  wait $PA $PC 2>/dev/null || true
  cleanup_lock
  exit 1
fi
# shellcheck source=lib-sim.sh
. "$LIBSIM"
# One UI simulator per UI_DEVICES key (iPhone 17, iPhone SE (3rd generation)),
# named ${SIM_PREFIX}<label>-ui. Keys are shell-safe words.
udid_for() { eval "printf '%s' \"\${UI_UDID_$1:-}\""; }
PRIMARY=""
: > "$OUT/sim.log"
SIMRC=0
for key in $UI_DEVICES; do
  case "$key" in
    ''|*[!A-Za-z0-9_]*) echo "bad UI_DEVICES key '$key'" >> "$OUT/sim.log"; SIMRC=1; break ;;
  esac
  [ -n "$PRIMARY" ] || PRIMARY="$key"
  dev=$(sim_device_type "$key") || { echo "no device type for UI_DEVICES key $key" >> "$OUT/sim.log"; SIMRC=1; break; }
  lab=$(sim_device_label "$key" 2>/dev/null || echo "$key")
  u=""
  ensure_app_sim "${SIM_PREFIX}${lab}-ui" u "$dev" >> "$OUT/sim.log" 2>&1 || SIMRC=1
  log "sim setup key=$key udid=${u:-none} name=${SIM_PREFIX}${lab}-ui device=$dev"
  if [ -z "$u" ]; then SIMRC=1; break; fi
  eval "UI_UDID_$key=\$u"
done
echo $SIMRC > "$OUT/sim.exit"
log "sim setup exit $SIMRC devices=$UI_DEVICES"
grep -q '^WARNING' "$OUT/sim.log" && log "$(grep '^WARNING' "$OUT/sim.log" | head -n 1)"
UI_UDID=$(udid_for "$PRIMARY")
if [ "$SIMRC" != 0 ] || [ -z "$UI_UDID" ]; then
  stop_early "sim setup failed (see sim.log)"
  wait $PA $PC 2>/dev/null || true
  cleanup_lock
  exit 1
fi

# Built once for the primary device; the same simulator products run on
# every UI_DEVICES simulator with test-without-building.
run xcodebuild -project "$XCODEPROJ" -scheme "$SCHEME" -derivedDataPath "$B/DerivedData" \
  -destination "platform=iOS Simulator,id=$UI_UDID" CODE_SIGNING_ALLOWED=NO build-for-testing \
  > "$OUT/sim-build.log" 2>&1
echo $? > "$OUT/sim-build.exit"
log "sim build-for-testing exit $(cat "$OUT/sim-build.exit")"

if [ "$(cat "$OUT/sim-build.exit")" != 0 ]; then
  stop_early "sim-build (build-for-testing) failed"
  wait $PA $PC 2>/dev/null || true
  cleanup_lock
  exit 1
fi
if [ -f "$OUT/swift-test.exit" ] && [ "$(cat "$OUT/swift-test.exit")" != 0 ]; then
  stop_early "swift test failed before UI started"
  wait $PA $PC 2>/dev/null || true
  cleanup_lock
  exit 1
fi

# --- UI test selector ---
UI_ARGS=()
if [ "$TIER" = 2 ] || [ "$TIER" = 3 ]; then
  UI_ARGS+=(-skip-testing:"$SHOTS_CLASS")
  [ -n "$ONLY_TESTING" ] && log "tier $TIER runs every UI test; --only-testing ($ONLY_TESTING) adds nothing"
else
  for id in $SMOKE; do
    UI_ARGS+=(-only-testing:"$id")
  done
  if [ -n "$ONLY_TESTING" ]; then
    OLDIFS=$IFS
    IFS=', '
    for id in $ONLY_TESTING; do
      [ -n "$id" ] && UI_ARGS+=(-only-testing:"$id")
    done
    IFS=$OLDIFS
  fi
  if [ -f "$C/last-ui-failures.txt" ]; then
    while IFS= read -r id; do
      [ -n "$id" ] && UI_ARGS+=(-only-testing:"$id")
    done < "$C/last-ui-failures.txt"
  fi
fi

extract_shots() {
  local bundle="$1" dest="$2"
  local exp
  exp=$(mktemp -d "${TMPDIR:-/tmp}/app-shots.XXXXXX")
  run xcrun xcresulttool export attachments --path "$bundle" --output-path "$exp" >/dev/null 2>&1 || true
  python3 - "$exp" "$dest" <<'SHOTPY'
import json, re, shutil, sys
from pathlib import Path
export, out = Path(sys.argv[1]), Path(sys.argv[2])
man = export / "manifest.json"
if not man.exists():
    sys.exit(0)
manifest = json.loads(man.read_text())

def attachments(node, test=""):
    if isinstance(node, dict):
        test = node.get("testIdentifier") or test
        if "exportedFileName" in node:
            yield node, test
        for v in node.values():
            yield from attachments(v, test)
    elif isinstance(node, list):
        for v in node:
            yield from attachments(v, test)

UUID = r"[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}"

def clean(text):
    text = re.sub(r"\.png$", "", text, flags=re.I)
    text = re.sub(rf"(_\d+)?_{UUID}$", "", text)
    text = re.sub(UUID, "", text)
    return re.sub(r"[^\w.-]+", "-", text).strip("-.")

used = set()
for att, test in attachments(manifest):
    fn = att.get("exportedFileName") or ""
    src = export / fn
    if not src.is_file() or src.suffix.lower() != ".png":
        continue
    stem = ""
    for key in ("suggestedHumanReadableName", "name", "suggestedName"):
        if att.get(key):
            stem = clean(att[key])
            if stem:
                break
    stem = stem or src.stem
    method = clean(re.sub(r"\(\)$", "", test.split("/")[-1])) if test else ""
    cands = [stem] + ([f"{stem}-{method}"] if method and method != stem else [])
    target = None
    for c in cands:
        t = out / f"{c}.png"
        if t.as_posix() not in used and not t.exists():
            target = t
            break
    n = 1
    while target is None:
        n += 1
        t = out / f"{cands[-1]}-{n}.png"
        if t.as_posix() not in used and not t.exists():
            target = t
    used.add(target.as_posix())
    shutil.copy2(src, target)
SHOTPY
  rm -rf "$exp"
}

# --- start UI tests: one track per UI_DEVICES key, in parallel ---
# Each device has its own log, exit file and result bundle. ui-tests.exit /
# ui-tests.log are the combined results (0 only if every device is 0).
# SHOT_DEVICE=<key> reaches the test runner through TEST_RUNNER_SHOT_DEVICE.
mkdir -p "$B/results"
PUI=""
for key in $UI_DEVICES; do
  u=$(udid_for "$key")
  RBK="$B/results/ui-$S-$key.xcresult"
  rm -rf "$RBK"
  (
    export TEST_RUNNER_SHOT_DEVICE="$key"
    run xcodebuild -project "$XCODEPROJ" -scheme "$SCHEME" -derivedDataPath "$B/DerivedData" \
      -destination "platform=iOS Simulator,id=$u" -resultBundlePath "$RBK" \
      -parallel-testing-enabled YES -parallel-testing-worker-count "$UI_WORKERS" \
      -retry-tests-on-failure -test-iterations 2 \
      ${UI_ARGS[@]+"${UI_ARGS[@]}"} \
      CODE_SIGNING_ALLOWED=NO test-without-building > "$OUT/ui-tests-$key.log" 2>&1
    echo $? > "$OUT/ui-tests-$key.exit"
    log "UI tests $key (workers=$UI_WORKERS, retry=1) exit $(cat "$OUT/ui-tests-$key.exit")"
  ) &
  PUI="$PUI $!"; PIDS="$PIDS $!"
done

# --- screenshots on their own simulators (${SIM_PREFIX}<label>-shots), in
# parallel with the UI tests; the devices run one after another here. ---
(
  rm -rf "$SHOTS"; mkdir -p "$SHOTS"
  SB="$C/build-$S-shots"
  mkdir -p "$SB/results"
  : > "$OUT/screenshots.log"
  SRC=0
  for key in $UI_DEVICES; do
    dev=$(sim_device_type "$key") || { SRC=1; continue; }
    lab=$(sim_device_label "$key" 2>/dev/null || echo "$key")
    SHOT_UDID=""
    if ! ensure_app_sim "${SIM_PREFIX}${lab}-shots" SHOT_UDID "$dev" > "$OUT/sim-shots-$key.log" 2>&1; then
      echo 1 > "$OUT/screenshots-$key.exit"
      log "screenshots sim setup FAILED for $key (see sim-shots-$key.log)"
      SRC=1
      continue
    fi
    grep -q '^WARNING' "$OUT/sim-shots-$key.log" && log "$(grep '^WARNING' "$OUT/sim-shots-$key.log" | head -n 1)"
    log "screenshots sim $key udid=$SHOT_UDID device=$dev"
    export TEST_RUNNER_SHOT_DEVICE="$key"
    SRB="$SB/results/shots-$S-$key.xcresult"
    SRB1="$SB/results/shots-$S-$key.try1.xcresult"
    rm -rf "$SRB" "$SRB1"; rm -f "$OUT/screenshots-$key.try1.log"
    # -parallel-testing-enabled NO so shots run on the simulator that has the 9:41 override, not a clone.
    run xcodebuild -project "$XCODEPROJ" -scheme "$SCHEME" -derivedDataPath "$B/DerivedData" \
      -destination "platform=iOS Simulator,id=$SHOT_UDID" -resultBundlePath "$SRB" \
      -parallel-testing-enabled NO \
      -only-testing:"$SHOTS_ONLY" CODE_SIGNING_ALLOWED=NO test-without-building > "$OUT/screenshots-$key.log" 2>&1
    rc=$?
    if [ $rc -ne 0 ]; then
      log "screenshots $key test-without-building exit $rc; retrying with own DerivedData"
      run mv "$OUT/screenshots-$key.log" "$OUT/screenshots-$key.try1.log"
      if [ -e "$SRB" ]; then run mv "$SRB" "$SRB1"; fi
      run xcodebuild -project "$XCODEPROJ" -scheme "$SCHEME" -derivedDataPath "$SB/DerivedData" \
        -destination "platform=iOS Simulator,id=$SHOT_UDID" -resultBundlePath "$SRB" \
        -parallel-testing-enabled NO \
        -only-testing:"$SHOTS_ONLY" CODE_SIGNING_ALLOWED=NO test > "$OUT/screenshots-$key.log" 2>&1
      rc=$?
    fi
    extract_shots "$SRB" "$SHOTS"
    echo $rc > "$OUT/screenshots-$key.exit"
    { echo "=== screenshots $key ($dev) exit $rc ==="; cat "$OUT/screenshots-$key.log" 2>/dev/null; } >> "$OUT/screenshots.log"
    log "screenshots $key exit $rc"
    [ $rc -eq 0 ] || SRC=1
  done
  # Attachment names are <NN>-<criterion>-<device key>[-ax3]; list any PNG
  # that does not follow that pattern (not fatal; the reviewer decides).
  python3 - "$SHOTS" "$UI_DEVICES" > "$OUT/screenshots-badnames.txt" <<'NAMEPY'
import re, sys
from pathlib import Path
keys = "|".join(re.escape(k) for k in sys.argv[2].split())
pat = re.compile(rf"^\d\d-[A-Za-z0-9._-]+-({keys})(-ax3)?\.png$")
for p in sorted(Path(sys.argv[1]).glob("*.png")):
    if not pat.match(p.name):
        print(p.name)
NAMEPY
  if [ -s "$OUT/screenshots-badnames.txt" ]; then
    log "WARNING: $(wc -l < "$OUT/screenshots-badnames.txt" | tr -d ' ') screenshot name(s) not <NN>-<criterion>-<device>[-ax3]; see screenshots-badnames.txt"
  fi
  echo $SRC > "$OUT/screenshots.exit"
  log "screenshots exit $SRC pngs=$(ls "$SHOTS"/*.png 2>/dev/null | wc -l | tr -d ' ') dir=$SHOTS"
) &
PSHOT=$!; PIDS="$PIDS $PSHOT"

wait $PA || true
if [ "$(cat "$OUT/swift-test.exit" 2>/dev/null)" != 0 ]; then
  stop_early "swift test failed (compile or units) while UI tracks were running"
  wait $PUI $PSHOT $PC 2>/dev/null || true
  cleanup_lock
  exit 1
fi

wait $PUI || true
# Combine the per-device UI results.
UIRC=0
UI_LOGS=()
: > "$OUT/ui-tests.log"
for key in $UI_DEVICES; do
  r=$(cat "$OUT/ui-tests-$key.exit" 2>/dev/null || echo missing)
  [ "$r" = 0 ] || UIRC=1
  { echo "=== UI tests $key exit $r ==="; cat "$OUT/ui-tests-$key.log" 2>/dev/null; } >> "$OUT/ui-tests.log"
  [ -f "$OUT/ui-tests-$key.log" ] && UI_LOGS+=("$OUT/ui-tests-$key.log")
done
echo $UIRC > "$OUT/ui-tests.exit"
log "UI tests exit $UIRC (all devices: $UI_DEVICES)"

PARSER="$HERE/parse-ui-retries.py"
[ -f "$PARSER" ] || PARSER="$BIN_FALLBACK/parse-ui-retries.py"
if [ -f "$PARSER" ]; then
  # One parse per device so a failure on one device and a pass on another
  # is not mistaken for a retry-pass. flaky-retry.json is the primary device.
  : > "$OUT/flaky-retry.txt"; : > "$OUT/flaky-retry.err"
  for key in $UI_DEVICES; do
    [ -f "$OUT/ui-tests-$key.log" ] || continue
    if [ "$key" = "$PRIMARY" ]; then jf="$OUT/flaky-retry.json"; else jf="$OUT/flaky-retry-$key.json"; fi
    run python3 "$PARSER" --sha "$SHA" --tier "$TIER-$key" --target "$UITESTS" \
      --append "$C/flaky-tests.md" --json "$jf" \
      "$OUT/ui-tests-$key.log" > "$OUT/flaky-retry-$key.txt" 2>>"$OUT/flaky-retry.err" || true
    sed "s/^/$key: /" "$OUT/flaky-retry-$key.txt" >> "$OUT/flaky-retry.txt"
  done
  if [ -s "$OUT/flaky-retry.txt" ]; then
    log "RETRY-PASS (tell the owner in one line; fix in the next build): $(tr '\n' ' ' < "$OUT/flaky-retry.txt")"
  fi
fi
if [ "$(cat "$OUT/ui-tests.exit" 2>/dev/null)" != 0 ]; then
  python3 - "$C/last-ui-failures.txt" "$UITESTS" ${UI_LOGS[@]+"${UI_LOGS[@]}"} <<'FAILPY'
import re, sys
from collections import defaultdict
target = sys.argv[2]
pat = re.compile(r"Test [Cc]ase '([^']+)' (passed|failed)")
fails = set()
for path in sys.argv[3:]:
    # Per device log: a test counts as failed when its last outcome there failed.
    text = open(path, errors="replace").read()
    ev = defaultdict(list)
    for m in pat.finditer(text):
        ev[m.group(1)].append(m.group(2))
    for name, outcomes in ev.items():
        if outcomes[-1] != "failed":
            continue
        m = re.match(r"-\[(?:(\w+)\.)?(\w+) (test\w+)\]$", name)
        if m:
            fails.add(f"{m.group(1) or target}/{m.group(2)}/{m.group(3)}")
            continue
        s = name[:-2] if name.endswith("()") else name
        parts = s.split(".")
        if len(parts) == 2:
            fails.add(f"{target}/{parts[0]}/{parts[1]}")
        elif len(parts) >= 3:
            fails.add(f"{parts[0]}/{parts[1]}/{parts[-1]}")
        else:
            fails.add(s)
open(sys.argv[1], "w").write("\n".join(sorted(fails)) + ("\n" if fails else ""))
FAILPY
  stop_early "UI tests failed (after one retry)"
  wait $PSHOT $PC 2>/dev/null || true
  cleanup_lock
  exit 1
fi

# Also record last failures when UI passed (empty file is fine).
if [ -f "$OUT/ui-tests.log" ]; then
  : > "$C/last-ui-failures.txt"
fi

wait $PC $PSHOT 2>/dev/null || true
[ "$(cat "$OUT/sim-compile.exit" 2>/dev/null)" = 0 ] || log "sim compile FAILED"
[ "$(cat "$OUT/screenshots.exit" 2>/dev/null)" = 0 ] || log "screenshots FAILED"
[ -n "$PAARCH" ] && { wait $PAARCH 2>/dev/null || true; }

# Optional early upload: after compile, units and targeted UI, before leftover checks.
do_release() {
  local gate="$1" mode="$2"
  local rel="$HERE/release-tier.sh"
  [ -f "$rel" ] || rel="$BIN_FALLBACK/release-tier.sh"
  if [ ! -f "$rel" ]; then
    log "release-tier.sh not found; cannot $mode"
    return 1
  fi
  # Copy export options into the cache so release-tier can find them.
  run cp "$HERE/ExportOptions-export.plist" "$C/ExportOptions-export.plist" 2>/dev/null || true
  run cp "$HERE/ExportOptions-upload.plist" "$C/ExportOptions-upload.plist" 2>/dev/null || true
  run bash "$rel" "$SHA" "$BN" "$mode" "$gate"
}

if [ "$UPLOAD_MODE" = early ]; then
  if [ "$(cat "$OUT/archive.exit" 2>/dev/null)" = 0 ]; then
    do_release early export && do_release early upload || log "early upload FAILED"
  else
    log "early upload skipped: archive not green"
  fi
fi

R=0
GATES="xcodegen sim sim-compile sim-build swift-test ui-tests screenshots"
[ "$UPLOAD_MODE" != no ] && GATES="archive $GATES"
for g in $GATES; do
  [ "$(cat "$OUT/$g.exit" 2>/dev/null)" = 0 ] || R=1
done
echo $R > "$OUT/verify.exit"
log "verify exit $R"

if [ "$UPLOAD_MODE" = late ] && [ "$R" = 0 ]; then
  do_release full export && do_release full upload || { log "late upload FAILED"; echo 1 > "$OUT/verify.exit"; R=1; }
fi
if [ "$UPLOAD_MODE" = early ] && [ "$R" = 1 ]; then
  log "post-upload check failed; tell the owner in one line"
fi

log "PASS-END tier=$TIER sha=$SHA upload=$UPLOAD_MODE"
cleanup_lock
exit $R
