#!/bin/bash
# Optional gated local export + single TestFlight upload, for pass-tier.sh.
# Not used unless the owner has approved TestFlight for this app and the
# pass was started with --late-upload or --early-upload (UPLOAD_ALLOWED=1).
#
# Usage: release-tier.sh <fullsha> <buildnum> export|upload [early|full]
#
# early (fix-loop tiers 1-2, standing OK): compile, unit tests, and targeted
#       UI tests must be green.
# full  (tier 3, or a later gate after early upload): also screenshots.
#
# One upload per SHA: writes the guard file before uploading and refuses if
# it already exists. The .p8 is never read or printed; logs are filtered of
# the key id and path.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
if [ -f "$HERE/app-config.sh" ]; then
  # shellcheck source=app-config.sh
  . "$HERE/app-config.sh"
fi
APP="${APP:?}"
MAC_CACHE="${MAC_CACHE:?}"
MAC_USER="${MAC_USER:?}"
KEY_ID="${KEY_ID:?KEY_ID must be set when upload is enabled}"
ISSUER_ID="${ISSUER_ID:?ISSUER_ID must be set when upload is enabled}"

SHA="${1:?}"; BN="${2:?}"; MODE="${3:?}"
GATE="${4:-full}"
S="${SHA:0:7}"
C="$MAC_CACHE"
OUT="$C/pass-$S"
KP="/Users/${MAC_USER}/.appstoreconnect/private_keys/AuthKey_${KEY_ID}.p8"
ARCH="$C/archives/$APP-$S-b$BN.xcarchive"

need() {
  local s="$1"
  local v
  v="$(cat "$OUT/$s.exit" 2>/dev/null || echo missing)"
  [ "$v" = "0" ] || { echo "GATE RED: $s exit=$v; refusing $MODE ($GATE)"; exit 3; }
}

# xcodegen.exit is the checked-in-project check here (USE_XCODEGEN=0).
# ui-tests.exit is 0 only when every UI_DEVICES simulator was green.
for s in xcodegen swift-test archive sim-build ui-tests; do
  need "$s"
done
if [ -f "$OUT/swift-test.log" ]; then
  grep -q "Executed [0-9]* tests, with 0 failures" "$OUT/swift-test.log" || {
    echo "GATE RED: swift-test.log has no '0 failures' line"
    exit 3
  }
fi
if [ "$GATE" = full ]; then
  need screenshots
fi

echo "GATE GREEN ($GATE) for $SHA build $BN"
filt(){ sed -e "s/$KEY_ID/<KEYID>/g" -e "s#$KP#<KEYPATH>#g"; }

if [ "$MODE" = upload ]; then
  G="/Users/${MAC_USER}/Documents/Projects/${APP}-uploads"
  mkdir -p "$G"
  [ -e "$G/$SHA.uploaded" ] && { echo "GUARD: $SHA already uploaded; refusing"; exit 4; }
  [ "$(cat "$OUT/export.exit" 2>/dev/null)" = "0" ] || {
    echo "GATE RED: local export not proven first"
    exit 3
  }
  date '+%F %T %Z' > "$G/$SHA.uploaded"
  PL="$C/ExportOptions-upload.plist"
  DEST="$C/upload-$S-b$BN"
else
  PL="$C/ExportOptions-export.plist"
  DEST="$C/export-$S-b$BN"
fi
[ -f "$PL" ] || PL="$HERE/ExportOptions-$MODE.plist"

xcodebuild -exportArchive -archivePath "$ARCH" -exportPath "$DEST" -exportOptionsPlist "$PL" \
  -allowProvisioningUpdates -authenticationKeyPath "$KP" -authenticationKeyID "$KEY_ID" \
  -authenticationKeyIssuerID "$ISSUER_ID" 2>&1 | filt > "$OUT/$MODE.log"
RC=${PIPESTATUS[0]}
echo $RC > "$OUT/$MODE.exit"
echo "$MODE exit $RC at $(date '+%F %T %Z')"
grep -E "Upload succeeded|EXPORT SUCCEEDED|EXPORT FAILED|error" "$OUT/$MODE.log" | head -20
exit $RC
