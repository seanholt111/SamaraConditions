#!/bin/bash
# Simulator helpers. Sourced by pass-tier.sh (from its own folder), never
# run directly. bash 3.2 compatible.
#
#   SIM_PREFIX comes from app-config.sh (SamaraConditions-iPhone-).
#   APP_SIM_NAME=...
#   APP_SIM_DEVICE=...  optional exact device-type name ("iPhone 17",
#                       "iPhone SE (3rd generation)"); empty = automatic pick
#   sim_ensure        find the simulator by name, create it if missing; sets SIM_UDID
#   sim_boot          boot it if not booted, then wait (simctl bootstatus -b)
#   sim_status_bar    9:41 status-bar override on SIM_UDID
#   ensure_app_sim NAME VAR [DEVICE]   ensure + boot + status bar; stores the UDID in VAR
#
# Only simulators whose name starts with $SIM_PREFIX are ever created, booted
# or touched; any other name is refused. The device type and runtime are
# picked automatically (newest available iOS runtime that is not newer than
# the selected Xcode's simulator SDK; newest plain "iPhone NN", else any
# iPhone type that runtime supports). No model is hardcoded here.
# SamaraConditions adaptation: when APP_SIM_DEVICE names a device type (the
# design is verified on iPhone 17 and iPhone SE (3rd generation)), that type
# is used with the newest runtime (not newer than the SDK) that supports it;
# if the type is missing, or an existing simulator of that name has another
# type, sim_ensure fails instead of silently using a different screen size.
#
# Every simctl call goes through sim_run: under DRY_RUN=1 it is only printed
# (through the caller's dlog when defined) and sim_ensure returns a fake UDID
# "DRY-RUN-<name>".

# SIM_PREFIX and APP_SIM_NAME may already be set by the caller / app-config.sh.
SIM_PREFIX="${SIM_PREFIX:-SamaraConditions-iPhone-}"
APP_SIM_NAME="${APP_SIM_NAME:-${SIM_PREFIX}ui}"
APP_SIM_DEVICE="${APP_SIM_DEVICE:-}"
SIM_UDID="${SIM_UDID:-}"

sim_run() {
  if [ "${DRY_RUN:-0}" = 1 ]; then
    if type dlog >/dev/null 2>&1; then
      dlog "$*"
    else
      echo "DRY-RUN step: $*" >&2
    fi
    return 0
  fi
  "$@"
}

_sim_name_ok() {
  case "$APP_SIM_NAME" in
    "$SIM_PREFIX"?*) return 0 ;;
  esac
  echo "lib-sim: refusing simulator name '$APP_SIM_NAME' (must start with $SIM_PREFIX)" >&2
  return 2
}

# stdin: `simctl list -j devices available`; argv[1]: name.
# Prints "<UDID>\t<deviceTypeIdentifier>".
_SIM_FIND_PY='
import json, sys
name = sys.argv[1]
d = json.load(sys.stdin)
for devs in d.get("devices", {}).values():
    for dv in devs:
        if dv.get("name") == name and dv.get("isAvailable", True):
            print(dv["udid"] + "\t" + dv.get("deviceTypeIdentifier", ""))
            sys.exit(0)
'

# stdin: `simctl list -j devicetypes`; argv[1]: device-type name. Prints its identifier.
_SIM_TYPEID_PY='
import json, sys
name = sys.argv[1]
for t in json.load(sys.stdin).get("devicetypes", []):
    if t.get("name") == name:
        print(t["identifier"])
        sys.exit(0)
sys.exit("device type not installed: " + name)
'

# stdin: `simctl list -j devices`; argv[1]: UDID. Prints the state (Booted, Shutdown, ...).
_SIM_STATE_PY='
import json, sys
udid = sys.argv[1]
d = json.load(sys.stdin)
for devs in d.get("devices", {}).values():
    for dv in devs:
        if dv.get("udid") == udid:
            print(dv.get("state", ""))
            sys.exit(0)
'

# stdin: `simctl list -j devicetypes runtimes`; argv[1]: SDK version;
# argv[2]: optional exact device-type name. Prints "<devicetype-id>\t<runtime-id>".
_SIM_PICK_PY='
import json, re, sys
d = json.load(sys.stdin)

def vt(v):
    return tuple(int(x) for x in re.findall(r"\d+", v or ""))

rts = [r for r in d.get("runtimes", [])
       if r.get("isAvailable", True)
       and (r.get("platform") == "iOS" or ".SimRuntime.iOS-" in r.get("identifier", ""))]
if not rts:
    sys.exit("no available iOS simulator runtime")
sdk = vt(sys.argv[1])[:2] if len(sys.argv) > 1 else ()
if sdk:
    usable = [r for r in rts if vt(r.get("version"))[:2] <= sdk]
    rts = usable or rts

def supports(r, dt):
    st = r.get("supportedDeviceTypes")
    if st:
        return any(x.get("identifier") == dt["identifier"] for x in st)
    v = (vt(r.get("version")) + (0, 0, 0))[:3]
    enc = (v[0] << 16) | (v[1] << 8) | v[2]
    return dt.get("minRuntimeVersion", 0) <= enc <= dt.get("maxRuntimeVersion", 1 << 30)

pref = sys.argv[2] if len(sys.argv) > 2 else ""
if pref:
    dts = [t for t in d.get("devicetypes", []) if t.get("name") == pref]
    if not dts:
        sys.exit("device type not installed in this Xcode: " + pref)
    dt = dts[0]
    ok = [r for r in rts if supports(r, dt)]
    if not ok:
        sys.exit("no installed iOS runtime supports " + pref)
    rt = max(ok, key=lambda r: vt(r.get("version")))
    print(dt["identifier"] + "\t" + rt["identifier"])
    sys.exit(0)

rt = max(rts, key=lambda r: vt(r.get("version")))
types = rt.get("supportedDeviceTypes") or []
if not types:
    v = (vt(rt.get("version")) + (0, 0, 0))[:3]
    enc = (v[0] << 16) | (v[1] << 8) | v[2]
    types = [t for t in d.get("devicetypes", [])
             if t.get("minRuntimeVersion", 0) <= enc <= t.get("maxRuntimeVersion", 1 << 30)]
iphones = [t for t in types
           if t.get("productFamily") == "iPhone" or t.get("name", "").startswith("iPhone")]
plain = []
for t in iphones:
    m = re.fullmatch(r"iPhone (\d+)", t.get("name", ""))
    if m:
        plain.append((int(m.group(1)), t))
if plain:
    pick = max(plain, key=lambda p: p[0])[1]
elif iphones:
    pick = iphones[-1]
else:
    sys.exit("no iPhone device type for runtime " + rt.get("identifier", "?"))
print(pick["identifier"] + "\t" + rt["identifier"])
'

sim_ensure() {
  _sim_name_ok || return 2
  local name="$APP_SIM_NAME" pref="$APP_SIM_DEVICE" json found udid have want pick dtype rtime sdkver
  SIM_UDID=""
  if [ "${DRY_RUN:-0}" = 1 ]; then
    sim_run xcrun simctl list -j devices available
    sim_run xcrun simctl list -j devicetypes runtimes
    sim_run xcrun simctl create "$name" "<${pref:-newest plain iPhone type}>" "<newest iOS runtime that supports it>" "(only if $name is missing)"
    SIM_UDID="DRY-RUN-$name"
    echo "sim_ensure: $name -> $SIM_UDID (dry run)"
    return 0
  fi
  json=$(sim_run xcrun simctl list -j devices available) || return 1
  found=$(printf '%s' "$json" | python3 -c "$_SIM_FIND_PY" "$name") || return 1
  udid=$(printf '%s' "$found" | cut -f1)
  have=$(printf '%s' "$found" | cut -f2)
  if [ -n "$udid" ] && [ -n "$pref" ]; then
    want=$(sim_run xcrun simctl list -j devicetypes | python3 -c "$_SIM_TYPEID_PY" "$pref") || return 1
    if [ "$have" != "$want" ]; then
      echo "sim_ensure: $name exists as ${have:-unknown type}, expected $want ($pref); delete or rename it, then re-run" >&2
      return 1
    fi
  fi
  if [ -z "$udid" ]; then
    sdkver=$(xcrun --sdk iphonesimulator --show-sdk-version 2>/dev/null || true)
    pick=$(sim_run xcrun simctl list -j devicetypes runtimes | python3 -c "$_SIM_PICK_PY" "$sdkver" "$pref") || return 1
    dtype=$(printf '%s' "$pick" | cut -f1)
    rtime=$(printf '%s' "$pick" | cut -f2)
    [ -n "$dtype" ] && [ -n "$rtime" ] || { echo "sim_ensure: could not pick a device type/runtime" >&2; return 1; }
    echo "sim_ensure: creating $name ($dtype, $rtime)"
    udid=$(sim_run xcrun simctl create "$name" "$dtype" "$rtime") || return 1
  fi
  [ -n "$udid" ] || return 1
  SIM_UDID="$udid"
  echo "sim_ensure: $name -> $SIM_UDID${pref:+ ($pref)}"
}

sim_boot() {
  _sim_name_ok || return 2
  [ -n "$SIM_UDID" ] || { echo "sim_boot: no SIM_UDID (run sim_ensure first)" >&2; return 1; }
  local state=""
  if [ "${DRY_RUN:-0}" != 1 ]; then
    state=$(xcrun simctl list -j devices | python3 -c "$_SIM_STATE_PY" "$SIM_UDID")
  fi
  if [ "$state" != Booted ]; then
    sim_run xcrun simctl boot "$SIM_UDID" || return 1
  fi
  sim_run xcrun simctl bootstatus "$SIM_UDID" -b
}

# Status bar for UI tests and screenshots. The usual form is
# `xcrun simctl status_bar booted override ...`, but two app simulators
# may be booted at once (ui + shots), so each one is targeted by its UDID.
sim_status_bar() {
  _sim_name_ok || return 2
  [ -n "$SIM_UDID" ] || { echo "sim_status_bar: no SIM_UDID" >&2; return 1; }
  sim_run xcrun simctl status_bar "$SIM_UDID" override --time 9:41 --batteryState discharging --batteryLevel 100 --cellularMode active --cellularBars 4 --wifiBars 3
}

# ensure_app_sim NAME VAR [DEVICE]: ensure + boot (both required) + status bar
# (a failed override is logged, not fatal). Stores the UDID in VAR.
# DEVICE is an exact device-type name; empty = automatic pick.
ensure_app_sim() {
  local name="$1" var="$2" dev="${3:-}"
  local saved="$APP_SIM_NAME" saved_dev="$APP_SIM_DEVICE" rc=0
  APP_SIM_NAME="$name"
  APP_SIM_DEVICE="$dev"
  SIM_UDID=""
  if sim_ensure && sim_boot; then
    if ! sim_status_bar; then
      echo "WARNING: status_bar override failed on $name ($SIM_UDID)" >&2
    fi
    eval "$var=\"\$SIM_UDID\""
  else
    rc=1
  fi
  APP_SIM_NAME="$saved"
  APP_SIM_DEVICE="$saved_dev"
  return $rc
}
