#!/bin/bash
# Per-app names and paths for the Mac pass scripts (SamaraConditions).
# Adapted from the generic mac-templates/app-config.sh. Every script in this
# folder sources this file from its own directory. Upload is off.

# Required.
APP="SamaraConditions"        # zip name, Mac folder
APP_SLUG="cr-conditions-app"  # box project folder: /workspace/<slug>
SCHEME="SamaraConditions"     # shared scheme in the checked-in project
BUNDLE_ID="com.seanholt.samaraconditions"
UITESTS="SamaraConditionsUITests"   # UI-test target
SHOTS_CLASS="${UITESTS}/ScreenshotTests"

# This repo keeps the iOS app under ios/, not at the repo root.
# All paths below are relative to the repo root (= MAC_PROJ on the Mac).
XCODEPROJ="ios/SamaraConditions.xcodeproj"   # checked in, not generated
KIT="ios/SamaraCore"                         # SwiftPM logic package (swift test)
APP_DIR="ios/SamaraConditions"               # app target sources (synchronized group)
UITESTS_DIR="ios/SamaraConditionsUITests"    # UI-test sources (synchronized group)

# The Xcode project is checked in (objectVersion 77, file-system-synchronized
# groups); there is no project.yml. USE_XCODEGEN=0 replaces the
# "xcodegen generate" step with a check that $XCODEPROJ/project.pbxproj is
# present; its result still goes to xcodegen.exit so every gate keeps its name.
USE_XCODEGEN=0

# Tier-1 smoke tests: space-separated xcodebuild -only-testing ids
# (three core flows: Day, Week, data states).
SMOKE_TESTS="${UITESTS}/DayUITests ${UITESTS}/WeekUITests ${UITESTS}/StatesUITests"

# UI tests and screenshots run on every device key listed here, in order.
# The first key is the primary device (its build is used for
# build-for-testing). A key is also the screenshot name suffix
# (<NN>-<criterion>-<key>[-ax3]) and is passed to the test runner as the
# environment variable SHOT_DEVICE (via TEST_RUNNER_SHOT_DEVICE).
# AX3 needs no simulator setting: the tests launch with -dynamic-type ax3.
UI_DEVICES="iphone17 se"
# sim_device_type KEY -> exact simctl device-type name (must exist in Xcode).
sim_device_type() {
  case "$1" in
    iphone17) echo "iPhone 17" ;;                   # 402 x 874 pt
    se) echo "iPhone SE (3rd generation)" ;;        # 375 x 667 pt
    *) return 1 ;;
  esac
}
# sim_device_label KEY -> short label used in simulator names.
sim_device_label() {
  case "$1" in
    iphone17) echo "17" ;;
    se) echo "SE" ;;
    *) return 1 ;;
  esac
}

BOX_REPO="${BOX_REPO:-/workspace/code/${APP}}"
BOX_OUTDIR="${BOX_OUTDIR:-/workspace/${APP_SLUG}/mac}"

MAC_PROJ="/Users/seanholt/Documents/Projects/SamaraConditions"
MAC_HOME="${MAC_PROJ%/Documents/Projects/*}"
MAC_USER="${MAC_HOME##*/}"
MAC_STAGE="${MAC_PROJ}-staging"
MAC_CACHE="${MAC_HOME}/Library/Caches/${APP}"
SHOTS_DIR="${MAC_HOME}/Desktop/${APP} Screenshots"
SIM_PREFIX="${APP}-iPhone-"

# Upload is opt-in and off by default. Do not change UPLOAD_DEFAULT to
# early or late. Set UPLOAD_ALLOWED=1 only after the owner has approved
# TestFlight for this app and the bot has reviewed the adapted scripts.
# --early-upload is only for a fix loop after a green full pass, and only
# with the standing OK.
UPLOAD_ALLOWED=0
UPLOAD_DEFAULT=no
TEAM_ID="YNBKM85UNU"   # DEVELOPMENT_TEAM in ios/SamaraConditions.xcodeproj
KEY_ID=""       # registry key id, only if UPLOAD_ALLOWED=1
ISSUER_ID=""    # only if UPLOAD_ALLOWED=1
