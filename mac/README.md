# Mac pass scripts (SamaraConditions)

Adapted from the generic `mac-templates` pack. Values live in
`app-config.sh`; every script sources it from this folder. `mac/tools/` is
separate and not described here.

## Files

| File | Runs on | What it does |
|---|---|---|
| `app-config.sh` | sourced | Names, paths, device list, upload switch (off). |
| `make-zip.sh <fullsha> [repo] [outdir]` | box | Read-only `git archive` of that SHA into `SamaraConditions-<short>.zip` with `SamaraConditions/VERSION`. Default repo `/workspace/code/SamaraConditions` (set `BOX_REPO` or pass a repo, e.g. the `-ui` clone), default outdir `/workspace/cr-conditions-app/mac`. |
| `classify-diff.sh [repo] [from] [to]` | box | Prints `TIER=<0\|1\|3> REASON=...`. Tier 3 for the Xcode project, `mac/*.sh`, `mac/*.py`, release markers. Tier 1 for the app, UI tests, or SamaraCore sources. Tier 0 for docs, SamaraCore tests, and files the app does not ship (`pipeline/`, `data/`, `fixtures/`, `site/`, `screenshots/`, `docs/` including the morning `docs/conditions.json`, `heartbeat.txt`, `.github/`). |
| `compile-first.sh <fullsha> [--dry-run]` | Mac | Compile-only: pin, swap, project check, `swift test` in `ios/SamaraCore`, simulator `build` and `build-for-testing`. Ends with `COMPILE-END ...`. |
| `pass-tier.sh <fullsha> <tier> [options]` | Mac | Tiered pass (see below). Ends with `PASS-END ...`. |
| `lib-sim.sh` | Mac | Sourced by `pass-tier.sh`. Finds or creates `SamaraConditions-iPhone-*` simulators of an exact device type, boots them, and sets the 9:41 status bar. |
| `parse-ui-retries.py` | Mac | Lists UI tests that passed only on retry, into `flaky-tests.md`. |
| `ensure-xcodegen.sh` | Mac | Kept from the template. **Not used here**: the Xcode project is checked in, and `USE_XCODEGEN=0`. |
| `release-tier.sh`, `ExportOptions-*.plist` | Mac | Export and TestFlight upload. Used only when upload is turned on (it is off). |

## The project

- Xcode project: `ios/SamaraConditions.xcodeproj`. It is checked in, with
  file-system-synchronized groups, so new files need no project entries.
  There is no `project.yml`. The scripts skip XcodeGen and write the result
  of "is the project in the zip" to `xcodegen.exit`, so the gate names stay
  the same.
- Scheme: `SamaraConditions` (shared). Its Test action has the
  `SamaraConditionsUITests` target. The scheme says `parallelizable = NO`;
  the scripts pass `-parallel-testing-enabled YES` on the command line,
  which overrides that.
- Logic tests: `swift test --package-path ios/SamaraCore`.
- UI test classes: `DayUITests`, `WeekUITests`, `HistoryNotesUITests`,
  `StatesUITests`, and `ScreenshotTests` (the screenshot class).

## Simulators

Both device types must be installed in the Mac's Xcode:

| Key | Device type | Size | Simulators the scripts use |
|---|---|---|---|
| `iphone17` | iPhone 17 | 402 x 874 | `SamaraConditions-iPhone-17-ui`, `SamaraConditions-iPhone-17-shots` |
| `se` | iPhone SE (3rd generation) | 375 x 667 | `SamaraConditions-iPhone-SE-ui`, `SamaraConditions-iPhone-SE-shots` |

The scripts create any that are missing. They use the newest iOS runtime
that supports the device type and is not newer than the Xcode simulator SDK.
If a simulator with one of these names already exists as another device
type, the pass stops and says so. Rename or delete that simulator by hand.
The scripts touch only simulators whose names start with
`SamaraConditions-iPhone-`. AX3 needs no simulator setting, because the tests
launch the app with `-dynamic-type ax3`.

## Tiers

- **0**: `swift test` only. Reuses the last green UI results.
- **1**: Project check, simulator compile, and `swift test`. Then the smoke
  set (`DayUITests`, `WeekUITests`, `StatesUITests`), any `--only-testing`
  tests, and the last failures, on both devices. Then all screenshots on both
  devices.
- **2**: Runs like tier 3. This app adds no render step.
- **3**: Everything in tier 1, but runs every UI test class except
  `ScreenshotTests`, on both devices at once. Then all screenshots on both
  devices.

UI tests get one retry (`-retry-tests-on-failure -test-iterations 2`) and
run in parallel, with 3 workers per device by default (`--ui-workers N`).
Each device has its own log and exit file (`ui-tests-<key>.*`).
`ui-tests.exit` is 0 only if both devices are green. The screenshots run on
their own simulators while the UI tests run. The pass stops early on a
decisive failure.

The test runner gets `SHOT_DEVICE=<key>` (through `TEST_RUNNER_SHOT_DEVICE`).
The tests can also tell the device from the window width.

## Screenshots

`ScreenshotTests` saves XCTAttachments with lifetime `.keepAlways`, named
`<NN>-<criterion>-<iphone17|se>[-ax3]`. After each device's run, the pass
exports the attachments from that device's xcresult (`xcresulttool export
attachments`). Each one is copied to
`~/Desktop/SamaraConditions Screenshots/<shortsha>/<name>.png`, under its
attachment name. Names that do not match the pattern are listed in
`screenshots-badnames.txt` and flagged with a WARNING line. This is not
fatal.

## Running a Tier 3 pass

On the box (read-only on the clone):

```bash
bash mac/make-zip.sh <fullsha> /workspace/code/SamaraConditions
# -> /workspace/cr-conditions-app/mac/SamaraConditions-<short>.zip
```

Copy that zip into the Mac staging folder, which is the project folder
path with `-staging` added. Then, on the Mac, put the scripts in
`~/Library/Caches/SamaraConditions/bin`, the template's fallback location
outside the project folder. They have to live outside it because the pass
swaps the project folder. Then run:

```bash
P=/Users/seanholt/Documents/Projects/SamaraConditions
S=<short>; SHA=<fullsha>
BIN="$HOME/Library/Caches/SamaraConditions/bin"
mkdir -p "$BIN"
unzip -o -j -W "$P-staging/SamaraConditions-$S.zip" 'SamaraConditions/mac/*' -d "$BIN"
bash "$BIN/pass-tier.sh" "$SHA" 3 --dry-run   # optional: print every step
bash "$BIN/pass-tier.sh" "$SHA" 3
```

Results go to `~/Library/Caches/SamaraConditions/pass-<short>/`
(`pass-tier.log`, `*.log`, `*.exit`, `verify.exit`), and the screenshots go
to the Desktop folder above. A compile-only check is
`bash "$BIN/compile-first.sh" "$SHA"`.

## Upload is off

`app-config.sh` sets `UPLOAD_ALLOWED=0` and `UPLOAD_DEFAULT=no`. With these
settings `--late-upload` and `--early-upload` are refused, and no archive,
export or upload runs. Only the owner can turn upload on later:

1. Set `UPLOAD_ALLOWED=1`, and fill in `KEY_ID` and `ISSUER_ID` for the
   App Store Connect key, in `app-config.sh`. Leave `UPLOAD_DEFAULT=no`.
2. The bot reviews the adapted scripts.
3. Start the pass with `--late-upload --build N`, where N matches
   `CURRENT_PROJECT_VERSION`. This uploads after every gate is green,
   including the screenshots, at most once per SHA. `--early-upload` is only
   for a fix loop after a green full pass, and needs the standing OK.

Before the first upload from this branch, the app needs an AppIcon and the
export-compliance key. Neither is here yet.
